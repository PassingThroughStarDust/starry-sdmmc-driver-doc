<!-- markdownlint-disable MD033 -->
# Synopsys DesignWare SD/MMC 控制器介绍

## DW-MSHC 概述

根据[StarFive Linux 源码](https://github.com/starfive-tech/linux/blob/visionfive/drivers/mmc/host/dw_mmc-starfive.c)，JH7110的SD卡控制器使用的是 DW-MSHC（Mobile Storage Host Controller），是 Synopsys 提供的一款 **SD/eMMC/SDIO 主机控制器 IP 核**，通常被称为 **DWC_mshc**。  
它本质上是一个符合 SD Host Controller 标准规范的存储/SDIO 主机控制器，用于在 SoC 中连接：

- eMMC 设备
- SD/MMC 卡
- SDIO 设备（如 Wi‑Fi、蓝牙等）

在 Linux 内核文档中，其标准 compatible 字符串为：

``` text
compatible = "snps,dw-mshc";
```

---

## DW-MSHC 在系统中的位置与典型用途

从系统视角看，DW-MSHC 位于：

- **CPU / 总线侧**：通过 AXI/AHB 等总线与 CPU、DMA 引擎交互。
- **设备侧**：通过 SD/eMMC/SDIO 总线与外设卡或 eMMC 芯片通信。
  
典型用途：

- **手机 / 移动 SoC**：RK3288、RK3399、RV1126 等大量 [Rockchip SoC](https://github.com/mopplayer/Firefly-RK3288-Kernel-With-Mali764/blob/master/Documentation/devicetree/bindings/mmc/rockchip-dw-mshc.txt) 使用 DW-MSHC 作为 eMMC/SD 控制器。
- **车载 MCU**：Infineon AURIX TC3xx 系列把 DWC_mshc 作为 SD/eMMC 接口模块，用于车载刷写（SOTA）、数据记录等。
- **通用 SoC**：Altera SoCFPGA、Samsung Exynos、ZTE ZX 等也都在各自 SoC 中集成并扩展了 DW-MSHC。

---

## 3. 主要特性概览

### 3.1 协议与标准

根据 [Synopsys 官方目录](https://www.synopsys.com/dw/ipdir.php?c=dwc_mshc) 与 [Infineon 文档](https://www.infineon.com/assets/row/public/documents/10/56/infineon-aurix-sd-and-emmc-interface-training-en.pdf?fileId=5546d462766cbe86017690029417063a)，DWC_mshc 支持：

- **协议标准**：
  - SD Host Controller Standard Specification Version 4.20
  - SD Physical Layer Specification Version 5.00
  - eMMC 5.1（JESD84‑B51）
  - SDIO Specification Version 4.10
- 支持：
  - SD/MMC 卡（标准容量、高容量、扩展容量）
  - eMMC 设备
  - SDIO 卡（如 Wi‑Fi、蓝牙等）

### 3.2 DMA 能力

Infineon AURIX 培训文档明确指出：**DWC_mshc 内部集成 DMA 引擎**，用于系统内存与卡之间的数据搬运：

- **SDMA（Single Operation DMA）**：适合短数据传输，一次 SDMA 操作执行一条 SD 命令。
- **ADMA2（Advanced DMA‑2）**：支持 scatter‑gather，适合大块、长数据传输。
- **ADMA3（Advanced DMA‑3）**：在 ADMA2 基础上支持“一次操作执行多条读写命令”，进一步提升效率。

### 3.3 数据通路与 FIFO

- 内部 **FIFO** + 可配置 FIFO 深度（`fifo-depth` 属性）。
- 支持多槽（`num-slots`），每个槽可独立配置总线宽度、卡检测等。
- AURIX 实现中，内部配置为 **2 × 512 Bytes 双缓冲**，用于数据传输。

### 3.4 时钟、电源与电压切换

- 设备树中通过 `clocks`/`clock-names` 区分：
  - **BIU（Bus Interface Unit）时钟**
  - **CIU（Card Interface Unit）时钟**
- `clock-frequency` 指定 CIU 时钟频率，驱动可据此调整输出给卡的时钟。
- 通过 `vmmc-supply` 等属性连接卡供电电源，支持电压切换（1.8V/3.3V）流程（具体实现依赖 SoC）。

### 3.5 中断与错误处理

- 支持命令/数据相关的中断：
  - 状态中断（如 DMA 传输完成）
  - 错误中断（超时、CRC 错误、ADMA 错误等）。
- 有 Error Interrupt Status 寄存器用于记录错误状态。

---

## 4. 寄存器模型与软件视角

### 4.1 与标准 SDHCI 的关系

- DWC_mshc 在功能上实现了 [**SD Host Controller Standard Simplified Specification**](https://www.sdcard.org/downloads/pls/)，[OpenBSD 手册](https://man.openbsd.org/dwmshc.4)直接说明其实现了 SD Host Controller 标准简化规范，但对高频时钟等有非标准扩展。
- Linux 内核中：
  - 早期有 `dw_mmc` 驱动，用于 DW-MSHC。
  - 新版本使用 `sdhci-of-dwcmshc` 驱动，以 **SDHCI 平台驱动** 形式封装 DWC_mshc 的差异。
  - 源码注释中直接引用 **“DesignWare Cores Mobile Storage Host Controller DWC_mshc / DWC_mshc_lite Databook / User Guide”**。

### 4.2 版本与变体

- Synopsys IP 目录显示：**版本 2.01a**，名称 `dwc_mshc`，产品类型为 DesignWare Cores。
- 有 **DWC_mshc** 与 **DWC_mshc_lite** 两种变体，后者是“轻量”版本，具体差异需查阅 Databook/User Guide。

### 4.3 典型设备树配置示例（简化）

Linux 内核文档给出的示例节点（简化）：

``` dts
dwmmc0@12200000 {
    compatible = "snps,dw-mshc";
    reg = <0x12200000 0x1000>;
    interrupts = <0 75 0>;
    clocks = <&clock 351>, <&clock 132>;
    clock-names = "biu", "ciu";
    clock-frequency = <400000000>;
    fifo-depth = <0x80>;
    bus-width = <8>;
    cap-mmc-highspeed;
    cap-sd-highspeed;
    vmmc-supply = <&buck8>;
    /* 其他属性... */
};
```

各厂商（Rockchip、Samsung、Altera、ZTE 等）在此基础上增加自己的 compatible 字符串和扩展属性。

---

## 5. 实际应用示例

- **StarFive StarFive JH7110**：
  [StarFive JH7110 片内集成 一个 SDIO3.0 接口，支持最多 2 个 SDIO 3.0 口，可配置为“一个 SDIO + 一个 eMMC”或两个都用为 SDIO](https://doc-en.rvspace.org/JH7110/Datasheet/JH7110_DS/sdio_interface.html)。这两个 SDIO 控制器本质上就是 Synopsys DesignWare DW‑MSHC IP，通过 compatible = "snps,dw-mshc" 和 starfive,jh7110-mmc 设备树绑定，配合 [Linux 里的 dw_mmc-starfive.c 驱动](https://github.com/torvalds/linux/blob/master/drivers/mmc/host/sdhci-of-dwcmshc.c)，实现 eMMC 和 SD/SDIO 卡的接入。设备树与 compatible（U‑Boot jh7110.dtsi）为：

  ``` dts
  /* unremovable emmc as mmcblk0 */
  sdio0: sdio0@16010000 {
      compatible = "snps,dw-mshc";
      reg = <0x0 0x16010000 0x0 0x10000>;
      clocks = <&clkgen JH7110_SDIO0_CLK_AHB>,
              <&clkgen JH7110_SDIO0_CLK_SDCARD>;
      clock-names = "biu", "ciu";
      resets = <&rstgen RSTN_U0_DW_SDIO_AHB>;
      reset-names = "reset";
  };

  sdio1: sdio1@16020000 {
      compatible = "snps,dw-mshc";
      reg = <0x0 0x16020000 0x0 0x10000>;
      clocks = <&clkgen JH7110_SDIO1_CLK_AHB>,
              <&clkgen JH7110_SDIO1_CLK_SDCARD>;
      clock-names = "biu", "ciu";
      resets = <&rstgen RSTN_U1_DW_SDIO_AHB>;
      reset-names = "reset";
  };
  ```

- **Rockchip SoC**：  
  RK3288、RK3368、RV1126 等使用 DW-MSHC 作为 eMMC/SD 控制器，设备树 compatible 为：

  ``` text
  "rockchip,rk3288-dw-mshc"
  ```

  并通过 `rockchip-dw-mshc.txt` 描述 Rockchip 特有扩展。

- **AURIX TC3xx**：
  使用 DWC_mshc 作为 SD/eMMC 接口，集成 DMA、双缓冲等，用于车载 SOTA、数据记录等场景。

- **其他 SoC**：  
  SoCFPGA、Exynos、ZX 等平台也都有自己的 `*-dw-mshc` 扩展绑定文档。

---

## DW-MSHC 寄存器定义

DW-MSHC 在此详细描述 SD/MMC 主机控制器的寄存器映射和位域定义。控制器支持 SD/SDIO/MMC 卡，包含完整的命令、数据传输、时钟控制和中断管理功能。

### 寄存器映射表

| 偏移量 | 寄存器名称 | 大小 | 访问类型 | 描述 |
| -------- | ----------- | ------ | --------- | ------ |
| 0x00 | CTRL | 32位 | 读/写 | Control Register - 控制寄存器 |
| 0x04 | PWREN | 32位 | 读/写 | Power Enable Register - 电源使能寄存器 |
| 0x08 | CLKDIV | 32位 | 读/写 | Clock Divider Register - 时钟分频寄存器 |
| 0x0C | CLKSRC | 32位 | 读/写 | Clock Source Register - 时钟源寄存器 |
| 0x10 | CLKENA | 32位 | 读/写 | Clock Enable Register - 时钟使能寄存器 |
| 0x14 | TMOUT | 32位 | 读/写 | Timeout Register - 超时寄存器 |
| 0x18 | CTYPE | 32位 | 读/写 | Card Type Register - 卡类型寄存器 |
| 0x1C | BLKSIZ | 32位 | 读/写 | Block Size Register - 块大小寄存器 |
| 0x20 | BYTCNT | 32位 | 读/写 | Byte Count Register - 字节计数寄存器 |
| 0x24 | INTMASK | 32位 | 读/写 | Interrupt Mask Register - 中断屏蔽寄存器 |
| 0x28 | CMDARG | 32位 | 读/写 | Command Argument Register - 命令参数寄存器 |
| 0x2C | CMD | 32位 | 读/写 | Command Register - 命令寄存器 |
| 0x30 | RESP[4] | 128位 | 只读 | Response Register - 响应寄存器（4个32位寄存器） |
| 0x40 | MINTSTS | 32位 | 只读 | Masked Interrupt Status Register - 屏蔽中断状态寄存器 |
| 0x44 | RINTSTS | 32位 | 读/写 | Raw Interrupt Status Register - 原始中断状态寄存器 |
| 0x48 | STATUS | 32位 | 只读 | Status Register - 状态寄存器 |
| 0x4C | FIFOTH | 32位 | 读/写 | FIFO Threshold Watermark Register - FIFO阈值寄存器 |
| 0x50 | CDETECT | 32位 | 只读 | Card Detect Register - 卡检测寄存器 |
| 0x54 | WRTPRT | 32位 | 只读 | Write Protect Register - 写保护寄存器 |
| 0x58 | GPIO | 32位 | 读/写 | General Purpose Input/Output Register - 通用IO寄存器 |
| 0x5C | TCBCNT | 32位 | 只读 | Transferred CIU Card Byte Count Register - CIU卡传输字节计数寄存器 |
| 0x60 | TBBCNT | 32位 | 只读 | Transferred Host to BIU-FIFO Byte Count Register - 主机到BIU-FIFO传输字节计数寄存器 |
| 0x64 | DEBNCE | 32位 | 读/写 | Debounce Count Register - 去抖动计数寄存器 |
| 0x68 | USRID | 32位 | 只读 | User ID Register - 用户ID寄存器 |
| 0x6C | VERID | 32位 | 只读 | Version ID Register - 版本ID寄存器 |
| 0x70 | HCON | 32位 | 只读 | Hardware Configuration Register - 硬件配置寄存器 |
| 0x74 | UHS | 32位 | 读/写 | UHS-1 Register - UHS-1寄存器 |
| 0x78 | RST | 32位 | 读/写 | H/W Reset Register - 硬件复位寄存器 |
| 0x7C | - | 32位 | - | 保留 |
| 0x80 | BMOD | 32位 | 读/写 | Bus Mode Register - 总线模式寄存器 |
| 0x84 | PLDMND | 32位 | 只写 | Poll Demand Register - 轮询请求寄存器 |
| 0x88 | DBADDR | 32位 | 读/写 | Descriptor List Base Address Register - 描述符列表基地址寄存器 |

---

### 详细寄存器定义

#### 1. CTRL - 控制寄存器 (偏移: 0x00)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:26] | - | 6 | 保留 |
| [25] | use_internal_dmac | 1 | 使用内部DMAC<br>0: 主机通过从接口传输数据<br>1: 使用内部DMAC传输数据<br>仅用于内部DMAC配置 |
| [24] | enable_od_pullup | 1 | 使能外部开漏上拉<br>0: 禁用<br>1: 使能<br>此位的反值输出到ccmd_od_pullup_en_n端口 |
| [23:20] | card_voltage_b | 4 | 卡稳压器B电压设置，输出到card_volt_b端口<br>可选功能，可用作通用输出 |
| [19:16] | card_voltage_a | 4 | 卡稳压器A电压设置，输出到card_volt_a端口<br>可选功能，可用作通用输出 |
| [15:12] | - | 4 | 保留 |
| [11] | ceata_device_interrupt | 1 | CE-ATA设备中断使能<br>0: CE-ATA设备中断禁用(nIEN=1)<br>1: CE-ATA设备中断使能(nIEN=0) |
| [10] | send_auto_stop_ccsd | 1 | 发送CCSD后自动发送停止命令<br>0: 清除位<br>1: 向CE-ATA设备发送CCSD后自动发送内部生成的STOP命令(CMD12)<br>必须与send_ccsd位一起设置 |
| [9] | send_ccsd | 1 | 发送命令完成信号禁用(CCSD)<br>0: 清除位<br>1: 向CE-ATA设备发送CCSD<br>发送完成后自动清除此位 |
| [8] | abort_read_data | 1 | 中止读数据<br>0: 无变化<br>1: 在挂起命令发出后，复位等待下一块数据的数据状态机<br>用于SDIO卡挂起序列 |
| [7] | send_irq_response | 1 | 发送IRQ响应<br>0: 无变化<br>1: 发送自动IRQ响应<br>自动清除 |
| [6] | read_wait | 1 | 读等待<br>0: 清除读等待<br>1: 断言读等待<br>用于向SDIO卡发送读等待 |
| [5] | dma_enable | 1 | DMA使能<br>0: 禁用DMA传输模式<br>1: 使能DMA传输模式<br>仅当配置了外部DMA接口时有效 |
| [4] | int_enable | 1 | 全局中断使能<br>0: 禁用中断<br>1: 使能中断<br>仅当此位为1且有一个或多个未屏蔽中断置位时，int端口才为1 |
| [3] | - | 1 | 保留 |
| [2] | dma_reset | 1 | DMA复位<br>0: 无变化<br>1: 复位内部DMA接口控制逻辑<br>两个AHB时钟后自动清除 |
| [1] | fifo_reset | 1 | FIFO复位<br>0: 无变化<br>1: 复位数据FIFO指针<br>复位操作完成后自动清除 |
| [0] | controller_reset | 1 | 控制器复位<br>0: 无变化<br>1: 复位DWC_mobile_storage控制器<br>两个AHB和两个cclk_in时钟周期后自动清除 |

---

#### 2. PWREN - 电源使能寄存器 (偏移: 0x04)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:16] | - | 16 | 保留 |
| [15:0] | power_enable | 16 | 电源开关（最多16张卡）<br>每位对应一张卡，0对应卡0<br>0: 关闭电源<br>1: 打开电源<br>上电后应等待稳压器/开关上升时间后再初始化卡 |

---

#### 3. CLKDIV - 时钟分频寄存器 (偏移: 0x08)

**访问类型**: 读/写

**说明**: 时钟分频值为2*n。例如：

- 值为0表示分频2*0=0（无分频，旁路）
- 值为1表示分频2*1=2
- 值为0xFF表示分频2*255=510

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:24] | clk_divider3 | 8 | 时钟分频器3的值<br>在MMC-Ver3.3-only模式下未实现 |
| [23:16] | clk_divider2 | 8 | 时钟分频器2的值<br>在MMC-Ver3.3-only模式下未实现 |
| [15:8] | clk_divider1 | 8 | 时钟分频器1的值<br>在MMC-Ver3.3-only模式下未实现 |
| [7:0] | clk_divider0 | 8 | 时钟分频器0的值 |

---

#### 4. CLKSRC - 时钟源寄存器 (偏移: 0x0C)

**访问类型**: 读/写

**说明**: 每张卡有2位用于选择时钟分频器源：

- 00: 时钟分频器0
- 01: 时钟分频器1
- 10: 时钟分频器2
- 11: 时钟分频器3

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:30] | card15_clk_source | 2 | 卡15的时钟分频器源 |
| [29:28] | card14_clk_source | 2 | 卡14的时钟分频器源 |
| [27:26] | card13_clk_source | 2 | 卡13的时钟分频器源 |
| [25:24] | card12_clk_source | 2 | 卡12的时钟分频器源 |
| [23:22] | card11_clk_source | 2 | 卡11的时钟分频器源 |
| [21:20] | card10_clk_source | 2 | 卡10的时钟分频器源 |
| [19:18] | card9_clk_source | 2 | 卡9的时钟分频器源 |
| [17:16] | card8_clk_source | 2 | 卡8的时钟分频器源 |
| [15:14] | card7_clk_source | 2 | 卡7的时钟分频器源 |
| [13:12] | card6_clk_source | 2 | 卡6的时钟分频器源 |
| [11:10] | card5_clk_source | 2 | 卡5的时钟分频器源 |
| [9:8] | card4_clk_source | 2 | 卡4的时钟分频器源 |
| [7:6] | card3_clk_source | 2 | 卡3的时钟分频器源 |
| [5:4] | card2_clk_source | 2 | 卡2的时钟分频器源 |
| [3:2] | card1_clk_source | 2 | 卡1的时钟分频器源 |
| [1:0] | card0_clk_source | 2 | 卡0的时钟分频器源 |

---

#### 5. CLKENA - 时钟使能寄存器 (偏移: 0x10)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:16] | cclk_low_power | 16 | 低功耗控制（最多16张SD卡和1张MMC卡）<br>0: 非低功耗模式<br>1: 低功耗模式，卡空闲时停止时钟<br>对于SDIO卡，如果需要检测中断则不应停止时钟 |
| [15:0] | cclk_enable | 16 | 时钟使能控制（最多16张SD卡和1张MMC卡）<br>0: 禁用时钟<br>1: 使能时钟 |

---

#### 6. TMOUT - 超时寄存器 (偏移: 0x14)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:8] | data_timeout | 24 | 卡数据读取超时值<br>也用于主机数据饥饿超时<br>仅在卡时钟停止后启动超时计数器<br>值为所选卡的cclk_out时钟数<br>注意：如果超时值约为100ms，应使用软件定时器 |
| [7:0] | response_timeout | 8 | 响应超时值<br>值为cclk_out卡输出时钟数 |

---

#### 7. CTYPE - 卡类型寄存器 (偏移: 0x18)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:16] | width8 | 16 | 每位对应一张卡，指示是否为8位模式<br>0: 非8位模式<br>1: 8位模式<br>width8[15]对应卡[15]，width8[0]对应卡[0] |
| [15:0] | width4 | 16 | 每位对应一张卡，指示是否为1位或4位模式<br>0: 1位模式<br>1: 4位模式<br>width4[15]对应卡[15]，width4[0]对应卡[0] |

---

#### 8. BLKSIZ - 块大小寄存器 (偏移: 0x1C)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:16] | - | 16 | 保留 |
| [15:0] | block_size | 16 | 块大小 |

---

#### 9. BYTCNT - 字节计数寄存器 (偏移: 0x20)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:0] | bytcnt | 32 | 要传输的字节数<br>对于块传输应为块大小的整数倍<br>对于未定义字节数传输，字节计数应设为0<br>当字节计数为0时，主机负责显式发送停止/中止命令以终止数据传输 |

---

#### 10. INTMASK - 中断屏蔽寄存器 (偏移: 0x24)

**访问类型**: 读/写

**说明**: 0屏蔽中断，1使能中断

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:16] | sdio | 16 | SDIO中断屏蔽（每位对应一张卡）<br>0: 屏蔽SDIO中断<br>1: 使能SDIO中断 |
| [15] | ebe | 1 | 结束位错误(读)/写无CRC(EBE)中断使能 |
| [14] | acd | 1 | 自动命令完成(ACD)中断使能 |
| [13] | sbe | 1 | 起始位错误(SBE)/忙完成中断(BCI)使能 |
| [12] | hle | 1 | 硬件锁定写错误(HLE)中断使能 |
| [11] | frun | 1 | FIFO欠载/超限错误(FRUN)中断使能 |
| [10] | hto | 1 | 主机数据饥饿超时(HTO)/电压切换中断使能 |
| [9] | drto | 1 | 数据读取超时(DRTO)中断使能 |
| [8] | rto | 1 | 响应超时(RTO)中断使能 |
| [7] | dcrc | 1 | 数据CRC错误(DCRC)中断使能 |
| [6] | rcrc | 1 | 响应CRC错误(RCRC)中断使能 |
| [5] | rxdr | 1 | 接收FIFO数据请求(RXDR)中断使能 |
| [4] | txdr | 1 | 发送FIFO数据请求(TXDR)中断使能 |
| [3] | dto | 1 | 数据传输结束(DTO)中断使能 |
| [2] | cmd | 1 | 命令完成(CD)中断使能 |
| [1] | re | 1 | 响应错误(RE)中断使能 |
| [0] | cd | 1 | 卡检测(CD)中断使能 |

---

#### 11. CMDARG - 命令参数寄存器 (偏移: 0x28)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:0] | cmdarg | 32 | 命令参数值，传递给卡 |

---

#### 12. CMD - 命令寄存器 (偏移: 0x2C)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 默认值 | 描述 |
| ------ | ------ | ------ | -------- | ------ |
| [31] | start_cmd | 1 | 1 | 启动命令<br>命令被CIU接收后自动清除<br>置位时，主机不应尝试写入任何命令寄存器 |
| [30] | - | 1 | - | 保留 |
| [29] | use_hold_reg | 1 | - | 使用保持寄存器<br>0: CMD和DATA绕过保持寄存器发送<br>1: 通过保持寄存器发送 |
| [28] | volt_switch | 1 | - | 电压切换位<br>0: 无电压切换<br>1: 使能电压切换，仅用于CMD11 |
| [27] | boot_mode | 1 | - | 引导模式<br>0: 强制引导操作<br>1: 备用引导操作 |
| [26] | disable_boot | 1 | - | 禁用引导<br>与start_cmd一起设置时，CIU终止引导操作<br>不要与enable_boot同时设置 |
| [25] | expect_boot_ack | 1 | - | 期望引导应答<br>与enable_boot一起设置时，CIU期望从所选卡接收引导应答起始模式0-1-0 |
| [24] | enable_boot | 1 | - | 使能引导<br>与start_cmd一起设置时，CIU开始引导序列<br>不要与disable_boot同时设置 |
| [23] | ccs_expected | 1 | - | 期望命令完成信号(CCS)<br>0: CE-ATA设备中断未使能或命令不期望CCS<br>1: CE-ATA设备中断已使能且RW_BLK命令期望CCS |
| [22] | read_ceata_device | 1 | - | 读CE-ATA设备<br>0: 主机未执行对CE-ATA设备的读访问<br>1: 主机正在执行对CE-ATA设备的读访问<br>用于在CE-ATA读传输时禁用读数据超时指示 |
| [21] | update_clock_registers_only | 1 | - | 仅更新时钟寄存器<br>0: 正常命令序列<br>1: 不发送命令，仅将时钟寄存器值更新到卡时钟域<br>用于更改时钟频率或停止时钟 |
| [20:16] | card_number | 5 | - | 正在使用的卡号<br>表示正在访问的卡的物理插槽号<br>MMC-Ver3.3-only模式支持最多30张卡<br>SD-only模式支持最多16张卡 |
| [15] | send_initialization | 1 | - | 发送初始化序列<br>0: 不发送初始化序列(80个1时钟)<br>1: 发送命令前发送初始化序列<br>上电后必须发送80个时钟初始化卡<br>不应在引导模式下设置 |
| [14] | stop_abort_cmd | 1 | - | 停止/中止命令<br>0: 不是停止或中止命令<br>1: 停止或中止命令，用于停止当前数据传输 |
| [13] | wait_prvdata_complete | 1 | 1 | 等待前一个数据传输完成<br>0: 立即发送命令，即使前一个数据传输未完成<br>1: 发送命令前等待前一个数据传输完成 |
| [12] | send_auto_stop | 1 | - | 发送自动停止命令<br>0: 数据传输结束时不发送停止命令<br>1: 数据传输结束时发送停止命令<br>无数据时不关心 |
| [11] | transfer_mode | 1 | - | 传输模式<br>0: 块数据传输命令<br>1: 流数据传输命令<br>无数据时不关心 |
| [10] | read_write | 1 | - | 读/写<br>0: 从卡读取<br>1: 写入卡<br>无数据时不关心 |
| [9] | data_expected | 1 | - | 期望数据传输<br>0: 无数据传输<br>1: 期望数据传输 |
| [8] | check_response_crc | 1 | - | 检查响应CRC<br>0: 不检查响应CRC<br>1: 检查响应CRC<br>某些命令响应不返回有效CRC位，应禁用CRC检查 |
| [7] | response_length | 1 | - | 响应长度<br>0: 期望短响应<br>1: 期望长响应 |
| [6] | response_expect | 1 | - | 响应期望<br>0: 无响应期望<br>1: 期望响应 |
| [5:0] | cmd_index | 6 | - | 命令索引 |

---

#### 13. RESP - 响应寄存器 (偏移: 0x30)

**访问类型**: 只读

**说明**: 4个32位寄存器，用于存储卡的响应

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [127:0] | resp | 128 | 响应寄存器数组，4个32位寄存器 |

---

#### 14. MINTSTS - 屏蔽中断状态寄存器 (偏移: 0x40)

**访问类型**: 只读

**说明**: 仅当中断屏蔽寄存器中对应位设置时才显示中断状态

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:16] | sdio | 16 | SDIO卡中断（每位对应一张卡）<br>0: 无SDIO中断<br>1: 有SDIO中断 |
| [15] | end_bit_error | 1 | 结束位错误(EBE) |
| [14] | auto_command_done | 1 | 自动命令完成(ACD) |
| [13] | start_bit_error | 1 | 起始位错误(SBE)/忙完成中断(BCI) |
| [12] | hardware_locked_write | 1 | 硬件锁定写错误(HLE) |
| [11] | fifo_under_over_run | 1 | FIFO欠载/超限错误(FRUN) |
| [10] | host_timeout | 1 | 主机超时(HTO)/电压切换中断 |
| [9] | data_read_timeout | 1 | 数据读取超时(DRTO) |
| [8] | response_timeout | 1 | 响应超时(RTO) |
| [7] | data_crc_error | 1 | 数据CRC错误(DCRC) |
| [6] | response_crc_error | 1 | 响应CRC错误(RCRC) |
| [5] | receive_fifo_data_request | 1 | 接收FIFO数据请求(RXDR) |
| [4] | transmit_fifo_data_request | 1 | 发送FIFO数据请求(TXDR) |
| [3] | data_transfer_over | 1 | 数据传输结束(DTO) |
| [2] | command_done | 1 | 命令完成(CD) |
| [1] | response_error | 1 | 响应错误(RE) |
| [0] | card_detect | 1 | 卡检测(CD) |

---

#### 15. RINTSTS - 原始中断状态寄存器 (偏移: 0x44)

**访问类型**: 读/写

**说明**: 写入1清除对应位，写入0保持不变。无论中断屏蔽状态如何，位都会记录。

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:16] | sdio | 16 | SDIO卡中断（每位对应一张卡）<br>0: 无SDIO中断<br>1: 有SDIO中断 |
| [15] | end_bit_error | 1 | 结束位错误(EBE) |
| [14] | auto_command_done | 1 | 自动命令完成(ACD) |
| [13] | start_bit_error | 1 | 起始位错误(SBE)/忙完成中断(BCI) |
| [12] | hardware_locked_write | 1 | 硬件锁定写错误(HLE) |
| [11] | fifo_under_over_run | 1 | FIFO欠载/超限错误(FRUN) |
| [10] | host_timeout | 1 | 主机超时(HTO)/电压切换中断 |
| [9] | data_read_timeout | 1 | 数据读取超时(DRTO) |
| [8] | response_timeout | 1 | 响应超时(RTO) |
| [7] | data_crc_error | 1 | 数据CRC错误(DCRC) |
| [6] | response_crc_error | 1 | 响应CRC错误(RCRC) |
| [5] | receive_fifo_data_request | 1 | 接收FIFO数据请求(RXDR) |
| [4] | transmit_fifo_data_request | 1 | 发送FIFO数据请求(TXDR) |
| [3] | data_transfer_over | 1 | 数据传输结束(DTO) |
| [2] | command_done | 1 | 命令完成(CD) |
| [1] | response_error | 1 | 响应错误(RE) |
| [0] | card_detect | 1 | 卡检测(CD) |

**错误检测方法**:

```rust
fn error(&self) -> bool {
    self.response_timeout() || self.data_read_timeout() || 
    self.start_bit_error() || self.end_bit_error() || 
    self.data_crc_error() || self.response_crc_error() || 
    self.response_error() || self.hardware_locked_write()
}
```

---

#### 16. STATUS - 状态寄存器 (偏移: 0x48)

**访问类型**: 只读

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31] | dma_req | 1 | DMA请求信号状态 |
| [30] | dma_ack | 1 | DMA应答信号状态 |
| [29:17] | fifo_count | 13 | FIFO计数，FIFO中已填充位置的数目 |
| [16:11] | response_index | 6 | 前一个响应的索引，包括核心发送的任何自动停止命令 |
| [10] | data_state_mc_busy | 1 | 数据发送或接收状态机忙 |
| [9] | data_busy | 1 | 卡数据忙状态（原始card_data[0]的反相）<br>0: 卡数据不忙<br>1: 卡数据忙 |
| [8] | data_3_status | 1 | 卡存在状态（原始card_data[3]）<br>0: 卡不存在<br>1: 卡存在 |
| [7:4] | command_fsm_states | 4 | 命令FSM状态：<br>0: Idle<br>1: Send init sequence<br>2: Tx cmd start bit<br>3: Tx cmd tx bit<br>4: Tx cmd index + arg<br>5: Tx cmd crc7<br>6: Tx cmd end bit<br>7: Rx resp start bit<br>8: Rx resp IRQ response<br>9: Rx resp tx bit<br>10: Rx resp cmd idx<br>11: Rx resp data<br>12: Rx resp crc7<br>13: Rx resp end bit<br>14: Cmd path wait NCC<br>15: Wait; CMD-to-response turnaround<br>注：状态16-18无法用4位表示：<br>16: Wait for CCS<br>17: Send CCSD<br>18: Boot Mode |
| [3] | fifo_full | 1 | FIFO已满状态 |
| [2] | fifo_empty | 1 | FIFO为空状态 |
| [1] | fifo_tx_watermark | 1 | FIFO达到发送阈值级别 |
| [0] | fifo_rx_watermark | 1 | FIFO达到接收阈值级别 |

---

#### 17. FIFOTH - FIFO阈值寄存器 (偏移: 0x4C)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31] | - | 1 | 保留 |
| [30:28] | dw_dma_multiple_transaction_size | 3 | DW DMA多事务突发大小<br>应与DW-DMA控制器的SRC/DEST_MSIZE相同<br>000: 1次传输<br>001: 4次<br>010: 8次<br>011: 16次<br>100: 32次<br>101: 64次<br>110: 128次<br>111: 256次<br>传输单位为H_DATA_WIDTH参数<br>推荐: MSize=8, TX_WMark=8, RX_WMark=7 |
| [27:16] | rx_watermark | 12 | 接收FIFO阈值<br>当FIFO数据计数大于此值时，产生DMA/FIFO请求<br>限制: RX_WMark ≤ FIFO_DEPTH-2<br>推荐: (FIFO_DEPTH/2)-1 |
| [15:12] | - | 4 | 保留 |
| [11:0] | tx_watermark | 12 | 发送FIFO阈值<br>当FIFO数据计数小于或等于此值时，产生DMA/FIFO请求<br>限制: TX_WMark ≥ 1<br>推荐: FIFO_DEPTH/2 |

---

#### 18. CDETECT - 卡检测寄存器 (偏移: 0x50)

**访问类型**: 只读

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:16] | - | 16 | 保留 |
| [15:0] | card_detect_n | 16 | 卡检测（每位对应一张卡）<br>0: 卡存在<br>1: 卡不存在<br>仅实现NUM_CARDS个位 |

---

#### 19. WRTPRT - 写保护寄存器 (偏移: 0x54)

**访问类型**: 只读

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:16] | - | 16 | 保留 |
| [15:0] | write_protect | 16 | 写保护状态（每位对应一张卡）<br>0: 未写保护<br>1: 写保护<br>仅实现NUM_CARDS个位 |

---

#### 20. GPIO - 通用IO寄存器 (偏移: 0x58)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 访问类型 | 描述 |
| ------ | ------ | ------ | --------- | ------ |
| [31:24] | - | 8 | - | 保留 |
| [23:8] | gpo | 16 | 读/写 | 通用输出值<br>仅在AREA_OPTIMIZED参数为0时有效 |
| [7:0] | gpi | 8 | 只读 | 通用输入值<br>仅在AREA_OPTIMIZED参数为0时有效 |

---

#### 21. TCBCNT - CIU卡传输字节计数寄存器 (偏移: 0x5C)

**访问类型**: 只读

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:0] | tcbcnt | 32 | CIU单元传输到卡的字节数<br>在32位或64位AMBA数据总线宽度模式下，应完整访问寄存器以避免读取一致性问题<br>在16位模式下，应先读低16位再读高16位 |

---

#### 22. TBBCNT - 主机到BIU-FIFO传输字节计数寄存器 (偏移: 0x60)

**访问类型**: 只读

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:0] | tbbcnt | 32 | 主机/DMA内存与BIU FIFO之间传输的字节数<br>在32位或64位AMBA数据总线宽度模式下，应完整访问寄存器以避免读取一致性问题<br>在16位模式下，应先读低16位再读高16位 |

---

#### 23. DEBNCE - 去抖动计数寄存器 (偏移: 0x64)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:24] | - | 8 | 保留 |
| [23:0] | debounce_count | 24 | 去抖动滤波逻辑使用的主机时钟(clk)数<br>典型去抖动时间为5-25ms |

---

#### 24. USRID - 用户ID寄存器 (偏移: 0x68)

**访问类型**: 只读

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:0] | usrid | 32 | 用户识别寄存器，由用户设置<br>默认复位值可在核心配置前由用户选择<br>也可用作用户的便笺寄存器 |

---

#### 25. VERID - 版本ID寄存器 (偏移: 0x6C)

**访问类型**: 只读

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:0] | verid | 32 | Synopsys版本识别寄存器，寄存器值是硬连线的<br>可由固件读取以支持不同版本的核心 |

---

#### 26. HCON - 硬件配置寄存器 (偏移: 0x70)

**访问类型**: 只读

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:28] | - | 4 | 保留 |
| [27] | addr_config | 1 | 地址配置<br>0: 支持32位寻址<br>1: 支持64位寻址 |
| [26] | area_opt | 1 | 区域优化<br>0: 无区域优化<br>1: 区域优化 |
| [25:24] | num_clk_dic | 2 | NUM_CLK_DIVIDER - 1 |
| [23] | false_path | 1 | 设置时钟假路径<br>0: 无假路径<br>1: 设置假路径 |
| [22] | hold_reg | 1 | 实现HOLD寄存器<br>0: 无HOLD寄存器<br>1: 有HOLD寄存器 |
| [21] | fifo_ram_ins | 1 | FIFO RAM位置<br>0: 外部<br>1: 内部 |
| [20:18] | ge_dma_data_width | 3 | 通用DMA数据宽度<br>000: 16位<br>001: 32位<br>010: 64位<br>其他: 保留 |
| [17:16] | dma_if | 2 | DMA接口<br>0: 无<br>1: DW DMA<br>2: Generic DMA<br>3: Non DW DMA |
| [15:10] | h_addr_width | 6 | 主机地址宽度<br>00-7: 保留<br>8: 9位<br>9: 10位<br>...<br>31: 32位<br>32-63: 保留 |
| [9:7] | h_data_width | 3 | 主机数据宽度<br>000: 16位<br>001: 32位<br>010: 64位<br>其他: 保留 |
| [6] | bus_type | 1 | 总线类型<br>0: APB总线<br>1: AHB总线 |
| [5:1] | num_card | 5 | NUM_CARD - 1 |
| [0] | card_type | 1 | 卡类型<br>0: 仅MMC<br>1: SD/MMC |

---

#### 27. UHS - UHS-1寄存器 (偏移: 0x74)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:16] | ddr | 16 | DDR模式<br>每位对应一张卡，指示数据传输的DDR操作模式<br>0: 非DDR模式<br>1: DDR模式<br>ddr[0]对应卡0，ddr[1]对应卡1，以此类推 |
| [15:0] | volt | 16 | 高压模式<br>确定外部稳压器向缓冲器提供的电压<br>0: 缓冲器由3.3V Vdd供电<br>1: 缓冲器由1.8V Vdd供电<br>volt[0]对应卡0，设置1使其工作在1.8V |

---

#### 28. RST - 硬件复位寄存器 (偏移: 0x78)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:16] | - | 16 | 保留 |
| [15:0] | card_reset | 16 | 硬件复位<br>每位对应一张卡<br>0: 复位<br>1: 激活模式<br>这些位导致卡进入pre-idle状态，需要重新初始化<br>仅实现NUM_CARDS个位 |

---

#### 29. BMOD - 总线模式寄存器 (偏移: 0x80)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 访问类型 | 描述 |
| ------ | ------ | ------ | --------- | ------ |
| [31:11] | - | 21 | - | 保留 |
| [10:8] | pbl | 3 | 只读 | 可编程突发长度<br>IDMAC在主机总线上每次开始突发传输时尝试的最大节拍数<br>允许值: 1, 4, 8, 16, 32, 64, 128, 256<br>编码: 000=1, 001=4, 010=8, 011=16, 100=32, 101=64, 110=128, 111=256<br>传输单位为HDATA_WIDTH（16/32/64位）<br>此值为FIFOTH寄存器MSIZE的镜像<br>仅适用于数据访问，不适用于描述符访问 |
| [7] | de | 1 | 读/写 | IDMAC使能<br>设置时，IDMAC使能 |
| [6:2] | dsl | 5 | 读/写 | 描述符跳过长度<br>指定两个非链式描述符之间跳过的半字/字/双字数（取决于16/32/64位总线）<br>仅适用于双缓冲区结构 |
| [1] | fb | 1 | 读/写 | 固定突发<br>控制AHB主接口是否执行固定突发传输<br>0: 使用SINGLE和INCR突发传输<br>1: 仅使用SINGLE, INCR4, INCR8或INCR16 |
| [0] | swr | 1 | 读/写 | 软件复位<br>设置时，DMA控制器复位所有内部寄存器<br>1个时钟周期后自动清除 |

---

#### 30. PLDMND - 轮询请求寄存器 (偏移: 0x84)

**访问类型**: 只写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:0] | pldmnd | 32 | 轮询请求<br>如果描述符的OWN位未设置，FSM进入Suspend状态<br>主机需要向此寄存器写入任意值，以使IDMAC FSM恢复正常描述符获取操作 |

---

#### 31. DBADDR - 描述符列表基地址寄存器 (偏移: 0x88)

**访问类型**: 读/写

| 位域 | 名称 | 宽度 | 描述 |
| ------ | ------ | ------ | ------ |
| [31:0] | dbaddr | 32 | 描述符列表起始地址<br>包含第一个描述符的基地址<br>LSB位[0/1/2:0]（对于16/32/64位总线宽度）被忽略并由IDMAC内部视为全零<br>因此这些LSB位为只读 |
