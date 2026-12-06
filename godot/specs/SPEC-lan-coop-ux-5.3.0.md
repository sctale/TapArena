# SPEC · 5.3.0 联机体验优化（换人加速 / 返回房间 / 小地图队友）

## 目标

联机体验三项优化：房间内换人更快（换职业 + 换英雄）、比赛结束可返回房间、
联机时小地图一眼找到真人队友。单机行为零变化。

## 范围

- 改：`scripts/ui/net_lobby.gd`（英雄卡双按钮）、`scripts/ui/hud.gd`（结算页第三按钮 + 小地图队友标记）、
  `scripts/ui/input_hub.gd`（`room_requested` 信号）、`scripts/main.gd`（回房间流程 + 调试参数）、
  `godot/project.godot` 版本、CHANGELOG、README。
- 不动：网络协议、战斗模拟、帧格式。

## 逐条改动

- [x] 1 房间内换人：
  - [x] 1.1 英雄卡按钮区改成「换职业」+「换英雄」两个按钮（纵向排列，触摸热区 ≥48）。
  - [x] 1.2 `cycle_my_hero()` 改为**当前职业内**循环下一位（原来 40 位全循环）。
  - [x] 1.3 新增 `cycle_my_role()`：切到下一个职业（坦克→战士→刺客→射手→法师→辅助），
        落在该职业第一位英雄；已选英雄同步给对方（复用 `hero_changed`）。
- [x] 2 结算页返回房间：
  - [x] 2.1 `hud.gd` 新增 `result_room_rect()` + `lbl_res_room` + `is_coop()`；仅联机局
        （`sim.player2 != null`）显示，联机时三按钮等宽并排（返回房间 / 再来一局 / 回首页），
        单机保持两按钮原布局。
  - [x] 2.2 `input_hub.gd` 新增 `room_requested` 信号并在结算页响应点击。
  - [x] 2.3 `main.gd` 记录 `net_role` / `net_last_host_ip`，新增 `_back_to_room()`：
        停掉对局网络资源 → 回大厅 → 房主重新开房（`_net_create_room`）、队友按原 IP 重连
        （`_net_join_room`）。连接失败沿用既有 10 秒超时提示。
- [x] 3 小地图队友：`hud._draw_minimap` 英雄循环里，联机局的**真人队友**改画大圆点 +
      亮绿外环 + 蓝芯（AI 队友仍是普通蓝点；本机玩家仍是白环青芯；BOSS 仍是金环），不与现有标记撞色。
- [x] 4 版本 5.3.0 / versionCode 136；CHANGELOG + README 同步。

## 性能影响

- 小地图每帧最多多画 4 个圆盘（联机 1 名真人队友），可忽略；结算页多一个按钮矩形。
- 大厅英雄卡多一个按钮，无新增常驻 3D 节点。

## 验收

- [x] `SIM_OK` / `RULE_OK` / `RIVER_OK` / `FLOW_OK` / `NETSIM_OK` / `NET_OK` 全绿（构建脚本门禁）。
- [x] 桌面录帧：大厅英雄卡双按钮；`--skip-home --coop --result` 联机结算页三按钮；
      `--skip-home --result` 单机结算页仍为两按钮；`--skip-home --coop --auto-run` 小地图队友绿环大点。
- [x] 双进程 E2E：`--net-create --net-auto-start` + `--net-join=127.0.0.1 --hero=fox` 双方同 seed 进局，
      客户端无脚本错误。
- [x] APK：`com.sctale.taparena`、versionCode 136、versionName 5.3.0、arm64-v8a、`CN=TapArena`。
- [ ] 真机双人验收：待用户实测。
