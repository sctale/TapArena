# AGENTS.md — TapArena（萌兽峡谷）

本文件是 TapArena 子项目的权威协作规则，优先于工作区根目录 `d:\V-Coding\AGENTS.md` 的通用摘要。
所有改动先读本文件，再动手。

## 1. 项目定位

- **唯一主线：Godot 4.7.2 版**，工程在 `godot/`，出 Android APK。
- **Web 版 1.3 已冻结**：`www/`、`android/`、`build.ps1`、`开始游戏.cmd` 属于历史存档，不接收功能更新。
- **Unity 3.2.0 存档已移除**（2026-11-15），不要再引入 Unity 相关文件、脚本或文档。
- 玩法：3v3 单路 / 5v5 三路森林推塔，30 位自制像素动物与神兽英雄（3v3/5v5 都可选），6 个野区营地与 5v5 上下河道灵兽；不连接互联网（5.0 起支持同一局域网 3v3 双人合作）、无内购、无广告。

## 2. 目录与职责

```
godot/                        唯一主线工程
  project.godot               版本号单一数据源（application/config/version）
  scripts/core/battle_sim.gd  纯逻辑战斗：不引用节点/相机/UI/音频，可无头跑
  scripts/view/battle_view.gd 3D 表现：体素模型、动画、特效、废墟、遮挡挖空
  scripts/view/camera_rig.gd  跟随相机：固定俯角/高度，推镜仅改 FOV
  scripts/ui/hud.gd           战斗 HUD、播报、暂停、结算
  scripts/ui/home.gd          首页选人（版本号从 project.godot 读取）
  scripts/ui/input_hub.gd     触屏摇杆 + 技能 + 键盘
  scripts/ui/hero_preview_stage.gd 首页详情 3D 英雄展示台（SubViewport + 灯光 + 圆台）
  scripts/art/                像素图集、图标、体素模型
  data/heroes.json            30 位英雄与 90 个技能
  data/rules.json             数值、节奏、巨兽与结算规则
  tests/sim_headless.gd       10 局回归 + 规则单测（SIM_OK / RULE_OK）
  tests/flow_headless.gd      首页→战斗→首页状态机（FLOW_OK）
tools/godot-build.ps1         唯一本地构建发布脚本
tools/*.js                    仅 Web 存档自检脚本，勿用于 Godot 版
previews/                     README 用正式截图
reference/                    美术参考图，未跟踪、不要提交
keystore/ + keystore.properties  签名素材，已 gitignore，禁止删除或提交
```

## 3. 构建与发布（唯一流程）

```powershell
# 1) 先在 CHANGELOG.md 写目标版本条目
# 2) 本地构建 + 全量回归 + 校验 + 复制 APK 到项目根目录
powershell -ExecutionPolicy Bypass -File .\tools\godot-build.ps1 -VersionCode <新 versionCode>
```

脚本依次完成：读 `project.godot` 版本 → 生成 `export_presets.cfg` → 导入资产 → 10 局无头回归（`SIM_OK`/`RULE_OK`）→ 流程回归（`FLOW_OK`）→ 导出 release APK → `aapt2`/`apksigner` 校验 → 复制根目录 `TapArena-v<版本>.apk`。

发布要求：

- **只用本地脚本，不加 GitHub Actions。**
- APK 命名固定 `TapArena-v<版本>.apk`，放在项目根目录。
- `versionCode` 单调递增（当前 124），版本名与 `project.godot` 完全一致。
- 必须实际核验：包名 `com.sctale.taparena`、versionCode、versionName、`arm64-v8a`、签名证书 `CN=TapArena`；不能只看脚本退出码。
- 发布后必须 `git push` 并创建 GitHub Release，APK 作为资产上传：
  ```powershell
  gh release create v<版本> "TapArena-v<版本>.apk" --title "..." --notes-file <临时 md 文件>
  ```
  Release 说明从 CHANGELOG 最新条目同步；含 `[x]` 等字符时**必须**用 `--notes-file`，不要用 `--notes`。
- 发布后**同步更新 SCTale 工坊站点**（技能 `sctale-workshop-publish`）：改 `D:\V-Coding\sctale-workshop\site-data.js` 的 TapArena `release` 段 → `sync-dist.sh` → `verify-site.mjs` → Qoder Sites 发布并核验线上版本。

## 4. 版本与文档规则

- 版本号只改 `godot/project.godot` 的 `config/version`；`versionCode` 只在构建命令里传。
- 版本号必须是纯 `X.Y.Z`，不带 `-dev`、`-beta`、`-rc` 等后缀；历史 CHANGELOG 条目不改写。
- 语义化版本：新功能 + 次版本号，Bug 修复 + 修订号，破坏性更新 + 主版本号。
- 每次改动必须同步：
  - `CHANGELOG.md`：版本号 + 日期 + 分类（新增/修复/优化/验证），写清"为什么"。
  - `README.md`：功能、操作、构建命令、APK 大小/versionCode/SHA-256 有变化时同步。
  - 首页版本号自动读取 `project.godot`，不要再硬编码。
- `README.md` 中的 APK 信息以根目录实际产物为准，构建后用 `Get-FileHash` 回填。

## 5. 测试与验收

```powershell
# 规则 + 10 局无头对局
godot --headless --path godot --script res://tests/sim_headless.gd

# 首页/选人/战斗/暂停/回首页
godot --headless --path godot --script res://tests/flow_headless.gd

# 桌面快速冒烟（不弹首页）
godot --path godot -- --skip-home --auto-run
```

验收判据：

- 无头输出必须包含 `SIM_OK`、`RULE_OK`、`FLOW_OK`、`RIVER_OK`，且无 `SCRIPT ERROR` / `Parse Error`。
- 涉及 UI/相机/播报的改动，要用 `--write-movie` 逐帧录屏核对，不能只凭代码判断。
- 英雄身高守卫：`flow_headless.gd` 会计算「装配后包围盒高度 × heroes.json height ÷ HERO_DESIGN_H」，并按定位卡范围（法师 55–90、辅助 55–108、坦克 72–110、战士 65–96、刺客/射手 50–82 等）；超出即 `FLOW_FAIL`，新模型必须过这一关。
- 相机相关改动的判据：机位高度、俯角、朝向恒定；行走录像背景位移稳定，无停顿/回跳帧。
- 播报相关改动的判据：顶部玩家面板、小地图、比分、状态标签、播报条互不叠字。

### 模拟器 / adb 端口

- adb 默认端口 **5037** 可能落在 Windows（winnat / Hyper-V）动态保留区间里，表现为
  `cannot bind to 127.0.0.1:5037 … (10013)` / `could not read ok from ADB Server`。
  先查 `netsh interface ipv4 show excludedportrange protocol=tcp`，挑一个不在任何区间内的端口
  （4.33.1 发版时用过 7000；区间每次重启会变，**不要照抄端口号，先查再用**）。
- 端口通过 `ANDROID_ADB_SERVER_PORT` 指定，**adb 客户端和模拟器进程必须用同一个值**：
  模拟器只按这个环境变量连 adb server，漏设就会出现 `adb devices` 空列表或 `offline`。
- `TMP` / `TEMP` 指到项目 `.adbtmp`，避免 `%TEMP%\adb.log` 权限拒绝导致 daemon 起不来。
- AVD `test-android-36` 必须 `-gpu host`；窗口模式若在 `opengl32sw` / Vulkan 初始化后崩溃
  （crashpad 弹窗、qemu 不监听 5554/5555），改用 `-no-window -gpu host` 可正常启动，
  `screencap` 截图不受影响。
- 装包前先确认 `adb devices` 显示 `emulator-5554 device`；`offline` 时重启模拟器，
  不要反复 `install`。
- 巨兽平衡探针（手动、不进构建）：`godot --headless --path godot --script res://tests/boss_probe.gd`；
  在巨兽出场前拆掉落后方外塔，输出 3v3/5v5 落后方胜率（约 20–40 分钟，AI 对 AI）；4.36 起巨兽随机选边，探针结果不再代表巨兽归属。

```powershell
# 先查保留区间，挑一个没被圈占的端口（示例；以当场 netsh 输出为准）
netsh interface ipv4 show excludedportrange protocol=tcp
$env:TMP = "D:\V-Coding\TapArena\.adbtmp"; $env:TEMP = $env:TMP
$env:ANDROID_ADB_SERVER_PORT = "7000"   # adb 与模拟器共用
adb start-server
emulator -avd test-android-36 -gpu host -no-window   # 继承同一份环境变量
adb devices   # 必须是 emulator-5554  device
```

## 6. 代码与设计约束（必须遵守）

- `battle_sim.gd` 保持纯逻辑：不引用 `Node`、`Camera3D`、UI、音频；表现层只通过信号订阅。
- 攻击选取（4.13 起）：普攻/技能统一走 `pick_attack_target` / `pick_skill_target`——敌方英雄优先、残血单位优先、建筑最后，`atk_target` 带粘性；远程普攻是 homing 弹道，技能对移动目标做提前量。不要再退回 `nearest_enemy` 一把抓。
- 启动图标：自适应前景有效像素必须落在 432 画布中央 264 安全区内并居中；`launcher_icons/adaptive_monochrome_432x432` 必须指向 `app_icon_monochrome.png`，否则 Android 13 主题图标缺 monochrome 节点。
- 建筑保护层级严格为 **外塔 → 内塔 → 水晶**：前序建筑未毁时后续建筑完全免疫伤害，AI 不得绕过前塔。
- 节奏固定：3v3 为 3:00 终极对决 + 峡谷巨兽，4:00 起 45 秒结算倒计时，4:45 兜底结算；5v5 为 4:00 峡谷巨兽、5:00 终极对决，8:00 上限、等级上限 9（4.36 起），最后 45 秒防御塔停火、**水晶改半攻速继续攻击**（4.48 起，禁止改回"水晶也完全停火"）。巨兽与终极对决由 `boss_time` / `sudden_death_time` 两个字段控制，3v3 默认同帧。
- 推塔奖励叶灵（4.38 起，4.39.0 起全队三路解锁）：任意敌方塔被摧毁后三路都排队，
  **下一波该路兵线**从基地出发时叶灵随行；被击败后只在自己那一路下一波重出
  （每路最多一只，存活时只补满血）。只沿兵线折线行走，不进野区；躲敌塔/敌水晶射程
  （最后 45 秒塔停火时不躲）。躲在己方最前小兵后方约 80，远程 260 发 leaf 叶弹；
  没有己方小兵时沿兵线慢慢退回己方（70% 速度）等下一波，不许原地发呆；
  红蓝两队模型分色：蓝方嫩绿叶芽双叶翼，红方秋叶橙红单尖芽刺叶翼（4.41 起）；
  4.39.1 平衡后：每 **4.0 秒**回血（英雄 2% / 小兵 3% / 自己 2%）+ **2.5 秒** +6% 伤害 /
  6% 减伤（脉冲之间有 1.5 秒空窗，不许再调回永久覆盖），并把 **140** 内敌方英雄/小兵/
  野怪瞬推 **30**（不推塔/水晶/巨兽）。生命 **420**，体型 56 高（英雄 88），可被击杀，
  60 经验。数值在 `rules.json → minion.support_*`，改完必须同步 `SUPPORT_OK` 断言。
- 新玩法 / 新特效的性能预算（4.43 起）：任何新系统、新技能特效、新单位，先在 SPEC 里写「性能影响」小节并评估——常驻节点/网格数、透明网格与过绘制面积、投影体数量、每帧脚本循环与分配；实现默认懒创建、共享网格/材质、优先单面剔除，禁止给每个英雄/小兵常驻挂透明覆层。接线后用 `--perf` 对照 draw calls / fx_live / p95 帧时，明显抬升先降本再合入。河道增益特效就是这个反面教材：整颗半透明球壳 + 每英雄 15 个常驻透明网格直接推高了 4.42.x 的持续功耗。
- 移动端固定渲染预算（4.43 起）：安卓 3D 缩放固定 **0.9**（不要改回 1.0，UI 不受影响）；阴影单 split / 750 / 2048 / 16-bit，英雄仅躯干投影；首页/暂停/结算 30 帧、战斗 60 帧；glow 与雾保留。河道增益特效必须**懒创建**且每英雄 ≤10 个网格（水环 2 + 水泡 4 + 火环 1 + 火舌 3），无增益时零节点；`--perf` 查看 FPS/p95/draws，`tools/perf/measure.sh` 采真机温控数据。
- 远程英雄普攻射程（4.40 起）：地图 3600 不变的前提下，远程英雄普攻最长 **500**
  （小鹿 560→500 等梯度收紧，近战 ≤170），技能射程不受此限；别再调回 520–560。
- 河道灵兽（4.42 起，仅 5v5）：90 秒上下河道各苏醒一只中立 `RIVER_BOSS`（4.42.1 起潮汐玄龟 `[1050,1050]` / 烈焰锦鲤 `[2550,2550]`，距兵线 ≥600，别再贴路），守家 300、每 8 秒 0.8 秒前摇范围技能；被击败 120 秒原位重生。击杀方全队 60 秒增益（玄龟 20% 护盾 + 每秒 2% 回血、持续期内复活补盾；锦鲤全队英雄伤害 +12%），奖励只刷新不叠加、可与巨兽增益叠加；增益期间英雄随身特效：沧海守护=青碧双水环+上升气泡、炎龙之力=橙红火环+上窜火舌，与巨兽金环/光柱区分（4.42.2 起，4.43 起懒创建/单面材质）；数值在 `rules.json → river_boss_5v5`，改完必须同步 `RIVER_OK` 断言。4.49 起：玄龟回血保持 **2%/秒 不削弱**（每 3 秒绿色 +X 飘字可见化）；锦鲤三环——持有炎龙之力的英雄每第 3 次普攻附加 60% 普攻伤害的"炎爆"（**对塔/水晶不触发**，获得时清零，`flame.third_hit_every/pct` 可调）。
- 巨兽阵营与节奏（4.36 起）：出场时 **50/50 随机选边**（同 seed 可复现，测试用 `boss_side_override`），本局锁定，被击杀后 **60 秒**回到同一方；击杀方获得 **45 秒** +15% 伤害。落后方击杀领先方英雄仍有 +50% 终结赏金经验；敌方巨兽压到己方前塔/水晶 520 内时 AI 回防。别再改回「固定帮落后方」「25 秒复活」或「15 秒增益」。
- 3v3 为 3600×1600 单路（4.31 起由 3000 加宽）：双方外塔相距 1100（蓝 1250 / 红 2350），塔与药剂坐标在 `rules.json`；场景植被以低矮灌木为主（4.47 起替代旧大树，≤36 高、缩放 0.9–1.3）；4.55 起允许少量细高树（tall_tree_，冠宽 ≤44、总高 <160、每图 2 种 × 各 4 棵），只放离兵线/河道 ≥340、离建筑 ≥360 的野区深处；旧大树（tree_）仍禁止复活，新增数量先过 flow 植被守卫。
- 血瓶位置（4.41 起）：5v5 放在塔后半个路段（`path[1]`/`path[5]` 与塔位中点，
  上下 450 / 中 318）；3v3 保持塔后 100——塔碰撞半径 58 + 药瓶半径 30，
  再近会塞进塔身。回血 35%、30 秒刷新、塔毁停刷不变。
- 5v5 为 3600×3600 对角三路（4.20 起由 2400 放大 1.5 倍）：上路沿左/上边、中路对角、下路沿下/右边，河道斜穿野区；每方 3 座路塔，拆掉 2 座后水晶失去保护；野区 6 个营地（野猪/灰狼/河蟹，狼营给增伤、蟹营给加速），双方各一名打野只刷本方野区；终极对决只放大建筑伤害，塔/水晶保护层级全程有效。
- 时间到胜负走**综合评分**（`rules.json → verdict`：塔数 40% / 塔血 20% / 水晶 25% / 击杀 10% / 输出 5%），评分差 < `draw_epsilon` 判平局（winner=-1，结算「⚖ 平局」）；别再退回单一维度优先级链或「平分判蓝」。`standing_team`（AI 领先/落后）必须与胜负判定共用同一评分。
- 英雄复活（4.48 起）：`clamp(基础 8.0(3v3)/9.0(5v5) + 死亡次数×1.2 + 对局每分钟+1秒(上限+8) − 0.35×min(击杀差,3) + 同路6秒内不同英雄连死+1.5, 6, 30)` 秒；数值在 `rules.json`（comeback / mode_5v5.respawn_time 可调）。别再退回"首死 6.5 秒 / 最低 3.8 秒"。
- 连续击败播报（4.48 起）：8 秒窗口递增、3v3 封顶三连、被击败清零；文案只用「X连击破」，儿童向 UI/播报/结算一律用"击败"不用"杀"。
- 乘胜追击（4.48 起）：击败敌方英雄后该队 5 秒内兵线移速 +30%（verdict.push_after_kill / push_boost）。
- 水晶（4.48 起）：血量必须高于外塔（3v3 5000 / 5v5 3200）；每 8 秒震荡（半径 240 / 伤害 60 / 击退 30）；终极对决期间半攻速攻击。
- 难度参数（4.48 起）：`ai_think`/`ai_skill_mul` 只作用于敌方 AI；蓝方 AI 队友与无输入时 AI 接管的玩家用固定基准（0.22 / 1.0）。`enemy_dmg_mul` 维持只作用红打蓝。
- 结算页必须展示双方全部玩家的完整战绩（3v3 六人 / 5v5 十人：头像/姓名/等级/击杀·死亡/输出），不能只显示玩家本人，也不能出现只有底色的空行。
- 相机：机位高度、俯角、朝向为常量；推镜/打击感只改 `fov`，震屏只平移机位、不重新对准。
- 播报条固定位于 `h*0.245`，宽度 0.52w；3v3 巨兽与终极对决同帧，合并为一条播报；5v5 巨兽 4:00 单独播报，5:00 终极对决不再叠一条横幅。
- HUD 以 1920×1080 为基准，必须适配 Android 安全区；触摸热区不小于 44vp。
- 首页详情 3D 展示台在 `scripts/ui/hero_preview_stage.gd`：模型按装配 AABB 归一到 94 高；SubViewport 只在详情打开时 `UPDATE_ALWAYS`，关闭时 `UPDATE_DISABLED`；拖动旋转与自动旋转不能互相打架。
- 像素美术、音效均为项目自制或运行时合成；不引入任何第三方游戏素材。
- 新英雄建模以 88 单位人形模板为基准：长脖子、高冠、尾屏等超出模板的结构，必须在 `HERO_DESIGN_H` 登记**模型实测自然高度**（例：长长 118），`heroes.json.height` 填期望的进游戏身高；两者任一填错都会被 `height/设计身高` 二次放大。登记条目本身不代表尺寸正确，必须用模拟器同屏对比同定位老英雄。
- 体素模型的「视觉身高」以装配后 AABB 为准（body 的世界高度 + head/tail 等枢轴抬升），不是单个 mesh 的局部包围盒；调尺寸时用 `flow_headless` 的守卫输出核对。
- 技能视觉签名（4.50 起）：每个技能的 `fx` 必须对应 `_spawn_signature` 的专属形状（形状×运动至少与同组技能两项不同），禁止复用撞脸模板或仅换颜色；新技能用 `--fx=<style>` 逐个播放自检。同类技能的机制差异化原则沿用记忆定案：优先新机制（换位/贯穿/弹跳/标记/嘲讽/恐怖/旋身/陷阱/回旋/治疗区域），不要只改数值。
- 英雄分类纪律（4.52 起）：`heroes.json` 的 `role` 只允许 **坦克/战士/刺客/射手/法师/辅助** 6 类，禁止"控制/法坦/打野"等杂类；新英雄必须归入标准类并同步 `pick_allies_5v5` / `assign_lanes_5v5` 的角色桶与 `HERO_DESIGN_H`。
- 台词生成（tools/audio/gen_ult_voice.py）：全量重跑有 mmx RPM 限流风险，失败时脚本会用**残缺 manifest 覆盖资产**——必须先备份 `godot/assets/audio/ult`，失败后按 hero 合并旧条目再写回，并对覆盖的 wav 重跑 `godot --import`。
- 美术资产生命周期（4.51 起）：`PixelAtlas` / `PixelIcons` / `HeroPortraits` 必须是进程级单例（`shared()`），模型/材质缓存（`model_cache`/`mesh_mats`/`fade_mats`/`tile_mats`）为 static 跨局共享；禁止在视图/首页里 `new()` 这些资产或缓存。详情 3D 展示台必须懒创建（`_ensure_preview_layer`）。
- GDScript 用 Tab 缩进，注释用中文；数值改 `data/*.json`，不要散落在脚本里。
- PowerShell 脚本必须保存为 **UTF-8 with BOM**（Windows PowerShell 5.x 否则解析中文报错）。

## 7. 调试参数（写在 `--` 之后）

- `--skip-home` 跳过首页；`--hero=frog` 指定英雄；`--mode=5v5` 进入三路 5v5；`--auto-run` 自动向右推进
- `--dash` 移动中反复放 1 技能；`--support` 直接在玩家身边生成一只叶灵（检查模型/回血光环）；`--river` / `--river-kill` 直接苏醒 5v5 河道灵兽 / 击杀玄龟看护盾与播报（`--river=flame` 或 `--river=tide` 指定就近观察哪一只）；`--tide-buff` / `--flame-buff` 直接挂河道增益看英雄随身特效；`--perf` 显示性能探针（FPS/p95/draw calls），`--scale3d=0.8` 临时改 3D 缩放做 A/B；`--boss` 直接触发峡谷巨兽（3v3 3:00 / 5v5 4:00，含播报/震屏）；`--boss-fly` 直接看飞行第二形态
- `--walk=up|down|left|right|up-right|down-left…` 按固定方向走，用于核对角色朝向
- `--sel=N` 首页直接选中第 N 张英雄卡（配合 `--detail` 检查新英雄详情页）
- `--ult` 检查大招冷却；`--dead` 直接击杀玩家并拉到 9 秒复活，用于核对复活倒计时面板；`--lv=3` 直接把玩家升到指定等级（2–5，经验条停在该级中段）；`--fx=waterfall_ult` 居中播放指定大招；`--no-hud` 隐藏 HUD
- `--top` 全图俯瞰；`--look-base` / `--look-red` / `--look-lane` / `--look-tower` 定点镜头
- `--behind` 检查建筑遮挡挖空；`--ruins` 检查废墟；`--pause` / `--result` / `--result-red` / `--victory` 检查界面（`--result-red` 看红方胜利的结算页）；`--result-demo` 配合 `--result` 填入 4–5 位输出，压测十行结算数字不被批上限截断
- 录制画面：`godot --path godot --write-movie <目录>/shot.png --fixed-fps 30 --quit-after <帧数> -- <参数>`

## 8. 禁止事项

- 不修改或删除 `www/`、`android/`、`build.ps1`、`开始游戏.cmd`（Web 冻结存档），除非用户明确要求。
- 不提交 `keystore/`、`keystore.properties`、`godot/keystore/`、`godot/export_presets.cfg`、`godot/build/`、`.adbtmp/`、`godot/.godot/`、`reference/`、根目录 APK。
- 不在项目重新引入 Unity 工程或 Polyfork/Blender 美术管线。
- 不绕过本地构建脚本直接手工拼 APK；不使用 debug 签名。
- 不在没有跑完无头回归与 APK 校验的情况下宣布"已完成"。
- 不推送未经核验的 Release；Release 资产名必须与根目录 APK 一致。

## 9. Git 约定

- 提交身份：`git -c user.name=sctale -c user.email=18475722+sctale@users.noreply.github.com`，不改全局配置。
- 提交前查 `git log --oneline -5` 确认版本归属；`git add` 只列本任务文件。
- 提交信息格式：`feat/fix/docs/chore: 中文描述（版本号）`。
- 多智能体并发时，若发现工作区出现非本任务改动，先停下核对，不要覆盖。
