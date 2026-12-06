# SPEC · 5.2.0 联机真机问题修复 + 房间页重做

## 目标

真机反馈的 5 个联机问题全部处理：加入方被踢回首页、搜不到房间、房间内选人无简介、
IP 输入框被系统键盘挡住、房间页排版混乱。单机行为零变化。

## 根因（Review 结论）

1. **加入方直接退回首页**
   - 主因：`NetMatch.poll_session()` 的 6 秒超时（`TIMEOUT_MS`）从客户端 attach 那一刻起算。
     房主发出 START 后要同步加载整场战斗（体素模型 + HUD），Android 上常超过 6 秒，
     这期间房主不 poll、不发帧；客户端先加载完就判定「房主已离开」→ `fatal` → 2.2 秒后
     `main._show_home()`。表现就是加入的人自己退回首页，房主侧显示 AI 接管。
   - 次因：英雄 id 在 HELLO / START / HERO 里只有 8 字节（`_write_hero8`），
     `chameleon`（9 字节）及之后更长的 id 被截断 → START 校验 `p2 != current_hero` 直接拒绝开局。
   - 隐患：客户端摘要记录键是 `tick % 30 == 0` 的下一帧（29/59/…），房主发的是 30/60/…，
     **防分叉校验从未真正比对过**。
2. **搜不到已建立的房间**
   - 主因：`LanDiscovery.start_client()` **从未被调用**（`main.gd` 只在创建房间时 `start_host`），
     客户端根本没有 UDP 发现，列表永远空。
   - 次因：Manifest 只有 INTERNET，缺 `CHANGE_WIFI_MULTICAST_STATE` / `ACCESS_WIFI_STATE`；
     Android 无 MulticastLock 时广播/组播常被丢弃；房间 3 秒过期 + 大厅 0.5 秒才 poll 一次，
     抖动就消失。
3. **房间内选人只有名字**：需要头像 + 名称 + 职业 + 简介。
4. **IP 输入框被系统软键盘挡住**：`LineEdit` 会拉起系统输入法。
5. **房间页排版**：需重排。

## 范围

- 改：`scripts/net/{net_match,lan_discovery,net_protocol}.gd`、`scripts/main.gd`、
  `scripts/ui/net_lobby.gd`、`tools/godot-build.ps1`、CHANGELOG、README、project.godot 版本。
- 不动：战斗模拟、美术、网络帧格式（仅 hero 字段 8B→16B，协议 VER 5→6）。

## 逐条改动

- [x] 1.1 客户端首帧宽限：未收到对端任何包前用 `FIRST_FRAME_GRACE_MS=25000` 判定超时，
      并 emit「等待房主加载对局…」；收到首帧后恢复 6 秒（房主侧同样宽限，避免误判队友离开）。
- [x] 1.2 fatal 提示停留 2.2s → 4s，回首页前能看到原因。
- [x] 1.3 hero id 字段 8B → 16B（HELLO 29B / START 38B / HERO 16B），`NetProto.VER` 5 → 6。
- [x] 1.4 修摘要键错位：客户端消费 tick t 后按 `t % DIGEST_EVERY == 0` 记录 `hist[t]`。
- [x] 2.1 进大厅即 `start_client()`；创建房间改 `start_host()`；加入/建房重试时重建发现实例。
- [x] 2.2 大厅发现 poll 0.5s → 0.1s；房间过期 3s → 6s；房主宣告 1s → 0.5s；探测 0.8s → 0.4s。
- [x] 2.3 新增 /24 子网单播扫描兜底（每轮 32 个地址轮转），穿透广播过滤与热点隔离。
- [x] 2.4 构建脚本补 `access_network_state` / `access_wifi_state` /
      `change_wifi_multicast_state` 权限并断言；运行时尝试 `MulticastLock`（失败静默降级）。
- [x] 3 房间内英雄卡：头像（32×32 像素头像，最近邻）+ 名称 + 职业胶囊 + `blurb` 简介；我方与队友各一张。
- [x] 4 移除 `LineEdit`，改为游戏内 IP 数字键盘（0-9 / `.` / 退格 / 清空 + 「热点 IP」一键填），不拉起系统输入法。
- [x] 5 房间页重排：顶行返回首页 + 模式胶囊 → 标题 → 双方英雄卡 → 房间状态卡 → 底部状态。
- [x] 版本 5.2.0 / versionCode 135；CHANGELOG + README 同步。

## 追加修复（Review 中发现，均为 5.0 遗留）

- [x] 房主大厅 WELCOME 载荷 13B → 14B（`encode_u32(10)` 越界写入失败）；`NetMatch._welcome_payload` 同样。
- [x] NACK 补发改走 `MSG_RESUME_DATA` 分块（原来直接发裸帧，客户端 `msg_type` 取到 tick 低字节被丢弃）。
- [x] 输入量化不一致：房主改为先量化（1/10000）再模拟与封帧，双端 900 tick 摘要全等。
  （摘要键修好后立刻暴露的真实分叉，此前被失效的校验掩盖。）

## 性能影响

- 大厅阶段新增 UDP 子网扫描（每 0.4 秒 ≤32 个小包，仅大厅期，不进战斗）。
- 英雄卡头像复用 `HeroPortraits.shared()` 单例缓存，无新增常驻节点；战斗内零改动。

## 验收

- [x] `SIM_OK` / `RULE_OK` / `RIVER_OK` / `FLOW_OK` / `NETSIM_OK` / `NET_OK` 全绿（构建脚本门禁）。
- [x] 双进程 E2E：`--net-create --net-auto-start` + `--net-join=127.0.0.1 --hero=fox` 双方同 seed 进局，
      客户端只收到合法消息类型（2/3/7/9/12/16），无脚本错误。
- [x] 桌面 1280×720 录帧核对大厅 / 房间页 / 加入视图（加入视图已能发现房间、IP 键盘完整可见）。
- [x] 模拟器（1080×2400）安装 5.2.0 启动无脚本错误；自动点击注入在 `-no-window` 下不生效，
      大厅交互未在模拟器上点验（MulticastLock 分支有逐级 null 保护，失败仅降级）。
- [x] APK：`com.sctale.taparena`、versionCode 135、versionName 5.2.0、arm64-v8a、`CN=TapArena`、
      Manifest 含 INTERNET + CHANGE_WIFI_MULTICAST_STATE。
- [ ] 真机双人验收（两台手机，热点与路由器 WiFi）：待用户实测。
