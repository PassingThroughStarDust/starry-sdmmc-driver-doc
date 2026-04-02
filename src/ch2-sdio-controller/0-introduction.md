# SDIO 控制器

操作系统并非直接通过 SD 卡的引脚来控制读写，而是借助专门的硬件控制器。本章将介绍 Synopsys DesignWare DW-MSHC 控制器。在 VisionFive2 开发板上，它被集成在 JH7110 CPU 中。

## 参考资料

1. [Synopsys DWC_mshc 官方 IP 目录](https://www.synopsys.com/dw/ipdir.php?c=dwc_mshc)
2. [Rockchip DW-MSHC 扩展绑定文档](https://github.com/mopplayer/Firefly-RK3288-Kernel-With-Mali764/blob/master/Documentation/devicetree/bindings/mmc/rockchip-dw-mshc.txt)
3. [Infineon AURIX SD/eMMC 接口培训（含 DWC_mshc 描述）](https://www.infineon.com/assets/row/public/documents/10/56/infineon-aurix-sd-and-emmc-interface-training-en.pdf?fileId=5546d462766cbe86017690029417063a)
4. [Linux 内核 synopsys-dw-mshc 设备树绑定文档](https://www.kernel.org/doc/Documentation/devicetree/bindings/mmc/synopsys-dw-mshc.txt)
5. [OpenBSD dwmshc 驱动手册](https://man.openbsd.org/dwmshc.4)
6. [Linux 内核 sdhci-of-dwcmshc.c 驱动源码](https://github.com/torvalds/linux/blob/master/drivers/mmc/host/sdhci-of-dwcmshc.c)
7. [StarFive JH7110 Datasheet](https://doc-en.rvspace.org/JH7110/Datasheet/)
