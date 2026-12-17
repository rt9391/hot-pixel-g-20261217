# 苦痛殿堂画质 Mod 交接 · 2026-12-17

当前目录 E:\HoTPixelMod\versions\hot_pixel_flow_g。继续原版像素美术增强，旧 UMF 矢量实验已搁置。入口 Start-Pixel-Test.cmd → Start-Mod.cmd → Start-Mod.ps1 → runtime/GlobalPlay.gd。沿用原快捷方式和原版存档。实验目录不进主项目 Git。

## 下一轮按优先级处理

1. 先收新版实战反馈。重点看火把旁背光面、箱子夹缝、角色进阴影。正面灯下桶底灰度从 30.3 升到 59.7，优先确认接触感是否变弱。若太亮，先单独检查 AO 的直射权重，避免全局改曝光。
2. 复测移动稳定性和穿光。固定灯位平移镜头，按世界坐标对比地面反弹、墙后亮度、火把、角色轮廓光和投影。再叠加陨石与升级切换。历史扰动场测试通过不代表 GI 稳定。
3. 测后期怪群性能。第一关登记 441 个地面代理，先分开测 CPU 同步、地面绘制、GPU 反弹计算。记录帧时间中位数、P95 和最大值。仅关闭 floor_enabled 仍会调度和同步，不能当作零成本基线。
4. 补验档案馆、沼泽、训练场实景。目前只验证地面材质绑定。检查第三、六关采样空白是否对应水面或场景边界。退出时 Godot 资源释放告警待排查。

## 本轮基线

- 已接入地面原色采集、224×192 局部单次漫反射、墙体半透明边缘采样、按间接光占比分配接触遮蔽和 HDR 暗部调整。主要文件在 runtime 下的 FloorAlbedo.gd、RadianceCascades.gd/.comp、WorldLights.gd、Materials.gd、Surface / ActorSurface / GroundSurface.gdshaderinc 和 WorldResolve.gdshader。
- 营地和六张基础图有地面反弹输出，六图共 24 次模式切换通过。固定木桶背光面平均灰度 25.2 → 34.0，单关地面反弹为 30.5。仍待玩家验收。
- 证据在 %TEMP%\codex-hot-global-light 下。ambient-review 是旧版，ambient-new 有 Diffuse.png、Indirect.gd 和 compare.py，indirect-suite 有各图日志。临时目录可能被清理。更早记录见 ISSUES.md。

## 工作约定

- 不抢焦点、不出声、玩家游玩时不干扰。回归用相邻 hot_render_mod\RunOffscreenReview.py 和隔离的 APPDATA、LOCALAPPDATA。禁止主动桌面自动化。
- 不新建快捷方式，不动原版存档。暂不做屏幕震动、全量统一帧率或 32 向。新反馈优先。
