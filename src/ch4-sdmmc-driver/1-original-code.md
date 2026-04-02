# simple-sdmmc 驱动代码解读

本文档基于[simple-sdmmc 仓库主线代码](https://github.com/Starry-OS/simple-sdmmc)，Commit ID：88f8a79

---

## Synopsys DesignWare SDIO 控制器寄存器抽象

在硬件层面，控制器中的寄存器会被映射到内存的某个地址（基地址， base address）。StarryOS 在启动时会从 DTB 中获得基地址值，当驱动需要控制 SDIO 时，便会按控制器预先定义的寄存器映射顺序对内存区域进行读写。

### SDIO 控制器的“控制面板”

这个结构体按顺序排列了所有寄存器。例如：

- 想发命令，则先设置好 `cmdarg` 的值，然后定义 `cmd` 的值。
- 想检查 SD 卡是否插入，就读取 `status` 或者 `cdetect` 的值。

``` rust
// src/regs.rs

#[repr(C)] // 保证内存布局和 C 语言一样，按顺序排列，无填充
#[derive(VolatileFieldAccess)] // 自动生成读写方法，防止编译器优化掉对硬件的读写
pub struct RegisterBlock {
    /// 控制寄存器：负责全局控制，如复位、中断使能、DMA使能
    pub ctrl: Ctrl,

    /// 电源使能寄存器：控制给卡供电的开关
    pub pwren: PwrEn,

    /// 时钟分频寄存器：设置 SD 卡的通讯频率
    pub clkdiv: ClkDiv,
    
    /// ... 省略其他配置寄存器 ...

    /// 参数寄存器：发送命令前，先把参数写在这里
    pub cmdarg: u32,

    /// 命令寄存器：写入命令索引和标志位，写入即刻发起命令
    pub cmd: Cmd,

    /// 响应寄存器：卡返回的数据会存在这里（只读）
    #[access(ReadOnly)]
    pub resp: [u32; 4],

    /// 中断状态寄存器：查看发生了什么中断（如数据传完了、出错了）
    pub rintsts: RIntSts,
    
    // ... 还有很多 ...
}

```

### 位域结构体

每个位域结构体精确定义了一个特定寄存器的各位的值。以 `Ctrl` 寄存器为例，它是一个 32 位的整数，但每一位（或连续几位）代表不同的功能。

``` rust
// src/regs.rs

#[bitfield(u32, order = Msb)] // 定义这是一个 32 位的位域结构
pub struct Ctrl {
    // ... 省略保留位 ...
    
    /// 控制是否使用内部 DMA 控制器
    pub use_internal_dmac: bool, // 这是一个布尔值，对应寄存器中的某 1 位
    
    // ... 省略电压控制位 ...

    /// 全局中断使能：0 关闭，1 开启
    pub int_enable: bool,

    /// 控制器复位：写入 1 触发复位，硬件自动清零
    pub controller_reset: bool,
}
```

---

## SD 命令抽象

这部分代码是 SD 卡驱动中的命令抽象层。

它的核心作用是将 SD 卡协议中繁琐的命令索引和寄存器配置位，封装成 Rust 中类型安全的枚举。这样在编写驱动上层逻辑时，不需要死记硬背“CMD17 对应什么参数”、“`CMD41` 要不要校验 CRC”等细节。

### SD 协议命令映射

`Command` 枚举直接对应 SD 协议标准中定义的命令。每一个变体代表一个具体的 SD 命令动作。

``` rust
// src/cmd.rs

// 生命周期 <'a>：
// 这里的 'a 是因为 ReadSingleBlock 和 WriteSingleBlock 持有数据的引用 (&[u8])。
// 这确保了在命令执行期间，数据缓冲区是有效的，防止内存安全问题。
pub enum Command<'a> {
    // CMD0: 复位卡，使其进入空闲状态
    GoIdleState,

    // CMD2: 请求卡发送 CID (Card Identification)，这是长响应
    AllSendCid,

    // CMD3: 请求卡发布新的 RCA (Relative Card Address)，用于选择卡
    SendRelativeAddr,

    // CMD7: 选中指定 RCA 的卡
    SelectCard(u32),

    // CMD8: 发送接口条件 (电压检查)，用于区分 SD1.1 和 SD2.0/SDHC 卡
    SendIfCond(u32),

    // CMD9: 读取 CSD (Card Specific Data)，如容量、速度信息
    SendCsd(u32),

    // CMD17: 读取单个扇区的数据
    ReadSingleBlock(u32, &'a mut [u8]),

    // CMD24: 写入单个扇区的数据
    WriteSingleBlock(u32, &'a [u8]),

    // ACMD41: SD 发送操作条件 (OCR)，用于协商电压和容量类型
    SdSendOpCond(u32),

    // ACMD51: 读取 SCR (SD Configuration Register)
    SendScr(&'a mut [u8]),

    // CMD55: 应用命令前缀，告诉卡下一个命令是应用特定命令 (ACMD)
    AppCmd(u32),

    /// 伪命令：仅用于复位时钟，不发送实际命令
    ResetClock,
}
```

### 数据方向标记

`DataXfer` 是一个辅助枚举，用来告诉驱动底层这次命令是否涉及数据传输，以及是读还是写。

``` rust
// src/cmd.rs

pub enum DataXfer<'a> {
    Read(&'a mut [u8]),  // 读操作，缓冲区可变引用
    Write(&'a [u8]),     // 写操作，缓冲区不可变引用
}
```

### SD 协议命令的寄存器值转换

`build` 方法将上层的 `Command` 转换成硬件能理解的 寄存器值 (`Cmd` 结构体)、参数 (`u32`) 和 数据传输描述。该段代码的逻辑设计涉及到 SD 协议中的一些细节：

1. **`CMD41` 的 CRC 问题**：
    代码中 C`ommand::SdSendOpCond` 使用的是 `cmd` (不校验 CRC)，而其他大多数命令用的是 `cmd_crc`。这是因为在 SD 卡初始化阶段（发送 `CMD41` 时），卡可能还未完全准备好 CRC 计算单元，协议规定此时主机不应校验 CRC。

2. 长响应：
    `AllSendCid` 和 `SendCsd` 设置了 `with_response_length(true)`。这是因为在 Synopsys 控制器寄存器抽象结构体 `Cmd` 中，`response_length` 位用于告诉硬件期待的是 136 位的长响应，而不是通常的 48 位短响应。

3. 伪命令 `ResetClock`：
    这是一个很好的抽象。在硬件操作中，有时候我们需要更改时钟分频参数。Synopsys 控制器要求更改时钟时需要触发一个特殊的“命令流程”。这里把它伪装成一个命令，复用了 `build` 机制来生成正确的寄存器配置，虽然它并不真正往 SD 卡发送数据。

``` rust
// src/cmd.rs

pub(crate) fn build(self) -> (Cmd, u32, Option<DataXfer<'a>>) {
    // 1. 通用配置：初始化 Cmd 寄存器结构体
    let cmd = Cmd::default()
        .with_use_hold_reg(true)        // 使用 Hold 寄存器（通常用于时序修正）
        .with_response_expect(true)     // 默认期待卡有响应
        .with_cmd_index(self.cmd_index()); // 设置命令索引（如 0, 17, 24...）

    // 2. 预定义一个开启 CRC 校验的版本
    let cmd_crc = cmd.with_check_response_crc(true);

    match self {
        // --- 特殊命令处理 ---
        
        // CMD0: 复位卡
        // 关键点：需要发送初始化序列 (80个时钟周期)，且不需要 CRC
        Command::GoIdleState => (cmd_crc.with_send_initialization(true), 0, None),

        // CMD2 和 CMD9: 获取 CID/CSD
        // 关键点：响应是 136 位的长响应，所以设置 response_length = true
        Command::AllSendCid => (cmd.with_response_length(true), 0, None),
        Command::SendCsd(arg) => (cmd.with_response_length(true), arg, None),

        // CMD41: 协商电压
        // 关键点：根据 SD 协议，CMD41 的响应不包含 CRC 校验位！
        // 所以这里使用 `cmd` 而不是 `cmd_crc`
        Command::SdSendOpCond(arg) => (cmd, arg, None),

        // --- 数据传输命令 ---
        
        // CMD17: 读单块
        // 关键点：有数据传输 (data_expected)，方向为读 (默认)，返回 DataXfer::Read
        Command::ReadSingleBlock(block, buf) => (
            cmd_crc.with_data_expected(true),
            block,
            Some(DataXfer::Read(buf)),
        ),

        // CMD24: 写单块
        // 关键点：有数据传输，方向为写 (read_write = true)，返回 DataXfer::Write
        Command::WriteSingleBlock(block, buf) => (
            cmd_crc.with_data_expected(true).with_read_write(true),
            block,
            Some(DataXfer::Write(buf)),
        ),

        // --- 特殊功能 ---
        
        // ResetClock: 这不是 SD 协议里的命令
        // 关键点：`update_clock_registers_only` 是硬件特性，只更新时钟配置而不发命令
        Command::ResetClock => (
            Cmd::default().with_update_clock_registers_only(true),
            0,
            None,
        ),

        // ... 其他命令省略，逻辑类似 ...
    }
}
```

---

## SD 卡驱动核心实现逻辑

这部分代码将之前解析的 Synopsys 控制器寄存器定义和 SD 协议命令组装起来，实现了一个完整的 SD 卡驱动程序。

### SDIO 控制器抽象

### 结构体定义

`SdMmc` 是驱动程序的操作对象，通过指针持有了硬件控制器的所有权。

``` rust
// src/sdmmc.rs

pub struct SdMmc {
    regs: VolatilePtr<'static, RegisterBlock>, // 指向硬件寄存器的指针，使用 VolatilePtr 包装以确保内存访问的正确性
    num_blocks: u64,                           // 记录 SD 卡的容量（块数量）
}
```

### 成员函数定义

`SdMmc` 的成员函数包含了核心逻辑功能函数（初始化、命令传输和数据读写），这一部分实现了控制 SD 卡的最小可行操作；另外一些内部辅助功能函数，里面封装了特定的功能。

#### 核心逻辑功能

##### 初始化：负责硬件寄存器配置和 SD 卡握手协议

`new` 和 `init` 函数负责硬件寄存器配置和 SD 卡握手协议。

1. `new`
    - **功能**: 构造函数，创建一个新的 `SdMmc` 驱动实例。
    - **逻辑**:
       1. 根据传入的物理基地址 `base` 初始化寄存器指针。
       2. 初始化 `num_blocks` 为 0。
       3. 调用 `init()` 完成硬件和 SD 卡的初始化流程。
    - **安全性**: 调用者必须确保 `base` 是有效的硬件寄存器地址。

2. `init`
    - **功能**: 初始化 SD/MMC 控制器和 SD 卡。这是一个长流程函数。
    - **逻辑流程**:
      1. **硬件复位与配置**：
         - 打印调试信息。
         - 复位时钟，设置时钟分频器（初始设为 400kHz 低速模式）。
         - 设置数据位宽为 1-bit。
         - 复位 DMA 控制器。
      2. **SD 卡初始化协议**：
         - `GoIdleState`: 复位 SD 卡到空闲状态。
         - `SendIfCond`: 发送 CMD8 检查电压和接口版本（SD V2.0+ 检测）。
         - **识别循环**: 发送 ACMD41 命令循环，直到 SD 卡确认上电完成（OCR 寄存器 busy 位清零）。此处判断卡是高容量（SDHC/SDXC）还是标准容量。
      3. **获取卡信息**：
         - `AllSendCid`: 获取卡唯一 ID (CID)。
         - `SendRelativeAddr`: 获取相对卡地址 (RCA)。
         - `SendCsd`: 获取卡特定数据 (CSD)，并据此计算 `num_blocks`（总容量）。
      4. **进入传输模式**：
         - `SelectCard`: 选中卡，使其进入传输模式。
         - `SendScr`: 读取 SCR 配置寄存器，检查支持的总线宽度（虽然代码打印了支持宽度，但未在此函数中切换到 4-bit 模式）。

``` rust
// src/sdmmc.rs

/// 标记为 `unsafe` 是因为以下操作涉及裸指针，调用者必须确保传入的地址是合法的。
pub unsafe fn new(base: usize) -> Self {
    // 将传入的 usize 整数地址转换为寄存器结构体的指针。
    //
    // 这里的 unsafe 块内部逻辑解释：
    // 1. `base as *mut _`: 将整数 `base` 强制转换为一个可变的裸指针。
    // 2. `NonNull::new_unchecked(...)`: 将裸指针包装为 `NonNull` 类型。
    //    使用 `new_unchecked` 意味着这里不会检查指针是否为空，这属于 unsafe 操作，
    //    调用者必须保证 `base` 不为 0。
    // 3. `VolatilePtr::new(...)`: 将指针包装为“易失性指针”。
    //    这一点在硬件编程中至关重要，它告诉编译器不要优化掉对该内存地址的读写操作
    //    （因为硬件寄存器的值可能随时变化，且读写会有副作用）。
    let regs = unsafe { VolatilePtr::new(NonNull::new_unchecked(base as *mut _)) };

    // 构建结构体实例。
    // `Self` 是当前结构体类型的别名。
    // 这里初始化了寄存器指针 `regs`，并将块数量计数器 `num_blocks` 初始设为 0。
    let mut this = Self {
        regs,
        num_blocks: 0,
    };

    // 调用内部初始化方法。
    // 通常这一步会向硬件寄存器写入初始值，或者读取当前硬件状态来更新 `num_blocks` 等字段。
    this.init();

    // 返回构建并初始化完成的实例。
    this
}

fn init(&mut self) {
    // ==========================================
    // 第一阶段：时钟复位与配置
    // ==========================================

    // 1. 重置时钟
    // 先禁用时钟使能，然后发送复位时钟的命令，确保控制器处于初始状态
    self.regs.clkena().write(ClkEna::new());
    self.send_cmd(Command::ResetClock);

    // 2. 配置时钟分频器
    // 将时钟频率设置为 400kHz。这是 SD 卡初始化阶段必须使用的低速频率，
    // 以确保兼容性。分频系数设为 4。
    self.regs.clkdiv().write(ClkDiv::new().with_clk_divider0(4));

    // 3. 使能时钟
    // 配置完成后，置位使能位，再次发送复位命令应用配置
    self.regs.clkena().write(ClkEna::new().with_cclk_enable(1));
    self.send_cmd(Command::ResetClock);

    // 4. 设置数据位宽
    // 初始化时使用 1-bit 模式，后续可以协商切换到更宽的总线模式
    self.regs.ctype().write(0.into());

    // ==========================================
    // 第二阶段：DMA 与控制器复位
    // ==========================================

    // 复位内部 DMA 控制器
    // bmod (Bus Mode): 禁用 DMA 使能 并触发软件复位
    self.regs.bmod().update(|r| r.with_de(false).with_swr(true));
    // ctrl (Control): 置位 DMA 复位位，并禁用内部 DMA
    self.regs
        .ctrl()
        .update(|r| r.with_dma_reset(true).with_use_internal_dmac(false));

    // ==========================================
    // 第三阶段：SD 卡协议初始化流程
    // ==========================================

    // 1. 发送 CMD0：让 SD 卡进入空闲状态
    self.send_cmd(Command::GoIdleState);

    // 2. 发送 CMD8：发送接口条件
    // 0x1aa 是电压检查模式，用于检测卡是否支持当前电压范围以及是否为 SD 2.0 版本
    let resp = self.send_cmd(Command::SendIfCond(0x1aa)).unwrap();
    // 如果卡返回末尾字节不是 0xaa，说明卡版本不支持或电压不匹配，程序直接 panic
    assert_eq!(resp[0] & 0xff, 0xaa, "unsupported version");

    // 3. 发送 ACMD41：初始化卡并等待就绪
    // 这是一个循环过程，不断询问卡是否完成了上电初始化
    loop {
        // 发送 CMD55，告诉卡下一个命令是应用特定命令
        self.send_cmd(Command::AppCmd(0));
        // 发送 ACMD41 (SD_SEND_OP_COND)，参数包含主机支持的电压窗口和 HCS (高容量支持位)
        let resp = self.send_cmd(Command::SdSendOpCond(0x41FF_8000)).unwrap();
        let ocr = resp[0];
        // 检查 OCR 寄存器的最高位 (Bit 31)，若为 1 表示卡已上电完成，跳出循环
        if ocr & 0x8000_0000 != 0 {
            break;
        }
        // 提示 CPU 进行自旋等待，减少功耗
        core::hint::spin_loop();
    }

    // ==========================================
    // 第四阶段：获取卡信息 (CID, RCA, CSD)
    // ==========================================

    // 4. 发送 CMD2：获取所有卡的 CID (卡识别号)
    let resp = self.send_cmd(Command::AllSendCid).unwrap();
    // 使用 unsafe 的 transmute 将 4 个 u32 的原始数据直接转换为 CID 结构体
    let cid = unsafe { core::mem::transmute::<[u32; 4], Cid>(resp) };

    // 5. 发送 CMD3：获取相对卡地址
    // SD 卡会返回一个新的地址，后续通信将使用此地址而非物理地址
    let resp = self.send_cmd(Command::SendRelativeAddr).unwrap();
    // RCA 位于响应的高 16 位
    let rca = (resp[0] >> 16) & 0xffff;

    // 6. 发送 CMD9：获取 CSD (卡特定数据)
    // 包含卡的容量、速度等级等信息
    let resp = self.send_cmd(Command::SendCsd(rca << 16)).unwrap();
    let csd = unsafe { core::mem::transmute::<[u32; 4], CsdV2>(resp) };

    // 从 CSD 中解析出卡的总块数并保存
    self.num_blocks = csd.num_blocks();

    // ==========================================
    // 第五阶段：选择卡并读取 SCR 配置
    // ==========================================

    // 发送 CMD7：选中指定的卡，使其进入传输模式
    self.send_cmd(Command::SelectCard(rca << 16)).unwrap();

    // 再次发送 CMD55，准备发送应用命令
    self.send_cmd(Command::AppCmd(rca << 16)).unwrap();

    // 设置传输块大小为 8 字节，准备读取 SCR
    self.set_transaction_size(8, 8);
    let mut buf = [0u8; 512];
    // 发送 ACMD51：读取 SCR (SD 配置寄存器)
    self.send_cmd(Command::SendScr(&mut buf)).unwrap();

    // 直接从硬件 FIFO (数据缓冲区) 读取数据
    // 这里使用了指针偏移和 volatile 读取，直接操作内存地址获取数据
    let resp = unsafe {
        self.regs
            .as_raw_ptr()
            .byte_add(Self::FIFO)    // 偏移到 FIFO 寄存器位置
            .cast::<u64>()           // 转换为 u64 指针 (因为 SCR 是 64 位)
            .read_volatile()         // 执行易失性读取
    };

    // 清除中断状态
    // 读取当前中断状态寄存器，然后写回相同的值。
    // 在很多硬件设计中，"写 1 清除" (Write 1 to Clear) 是常见机制，
    // 或者写回读取到的值可以清除挂起的中断标志。
    let rintsts = self.regs.rintsts().read();
    self.regs.rintsts().write(rintsts); 
}
```

##### 命令传输：核心引擎，处理命令发送、中断等待和 FIFO 数据搬运

`send_cmd` 负责驱动与 SD 卡之间的通讯。

- **功能**: 发送命令给 SD 卡，并处理随后的数据传输和响应。这是驱动中最复杂的函数。
- **逻辑流程**:
    1. **准备阶段**: 解析命令参数，等待硬件空闲（`can_send_cmd`，如有数据传输则等待 `can_send_data`）。
    2. **发送命令**: 写入参数寄存器 (`cmdarg`) 和命令寄存器 (`cmd`)。
    3. **等待响应**: 如果命令需要响应，等待 `has_response`。
    4. **数据传输 (FIFO 处理)**:
        - 如果是**读操作** (`DataXfer::Read`): 监听接收中断，当 FIFO 有数据时，通过 `read_volatile` 读取硬件 FIFO 地址并将数据拷贝到缓冲区。
        - 如果是**写操作** (`DataXfer::Write`): 监听发送中断，当 FIFO 不满时，将缓冲区数据写入硬件 FIFO 地址。
    5. **结束处理**: 清除中断状态，如果发生错误返回 `None`，否则返回响应数据（4个 u32 数组）。

``` rust
// src/sdmmc.rs

fn send_cmd(&self, command: Command<'_>) -> Option<[u32; 4]> {
    // 1. 解构命令对象
    // 将命令拆解为：命令寄存器值、参数值、以及可选的数据传输配置
    let (cmd, arg, xfer) = command.build();
    
    // 断言检查：如果命令标记了需要数据传输，那么 xfer 必须存在，否则说明逻辑错误
    assert_eq!(cmd.data_expected(), xfer.is_some());

    // 2. 发送前的等待
    // 等待硬件准备好接收新命令
    wait_until(|| self.can_send_cmd());
    
    // 如果当前命令涉及数据传输，还需要额外等待数据通道准备好
    if cmd.data_expected() {
        wait_until(|| self.can_send_data());
    }

    // 3. 写入寄存器触发命令
    // 依次写入参数寄存器和命令寄存器，写入命令寄存器后硬件开始执行
    self.regs.cmdarg().write(arg);
    self.regs.cmd().write(cmd);

    // 等待命令被硬件处理完毕
    wait_until(|| self.can_send_cmd());

    // 4. 等待响应
    // 如果该命令需要响应（如 R1, R2 等），则等待响应有效
    if cmd.response_expect() {
        wait_until(|| self.has_response());
    }

    // 5. 处理数据传输
    // 如果存在数据传输任务，处理 FIFO 读写
    if let Some(xfer) = xfer {
        // 计算 FIFO 寄存器的内存地址
        // unsafe 用于裸指针操作，byte_add 用于偏移地址，cast 转换为 u64 指针以便按 8 字节操作
        let fifo_base = unsafe { self.regs.as_raw_ptr().byte_add(Self::FIFO) }.cast::<u64>();
        let mut offset = 0; // 记录当前读写的偏移量

        match xfer {
            // --- 数据读取流程 ---
            DataXfer::Read(buf) => {
                wait_until(|| {
                    // 读取中断状态寄存器
                    let rintsts = self.regs.rintsts().read();

                    // 如果硬件标识“接收 FIFO 数据请求”（即 FIFO 中有数据）
                    if rintsts.receive_fifo_data_request() {
                        // 只要 FIFO 中至少有 2 个单位的数据（通常指 16 字节），就继续读取
                        while self.fifo_cnt() >= 2 {
                            // 从 FIFO 偏移地址处执行易失性读取
                            let data = unsafe { fifo_base.byte_add(offset).read_volatile() };
                            // 将读取的 u64 数据转换为字节数组并拷贝到用户缓冲区
                            buf[offset..offset + 8].copy_from_slice(&data.to_le_bytes());
                            offset += 8; // 偏移量增加 8 字节
                        }
                    }

                    // 退出条件：数据传输结束 或 发生错误
                    rintsts.data_transfer_over() || rintsts.error()
                });
            }
            // --- 数据写入流程 ---
            DataXfer::Write(buf) => {
                wait_until(|| {
                    let rintsts = self.regs.rintsts().read();

                    // 如果硬件标识“发送 FIFO 数据请求”（即 FIFO 未满，可以写入）
                    if rintsts.transmit_fifo_data_request() {
                        // 硬编码的 FIFO 深度检查（120），且确保还有数据未写完
                        // 只要 FIFO 不满且数据没发完，就往里填数据
                        while self.fifo_cnt() < 120 && offset < buf.len() {
                            // 从用户缓冲区取出 8 字节转换为 u64
                            let data =
                                u64::from_le_bytes(buf[offset..offset + 8].try_into().unwrap());
                            // 执行易失性写入到 FIFO
                            unsafe { fifo_base.byte_add(offset).write_volatile(data) };
                            offset += 8;
                        }
                    }

                    // 退出条件：数据传输结束 或 发生错误
                    rintsts.data_transfer_over() || rintsts.error()
                });
            }
        }
    }

    // 6. 获取响应并清理
    // 读取响应寄存器，SD 卡的响应通常由 4 个 32 位整数组成
    let resp = self.regs.resp().read();

    // 读取并清除中断状态（写回相同值通常用于清除中断标志）
    let rintsts = self.regs.rintsts().read();
    self.regs.rintsts().write(rintsts);

    // 如果中断状态指示有错误发生，返回 None
    if rintsts.error() {
        return None;
    }

    // 成功则返回响应数据
    Some(resp)
}
```

##### 数据读写：提供给上层应用的块设备接口

`read_block` 和 `write_block` 负责了对 SD 卡的读写。

1. `read_block`
   - **功能**: 从 SD 卡读取一个数据块（通常为 512 字节）。
   - **逻辑**:
       1. 设置传输块大小为 512 字节。
       2. 发送读单块命令 (`ReadSingleBlock`)。
       3. 数据会通过 `send_cmd` 内部的 FIFO 逻辑读取到 `buf` 中。

2. `write_block`
   - **功能**: 向 SD 卡写入一个数据块（ 512 字节）。
   - **逻辑**:
       1. 设置传输块大小为 512 字节。
       2. 发送写单块命令 (`WriteSingleBlock`)。
       3. 数据会通过 `send_cmd` 内部的 FIFO 逻辑从 `buf` 写入硬件。

``` rust
// src/sdmmc.rs

/// 从 SD/MMC 卡读取单个块（扇区）。
pub fn read_block(&mut self, block: u32, buf: &mut [u8; 512]) {
    // 配置硬件传输参数：设置块大小为 512 字节，传输字节数也为 512 字节。
    // 这告诉控制器本次事务的数据规模。
    self.set_transaction_size(512, 512);
    
    // 发送“读单块”命令（对应 SD 协议的 CMD17）。
    // 传入块地址 `block` 和缓冲区 `buf`。
    // `unwrap()` 表示如果命令执行失败（例如硬件错误或超时），直接 panic，
    // 因为在简单的驱动实现中，无法恢复的 IO 错误通常没有意义继续运行。
    self.send_cmd(Command::ReadSingleBlock(block, buf)).unwrap();
}

/// 向 SD/MMC 卡写入单个块（扇区）。
pub fn write_block(&mut self, block: u32, buf: &[u8; 512]) {
    // 同样配置硬件传输参数：块大小和传输字节数均为 512 字节。
    self.set_transaction_size(512, 512);
    
    // 发送“写单块”命令（对应 SD 协议的 CMD24）。
    // 传入块地址 `block` 和数据源 `buf`。
    // 同样使用 `unwrap()` 处理潜在的发送错误。
    self.send_cmd(Command::WriteSingleBlock(block, buf)).unwrap();
}
```

### 3. 内部辅助函数

1. `can_send_cmd`
   - **功能**: 检查硬件是否准备好接收新命令。
   - **逻辑**: 读取命令寄存器，判断 `start_cmd` 位是否为假（即当前没有命令正在执行）。

2. `can_send_data`
   - **功能**: 检查数据线是否空闲。
   - **逻辑**: 读取状态寄存器，判断 `data_busy` 位是否为假。
  
3. `has_response`
   - **功能**: 检查是否收到了命令响应。
   - **逻辑**: 读取中断状态寄存器，判断 `command_done` 位是否置位。
  
4. `fifo_cnt`
   - **功能**: 获取 FIFO（先进先出队列）中的数据量。
   - **逻辑**: 读取状态寄存器中的 `fifo_count` 字段。

5. `set_transaction_size`
   - **功能**: 配置数据传输的事务大小。
   - **逻辑**:
       1. 设置块大小寄存器 (`blksiz`)。
       2. 设置字节计数寄存器 (`bytcnt`)。

``` rust
// src/sdmmc.rs

/// 检查控制器是否准备好接收新命令
fn can_send_cmd(&self) -> bool {
    // 读取命令寄存器，检查“开始命令”位。
    // 如果该位为 true，通常表示硬件正在处理上一个命令。
    // 取反 (!) 意味着：如果该位为 false（命令已发出/处理完），则返回 true（可以发送）。
    !self.regs.cmd().read().start_cmd()
}

/// 检查数据线状态是否空闲
fn can_send_data(&self) -> bool {
    // 读取状态寄存器，检查“数据忙”位。
    // SD 卡在处理数据传输时会拉低数据线，表示忙状态。
    // 取反 (!) 意味着：如果数据线不忙，则返回 true（可以传输数据）。
    !self.regs.status().read().data_busy()
}

/// 检查是否收到了命令响应
fn has_response(&self) -> bool {
    // 读取中断状态寄存器，检查“命令完成”位。
    // 如果该位为 true，说明控制器已经收到了 SD 卡的响应。
    self.regs.rintsts().read().command_done()
}

/// 获取 FIFO（数据缓冲区）中的数据量
fn fifo_cnt(&self) -> usize {
    // 读取状态寄存器中的 FIFO 计数字段。
    // 该值表示当前 FIFO 缓冲区内有多少有效数据（或剩余空间，具体取决于硬件定义）。
    // 将其转换为 usize 方便后续计算。
    self.regs.status().read().fifo_count() as usize
}

/// 配置数据传输的事务大小
fn set_transaction_size(&self, blk_size: u16, byte_cnt: u32) {
    // 设置块大小寄存器。
    // 使用 update 方法只修改 block_size 字段，保留其他位不变。
    // 通常 SD 卡的一个块是 512 字节。
    self.regs.blksiz().update(|r| r.with_block_size(blk_size));

    // 设置字节计数寄存器。
    // 定义本次传输的总字节数。
    self.regs.bytcnt().write(byte_cnt);
}
```

---

## SD 卡驱动的数据解析工具库

`Cid` 和 `CSD` 两个结构体分别定义了 SD 卡协议中两个最重要的寄存器数据结构：**CID (Card Identification)** 和 **CSD (Card Specific Data)**，是 SD 协议规格书的代码化映射。它们将底层二进制数据转换为了有意义的字段（如容量、制造商、日期），让驱动开发者无需手动解析位图，专注于逻辑开发。

在 `SdMmc` 中，驱动读取到的原始数据是 `[u32; 4]`（也就是 128 个二进制位）。如果不使用这个工具库：

- 你需要自己写极其复杂的位运算来提取信息（例如：`let mid = (raw[0] >> 24) & 0xFF`）。
- 代码极易出错且难以阅读。

使用了这个工具库后，配合 Rust 的 `transmute` (内存重解释) 或位操作库，驱动代码变得非常简洁：

```rust
// src/utils.rs

// 假设 resp 是从硬件读回的 [u32; 4]
let csd = unsafe { core::mem::transmute::<[u32; 4], CsdV2>(resp) };
// 现在你可以直接调用：
let capacity = csd.num_blocks(); // 直接拿到容量
```

### 1. Cid：卡身份识别寄存器

CID 就像是 SD 卡的“身份证”或“产品铭牌”。每个 SD 卡出厂时都会被写入一个唯一的 CID。

**`Cid` 结构定义**：

- 它是一个 128 位的数据结构 (`u128`)。
- 使用 `bitfield` 宏将这 128 位精确映射到协议定义的各个字段：
  - `mid`: 制造商 ID (如 SanDisk, Kingston 等的代码)。
  - `oid`: OEM/应用 ID。
  - `pnm`: 产品名称 (Product Name，如 "SD16G")。
  - `prv`: 产品版本 (Product Revision，由硬件版本和固件版本组成)。
  - `psn`: 产品序列号 (Product Serial Number，这是每张卡唯一的)。
  - `mdt`: 制造日期 (Manufacturing Date)。
  - `crc`: 校验和。

**`Cid` 辅助结构**：

- `ProductRevision`：解析版本号，格式化为 "硬件版本.固件版本" (如 1.0)。
- `ManufacturingDate`：解析日期。注意代码中有一个细节：`self.year() as u32 + 2000`，这说明协议中的年份是以 2000 年为基准的偏移量。

``` rust
// src/utils.rs

/// 定义 CID (Card Identification) 寄存器的位域结构。
/// 该结构体用于解析 SD 卡发送回来的 128 位识别数据。
/// 
/// 属性说明：
/// - `u128`: 底层数据存储类型为 128 位无符号整数，正好对应 CID 寄存器的总长度。
/// - `order = Msb`: 位顺序为“最高有效位优先”，即位 127 是第一个字段。
/// - `debug = false`: 不自动生成 Debug trait 的实现（可能是为了自定义输出或避免宏冲突）。
#[bitfield(u128, order = Msb, debug = false)]
pub struct Cid {
    /// Manufacturer ID (MID): 制造商 ID
    /// 由 SD 协会分配给各个制造商，占用 8 位。
    pub mid: u8,

    /// OEM/Application ID (OID): OEM/应用 ID
    /// 标识卡的品牌或应用，占用 16 位。
    pub oid: u16,

    /// Product name (PNM): 产品名称
    /// 虽然类型是 u64，但通过 `#[bits(40)]` 显式指定只占用 40 位（通常对应 5 个 ASCII 字符）。
    #[bits(40)]
    pub pnm: u64,

    /// Product Revision (PRV): 产品修订版本
    /// 占用 8 位。类型为自定义的 `ProductRevision`，通常高 4 位代表主版本，低 4 位代表次版本。
    #[bits(8)]
    pub prv: ProductRevision,

    /// Product Serial Number (PSN): 产品序列号
    /// 占用 32 位，用于唯一识别每一张卡。
    pub psn: u32,

    /// Manufacturing Date (MDT): 生产日期
    /// 占用 16 位。类型为自定义的 `ManufacturingDate`，通常包含年份和月份信息。
    #[bits(16)]
    pub mdt: ManufacturingDate,

    /// CRC7 checksum: CRC7 校验和
    /// 占用 7 位，用于校验 CID 内容的正确性。
    #[bits(7)]
    pub crc: u8,

    /// 未命名字段：通常代表保留位或结束位。
    /// 在 SD 卡规范中，CID 的最后一位（Bit 0）通常为 '1'（保留位）。
    /// 使用 `bool` 类型正好占用 1 位。
    __: bool,
}

/// 产品修订版本结构体。
/// 对应 SD 卡 CID 寄存器中的 PRV 字段，占用 8 位。
///
/// 属性说明：
/// - `u8`: 底层数据为 8 位无符号整数。
/// - `order = Msb`: 位顺序为最高有效位优先，意味着结构体中定义的第一个字段位于字节的高 4 位。
#[bitfield(u8, order = Msb, debug = false)]
pub struct ProductRevision {
    /// Hardware Revision: 硬件版本号
    /// 占用 4 位。由于是 MSB 顺序，这对应字节的高 4 位（Bits 7-4）。
    #[bits(4)]
    pub hwrev: u8,

    /// Firmware Revision: 固件版本号
    /// 占用 4 位。这对应字节的低 4 位（Bits 3-0）。
    #[bits(4)]
    pub fwrev: u8,
}

/// 生产日期结构体。
/// 用于解析 SD 卡 CID 寄存器中的 MDT (Manufacturing Date) 字段，占用 16 位。
///
/// 属性说明：
/// - `u16`: 底层数据为 16 位无符号整数。
/// - `order = Msb`: 位顺序为最高有效位优先。
#[bitfield(u16, order = Msb, debug = false)]
pub struct ManufacturingDate {
    /// 保留位
    /// 占用 4 位。由于是 MSB 顺序，这对应 16 位数据的高 4 位（Bits 15-12）。
    /// 在 SD 卡规范中，这部分通常保留未使用。
    #[bits(4)]
    __: u8,

    /// Manufacture Date Code - Year: 制造年份
    /// 类型为 u8，未显式指定 bits，因此默认占用 8 位。
    /// 对应 Bits 11-4。
    /// 注意：SD 卡规范中通常以 2000 年为基准，例如值 0 代表 2000 年。
    pub year: u8,

    /// Manufacture Date Code - Month: 制造月份
    /// 占用 4 位。对应 Bits 3-0。
    /// 有效范围通常为 1-12。
    #[bits(4)]
    pub month: u8,
}
```

### 2. SD 卡特定数据寄存器 (版本 2)

**CSD** 包含了卡的性能参数和容量信息。版本 2 (CSD version 2.0) 专门用于描述 **SDHC (High Capacity)** 和 **SDXC** 卡（即容量大于 2GB 的卡）的特征。

**``CsdV2` 结构定义**：

- 同样是 128 位的数据。
- 包含了大量硬件特性字段：
  - `taac`, `nsac`, `tran_speed`: 定义了卡的数据传输速度和时间参数。
  - `ccc`: 卡支持的命令类别。
  - `read_bl_len`, `write_bl_len`: 读写块的最大长度。
  - `erase_blk_en`: 是否支持块擦除。

**核心方法：`num_blocks()`**

- 这是驱动中用来获取 SD 卡容量的关键代码。
- 在 CSD V2 标准中，`c_size` 字段（22位）表示卡的大小单位。公式 `(c_size + 1) * 1024` 计算出的是卡有多少个 512 字节的块。
- 这使得驱动可以知道 SD 卡到底有多大（比如 8GB, 16GB 等）。

``` rust
// src/utils.rs

/// 卡特定数据 结构体，版本 2 (对应 SDHC/SDXC 卡)。
/// CSD 寄存器包含关于卡的操作条件、数据格式、容量等信息。
/// 总长度为 128 位。
#[bitfield(u128, order = Msb)]
pub struct CsdV2 {
    /// CSD 结构版本
    /// 对于 CSD 版本 2.0（高容量卡），此字段值应为 1。
    #[bits(2)]
    pub csd_structure: u8,
    
    /// 保留位
    #[bits(6)]
    __: u8,

    /// 数据读取访问时间 1 (TAAC)
    /// 表示读取数据的异步访问时间（虽然在高容量卡中通常不使用此值计算时序）。
    pub taac: u8,

    /// 数据读取访问时间 2 (NSAC)
    /// 表示在 CLK 周期内的读取访问时间。
    pub nsac: u8,

    /// 最大数据传输速率
    /// 定义卡支持的最大传输速率。
    pub tran_speed: u8,

    /// 卡命令类 (CCC)
    /// 占用 12 位，是一个位图，指示卡支持哪些命令类。
    #[bits(12)]
    pub ccc: u16,

    /// 最大读取块长度
    /// 通常为 9 (表示 2^9 = 512 字节)。
    #[bits(4)]
    pub read_bl_len: u8,

    /// 是否允许读部分块
    pub read_blk_partial: bool,

    /// 写块是否未对齐
    /// 如果为真，表示写入操作可以在物理块边界之间进行。
    pub write_blk_misaligned: bool,

    /// 读块是否未对齐
    pub read_blk_misaligned: bool,

    /// 是否实现了 DSR (驱动阶段寄存器)
    pub dsr_imp: bool,

    /// 保留位
    #[bits(6)]
    __: u8,

    /// 设备大小 (C_SIZE)
    /// 这是版本 2 中最重要的字段，用于计算卡的总容量。
    /// 占用 22 位。
    #[bits(22)]
    pub c_size: u32,

    /// 保留位
    __: bool,

    /// 是否启用擦除单块
    /// 定义是否可以擦除单个块。
    pub erase_blk_en: bool,

    /// 擦除扇区大小
    /// 定义擦除操作的最小粒度（以块为单位）。
    #[bits(7)]
    pub sector_size: u8,

    /// 写保护组大小
    #[bits(7)]
    pub wp_grp_size: u8,

    /// 是否启用写保护组
    pub wp_grp_enable: bool,

    /// 保留位
    #[bits(2)]
    __: u8,

    /// 写速度因子
    /// 定义写操作的典型编程时间倍率。
    #[bits(3)]
    pub r2w_factor: u8,

    /// 最大写入块长度
    #[bits(4)]
    pub write_bl_len: u8,

    /// 是否允许写部分块
    pub write_blk_partial: bool,

    /// 保留位
    #[bits(5)]
    __: u8,

    /// 文件格式组
    pub file_format_grp: bool,

    /// 复制标志
    /// 表示内容是否已复制（即原始内容已被修改）。
    pub copy: bool,

    /// 永久写保护
    /// 一旦设置，卡将被永久锁定为只读，不可逆转。
    pub perm_write_protect: bool,

    /// 临时写保护
    /// 可以通过命令清除的写保护。
    pub tmp_write_protect: bool,

    /// 文件格式
    #[bits(2)]
    pub file_format: u8,

    /// 保留位
    #[bits(2)]
    __: u8,

    /// CRC 校验和
    #[bits(7)]
    pub crc: u8,

    /// 保留位 (通常为结束位)
    __: bool,
}

impl CsdV2 {
    /// 计算并返回卡的总块数。
    /// 
    /// 计算公式根据 SD 卡物理层简化规范版本 2.0：
    /// 内存容量 = (C_SIZE + 1) * 512K 字节
    /// 因为一个块的大小为 512 字节，所以：
    /// 总块数 = (C_SIZE + 1) * (512 * 1024) / 512
    ///        = (C_SIZE + 1) * 1024
    pub fn num_blocks(&self) -> u64 {
        (self.c_size() as u64 + 1) * 1024
    }
}
```

---

## 数据流

1. **初始化**：驱动执行完整的卡初始化序列，包括：
    - 时钟复位和配置（400kHz 初始速度）
    - 卡检测和功能查询
    - CID/CSD 寄存器读取
    - 卡选择
2. **块操作**：读/写操作使用：
    - 通过命令寄存器传输命令
    - 基于 FIFO 的数据传输（每块 512 字节）
    - 轮询完成状态

---

## 读写执行细节

### 初始化流程

1. **时钟启动** (`sdmmc::init`)
    - 禁用 SD 时钟 (`ClkEna`) 并发出伪 `ResetClock` 命令以刷新主机控制器状态。
    - 编程 `ClkDiv` 使卡看到强制要求的 400kHz 启动时钟，然后重新启用时钟并将数据总线宽度锁定为 1 位 (`CType`)。
2. **控制器复位与卡探测**
    - 复位 DMA/FIFO 控制路径 (`Ctrl`, `BMod`) 以清除陈旧的传输，并将主机设置为轮询模式。
    - 驱动卡进入空闲状态 (`Command::GoIdleState`)，验证电压和模式回显 (`Command::SendIfCond`)，并重复发出 ACMD41 握手 (`Command::AppCmd` + `Command::SdSendOpCond`)，直到 OCR 忙位清除，这完全镜像了 SD 物理层规范。
3. **卡元数据捕获**
    - 通过 `Command::AllSendCid` 和 `Command::SendCsd` 读取 `CID`/`CSD`；原始 128 位响应由 `utils::Cid` 和 `utils::CsdV2` 解析，它们公开制造商 ID、产品名称和容量公式 $N_{blocks} = (C\_SIZE + 1) \times 1024$。
    - 选择卡 (`Command::SelectCard`)，发出 `AppCmd(rca)` 后跟 `SendScr` 以发现支持的总线宽度，并将总块数缓存在 `SdMmc::num_blocks` 中。

### 单块读取路径 (`SdMmc::read_block`)

1. 通过 `set_transaction_size(512, 512)` 配置传输几何形状（编程 `BLKSIZ` 和 `BYTCNT`）。
2. 构建一个 `Command::ReadSingleBlock`，设置 `data_expected = 1` 并将 `DataXfer::Read` 缓冲区切片连接到 FIFO 处理程序。
3. `send_cmd` 等待 `Cmd.start_cmd` 清除，写入 `CMDARG = block` 以及 `CMD` 寄存器字段，然后轮询 `RIntSts` 以获取 `receive_fifo_data_request`。
4. 每次 FIFO 请求从 `base + 0x200` 排空多达八个字节（64 位），直接复制到调用者的 512 字节缓冲区中，直到 `data_transfer_over` 断言。
5. 清除中断状态位并将填充的缓冲区返回给调用者。

### 单块写入路径 (`SdMmc::write_block`)

1. 与读取路径相同的尺寸准备。
2. 发出 `Command::WriteSingleBlock`，这会翻转 `Cmd` 寄存器中的 `read_write` 位，以便控制器将事务视为主机到卡的突发传输。
3. 在每次 `transmit_fifo_data_request` 时，驱动程序将 64 位块从用户缓冲区推入 FIFO，直到缓冲区排空或 FIFO 报告 120 个条目（控制器硬限制）。
4. 轮询直到 `data_transfer_over` 或出现错误标志，然后清除 `RIntSts`。
