# SPEC — 美术代码 review 与优化方案（Godot 主线）

> 状态：**批次一已实施**（4.51.0，2026-12-04）——A0/A1/A3(单例)/A6/A7/A8、B2/B4/B5/B6、C1/C2 完成；其余项标注为后续/不做
> 日期：2026-12-04
> 基线：4.50.0 / versionCode 96 / 分支 `main` / 工作区干净（HEAD `d113a4c feat: 技能视觉签名多样化（4.50.0）`）
> 版本目标：建议 **4.51.0**（美术代码优化，次版本 +1；最终由用户拍板）；versionCode 由 `tools/godot-build.ps1` 传参
> 范围：`godot/scripts/art/*`、`godot/shaders/*`、`godot/scripts/view/battle_view.gd`、`godot/scripts/ui/{hud,home,hero_preview_stage}.gd`、`godot/scripts/main.gd`、`godot/assets/{fonts,icons}`、`godot/tests/{mesh_stats,icon_sheet,make_icon}.gd`
> 性质：只读 review + 优化方案；**所有条目未勾选**；不改玩法数值 / 规则 / 音频；不引入任何第三方素材或插件
> 纪律：完成一条勾一条；中断后从未勾项继续；SPEC 与代码一起提交；行号以 4.50.0 工作树为准，执行前用 `grep` 复核

---

## 0. 结论速览

**做得好的（不要动）**

- 美术全部运行时程序化生成，零导入贴图/模型，包体小、无导入兼容问题；颜色走「图集 + 每模型 1×64 调色板」而非顶点色，规避了 Android GLES/ANGLE 的 G/B 通道互换（`voxel_model.gd:4-8`）。
- 体素网格已整盒剔除 + 顶点索引化（4.45，-33% 顶点、视觉零变化）；静态场景（路缘/山丘/灌木/石/草/花）已用 MultiMesh + 单材质；移动端固定调优已落地（4.43）。
- FX 已有池化与软上限 360、材质按实例复制修掉串扰（4.35）；技能已有 49 个专属签名形状（4.50）。

**主要问题（按影响排序）**

1. **美术资产零跨局复用 + 构建期 O(N²×6) 遮挡判定**：每局重建图集、图标、全部网格与调色板纹理；`mesh_stats.gd` 不计时，4.45 SPEC 声称「单模型毫秒级」但无实测。
2. **首页每帧全量重绘**（30 张卡约 600 次即时 `draw_*`/帧）、**HUD 像素数字每字 60–114 个矩形**、**HUD Label 每帧重设主题色与位置**、**FX 满池每帧 360 次材质写**——都是「白给」的每帧开销。
3. **16×16 英雄头像只有 15 位有专属造型**，结算页与玩家头像其余 15 位走通用兜底，与首页 32×32 全覆盖不一致——这是当前最明显的视觉缺口。
4. **颜色无单一来源**（跨文件 15 组重复、模型库内 168 处 `Color("hex")`、3 个死常量），2D 头像围巾色表逐条复刻 3D 模型配色，改一边另一边不会跟着变。
5. **规格与代码漂移**：`SPEC-art-style.md` 的面明暗/天空/树冠/巨兽颜色与代码不一致却已勾「已完成」；4.45 SPEC 验收未回填。

---

## 1. 已完成，不要重复建议

| 版本 | 已做内容 | 证据 |
|---|---|---|
| 4.28.0 | 技能特效 2.0（起手光/拖尾/残影/整屏闪） | `specs/SPEC-vfx2-hok-benchmark.md` |
| 4.35.0 | FX 材质按实例复制、FX 池化 + 上限 360、飘字限 40、批次溢出警告、previews 重生成、武器可读性、名牌消解 | `specs/SPEC-review-r3.md`（全勾） |
| 4.43.0 | 移动端：3D 缩放 0.9、阴影单 split/2048/仅躯干投影、菜单 30 帧、增益特效懒创建、`--perf` 与 `measure.sh`；**决策：不做多档画质；glow 与雾保留；FX_MAX 保持 360** | `specs/SPEC-mobile-performance-thermal.md` |
| 4.45.0 | 体素整盒剔除 + `SurfaceTool.index()` 顶点索引化 | `specs/SPEC-voxel-face-culling.md`、提交 `168c678` |
| 4.47.0 | 大树替换为低矮灌木 | 提交 `fc6e9fe` |
| 4.50.0 | 技能视觉签名（49 个形状） | `specs/SPEC-skill-visual-signatures-4.50.md` |
| — | 高模样张（灰灰）：**已关闭**，用户评估「没啥实际提升」，已回滚 | `specs/SPEC-hero-hd-wolf-pilot.md` |
| — | 画风升级（奶油石 + 阵营色 + 粉彩环境） | `specs/SPEC-art-style.md` |

---

## 2. 发现清单

> 「来源」列：`实测` = 本次直接读文件/检索确认；`子代理` = 代码勘察子代理统计，执行前需复核。

### 2.1 性能：构建期与首屏

| ID | 级别 | 现象 | 证据 | 来源 |
|---|---|---|---|---|
| F-01 | P1 | 遮挡判定 O(N²×6)：`_box_hidden` 每盒 6 面各扫全部盒子 | `voxel_model.gd:145,176-182,185-238` | 实测 |
| F-02 | P1 | 整局美术资产零跨局复用：`model_cache` / `mesh_mats` 是 view 实例成员，每局 `_clear_scene()` 后重建图集（256×256、65536 次 `set_pixel`）、24 个图标、全部网格与约 105 张调色板纹理 | `battle_view.gd:96-100,132-136,149-155`；`main.gd` `_clear_scene` / `_start_match` | 实测 + 子代理 |
| F-03 | P1 | 图标/头像合成按「每像素 × 全部 op」遍历，再 `set_pixel`；缓存是实例级，`PixelIcons` 被实例化 2 次、`PixelAtlas` 2 次 | `pixel_icons.gd:26,947`；`hero_portraits.gd:10,669`；`battle_view.gd:96-97`；`home.gd:109-110`；`hero_preview_stage.gd:25` | 实测 + 子代理 |
| F-04 | P1 | 首页详情未打开时每帧 `queue_redraw()`；30 张卡每卡约 20 次即时 `draw_*`，背景也每帧重画；无 MultiMesh、无脏标记 | `home.gd:340-347,384-437` | 实测 + 子代理 |
| F-05 | P2 | 详情 3D 展示台无条件创建（512×512、`MSAA_4X`、独立图集）；换英雄时 `queue_free` 全部旧节点并重建 7 网格 + 7 调色板 + 7 材质，无缓存 | `home.gd:286`；`hero_preview_stage.gd:20-26,121-153,156-162` | 实测 |
| F-06 | P2 | 字体 import `preload=[]`，工程 `use_oversampling=true`，约 14 种字号 + 动态文本；Godot 官方说明首次显示某字形仍会卡顿 | `TapArenaCJK.ttf.import:22,28,33`；`project.godot:27` | 实测 |

### 2.2 性能：每帧

| ID | 级别 | 现象 | 证据 | 来源 |
|---|---|---|---|---|
| F-07 | P1 | FX 每个节点 `mat.duplicate()`，`_step_fx` 每帧逐个写 `albedo_color.a`（满池 360 次材质写） | `battle_view.gd:40,1724,3598` | 实测 |
| F-08 | P1 | HUD 像素数字：5×7 字模每字 10–19 亮点 ×（5 偏移描边 + 1 填充）= 60–114 矩形/字；结算页约 5.1k 矩形；批次上限 8192，超容静默丢弃 | `hud.gd:322,472-477`；`pixel_icons.gd:1010,1023,1037` | 实测 + 子代理 |
| F-09 | P1 | HUD 约 63 个固定 Label + 动态名牌，每帧重设 `font_color` 主题色并写 rect；只有文本有守卫 | `hud.gd:557,562,668,700,708,722,738,741,784,801,808,853,877-893` | 实测 |
| F-10 | P2 | 道路每段新建 `PlaneMesh` + `StandardMaterial3D`（`_tile_material` 无 key 缓存） | `battle_view.gd:111,252,265` | 实测 |
| F-11 | P2 | 建筑遮挡：每座建筑每帧 `render_pos` + 2 次材质/参数写入，即使未触发挖空（5v5 18 座） | `battle_view.gd:905,947,953` | 实测 + 子代理 |
| F-12 | P2 | `taunt_wave` / `wave_tide` 循环内 `TorusMesh.new()` 绕过网格缓存；碎块每块新建节点 + `BoxMesh` 并 `queue_free()`，不入池 | `battle_view.gd:2844,2923,3532` | 实测 |
| F-13 | P2 | 主着色器 `cull_disabled`：闭合盒子的背面全部参与光栅化 | `shaders/voxel.gdshader:2` | 实测 |
| F-14 | P2 | `_sync_units` 对每个英雄节点做 O(n) 线性反查 | `battle_view.gd:957-963` | 实测 |

### 2.3 一致性与可维护性

| ID | 级别 | 现象 | 证据 | 来源 |
|---|---|---|---|---|
| F-15 | P1 | 颜色无单一来源：跨文件 15 组重复定义（`CREAM` 3 处、`GOLD` 4 处且 `block_models.gd:12` 的 `f2c14e` 与 HUD/首页的 `f5c542` 是不同值、`OUTLINE` 3 处、阵营色 3 处）；模型库内 168 处 `Color("hex")`，仅 11 个顶层常量；2D 头像围巾色表逐条复刻 3D 模型 | `block_models.gd:8-18`；`hero_portraits.gd:48-60`；`pixel_atlas.gd:246,286,300,303,305,315,320`；`pixel_icons.gd:8,11,16`；`hud.gd:82-91`；`home.gd:23-37` | 实测 + 子代理 |
| F-16 | P2 | 死常量：`MOSS` / `BOSS_STONE` / `BOSS_DARK` 已无引用（boss 实际用局部 `stone/dark/dark2`） | `block_models.gd:15-17`（对比 `:1287-1342`） | 实测 |
| F-17 | P2 | 英雄部件归属靠几何阈值推断，pivots 为 5 个硬编码常量；长颈鹿（118 高）复用同一套 56/26/15 阈值 | `block_models.gd:37-42,79-93` | 实测 + 子代理 |
| F-18 | P2 | `HERO_DESIGN_H` 兜底值与表内默认不一致：表内 88.0，读取时 `.get(u.hero_id, 76.0)`，漏登记会静默按 76 缩放 | `battle_view.gd:12,570` | 实测 |
| F-19 | P2 | 规格漂移：`SPEC-art-style.md:13,42` 写面明暗「顶 1.0 / 正背 0.94 / 左右 0.86 / 底 0.62」，代码实际「顶 1.0 / 正背 0.97 / 左右 0.93 / 底 0.80」；天空色、树冠 tint、巨兽石甲同样不一致，却已勾「已完成」 | `voxel_model.gd:70-80`；`battle_view.gd:174-175,408` | 实测 + 子代理 |
| F-20 | P2 | 4.45 SPEC 验收复选框全部未勾但代码已提交；`mesh_stats.gd` 只提示「剔除率 >90% 需人工复核」，无自动门禁 | `specs/SPEC-voxel-face-culling.md`；`godot/tests/mesh_stats.gd` | 实测 |
| F-21 | P3 | `godot/build/` 下 3 张 PNG 带 `.import`，会被 Godot 导入（不进包，但增加导入缓存与噪声） | `godot/build/*.png.import`；`export_presets.cfg` `exclude_filter` | 实测 |

### 2.4 视觉质量缺口

| ID | 级别 | 现象 | 证据 | 来源 |
|---|---|---|---|---|
| F-22 | **P1** | 16×16 英雄头像只有 15 位有专属造型（tiger/fox/rabbit/bear/frog/cat/panda/owl/axolotl/deer/turtle/hedgehog/redpanda/wolf/crane），其余 15 位走通用兜底；结算页每位英雄头像与玩家头像都用它，而首页用 32×32 全覆盖 → 首页与 HUD/结算页不一致 | `pixel_icons.gd:43-287`；`hud.gd:978,1582`；`home.gd:407`；`hero_portraits.gd:13-24` | 实测 + 子代理 |
| F-23 | P2 | 图标预览工具覆盖不全：只画 17 个图标 + 6 个英雄头像，未覆盖 24 技能图标、30 大招图标、30 英雄；无模型全景/武器审计可重跑脚本 | `godot/tests/icon_sheet.gd:9-13,20-27,39,49` | 实测 |

---

## 3. 优化方案

### A. 性能（不改玩法与视觉）

- [x] **A0 基线测量（先做，不改玩法）**（已完成：48 模型全量构建 **130.4ms**、单英雄 2.6–3.7ms、kept=10794/culled=246/verts=43164）
  - 方案：① 跑 `godot --headless --path godot --script res://tests/mesh_stats.gd` 记录现状；② 给 `mesh_stats.gd` 增加每模型构建耗时与「模拟 5v5 全量构建」总耗时（唯一新增测试代码）；③ 桌面 `--perf` + S25 `tools/perf/measure.sh` 记录 FPS / p95 / draws / prims / fx 基线。
  - 验收：基线表写回本 SPEC 附录（faces / verts / 剔除率 / 构建 ms / 整局构建 ms）；据此回填 4.45 SPEC 的验收项（F-20）。
  - 验证：无头脚本输出 + `--perf` 日志 + 真机测量脚本三件套。
  - 回滚：删除新增计时输出即可。

- [x] **A1 模型与材质跨局共享**（model_cache/mesh_mats/fade_mats 改 static；预构建分帧未做）
  - 方案：把 `model_cache` / `mesh_mats` 提升为进程级共享（`static var` 或 `main.gd` 持有 `ArtLibrary`），key 不变并把 `minion_<team>` 的 radius 纳入 key 或固定 radius；`hero_preview_stage` 复用同一缓存；进战斗前在首页空闲帧预构建本局 6/10 位英雄的 7 部件网格。
  - 验收：二次进战斗构建耗时趋近 0；首次进战斗 `--perf` p95 不劣化；`FLOW_OK` 身高守卫通过；缓存有上限（只留本局英雄 + 通用模型），内存不持续增长。
  - 验证：桌面 `--perf` A/B；`mesh_stats` 计时；Android 模拟器连续进战斗 3 次。
  - 回滚：恢复实例级缓存。

- [ ] **A2 遮挡判定去 O(N²)**（按 A0 数据决定**不做**：130ms 为一次性成本且已被 A1 跨局缓存吸收）
  - 方案：`_face_covered` 先按包围盒体积/网格分桶预筛候选遮挡盒，判定语义保持不变（严格越过 + 完整覆盖 + 排除 `rot` 盒子）。
  - 验收：`mesh_stats` 的 `faces_total` / `faces_culled` 与基线**完全一致**；构建耗时下降 ≥50%；`--write-movie` 前后像素 diff ≈ 0。
  - 回滚：保留旧实现，用参数切换。

- [x] **A3 单例化**（PixelAtlas/PixelIcons/HeroPortraits 进程级共享；`_compose` 批处理优化未做，后续）
  - 方案：`PixelAtlas` / `PixelIcons` / `HeroPortraits` 改进程级单例或由 `main.gd` 注入；`_compose` 改为按 op 顺序把颜色写入 `PackedByteArray`（每 op 只遍历自身 mask），最后 `Image.create_from_data` 一次建图，描边在缓冲上做；可选：把图集与图标用工具脚本预烘焙为项目自制 PNG（`assets/art/`）并加哈希校验。
  - 验收：生成结果与现状**逐像素一致**（工具对比 PNG diff = 0）；内存中只有一份图集；首页首帧与首次打开详情无卡顿。
  - 回滚：保留旧 `_compose` 作对照。

- [ ] **A4 首页静态层缓存**（后续批次：首页动画需每帧重绘，静态层缓存工程较大）
  - 方案：天空/太阳/云/草块/卡片底板只在变化时重绘（脏标记或缓存到纹理/独立 `Control`），每帧只画动画元素；卡片改 `TextureRect`/Control 走引擎合批。
  - 验收：首页非详情状态每帧 `draw_*` 次数下降 ≥80%；视觉零变化；滚动/点击/详情切换正常。
  - 回滚：恢复每帧 `queue_redraw()`。

- [ ] **A5 HUD 像素数字改位图字模**（后续批次：需像素级对齐验证）
  - 方案：把 5×7 字模（含描边）烘焙成小图集纹理，`_digit` 改 `draw_texture_rect_region`（每位 1–2 个矩形）；MultiMesh 保留给血条/小地图/技能圆钮。
  - 验收：数字外观像素级一致；结算页矩形数从约 5.1k 降到 <200；8192 上限不再被数字占用。
  - 回滚：保留旧路径，参数切换。

- [x] **A6 HUD Label 差异写入**（18 处主题色 + `_place` 位置/尺寸守卫）：`_place` 与 `add_theme_color_override` 只在值变化时写。验收：`--perf` CPU 侧下降、文字/颜色不变。

- [x] **A7 小项合并**（tile 材质按 key 缓存、taunt/wave/roar 的 Torus 走 `_fx_mesh` 缓存、碎块共享 1×1 BoxMesh+scale；碎块入池未做）：`_tile_material` 按 (tile, tint, alpha) 缓存、每段路复用同一 `PlaneMesh`（节点 scale）；建筑遮挡只在 fade 状态变化时换材质、玩家不在范围内时跳过 `render_pos`；`taunt_wave` / `wave_tide` 的 `TorusMesh` 走 `fx_mesh_cache`；碎块共享 `BoxMesh` 并入节点池。验收：材质/网格对象数下降、团战无 `queue_free` 风暴、视觉零变化。

- [x] **A8 详情展示台懒创建**（首次打开详情才建 SubViewport；共享全局图集；MSAA A/B 未做）：首次打开详情时懒创建 SubViewport；复用全局图集与模型缓存；`MSAA_4X` 与阴影做 A/B（只记录数据，不擅自改观感）。验收：未打开详情时不创建 SubViewport；切换英雄不再重建网格；观感不变。

- [ ] **A9 着色器 `cull_back` A/B**（**不做**：与 4.11「实心渲染」双面定案存在冲突风险）：克隆 `voxel_cull.gdshader` 做对照（不直接改线上着色器），桌面 `--write-movie` 同参数逐帧对比 + Android 模拟器截图。验收：像素 diff ≈ 0（允许边缘 <0.1%）、无破洞、primitives 下降。回滚：换回 `voxel.gdshader`。

- [ ] **A10 FX 材质共享**（后续：需先验证 Compatibility 对 instance uniform 的支持）：评估用 `instance uniform` / 每实例参数替代 360 个 duplicate 材质；必须保留 4.35 的「同色 FX 互不串扰」。验收：同帧两个同色技能各自独立淡出；材质对象数从 ≤360 降到个位数；视觉零变化。**前置**：先验证 Compatibility 渲染器对 instance uniform 的支持，不支持则放弃。

- [ ] **A11 字体预热**（后续批次）：启动/进战斗前对常用字号与文本做一次离屏渲染预热，或在字体 import 的 `preload` 填入常用字符；`use_oversampling` 做 A/B。验收：首次出现新文本时无帧时间尖峰；文字外观不变。

### B. 一致性与可维护性

- [ ] **B1 调色板单一来源**（后续批次：6 文件引用重构面大，且存在同名不同值需先定观感基线）：新增 `scripts/art/palette.gd`，模型库/图集/头像/HUD/首页引用它；加一条测试禁止白名单外出现 `Color("hex")`。验收：改后像素 diff = 0；重复定义从 15 组降到 0。
- [x] **B2 清理死常量**（MOSS/BOSS_STONE/BOSS_DARK 已删除）：`MOSS` / `BOSS_STONE` / `BOSS_DARK` 删除或重新启用，boss 颜色收敛到常量。验收：`FLOW_OK` + 截图一致。
- [ ] **B3 部件显式归属**（后续批次）：`_b(..., part)` 全量标注或提供 `_part()` 包装；新增测试断言每位英雄 7 个部件桶都非空且在合理范围；长颈鹿等高个英雄单独阈值或显式标注。验收：25/30 位英雄桶分布与现状一致（仅归属方式变化，网格不变）。
- [x] **B4 设计身高守卫**（兜底 76→88 与表内默认一致；flow_headless 已含缺登记断言）：测试断言 `heroes.json` 每个 id 都在 `HERO_DESIGN_H` 内；兜底 `76.0` 改为 `push_error` + 断言失败。验收：新增英雄漏登记时构建期即失败。
- [x] **B5 规格同步**（SPEC-art-style 面明暗/天空色与代码对齐；4.45 验收已回填）：把 `SPEC-art-style.md` 的面明暗/天空/树冠/巨兽颜色改成与代码一致（或改代码回到 SPEC，二选一由用户定），并按 A0 实测回填 4.45 SPEC 验收项。
- [x] **B6 工具输出位置**（`godot/build/.gdignore`）：`icon_sheet` / `mesh_stats` 等输出改到工程外（如 `.adbtmp/`）或给 `godot/build/` 加 `.gdignore`。

### C. 视觉质量缺口

- [x] **C1 补齐 16×16 英雄头像**（缺失 15 位用 32×32 最近邻降采样，结算页/HUD 与首页造型一致）：优先用 32×32 头像降采样 + 描边（自动与 3D/首页一致），个别效果差的再手绘分支。验收：`icon_sheet` 全量出图人工核对；结算页 10 人头像互不相同；与首页 32×32 造型一致。
- [x] **C2 美术预览工具**（icon_sheet 全量 77 项 + hero32-sheet 30 项）：`icon_sheet.gd` 覆盖 24 技能 + 6 UI + 30 大招 + 30 英雄（16/16 与 32/32）；新增 `tests/model_gallery.gd` 输出全部模型三视图到工程外目录，供无设备时做视觉核对。
- [ ] **C3 2D/3D 配色同源**：依赖 B1，头像围巾等配色改为引用 `palette.gd`。

---

## 4. 实施顺序与门禁

1. **A0**（基线）→ 2. **A1 / A3 / A8**（资产复用，风险低收益高）→ 3. **A4 / A5 / A6 / A7**（每帧开销）→ 4. **A2 / A9 / A10 / A11**（按 A0 数据决定是否做）→ 5. **B**（一致性）→ 6. **C**（视觉缺口）。
2. 每批单独提交、单独跑门禁；任何一批失败即回滚该批，不连带回滚已通过批次。

**统一门禁**

- 无头：`SIM_OK` / `RULE_OK` / `FLOW_OK` / `RIVER_OK` 全绿，无 `SCRIPT ERROR` / `Parse Error`；`flow_headless` 身高守卫通过。
- 视觉：改动涉及 UI/相机/播报/模型时，用 `--write-movie` 同参数前后逐帧对比（像素 diff ≈ 0，边缘 <0.1%）。
- 性能：桌面 `--perf` 的 FPS / p95 / draws / prims 不劣化；Android 用 `tools/perf/measure.sh` 对照。
- 发布（用户决定时）：`powershell -ExecutionPolicy Bypass -File .\tools\godot-build.ps1 -VersionCode <新值>`，并实际核验包名 `com.sctale.taparena`、versionCode、versionName、`arm64-v8a`、证书 `CN=TapArena`；不手拼 APK、不用 debug 签名。

---

## 5. 验证命令

```powershell
# 网格统计（现状 + A0 新增计时）
godot --headless --path godot --script res://tests/mesh_stats.gd

# 图标/图集预览（输出到 res://build/ 或工程外）
godot --headless --path godot --script res://tests/icon_sheet.gd

# 无头回归
godot --headless --path godot --script res://tests/sim_headless.gd
godot --headless --path godot --script res://tests/flow_headless.gd

# 桌面性能探针 / 3D 缩放 A/B
godot --path godot -- --skip-home --mode=5v5 --auto-run --perf
godot --path godot -- --skip-home --mode=5v5 --auto-run --perf --scale3d=0.9

# 逐帧录像对比
godot --path godot --write-movie .adbtmp/art.png --fixed-fps 30 --quit-after 60 -- --skip-home --look-lane
```

---

## 6. 不做 / 边界

- 不做多档画质、不改 glow/雾、不改 `FX_MAX=360`（4.43 已定）。
- 不做全量高模（样张已否决）；不重做体素风格；不引入第三方贴图/模型/字体/插件；不引入 Unity / Blender 管线。
- 不改玩法数值、规则、AI、音频；不改 `www/`、`android/`、`build.ps1`、`开始游戏.cmd`。
- 不提交 `keystore/`、`godot/export_presets.cfg`、`godot/build/`、`.adbtmp/`、`godot/.godot/`、`reference/`、根目录 APK。
- 没有真机/模拟器数据时，不重构 `battle_sim.gd`。

---

## 7. 风险与回滚

| 风险 | 对策 |
|---|---|
| 进程级缓存导致内存增长 | 只缓存本局英雄 + 通用模型；记录缓存条目数上限 |
| 预构建把卡顿从进战斗挪到首页 | 分帧预构建（每帧 1 个英雄），并用 `--perf` 验证首页 p95 |
| `cull_back` 造成破洞 | 只在克隆着色器上 A/B；像素 diff 不为 0 即放弃 |
| instance uniform 在 Compatibility 不支持 | A10 前置验证；不支持则保留现状 |
| 位图数字与原像素不一致 | 截图 diff 对比；不一致则只用于非描边场景或放弃 |
| 32×32 降采样到 16×16 细节丢失 | 逐英雄出图核对；效果差的改为手绘分支 |
| 遮挡判定优化改变剔除结果 | 以 `faces_total` / `faces_culled` 完全一致为硬门槛 |

---

## 8. 待用户确认

1. 版本号：4.51.0（次版本）还是 4.50.1（修订号）？
2. A9（`cull_back`）与 A10（FX 共享材质）属于可能改变渲染细节的实验，是否允许做 A/B？
3. 16×16 头像：统一用 32×32 降采样，还是为缺失的 15 位手绘专属分支？
4. 是否需要 `tests/model_gallery.gd`（模型三视图预览）作为长期美术核对工具？

---

## 附录：证据行号索引（4.50.0 工作树）

| 文件 | 关键位置 |
|---|---|
| `scripts/art/voxel_model.gd` | `PALETTE_SIZE` 10；`_material` 29-39；`mesh()` 42-56；`_shade_for` 70-80；`_add_box` 127-173；`_box_hidden` 176-182；`_face_covered` 185-238 |
| `scripts/art/pixel_atlas.gd` | `ORDER` 12-19；`_init` 27-33；`tile_texture` 49-57；`_grain` 78-87；`_paint` 109+ |
| `scripts/art/pixel_icons.gd` | `S` 7；`_cache` 26；`tex()` 33-40；`hero_portrait` 43-287；`_build_common` 294；`ult_icon` 554；`_plot` 856；`_rect_mask` 862；`_disc_mask` 870；`_compose` 947；`DIGIT_W` 1010；`number_pixels` 1023；`number_rects` 1037 |
| `scripts/art/hero_portraits.gd` | `S` 7；`_cache` 10；`portrait` 13-24；`_bust` 27+；围巾色表 48-60；`_bg` 661；`_compose` 669；`_rect` 717；`_disc` 725；`_poly` 736 |
| `scripts/art/block_models.gd` | 常量 8-18；pivots 37-42；`hero` 45；`hero_parts` 50-76；`_part_of` 79-93；`_hero_boxes` 96+；`_w` 584；`_wrap` 595；`_gear_boxes` 600；`_humanoid_base` 1003；`jungle_monster` 1028；`river_boss` 1068；`support_minion` 1166；`minion` 1226；`boss` 1276；`tower` 1349；`base_pedestal` 1404；`base_crystal` 1444；`tower_ruins` 1482；`base_ruins` 1517；`tree` 1544；`bush` 1556；`rock` 1587；`mushroom` 1597；`sign` 1605；`potion` 1614；`cloud` 1628；`grass_tuft` 1638；`flower` 1650 |
| `scripts/view/battle_view.gd` | `HERO_DESIGN_H` 12；`FX_MAX` 40；`mobile_tuned` 58/89/92；`_tile_material` 111；`_model` 132；`_mesh_material` 149；阴影分支 212；`_build_lane_roads` 252（`PlaneMesh.new()` 265）；设计身高读取 570；躯干投影 655；`_sync_units` 905（英雄反查 957-963、遮挡 947/953）；`mat.duplicate()` 1724；`TorusMesh.new()` 2844/2902/2923；`_spawn_signature` 2536；`_spawn_debris` 3532；`_step_fx` 3577（alpha 写 3598） |
| `scripts/ui/hud.gd` | `rect_mm.instance_count` 322；描边偏移 473；`_set_label` 557；`_place` 562；重绘门 619；主题色 668/700/708/722/738/741/784/801/808/853/877-893；玩家头像 978；结算头像 1582 |
| `scripts/ui/home.gd` | 展示台创建 286；每帧 `queue_redraw()` 347；`_draw_grid` 384；32×32 头像 407；技能图标 867-868 |
| `scripts/ui/hero_preview_stage.gd` | 512² 20；`own_world_3d` 21；`MSAA_4X` 23；`UPDATE_DISABLED` 24；`PixelAtlas.new()` 25；`set_hero` 121-153；`_mesh_instance` 156-162；`set_active` 165-167 |
| `scripts/main.gd` | 首页 30 帧 53/102；Android 0.9 缩放 57；`--perf` 76；`--scale3d=` 78-79；战斗 60 帧 146；结算 30 帧 428-429 |
| `shaders/voxel.gdshader` | `cull_disabled` 2 |
| `shaders/voxel_fade.gdshader` | Bayer `discard` 25-37 |
| `assets/fonts/TapArenaCJK.ttf.import` | `allow_system_fallback` 22；`oversampling` 28；`preload` 33 |
| `project.godot` | `use_oversampling` 27；`default_texture_filter=0` 37 |
| `tests/mesh_stats.gd` / `icon_sheet.gd` / `make_icon.gd` | 网格统计 / 图标预览（覆盖不全）/ 应用图标生成 |
