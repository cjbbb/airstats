<div align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo-dark.png">
  <img src="docs/logo-light.png" alt="AirStats" width="104">
</picture>

# AirStats

适用于 macOS 的轻量菜单栏监控工具

![浅色菜单栏示例](docs/load-light.png) ![深色菜单栏示例](docs/load-dark.png)

[下载最新版本](https://github.com/cjbbb/airstats/releases/latest) · [上游项目](https://github.com/byrencheema/airstats)
</div>

默认显示 CPU、GPU、内存压力和系统功率。点击菜单栏查看详细数据，右键打开设置。界面默认使用简体中文，可在「设置 → 通用 → 语言」切换到 English。

每次打开下拉面板时，所有详情默认收起。展开 CPU、GPU 或内存可查看当前用户占用最高的 5 个进程，点击左侧 × 可选择结束或强制结束。GPU 进程用量取决于驱动是否提供计时数据。

电池一栏显示充放电功率和剩余电量。温度一栏显示 CPU 传感器的平均值，展开可查看其他可用传感器。

## 颜色与刷新

| 指标 | 绿色 | 黄色 | 红色 |
| --- | --- | --- | --- |
| CPU 和 GPU 使用率 | 低于 60% | 60% 至不足 85% | 85% 及以上 |
| 内存压力 | 正常 | 警告 | 严重 |
| 系统功率 | 低于 10 W | 10 W 至不足 20 W | 20 W 及以上 |

启用菜单栏「系统功率」后，默认每秒读取一次 SMC 的 PSTR。机型不支持时回退到较慢的电池遥测。已有配置可在「设置 → 菜单栏」添加该项目。

内存使用率和内存压力都按 macOS 内核报告的压力等级着色。使用率显示已用内存占比，压力百分比根据常驻内存和压缩内存估算。颜色和数值可能不会同时变化。可在「设置 → 菜单栏」关闭按负载着色，改用自定义颜色。

默认每秒刷新一次。关闭菜单栏项目后，采样间隔默认延长到 4 秒。锁屏和睡眠时暂停采样。此分支已移除桌面组件和自动更新，后续版本可从「关于」打开 GitHub 发布页查看。

## 安装

支持 macOS 14 及以上版本，兼容 Apple 芯片和 Intel。发布的通用版仅使用本地签名，未经 Apple 公证。若 macOS 阻止打开，可在本机从源码构建。

本分支单独存储设置和历史记录，目录为 `~/Library/Application Support/AirStats-cjbbb`。建议退出上游版后再启动本版本，避免重复采样。如需沿用旧布局，可在「关于」导入原版导出的设置。

## 从源码构建

```sh
git clone https://github.com/cjbbb/airstats.git
cd airstats
Scripts/build.sh release
open .build/release/AirStats.app
```

构建需要 Swift 6 和 macOS SDK。测试与开发说明见 [CONTRIBUTING.md](CONTRIBUTING.md)。

## English

This fork of [AirStats](https://github.com/byrencheema/airstats) defaults to Simplified Chinese. Right-click the menu bar item and choose **设置 → 通用 → 语言 → English**. The change takes effect immediately. The universal build supports macOS 14 and later. It is ad hoc signed and has no Apple notarization. You can build it locally using the commands above.

## 许可

基于 Byren Cheema 的 AirStats 开发，沿用 [MIT 许可证](LICENSE)。
