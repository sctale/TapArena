# SPEC · 5.5.0 联机页头像样式统一 + 房间页 UI 优化 + 回房间英雄还原

## 目标

1. 联机页头像与首页头像样式统一（比例、底板、描边一致）。
2. 联机页其他值得优化的 UI 项一并处理。
3. 返回房间后双方英雄应回到上一局各自用的英雄（现在变成同一个）。

## 根因

- **回房间英雄相同**：[main.gd] `_start_match()` 第一行 `current_hero = hero_id`，
  客户端用 `_start_match(p1, ..., p2, 2)` 进局 → `current_hero` 被写成**房主的英雄**；
  回房间时 `set_hero_choices(..., current_hero)` 于是双方英雄相同。房主侧不受影响
  （出发前已 `current_hero = net_lobby.my_hero_id()`）。
- **头像比例不一致**：首页头像是「深色底板 + 像素头像 + 浅金描边」的方形卡片；
  联机页是裸 `TextureRect`（104×104，无底板无描边），视觉大小与风格都对不上。

## 范围

- 改：`scripts/main.gd`、`scripts/ui/net_lobby.gd`、`godot/project.godot`、CHANGELOG、README。
- 不动：网络协议、战斗模拟、HUD。

## 逐条改动

- [x] 1 头像统一：联机页头像改成与首页一致的「深色底板 + 描边」方形卡片，尺寸 120×120，
      最近邻采样；等待队友时显示灰色占位头像（`?`）。
- [x] 2 联机页 UI 优化：
  - [x] 2.1 加入成功后（收到 WELCOME）切到「已在房间」视图：隐藏房间列表与 IP 数字键盘，
        只留双方英雄卡 + 状态提示，避免误触键盘与列表；连接失败 / 掉线回到加入视图可重试。
  - [x] 2.2 房主房间页的 IP 大字旁加「复制」按钮：点一下复制到剪贴板并提示「已复制」。
  - [x] 2.3 三列（我方卡 / 模式切换 / 队友卡）间距与对齐统一。
- [x] 3 回房间英雄还原：`_start_match()` 客户端（`net_mode == 2`）用 `p2_hero` 作为
      `current_hero`，房主保持 `hero_id`；回房间后双方各自回到上一局用的英雄。
- [x] 4 版本 5.5.0 / versionCode 138；CHANGELOG + README 同步。

## 性能影响

- 大厅阶段多 1–2 个 PanelContainer / Button，无常驻 3D 节点；战斗内零改动。

## 验收

- [x] 门禁 `SIM_OK` / `RULE_OK` / `RIVER_OK` / `FLOW_OK` / `NETSIM_OK` / `NET_OK` 全绿。
- [x] 桌面录帧：头像底板/描边与首页一致、队友占位头像、IP 复制按钮、加入后收起列表与键盘。
- [x] 双进程 E2E：客户端 `[MATCH] hero=tiger current=fox`（保留自己的英雄）、房主 `current=tiger`，
      双方同 seed 进局，无脚本错误。
- [x] APK：versionCode 138 / versionName 5.5.0 / arm64-v8a / `CN=TapArena`。
- [ ] 真机双人验收：待用户实测。
