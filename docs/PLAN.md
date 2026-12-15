# Pal-Craft 开发计划（总纲）

本项目遵循**「设计总纲与专项规范定稿 → 18 核心原型与演示同步 → 分阶段游戏实现」**的推进顺序。
- 玩法总纲：[实施蓝图](BLUEPRINT.md) · 专项详细设计目录：[docs/design/](design/README.md) · 阶段工程与验收拆解：[分阶段实施细则](design/roadmap-phases.md)
- 交互原型：[ASCII 原型索引](ui-ascii/README.md)（18 视图） · 代码边界：[架构](ARCHITECTURE.md) · 已发布版本：[发布信息](RELEASE.md)

## 模块推进总表

| 模块 | 优先级 | 蓝图与专项明细 | ASCII 原型 | HTML 演示 | 游戏实现 |
|---|---|---|---|---|---|
| 捕捉、四类情境球、异色偶遇与专属球绑定 | P0 | [§02](BLUEPRINT.md#s2) · [物种明细](design/species-and-evolution.md) | [A01](ui-ascii/01-field.md#a01) [A02](ui-ascii/01-field.md#a02) | 已同步（审计清零） | 待按新版扩展 |
| Lv.1～20 成长、四大生物进化与无粮耗税训练 | P0 | [§03–04](BLUEPRINT.md#s3) · [物种明细](design/species-and-evolution.md) | [C02](ui-ascii/03-companions.md#c02) | 已同步（基础版） | 待实现 |
| 12 性格、58 条机制词条与 20 组隐藏组合 | P0 | [§05](BLUEPRINT.md#s5) · [词条招式](design/traits-and-moves.md) | [C01](ui-ascii/03-companions.md#c01) [F02](ui-ascii/06-reports.md#f02) | 已同步（审计清零） | 待重构词条池 |
| 42 个双槽配招、TM 卷轴与宝石变异催化 | P0 | [§06](BLUEPRINT.md#s6) · [词条招式](design/traits-and-moves.md) | [C03](ui-ascii/03-companions.md#c03) | 已同步（审计清零） | 待实现 |
| 装备、主动超频铭印与双层维护模型 | P0 | [§07,15–16](BLUEPRINT.md#s7) · [营地经济](design/camp-and-events.md) | [C01](ui-ascii/03-companions.md#c01) [E01](ui-ascii/05-facilities.md#e01) | 已同步（审计清零） | 待按双层规则重构 |
| 第 1 天随身拾荒、分步派工、原版仓储与离屏结算 | P0 | [§08,14](BLUEPRINT.md#s8) · [派工物流](design/work-and-logistics.md) | [D01](ui-ascii/04-logistics.md#d01) [D02](ui-ascii/04-logistics.md#d02) | 已同步（审计清零） | 已有基础，待对齐 |
| 3 宠战阵、六大生态克制、主宠协奏与 V 键轮盘 | P0 | [§09–10](BLUEPRINT.md#s9) · [词条招式](design/traits-and-moves.md) | [A03](ui-ascii/01-field.md#a03) [E03](ui-ascii/05-facilities.md#e03) | 已同步（审计清零） | 待实现 |
| 信赖互动、免打扰与老伙伴/共享名师带徒 | P1 | [§11–12](BLUEPRINT.md#s11) · [信赖联机](design/bond-breeding-and-multiplayer.md) | [A02](ui-ascii/01-field.md#a02) [C04](ui-ascii/03-companions.md#c04) | 已同步（审计清零） | 已有基础，待扩展 |
| 地面相性连线、6 核心+6 扩展街区与专精 | P0 | [§13](BLUEPRINT.md#s13) · [营地经济](design/camp-and-events.md) | [B02](ui-ascii/02-camp.md#b02) [B03](ui-ascii/02-camp.md#b03) | 已同步（审计清零） | 待实现 |
| 大世界冒泡、五级名声、周评与换季庆典 | P0 | [§20](BLUEPRINT.md#s20) · [营地经济](design/camp-and-events.md) | [A03](ui-ascii/01-field.md#a03) [B01](ui-ascii/02-camp.md#b01) [F02](ui-ascii/06-reports.md#f02) | 已同步（审计清零） | 待实现 |
| 经营项目、每周商队贡箱、竞赛日与慕名来访 | P0 | [§21](BLUEPRINT.md#s21) · [营地经济](design/camp-and-events.md) | [F01](ui-ascii/06-reports.md#f01) | 已同步（基础版） | 待实现 |
| 换季可撑天数预测、生产预设与专业作业线 | P1 | [§14](BLUEPRINT.md#s14) · [派工物流](design/work-and-logistics.md) | [D03](ui-ascii/04-logistics.md#d03) | 已同步（审计清零） | 待实现 |
| 繁育异色传承、蛋招式与双人联姻 | P1 | [§17](BLUEPRINT.md#s17) · [信赖联机](design/bond-breeding-and-multiplayer.md) | [E02](ui-ascii/05-facilities.md#e02) | 已同步（审计清零） | 已有基础，待扩展 |
| 四季核心、远古再生矿脉与地脉精华 | P1 | [§19](BLUEPRINT.md#s19) · [营地经济](design/camp-and-events.md) | [E03](ui-ascii/05-facilities.md#e03) | 已同步（审计清零） | 已有基础，待扩展 |
| 宠物多骨骼、全动作演出、纸娃娃与手绘建筑 | P0 | [§24](BLUEPRINT.md#s24) · [视觉与 UI](design/visual-and-ui.md) | — | — | 待按视觉规范重构 |
| 游戏内手账宠物 UI、建筑轻浮窗与监工台卷轴 | P0 | [§22,24](BLUEPRINT.md#s22) · [视觉与 UI](design/visual-and-ui.md#v6) | [ASCII 索引](ui-ascii/README.md) | 已同步（18/18） | 待按视觉规范重构 |

## 六阶段总览（详细拆解与 T01～T11 验收用例见[分阶段实施细则](design/roadmap-phases.md)）

| 阶段 | 状态 | 核心里程碑 |
|---|---|---|
| 阶段 1 · 设计总纲、专项规范与 18 核心原型 | 已完成 | `BLUEPRINT.md`、`docs/design/` 七份全量专项明细与 `docs/ui-ascii/` 18 核心视图全部定稿对齐。 |
| 阶段 2 · HTML 离线交互演示同步 | 已完成 | `mock/` 18 核心视图同步并通过只读对抗审计全部 P0/P1 修复与 Chrome Playwright 回归。 |
| 阶段 3 · 四宠垂直切片（0.8） | 待启动 | 猪人/皮弗娄牛/猎犬/蜜蜂打通多骨骼+纸娃娃+手账/轻浮窗 UI、Lv.1～20 进化、配招催化、黄金林场、每周商队贡箱、3 宠战阵与离屏摘要结算闭环（详见 T01～T11）。 |
| 阶段 4 · 生态与经营深度扩展（0.9） | 待启动 | 6 大核心街区全动画、7 大专精、带徒/共享名师、四季经营项目与完整 70 天循环调优。 |
| 阶段 5 · 全图鉴 23 物种与远古内容（0.10） | 待启动 | 全 23 物种骨骼与 42 招式、烹饪/钓鱼/农田/分拣、扩展街区（7～12 组）与远古再生矿脉。 |
| 阶段 6 · 正式版联机压测与发布（1.0） | 待启动 | 双客户端真实联机、洞穴跨分片迁移、中英双语定稿与工坊授权发布。 |
