# 基础知识

## MMC 卡

多媒体存储卡（ Multimedia Card, MMC ），是一种快闪记忆卡标准。MMC卡原本使用 1 bits 并行接口，但较新的标准则容许同时发送 4 bits 或 8 bits 的信息。近些年 MMC 卡技术已差不多完全被 SD 卡所代替，只有 eMMC 卡作为集成存储设备仍在一些低价设备中使用。同时，稍微窄一点的、针脚兼容的 MMC 卡可以用在所有支持 SD 卡的设备上。鉴于此，在本文档中我们主要讨论 SD 卡。

## SD 卡

安全数字存储卡（ Secure Digital Memory Card, SDC ）是移动设备的标准存储卡，是 MMC 的衍生。兼容 SD 卡的设备一般向上兼容 MMC 。除了标准版外，SD 卡还有一些缩小版本，如 miniSD 卡，但它们在功能上是相同的。SD 卡的内部包含一个闪存阵列与一个微控制器。其中，对闪存的控制，包括擦除、读取、写入、块大小转换、错误控制和损耗均衡等均在存储卡内部完成。数据在读写时以 512 字节为单位的数据块在存储卡与主机设备间传输；因此，这些卡可以被是为标准的块设备。

### SD 卡分类

根据开发 SD/MMC 驱动这一需求，在此介绍 SD 卡的物理形态分类与容量分类，分类的标准参考自[SD Specifications 的 “Physical Layer Simplified Specification Version 9.10”](https://www.sdcard.org/downloads/pls/pdf/?p=Part1_Physical_Layer_Simplified_Specification_Ver9.10.jpg&f=Part1PhysicalLayerSimplifiedSpecificationVer9.10Fin_20231201.pdf&e=EN_SS9_1)。

#### 物理形态分类

按照物理形态差异，SD 卡可以被分为以下 3 种类型：

* 标准 SD 卡
* miniSD 卡
* microSD 卡（又称 TF 卡，在开发板中广泛使用）

#### 容量分类

SD 卡容量的大小会影响自身寄存器定义与驱动寻址方式。按照存储容量大小， SD 卡可以被分为以下 4 种类型：

* SDSC (标准容量)：最高至 2GB 。
* SDHC (高容量)：大于 2GB 至 32GB 。
* SDXC (扩展容量)：大于 32GB 至 2TB 。
* SDUC (超大容量)：大于 2TB 至 128TB 。

__注意__：SD 卡的物理形态与其容量大小没有直接关系，如一张 microSD 卡从容量上来讲可以是 SDSC，SDHC，SDXC，SDUC 中任意一种。

### SD 卡引脚与寄存器定义

### SD 卡总线通讯协议

> 对 SD 命令的详细描述见[SD Simplified Specifications, SD Association](https://www.sdcard.org/downloads/pls/pdf/?p=Part1_Physical_Layer_Simplified_Specification_Ver9.10.jpg&f=Part1PhysicalLayerSimplifiedSpecificationVer9.10Fin_20231201.pdf&e=EN_SS9_1)的“__Bus Protocol__”章节。

SD 卡支持 4 种通讯总线协议：SD 、SPI 、UHS-II 、PCIe/NVMe 。很多开发板使用的 CPU 内会包含 SDIO 控制器 IP 核，用于读写专用 SD 卡插槽中的 microSD 卡，但大部分都只支持 SD 协议，对于其他的协议，需要另外的硬件支持。

SD卡支持的4种通讯协议总结如下：

1. __SD总线协议__: 这是SD卡的标准通信协议，也是最主要的工作模式。

    * __通信机制__：基于命令和数据位流，包含命令线（CMD）和数据线（DAT，最多支持4条）。
    * __传输模式__：
      * 支持广播命令（无响应或有响应）和寻址命令（点对点）。
      * 数据传输以数据块为单位，包含CRC校验。
    * __速度等级__：支持默认速度、高速、以及UHS-I模式（SDR12/25/50/104, DDR50）。
    * __特点__：支持1位或4位数据总线宽度，是大多数SD卡的标准工作模式。

2. __SPI总线协议__：这是为了兼容 SPI 主控制器而定义的备选协议。

    * __通信机制__：基于标准的SPI接口，包含片选（CS）、时钟（CLK）、数据输入（DI）和数据输出（DO）。
    * __特点__：
      * 仅支持1位数据宽度。
      * 命令和响应格式与SD总线模式有所不同（详细定义在第7章）。
    * __应用场景__：主要用于低成本的微控制器系统或仅需简单SPI接口的嵌入式系统。

3. __UHS-II 总线协议__：这是为了实现超高传输速度而引入的协议，定义在“UHS-II Addendum”中。

    * __物理接口__：使用第二排引脚，采用差分信号传输（D0和D1差分对）。
    * __传输模式__：
      * 支持全双工（FD）和半双工（HD）模式。
      * 速度等级包括FD156、FD312和FD624（最高可达624 MB/s）。
    * __特点__：通过差分信号技术大幅提升了数据吞吐量，同时保持与SD总线模式（第一排引脚）的向后兼容性。

4. __PCIe/NVMe 总线协议__：这是SD Express卡引入的高速协议，结合了PCIe物理接口和NVMe存储协议。

    * __通信机制__：
      * 物理层：使用PCIe Gen 3或Gen 4，支持单通道或双通道。
      * 逻辑层：运行NVMe（NVM Express）协议。
    * __性能__：提供极高的传输速度。例如，PCIe Gen 4 x2模式下传输速率可达约 3,938 MB/s。
    * __特点__：
      * 利用了SD卡额外的电源引脚（VDD2 1.8V 或 VDD3 1.2V）。
      * 主要用于需要极高读写性能的应用场景，如高端相机或计算设备。

### SD 卡命令

> 对 SD 命令的详细描述见[SD Simplified Specifications, SD Association](https://www.sdcard.org/downloads/pls/pdf/?p=Part1_Physical_Layer_Simplified_Specification_Ver9.10.jpg&f=Part1PhysicalLayerSimplifiedSpecificationVer9.10Fin_20231201.pdf&e=EN_SS9_1)的“__SD Commands__”章节。

#### 命令类型

SD 存储卡定义了四种基本命令类型：

* __广播命令__：由主机发送给所有连接的卡，不期待响应（`bc`）。
* __广播带响应命令__：发送给所有卡，并期待所有卡同时响应（`bcr`）。要求所有卡的CMD线独立，因此每张卡会分别接收并响应。
* __寻址命令__：发送给已寻址的特定卡，不涉及DAT线上的数据传输（`ac`）。
* __寻址数据传输命令__：发送给已寻址的特定卡，并在DAT线上进行数据传输（`adtc`）。

#### 命令格式

所有SD命令均采用固定的48位编码格式，其结构如下：

| 位 | 47 | 46 | 45:40 | 39:8 | 7:1 | 0 |
| --- | ---- | ---- | -------- | ------ | ----- | --- |
| __宽度__ | 1 | 1 | 6 | 32 | 7 | 1 |
| __值__ | ‘0’ | ‘1’ | x | x | x | ‘1’ |
| __描述__ | 起始位 | 传输位（主机=1） | 命令索引 | 参数 | CRC7校验码 | 结束位 |

#### 命令分类

命令集被划分为多个类别，每个类别对应一组卡功能。主要的命令类包括：

* __Class 0 (基本命令类)__：包含复位、识别、选择卡等基本操作命令（如 CMD0, CMD2, CMD3, CMD7 等）。
* __Class 2 (块读取类)__：包含块读取命令（如 CMD17, CMD18 ）。
* __Class 4 (块写入类)__：包含块写入命令（如 CMD24, CMD25, CMD27 ）。
* __Class 5 (擦除类)__：包含擦除相关命令（如 CMD32, CMD33, CMD38 ）。
* __Class 7 (锁定卡类)__：包含锁定/解锁卡命令（如 CMD42 ）。
* __Class 8 (应用特定命令类)__：包含应用特定命令前缀（ CMD55 ）和通用命令（ CMD56 ）等。
* __Class 10 (切换功能类)__：包含切换卡功能的命令（ CMD6 ）。
* __Class 11 (功能扩展类)__：包含功能扩展命令（如 CMD48, CMD49, CMD58, CMD59 ）。
* __Class 1 (命令队列类)__：包含命令队列功能命令（如 CMD43-CMD47 ）。

命令类信息编码在卡特定数据（ CSD ）寄存器的卡命令类（ CCC ）字段中，主机据此了解卡支持的命令功能。

#### 命令支持要求

对 SD 卡各命令的支持存在强制性或可选性，不同版本的 SD 卡也会对命令有特殊要求。例如：

* __强制命令__：如CMD0（复位）、CMD2（获取CID）、CMD3（获取RCA）、CMD7（选择/取消选择卡）、CMD9（获取CSD）、CMD12（停止传输）、CMD13（发送状态）、CMD17（单块读取）、CMD24（单块写入）等。
* __有条件的强制/可选命令__：
  * CMD6：对于物理层规范1.10及以后版本的卡是强制的。
  * CMD8：对于物理层规范2.00及以后版本的卡是强制的。
  * CMD11：对于支持UHS-I的卡是强制的。
  * CMD19：对于支持UHS-I的卡是强制的。
  * CMD42：对于物理层规范2.00及以后版本的卡是强制的（支持COP为可选）。
* __特定功能相关命令__：如命令队列类命令（CMD43-CMD47）对于支持命令队列的卡是强制的。

#### SD 卡命令在四种通讯协议中的通用性

SD 卡的命令集并非完全通用，它们在不同协议下的使用方式和存在形式有显著差异：

* __SD 模式 (Legacy / UHS-I)__
  * 通用性：这是最标准、最完整的模式。第 4 章列出的所有命令（CMD/ACMD）在该模式下均有效。
  * 通信：使用专用的 CMD 线进行串行传输。

* __SPI 模式__
  * 通用性：是 SD 模式的子集。
  * 差异：许多 SD 模式下的命令在 SPI 下是不支持的（例如 CMD2、CMD3 等，因为 SPI 模式不需要卡寻址和发布相对地址）。

* __UHS-II 模式__
  * 通用性：映射转换（Mapping）。
  * 差异：UHS-II 使用了完全不同的物理层（差分信号线 D0/D1），它不再使用传统的 CMD 线。原本的 SD 命令会被封装进 UHS-II 协议包 (Packets) 中传输。
  * 位置：虽然它兼容 SD 命令集（Command Set），但其传输协议由 UHS-II 专用规范定义。SD卡在UHS-II模式下操作时，存在部分命令定义和行为与标准SD模式不同的地方，例如：

    * __CMD0__：用于终止SD事务并重置SD-TRAN状态。
    * __CMD3__：响应中返回设备ID而非RCA。
    * __CMD4__：在UHS-II模式下为非法命令。
    * __CMD11, CMD19, CMD39__：在UHS-II模式下为非法命令。
    * __CMD12__：通常使用UHS-II数据包中的TLEN来停止数据传输，仅在异常情况下使用CMD12中止操作。
    * __CMD23, CMD55__：功能不受影响，但其功能已由UHS-II数据包中的相关字段实现（如TLEN指定数据长度，APP字段设置ACMD）。

* __PCIe / NVMe 模式 (SD Express)__
  * 通用性：基本不通用（仅在初始化阶段使用）。
  * 差异：
    * 在初始化阶段，依然使用传统的 SD 模式（CMD0, CMD8, ACMD41 等）来进行接口识别和电压切换。
    * 一旦切换到 PCIe/NVMe 模式，数据传输和管理将完全遵循 NVMe 协议规范，使用 NVMe 的命令集（如 Read, Write, Identify），而不再使用 SD 的 CMD17/CMD24 等。

### SD 卡的启动与读写流程

在 SD 协议下，SD 卡的启动与读写流程可以被归纳为以下流程图：

``` mermaid
flowchart TD
    Start([上电复位]) --> Idle[/Idle 状态/]

    subgraph 卡识别阶段
        Idle --> CMD0[CMD0: 软件复位]
        CMD0 --> CMD8{{"CMD8: 电压匹配\n（仅SDHC/SDXC）"}}
        CMD8 -- "有响应" --> ACMD41_SD[ACMD41: 发送OCR\n（附HCS标志）]
        CMD8 -- "无响应" --> ACMD41_SC[ACMD41: 发送OCR\n（SDSC卡）]

        ACMD41_SD --> CheckBusy1{{"卡Busy?"}}
        ACMD41_SC --> CheckBusy2{{"卡Busy?"}}
        CheckBusy1 -- "Yes" --> CMD2
        CheckBusy1 -- "No" --> ACMD41_SD
        CheckBusy2 -- "Yes" --> CMD2
        CheckBusy2 -- "No" --> ACMD41_SC

        CMD2[CMD2: 获取CID] --> CMD3[CMD3: 获取/分配RCA]
        CMD3 --> Standby[/Standby 状态/]
    end

    subgraph 数据传输准备阶段
        Standby --> CMD7[CMD7: 选中卡]
        CMD7 --> Tran[/Transfer 状态/]
        Tran --> CMD9[CMD9: 获取CSD\n（解析容量等参数）]
        CMD9 --> CMD16[CMD16: 设置块大小\n（通常为512B）]
        CMD16 --> Optional{{"切换高速模式?"}}
        Optional -- "Yes" --> CMD6[CMD6: 切换总线宽度/频率]
        Optional -- "No" --> Ready
        CMD6 --> Ready[/准备就绪/]
    end

    subgraph 读写操作阶段
        Ready --> ReadOrWrite{{"操作类型"}}

        ReadOrWrite -- "单块读" --> CMD17[CMD17]
        ReadOrWrite -- "多块读" --> CMD18[CMD18]
        ReadOrWrite -- "单块写" --> CMD24[CMD24]
        ReadOrWrite -- "多块写" --> CMD23_25[CMD23+CMD25]

        CMD17 --> DataTransfer[通过数据线传输数据\n主机处理DMA/PIO]
        CMD18 --> DataTransfer
        CMD24 --> DataTransfer
        CMD23_25 --> DataTransfer

        DataTransfer --> CheckStop{{"需要停止?"}}
        CheckStop -- "CMD18多块读" --> CMD12[CMD12: 停止传输]
        CheckStop -- "其他" --> Finish([读写完成])
        CMD12 --> Finish
    end

    %% 样式定义
    classDef command fill:#e1f5fe,stroke:#01579b,stroke-width:2px;
    classDef state fill:#f3e5f5,stroke:#4a148c,stroke-width:2px;
    class CMD0,CMD8,ACMD41_SD,ACMD41_SC,CMD2,CMD3,CMD7,CMD9,CMD16,CMD6,CMD17,CMD18,CMD24,CMD23_25,CMD12 command;
    class Idle,Standby,Tran,Ready state;
```

#### 启动阶段

SD 协议规定启动时必须进行 RCA 地址分配与 CRC 校验。

__上电与卡识别阶段 (Card Identification Mode)__：

* CMD0 (GO_IDLE_STATE): 广播命令，让总线上所有的卡进入空闲状态。
* CMD8 (SEND_IF_COND): 接口条件检查。主机发送电压范围，卡如果支持该电压则返回。这是识别 SDHC/SDXC 卡的关键。
* ACMD41 (SD_SEND_OP_COND): 循环发送，直到卡返回“准备就绪”。在此过程中，卡会告知主机它的工作电压范围以及是否为高容量卡。

__枚举与地址分配__：

* CMD2 (ALL_SEND_CID): 获取卡的唯一标识号（CID）。卡在发送完 CID 后进入“识别状态”。
* CMD3 (SEND_RELATIVE_ADDR): 要求卡发布一个相对卡地址 (RCA)。在 SD 模式下，后续的所有通信都将通过这个 RCA 来指定目标卡。一旦获得 RCA，卡就进入了“待机状态”。

__数据传输准备__：

* CMD9 (SEND_CSD): 读取卡特定数据（CSD）寄存器，获取卡的容量、读写块大小等参数。
* CMD7 (SELECT/DESELECT_CARD): 主机通过发送之前获得的 RCA 来选中某张卡。选中后，卡进入“传输状态”，此时才能进行读写操作。
* ACMD6 (SET_BUS_WIDTH): （可选但常用）将总线宽度从 1-bit 切换到 4-bit 以实现最高速度。

#### OS 读取阶段

##### 第一阶段：控制器物理层初始化（硬件准备）

在发送任何 CMD 命令之前，驱动程序必须先让 SoC 内部的 SD 控制器（如 DWC_mobile_storage）“活”过来：

* 时钟与电源申请：驱动程序向内核申请开启 SDIO 控制器的时钟（Clock）并提供工作电压（VCC/VCCQ）。
* 控制器复位：对控制器内部寄存器进行软复位，清除之前的状态或错误标志。
* 中断注册：驱动程序注册中断处理函数（ISR）。这样当命令发送完毕或数据传输完成时，控制器能通过中断信号通知 CPU，而不是让 CPU 死等。
* 配置 DMA：初始化内部 DMA（如 IDMAC）。这是 SD 模式高速传输的灵魂，必须提前分配好用于存放数据的内存缓冲区（Buffer）。

##### 第二阶段：协议层初始化

驱动程序通过向控制器的“命令寄存器”写入值，来触发以下步骤：

* 低速握手：以 400kHz 的安全频率执行 CMD0 -> CMD8 -> ACMD41。
* 卡识别与寻址：执行 CMD2 (获取 CID) 和 CMD3 (获取 RCA 地址)。

##### 第三阶段：读取数据的执行流程（实际操作）

一旦卡进入了“传输状态（Transfer State）”，当上层应用（如文件系统）发出读取请求时，驱动程序执行以下操作：

* 设置块长度 (CMD16)：通常设置为 512 字节（现代 SDHC 默认为 512，但驱动会确认）。
* 准备 DMA 描述符：驱动告诉 DMA：“请把从 SD 卡读取的数据放在内存地址 0xXXXX 处”。
* 发送读命令：
  * 如果是读一个扇区：发送 CMD17 (READ_SINGLE_BLOCK)。
  * 如果是连续读多个扇区：发送 CMD18 (READ_MULTIPLE_BLOCK)。

##### 等待硬件完成

* 控制器自动处理 4 根数据线上的位流。
* 控制器自动计算并校验 CRC16。
* 数据通过 DMA 自动搬运到内存。
* 结束传输 (CMD12)：如果是多块读取，在读完指定数量后，驱动发送 CMD12 来停止传输。
