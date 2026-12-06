# SPEC · 5.1.3 联机大厅真机布局塌陷修复

## 目标

真机反馈：大厅只剩背景，标题逐字竖排、卡片/按钮全消失（内容被压到左侧极窄一列）。
根因：NetLobby 直属 Node3D，内部布局根用了 `MarginContainer` 仅靠 anchor 撑满；
真机上运行时尺寸变化不触发锚点子级重排（Node3D 父级通知链缺陷），
5.1.2 只校正了 NetLobby 自身 size，没有校正内部 margin。

## 范围

只改 `godot/scripts/ui/net_lobby.gd` 的布局根；不动玩法、网络、视觉素材。

## 逐条改动

- [x] 删除 `_build()` 中的 MarginContainer；`_root`（VBoxContainer）直接挂到 NetLobby。
- [x] `_process()` 每帧显式同步：`_root.position = (130, 30)`，
      `_root.size = viewport - (130+130, 30+26)`——与背景 `_draw()` 使用同一尺寸源，
      不再依赖任何 anchor 通知。
- [x] 版本 5.1.3 / versionCode 134；CHANGELOG 条目。

## 验收

- [x] 桌面 1280×720 录帧：大厅/房间页布局与 5.1.2 一致（clear_ratio=0、按钮齐整）。
- [x] 模拟器 2400×1080 安装：大厅两张卡片与按钮居中完整、无脚本错误。
- [x] SIM / FLOW / RIVER / NETSIM / NET 门禁全绿；产物签名与版本核对。

## 追加根因（实测）

- 布局塌陷的主因是 `_mk_label` 的 autowrap：Label 最小宽度为 1，在 HBox 中未分配宽度时
  逐字竖排，标题行高 991px、胶囊行 161px，内容总高 1754px 超出 1080 屏，卡片全部移到屏外。
  修复：全部标签改为 AUTOWRAP_OFF（需要换行处已有显式换行符）。
- 次要问题：布局根依赖 MarginContainer 锚点，Node3D 父级下运行时尺寸变化不重排；
  改为 _process 每帧显式同步 position/size。
