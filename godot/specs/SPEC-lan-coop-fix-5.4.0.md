# SPEC · 5.4.0 联机真机回归修复 + 房间内职业互斥/模式切换/房主信息

## 根因（Review 结论）

1. **队友进局后卡住然后退出（真机，5.2 诊断漏掉的深层 bug）**
   - `NetMatch._set_paused(v, is_host_cmd)` 把**房主下发的 MSG_PAUSE**（`v=true, is_host_cmd=false`）
     误判成「客户端自己请求暂停」：只回发 `MSG_PAUSE_REQ` 并 return，**客户端从不进入暂停态**。
   - 房主 `paused=true` 后 `main._process` 的 `if not paused:` 分支不再 `poll_session()`/`host_step()`
     → 房主停发帧与心跳；客户端 `paused=false` 继续 poll 但无帧可消费 → **画面卡住**；
     6 秒收不到包 → 判定「房主已离开」→ fatal → 4 秒后回首页。
   - 触发源：进入对局时 Android 的 `NOTIFICATION_WM_WINDOW_FOCUS_OUT` / `APPLICATION_PAUSED`
     触发 `main._toggle_pause()` 自动暂停——联机时这会把队友一起拖进暂停。
   - 附带死锁：暂停期间双方都不 poll，房主恢复暂停后客户端收不到 MSG_PAUSE，会永远停在暂停。
2. **换职业/换英雄按钮太小**：150×50 / 字号 22，真机上不好点。
3. **职业与英雄应互斥**：房间内只检测了同英雄，没检测同职业；切换时也不会避开队友已占用的英雄/职业。
4. **队友加入后右侧不显示房主信息**：客户端 HELLO 只带自己的英雄，房主回 WELCOME 不带英雄，
   房主也没主动发 `MSG_HERO`，客户端右侧一直是「等待加入」。
5. **房间内不能切 3v3/5v5**：模式只在首页选，进房间后固定；需要房间内可切换并同步给队友。

## 范围

- 改：`scripts/net/{net_match,net_protocol}.gd`、`scripts/main.gd`、`scripts/ui/net_lobby.gd`、
  `godot/project.godot`、CHANGELOG、README。
- 不动：战斗模拟、帧格式（协议 `VER` 6 → 7，仅新增 `MSG_MODE`）。

## 逐条改动

- [x] 1.1 `net_match.gd`：暂停重构为 `_apply_pause(v)`（权威状态，两端直接应用；房主才广播），
      `request_pause()` 房主直接切换、客户端只发 `MSG_PAUSE_REQ`；客户端收到 MSG_PAUSE 直接应用。
- [x] 1.2 `main._process`：`net_match.poll_session()` 移出 `if not paused:`，暂停期间仍收发
      （心跳/控制/帧），不再死锁、不再误判超时。
- [x] 1.3 `main._notification`：联机对局中失焦/切后台**不自动暂停**（联机暂停必须双方同步，
      自动暂停会打断队友）；单机行为不变。
- [x] 1.4 附带修掉对局中持续报错的既有 bug：`battle_view.gd` 三处把 `_box_mesh()`（返回 `Mesh`）
      赋给 `ArrayMesh` 变量（护盾叶片 / 猎杀菱形 / 慢半拍沙漏），运行时抛 SCRIPT ERROR。
- [x] 2 房间内两个按钮加大到 200×66 / 字号 27（纵向排列，间距 10）。
- [x] 3 房间内职业与英雄互斥：
  - [x] 3.1 `cycle_my_hero()` / `cycle_my_role()` 切换时自动跳过队友已占用的英雄与职业
        （`_blocked()` / `_peer_role()`；队友已选且在线时才跳）。
  - [x] 3.2 `_refresh_conflict()` 增加同职业检测：红字提示 + 房主出发按钮禁用；
        `main._net_host_start()` 与客户端收到 START 时都做兜底校验。
- [x] 4 房主收到 HELLO 后主动把自己的英雄用 `MSG_HERO` 发给队友；客户端据此显示房主头像/名称/职业/简介。
- [x] 5 房间内模式切换：
  - [x] 5.1 两张英雄卡中间加模式切换控件（显示 3v3 / 5v5），房主可点，队友只读（点击提示由房主切换）。
  - [x] 5.2 新增 `MSG_MODE(20)`：房主切换后广播，队友同步更新房间显示与 `current_mode_5v5`；
        房主同时更新 UDP 房间宣告里的 `mode`；**队友加入时也会收到当前模式**（HELLO 应答里带）；
        `NetProto.VER` 6 → 7。
- [x] 6 版本 5.4.0 / versionCode 137；CHANGELOG + README 同步。

## 性能影响

- 暂停期间继续 poll ENet（仅网络收发，无 sim 推进）；房间内多一个模式按钮。战斗内零新增节点。

## 验收

- [x] 门禁 `SIM_OK` / `RULE_OK` / `RIVER_OK` / `FLOW_OK` / `NETSIM_OK` / `NET_OK` 全绿。
- [x] 暂停同步回归（E2E 房主自动暂停）：客户端 `pause=true` → `pause=false`，无 FATAL；
      暂停期间双方不判超时。
- [x] 桌面录帧：房主房间页中间模式切换 + 大按钮；客户端加入后右侧显示房主头像/名称/职业/简介。
- [x] 双进程 E2E：客户端收到 `MSG_HERO`（peer hero updated=tiger）、`MSG_MODE`（peer mode -> 3v3），
      双方同 seed 进局；房主与客户端 stderr 均无脚本错误（护盾特效报错已消除）。
- [x] APK：versionCode 137 / versionName 5.4.0 / arm64-v8a / `CN=TapArena`。
- [ ] 真机双人验收：待用户实测。
