# SPEC：联机房间难度选择（5.7.0）

> 状态：**仅方案，未实现**。本文件描述「怎么做 + 怎么验收」，代码改动待批准后按逐条勾选执行。

## 1. 目标

联机房间内可以选难度（轻松 / 挑战），房主可切换、队友实时看到并且只读；难度在房间列表、房间页、顶部状态三处都可见，实际开局难度以房主出发时的选择为准。

## 2. 现状（已具备 / 缺什么）

已具备（**不要重复造**）：

- 难度取值：`0 = 轻松`、`1 = 挑战`（`main.gd` `current_difficulty`、`home.gd` `difficulty`）。
- 数值：`data/rules.json → difficulty.easy / challenge`（`ai_think` / `ai_skill_mul` / `enemy_dmg_mul`），`battle_sim.setup()` 按 `difficulty` 读取；只影响敌方 AI。
- 联机通路：`MSG_START` 载荷 offset 4 已是 `difficulty u8`；房主 `_net_host_start()` 写入 `current_difficulty`，客户端 `_net_lobby_message()` 的 `MSG_START` 分支读 `diff` 后 `_start_match(p1, diff, …)`。**双端开局难度本来就一致**。
- 进联机时 `_open_net_lobby()` 已从首页带入 `home.difficulty`；回首页时 `home.difficulty = current_difficulty`。

缺什么：

- 房间内**没有难度 UI**（`net_lobby.gd` 只有模式切换 `_build_mode_switch()` / `can_switch_mode` / `mode_changed` / `set_mode()`）。
- 队友**看不到**房主选的难度；加入前（房间列表）也看不到。
- 房间内**无法切换**难度（只能回首页改）。

## 3. 范围

做：`net_protocol.gd`（新增 `MSG_DIFF` + VER 升级）、`ui/net_lobby.gd`（难度 UI 与状态）、`main.gd`（信号接线 + 广播 + 接收）、`lan_discovery` 房间宣告字段、文档与版本号。

不做：

- 不改 `battle_sim.gd` / `rules.json` 数值，不新增第三档难度。
- 不改 `MSG_START` 载荷布局（38B 已含 diff）。
- 不给队友开放难度切换（与模式一致：房主权威）。
- 不改首页难度 UI、不改单机流程。

## 4. UI 设计（美观要求）

设计原则：**完全复用大厅现有视觉语言**（`_style()` / `_pill()` / `_ghost_btn()` / 现有配色常量），不引入新风格；与首页难度按钮同色，联机与单机视觉一致。

### 4.1 位置：两张英雄卡中间的「房间设置」列

把现有 `_build_mode_switch()` 扩成 `_build_room_settings()`（`hero_row` 中间那一列，纵向两组）：

```
┌──────────────┐   ┌───────────────┐   ┌──────────────┐
│  我方英雄卡   │   │   模式         │   │  队友英雄卡   │
│  头像/名称    │   │  [ 3v3 ]      │   │  头像/名称    │
│  职业/简介    │   │  房主可切换    │   │  职业/简介    │
│  换职业/换英雄 │   │  ─────────    │   │              │
│              │   │   难度         │   │              │
│              │   │ [轻松][挑战]   │   │              │
│              │   │  房主可切换    │   │              │
└──────────────┘   └───────────────┘   └──────────────┘
```

- 中间列 `custom_minimum_size` 宽 `180 → 200`，`VBoxContainer` `separation = 12`，两组之间加一条 `_hssep()` 细分隔线。
- 「模式」组保持现状不变（标题 22 / 按钮 180×66 字号 28 / 小字 18）。
- 「难度」组：标题「难度」22（`MIDTXT`）；下面 `HBoxContainer(separation = 8)` 放**分段双选**两个按钮，各 `96×60`、字号 24：
  - 「轻松」选中色 `#7fc45c`（首页 `EASY_ON`），「挑战」选中色 `#e0604f`（首页 `CHALLENGE_ON`）。
  - 未选中：底 `Color(0.29, 0.35, 0.31, 0.55)` + 描边 `Color(1,1,1,0.28)`，圆角 16、描边宽 1.6（与 `_ghost_btn` 一致）。
  - 选中态：底色高亮 + 文字改深色 `INK`（对比度足够）+ 按钮底部 4px 白色高光条（`Color(1,1,1,0.38)`，与首页 `_draw` 的选中条一致）。
  - 小字「房主可切换」18（`SUB`）。
- 为什么用分段双选而不是循环单按钮：难度只有两档，分段能一眼看出「当前是哪一档、有哪两档」，比循环按钮少一次点击；高度（60）比模式按钮（66）更矮，中间列不会把英雄卡撑高。

### 4.2 顶部状态：模式胶囊旁加难度胶囊

顶行 `top_bar` 在 `_mode_pill` 左侧加 `_diff_pill`（`_pill("轻松", FILL_JOIN)`，`separation = 10`）：轻松用绿 `#7fc45c`、挑战用 `#e0604f`，文字 22。作用：任何视图（主视图 / 房间 / 加入）都能看到当前难度。

### 4.3 房间列表行：加难度胶囊

`set_rooms()` 每行 `name_row` 在模式胶囊后加难度胶囊（数据 `r.get("diff", "easy")`），与模式胶囊同排同尺寸。

### 4.4 只读态（队友）

`can_switch_diff == false` 时两个难度按钮 `disabled = true`：Godot 默认 disabled 样式偏灰，保证文字仍可读；`_on_diff_pressed()` 保留兜底：非房主触发时 `set_error("难度由房主切换")`，与 `_on_mode_switch_pressed()` 行为一致。

### 4.5 布局硬约束（真机教训）

- 所有 `Label` 一律 `autowrap_mode = AUTOWRAP_OFF`（真机上曾因换行导致布局塌成竖条）。
- 标签统一用 `_mk_label()` 创建，不裸建 `Label`。
- 英雄卡高度不得被中间列撑高：头像 120 + 换人按钮列（260×84 ×2 + 间隔 10）保持不变；若 1280×720 下挤压，改判据见 §7 风险。

## 5. 逐条改动（待执行，勾选由实现时补）

### 5.1 `scripts/net/net_protocol.gd`

- [x] 新增 `const MSG_DIFF := 21   # 房间内切换难度：{diff u8}（房主 -> 队友）`
- [x] `VER` `7 → 8`，注释写明「新增 MSG_DIFF」。旧版本客户端会在 HELLO 校验被拒（已有提示「对方游戏版本不一致，请安装同一版本后重试」），属预期行为。

### 5.2 `scripts/ui/net_lobby.gd`

- [x] 新增状态：`var diff := 0`、`var can_switch_diff := false`。
- [x] 新增信号：`signal diff_changed(difficulty: int)`。
- [x] 新增成员：`_diff_pill` / `_diff_pill_label` / `_diff_btn_easy` / `_diff_btn_challenge`。
- [x] `_build_mode_switch()` → `_build_room_settings()`：按 §4.1 加「难度」组（分段双选 + 小字 + 分隔线），列宽 180→200。
- [x] `_build()` 顶行加 `_diff_pill`（§4.2）。
- [x] 新增 `_on_diff_pressed(d: int)`：非房主 → `set_error("难度由房主切换")` 并 return；否则 `diff_changed.emit(d)`。
- [x] 新增 `set_diff(d: int)`：更新 `diff`、两个按钮选中/未选中样式与文字色、顶部难度胶囊文字与底色（仿 `set_mode()` 写法）。
- [x] `set_rooms()` 每行加难度胶囊（§4.3）。
- [x] 按钮禁用同步：新增 `_refresh_diff_buttons()`，在 `set_diff()` / `_refresh_views()` 里把 `disabled = not can_switch_diff` 落地。

### 5.3 `scripts/main.gd`

- [x] `_open_net_lobby()`：创建大厅后 `net_lobby.set_diff(current_difficulty)`、`net_lobby.can_switch_diff = false`；连接 `net_lobby.diff_changed.connect(_net_diff_changed)`。
- [x] `_net_create_room()`：`net_lobby.can_switch_diff = true`；`lan.start_host({… "diff": "easy"/"challenge"})`。
- [x] `_net_join_room()` / `_net_close_room()`：`net_lobby.can_switch_diff = false`。
- [x] 新增 `_net_diff_changed(d: int)`（照抄 `_net_mode_changed()` 结构）：更新 `current_difficulty`、`net_lobby.set_diff(d)`、`lan.room_info["diff"]`，并向 `server_peer` 与所有 `clients` 广播 `MSG_DIFF`（1B）。
- [x] `_net_lobby_message()`：
  - `MSG_HELLO` 分支（房主）：在已有 `MSG_HERO` / `MSG_MODE` 之后**再发一次 `MSG_DIFF`**（队友后加入也要拿到最新难度）。
  - 新增 `elif t == NetProto.MSG_DIFF`：`pl.size() >= 1` → `current_difficulty = clampi(pl.decode_u8(0), 0, 1)`、`net_lobby.set_diff(...)`、debug print `[NET] peer diff -> easy|challenge`。
  - `MSG_START` 分支**不改**：开局难度以 START 载荷为权威。
- [x] 可选调试参数：`--net-diff=challenge`（配合 `--net-create` 预设难度，供 E2E 自动化）。

### 5.4 一致性约束（必须遵守）

- 队友端 `current_difficulty` 只用于**显示**；真正开局难度永远取 `MSG_START` 的 `diff`，避免「显示挑战、实际轻松」。
- 任何路径（解散重建 / 结算页「返回房间」/ 回首页）都不得把 `current_difficulty` 清零或回退成默认值。
- 客户端 `set_diff()` 与 `MSG_START` 冲突时以 START 为准（`MSG_START` 分支里再 `net_lobby.set_diff(diff)` 一次，保证界面与实际一致）。

### 5.5 文档与版本

- [x] `godot/project.godot` `config/version` → `5.7.0`（新功能 → 次版本号）。
- [x] `CHANGELOG.md` 新增 `[5.7.0] - <日期>`：新增（房间内难度选择）+ 说明 VER 7→8 导致旧版本不能联机。
- [x] `README.md` 局域网双人合作小节补一句：房主可在房间内切换难度，队友实时可见。
- [x] 构建用 `-VersionCode 141`（单调递增，当前 140）。

## 6. 验收判据（全部满足才算完成）

功能：

- [x] A1 房主在房间内点「挑战」：顶部难度胶囊变「挑战」且变橙红，中间分段按钮高亮切换。
- [x] A2 队友端 ≤1 秒内同步显示「挑战」，且两个难度按钮为禁用（只读）态。
- [x] A3 队友点难度按钮不改变难度（禁用不触发；若走兜底则状态栏提示「难度由房主切换」）。
- [x] A4 队友**加入前**房主先切难度：队友加入后立即显示正确难度（HELLO 应答带 `MSG_DIFF`）。
- [x] A5 房间列表行显示难度胶囊；房主切换后列表刷新（`ANNOUNCE_MS = 500`）同步。
- [x] A6 出发后双端日志 `[SIM] … difficulty=challenge` 一致，无 `[NET] FATAL`。
- [x] A7 解散重建 / 结算页「返回房间」/ 回首页后，难度保持最后一次选择。
- [x] A8 旧版本（VER 7）客户端加入被拒并提示版本不一致。

质量：

- [x] B1 无头回归：`RULE_OK` / `RIVER_OK` / `SIM_OK` / `FLOW_OK` / `NETSIM_OK` / `NET_OK`，无 `SCRIPT ERROR` / `Parse Error`。
- [x] B2 双进程 E2E（127.0.0.1）：房主 `--net-create --net-auto-start --net-diff=challenge`，客户端 `--net-join=127.0.0.1 --hero=fox`；双端 stderr 为空；客户端出现 `[NET] peer diff -> challenge`。
- [x] B3 录帧核对（1920×1080 与 1280×720 各一轮，四个画面）：
  主视图 / 房间视图（房主）/ 房间视图（队友只读）/ 加入视图（列表含难度胶囊）。
  判据：标签不换行不截断；中间两组与两侧英雄卡垂直居中、左右对称；选中态高亮唯一；按钮热区 ≥44vp（实际 96×60 / 180×66）；无叠字；英雄卡高度与 5.6.1 一致（未被撑高）。
- [x] B4 APK 独立核验：`aapt2 dump badging`（`com.sctale.taparena` / versionCode 141 / versionName 5.7.0 / `arm64-v8a`）+ `apksigner verify --print-certs`（`CN=TapArena`）+ `Get-FileHash` 回填 README（若 README 记录了哈希）。
- [ ] B5 真机双人验收（用户实测）：房间内切换难度、双端显示、敌方 AI 强度变化可感知。

## 7. 风险与回滚

- **旧版本无法联机**：VER 7→8 必然发生，需在 CHANGELOG 明确写出。
- **中间列变高挤压英雄卡**：1280×720 下若英雄卡被压缩，优先把「难度」组改为放到房主面板 `_host_box`（仅房主可点）并保留顶部胶囊 + 列表胶囊；不得缩小头像或换人按钮。
- **显示与实际不一致**：靠 §5.4「START 为权威」兜底。
- **回滚**：改动集中在协议常量、大厅 UI、main 接线三处，单个提交可 `git revert`。

## 8. 性能影响（AGENTS.md 要求）

新增约 6 个 Control（2 个难度按钮、1 个标题、1 个小字、1 条分隔线、顶部与列表各 1 个胶囊），无 3D 节点、无透明覆层、无每帧脚本循环；大厅固定 30fps。`set_rooms()` 原本每 0.1 秒重建列表行，多一个胶囊不改变量级。

## 9. 执行顺序

1. 协议常量 + VER → 2. 大厅 UI（先录帧确认静态布局）→ 3. main 接线与广播 → 4. E2E 与门禁 → 5. 文档/版本 → 6. 构建 APK + 独立核验 → 7. 本地提交（**不 push**，`git add` 只列本任务文件）。
