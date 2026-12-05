# SPEC-bee-4.54：蜂鸟英雄替换为蜜蜂

状态：实施中（4.54.0 / versionCode 108）

## 用户反馈

蜂鸟的技能是蜜蜂系（蜂群突袭 / 尾针飞刺 / 万蜂风暴），物种和技能对不上；
索性把英雄从蜂鸟换成蜜蜂，注意蜜蜂特征。

## 结论

- 英雄 id `hummingbird` → `bee`；名字「蜂蜂」保留（本来就是蜜蜂名），
  title 改「花间小蜜蜂」，blurb 保留（技能本来就是蜂群主题）。
- 台词「蜂群听令，嗡嗡上！」、大招图标（蜂巢+蜂点）本来就是蜜蜂内容，资源沿用，
  只改键名与文件名。
- 配色改蜜蜂色：皮肤金黄、条纹深褐、绒毛浅黄白、点缀琥珀橙。

## WP1 蜜蜂体素模型（block_models.gd，替换蜂鸟分支）

- 黄黑条纹躯干：两道深褐环带（y31–36、y40–45）裹住躯干，比躯干大 1 圈。
- 脖子蓬松绒毛领（浅黄白大环）+ 前胸绒毛片 + 背部绒毛。
- 大复眼：每侧 9×10 深褐大眼块压住基础人形眼，白色高光两颗（复眼感）。
- 两根触角：细杆 + 圆头端球（到 y≈86.5）。
- 两对透明薄翅（浅黄白，显式 arm 归属，上扬 V 形，随挥臂振翅）。
- 尾针：臀部后方三段锥形深色尾刺 + 金属针尖（显式 tail，走路摆动像亮刺）。
- 身高：模型顶 86.5 < 设计身高 88（HERO_DESIGN_H 键同步改 bee）。

## WP2 资源与数据改名（11 处引用全部对齐）

- `data/heroes.json`：id / title / 四色（fur #F2C14E、dark #3A2A18、cream #FFF3D6、accent #E8802E）。
- `hero_portraits.gd`：bee 32×32 头像（大复眼 + 触角 + 黄黑条纹服 + 白翅）+ scarf 色表。
- `pixel_icons.gd`：大招图标 key → bee（蜂巢图案本身保留）。
- `sfx.gd`：HERO_AUDIO → 中低频 square 嗡嗡（cast0 260 / cast1 560 / hit 220/95 / noise 0.45）。
- `battle_view.gd`：HERO_DESIGN_H、cast_action_for 键 → bee。
- `tests/sim_headless.gd`：ids 列表 → bee。
- `tools/audio/gen_atk_sfx.py`：配方键 → bee（stab 短刺音，dur 0.12）。
- `tools/audio/gen_ult_voice.py` LINES + 两份 `manifest.json` 的 hero 字段 → bee。
- wav 重命名 `ult_hummingbird.wav` → `ult_bee.wav`（assets 与 tools 两份），重跑 `--import`。

## WP3 验证

- `FLOW_OK`（35 人台词/音效检查动态按数据走）/ `SIM_OK` 全绿。
- 详情页特写核对蜜蜂造型（`--sel=30 --detail` 录帧）。
- 构建 4.54.0 / code 108 → 核验 → 模拟器覆盖安装 → 提交 → Release → 工坊同步。

## 验收

- [x] 详情页一眼认出蜜蜂：黄黑条纹、大复眼、触角、薄翅、尾针（特写录帧确认）。
- [x] 台词/大招图标/音效随 id 改名全部可用，无缺失告警（FLOW audio=35）。
- [x] FLOW_OK / SIM_OK 全绿；APK 4.54.0 模拟器 0 脚本错误；蜂群推进（初次伤害/毒 0.5s 一跳/超程消散）由 sim 断言与实战录帧双重确认。
