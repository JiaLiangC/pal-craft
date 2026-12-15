# Pal-Craft 交互原型实施蓝图

本目录是[实施蓝图](../BLUEPRINT.md#s22)的界面部分，共 79 张原型，分为 10 组。按[功能和操作](#功能映射)或下方编号查图。各入口的开发状态见[计划](../PLAN.md)，已实现玩法见[玩家指南](../../README.md)。

美术采用饥荒墨线与暗影工业风，优先展示伙伴大头像、状态、当前动作和可执行的下一步。使用独立格纹区分驮包、仓储、孵化和加工。孵化巢前两格是亲代，后续各格分开显示材料、催化物和后代。普通重复捕获反馈可以跳过。

## 按流程查看

先选对象，再按需展开动作。高级选项收进下一层。返回时保留对象、焦点和滚动位置。

| 想做什么 | 点编号跟着走 |
|---|---|
| 第一只伙伴 | [J04](10-common.md#j04) 制球 → [C01](03-companions.md#c01) 捕捉 → [C02](03-companions.md#c02) 放出 → [A03](01-camp.md#a03) 下令 → [J03](10-common.md#j03) 加入基地 |
| 猪人去北林砍树 | [A01](01-camp.md#a01) 安排工作 → [A02](01-camp.md#a02) 选阿福 → [B01](02-work.md#b01) 伐木 → [B02](02-work.md#b02) 北林 → [B03](02-work.md#b03) 沿用收货箱 → [B05](02-work.md#b05) 看结果 |
| 收货箱满了 | [F01](06-reports.md#f01) 周报 → [D08](04-logistics.md#d08) 查堵点 → [B03](02-work.md#b03) 换箱 → [B04](02-work.md#b04) 确认影响 → [D08](04-logistics.md#d08) 等待交货 → [F01](06-reports.md#f01) 回到原周 |
| 成长、装备与重铸 | [C03](03-companions.md#c03) 手册 → [G01](07-growth.md#g01) 成长 → [G03](07-growth.md#g03) 进化 → [C05](03-companions.md#c05) 装备 → [G05](07-growth.md#g05) 觉醒 → [G06](07-growth.md#g06) 重铸 → [G07](07-growth.md#g07) 留旧或替换 |
| 遇险后救援 | [E03](05-field.md#e03) 遇袭 → [E04](05-field.md#e04) 定位 → [E01](05-field.md#e01) 撤退 → [E08](05-field.md#e08) 脱战 → [I02](09-management.md#i02) 休养。死亡时从 [E05](05-field.md#e05) 办理复活 |
| 繁育与收藏 | [H06](08-facilities.md#h06) 取亲代 → [H04](08-facilities.md#h04) 放料 → [H07](08-facilities.md#h07) 选遗传 → [H05](08-facilities.md#h05) 领取 → [C03](03-companions.md#c03) 看幼崽 |
| 宿敌住得太近 | [D05](04-logistics.md#d05) 建造预览 → [I02](09-management.md#i02) 分配住处 → [I06](09-management.md#i06) 调解换窝 → [F04](06-reports.md#f04) 查看相性 |
| 发现新组合 | [F02](06-reports.md#f02) 贡献报告 → [E07](05-field.md#e07) 选搭档 → [B09](02-work.md#b09) 同区派工 → [F04](06-reports.md#f04) 发现 → [F06](06-reports.md#f06) 对比变化 |
| 备战下一季 | [A06](01-camp.md#a06) 看最早告急物资 → [D04](04-logistics.md#d04) 试算天数 → [D06](04-logistics.md#d06) 核对用料 → [D09](04-logistics.md#d09) 跟踪实收 |
| 经营大型林场 | [A06](01-camp.md#a06) 营地事务 → [F05](06-reports.md#f05) 选项目 → [B10](02-work.md#b10) 选交接 → [D08](04-logistics.md#d08) 查实收 → [F05](06-reports.md#f05) 验收 → [I01](09-management.md#i01) 选专精 |
| 老伙伴带徒 | [E07](05-field.md#e07) 选徒弟 → [G01](07-growth.md#g01) 看经验来源 → [F02](06-reports.md#f02) 查完成的工作 |

## 原型约定

- 每层只问一个问题。已从右键、球、周报或警报带入的对象不重复选择。普通动作直接执行，付费、共享变更和有损操作显示影响后确认。
- 用等宽字体预览。框线为 ASCII，中文占两列，每行连边框 72 列。方括号表示操作或槽位，圆括号表示受限及原因，`>` 表示焦点，`*` 表示当前选择。头像及模型位置用名称代替。
- 同一图里分隔线以下标为其他状态、其他页或其他对象的部分表示切换后的画面。实际界面按条件只显示当前分支。图中操作不改变原生物品、容器和服务器权限规则。
- 鼠标悬停或手柄聚焦显示受限原因。取消键、Esc 或上一步先退确认再退一层，保留已选人、页码和有效草稿。服务器回执决定是否成功，历史报告不随现场结果改写。
- 维护时在对应主题文件追加稳定编号，同步更新本页的操作索引、功能映射和蓝图对应章节。一个画面只保留一份，重复入口直接链接。新增交互要能从目录找到，能看出成功、失败和返回路径。

## 分组

| 分组 | 张数 | 直接跳转 |
|---|---:|---|
| [监工台与伙伴队伍](01-camp.md) | 6 | [A01](01-camp.md#a01) [A02](01-camp.md#a02) [A03](01-camp.md#a03) [A04](01-camp.md#a04) [A05](01-camp.md#a05) [A06](01-camp.md#a06) |
| [长期派工、临时命令和高级分工](02-work.md) | 11 | [B01](02-work.md#b01) [B02](02-work.md#b02) [B03](02-work.md#b03) [B04](02-work.md#b04) [B05](02-work.md#b05) [B06](02-work.md#b06) [B07](02-work.md#b07) [B08](02-work.md#b08) [B09](02-work.md#b09) [B10](02-work.md#b10) [B11](02-work.md#b11) |
| [捕捉、专属球与伙伴手册](03-companions.md) | 9 | [C01](03-companions.md#c01) [C02](03-companions.md#c02) [C03](03-companions.md#c03) [C04](03-companions.md#c04) [C05](03-companions.md#c05) [C06](03-companions.md#c06) [C07](03-companions.md#c07) [C08](03-companions.md#c08) [C09](03-companions.md#c09) |
| [仓储、生产计划与建设](04-logistics.md) | 9 | [D01](04-logistics.md#d01) [D02](04-logistics.md#d02) [D03](04-logistics.md#d03) [D04](04-logistics.md#d04) [D05](04-logistics.md#d05) [D06](04-logistics.md#d06) [D07](04-logistics.md#d07) [D08](04-logistics.md#d08) [D09](04-logistics.md#d09) |
| [野外、战斗与伙伴互动](05-field.md) | 9 | [E01](05-field.md#e01) [E02](05-field.md#e02) [E03](05-field.md#e03) [E04](05-field.md#e04) [E05](05-field.md#e05) [E06](05-field.md#e06) [E07](05-field.md#e07) [E08](05-field.md#e08) [E09](05-field.md#e09) |
| [报表、发现和经营事件](06-reports.md) | 6 | [F01](06-reports.md#f01) [F02](06-reports.md#f02) [F03](06-reports.md#f03) [F04](06-reports.md#f04) [F05](06-reports.md#f05) [F06](06-reports.md#f06) |
| [成长、职业、技能与重铸](07-growth.md) | 10 | [G01](07-growth.md#g01) [G02](07-growth.md#g02) [G03](07-growth.md#g03) [G04](07-growth.md#g04) [G05](07-growth.md#g05) [G06](07-growth.md#g06) [G07](07-growth.md#g07) [G08](07-growth.md#g08) [G09](07-growth.md#g09) [G10](07-growth.md#g10) |
| [容器、补给台、孵化与收藏](08-facilities.md) | 7 | [H01](08-facilities.md#h01) [H02](08-facilities.md#h02) [H03](08-facilities.md#h03) [H04](08-facilities.md#h04) [H05](08-facilities.md#h05) [H06](08-facilities.md#h06) [H07](08-facilities.md#h07) |
| [基地管理、住宿、人员与权限](09-management.md) | 6 | [I01](09-management.md#i01) [I02](09-management.md#i02) [I03](09-management.md#i03) [I04](09-management.md#i04) [I05](09-management.md#i05) [I06](09-management.md#i06) |
| [共用操作、世界配置和异常恢复](10-common.md) | 6 | [J01](10-common.md#j01) [J02](10-common.md#j02) [J03](10-common.md#j03) [J04](10-common.md#j04) [J05](10-common.md#j05) [J06](10-common.md#j06) |

## 按操作找图

### 监工台与伙伴队伍

- [A01 监工台首页](01-camp.md#a01)
- [A02 按头像选伙伴](01-camp.md#a02)
- [A03 选中伙伴后的动作菜单](01-camp.md#a03)
- [A04 喂食和远程缺粮处理](01-camp.md#a04)
- [A05 更多管理](01-camp.md#a05)
- [A06 营地概况与空营地](01-camp.md#a06)

### 长期派工、临时命令和高级分工

- [B01 做什么](02-work.md#b01)
- [B02 去哪里砍树](02-work.md#b02)
- [B03 木头送到哪里](02-work.md#b03)
- [B04 确认影响范围](02-work.md#b04)
- [B05 查看派工结果](02-work.md#b05)
- [B06 管理命名区域](02-work.md#b06)
- [B07 临时任务与地面选点](02-work.md#b07)
- [B08 高级分工与固定设施](02-work.md#b08)
- [B09 给区域或设施选人](02-work.md#b09)
- [B10 采集伙伴自己送或木箱交接](02-work.md#b10)
- [B11 木牌解绑和位置预览](02-work.md#b11)

### 捕捉、专属球与伙伴手册

- [C01 制作后投掷、捕获和失败](03-companions.md#c01)
- [C02 九格球袋、悬停和放出](03-companions.md#c02)
- [C03 动态档案和手册导航](03-companions.md#c03)
- [C04 能力、实有词条与技能加成](03-companions.md#c04)
- [C05 工具、护符和维护](03-companions.md#c05)
- [C06 召回、卸货和遗失补绑](03-companions.md#c06)
- [C07 伙伴驮包与工作货物](03-companions.md#c07)
- [C08 补绑原球丢失的伙伴](03-companions.md#c08)
- [C09 首次安置、冷却与跨层出发](03-companions.md#c09)

### 仓储、生产计划与建设

- [D01 找仓库和设收货规则](04-logistics.md#d01)
- [D02 现场或列表改名](04-logistics.md#d02)
- [D03 选择生产项目](04-logistics.md#d03)
- [D04 库存上下限和生产者](04-logistics.md#d04)
- [D05 建造与相性预览](04-logistics.md#d05)
- [D06 设施反向选人与专业工作](04-logistics.md#d06)
- [D07 按样品拾取与整理](04-logistics.md#d07)
- [D08 送货受阻与改派](04-logistics.md#d08)
- [D09 生产任务详情、暂停与恢复](04-logistics.md#d09)

### 野外、战斗与伙伴互动

- [E01 战斗指令与目标](05-field.md#e01)
- [E02 营地战备和护送分配](05-field.md#e02)
- [E03 右上角 HUD 和展开日志](05-field.md#e03)
- [E04 定位、地面标记和悬停](05-field.md#e04)
- [E05 死亡、支付和领回](05-field.md#e05)
- [E06 主动互动和免打扰](05-field.md#e06)
- [E07 关系与共同经历](05-field.md#e07)
- [E08 交战中的状态和撤退](05-field.md#e08)
- [E09 伙伴主动靠近时的回应](05-field.md#e09)

### 报表、发现和经营事件

- [F01 周报和经营评级](06-reports.md#f01)
- [F02 个人贡献和战斗结算](06-reports.md#f02)
- [F03 七天账本和用料来源](06-reports.md#f03)
- [F04 图鉴、相性与称号](06-reports.md#f04)
- [F05 随机事件、竞赛与委托](06-reports.md#f05)
- [F06 前后对比与处理建议](06-reports.md#f06)

### 成长、职业、技能与重铸

- [G01 成长路线](07-growth.md#g01)
- [G02 成年、双路线和转职](07-growth.md#g02)
- [G03 进化和材料预览](07-growth.md#g03)
- [G04 训练、铭印与满级专长](07-growth.md#g04)
- [G05 首次觉醒与强化](07-growth.md#g05)
- [G06 选择重铸方式](07-growth.md#g06)
- [G07 重铸结果与保留](07-growth.md#g07)
- [G08 两只伙伴与路线对比](07-growth.md#g08)
- [G09 技能家族、变异和限时状态](07-growth.md#g09)
- [G10 重铸筛选、概率与断线恢复](07-growth.md#g10)

### 容器、补给台、孵化与收藏

- [H01 原版木箱、龙鳞箱、补给仓与食槽](08-facilities.md#h01)
- [H02 伙伴熔炉与远古再生矿脉](08-facilities.md#h02)
- [H03 自动补给台](08-facilities.md#h03)
- [H04 孵化巢放料和选词条](08-facilities.md#h04)
- [H05 遗传确认和领取](08-facilities.md#h05)
- [H06 私人伙伴收藏箱](08-facilities.md#h06)
- [H07 孵化继承选择](08-facilities.md#h07)

### 基地管理、住宿、人员与权限

- [I01 查看后勤并升级](09-management.md#i01)
- [I02 选住所、改班与休养](09-management.md#i02)
- [I03 成员共管和离队档案](09-management.md#i03)
- [I04 营地制度、伙食与轮休](09-management.md#i04)
- [I05 批量安排、清空与恢复自动](09-management.md#i05)
- [I06 相邻冲突、调解与恢复](09-management.md#i06)

### 共用操作、世界配置和异常恢复

- [J01 高影响操作的确认](10-common.md#j01)
- [J02 空白、受限、提交失败和刷新](10-common.md#j02)
- [J03 跟随、待命、驻守和休养](10-common.md#j03)
- [J04 配方、科技与放置](10-common.md#j04)

## 功能映射

编号定位玩家操作，动作名和请求名用于查找实现。各组共用确认与错误处理。

### 仓库已有入口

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

### 设计扩展与原型

| 主蓝图 | 操作 | 原型 |
|---|---|---|
| 04、11、12、16 | 提前完工补记、训练回报、经历特长与师徒 | [G01](07-growth.md#g01) [G04](07-growth.md#g04) [E07](05-field.md#e07) [F02](06-reports.md#f02) |
| 13、14、20、21 | 换季备货、经营项目、区域组合、基地专精、发展史与单位耗粮 | [A06](01-camp.md#a06) [D04](04-logistics.md#d04) [F05](06-reports.md#f05) [D05](04-logistics.md#d05) [I01](09-management.md#i01) [F01](06-reports.md#f01) [F06](06-reports.md#f06) |
| 22 | 六个首页入口、统一动作菜单、从异常直达、重用上次设置 | [A01](01-camp.md#a01) [A02](01-camp.md#a02) [A03](01-camp.md#a03) [A04](01-camp.md#a04) [A05](01-camp.md#a05) [B01](02-work.md#b01) [B05](02-work.md#b05) |
| 02、07 | 球状态标记、远程定位、升级驮包、授权补给槽、换职卸货、就近交箱 | [C02](03-companions.md#c02) [C06](03-companions.md#c06) [C07](03-companions.md#c07) [C09](03-companions.md#c09) |
| 04、07、15 | 成长、选职业、转职、进化、训练、专长、重训、特殊餐 | [G01](07-growth.md#g01) [G02](07-growth.md#g02) [G03](07-growth.md#g03) [G04](07-growth.md#g04) [A04](01-camp.md#a04) |
| 09、10 | 守点、集火、护送、策略、撤退、自保反馈、战况和状态说明 | [E01](05-field.md#e01) [E02](05-field.md#e02) [E03](05-field.md#e03) [E08](05-field.md#e08) [F02](06-reports.md#f02) [G09](07-growth.md#g09) |
| 14 | 设施反选伙伴、捕鱼、菜谱、农田、生产预设、上下限、暂停和恢复 | [B09](02-work.md#b09) [D03](04-logistics.md#d03) [D04](04-logistics.md#d04) [D06](04-logistics.md#d06) [D09](04-logistics.md#d09) |
| 14 | 样品筛选、整理、调度、改箱、暂存、部分交货 | [D07](04-logistics.md#d07) [D08](04-logistics.md#d08) [B03](02-work.md#b03) [B04](02-work.md#b04) [B10](02-work.md#b10) |
| 11 | 信赖、互动、回应邀约、回忆、赠礼、习惯和全局或单只免打扰 | [E06](05-field.md#e06) [E07](05-field.md#e07) [E09](05-field.md#e09) |
| 05、16 | 伙伴改名、成长比较、词条状态、职业或装备影响 | [D02](04-logistics.md#d02) [G08](07-growth.md#g08) [C04](03-companions.md#c04) [C05](03-companions.md#c05) [F06](06-reports.md#f06) |
| 06 | 首次觉醒、槽位强化、普通与高级重铸、定向选择、保底、变异、保留与替换 | [G05](07-growth.md#g05) [G06](07-growth.md#g06) [G07](07-growth.md#g07) [G09](07-growth.md#g09) [G10](07-growth.md#g10) |
| 12、13 | 摆放预览、宿敌调解、换窝、组合风险和协作 | [D05](04-logistics.md#d05) [I02](09-management.md#i02) [I06](09-management.md#i06) [E07](05-field.md#e07) [F04](06-reports.md#f04) |
| 20、21 | 周报、贡献、称号、图鉴、随机事件、竞赛、委托与追踪改进 | [F01](06-reports.md#f01) [F02](06-reports.md#f02) [F03](06-reports.md#f03) [F04](06-reports.md#f04) [F05](06-reports.md#f05) [F06](06-reports.md#f06) |
| 23 | 批量操作、旧档职业减免、重复支付与中断恢复 | [I05](09-management.md#i05) [G02](07-growth.md#g02) [G03](07-growth.md#g03) [G07](07-growth.md#g07) [J01](10-common.md#j01) [J02](10-common.md#j02) |
| 19 | 四季核心、远古科技、地脉精华和矿脉维护 | [J04](10-common.md#j04) [H02](08-facilities.md#h02) |
- [J05 模组配置与首次提示](10-common.md#j05)
- [J06 世界交互与移除设施](10-common.md#j06)
