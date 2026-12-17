# HoT Pixel G · 苦痛殿堂像素光影增强 Mod

[下载 HoT-Pixel-G.zip / Download the mod](https://github.com/rt9391/hot-pixel-g-20261217/releases/download/v2026.12.17/HoT-Pixel-G.zip) · Windows · 449 MiB

## 这是什么

HoT Pixel G 是《苦痛殿堂》（Halls of Torment）的非官方画面增强 Mod。它保留原来的像素风格，让火焰、技能和场景灯照亮附近的角色与地面，让障碍物投下阴影，并为地面和墙面加入间接光。部分角色动作和技能特效使用了补帧动画。

## 安装与使用

1. 先在 Windows 上安装 Steam 版《苦痛殿堂》本体。
2. 下载上方的 **HoT-Pixel-G.zip**，完整解压到独立文件夹。GitHub 自动生成的 Source code 压缩包只含仓库说明。
3. 双击 **Start-Mod.cmd**，启动器会查找 Steam 安装目录并核对游戏文件。
4. 游戏中按 **F7** 循环切换原始光照、直接光、直接光加反弹光和 Radiance Cascades 全局光照。默认使用全局光照。

如果找不到游戏，可在解压目录打开 PowerShell，指定游戏文件夹，例如

```powershell
.\Start-Mod.cmd -GameDirectory "D:\Games\Halls of Torment"
```

此版本只支持与随包 compatibility.json 匹配的游戏文件。游戏更新后如果校验失败，请等待兼容版本。要恢复原版，从 Steam 正常启动游戏即可。

## English

An unofficial Windows graphics mod for **Halls of Torment**. It adds dynamic lighting, shadows, indirect light and smoother animation for selected characters and effects. A compatible Steam installation is required.

Download **HoT-Pixel-G.zip** from Releases, extract it to a separate folder and run **Start-Mod.cmd**. Press **F7** in game to cycle lighting modes. Launch the game normally through Steam to play without the mod.

## Credits

本项目与 Chasing Carrots 无隶属关系。角色和特效图集基于原游戏美术制作，原游戏与美术归各自权利人所有。下载包不含游戏主程序或主资源包。

The Radiance Cascades shader is adapted from Sohojoe's work. See runtime/RadianceCascades.comp and runtime/RadianceCascades-LICENSE.txt in the download for attribution and the Apache 2.0 license.

**ZIP SHA-256** `0791dd4e5e83d4801fab12064cb92907953846dc9872ffca8bd4e624cb03cfb3`
