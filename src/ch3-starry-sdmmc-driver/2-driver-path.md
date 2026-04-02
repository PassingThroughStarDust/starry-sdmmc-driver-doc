# StarryOS 驱动调用路径

> 结论先行：StarryOS 并不在 `kernel/` 里直接实现 SD 协议栈，而是复用 ArceOS 的驱动框架 `axdriver`，并通过 `axdriver_block` 提供两条 

SD 相关块设备实现：

> - 通用 `sdmmc`：`axdriver_block::sdmmc::SdMmcDriver`（依赖 `simple-sdmmc`）
> - 树莓派 `bcm2835-sdhci`：`axdriver_block::bcm2835sdhci::SDHCIDriver`（依赖 `bcm2835-sdhci`）

---

## 1. 代码入口总览（从 StarryOS 到 SD 驱动）

### 1.1 StarryOS 启动时如何拿到“块设备”

- **设备初始化总入口**：`arceos/modules/axruntime/src/lib.rs`
  - 在 `axruntime` 初始化流程中，调用 `axdriver::init_drivers()` 探测设备
  - 然后（启用 `fs` 时）调用 `axfs::init_filesystems(all_devices.block)` 把块设备交给文件系统子系统

对应代码片段（逻辑顺序）：

- `axruntime`：`axdriver::init_drivers()` → `axfs::init_filesystems(...)`
  - 位置：`arceos/modules/axruntime/src/lib.rs`

### 1.2 ArceOS 驱动框架如何选择“当前块设备驱动”

- **驱动框架顶层**：`arceos/modules/axdriver/src/lib.rs`
  - `init_drivers()` 返回 `AllDevices`（按类别组织：block/net/display/...）
  - `AllDevices::probe()` 会：
    1) 调用 `for_each_drivers!` 遍历“被 feature 选中的驱动”
    2) 对每个驱动调用 `DriverProbe::probe_global()` 或总线探测（MMIO/PCI）

- **驱动选择机制**：`arceos/modules/axdriver/build.rs`
  - `build.rs` 会根据 cargo features 生成形如 `cfg(block_dev = "sdmmc")` 的编译期开关
  - 然后 `for_each_drivers!` 宏（`arceos/modules/axdriver/src/macros.rs`）按 `cfg(block_dev = "...")` 把对应 driver 类型“喂”给 `AllDevices::probe()`

**关键点**：

- **非 dyn 模式**（默认静态模型）：每类设备最多选中一个实现（例如 block 只能选一个：sdmmc / bcm2835-sdhci / virtio-blk / ...）
- **dyn 模式**（`axfeat/driver-dyn`）：block 设备是 `Box<dyn BlockDriverOps>`，理论上可支持多个实例

---

## 2. 分层设计：从 trait 到具体 SD 实现

为了把“SD 驱动”讲清楚，需要先明确 ArceOS 采用的分层：

### 2.1 统一块设备接口：`axdriver_block::BlockDriverOps`

- 代码位置：`~/.cargo/git/checkouts/axdriver_crates-*/axdriver_block/src/lib.rs`
- 核心 trait：
  - `num_blocks(&self) -> u64`
  - `block_size(&self) -> usize`
  - `read_block(&mut self, block_id: u64, buf: &mut [u8]) -> DevResult`
  - `write_block(&mut self, block_id: u64, buf: &[u8]) -> DevResult`
  - `flush(&mut self) -> DevResult`

**语义约束**（由接口文档 + 上层使用方式共同决定）：

- `read_block/write_block` 允许一次读写多个连续块（通过 `buf.len()` 大于 `block_size()` 实现）。
- 上层（例如 `axfs`）通常要求：
  - `block_size()` 是 2 的幂（`axfs::disk::SeekableDisk::new()` 中有 `is_power_of_two()` 断言）
  - 对齐/长度正确，否则返回 `DevError::InvalidParam`

### 2.2 设备类别统一类型：`AxBlockDevice`

`AxBlockDevice` 的具体定义取决于是否启用 `dyn`：

- `dyn` 模式：`AxBlockDevice = Box<dyn BlockDriverOps>`
  - 位置：`arceos/modules/axdriver/src/structs/dyn.rs`

- 静态模式：`AxBlockDevice` 直接是某个具体 driver 类型别名（由宏生成）
  - 注册宏：`register_block_driver!`
  - 位置：`arceos/modules/axdriver/src/macros.rs`

这层统一类型的意义：

- 上层子系统（文件系统 `axfs`、网络 `axnet` 等）**只关心统一接口**，无需知道底层是 SD、VirtIO 还是 AHCI。

---

## 3. SD 相关的两条实现路径

### 3.1 通用 SDMMC：`axdriver_block::sdmmc::SdMmcDriver`

- 文件：`~/.cargo/git/checkouts/axdriver_crates-*/axdriver_block/src/sdmmc.rs`
- 依赖：`simple-sdmmc`（见 `axdriver_block/Cargo.toml` 的 feature `sdmmc = ["dep:simple-sdmmc"]`）

#### 3.1.1 驱动对象与初始化

- 结构体：
  - `pub struct SdMmcDriver(SdMmc);`
- 初始化：
  - `pub unsafe fn new(base: usize) -> Self`

**功能 ↔ 代码对应**：

- “绑定控制器寄存器基址” → `SdMmcDriver::new(base)`
  - 这里 `unsafe` 的原因：调用者必须保证 `base` 指向有效寄存器映射，并且没有并发访问同一硬件。

#### 3.1.2 块大小与容量

- `block_size()` → `SdMmc::BLOCK_SIZE`（通常为 512B）
- `num_blocks()` → `self.0.num_blocks()`

#### 3.1.3 读写路径：对齐检查 + 多块循环

- `read_block(block_id, buf)`：
  - 使用 `buf.as_chunks_mut::<{ SdMmc::BLOCK_SIZE }>()`
  - 如果存在 `remainder`（长度不是块大小整数倍）→ `Err(DevError::InvalidParam)`
  - 否则对每个块调用 `self.0.read_block(block_id + i, block)`

- `write_block(block_id, buf)`：
  - 同样使用 `as_chunks::<{ SdMmc::BLOCK_SIZE }>()` 做长度检查
  - 循环调用 `self.0.write_block(block_id + i, block)`

**注意点（实现细节）**：

- 当前封装层没有从 `simple-sdmmc` 传播更细粒度错误（`read_block/write_block` 调用点未处理 `Result`），因此 `DevResult` 通常只会在参数不合法时返回错误。
- `flush()` 当前实现是空操作 `Ok(())`。

#### 3.1.4 ArceOS 侧如何把它“注册成块设备”

- 驱动探测与实例化：`arceos/modules/axdriver/src/drivers.rs`
  - `impl DriverProbe for SdMmcDriver { fn probe_global() -> Option<AxDeviceEnum> { ... } }`
  - 调用：
    - `axconfig::devices::SDMMC_PADDR`（控制器物理地址）
    - `axhal::mem::phys_to_virt(...)`（映射到虚拟地址）
    - `axdriver_block::sdmmc::SdMmcDriver::new(virt_base)`

对应功能：

- “从平台配置拿到 SDMMC 控制器地址并完成 MMIO 映射”
- “构造块设备驱动实例并加入 `AllDevices.block` 容器”

#### 3.1.5 `simple-sdmmc`：协议/寄存器层初始化与单块读写

上面的 `SdMmcDriver` 只是 ArceOS 的块设备适配层，真正的 SD 初始化、命令发送、FIFO 数据搬运都在 git 依赖 `simple-sdmmc` 中：

- 入口类型：`simple_sdmmc::SdMmc`
  - 位置：`~/.cargo/git/checkouts/simple-sdmmc-*/src/sdmmc.rs`

**(1) 初始化顺序**：

`SdMmc::new(base)` 会立即调用 `init()`，其核心步骤与常见 SD 规范流程对应如下：

- 时钟复位与低速初始化频率（400kHz）
  - `regs.clkena().write(ClkEna::new()); send_cmd(ResetClock)`
  - `regs.clkdiv().write(...clk_divider0(4)); regs.clkena().write(...cclk_enable(1)); send_cmd(ResetClock)`

- 卡初始化命令序列（典型 SD v2.x 路径）
  - `CMD0`：`send_cmd(GoIdleState)`
  - `CMD8`：`send_cmd(SendIfCond(0x1aa))` 并检查回显 `0xaa`（否则 `assert!` 直接中止）
  - `ACMD41`：循环 `send_cmd(AppCmd(0))` + `send_cmd(SdSendOpCond(0x41FF_8000))`，直到 OCR 的 busy 位（`0x8000_0000`）置位
  - `CMD2`：`send_cmd(AllSendCid)` 读取 CID
  - `CMD3`：`send_cmd(SendRelativeAddr)` 获取 RCA
  - `CMD9`：`send_cmd(SendCsd(rca<<16))` 读取 CSD，并由 `CsdV2::num_blocks()` 计算容量
  - `CMD7`：`send_cmd(SelectCard(rca<<16))` 选卡
  - `ACMD51`：`send_cmd(AppCmd(rca<<16))` + `send_cmd(SendScr(&mut buf))` 读取 SCR（当前主要用于打印支持的 bus width）

**设计含义**：

- 这是一个**同步轮询（polling）**模型：通过 `wait_until(...)` 自旋等待控制器状态位变化。
- 错误处理当前偏“硬”：很多关键步骤使用 `unwrap()` / `assert_eq!()`；初始化失败通常会直接 panic，而不是返回 `DevError` 给上层。

**(2) 命令发送与数据搬运**：

- `send_cmd(Command)`：
  - 位置：`simple-sdmmc/src/sdmmc.rs`
  - 做的事情：
    1) 等待 `can_send_cmd/can_send_data`
    2) 写 `cmdarg` 与 `cmd`
    3) 等待响应（如需）
    4) 若携带 `DataXfer`，则在 `RXDR/TXDR` 触发时从 FIFO（固定偏移 `0x200`）按 `u64` 读/写数据
    5) 读取 `rintsts` 判断错误并清除中断状态

**(3) 单块读写**：

- `SdMmc::read_block(block, buf: &mut [u8;512])`
  - `set_transaction_size(512,512)`
  - `send_cmd(ReadSingleBlock(block, buf))`

- `SdMmc::write_block(block, buf: &[u8;512])`
  - `set_transaction_size(512,512)`
  - `send_cmd(WriteSingleBlock(block, buf))`

这也解释了为什么 `axdriver_block::sdmmc::SdMmcDriver` 选择在适配层用循环把“多块请求”拆成多次“单块命令”。

---

### 3.2 树莓派 SD 卡：`axdriver_block::bcm2835sdhci::SDHCIDriver`

- 文件：`~/.cargo/git/checkouts/axdriver_crates-*/axdriver_block/src/bcm2835sdhci.rs`
- 依赖：`bcm2835-sdhci`（见 `axdriver_block/Cargo.toml`）

#### 3.2.1 初始化：`try_new()`

- 结构体：`pub struct SDHCIDriver(EmmcCtl);`
- 初始化：
  - `pub fn try_new() -> DevResult<SDHCIDriver>`
  - 内部创建 `EmmcCtl::new()` 并调用 `init()`

功能对应：

- “初始化 BCM2835 eMMC/SDHCI 控制器（时钟/复位/卡识别/基本寄存器配置等）” → `EmmcCtl::init()`
- 成功会打印 `BCM2835 sdhci: successfully initialized`

#### 3.2.2 读写：长度 + `u32` 对齐检查

`SDHCIDriver` 对 buffer 的要求比通用 `sdmmc` 更严格：

- `read_block(block_id, buf)`：
  - `buf.len() < BLOCK_SIZE` → `InvalidParam`
  - `buf.align_to_mut::<u32>()` 必须没有前后缀（即按 4 字节对齐）
  - 调用 `self.0.read_block(block_id, 1, aligned_buf)`

- `write_block(block_id, buf)`：
  - `buf.len() < BLOCK_SIZE` → 当前实现返回 `Io`（更像是参数错误，但保持与现有代码一致）
  - `buf.align_to::<u32>()` 需要 4 字节对齐
  - 调用 `self.0.write_block(block_id, 1, aligned_buf)`

错误映射：

- `SDHCIError` → `DevError`（见 `deal_sdhci_err()`）

#### 3.2.3 ArceOS 侧注册

- 探测入口：`arceos/modules/axdriver/src/drivers.rs`
  - `BcmSdhciDriver::probe_global()` 调用 `SDHCIDriver::try_new()`
  - 成功后 `map(AxDeviceEnum::from_block)`

#### 3.2.4 `bcm2835-sdhci`：SDHCI 命令表 + FIFO/寄存器搬运

`SDHCIDriver` 内部包了一层 `bcm2835_sdhci::Bcm2835SDhci::EmmcCtl`：

- 关键方法位置：`~/.cargo/git/checkouts/bcm2835-sdhci-*/src/Bcm2835SDhci.rs`
  - `EmmcCtl::init()`：调用 `sd_card_init()`，成功返回 0
  - `EmmcCtl::read_block(block_no, count, buf: &mut [u32])`
  - `EmmcCtl::write_block(block_no, count, buf: &[u32])`
  - `EmmcCtl::get_block_num()/get_block_size()`：被 `axdriver_block` 用于实现 `num_blocks()/block_size()`

1. SDHC/标准容量差异处理
    - `read_block/write_block` 都会先检查 `card_supports_sdhc`：
    - 若不支持 SDHC，则把 `block_no *= 512`（即把“块号”转为“字节地址”）

2. 多块与重试
    - `count > 1` 时选择 `READ_MULTIPLE_BLOCK/WRITE_MULTIPLE_BLOCK`，否则单块命令。
    - 内部包含 `for retry in 0..3` 的重试框架；失败会清 `card_rca = 0` 并返回 `SDHCIError::Io`。

3. 数据搬运
    - 通过轮询 `INTERRUPT` 寄存器的 `BUFFER_READ_READY/BUFFER_WRITE_READY` 位（示例代码中分别是 `1<<5` / `1<<4`）
    - 每块数据按 `u32` 从/向 `DATA` 寄存器搬运 `block_size/4` 次

这也解释了 `axdriver_block::bcm2835sdhci::SDHCIDriver` 在适配层要求 `buf` 必须能 `align_to::<u32>()`：底层接口就是以 `u32` slice 读写。

---

## 4. 配置与特性开关：怎样“在 StarryOS 里用上 SD 驱动”

### 4.1 StarryOS 顶层 feature：VisionFive2 使用 `driver-sdmmc`

- 位置：`Cargo.toml`（本仓库根目录）
- feature：
  - `vf2 = ["dep:axplat-riscv64-visionfive2", "axfeat/driver-sdmmc"]`

功能对应：

- “在 VF2 平台构建时启用 ArceOS 的 SDMMC 块设备驱动”

### 4.2 ArceOS feature 汇总：`axfeat`

- 位置：`arceos/api/axfeat/Cargo.toml`
- SD 相关 feature：
  - `driver-sdmmc = ["axdriver?/sdmmc"]`
  - `driver-bcm2835-sdhci = ["axdriver?/bcm2835-sdhci"]`

说明：

- 这层的目的是把“上层选择项”集中在 `axfeat`，最终传递到 `axdriver`，再传递到 `axdriver_block`。

### 4.3 `axdriver` build.rs 生成的 cfg：`cfg(block_dev = "...")`

- 位置：`arceos/modules/axdriver/build.rs`
- `BLOCK_DEV_FEATURES` 列表包含：`["ahci", "ramdisk", "sdmmc", "bcm2835-sdhci", "virtio-blk"]`

功能对应：

- “从 features 推导出本次编译选择的 block driver 类型”
- “让 `for_each_drivers!` 宏在编译期只遍历被选中的驱动”

### 4.4 SDMMC 控制器地址来自哪里：`axconfig` + 配置 TOML

- 配置项：`sdmmc-paddr`
  - 位置示例：`arceos/configs/dummy.toml` 的 `[devices] sdmmc-paddr = 0`

- 代码侧引用：`axconfig::devices::SDMMC_PADDR`
  - 位置：`arceos/modules/axdriver/src/drivers.rs`（`SdMmcDriver::probe_global()`）

补充：

- `axconfig` 通过 `axconfig_macros::include_configs!` 在编译期把 TOML 映射为常量模块（见 `arceos/modules/axconfig/src/lib.rs`）。
- 运行时可通过环境变量 `AX_CONFIG_PATH` 指定配置文件路径，否则 fallback 到 `../../configs/dummy.toml`。

---

## 5. “读写调用链”拆解：从文件系统到 SD 控制器

这一节把“上层读文件/写文件”最终如何落到 `read_block/write_block` 讲清楚。

### 5.1 文件系统初始化：选择哪块盘

- 入口：`arceos/modules/axfs/src/lib.rs`：
  - `init_filesystems(mut block_devs: AxDeviceContainer<AxBlockDevice>)`
  - `let dev = block_devs.take_one().expect("No block device found!");`
  - `fs::new_default(dev)` 根据 feature 选择 ext4 或 fat

功能对应：

- “从已探测的块设备集合里选一个作为默认根文件系统”

注意：

- `take_one()` 是 `pop()` 语义（见 `arceos/modules/axdriver/src/structs/mod.rs`），因此如果将来启用 `dyn` 并存在多个 block 设备，**实际选择哪个会受探测/插入顺序影响**。

### 5.2 `SeekableDisk`：把“字节读写”转成“块读写”

- 位置：`arceos/modules/axfs/src/disk.rs`
- 类型：`pub struct SeekableDisk { dev: AxBlockDevice, ... }`

核心行为：

- `read(&mut self, buf: &mut [u8])`：
  - offset 非 0 时先读一个块到 `read_buffer` 再拷贝部分数据
  - 当剩余 buf 足够容纳整块时，直接调用 `dev.read_block(self.block_id, aligned_slice)` 一次读多块

- `write(&mut self, buf: &[u8])`：
  - offset 非 0 的部分写使用“读-改-写”（先把块读到 `write_buffer`，再修改部分，再在块边界 flush）
  - 整块部分直接 `dev.write_block(self.block_id, slice)`

功能对应：

- “屏蔽块设备的对齐限制，使上层 FS 可以按任意字节粒度读写文件”
- “保证非整块写不会破坏同一块内的其他数据（RMW）”

### 5.3 最终落到 SD 驱动的 `read_block/write_block`

当底层块设备是 SD 时，最终会走到：

- 通用 SDMMC：`axdriver_block::sdmmc::SdMmcDriver::{read_block, write_block}`
- 树莓派：`axdriver_block::bcm2835sdhci::SDHCIDriver::{read_block, write_block}`

因此，可以把全链路简化为：

1) `axruntime`：`axdriver::init_drivers()` 探测出 block device
2) `axfs`：选择一个 `AxBlockDevice` 作为根 FS
3) `SeekableDisk`：把字节读写转为块读写
4) SD driver：执行真正的块读写
5) 外部库：`simple-sdmmc` 或 `bcm2835-sdhci` 完成协议/寄存器序列

---

## 6. 平台与构建示例（与驱动选择对应）

### 6.1 树莓派 4：启用 BCM2835 SDHCI

ArceOS README 给出的例子：

- 文件：`arceos/README.md`
- 命令示例：
  - `make MYPLAT=axplat-aarch64-raspi SMP=4 A=examples/shell FEATURES=page-alloc-4g,driver-bcm2835-sdhci BUS=mmio`

功能对应：

- `FEATURES` 中 `driver-bcm2835-sdhci` → `axfeat/driver-bcm2835-sdhci` → `axdriver/bcm2835-sdhci` → `axdriver_block/bcm2835-sdhci`

### 6.2 VisionFive2：启用通用 SDMMC

- 文件：根目录 `Cargo.toml`
- feature：`vf2` → `axfeat/driver-sdmmc`

功能对应：

- 最终编译时会让 `axdriver` 走 `cfg(block_dev = "sdmmc")` 路径，并在 `probe_global()` 中从 `axconfig::devices::SDMMC_PADDR` 获取控制器地址。
