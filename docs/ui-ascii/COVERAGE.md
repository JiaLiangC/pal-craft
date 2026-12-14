# 操作覆盖表

[原型目录](README.md) / [主蓝图](../COMPANION-PLAN-0.8.md)

本表以玩家操作为单位，同类物品、配方、职业和技能复用同一张参数化原型。第一张表按 0.7.0 的实际入口核对，第二张表列出主蓝图的新增交互。原型里的目标布局和扩展按钮仍需实现验收。每一行均可点编号查图。

## 现有功能与入口

| 玩家操作 | 原型 | 对应动作、选项或请求 |
|---|---|---|
| 世界设置与首次提示 | [J05](10-common.md#j05) | first_tips / capture_base / companion_limit / base_radius |
| 科技、制球、制作装备物品、预览建造、拆除 | [J04](10-common.md#j04) [D05](04-logistics.md#d05) [J06](10-common.md#j06) | 配方、放置、检查、移除与物品掉落 |
| 野外捕捉、命中、失败、捡球、叛逃追回 | [C01](03-companions.md#c01) [I03](09-management.md#i03) | PAL_CAPTURE / PAL_CAPTURED |
| 打开球袋，首次安置、放出、召回、距离、冷却、补绑 | [C02](03-companions.md#c02) [C06](03-companions.md#c06) [C08](03-companions.md#c08) [C09](03-companions.md#c09) | PAL_RELEASE / PC_RECALL_CHOICE / unload / drop / cancel |
| 拿食物投喂、右键快捷喂食 | [A04](01-camp.md#a04) [C01](03-companions.md#c01) | PAL_FEED / feed |
| 监工台首页、资源统计、换页、异常与升级 | [A01](01-camp.md#a01) [A06](01-camp.md#a06) [I01](09-management.md#i01) [J02](10-common.md#j02) | PAL_WORK_MODE / PAL_PANEL / PAL_MANAGE / refresh / base_upgrade |
| 选伙伴、手册详情、属性、适应性、偏好、维护和履历 | [A02](01-camp.md#a02) [C03](03-companions.md#c03) [C04](03-companions.md#c04) [C05](03-companions.md#c05) [E07](05-field.md#e07) | 队伍卡与手册标签 |
| 打开本人指令、跟随、待命、驻守、恢复、回家、休养 | [A03](01-camp.md#a03) [J03](10-common.md#j03) [I02](09-management.md#i02) | PAL_COMMAND / open_orders / PC_ORDER / follow / stay / station / resume / home / rest / recover |
| 伙伴背包、拖放、全部取出 | [C07](03-companions.md#c07) [H01](08-facilities.md#h01) | bag / 原生容器 |
| 临时砍树、拾取、调整选区和确认 | [B07](02-work.md#b07) | chop / haul / area / collect / PC_FIELD_ORDER |
| 逐层派工、只改范围、改回基地 | [B01](02-work.md#b01) [B02](02-work.md#b02) [B03](02-work.md#b03) [B04](02-work.md#b04) [B05](02-work.md#b05) | work_plan / duty / auto / site / clear_area |
| 工作区域、绑定、改名、半径、禁伐、解绑、地面标记 | [B06](02-work.md#b06) [B09](02-work.md#b09) [B11](02-work.md#b11) [E04](05-field.md#e04) | route_bind / route_name / radius_set / forest_mode / route_unbind |
| 自送、木箱交接和更换收货箱 | [B10](02-work.md#b10) [B03](02-work.md#b03) [B04](02-work.md#b04) [D08](04-logistics.md#d08) | route_source / route_dest / route_assign / route_unassign |
| 现场改名、输入、保存、取消 | [D02](04-logistics.md#d02) [J06](10-common.md#j06) | PC_RENAME_PLACE / PC_RENAME_PROMPT / PC_RENAME_SAVE / warehouse_name |
| 固定设施、优先、替补、增减编制、派人、解除、清空 | [B08](02-work.md#b08) [B09](02-work.md#b09) [I05](09-management.md#i05) | duty_only / duty_prefer / duty_auto / assign / reserve / unassign / priority_set / capacity / clear / auto_all |
| 分房、解除住所、改善、排班、恢复 | [I02](09-management.md#i02) [I04](09-management.md#i04) | home_unassign / upgrade / shift / policy / mode / rest / rations |
| 工作制度、伙食与轮休 | [I04](09-management.md#i04) | policy 的三个选项 |
| 成员授权、撤销共管与离队记录 | [I03](09-management.md#i03) [J01](10-common.md#j01) | member |
| 仓库筛选、单品保留量、上限、取用授权 | [D01](04-logistics.md#d01) [D02](04-logistics.md#d02) | warehouse_filter / warehouse_reserve / warehouse_limit / warehouse_auto |
| 伐木目标、自动补种 | [D04](04-logistics.md#d04) [B08](02-work.md#b08) | wood_target / replant |
| 原版木箱、龙鳞箱、补给仓、食槽、矿脉、熔炉 | [H01](08-facilities.md#h01) [H02](08-facilities.md#h02) | 容器与世界实体 |
| 补给台目标、增减、停产、暂停恢复 | [H03](08-facilities.md#h03) [D03](04-logistics.md#d03) | supply_target / supply_more / supply_less / supply_pause |
| 七天账本与物资用量 | [F03](06-reports.md#f03) | history |
| 守卫、护送选择、战备方案与开销 | [E01](05-field.md#e01) [E02](05-field.md#e02) | escort / readiness_set / readiness_escort |
| 伙伴标记、悬停、定位与日志展开、翻页、追踪 | [E03](05-field.md#e03) [E04](05-field.md#e04) | PC_ACTIVITY / locator |
| 复活、核价、支付、倒计时、领回 | [E05](05-field.md#e05) [J01](10-common.md#j01) [J02](10-common.md#j02) | revive_start / revive_claim |
| 装卸装备、铭印、满级专长 | [C05](03-companions.md#c05) [G01](07-growth.md#g01) [G04](07-growth.md#g04) | equip / unequip / imprint / specialize |
| 孵化巢选亲代、催化物、选择遗传、开始、领取 | [H04](08-facilities.md#h04) [H05](08-facilities.md#h05) [H07](08-facilities.md#h07) | PAL_BREED / PAL_INHERIT |
| 收藏箱搜索、排序、筛选、对比、标星、锁定、存取 | [H06](08-facilities.md#h06) [G08](07-growth.md#g08) | PC_ARCHIVE / PC_ARCHIVE_REQUEST / refresh / favorite / unfavorite / lock / unlock / deposit / withdraw / close |
| 所有页面返回、权限、错误恢复、确认 | [J01](10-common.md#j01) [J02](10-common.md#j02) | 上一步、取消、刷新、重新选择 |

旧的 role 和 role_set 属于已废弃的木牌换工种请求，不提供入口。priority、route_haul 等旧操作以 [B08](02-work.md#b08) 的优先级和 [B01](02-work.md#b01) 的专职搬运替代。ping 和数据刷新不增加玩家步骤。实际命令入口按 [modmain.lua](../../modmain.lua)、[管理操作](../../scripts/palcraft/management.lua)、[右键交互](../../scripts/palcraft/quick.lua)、[容器](../../scripts/palcraft/containers.lua) 核对。

## 新增或扩展的交互

| 主蓝图 | 操作 | 原型 |
|---|---|---|
| 0 | 六个首页入口、统一动作菜单、从异常直达、重用上次设置 | [A01](01-camp.md#a01) [A02](01-camp.md#a02) [A03](01-camp.md#a03) [A04](01-camp.md#a04) [A05](01-camp.md#a05) [B01](02-work.md#b01) [B05](02-work.md#b05) |
| 0、1 | 球状态标记、远程定位、升级驮包、授权补给槽、换职卸货、就近交箱 | [C02](03-companions.md#c02) [C06](03-companions.md#c06) [C07](03-companions.md#c07) [C09](03-companions.md#c09) |
| 1 | 成长、选职业、转职、进化、训练、专长、重训、特殊餐 | [G01](07-growth.md#g01) [G02](07-growth.md#g02) [G03](07-growth.md#g03) [G04](07-growth.md#g04) [A04](01-camp.md#a04) |
| 2、3 | 守点、集火、护送、策略、撤退、自保反馈、战况和状态说明 | [E01](05-field.md#e01) [E02](05-field.md#e02) [E03](05-field.md#e03) [E08](05-field.md#e08) [F02](06-reports.md#f02) [G09](07-growth.md#g09) |
| 4 | 设施反选伙伴、捕鱼、菜谱、农田、生产预设、上下限、暂停和恢复 | [B09](02-work.md#b09) [D03](04-logistics.md#d03) [D04](04-logistics.md#d04) [D06](04-logistics.md#d06) [D09](04-logistics.md#d09) |
| 4 | 样品筛选、整理、调度、改箱、暂存、部分交货 | [D07](04-logistics.md#d07) [D08](04-logistics.md#d08) [B03](02-work.md#b03) [B04](02-work.md#b04) [B10](02-work.md#b10) |
| 5、6 | 信赖、互动、回应邀约、回忆、赠礼、习惯和全局或单只免打扰 | [E06](05-field.md#e06) [E07](05-field.md#e07) [E09](05-field.md#e09) |
| 5、7 | 伙伴改名、成长比较、词条状态、职业或装备影响 | [D02](04-logistics.md#d02) [G08](07-growth.md#g08) [C04](03-companions.md#c04) [C05](03-companions.md#c05) [F06](06-reports.md#f06) |
| 7.2 | 首次觉醒、槽位强化、普通与高级重铸、定向选择、保底、变异、保留与替换 | [G05](07-growth.md#g05) [G06](07-growth.md#g06) [G07](07-growth.md#g07) [G09](07-growth.md#g09) [G10](07-growth.md#g10) |
| 7.4～7.6 | 摆放预览、宿敌调解、换窝、组合风险和协作 | [D05](04-logistics.md#d05) [I02](09-management.md#i02) [I06](09-management.md#i06) [E07](05-field.md#e07) [F04](06-reports.md#f04) |
| 7.7～7.9 | 周报、贡献、称号、图鉴、随机事件、竞赛、委托与追踪改进 | [F01](06-reports.md#f01) [F02](06-reports.md#f02) [F03](06-reports.md#f03) [F04](06-reports.md#f04) [F05](06-reports.md#f05) [F06](06-reports.md#f06) |
| 8 | 批量操作、旧档职业减免、重复支付与中断恢复 | [I05](09-management.md#i05) [G02](07-growth.md#g02) [G03](07-growth.md#g03) [G07](07-growth.md#g07) [J01](10-common.md#j01) [J02](10-common.md#j02) |

第 9.3 节待定项没有可交付的操作入口。确认后将相应原型与验收项一同列入。

## 蓝图走查

| 场景 | 走查原型 | 重点 |
|---|---|---|
| M1 | [A01](01-camp.md#a01) [A02](01-camp.md#a02) [B01](02-work.md#b01) [B02](02-work.md#b02) [B05](02-work.md#b05) | 基地伐木四次选择，回执与出发分开 |
| M2 | [A03](01-camp.md#a03) [B01](02-work.md#b01) [B02](02-work.md#b02) [B07](02-work.md#b07) [J03](10-common.md#j03) | 返回不改旧安排，临时命令做完恢复 |
| M3 | [B02](02-work.md#b02) [B03](02-work.md#b03) [B04](02-work.md#b04) [B11](02-work.md#b11) | 同名编号、方向和受影响名单 |
| M4 | [B04](02-work.md#b04) [J02](10-common.md#j02) [B03](02-work.md#b03) | 改派中途失效，不重复提交 |
| M5 | [A04](01-camp.md#a04) [G03](07-growth.md#g03) [J02](10-common.md#j02) | 灰色原因、手柄聚焦和返回 |
| M6 | [A02](01-camp.md#a02) [B08](02-work.md#b08) [I05](09-management.md#i05) | 翻页、批量与原卡片定位 |
| M7 | [A02](01-camp.md#a02) [A03](01-camp.md#a03) [C03](03-companions.md#c03) | 三个入口同一套动作 |
| M8 | [C02](03-companions.md#c02) [E04](05-field.md#e04) [C03](03-companions.md#c03) [C04](03-companions.md#c04) | 专属球身份、定位、冷却和词条 |
| M9 | [F01](06-reports.md#f01) [D08](04-logistics.md#d08) [B03](02-work.md#b03) [B04](02-work.md#b04) [F06](06-reports.md#f06) | 查满仓、改派、实收与原报告 |
| M10 | [A04](01-camp.md#a04) [B01](02-work.md#b01) [B02](02-work.md#b02) [D03](04-logistics.md#d03) [D04](04-logistics.md#d04) | 首次独立喂食、派工和设目标 |
| K1 | [C05](03-companions.md#c05) [F02](06-reports.md#f02) [B09](02-work.md#b09) [F06](06-reports.md#f06) | 工具和物流收益 |
| K2 | [I04](09-management.md#i04) [I02](09-management.md#i02) [I06](09-management.md#i06) [F04](06-reports.md#f04) | 夜班、组合与住所冲突 |
| K3 | [G02](07-growth.md#g02) [G08](07-growth.md#g08) [J01](10-common.md#j01) | 职业对比与取消 |
| K4 | [E06](05-field.md#e06) [F01](06-reports.md#f01) [F04](06-reports.md#f04) [F05](06-reports.md#f05) | 免打扰下的结算和记录 |
