# 在 VisionFive2 上运行 StarryOS

## JH7110 启动过程概述

具体请参考 RVSpace 的[昉·惊鸿-7110启动手册](https://doc.rvspace.org/VisionFive2/Developing_and_Porting_Guide/JH7110_Boot_UG/JH7110_SDK/boot_flow.html)

## 使用 TFTP 服务器将 Starry binary 直接加载到内存中并启动

> [!IMPORTANT]
> 由于 Starry 在链接脚本中硬编码了虚拟地址，这会导致编译产生的 `starry_visionfive2.elf` 的元数据中包含虚拟地址，而这会导致 U-Boot 的 bootelf 命令失效。因此，请使用去除元数据的 `starry_visionfive2.bin` 文件。若您只有 `elf` 版本的 Starry 镜像，可以采用如下命令获得 `bin` 版本的镜像：
>
> ``` shell
> rust-objcopy --strip-all path/to/starry_visionfive2.elf -O binary path/to/starry_visionfive2.bin
> ```

VisionFive2 使用的 U-Boot 支持 TFTP 协议，这允许我们将编译好的 Starry 二进制文件传输到 开发板的内存中，并在内存中直接启动。这种方案操作较为便捷，但由于 Starry 的镜像只保存在内存中，当开发板重启或者断电后就会丢失，必须重新传输。

### 将文件系统镜像烧录到 SD 卡中

Starry 在启动过程中会检测磁盘中的文件系统，由于 Starry 默认支持 ext4 格式的文件系统，使用 SD 卡默认的 FAT 文件系统会导致报错，故需要我们手动烧录一个 ext4 的文件系统到 SD 卡中。

#### 获得文件系统镜像

Starry 已经提供了 `rootfs-riscv64.img` 作为文件系统镜像，只须在项目源代码的根目录中运行以下命令下载即可：

``` shell
make rootfs
```

正常情况下，当命令执行完毕后，可以在项目根目录中看到 `rootfs-riscv64.img` 文件。

#### 将文件系统镜像刷写到 SD 卡中

将格式化后的 microSD 卡插入读卡器并连接到 PC 主机上，待主机识别到 microSD 卡后，可以使用烧录软件或者命令行工具将 `rootfs-riscv64.img` 烧录入 microSD 卡。

##### 使用软件进行烧录

[balenaEtcher](https://etcher.balena.io/) 等软件具有多种版本，支持在不同的操作系统上运行。

##### 在 Linux 或 MacOS 环境下通过 `dd` 命令进行烧录

1. **确认 SD 卡的设备路径**：
    在插入 SD 卡之前和之后，分别查看设备列表，以确定 SD 卡到底是哪个设备（是 `/dev/sdb` 还是 `/dev/mmcblk0` 等）。

    插入 SD 卡后，执行：

    ``` shell
    lsblk
    ```

    或者

    ``` shell
    sudo fdisk -l
    ```

    **如何判断某设备是否为 SD 卡**：

    - 看大小：找到容量匹配的那一项。
    - 看名称：
      - 如果是 USB 读卡器，通常是 /dev/sdb、/dev/sdc 等。
      - 如果是树莓派等开发板的内置卡槽，通常是 /dev/mmcblk0。
    - 重要： 假设 SD 卡识别为 /dev/sdb，那么要写入的目标就是 /dev/sdb（不要带分区号，比如不要写成 /dev/sdb1，因为要烧录整个镜像覆盖整个卡）。

2. **卸载 SD 卡（重要）**：
    如果系统自动挂载了 SD 卡的分区，必须先卸载它，否则 `dd` 可能会失败或数据损坏。

    ``` shell
    # 假设你的 SD 卡挂载在 /dev/sdb1 和 /dev/sdb2
    sudo umount /dev/sdb*
    ```

    (如果提示未挂载，忽略即可)

3. **执行烧录命令**：
    这是核心步骤。请务必仔细检查 of= 后面的路径是否正确！

    ``` shell
    sudo dd if=/path/to/your/image.img of=/dev/sdX bs=4M status=progress conv=fsync
    ```

    参数详解：
       - if=/path/to/your/image.img：输入文件，即要烧录的 `img` 文件路径。
       - of=/dev/sdX：输出文件，即 SD 卡的设备路径（这里是危险点，千万不能写错！）。
       - bs=4M：块大小。设置为 4M 可以显著提高读写速度。
       - status=progress：显示进度。没有这个参数，dd 默认是静默运行的，直到结束用户才知道完成了，加上这个可以看到实时进度。
       - conv=fsync：确保在命令结束前，所有数据都真正写入了物理设备，而不是仅仅缓存在内存里。这对于保证数据完整性非常重要。

4. **确保数据写入完成**
   虽然使用了 `conv=fsync`，但为了保险起见，命令结束后可以执行一次：

    ``` shell
    sync
    ```

    执行完后，拔出 SD 卡即可。

**在 WSL 环境下烧录的预备工作**
若要在 WSL 来烧录，请先在 Windows 中通过 usbipd 将端口映射映射到 WSL 内，即可使用上述命令。值得注意的是，在测试中发现在部分主机上使用 WSL 进行烧录的失败率较高，表现为 `dd` 命令提前退出、烧录镜像不完整或者数据改变等情况，因此请在烧录完成后测试镜像是否损坏。使用 usbipd 进行映射的具体步骤为：

1. Windows 端安装 `usbipd-win`
    这是用于将 USB 设端共享出去的工具。
    打开 Windows PowerShell (管理员权限)，执行：

    ``` powershell
    winget install --interactive --exact dorssel.usbipd-win
    ```

    （安装完成后，建议重启一下 PowerShell 窗口）

2. WSL 端安装 USB 支持
    打开 WSL 终端，确保内核支持 USB 并安装工具：

    ``` shell
    sudo apt install linux-tools-generic hwdata
    sudo update-alternatives --install /usr/local/bin/usbip usbip /usr/lib/linux-tools/*-generic/usbip 20
    ```

3. 查找设备 BUSID
    在 PowerShell (管理员) 中运行：

    ``` powershell
    usbipd list
    ```

    可以看到类似下面的输出：

    ``` text
    Connected:
    BUSID  DEVICE                                                        STATE
    1-2    Silicon Motion, Inc. - Flash Drive                            Not shared
    1-3    Realtek USB GbE Family Controller                             Not shared
    ```

    找到 SD 卡读卡器对应的设备，记下它的 BUSID（例如 1-2）。通常设备名称里会有 “Flash Drive”、“Reader” 或 “Storage” 等字样。

4. 绑定设备
    默认情况下设备状态是 Not shared，需要先绑定。

    在 PowerShell (管理员) 中运行：

    ``` powershell
    # 将 1-2 替换为实际的 BUSID
    usbipd bind --busid 1-2
    ```

5. 附加到 WSL (Attach)
    将设备连接到 WSL。

    在 PowerShell (管理员) 中运行：

    ``` powershell
    # 将 1-2 替换为你实际的 BUSID
    usbipd attach --wsl --busid 1-2
    ```

    如果成功，你会看到提示“Successfully attached to WSL”。此时 Windows 的“安全删除硬件”图标处的读卡器可能会消失，这代表控制权已转移。

#### 检测烧录的镜像是否有损坏

##### 检查 magic number

1. 在 Windows 上使用 PowerShell 脚本进行检测
    以下脚本可以检查 microSD 卡中 `rootfs-riscv64.img` 的 magic number 来初步判断镜像是否损坏。这里的示例使用的是容量 119 GB 的 SD 卡（标定容量为 128 GB），在使用前请根据实际情况调整 PowerShell 脚本中的数值大小：

    ``` powershell
    # Find the SD card disk number (adjust size range to match your 119GB card)
    $disk = Get-Disk | Where-Object { $_.Size -gt 100GB -and $_.Size -lt 150GB }
    $diskNum = $disk.Number
    Write-Host "SD card is PhysicalDrive$diskNum"

    # Read superblock at byte offset 1024
    $stream = [System.IO.File]::Open("\\.\PhysicalDrive$diskNum", 'Open', 'Read', 'ReadWrite')
    $null = $stream.Seek(1024, [System.IO.SeekOrigin]::Begin)
    $buf = New-Object byte[] 256
    $null = $stream.Read($buf, 0, 256)
    $stream.Close()

    $magic   = [BitConverter]::ToUInt16($buf, 0x38)
    $incompat = [BitConverter]::ToUInt32($buf, 0x60)
    Write-Host ("magic:    0x{0:x4} (expect ef53)" -f $magic)
    Write-Host ("incompat: 0x{0:x8} (expect 00000242)" -f $incompat)
    ```

2. 在 Linux / MacOS 中使用 Shell 脚本检测

(TODO)

### 使用USB转串口转换器连接 VisionFive2 并启动

在使用前，请确保 PC 主机操作系统中已经安装 CH340 或者 CH341 驱动，同时刷写了文件系统镜像的 microSD 卡已经插入 VisionFive2 上的 microSD 卡插槽且连接稳固。
具体的启动流程请参考 [昉·星光 2单板计算机快速参考手册](https://doc.rvspace.org/VisionFive2/Quick_Start_Guide/VisionFive2_QSG/using_a_usb_to_serial_converter%20-%20vf2.html)，也可以参考[广东龙芯2K1000星云板快速使用指南](https://gitee.com/open-loongarch/docs-2k1000)的`第一章 2k1000 使用准备工作`使用 MobaXterm 作为串口软件替代。

### 在 PC 上搭建 TFTP 服务器

#### Windows 平台

可以使用如 [tftpd64](https://pjo2.github.io/tftpd64/) 等工具。

#### Linux/MacOS 平台

以 Ubuntu 为例，执行以下步骤：

1. 通过以下命令在主机PC上安装TFTP服务器：

    ``` shell
    sudo apt-get update
    sudo apt install tftpd-hpa
    ```

2. 检查服务器状态：

    ``` shell
    sudo systemctl status tftpd-hpa
    ```

3. 配置 TFTP 服务器：

    ``` shell
    sudo nano /etc/default/tftpd-hpa
    ```

4. 创建一个目录（名称随意，这里使用 `tftp` 作为名称示例），它将被用于存放用户的待传输文件，在这里即 `starry_visionfive2.bin` 文件：

    ``` shell
    sudo mkdir -p /path/to/tftp
    ```

5. 在 tftpd-hpa 中，设置以下变量：

    ``` text
    TFTP_USERNAME="tftp"
    TFTP_DIRECTORY="/path/to/tftp"
    TFTP_ADDRESS=":69"
    TFTP_OPTIONS="--secure"
    ```

    其中 `TFTP_DIRECTORY` 指待传输文件的存放路径，也就是第 4 步中我们创建的目录。

6. 重启 TFTP 服务器以更新配置

    ``` shell
    sudo systemctl restart tftpd-hpa
    ```

7. 如果不想让 TFTP 服务器一直开启，可以使用以下命令关闭它：

    ``` shell
    sudo systemctl stop tftpd-hpa
    ```

8. 如果想设置/关闭 TFTP 服务器开机自启，可以使用以下命令：
    设置开机自启：

    ``` shell
    sudo systemctl enable tftpd-hpa
    ```

   关闭开机自启：

    ``` shell
    sudo systemctl disable tftpd-hpa
    ```

9. 检查 TFTP 服务器当前状态：

    ``` shell
    sudo systemctl status tftpd-hpa
    ```

### 将 `starry_visionfive2.bin` 传输到内存中并启动

#### 硬件准备

将以太网电缆的一端连接到昉·星光 2 RJ45接口上，将另一端连接到路由器(在这里)上。将 VisionFive2 上的启动模式设置为 `1-bit QSPI Nor Flash` 模式，具体可参考[昉·星光 2单板计算机快速参考手册](https://doc.rvspace.org/VisionFive2/Quick_Start_Guide/VisionFive2_SDK_QSG/boot_mode_settings.html)。

##### 设置主机以太网 IP

PC 主机与 VisionFive2 开发板间通过 TFTP 传输数据需要保证双方的 IP 在同一子网下。

在 Linux 中可以通过如下命令设置：

``` shell
ip addr add 192.168.1.2/24 dev enp4s0
```

其中的示例网卡号 enp4s0 应当替换为当前主机下的对应网卡号，可以通过如下命令查询：

``` shell
ip link show
```

在 Windows 中，...

(TODO)

#### 通过 U-Boot 加载并启动 `starry_visionfive2.bin`

1. 打开 VisionFive2 ，等待它进入 U-Boot 命令行界面。

2. 在 U-Boot 命令行界面中，使用如下命令查询 U-Boot 环境变量：

    ``` shell
    printenv
    ```

    确保U-Boot 环境变量中 `serverip` 值为上一步设置的主机 IP，且 `ipaddr` 与 `serverip` 在同一子网下。

    若 `ipaddr` 或 `serverip` 没有设置，则通过以下命令设置并保存：

    ``` shell
    setenv serverip 192.168.1.2
    saveenv
    setenv ipaddr 192.168.1.10
    saveenv
    ```

    设置完毕并保存后，请再查询环境变量确定设置是否成功，可以使用命令：

    ``` shell
    printenv serverip ipaddr
    ```

3. 使用 `ping` 命令来确定主机与开发板间的网络连接是否正常：

   ``` shell
   ping 192.168.1.2
   ```

4. 通过环境变量可以得知，U-Boot 会将操作系统镜像默认加载到 `0x40200000` 地址。故将主机中的 `starry_visionfive2.bin` 导入该地址并启动：

    ``` shell
    tftpboot 0x40200000 starry_visionfive2.bin
    go 0x40200000
    ```

## 将 Starry 烧录到 SD 卡中并从 SD 卡中启动

真实的部署环境中很多是直接从磁盘直接启动，这种方案可以保证在重启或者关机后镜像也不会丢失。

(TODO)
