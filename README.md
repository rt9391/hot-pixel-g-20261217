# HoT Pixel G · 苦痛殿堂像素光影增强 Mod

[下载 HoT-Pixel-G.zip / Download the mod](https://github.com/rt9391/hot-pixel-g-20261217/releases/download/v2026.12.21/HoT-Pixel-G.zip) · Windows · 451 MiB · [v2026.12.21 更新说明](https://github.com/rt9391/hot-pixel-g-20261217/releases/tag/v2026.12.21)

## 这是什么

HoT Pixel G 是《苦痛殿堂》（Halls of Torment）的非官方画面增强 Mod。它保留原来的像素风格，让火焰、技能和场景灯照亮附近的角色与地面，让障碍物投下阴影，并为地面和墙面加入间接光。部分角色动作和技能特效使用了补帧动画。

## 截图

游戏内 2560×1440 实机画面：

![奥术、火焰、冰霜与闪电光效交织的战场](screenshots/01-hero-arcane-fire-storm.jpg)

| | |
|:--:|:--:|
| ![火焰照亮石像与地面，障碍物投下长影](screenshots/02-firelight-shadow.jpg)<br>火焰照亮石像并投下长影 | ![全局光照下的角色与地面](screenshots/03-global-illumination.jpg)<br>Radiance Cascades 全局光照 |
| ![绿色光照亮怪物群](screenshots/04-greenlight-crowd.jpg)<br>绿色光源下的怪群与长影 | ![冰霜光球把地面染成青色](screenshots/05-ice-orbs.jpg)<br>冰霜光球照亮地面 |
| ![闪电照亮战场](screenshots/06-lightning-storm.jpg)<br>闪电照亮战场 | ![篝火与反弹光](screenshots/07-fire-bounce.jpg)<br>篝火光与地面反弹光 |

## 安装与使用

1. 先在 Windows 上安装 Steam 版《苦痛殿堂》本体。
2. 下载上方的 **HoT-Pixel-G.zip**，完整解压到新的独立文件夹。GitHub 自动生成的 Source code 压缩包缺少运行所需的预制资源。
3. 双击 **Start-Mod.cmd**，启动器会查找 Steam 安装目录并核对游戏文件。
4. 游戏中按 **F7** 循环切换原始光照、直接光、直接光加反弹光和 Radiance Cascades 全局光照。默认使用全局光照。

如果找不到游戏，可在解压目录打开 PowerShell，指定游戏文件夹，例如

```powershell
.\Start-Mod.cmd -GameDirectory "D:\Games\Halls of Torment"
```

此版本只支持与随包 compatibility.json 匹配的游戏文件。游戏更新后如果校验失败，请等待兼容版本。要恢复原版，从 Steam 正常启动游戏即可。

**可选存档**：[HoT_profile.dat](https://github.com/rt9391/hot-pixel-g-20261217/releases/download/v2026.12.21/HoT_profile.dat)（2026-12-21）。安装 Mod 无需下载存档。替换会覆盖自己的进度，请先退出游戏并备份原存档，留意 Steam 云同步方向。

## 已知问题与反馈

- [#1 着火敌人附近的地面反光过亮、范围过大](https://github.com/rt9391/hot-pixel-g-20261217/issues/1)
- [#2 战斗后期同屏敌人极多时严重掉帧](https://github.com/rt9391/hot-pixel-g-20261217/issues/2)

反馈画面问题时，可运行 **Start-Snapshot.cmd**。它与普通入口共用渲染管线，额外提供抓帧功能。按 **F8** 直接保存，或按 **Shift+F8** 定格，左键标点后按 **F8** 保存。快照保存在游戏目录的 `gi_snapshots` 文件夹中。

## English

An unofficial Windows graphics mod for **Halls of Torment**. It adds dynamic lighting, shadows, indirect light and smoother animation for selected characters and effects. A compatible Steam installation is required.

The screenshots above are in-game captures of the lighting, shadows and skill light effects.

Download **HoT-Pixel-G.zip** from Releases, extract it to a separate folder and run **Start-Mod.cmd**. Press **F7** in game to cycle lighting modes. Launch the game normally through Steam to play without the mod.

## Credits

本项目与 Chasing Carrots 无隶属关系。角色和特效图集基于原游戏美术制作，原游戏与美术归各自权利人所有。下载包不含游戏主程序或主资源包。

The Radiance Cascades shader is adapted from Sohojoe's work. See runtime/RadianceCascades.comp and runtime/RadianceCascades-LICENSE.txt in the download for attribution and the Apache 2.0 license.

**ZIP SHA-256** `6860c61795445ad2c63430664abae500c23908593054e0394e5b9d5aaf25b99f`
