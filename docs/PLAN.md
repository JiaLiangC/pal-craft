# Pal-Craft 开发计划（总纲）

本项目遵循**「纯正饥荒极简设计定稿 → 10 大核心原型与宝可梦/开罗风演示同步 → 分阶段游戏实现」**的推进顺序。
- 玩法总纲：[实施蓝图](BLUEPRINT.md) · 专项明细目录：[docs/design/](design/README.md) · 阶段验收拆解：[分阶段实施细则](design/roadmap-phases.md)
- 交互原型：[ASCII 原型索引](ui-ascii/README.md)（10 核心视图） · 代码边界：[架构](ARCHITECTURE.md) · 已发布版本：[发布信息](RELEASE.md)

## 当前集成验收

`w4-integrate` 已将 W1/W2/W3 接入 0.8.0 的共享入口，统一 v4 个体、Boss 进度、配方、十屏快照和 RPC，移除历史存档迁移与已废弃组件。94 项源素材已打包为 206 项派生资源，含 27 物种、6 类球、14 件装备和 16 张 Boss 卡。

`w4-fix` 已修复审计确认的全部 19 项 P0/P1/P2 缺陷，并增加 26 项回归用例：原版 `inventory.itemslots` / 手持 / 溢出背包边界、换阵总数上限、玩家跨分片进度、分支选择、暗影猴捕捉、可打开的拾荒驮包、复活与师徒 UI/RPC、模式互斥、裂隙防护、建筑门锁、安全球配方、访客与技能书、温泉名单、收藏存取及外观。六类球已重打包并核对 `idle` / `filled` 动画。

当前资源预检和完整打包均通过；`sh tools/check.sh` 已通过 Lua 5.1、全仓 `luac -p` 及 108 项测试、2,366 条断言，0 失败。测试覆盖 T01～T12 与 19 项审计缺陷的逻辑和边界，不启动游戏、不读取图片到上下文。下面的「源码集成」不代表对应游戏阶段已实机验收，原生动作、视觉挂点、双客户端、洞穴和长期平衡继续留待 Phase 4 游戏验证。HTML 演示进度独立记录。

## 模块推进总表

| 模块 | 优先级 | 蓝图与专项明细 | ASCII 原型 | HTML 演示 | 游戏实现 |
|---|---|---|---|---|---|
| 捕捉、4 常规球 + 2 裂隙阵营球、异色偶遇与九格球袋 | P0 | [§02](BLUEPRINT.md#s2) · [物种明细](design/species-and-evolution.md) | [A01](ui-ascii/01-field.md#a01) [A02](ui-ascii/01-field.md#a02) | 待同步终版 | 源码已集成，待实机验收 |
| 27 物种（同白值预算）、Lv.1～20 进化、老宠裂隙升华与不变之石 | P0 | [§03–04](BLUEPRINT.md#s3) · [物种明细](design/species-and-evolution.md) | [C01](ui-ascii/03-companions.md#c01) | 待同步终版 | 源码已集成，待实机验收 |
| 12 纯气质性格与 20 个宝可梦式特性 | P0 | [§05](BLUEPRINT.md#s5) · [特性技能](design/traits-and-moves.md) | [C01](ui-ascii/03-companions.md#c01) [F01](ui-ascii/06-reports.md#f01) | 待同步终版 | 源码已集成，待实机验收 |
| 38 个直观技能（最多带 3 个）与四阶 Boss 技能书 | P0 | [§06](BLUEPRINT.md#s6) · [特性技能](design/traits-and-moves.md) | [C01](ui-ascii/03-companions.md#c01) | 待同步终版 | 源码已集成，待实机验收 |
| 1 格携带装备（四阶进度锁）与省心吃睡（零维护税） | P0 | [§07,15–16](BLUEPRINT.md#s7) · [物种明细](design/species-and-evolution.md#5-1-格携带装备四阶进度锁与随身驮包) | [C01](ui-ascii/03-companions.md#c01) [D02](ui-ascii/04-logistics.md#d02) | 待同步终版 | 源码已集成，待实机验收 |
| 第 1 天跟着拾荒、极简派工、原版仓库与离屏（`EntitySleep`）结算 | P0 | [§08,14](BLUEPRINT.md#s8) · [派工物流](design/work-and-logistics.md) | [D01](ui-ascii/04-logistics.md#d01) [D02](ui-ascii/04-logistics.md#d02) | 待同步终版 | 源码已集成，待实机验收 |
| 3 宠铁三角（`1/1/2/3/3`）、6 属性 + 暗影/月亮阵营与 V 键轮盘 | P0 | [§09–10](BLUEPRINT.md#s9) · [特性技能](design/traits-and-moves.md) | [A03](ui-ascii/01-field.md#a03) [E02](ui-ascii/05-facilities.md#e02) | 待同步终版 | 源码已集成，待实机验收 |
| 亲密互动、免打扰、12 组经典搭档与 Lv.20 共享师傅带徒 | P1 | [§11–12](BLUEPRINT.md#s11) · [亲密联机](design/bond-breeding-and-multiplayer.md) | [A02](ui-ascii/01-field.md#a02) [C01](ui-ascii/03-companions.md#c01) | 待同步终版 | 源码已集成，待实机验收 |
| 监工台科技直升（Lv.1～5）、营地沙盘与 6 大开罗相性街区 | P0 | [§13](BLUEPRINT.md#s13) · [营地与讨伐](design/camp-and-events.md) | [B01](ui-ascii/02-camp.md#b01) [B02](ui-ascii/02-camp.md#b02) | 待同步终版 | 源码已集成，待实机验收 |
| 循香流浪宠、猪王贡箱（防越级）、四阶 Boss 讨伐录与参战勋章 | P0 | [§20–21](BLUEPRINT.md#s20) · [营地与讨伐](design/camp-and-events.md) | [B01](ui-ascii/02-camp.md#b01) [F01](ui-ascii/06-reports.md#f01) | 待同步终版 | 源码已集成，待实机验收 |
| 繁育异色传承、双人联姻、暗影/月亮 3 宠换阵与远古再生矿脉 | P1 | [§17,19](BLUEPRINT.md#s17) · [亲密联机](design/bond-breeding-and-multiplayer.md) | [E02](ui-ascii/05-facilities.md#e02) | 待同步终版 | 源码已集成，待实机验收 |
| 27 物种原生骨骼、木刻 AI 底图+脚本打包管线与 Tier-1 精修 | P0 | [§24](BLUEPRINT.md#s24) · [视觉与 UI](design/visual-and-ui.md) · [资源清单](design/asset-inventory.md) | — | — | 源码已集成，待实机验收 |
| 宝可梦详情卡、木刻羊皮纸卷轴与 4 象限轻浮窗 UI | P0 | [§22,24](BLUEPRINT.md#s22) · [视觉与 UI](design/visual-and-ui.md#v6) | [ASCII 索引](ui-ascii/README.md) | 待同步终版 | 源码已集成，待实机验收 |

## 六阶段总览（详细拆解与 T01～T12 验收用例见[分阶段实施细则](design/roadmap-phases.md)）

| 阶段 | 状态 | 核心里程碑 |
|---|---|---|
| 阶段 1 · 纯正饥荒终版设计、美术方案与 10 大核心原型 | 已完成 | `BLUEPRINT.md`、`docs/design/` 八份专项规范（含全量美术清单与路线 A 木刻风 AI+脚本管线定稿）与 `docs/ui-ascii/` 10 核心视图全部定稿。 |
| 阶段 2 · 宝可梦 × 开罗风 10 屏 HTML 离线交互演示 | 进行中 | `mock/` 对齐 10 屏纯正饥荒终版与木刻手绘风视觉，通过只读审计与 Chrome Playwright 回归并同步外网演示。 |
| 阶段 3 · 四宠垂直切片与 0.8 最小可玩美术包（0.8） | 待启动 | 建成 AI 底图 + Python 裁切描边打包管线并交付 **0.8 四宠最小可玩美术包**（猪/牛/犬/蜂 Tier-1 进化与异色 + 4 球 + 6 基础装 + 5 核心建筑 + 10 屏木刻 UI + 四季 4 Boss 卡），打通 Lv.1～20、3 技能、黄金林场、猪王贡箱与离屏轻结算闭环（T01～T12）。 |
| 阶段 4 · 营地与强敌讨伐扩展（0.9） | 待启动 | 补齐火/冰猎犬 Tier-1 精修（完成主力 6 宠）+ 剩余 4 建筑、6 大相性街区全动画、监工台 Lv.1～4（开 3 宠）、Lv.20 共享师傅、荒野强敌装备/技能书与参战勋章。 |
| 阶段 5 · 27 物种全图鉴与暗影/月亮双终局（0.10） | 待启动 | 补齐其余 21 物种（含月蛾/沙拉蝾螈/暗影猴/洞穴蝙蝠）与 Tier-2 异色、老宠裂隙升华、双铁匠铺位面装与 8 本终局技能书、裂隙营地防护与远古再生矿脉。 |
| 阶段 6 · 正式版联机压测与发布（1.0） | 待启动 | 双客户端真实联机、洞穴跨分片迁移、中英双语定稿与工坊授权发布。 |
