# StarryOS SD卡驱动层文档

## 1. 概述

StarryOS的SD卡驱动层是一个分层设计的块设备驱动系统，基于ArceOS的模块化架构构建。该驱动支持SD/MMC存储卡，特别针对VisionFive2开发板（基于JH7110 SoC）进行了优化。

### 1.1 架构层次

``` text
┌─────────────────────────────────────────────────────────────┐
│                     应用层 (Application)                      │
├─────────────────────────────────────────────────────────────┤
│                     文件系统层 (axfs)                          │
├─────────────────────────────────────────────────────────────┤
│                     驱动管理层 (axdriver)                      │
│  ┌─────────────────────────────────────────────────────┐    │
│  │  BlockDriverOps Trait                               │    │
│  │  - read_block()                                     │    │
│  │  - write_block()                                    │    │
│  │  - flush()                                          │    │
│  │  - num_blocks()                                     │    │
│  └─────────────────────────────────────────────────────┘    │
├─────────────────────────────────────────────────────────────┤
│                     块设备实现层 (axdriver_block)              │
│  ┌─────────────────────────────────────────────────────┐    │
│  │  SdMmcDriver                                        │    │
│  │  - SD/MMC 协议实现                                   │    │
│  │  - 硬件寄存器操作                                     │    │
│  └─────────────────────────────────────────────────────┘    │
├─────────────────────────────────────────────────────────────┤
│                     硬件抽象层 (axhal)                        │
│  - 内存映射                                                   │
│  - 中断管理                                                   │
│  - 时钟管理                                                   │
└─────────────────────────────────────────────────────────────┘
```

## 2. 核心组件

### 2.1 驱动管理模块 (axdriver)

驱动管理模块负责设备的探测、注册和统一管理。

**源码位置**: `arceos/modules/axdriver/`

#### 2.1.1 驱动注册

```rust
// 文件: arceos/modules/axdriver/src/drivers.rs

cfg_if::cfg_if! {
    if #[cfg(block_dev = "sdmmc")] {
        pub struct SdMmcDriver;
        register_block_driver!(SdMmcDriver, axdriver_block::sdmmc::SdMmcDriver);

        impl DriverProbe for SdMmcDriver {
            fn probe_global() -> Option<AxDeviceEnum> {
                let sdmmc = unsafe {
                    axdriver_block::sdmmc::SdMmcDriver::new(
                        axhal::mem::phys_to_virt(axconfig::devices::SDMMC_PADDR.into()).into(),
                    )
                };
                Some(AxDeviceEnum::from_block(sdmmc))
            }
        }
    }
}
```

**功能说明**:

- `SdMmcDriver` 结构体封装了SD/MMC驱动实例
- `register_block_driver!` 宏注册驱动到块设备系统
- `probe_global()` 方法在系统启动时探测SD卡设备
- 通过 `axconfig::devices::SDMMC_PADDR` 获取MMIO基地址
- `axhal::mem::phys_to_virt` 将物理地址转换为虚拟地址

#### 2.1.2 块设备Trait

```rust
// 文件: arceos/modules/axdriver/src/prelude.rs

#[cfg(feature = "block")]
pub use {crate::structs::AxBlockDevice, axdriver_block::BlockDriverOps};
```

`BlockDriverOps` trait定义了块设备的标准操作接口：

| 方法 | 功能 | 参数 |
| ------ | ------ | ------ |
| `read_block()` | 读取单个数据块 | block_id, buffer |
| `write_block()` | 写入单个数据块 | block_id, buffer |
| `flush()` | 刷新写缓存 | - |
| `num_blocks()` | 获取总块数 | - |
| `block_size()` | 获取块大小 | - |

#### 2.1.3 设备类型封装

```rust
// 文件: arceos/modules/axdriver/src/structs/dyn.rs

/// 块存储设备的统一类型
#[cfg(feature = "block")]
pub type AxBlockDevice = Box<dyn BlockDriverOps>;

impl super::AxDeviceEnum {
    /// 构造块设备实例
    #[cfg(feature = "block")]
    pub fn from_block(dev: impl BlockDriverOps + 'static) -> Self {
        Self::Block(Box::new(dev))
    }
}
```

### 2.2 Cargo特性配置

```toml
# 文件: arceos/modules/axdriver/Cargo.toml

[features]
block = ["dep:axdriver_block"]
sdmmc = ["block", "axdriver_block/sdmmc", "dep:axhal", "dep:axconfig"]
```

**特性依赖关系**:

- `sdmmc` 特性启用SD/MMC驱动支持
- 自动启用 `block` 特性（块设备支持）
- 依赖 `axhal`（硬件抽象层）和 `axconfig`（配置管理）
