# 萌兽峡谷 TapArena

给 6–12 岁孩子玩的**森林推塔小游戏**：3v3 单路或 5v5 三路，选一只动物英雄，清兵线、拆塔、推水晶。
**40 位自制像素动物与神兽英雄** · 无抽卡 · 无内购 · 无广告 · 不连接互联网（支持局域网双人合作）。

## 玩法

- **3v3 单路**：3:00 终极对决 + 峡谷巨兽，4:45 兜底结算，几分钟一局。
- **5v5 三路**：对角三路 + 野区营地 + 河道灵兽，九级成长、8:00 上限。
- **40 位英雄 · 6 职业**（坦克 / 战士 / 刺客 / 射手 / 法师 / 辅助）：每位 3 个专属技能与专属特效；
  阵容职业唯一（玩家选刺客，本队不再有别的刺客），5v5 每队一名打野（刺客 → 战士 → 坦克兜底）。
- **胜负**：拆掉两座塔后进攻水晶；时间到按综合评分判定（塔数 40% / 塔血 20% / 水晶 25% /
  击杀 10% / 输出 5%），评分接近时判平局。
- **特色**：连续击败播报（二连击破～五连击破）、推塔奖励叶灵随兵线、河道灵兽 60 秒全队增益、
  峡谷巨兽随机站边、王者式选敌（英雄优先 / 残血补刀）、小地图、建筑遮挡挖空、回血药剂。

## 下载

- 最新安卓包见 [Releases](https://github.com/sctale/TapArena/releases/latest)
  （`TapArena-v<版本>.apk`，arm64-v8a，Android 7.0+）。
- 国内加速下载：[SCTale 工坊](https://pocket-workshop-opepevwxacy6.qoder.zone/)
- 包名 `com.sctale.taparena`，签名 `CN=TapArena`，与历史版本同一把 keystore，可覆盖升级；
  首次启动只申请网络权限（仅用于局域网双人合作），不连接互联网。

## 怎么玩

| 平台 | 移动 | 技能 |
| --- | --- | --- |
| 手机 / 平板 | 左下角拖动摇杆 | 右下角三个圆形技能键（大招 2 级解锁） |
| 电脑 | WASD / 方向键 | Q / E / R 技能 |

难度在首页选「轻松 / 挑战」（挑战提高 AI 主动性与敌方伤害）；右上角暂停键或 P / Esc 暂停。
横屏锁定、支持刘海屏、全屏沉浸式；数据只保存在本机（音效偏好），不连接互联网、不上传；联机仅限同一 WiFi / 手机热点的局域网。

## 局域网双人合作

两台手机连同一 WiFi 或同一手机热点，首页点「联机」：

- **房主**：点「创建房间」，把屏幕上显示的 `IP:47777` 告诉队友；队友加入后点「出发！」。
- **队友**：点「搜索并加入」，列表里出现房间后点「加入」。搜不到时用大厅自带的**数字键盘**输入房主 IP
  （手机热点一般是 `192.168.43.1`，可点「热点 IP」一键填入），再点「连接」——不会弹系统输入法挡住输入框。
- 双方各控一名蓝方英雄，英雄卡显示头像、名称、职业与一句话简介；房间内「换职业」跳到下一个职业的
  第一位英雄、「换英雄」在当前职业内循环（所选英雄实时同步给对方）。**双方英雄与职业都不能重复**：
  切换时自动避开队友已选的英雄与职业，冲突时红字提示并禁止出发。队友加入后右侧卡片显示房主信息。
- 两张英雄卡中间可切换 **3v3 / 5v5**（房主切换，队友只读并自动同步）。
- 联机对局不会因为切后台 / 失焦而自动暂停（暂停必须双方同步），手动暂停键仍可用。
- 对局中右上角小地图里，**真人队友是亮绿外环的大圆点**（本机玩家白环青芯、AI 队友普通蓝点）。
- 比赛结束后联机结算页有「返回房间」：房主重新开房等队友，队友按原 IP 自动重连。
- 房间自动搜索走 UDP 广播 + 本机 /24 子网单播扫描；需要 `INTERNET` / `ACCESS_NETWORK_STATE` /
  `ACCESS_WIFI_STATE` / `CHANGE_WIFI_MULTICAST_STATE`（都是普通权限，安装即授予，不弹窗）。
- 两端必须装同一个版本（协议与数据哈希会校验，不一致直接拒绝联机）。

## 构建与测试

工程在 `godot/`（Godot 4.7.2，GL Compatibility，Android 导出 arm64-v8a）。

```powershell
# 构建 + 全量回归 + 校验 + 复制 APK 到项目根目录
powershell -ExecutionPolicy Bypass -File .\tools\godot-build.ps1 -VersionCode <新 versionCode>
```

```powershell
# 规则 + 10 局无头对局回归
godot --headless --path godot --script res://tests/sim_headless.gd
# 首页 → 战斗 → 首页状态机回归
godot --headless --path godot --script res://tests/flow_headless.gd
# 桌面快速试玩（跳过首页）
godot --path godot -- --skip-home --auto-run
```

版本号只改 `godot/project.godot` 的 `config/version`；发布与协作纪律见 `AGENTS.md`。

## 目录

```text
godot/                 唯一主线（Godot 4.7.2 工程）
  data/heroes.json     40 位英雄 × 3 技能与配色
  data/rules.json      数值、节奏、巨兽/灵兽/结算规则
  scripts/core/        纯逻辑 BattleSim（可无头跑）
  scripts/view/        3D 表现：模型、动画、特效、相机
  scripts/ui/          首页、HUD、输入、详情展示台
  scripts/art/         像素图集、体素模型、头像与图标
  tests/               sim_headless / flow_headless 回归
tools/godot-build.ps1  唯一本地构建发布脚本
www/ + android/        Web 版 1.3 冻结存档（历史，不更新）
```

## 技术要点

- 纯逻辑 `BattleSim` 不引用节点/相机/UI/音频，60Hz 模拟 + 渲染层插值。
- 体素模型：盒子合并单网格、整盒内嵌剔除、顶点索引化；颜色走每模型 1×64 调色板纹理，
  规避 Android ANGLE 下顶点色通道互换问题。
- 音效与 BGM 运行时程序合成；大招台词为本地音频资产。
- 移动端固定渲染预算：3D 0.9 缩放、单 split 阴影、特效池懒创建。

## 更新日志

全部版本历史见 [CHANGELOG.md](CHANGELOG.md)。最新下载与版本号以
[Releases](https://github.com/sctale/TapArena/releases) 为准。

## 素材授权与使用许可

首页背景、英雄立绘与应用图标均由 AI 生成并为项目原创；没有使用《王者荣耀》或其他商业游戏的
图片、音频、UI 素材。玩法机制属于通用 MOBA 规则，未复制任何具体角色、外观或文案。

**使用许可**：个人 / 家庭 / 教学 / 研究等非商业使用免费，保留署名即可；
**商业使用须事先取得作者书面授权**——请在
[Issues](https://github.com/sctale/TapArena/issues) 提交「商业授权申请」，获同意后
必须在游戏内（启动画面或关于页）与商品描述中注明开发者 sctale。
完整条款见 [LICENSE](LICENSE)。

## 历史存档

Web 版 1.3（HTML5 Canvas + Phaser 特效层）已冻结，源码在 `www/` 与 `android/`，
封存在 git 标签 `web-v1.3.0`，不再接收更新。
