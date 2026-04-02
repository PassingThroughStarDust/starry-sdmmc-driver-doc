# StarryOS SD/MMC 驱动部署文档

本文档旨在记录与指导 StarryOS 操作系统中 SD/MMC 驱动的部署流程。文档内容主要涵盖以下几个部分：

1. 提供 SD 卡基本介绍。
2. 针对 SDIO 控制器进行介绍，重点分析 Synopsys DesignWare SD/MMC 控制器的特性。
3. 介绍 StarryOS 驱动层设计，阐述系统的驱动架构基础。
4. 介绍基于 simple-sdmmc 项目的 SD/MMC 驱动项目开发，说明驱动的实现方式，并提供一些优化的方案。
5. 详述在星光 2 上部署 StarryOS 并测试 SD/MMC 驱动的过程与实践结果。
6. 介绍在 StarryOS 中设计 SD/MMC 测试集与进行测试的方法。
7. 介绍 rust 异步机制。
