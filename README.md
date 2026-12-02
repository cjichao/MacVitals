# MacVitals

一个 SwiftUI 原生 Mac 性能仪表。CPU、GPU 和内存默认每秒采样，趋势图可查看最近 1、5 或 15 分钟。应用需要 macOS 14 或更新版本。

可从 macOS 顶部菜单栏或主窗口右上角打开「设置」，也可以按 `⌘,`。设置可调整更新频率（每 1、5 或 10 秒）、趋势时间范围、外观、菜单栏显示和持续高负载提醒。CPU 表盘下方的「核心详情」会显示每个逻辑核心的实时使用率。

GPU 卡片显示驱动报告的装置使用率和系统内存占用，以及 GPU 型号与核心数。硬件未提供的字段显示为「—」。

内存卡片显示内存压力和已用交换空间。「内存详情」还提供最近 60 秒的压力变化、内存用量明细、交换空间用量和硬件规格。容量用 GiB 显示。标称速率来自 macOS 系统信息，[Apple 公布的 M5 峰值带宽](https://support.apple.com/en-us/125405)用 GB/s 单独显示。

## 从源码构建 App

需要 macOS 14 或更新版本，以及 Apple Command Line Tools。如果还没安装，在终端运行 `xcode-select --install`，等安装完成后继续。

在终端运行以下命令来克隆仓库并构建 App。

```sh
git clone https://github.com/cjichao/MacVitals.git
cd MacVitals
./scripts/build-app.sh
```

构建完成后，在 Finder 中双击 `dist/MacVitals.app`，或在项目目录运行 `open dist/MacVitals.app`。也可以运行 `./scripts/build-app.sh --open`，在构建完成后自动打开 App。

## 开发

安装了 Xcode 的话，也可以打开 `Package.swift` 查看和调试源码。自定义图标的绘制源码在 `scripts/make-icon.swift`，修改后运行 `./scripts/build-icon.sh` 更新图标。

## 指标说明

CPU 使用率按全机非空闲 CPU 时间占比计算。内存显示应用所用物理页、有线内存（wired memory）和压缩器占用的估计总量，可回收的文件缓存不算作已用。内存使用 GiB（每 GiB 为 1024³ 字节），读数可能和「活动监视器」略有差异。
