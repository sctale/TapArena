# SPEC — 移动端性能与温控优化（4.43.0）

状态：待实施
日期：2026-12-01
版本目标：4.43.0（P0+P1）/ versionCode 96；P2 视效果另起 4.44.0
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

## 优化方案

### P0 — 低风险高收益（4.43.0 第一批）

1. **移动端 3D 分辨率缩放**（改动一行 + 档位）
   - 删除 Android 强制 `scaling_3d_scale = 1.0`；改为按画质档：
     高清 0.9 / 均衡 **0.78（移动默认）** / 省电 0.62；`rendering/scaling_3d/mode = bilinear`（Compatibility 不用 FSR）。
   - 2D/UI/字体仍按 1920×1080 canvas 渲染，不降清晰度。
   - 预期 GPU 片元负载 −35%~−40%。
2. **阴影预算**
   - 移动端默认 `low`：单 split、max distance 600、树/石不投影；
   - 阴影贴图 4096→**2048**、`directional_shadow/16_bits=true`（project.godot 显式写）；
   - 英雄**只让躯干（body）投影**，四肢 6 个 MeshInstance 关闭 cast_shadow（阴影轮廓足够，省 6 次阴影绘制/英雄）。
3. **移动端默认关 glow 与雾**（"高清"档才开）：Compatibility glow 是全屏 pass；雾按顶点计算，
   低端档省掉无可见损失（当前雾密度 0.00002，几乎不可见）。
4. **帧率调度**：战斗 60；首页 / 暂停 / 结算 / 详情 `Engine.max_fps = 30`；
   省电档战斗 45（保持流畅下限）；退出回战斗再恢复 60。
5. **特效预算**：FX_MAX 360 → 均衡 **220** / 省电 160；新增特效时优先淘汰远处 FX（现有 evict 逻辑调参）；
   高过绘制的巨环透明度与寿命 −20%，不改技能判定与数值。
6. **HUD 节流（按 profiler 决定是否做）**：小地图 30Hz 重绘、世界血条沿用 60Hz；
   若桌面 profiler 显示 HUD <10% 帧时则不做，避免无谓复杂度。

### P1 — 画质设置与自适应（4.43.0 第二批）

7. **画质三档**（高清 / 均衡 / 省电）
   - 联动：3D scale、阴影档、glow/fog、FX 上限、max_fps；
   - 默认：移动端均衡、桌面高清；持久化到 `user://settings.cfg`；首页与暂停面板可切，即时生效。
8. **帧时自适应降档（不依赖系统 API）**
   - 每 2 秒采样 `Performance.get_monitor(TIME_FPS)` 与帧时间；战斗内连续 3 次 p95>20ms 或 FPS<50
     → 降一档（0.9→0.78→0.62，同时收紧 FX）；
   - 连续 30 秒 p95<14ms 且未过热 → 回升一档（带滞回，避免抖动）；
   - 降档事件写 log 一次，便于真机复盘。
9. **内建性能探针** `--perf`：HUD 右上角显示 FPS / 帧时间 p95 / draw calls / fx_live / scale；
   同时每 5 秒 logcat 一行 `[PERF] fps=.. frame_ms=.. draws=.. fx=.. scale=..`，供 adb 连续采集。

### P2 — 系统级温控与调度（4.44.0，视 P0/P1 效果）

10. **Android 温控/游戏模式桥接（自研小包装，不引第三方插件）**
    - JavaClassWrapper 读 `PowerManager.getCurrentThermalStatus()`（≥10）与
      `GameManager.getGameMode()`（≥12，声明已具备）；
    - Thermal ≥ MODERATE(2) → 省电档；≥ SEVERE(4) → FPS 45 + scale 0.55；
    - 用户选择"省电/高性能"游戏模式 → 直接套档（高性能=均衡档起步，不回到 1.0）；
    - 桥接失败自动回退 P1 帧时自适应。
11. 显示刷新率请求（可选，单独评估）：如需进一步省电，用系统 API 请求 60Hz 模式；
    4.7.2 无内置接口，不阻塞本次优化。

## 验收（S25 真机）

**测量协议**：5v5 人机固定种子、屏幕亮度 50%、音量 30%、电量 100% 起步，连续 15 分钟；
`tools/perf/measure.sh`（新增）负责：
`adb shell dumpsys battery`（前后温度/电流）、`dumpsys thermalservice`（状态采样）、
`dumpsys gfxinfo com.sctale.taparena framestats`、`adb logcat -s godot` 的 `[PERF]` 行。

**判据**：
- [ ] 战斗 median FPS ≥ 58（均衡档）、p95 帧时 ≤ 20ms；无持续掉帧/卡顿感。
- [ ] 15 分钟电池温度 ≤ 41°C 且温升 ≤ 8°C；对照组 4.42.2 同场景温升/功耗下降 **≥30%**。
- [ ] 15 分钟内 `thermalservice` 不进入 MODERATE 及以上（或进入时间 ≥2× 基线）。
- [ ] 同场景 15 分钟耗电比 4.42.2 下降 ≥25%。
- [ ] 画质回归：3D scale 0.78 下体素边缘可接受、UI 不模糊（截图对照）；三档效果可辨。
- [ ] 无玩法回归：`SIM_OK` / `RULE_OK` / `RIVER_OK` / `BUFF_FX_OK` / `FLOW_OK` 全绿；
      相机/播报/结算/小地图布局不变。
- [ ] 低端兜底：模拟器 `-gpu host` 与 `SwiftShader`（软件 GL）下不崩溃；`--shadow-quality=low` 保留。

## 实施顺序

- [ ] 1. 先加 `--perf` 探针与 `tools/perf/measure.sh`，在 4.42.2 上采一组 S25 基线（有真机时）。
- [ ] 2. P0-1/2/3/4：scale、阴影、glow/fog、帧率调度；桌面截图与模拟器回归。
- [ ] 3. P0-5/6：FX 预算与 HUD 节流（按 profiler 数据取舍）。
- [ ] 4. P1-7/8/9：画质三档、自适应、探针完善；文档同步。
- [ ] 5. 构建 4.43.0，S25 复测对照基线；不达标继续迭代（每轮只改一个变量）。
- [ ] 6. 达标后提交发布与工坊同步；P2 另起 SPEC。

## 不做 / 边界

- 不降 2D UI 逻辑分辨率（1920 canvas 保持）；不动 `canvas_items` 拉伸。
- 不改玩法数值、节奏、AI 与对局时长；不砍英雄/技能。
- 不引入第三方插件（P2 自研 JavaClassWrapper 包装）；不改签名与包名。
- 不在没有真机数据时重构 `battle_sim`；CPU 侧先测再动。
- 不为了省电把画质一刀切到马赛克：默认档必须"看起来还是这个游戏"。

## 风险与回滚

- 3D scale 会软化体素边缘：保留"高清档 = 0.9/1.0"给用户；截图存档对照。
- 阴影单 split + 600 距离可能出现阴影边缘突现：机位固定俯角，实测截图确认；必要时 700。
- 自适应抖动：严格滞回（降档 3 次判定/回升 30 秒），并 log 降档原因。
- 全部档位开关可被 `--shadow-quality=low` 与设置文件覆盖，出问题可单点回滚。
