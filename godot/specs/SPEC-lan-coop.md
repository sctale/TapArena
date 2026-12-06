# SPEC：局域网双人合作（5.0.0）

## 目标

两台手机在同一 WiFi / 手机热点下 **3v3 双人合作打 AI**：各控一名蓝方英雄，
断线由 AI 接管、整局内可断点重连；单机模式行为零变化。

## 架构

- **输入权威锁步**：房主唯一帧生成者与时钟；客户端纯镜像（收到帧才 step）。
  帧 15B：tick u32 + flags u8 + p1/p2 移动 i16×4 + p1/p2 技能位 u8×2，60Hz ≈ 1.5KB/s。
- **传输**：`ENetConnection`（不经 SceneMultiplayer）。通道 0 可靠（控制/技能/补发），
  通道 1 不可靠（移动快照 + 帧流，每包携带最近 4 帧冗余）。
- **输入语义**：移动 = 请求 tick 的最新快照（不可靠）；技能 = 可靠提交（seq 去重/ACK），
  房主写入 T+2 权威帧；两端只在消费权威帧时触发技能。
- **断线接管**：心跳 2s / 超时 6s；房主检测到客户端离开 → `takeover_p2()`（AI 接管），
  继续打完整局。房主离开 → 客户端提示并回首页。
- **断点重连**：房主缓存整局权威帧（上限 36000 帧 ≈ 10 分钟）；客户端重连 HELLO 带
  last_tick → 房主 `RESUME_BEGIN{from,to,resume_at}` + 分块补帧 → 客户端无渲染快进
  （P2 期间一律 AI）→ 到达 resume_at 恢复 P2 控制。无需序列化 BattleSim。
- **防分叉**：握手校验协议版本 + heroes/rules 数据哈希；每 30 tick 双端
  `state_digest()`（clock/rng.state/英雄/小兵/塔/水晶/野怪/巨兽/弹道/领域/蜂群/帧池）
  比对，不一致 → 「同步异常」提示 + 诊断 + 回首页。
- **暂停**：客户端请求、房主裁决；双端在 tick 边界暂停（帧继续心跳，不生成新 tick）。
- **视角**：`sim.viewer_hero()`（房主=P1，客户端=P2）；相机/观战/HUD/技能盘/音效/结算
  全部按 viewer 渲染；单机 viewer==player，行为与 4.73 完全一致。
- **职业阵容**：coop 时蓝方 P1+P2 职业互斥、队友补位；双方不能选同一英雄（大厅提示）。

## 连接与大厅

- 首页新增「联机」入口（模式/难度按钮之间）。
- 大厅：创建房间（显示本机 IP / 端口 47777，UDP 发现端口 47778）· 搜索房间
  （UDP 广播，3s 过期）· 手动输入房主 IP 兜底 · 出发（房主下发 seed/难度/双方英雄）。
- V1 不引入 Android 插件（不在应用内开热点）；房主按提示开系统热点或共用 WiFi。
- 权限：仅 `INTERNET`（normal，无弹窗）；构建脚本断言 Manifest 含 INTERNET。
  Android 17（targetSdk≥37）未来需 `ACCESS_LOCAL_NETWORK`，预留降级手动 IP 路径。

## 关键文件

- 新增：`scripts/net/{net_protocol,net_session,net_match,lan_discovery}.gd`、
  `scripts/ui/{net_lobby,net_overlay}.gd`、`tests/{net_sync_sim,net_headless}.gd`。
- 修改：`scripts/core/battle_sim.gd`（player2/viewer/digest/takeover/coop setup）、
  `scripts/main.gd`（联机驱动与大厅）、`scripts/ui/{home,hud,input_hub}.gd`（viewer 化/输入代理）、
  `tools/godot-build.ps1`（INTERNET + NETSIM/NET 门禁）、README/AGENTS/CHANGELOG。

## 验收

- `SIM_OK` / `RULE_OK` / `RIVER_OK` / `FLOW_OK` 全绿（单机零回归）。
- `NETSIM_OK`：两局整局双 sim 摘要全等（含 6000 tick 处 AI 接管后仍全等）+ 灵敏度 +
  合作职业唯一。
- `NET_OK`：单进程双端 900 tick 摘要全等、帧缓存完整。
- `aapt2 dump badging` 含 INTERNET；模拟器安装启动、首页联机入口与大厅可用。
- 真机双人验收（两台手机，热点与路由器 WiFi）：待用户实测。
