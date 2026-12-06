# SPEC：新增 5 位英雄（4.71.0）

## 目标

在现有 35 位英雄基础上新增 5 位有鲜明机制记忆点的小动物英雄，补足职业分布
（辅助/坦克/法师/刺客/射手各 +1，总数 40），单机行为不回归。

## 范围

- 数据：`godot/data/heroes.json` 新增 5 位。
- 逻辑：`scripts/core/battle_sim.gd` 新增 3 个技能 kind（`delay`/`field`/`wave`）
  与 2 个状态（延迟伤害池、致盲/黏滞）。
- 表现：体素模型、特效签名、大招图标、头像、施法动作、台词与普攻音效。
- 测试：`sim_headless`/`flow_headless` 由 35 → 40，并新增新机制断言。
- 不动：现有 35 位英雄的数值与技能、地图、节奏、胜负规则。

## 新英雄定案

### 1. 浪浪（海豚 · 辅助）
- 数值：hp 900 / dmg 42 / range 360 / atk 0.74s / speed 262 / radius 32 / height 78
- 配色：蓝灰 `#6FB7C9` / 深 `#2E5F73` / 白肚 `#EAF7F5` / 点缀 `#8FE3D9`
- 技能：
  1. 回声浪圈（mark）：环形声波伤敌减速，被声呐标记的敌人受伤加深 2.5s；cd 8.5，dmg 55，radius 185，slow 0.5，mark_time 2.5。fx `echo_ping`
  2. 逐浪冲（dash）：前冲 235 并撞开敌人；cd 7，dmg 55，radius 110，knock 12。fx `fin_wake`
  3. 巨浪推进（wave·新）：推出一道向前行进的浪墙，撞到的敌人受伤、被推退并减速；cd 30，dmg 130，宽 120，speed 300，行程 560，knock 42，slow 1.4。fx `tide_wall`

### 2. 懒懒（树懒 · 坦克）
- 数值：hp 1620 / dmg 48 / range 128 / atk 0.92s / speed 240 / radius 36 / height 84
- 配色：灰褐 `#9A8B77` / 深 `#5C4F40` / 浅 `#E8DFCE` / 点缀 `#C9B458`
- 技能：
  1. 慢半拍（delay·新）：3 秒内受到的伤害 55% 延迟到之后 3 秒内缓慢结算（可被击败，只是变慢）；cd 14。fx `slow_clock`
  2. 慢慢拍（cone）：慢挥大爪扇击击退并减速；cd 8，dmg 80，radius 150，knock 22，slow 0.9。fx `sloth_swat`
  3. 时光黏滞（field·新）：大范围黏滞领域，敌人强减速（速度降至 0.32）并持续受小伤害；cd 30，radius 235，life 3.5，sticky 0.32，dot 8/s。fx `time_drip`

### 3. 墨墨（章鱼 · 法师）
- 数值：hp 900 / dmg 52 / range 400 / atk 0.78s / speed 252 / radius 32 / height 74
- 配色：紫红 `#B65C7A` / 深 `#6E2E46` / 浅 `#F3D9E2` / 点缀 `#E8A0B8`
- 技能：
  1. 墨汁喷溅（cone）：喷出扇形墨汁，伤敌减速；cd 7，dmg 72，radius 165，slow 0.7。fx `ink_cone`
  2. 喷墨推进（dash）：向前喷水推进，落脚留下墨渍减速带；cd 8.5，dmg 45，radius 100，range 240，zone=true。fx `ink_jet`
  3. 墨云蔽日（field）：大范围墨云，敌人减速、持续掉血，AI 英雄在云中短暂迷茫（不索敌不施法）；cd 32，radius 255，life 4.0，slow 0.8，blind 0.5s 刷新，dot 10/s。fx `ink_cloud`

### 4. 丝丝（蜘蛛 · 刺客）
- 数值：hp 950 / dmg 60 / range 160 / atk 0.64s / speed 266 / radius 30 / height 68
- 配色：深紫 `#5E4A78` / 深 `#332743` / 浅 `#D8CEE8` / 点缀 `#E86A6A`（红纹）
- 技能：
  1. 弹丝（projectile）：射出一缕黏丝，命中减速；cd 6.5，dmg 78，speed 760，slow 0.9。fx `thread_shot`
  2. 荡丝（blink）：瞬移到目标方向落地炸丝；cd 9，range 260，radius 110，dmg 50。fx `web_swing`
  3. 天罗地网（aoe）：大范围撒网，定身 1.1 秒并减速；cd 30，dmg 140，radius 225，stun 1.1，slow 1.6。fx `web_ult`

### 5. 凌凌（鹰 · 射手）
- 数值：hp 880 / dmg 52 / range 470 / atk 0.70s / speed 274 / radius 31 / height 80
- 配色：棕金 `#A8763E` / 深 `#5E3C1E` / 白首 `#F5EFE2` / 点缀 `#F2C14E`
- 技能：
  1. 羽刃（projectile）：射出可穿透 2 个目标的羽刃；cd 6.5，dmg 85，speed 900，pierce 2。fx `feather_fan`
  2. 振翅（backstep）：后跃拉开距离并射出三支羽箭；cd 9，range 220，dmg 42×3，speed 760。fx `wing_flick`
  3. 神鹰扑食（leap）：俯冲扑向残血英雄身后，落地击飞；cd 30，range 420，behind 90，dmg 175，radius 190，knock 26，stun 0.45。fx `eagle_dive`

职业分布（新）：战士 7 / 法师 7 / 辅助 6 / 坦克 7 / 射手 7 / 刺客 6 = 40。
性别（台词）：浪浪女、懒懒男、墨墨女、丝丝女、凌凌男 → manifest 21 女 / 19 男。

## 模拟层改动（battle_sim.gd）

1. `Unit` 新字段：`blind_t`、`sticky_t`、`delay_t`、`delay_pool`、`delay_tick`、`delay_src`。
2. `deal_damage`：目标 `delay_t > 0` 且为英雄时，把 `delay_ratio`（默认 0.55）的伤害
   记入 `delay_pool`（只对英雄生效、不影响反伤/护盾结算前的数值）；其余照常立扣。
   延迟池在 `step_unit` 中每 0.25 秒从池中结算 1/4，直接扣血（走统一 `kill`）。
3. `Zone` 新字段：`sticky`（>0 = 命中者吃 `sticky_t`）、`blind`（秒，刷新敌方英雄
   `blind_t`）、`dot_dps`、`src`、`dot_t`。
4. `step_zones`：敌方单位吃原有 slow；`sticky > 0` 时改用 `sticky_t`；
   `blind > 0` 且敌方英雄时刷新 `blind_t`；`dot_dps > 0` 每 0.5 秒结算一次伤害。
5. `step_hero_ai` 顶部：`blind_t > 0` → 原地迷茫（左右小幅摆头，不索敌、不施法、不普攻，
   普攻在 `step_hero` 的 fear 返回处同样拦截）。
6. 速度计算 3 处（玩家/英雄 AI/小兵）加 `sticky_t` 分支（速度 0.32），默认无影响。
7. `step_swarms` 增加 `mode == "wave"` 分支：命中即击退 + 减速（无中毒）；蜂群逻辑不变。
8. `cast` 新增：
   - `delay`：设置 `delay_t/delay_ratio`，飘字"慢半拍！"；
   - `field`：`make_zone` 写入 sticky/blind/dot；
   - `wave`：向面向方向生成一个推进浪墙（复用 swarms 数组，`mode="wave"`）。
   - `SELF_SKILL_KINDS` 加 `delay`、`field`、`wave`。
9. `step_hero_skills`：`delay` 归入支援类（血少+近敌时放）；`field` 在敌群≥1 或近敌时放。
10. 单机零影响担保：所有新分支都以新字段默认值 0 / 新 kind 未使用为门。

## 表现层改动

- `block_models.gd`：5 个 `_hero_boxes` 分支（物种特征 + 装饰）+ 5 套 `_gear_boxes`
  武器 + `wave_wall(atlas, variant)` 浪墙网格。
- `battle_view.gd`：`HERO_DESIGN_H` 5 条；`cast_action_for` 5 个大招动作；
  `_spawn_signature` 15 个新签名；`_sync_swarms` 按 `mode` 选蜂群/浪墙网格。
- `pixel_icons.gd`：5 个大招图标；`hero_portraits.gd`：5 个半身特征 + 围巾配色。
- 音频：合成 5 条大招台词占位 wav + 5 条普攻音效 wav，manifest 追加 5 条
  （voice 标 `synth_placeholder`，`dur` 按实际合成时长；后续可整条替换为 mmx 语音）。

## 性能影响

- 新签名单次爆发 ≤ 10 个网格，全部走既有 FX 池与共享材质；无新增常驻节点。
- 浪墙与蜂群共用 `swarms` 数组与懒建节点，单浪 1 个整队网格。
- `field` 领域复用 `zones` 圆盘渲染；`blind/delay` 仅计数字段，零渲染成本。

## 测试与验收

- `sim_headless`：all_ids 40；`HEROES_OK` 文案 40；新增 5 英雄机制断言：
  浪墙推进并推退敌人、慢半拍延迟入池+延迟结算、黏滞域强减速、墨云致盲 AI 停手、
  蛛网定身 ≥1 秒、羽刃穿透、神鹰身后落点。
- `flow_headless`：英雄数 40、滚动到第 40 张、动作映射、视觉身高档位、头像/图标、
  台词 40 条（21 女 / 19 男）、音频字典 40。
- 全部既有门禁 `SIM_OK`/`RULE_OK`/`FLOW_OK`/`RIVER_OK` 保持绿。
- 模拟器安装 APK 截图核对首页新卡与实战技能特效。
- 版本：`project.godot` 4.71.0；`versionCode 125`；CHANGELOG/README 同步。
