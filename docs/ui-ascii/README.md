# Pal-Craft 交互原型实施蓝图

这是[伙伴设计与实施蓝图](../COMPANION-PLAN-0.8.md)的界面部分。共 79 张 ASCII 原型，按玩家操作分为 10 组。每张图都有固定编号，点编号可直接打开。先看[操作覆盖表](COVERAGE.md)，可查现有游戏入口、规划中的玩法和验收场景。

玩法规则、权限、数值和解锁条件以主蓝图为准。本目录维护入口、界面层级、按钮、状态和返回位置。图中数字、昵称、物品和场景均为示意。部分界面属于后续版本，当前已发布操作请看 [0.7 指南](../GUIDE-0.7.md)。

## 按流程查看

最新的菜单分层、快捷入口和反馈调整见 [D05 试玩评审原文](HTML-REVIEW-D05.md)与[11 项交互走查及 12 个问题回归清单](COVERAGE.md#d05)。原型编号继续用于定位功能，待重构界面以主蓝图第 0.7 节为准。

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

## 原型约定

- 每层只问一个问题。已从右键、球、周报或警报带入的对象不重复选择。普通动作直接执行，付费、共享变更和有损操作显示影响后确认。
- 用等宽字体预览。框线为 ASCII，中文占两列，每行连边框 72 列。方括号表示操作或槽位，圆括号表示受限及原因，`>` 表示焦点，`*` 表示当前选择。头像及模型位置用名称代替。
- 同一图里分隔线以下标为其他状态、其他页或其他对象的部分表示切换后的画面。实际界面按条件只显示当前分支。图中操作不改变原生物品、容器和服务器权限规则。
- 鼠标悬停或手柄聚焦显示受限原因。取消键、Esc 或上一步先退确认再退一层，保留已选人、页码和有效草稿。服务器回执决定是否成功，历史报告不随现场结果改写。
- 维护时在对应主题文件追加稳定编号，更新本页、覆盖表和主蓝图中的走查。一个画面只保留一份，重复入口直接链接。新增交互要能从目录找到，能看出成功、失败和返回路径。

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
- [A06 监工台当日概览与空营地](01-camp.md#a06)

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
- [H02 熔炉和再生矿脉](08-facilities.md#h02)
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
- [J05 模组配置与首次提示](10-common.md#j05)
- [J06 世界交互与移除设施](10-common.md#j06)
