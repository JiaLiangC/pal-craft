# Pal-Craft 专项详细设计目录

**从实际问题查规范**：[拾荒与营地派工](work-and-logistics.md#field-vs-camp) · [中转与部分交货](work-and-logistics.md#relay-ledger) · [花圃与蜜源](bond-breeding-and-multiplayer.md#garden-work) · [双人确认](bond-breeding-and-multiplayer.md#confirmation-contract) · [守营抢险](camp-and-events.md#defense-dispatch) · [战备分账](work-and-logistics.md#honey-budget) · [技能结算](traits-and-moves.md#skill-settlement-cases) · [四宠装配复核](visual-and-ui.md#pilot-review-cases)。[课程建议的取舍与实施顺序](../PLAN.md#course-scenarios)

本目录存放从 [实施蓝图](../BLUEPRINT.md) 与 [开发计划](../PLAN.md) 拆出的 **8 份常驻专项设计规范**，坚持「**3 秒看懂、全说人话、老宠永不淘汰、严格按饥荒科技与 Boss 进度解锁**」，供设计评审、美术制作、原型同步与程序实现直接对照查阅（单点维护不重复拷贝）。

| 文档 | 对应总纲 | 核心内容 |
|---|---|---|
| [物种、进化与装备明细](species-and-evolution.md) | [蓝图 §02–04, §07](../BLUEPRINT.md#s3) | 4 常规球 + 2 裂隙阵营球、27 种天赋、44 个进化分支与 200 点预算（26 种可兼战，普通蝴蝶只生活和避险）、Lv.1～20 成长经验、4 种进化与老宠裂隙升华、不变之石、1 格携带装备四阶进度锁与驮包/货舱规则 |
| [特性、技能与属性战斗明细](traits-and-moves.md) | [蓝图 §05–06, §09–10](../BLUEPRINT.md#s5) | 12 纯气质性格、20 个宝可梦式特性、46 个技能（生活 20 + 常规战斗 18 + 终局 8）、营地/冒险双预设共享 3 槽、6 属性相克 + 暗影/月亮阵营徽记、3 宠战阵（`1/1/2/3/3`）与 V 键轮盘 |
| [派工、仓储与换季物流明细](work-and-logistics.md) | [蓝图 §08、§14](../BLUEPRINT.md#s8) · [§16](../BLUEPRINT.md#s16) | 第 1 天跟着拾荒 10 格圈、极简派工 4 步走、原版仓库与野外中转、6 大专业作业线与预设、换季可撑天数算法、战备用量、[资源收支与生产瓶颈](work-and-logistics.md#economy-balance)、离屏实物托管、防重复和模拟验收边界 |
| [亲密、繁育与联机明细](bond-breeding-and-multiplayer.md) | [蓝图 §11–12, §17–18, §23](../BLUEPRINT.md#s11) | 亲密度与日常节奏、5 个暖心互动、免打扰矩阵、12 组经典搭档、Lv.20 师傅与共享师傅带徒、繁育遗传、特殊变异、双人联姻、普通蝴蝶的个人花谱与花圃、倒下复活与联机原子一致性 |
| [营地建设、Boss 讨伐与裂隙生态明细](camp-and-events.md) | [蓝图 §13, §15–16, §19–21](../BLUEPRINT.md#s13) | 监工台双路线升级与无新增防御建筑的伙伴驻防、6 大开罗相性街区、四阶饥荒 Boss 讨伐线（四季入门 → 荒野强敌 → 暗影/月亮双终局）与参战勋章、循香流浪宠、猪王贡箱防越级规则、现场警报、每营 3 只响应与裂隙防护、省心吃睡与远古矿脉 |
| [视觉与 UI 规范](visual-and-ui.md) | [蓝图 §22、§24](../BLUEPRINT.md#s24) | [六阶段外观](visual-and-ui.md#growth-visuals)、[27 种契约标志](visual-and-ui.md#contract-marks)、[四宠部件方案](visual-and-ui.md#pilot-parts)、L0–L3、挂点、进化与技能时序、营地表现和十屏 UI |
| [美术、动画与 UI 资源清单](asset-inventory.md) | [蓝图 §24](../BLUEPRINT.md#s24) | 九组 27 物种和 44 分支、特殊变异、22 类动作场景、6 球、14 件装备、独立 FX、建筑与图集制作入口 |
| [分阶段实施细则](roadmap-phases.md) | [开发计划](../PLAN.md) | 六阶段交付、牛与猪人标杆、九组推广、T01～T15 玩法验收和双客户端、洞穴分片边界 |

动作专题：[六层职责](../BLUEPRINT.md#motion-layers) · [混合制作](../BLUEPRINT.md#motion-production) · [四级选型](../BLUEPRINT.md#motion-levels)（[L0 原生](../BLUEPRINT.md#motion-l0)、[L1 组合](../BLUEPRINT.md#motion-l1)、[L2 增量](../BLUEPRINT.md#motion-l2)、[L3 独立编排](../BLUEPRINT.md#motion-l3)） · [动作路由与同库增量](../ARCHITECTURE.md#实体动作管线) · [观感验收](visual-and-ui.md#v3) · [资源登记](asset-inventory.md#motion-inventory) · [进度与待办](../PLAN.md#motion-rollout)

**经济设计阅读顺序**：[经济红线](../BLUEPRINT.md#s16) → [资源流与结算](../ARCHITECTURE.md#economy-flow) → [物料计划](work-and-logistics.md#production-planning) → [供需与瓶颈](work-and-logistics.md#economy-balance) → [九项成长建议](species-and-evolution.md#growth-balance) → [长线验收](../PLAN.md#economy-validation)。

## 文档协作约定

- **单点维护**：详细数值与清单维护在本目录各专文，[BLUEPRINT.md](../BLUEPRINT.md) 与 [PLAN.md](../PLAN.md) 只保留顶层规则与直达链接。
- **变更顺序**：先定稿总纲与专项明细，再同步 [10 核心 ASCII 原型](../ui-ascii/README.md) 与 `mock/` 演示，最后进入游戏实现。

伙伴专精专题：[能力预算与岗位](species-and-evolution.md#career-budget) · [四层能力与双预设](traits-and-moves.md#career-skills) · [花谱与遗传](bond-breeding-and-multiplayer.md#individual-collections) · [兼职调度](work-and-logistics.md#job-priority) · [守营与远征补给](work-and-logistics.md#expedition-supply) · [实现状态](../PLAN.md#career-rollout) · [可选耗材强化](traits-and-moves.md#supply-skills) · [双线升级](camp-and-events.md#camp-progression)

核对实装与目标：[生效天赋与进化](species-and-evolution.md#species-loadouts) · [46 技能](traits-and-moves.md#all-46-skills) · [推荐池](traits-and-moves.md#recommended-moves) · [现场守营](camp-and-events.md#base-defense) · [按箱分账](work-and-logistics.md#battle-accounting) · [离屏边界](work-and-logistics.md#offscreen-runtime) · [模拟口径](work-and-logistics.md#simulation-scope)。数值预警、实机缺口和后续目标不能当成已通过的验收记录。
