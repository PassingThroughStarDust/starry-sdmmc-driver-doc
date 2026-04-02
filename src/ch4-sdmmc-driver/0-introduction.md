# StarryOS SD/MMC 驱动代码解读与再开发

这里将解读 StarryOS 目前使用的 simple-sdmmc 驱动，并在此基础上添加功能，目标是引入 Rust 异步机制来提高 I/O 性能。

## 参考资料

1. [simple-sdmmc 原仓库](https://github.com/Starry-OS/simple-sdmmc)
