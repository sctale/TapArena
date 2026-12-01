# SPEC — 移动端性能与温控优化（4.43.0）

状态：已实施（4.43.0，待 S25 真机复测对照）
日期：2026-12-01
版本目标：4.43.0（固定配置优化）/ versionCode 96；P2 暂不实施
目标机：三星 Galaxy S25（骁龙 8 Elite / Adreno 830，120Hz LTPO，2340×1080，Android 15/16）

## 问题

用户反馈 4.42.x 在 S25 上玩一会儿手机就发烫。S25 是旗舰机，跑这种体素小游戏不该持续高负载；
说明当前渲染预算里存在"白给"的填充率与绘制开销，而不是性能不够。

## 现状证据（代码事实）

| # | 事实 | 位置 |
| --- | --- | --- |
| 1 | Android 上**强制 3D 原生分辨率**：`get_viewport().scaling_3d_scale = 1.0`，S25 上 3D 约 2340×1080≈2.5MP 全量渲染 | `godot/scripts/main.gd:45-49` |
| 2 | 场景环境：FILMIC、**glow 默认开**、**雾默认开**、太阳光 **2 split 阴影** max distance 900 | `battle_view.gd:177-218` |
| 3 | 每位英雄 **7 个 MeshInstance**（body/head/arm_l/arm_r/leg_l/leg_r/tail）且默认全部投影，阴影 draw call 按部件翻倍 | `battle_view.gd:_add_hero` |
| 4 | 特效池 **FX_MAX=360**，典型峰值 194，全部为加法透明网格 → 移动端 TBDR 下过绘制严重 | `battle_view.gd:40`；4.35 review 数据 |
| 5 | 阴影"低档"只存在于调试参数 `--shadow-quality=low`，**没有 UI / 不持久化**，手机默认跑高档 | `battle_view.gd:86-89` |
| 6 | `Engine.max_fps = 60` 已设、vsync 默认开（这一项不用再改） | `main.gd:45` |
| 7 | 树/石头已是 MultiMesh（静态合批没问题），问题不在静态场景 | `battle_view.gd:357-427` |
| 8 | Godot 4.7.2 的 GDScript **没有 OS 温控 API**（ClassDB 无 thermal/power 方法），系统级温控需 JavaClassWrapper/插件 | 本机 ClassDB 实测 |
| 9 | 安卓导出已声明 `appCategory=game`（Game Mode API 前提） | `godot-build.ps1:159` |

结论：**第一位是 3D 填充率（原生分辨率×透明过绘制×全屏 glow），第二位是阴影**（split×贴图尺寸×逐部件投影），
CPU（GDScript 模拟）目前桌面实测 0.5–1ms/帧，不是主因，先不动玩法逻辑。

## 外部通用方案（调研摘要）

- **移动 GPU 是 TBDR，怕过绘制**：同一像素反复绘制最耗电，先用低分辨率渲染、少透明、少全屏 pass；
  顶点数不用太抠，但要避免小物体在小区域内堆几何。来源：
  [Godot GPU optimization](https://docs.godotengine.org/en/stable/tutorials/performance/gpu_optimization.html)
- **3D 分辨率缩放与 2D/UI 解耦**：`rendering/scaling_3d/scale` 单独缩放 3D，UI 保持原生清晰；
  GL Compatibility 自 4.3 起支持 3D scaling。来源：
  [Godot 多分辨率文档](https://docs.godotengine.org/zh-cn/4.x/tutorials/rendering/multiple_resolutions.html#resizing)、
  [Godot Rendering Priorities Jan 2024](http://godotengine.org/article/rendering-priorities-jan-2024/)
- **Compatibility 的 glow 是另一套实现**，已为低端设备优化，但仍是全屏后处理，移动端默认关掉最省。来源：
  [Godot Environment & post-processing](https://docs.godotengine.org/en/latest/tutorials/3d/environment_and_post_processing.html)
- **Android Thermal API**：官方建议监控 `PowerManager.getCurrentThermalStatus()/getThermalHeadroom()`
  并按档位降帧/降分辨率，而不是等系统强制降频。来源：
  [Android Thermal API](https://developer.android.com/games/optimize/adpf/thermal)
- **Android Game Mode API**（Android 12+，S25 支持）：声明 `appCategory=game` 后读用户选择的
  标准/高性能/省电模式，套用对应画质档；OEM 干预也以此为准。来源：
  [Game Mode API](https://developer.android.com/games/optimize/adpf/gamemode/gamemode-api)
- **150 行内可参照的现成实践**：MIT 的 godot-device-power 用 Kotlin 插件/JavaClassWrapper 读温控与
  供电状态，换算成 `Engine.max_fps` 上限与刷新率请求（不引入，只借鉴思路）。来源：
  [godot-device-power](https://github.com/KevinTCoughlin/godot-device-power)
- **Godot × Google Forge**：引擎侧已加入 Android 热事件监控（`get_thermal_state` 等为引擎内部实现），
  但 4.7.2 未暴露给 GDScript，印证"P2 需要自己桥接"。来源：
  [Godot × Google Forge 更新](https://godotengine.org/article/update-on-google-forge-2024/)、
  [PR #90284](https://github.com/godotengine/godot/pull/90284)
- 120Hz 屏上 Godot 只限渲染 FPS、不主动改显示刷新率；我们把渲染钉在 60 即可，
  进一步降刷新率需要系统 API（P2 评估，不进本次）。来源：
  [Godot Forum: FPS limit ≠ refresh rate](https://forum.godotengine.org/t/android-godot-why-fps-limit-display-refresh-rate-on-120-hz-devices-terraria-mobile-legends-example/132320)

## 优化方案（固定配置，无画质档位）

> 2026-12-01 决策：**不做多档画质**。目标用户是小朋友，只保留一套"画面不降级"的固定配置；
> 优化集中在 4.42.x 新增内容与固定渲染预算上，不给用户选择负担。

### A. 4.42.x 新增项专项（第一优先，疑似主因）

A1. **河道增益随身特效瘦身 + 懒创建**（4.42.2 引入，唯一显著的新增持续 GPU 成本）
    - 现状：每位英雄在开局就创建 15 个透明 MeshInstance（三层水环 + 水泡 + **整颗半透明球壳** + 火环 + 火舌），
      球壳 `cull_disabled` 全屏过绘制；增益期间 10 位英雄同时挂 → 团队战时填充率暴涨。
    - 改为：**仅在该英雄第一次获得对应增益时创建**；去掉球壳；水环 3→2、水泡 6→4、火舌 4→3；
      环形/方块/球泡统一改为**单面剔除**；网格与材质在视图内共享（不按英雄复制）。
    - 视觉目标：颜色与运动保持（青碧水环+上升气泡 / 橙红火环+窜动火舌），与巨兽金环继续区分。
A2. **河道 BOSS / 小地图 / HUD 复核**：每秒扫描/脉冲均为常数级（2 个 BOSS、2 个标记），
    实测无异常则不动；仅为小地图脉冲改用帧计数，去掉每帧 `Time.get_ticks_msec()` 多次调用（顺手）。
A3. **30 人首页**：卡片/头像为一次性生成与缓存，滚动才重绘；不改结构，避免无收益改动。

### B. 固定渲染预算（移动端生效，桌面保持现状）

B1. **3D 分辨率**：Android 固定 `scaling_3d_scale = 0.9`（2340×1080 → 约 2106×972，像素 −19%），
    UI/字体仍按 1920×1080 canvas 原生渲染；桌面保持 1.0。
    - 保留调试参数 `--scale3d=` 便于 A/B 对比，不作为用户选项。
B2. **阴影**：移动端改为**单 split、max distance 750、阴影贴图 2048 / 16-bit**（桌面仍 2 split/900/4096）；
    英雄**只让躯干投影**（四肢 6 个部件关闭投影）；树木/岩石投影保留（画面观感）。
    预期阴影 pass 像素 −75%，阴影 draw call 明显下降。
B3. **后处理**：glow 与雾**保留**（属于当前画面观感）；不新增任何全屏 pass。
B4. **帧率调度**：战斗 60；首页 / 暂停 / 结算 `Engine.max_fps = 30`（这些界面 3D 静止或仍重绘，30 帧足够）。
B5. **特效预算**：保持 FX_MAX=360（实测峰值 194，未触顶）；不砍技能特效。

### C. 观测与验收工具

C1. `--perf`：HUD 左下角显示 FPS / 帧时 p95 / draw calls / fx_live / scaling，每 5 秒 logcat 输出 `[PERF]`。
C2. `tools/perf/measure.sh`：拉取 `dumpsys battery / thermalservice / gfxinfo` 与 `[PERF]` 日志，
    用于 4.42.2 基线与 4.43.0 对照（固定种子 5v5、亮度 50%、音量 30%、15 分钟）。

## 验收（S25 真机）

**测量协议**：5v5 人机固定种子、屏幕亮度 50%、音量 30%、电量 100% 起步，连续 15 分钟；
`tools/perf/measure.sh`（新增）负责：
`adb shell dumpsys battery`（前后温度/电流）、`dumpsys thermalservice`（状态采样）、
`dumpsys gfxinfo com.sctale.taparena framestats`、`adb logcat -s godot` 的 `[PERF]` 行。

**判据**：
- [ ] 战斗 median FPS ≥ 58、p95 帧时 ≤ 20ms；无持续掉帧/卡顿感。
- [ ] 15 分钟电池温度 ≤ 41°C 且温升 ≤ 8°C；对照组 4.42.2 同场景温升/功耗下降 **≥30%**。
- [ ] 15 分钟内 `thermalservice` 不进入 MODERATE 及以上（或进入时间 ≥2× 基线）。
- [ ] 同场景 15 分钟耗电比 4.42.2 下降 ≥25%。
- [ ] 画质回归：固定 0.9 缩放下体素边缘可接受、UI 不模糊；增益特效颜色/形状与 4.42.2 一致（截图对照）。
- [ ] 无玩法回归：`SIM_OK` / `RULE_OK` / `RIVER_OK` / `BUFF_FX_OK` / `FLOW_OK` 全绿；
      相机/播报/结算/小地图布局不变。
- [ ] 低端兜底：模拟器 `-gpu host` 与 `SwiftShader`（软件 GL）下不崩溃；`--shadow-quality=low` 调试参数保留。

## 实施顺序

- [x] 1. A1 特效瘦身+懒创建，flow 增加 `BUFF_FX_OK lazy/...` 守卫；桌面录屏对照观感。
- [x] 2. B1/B2/B4 固定预算：0.9 缩放、阴影单 split/2048/躯干投影、菜单 30 帧。
- [x] 3. C1/C2 探针与测量脚本；桌面/模拟器已核验，S25 对照数据待真机。
- [x] 4. 构建 4.43.0（code 96）；S25 真机复测待用户安装后采集（`tools/perf/measure.sh`）。
- [x] 5. 已提交发布（v4.43.0）与工坊同步；P2 不实施。

## 不做 / 边界

- 不降 2D UI 逻辑分辨率（1920 canvas 保持）；不动 `canvas_items` 拉伸。
- 不改玩法数值、节奏、AI 与对局时长；不砍英雄/技能。
- 不引入第三方插件（P2 自研 JavaClassWrapper 包装）；不改签名与包名。
- 不在没有真机数据时重构 `battle_sim`；CPU 侧先测再动。
- 不提供用户画质档位；固定配置必须"看起来还是这个游戏"，不为省电牺牲观感。

## 风险与回滚

- 3D scale 会软化体素边缘：保留"高清档 = 0.9/1.0"给用户；截图存档对照。
- 阴影单 split + 600 距离可能出现阴影边缘突现：机位固定俯角，实测截图确认；必要时 700。
- 自适应抖动：严格滞回（降档 3 次判定/回升 30 秒），并 log 降档原因。
- 全部档位开关可被 `--shadow-quality=low` 与设置文件覆盖，出问题可单点回滚。
