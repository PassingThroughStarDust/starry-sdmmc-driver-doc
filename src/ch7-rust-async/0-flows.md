
# SD 卡异步化流程

``` mermaid
flowchart LR
  HW[SD 卡硬件 - SDHCI 控制器] --> DRV[同步 SD 驱动 - bcm2835-sdhci / ArceOS SDHCI]
  DRV --> BLK[块设备抽象层 BlockDevice trait]
  BLK --> FS[文件系统 - FAT / ext2 等]
  BLK --> ASYNC_DRV[异步块设备封装 - async BlockDevice]
  ASYNC_DRV --> RUNTIME[内核异步运行时 - executor, waker, Future]
  RUNTIME --> NET[网络子系统 - smoltcp / lwIP]
  RUNTIME --> APP[内核态应用 / Linux App]

  DRV -.参考.-> ASYNC_DRV
  RUNTIME -.参考.-> TOKIO_URING[tokio-uring: io_uring 用户态运行时]
  NET -.参考.-> SMOLTCP[smoltcp: 事件驱动 TCP IP 栈]
  NET -.参考.-> ARCEOS_LWIP[arceos-lwip: ArceOS 上的 lwIP 集成]
```
