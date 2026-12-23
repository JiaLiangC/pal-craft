# 架构与持久化

玩法与数值以[蓝图](BLUEPRINT.md)和[专项设计](design/README.md)为准；本文描述 0.8.0 源码集成边界。已增加真实 DST 专服的控制台 E2E，验证范围与联机验收见[计划](PLAN.md)。

## 数据与服务

| 模块 | 职责 |
|---|---|
| `species`、`pal_traits`、`pal_skills`、`pal_gear` | 27 物种、12 纯气质性格、20 特性、46 技能、40 种技能书、14 单槽装备的权威清单 |
| `pal_genetics`、`pal_growth` | 个体身份、Lv.1～20、经验日预算、阶段、形态、特殊变异、不变之石、裂隙亲和、特性、技能、装备、勋章与成长倍率 |
| `record` | v4 白名单验证，以及实体与球内记录的序列化；不接受旧版协议；缺省的 v4 可选字段按兼容规则补齐 |
| `pal_companion` | 主人归属、跟随、战斗协助、倒下记录；读取 genetics 实时成长，不维护第二份成长缓存 |
| `pal_combat` | 属性与阵营伤害、四指令、稳妥策略、技能和主宠自动配合 |
| `aptitude`、`talents` | 分支预算与稳定个体差、工种相对速度、物种行为与成长技能池；普通蝴蝶的战斗贡献为零 |
| `defense`、`battle_supply` | 已授权守点、临时响应、复岗、就近真实耗材、双用途限额及失败返还 |
| `flowers`、`garden_layout`、`gardening`、`pal_garden`、`pal_garden_plant` | 个体花谱、同源布局重建与预览、玩家分片花圃、按株扣料、原位核验及手采权限 |
| `pal_sanity`、`pal_feeder`、`pal_rest` | 饱食、心情、进食与睡眠；组件名沿用引擎注册名，需求字段为 `hunger` / `mood` |
| `pal_bond`、`pal_career` | 亲密、实体书学习与换招事务、背包及本人合规授权仓换装；岗位、住所、统计、履历和风味台词 |
| `pal_worker`、`work_plan`、`forestry`、`outpost` | 派工、拾荒、真实采集、补种、独立工作货舱与中转交接 |
| `pal_storage_owner`、`access`、`logistics` | 仓库归属、成员授权、保留底线、仓容、资源暂存与回滚 |
| `pal_base_terminal`、`pal_district` | 五级科技、驻守与随行编制、六街区布局及真实活动证据 |
| `pal_world_loop`、`pal_society` | 见闻、流浪宠、贡箱周限、真实 Boss 进度、勋章、经典搭档、师徒、繁育锁与通知设置 |
| `boss_progress`、`appearance` | 玩家 Boss 进度持久化与分片缓存合并；木刻伙伴的分阶段体型、分支外形、专属特殊变异和阵营微光 |
| `pal_nursery`、`pal_archive`、`revival` | 锁果繁育、收藏与三套整队换阵、按世界层复活 |
| `pal_alife_core` / `pal_alife_policies` / `pal_alife`（解耦升级基线） | 按 [派工物流 §07](design/work-and-logistics.md#7-完整版-pal-craft-a-life-活世界仿真引擎离屏多层级仿真基线) 采用「通用仿真内核（不变层，零业务硬编码）× 玩法策略插件（易变业务层）× DST 宿主适配桥」三层解耦；`pal_offscreen` 作为兼容薄入口；`Layer 1 + Layer 2` 纯 Lua 直供真源码数值模拟器共核 |

`modmain.lua` 安装资源、配方、动作、世界与客户端挂钩。`bond_install` 注册六球及十四件装备，以科技树、Boss 门锁及服务端 builder 校验约束制作；升级球通过原版材料实体映射仅消耗空未绑球，可与已装或已绑球共存。换装由 `pal_bond` 原子处理实体物品。建筑配方集中在 `pal_world_loop.BuildingRecipes`，同样包装 builder 的 `CanBuild` / `DoBuild`，强制执行营地等级和完整远古站限制。

## 存档协议

v4 个体记录包含稳定 `id`、`species`、`owner`、昵称、生命比例、饱食、心情、等级与经验日预算、阶段和形态、特殊变异、不变之石、裂隙亲和、性格、1～2 特性、最多 3 个技能及已学技能、单槽装备、数值亲密与参战勋章。`career` 保存球壳 ID、按技能剩余冷却、当前 `preset`、另一组 `reserve_skills`、稳定偏移 `aptitude_offset`、升华前分支 `ascended_from` 和普通蝴蝶 `garden`。升级不洗点，旧 v4 无偏移按 0；临时守卫序列化原组而非借用的技能；岗位统计由独立 v4 career 组件保存。

球的 `record` 与放出后的 `binding` 互斥。主人、个体 ID 与球壳 ID 必须同时匹配。补绑作废旧壳；飞行、装载、召回、释放均由服务器校验。8 秒放出、5 秒收回、10 秒脱战限制按剩余时长存档，避免世界时钟变化绕过冷却。

倒下先保存去除装备的成长档案，再掉落装备和两类库存；复活保留成长与勋章。收藏箱保存完整记录。整队换阵先分配目标实体、校验所有记录、仓容与球壳，再可逆转移空壳；成功后才移除原随行宠并存入收藏箱。失败保留原宠、原壳和原收藏记录。

生成换阵实体前先验证 `当前总数 - 退役数 + 新生成数 <= COMPANION_LIMIT`。Boss 首杀通过玩家 `OnSave` / `OnLoad` 的 `pc_boss_progress` v4 数据携带到地面或洞穴，进入分片及查询时与 `pal_society.boss_personal` 双向合并；重复同步取计数最大值，不重复累加首杀。原版玩家库存、手持和溢出背包统一通过 `items.Visit` 读取，独立物流来源避免重复统计溢出背包。

孵化开始时一次确定幼崽与遗传、支付材料并记录双亲锁和结果。世界存档同步保底次数和孤立孵化锁；重载与建筑移除不会重新随机。贡箱 ID、已兑换集合、每周总数和同类计数由世界持久化，奖励仅来自第一阶白名单。

## UI 与网络

来自世界点击的捕捉目标、集火目标与原版仓库通过独立实体 RPC 参数交给引擎映射 GUID；捕捉预览回执保留请求中的客户端引用用于悬停关联。服务端快照中的装备、技能书与催化物引用仍按服务端 GUID 回传，并继续校验归属和距离。紧凑日志先对自动宽度文字执行原版截断，再设固定区域，避免原版 `SetTruncatedString` 的固定区域死循环。`forgeui.SetLabel` 向上取整裁切上限，保证引擎四舍五入后的固定宽度不会超出它。

`network` 提供 v4 RPC 信封、字段与枚举白名单、距离与归属分发、限流、防重复请求、分块响应和客户端订阅。`ui_actions` 对接玩法服务，`snapshot` 将权威记录、物流和世界状态投影为十屏 UI 所需字段。客户端不提交成长结果、奖励或资源数量。

倒下档案以 `downed` 条目进入伙伴列表和营地提醒，在同一详情卡完成付款、倒计时和原球领回。师徒快照给出可教技能、共享状态及可借师傅，借用请求要求师傅已共享且请求者拥有徒弟。访客快照提供料理预览，未给 GUID 时由服务端选择合法料理，收留失败回滚料理与球记录。生活工种与 `guard` 派工切换对应模式，执行器再次校验模式。

`strings` 的 `SphereArt`、`GearArt`、`SkillArt`、`BossArt` 显式映射玩法 ID 与稳定美术清单 ID；`forgeui.Resolve` 统一贴图引用。详情卡与图鉴使用实际 v4 字段。客户端 controls 安装捕获提示、V 轮盘、街区线和三态免打扰日志；原版箱窗增加改名、授权按钮。仓库授权与所属基地通过网络字段同步。

`combat_replication.lua` 在 `SetPristine()` 前声明热字段：三技能槽各占 5 bit，合入一个 `net_ushortint`；0 表示无可显示技能，1～30 表示量化剩余比例，31 表示就绪。每槽另用一个 byte 携带 6 bit 技能 ID 和 2 bit 施放序号，状态位集同步减速、破甲、标记、持续治疗和护盾。服务端每 0.25 秒按真实已装备技能、解锁槽位、兼容性、技能期限和直伤共享间隔计算，只写变化值；暂停停止推进，不以动作动画推算冷却。`pc_party_hud` 显示三槽冷却点、状态图标及生命受击/治疗脉冲，保留低频发现与刷新兜底；拖动位置和折叠偏好经本地持久化保存并限制在屏幕安全区。

`pc_live_pet` 在 C01 仅为当前伙伴创建一个角色 `UIAnim`。详情页、换招抽屉与世界共用形态和动作解析；演示只读，可以预览指定技能或兼容候选，不能调用世界结算。原生待机保留原生循环，静态手绘待机才锁单格。角色收招不截断本地尾迹；换宠、换招、关闭时取消。资源缺失显示头像与原因。中文统一“特殊变异”，存档键 `shiny` 不变。

## 营地建筑交互与持续表现

`ui_motion.lua` 统一面板、徽章与提示的可取消过渡，详见[界面节奏](design/visual-and-ui.md#dst-ui-reference)。`audio.lua` 区分切页、确认、拒绝、解锁和进化；动作发力、接触和回响分别触发，中断取消未播放的声音。`music.lua` 只对本地玩家触发 Boss 动态音乐，服从原版开关。

独立营地 bank `anim/pc_camp_ambient.zip` 由 `tools/art/camp-fx.json` 的 15 个 40 FPS 片段与 `art_raw/camp_fx/` 的 16 张 PNG（含水滴）确定性编译，全部片段解码端点透明。三缕 `spa_steam*`、两缕 `chimney_smoke*` 和 `cool_mist` 独立错峰、非循环，中心与上下边缘逐帧严格上升、膨胀后溶至零 Alpha；温泉建筑只保留固定盆体与局部水纹。烟、炉光、巢光和交接碎屑不引用战斗 bank、不缩放整栋建筑。`asset_contracts.validate_camp_ambient` 校验原图、16 阶透明度、归档字节、全部原生帧和运行时 bank/clip。

`camp_state.lua` 声明设施类型、工作阶段、等级、昼夜、就绪状态及带序号/时间戳的交互事件；服务端从真实容器、工人和设施状态更新。`camp_hooks.lua` 包装既有生产、搬运、用餐、恢复与收藏入口，只在成功交互后发送表现；离屏虚拟账本不补演、不重复扣料。`camp_visuals.lua` 在非专服端展开火光、蒸汽、水纹、花瓣、运输连线与声音，处理 dirty、休眠、焚毁和移除清理。

原版箱子等没有营地网络字段的设施由专用 `pc_camp_fx.lua` 提供联网载体，通过父节点和 owner 字段跟随。载体 `persists=false`（不写存档），可随设施持续存活，**不受战斗 FX 的 6 秒上限约束**；owner 移除/烧毁即回收。`camp.Init` 的 Light、netvar 和客户端监听均在 `SetPristine()` 前建立；夜灯与夜光花卉同样在双方可执行的构造路径创建 Light/Bloom，再由昼夜状态控制，不能只在服务端初始化。

**16 个固定地基、局部动画包**由 `tools/build_camp_anims.py` 和 `tools/art/camp-anims.json` 编译：11 个通用建筑/设施包（含补给箱）加监工台 Lv.1～5。静态 `body` 与掩膜 `body_local` 分离，火苗、蛋、符文、水面、粮食及垫子在局部变格，地基矩阵固定；保留 bank、五个 clip 名和交互接口，禁止整体位移或缩放。`build_world.py` 只把已认可的 ZIP 复制到暂存目录；重做时使用建筑专用编译器。缺包或空包立即报错，不再提供整体晃动的替代流程。

**伙伴成品与离线诊断。** [伙伴构建器](../tools/build_pets.py)只暂存清单列出的 79 个 `pc_buddy_*` 包，并继续生成共享 FX、装备、货物和技能书。26 个有专用制作入口的包由对应工具维护；其余 53 个分支或变异在替换前作为冻结输入，丢失时从版本库恢复。通用发布到仓库根时不回写这些输入。猪人和牛的招牌包只提取已嵌入的手绘 ANIM，缺少片段时禁止推导替代动作。伏特羊、蜘蛛战士、树精、发条战车、熔岩虫的基础批次先暂存，再由[招牌编译器](../tools/build_wave11b_sigs.py)补齐并核对 41 + 16 格和播放顺序，不允许基础包直接覆盖完整包。完整角色包、独立皮肤和原画身份不是同一个计数。

[成品预览](../tools/pose_preview.py)、[数值报告](../tools/motion_report.py)、[缺陷排行](../tools/motion_qa.py)和 [A/B 拼图](../tools/motion_sheet.py)按实际 ANIM/BILD 与图集读取，可用 `--inputs` 指定另一份包含伙伴 ZIP 的目录。只比较同规则、同方向和相同采样时钟的成品。常驻挂点不是命中事件，重复画格不等于命中停顿；缺少原始关节、支撑相位、斧刃数据时标为不可测，不再生成替身动作。这些检查不代表原生 Bank、实际皮肤、状态图或客户端演出已通过验收。

## 美术物料强绑定契约 (Asset Binding Contract)

`art_raw/pets/` 下的原始定稿是身份依据，保持原样。伙伴、分支、特殊变异、建筑、精灵球、装备和补给引用 `pc_*` 原创资源，背包与配方使用各自 XML 中真实存在的纹理。画廊立绘、世界皮肤和动作片段分别计数。不得以皮肤数量证明动作覆盖，或以手绘片数证明已在真实客户端播放。

| 包 | 文件 | 唯一职责 |
|---|---|---|
| `build_only` | `build.bin`、`atlas-*.tex`，无 `anim.bin` | 将作者绘制的身体、装备或材质绑定到既有符号。更换兼容 Build 不重建 ANIM |
| `anim_only` | 仅 `anim.bin` | 给目标 Bank 增加独立命名的动作，或提供共享的效果轨道。不是每种皮肤一个动作包 |
| `build+anim` | `build.bin`、`atlas-*.tex`、`anim.bin` | 独立特效、自带符号体系的专用演出等。与 L3 不一一对应 |

**资产入口。** [资源清单](design/asset-inventory.md#motion-inventory)列出工种和制作项。`tools/native_catalog.py` 读取可用原生片段和挂点数据；`tools/build_native_skins.py` 生成独立皮肤及 `native_catalog.lua`。牛和猎犬走各自的 `build_beefalo_skin.py`、`build_hound_skins.py`，沿用项目中已登记的几何、UV 和符号索引，不复用原版像素。[motion_assets.lua](../scripts/palcraft/motion_assets.lua) 的 `ForSpecies(def)` 给预制体列本物种的包，`All()` 去重后供模组入口和 UI 预载，两者共用同一套依赖，不表示清单内每种素材都已完成实机验收。工具、资源、脚本的可用状态以[计划](PLAN.md#motion-rollout)为准。

**候选与成品分离。** `native_catalog.py --layout-only` 只打印布局草案。运行时目录由 `build_native_skins.py` 根据实际交付的物种生成：先在隔离目录编译所有皮肤、相关增量，再按解码后的不透明区域标定 `height/width/center/bottom` 和 `scale`。全部来源配对后最后安装目录。基础待机边界不等于所有分支的最大包围盒；详情页把增量范围和待机范围合并，避免挥斧时放大缩小。其他物种继续读已有的独立成品，不预载未生成的外观。见[当前交付清单](PLAN.md#motion-delivery)。

**注册边界。** 用 `SetBuild` 选整套外观；需要保留特定底层时用 `AddOverrideBuild` 分层覆盖；只替换工具、鞍包或少数部位用 `OverrideSymbol`。换装先清本功能原有覆盖，最后重绑当前挂件，不能把覆盖层摆错顺序。首播、跨库与池复用用 `SetBankAndPlayAnimation` 原子设置 Bank 和片段。同库换皮不从第零帧重播；同库同素材的重复快照不得触发卸载重挂。仅用 `SetMultColour` 调色不能作为一套原创皮肤。

**纹理与构建。** 身份与世界图像由 `tools/art/` 的清单索引；界面、背包、头像与首领卡的图集分别为 `images/pc_forge`、`images/inventoryimages/pc_items`、`images/ui/pc_portraits`、`images/ui/pc_bosses`。使用原生 BILD v6、ANIM v4、Klei DXT5（BC3）KTEX；先预乘透明度，再逐级缩小、翻转和编码。`tools/dxt5.py` 可用 C99 编码器或 Python 后备。包内文件、引用、符号、帧索引和材质须成套交付；源画和已批准包不得被通用重建覆盖。变更前核对对应编译器，缺资源不能用无关原版物品占位。

<a id="companion-ai"></a>

## 伙伴大脑与混合 AI

**开发版接入。** [伙伴大脑](../scripts/brains/pc_grassgekkobrain.lua)使用 [UtilitySelector](../scripts/behaviours/palutility.lua) 取代旧的固定优先级根节点。它仍是 DST 行为树：子节点不再靠数组顺序抢占，选定目标后交给 `ChaseAndAttack`、`Follow`、`StandStill` 或 [PalWork](../scripts/behaviours/palwork.lua) 执行。决策规则和阈值见[蓝图 §08](BLUEPRINT.md#companion-ai)。这不替换技能合法性、战斗指令、营地名额、SG 和离屏账本。

**分工**：Brain 负责协调，Utility AI 选择目标，行为树决定步骤，状态图控制当下动作，组件拥有真实数据和结算权。下图是职责与反馈流，不是每帧依次执行全部模块的调用栈。

```text
Brain 伙伴大脑
    ↓
环境感知与记忆   自身状态、附近威胁、可用设施、当前任务与最近失败
    ↓
硬性安全规则     死亡、冻结、紧急避险、撤回和权限可直接阻止常规选择
    ↓
Utility AI       比较合法候选，选出当前目标和理由
    ↓
Behavior Tree    分解步骤、选择可行路径、处理失败和中断
    ↓
StateGraph       启动动作，控制接触、取消与恢复
    ↓
Components       执行移动，在有效时点重验并结算
    └──────────→ 状态变化、成功或失败反馈给下一轮感知
```

### 运行入口与参考

设计参考 [big-brain 的评分与选择器](https://github.com/zkat/big-brain) 和 [Curvature 的响应曲线](https://github.com/apoch/curvature)。本地 Lua 自行实现，不加载 Bevy、编辑器、外部服务或大模型。

| 入口 | 责任 |
|---|---|
| [utility_ai.lua](../scripts/palcraft/utility_ai.lua) | `Choose` 返回执行名、目标、原因和可选分值。硬规则无须打分；`Better` 先比较档位，档内比较分值，完全相同再比较 GUID。工作、守营、设施各自提供评分函数 |
| [palutility.lua](../scripts/behaviours/palutility.lua) | 只访问胜出节点，目标变化时调用 `Reset`，整棵树销毁时才 `Stop`，避免丢失追击节点的事件订阅。用 `pal_worker.decision` 和节点 `DBString` 查看最近决策，不存档、不广播 |
| [pal_base_terminal.lua](../scripts/components/pal_base_terminal.lua)、[defense.lua](../scripts/palcraft/defense.lua) | 按营地权限、名额、物资和目标合法性分配，选中后才预约工单；守营独立指派，个体不能把护主评分当作集火授权 |
| [pal_worker.lua](../scripts/components/pal_worker.lua)、[pal_rest.lua](../scripts/components/pal_rest.lua) | 通过 `CanRest → Reserve → Claim → Release` 区分观察、途中占位、真实入座与释放；过期或放弃只撤预约，不当作已睡。食槽仍负责真正进食和扣料 |
| [registry.lua](../scripts/palcraft/registry.lua)、[pal_society.lua](../scripts/components/pal_society.lua) | 共用食槽和休养设施索引，增删设施后失效；不缓存占用与权限。邀请资格查询 `MayInvite` 不消耗日限额，真正发起互动时才提交 |

### 决策与执行边界

1. **感知与记忆**：读取健康、饱食、主人指令、工作单、货物和同世界层已知目标。短期记忆只记录目标标识、观察时间、失败原因和重试条件。目标消失、换主、卸载或跨分片时作废；存档恢复以真实组件和在途记录为准，不用旧缓存恢复库存或授权。
2. **硬规则**：先处理不能行动的状态及强制中断，再按[守营](design/camp-and-events.md#base-defense)和[岗位约束](design/work-and-logistics.md#job-priority)限定候选。营地调度负责分配名额和订单，单宠大脑不能抢占别人的预约。强制撤回不等普通评分周期，也不解除冻结等状态限制。
3. **效用选择**：同档比较需求、适性、目标偏好、距离和切换代价。评分不占床、不扣材料、不发奖励。危险、权限失效与不可用位置不依靠负分排除，而是直接过滤。工作途中长时间无进展与休养寻路失败都会记入短期回避；固定收货箱被阻塞时保留货物，不能私自改投其他箱。
4. **行为树**：接收目标、目标对象或位置及指令来源。例如恢复目标可拆成“找可用温泉 → 申请位置 → 前往 → 进入休养”。失败先释放本次持有的临时预约，再尝试许可范围内的替代步骤或返回失败原因。未完成的动作可以取消，已装载的货物由组件保留。不得悄悄替换玩家明确指定的对象。
5. **状态图与组件**：行为树只发起动作请求。SG 处理预备、接触、收招及中断；组件在执行点重验任务身份、目标、范围与资源。生效前取消不结算，生效后中断不重发；多段动作按执行实例和击次去重。收到完成、失败或失效结果后，Brain 再决定续做或换目标。

### 与现有系统的关系

- 这是[六层动作管线](#实体动作管线)中 AI 行为层的细化，不替换 Motion Router、Bank、Build 或 FX，也不增加动作等级。组件既可提供感知数据，也可承担执行；不要求所有行为都经过动画才能更新数据。
- 服务端负责选择与结算。客户端只显示可见状态和必要原因，不发送评分表或让客户端决定收益。物品生成、经验和亲密度由各自权威模块处理，不能靠多个监听器重复发放。
- 常规评估间隔 0.5 秒，受击、战斗指令、喂食、冻结和解冻事件可提前唤醒大脑。复用营地设施索引，短期回避寻路失败的目标。现场与[离屏调度](BLUEPRINT.md#s14)只能有一方持有工作进度和提交权。

**排查伙伴为何停下**：在服务端查看 `inst.components.pal_worker.decision`。先看执行方式 `mode` 和原因 `reason`，再核对目标 `target`。例如 `wait / recall` 表示正在执行撤回，`recover / blocked` 表示必须恢复但没有可用目标。两者都不需要 `score`，缺少分数不代表评分失败。这里仅保留最近一次选择，不是所有候选的历史记录。

## 实体动作管线

**设计基准**：[蓝图 §24](BLUEPRINT.md#s24)。以下是目标职责与当前模块的对照，不代表各层已经完全解耦。文中的“方案”“动作名示例”是制作约定，不是新建的 Lua API、联机字段或已投产的资源。实现范围见[动作推进与验收](PLAN.md#motion-rollout)。

### 六层和三条数据流

```text
玩家指令 / AI 意图 ──→ SG（有效性、时间、取消）──→ 服务端玩法模块
                          │ 请求方案 ↑                 │ 结果
                          ↓         │                 ↓
                    Motion Router ──┘            表现事件 → FX
                         │       │                    ↑
                       Bank    Build ──────挂点和当前朝向┘
                         └──┬────┘
                        AnimState
```

1. **决策流**：[伙伴大脑](#companion-ai)、派工、指挥和受击反应共用意图入口。至少明确动作、目标或地面点、任务或技能身份。目标失效不能悄悄换人；AI 重新选择必须产生新意图。具体仇恨、技能资格和物资规则仍由各玩法模块持有。
2. **播放流**：SG 以逻辑动作查询 Motion Router。路由选取合法的原生片段、同库增量或完整演出；播放器分别读取 Bank 和 Build。切换玩家指令不触发资源编译；换皮不新建世界伙伴；不同皮肤共用动作前必须通过部件兼容检查。
3. **事件流**：SG 推进到预备、接触、恢复或中断时通知表现层。预备只允许提示。近战或劳动在有效接触时核验，投射物区分发射和抵达，玩法模块确认有效结果后才派发成功反馈；失败撤预警，不播放成功冲击。客户端可以不显示次要装饰，不得以灯光、动画结束、声音或画廊回调触发第二次结算。

| 层 | 现有入口 | 维护边界 |
|---|---|---|
| AI 行为 | `brains/pc_grassgekkobrain.lua`、`pal_worker`、`skill_cast`、`gardening` | 决定做什么、对谁做、何时改令。不得写死某张皮肤或某段动画 |
| 动作状态图 SG | `SGpc_grassgekko`、`motion_timeline`、`motion_dash` | 持有这次动作、有效目标、节拍与未提交回调；接触委托玩法组件，负责恢复控制和清场 |
| 动作选择 Motion Router | [motion_router.lua](../scripts/palcraft/motion_router.lua) | 按可见形态、技能、逻辑意图和在库资源选择动作。`Work`、`CastAction`、`TradeAction` 和 `Resolve` 只读数据，不触碰实体、计时器或库存。`animations.lua` 适配调用与实际播放 |
| 动作资源 Bank | [motion_bank.lua](../scripts/palcraft/motion_bank.lua)、`native_catalog`、`motion_catalog` | 只提供原生片段、增量、完整演出的片段名、朝向、有效帧、前后段和时钟。按当前 Build 查可用增量，不按动作名猜测 |
| 外观资源 Build | `appearance.VisualForm/Resolve`、`native_rig`、`motion_slots`、`motion_assets` | 解析可见分支、皮肤、倍率、层显隐和挂件；同一解析服务世界、头像、C01 与画廊 |
| 表现 FX | `motion_effects`、`evolution_scene`、`pc_fx_myth`、`fx_lifecycle`、`audio` | 只负责可见与可听反馈，按持有者和阶段回收。地面半径、命中目标取自玩法数据，不反向修改玩法 |

**共用路线。** `animations.Route(inst, action, skill)` 把当前意图交给 Router；返回 `action/name`（逻辑动作和播放名）、`bank/build/facings`、`clip/clock`（显示和结算节拍）、`pre/post`、`prepare/recover`、`level/source/fallback` 及目标和效果语义。进入操作时解析一次并交给 SG；输入改变时中断旧操作，不按当前画面反推工作。UI 与巡礼沿用相同查询，不写入技能资格。原生和临时两向状态由 `Prepare/Play/Restore` 与外观适配器装配，纯查询不能切 Bank。

`level` 只表示 L0–L3 制作选择。实际 `source` 记录原生片段、已登记增量、完整演出或现有手绘成品。未接入的形态写明 `fallback="painted"`，不按目标分级冒充已交付。L3 进化复用当前身体，揭幕时只切换当时可见的外观；光效不可用也不能提前或重复结算。

### 选择与回退

每项动作先登记一行：**物种 / 可见分支 / 逻辑动作或技能 / L0–L3 / Bank / 起手、核心、收尾 / 方向 / Build 支持的符号与索引 / 接触与恢复标记 / FX / 回退与退出**。登记信息可分布在现有目录与 Lua 表中；不要增加一套进度数据库。动作标识不写入长期存档。

| 决策 | 必须满足 | 失败时 |
|---|---|---|
| L0 直接复用 | 原生片段存在，动作语义、受力部位、所需方向和接触都成立 | 名字相近不算兼容；兔子受击不能代替攻击，草蜥蜴断尾不能代替攻击 |
| L1 附加表现 | 姿势已经正确，缺少的只是武器反馈、元素、治疗、声响或预警 | 次要特效缺失时可保留原动作；不能给玩家画出与判定相反的危险区 |
| L2 同库增量 | 原生起手、核心接缝和收招可用同一个 Bank 与兼容 Build 表达；变体都有握点和对应索引 | 只对已登记的形态启用；缺皮肤或方向时选语义正确的专用替代，不能硬播别的分支 |
| L3 完整演出 | 完整节奏或剪影不可拆，进入和退出契约、手绘来源、各阶段时钟均明确 | 优先同库完整原创片段；确需临时独立 Bank 才切换，必须能恢复 |

**制作选最低适用等级，运行时按登记顺序选方案。** 制作时从 L0 的语义、方向和接触要求查缺口，不用成本最高的资源抢占更适合的姿势。运行时先由玩法模块验证资格，路由按“该形态的主方案 → 明确列出的兼容备选”依次取第一个满足条件者；绝不按 L3、L2、L1、L0 从高到低盲选。回退只改表现，不跨分支借皮、不增加或取消技能资格，也不能因某个特效未载入而提前命中。

例：同一牛的负重移动始终走 L0，即使它有冲锋片段也不能拿来演跑步。铁角没有兼容冲锋核心时，只能用本分支获准的原生发力与反馈；不借商队的手绘冲锋。没有安全的演示时 C01 显示“无独立动作”或静态说明；实际世界动作缺少必要接触定义时阻断交付，不能以假姿势或虚构结果掩盖。

### 同 Bank 补片段

Bank 是动作命名空间，不等于某个 ZIP。Build 是符号和图集的对应关系，不等于动作。**同 Bank 不代表同一套部件天然兼容。**

1. 先确定原生 Bank、逻辑动作、原生朝向和所有拟支持的 Build。从本机只读参考中核对部件名、帧索引及持续范围、局部原点、层名、方向和工具锚点。新建原创 RGBA 部件，不把官方图像、其他模组代码、动画或贴图打进发行包。
2. 只为缺失部分编写动作。新名采用 `pc_<物种或共享族>_<动作>`，按需添加分支或阶段。本轮为 `pc_pigman_chop`、`pc_pigman_foreman_chop`。同一 Bank 内不得与原版、其它模组或自身已有名字和方向冲突。不要重定义 `atk`、`walk_loop`、`idle`；不同 Bank 不能仅靠同名互换片段。 **片段名和符号名必须分开处理**：复用原生部件时保留其实际符号名与索引，例如 `beefalo_body`，否则动画找不到它。新增的局部工具、特效挂点和整身演出使用项目专属符号，例如 `pc_chop_body`，不得借用通用 `body/head` 覆盖其他角色。已有合法挂点（如 `swap_saddle`）仍按协议挂接，不改名。
3. 将兼容的补充轨道编为 `anim_only`，根 Bank 指向要扩展的原生库，动作只引用现有部件或明确登记的独立工具、核心姿势符号。皮肤独立编为 `build_only`。把依赖注册给模组与伙伴预制体，确保服务端、客户端、洞穴和未生成该物种时的 UI 都能访问。**不对野生同物种全局替换 Build 或 SG。**
4. 由 SG 经路由衔接 `原生准备 → pc_* 核心 → 原生恢复`。用单段完成事件处理单段，用队列完成事件或明确的阶段标记处理多段；不要在准备段刚播完时误判整招结束。起手末帧与核心首帧、核心末帧与收招首帧都要核对脚底、身体朝向、工具握点、遮挡和速度。同库但需要在段间重绑外观的动作也不能盲目排队。
5. **部件增量与整身增量是两种制作方式，不是第五个等级。** 方式 A 优先直接驱动现有部件，新增核心属于 L2，完整原创长动作也可以属于 L3。方式 B 用于确需重画剪影的局部核心或完整手绘演出：用专属符号引用对应外观的原创帧，切换时仅接管本角色的指定层，核准第一帧、最后一帧、方向与可见高度。重命名 Bank 无法把单张主体变成有头、角、四肢和尾针的原生结构。无法同库兼容时才使用已批准的临时独立 Bank，明确中断恢复。两种方式都不复制角色叠在原实体上。 本轮[猪人伐木](design/asset-inventory.md#pigman-chop)复用原生准备和恢复，在同一 Bank 的中段使用既有完整姿势画格。独立修订条只改基础猪的第 7–9 格（从零计）。核心 30 帧、30 FPS，首次接触 F15；准备和恢复从本次工期预算中等额划出，不另加工时。
6. 分层变更的最小重建范围：改外观只重编相关 Build；改发力只重编相应增量并核对标记；改元素只重编对应 FX；改 AI 不编图。只有部件协议本身变化时才联动检查引用它的所有形态、片段和附件。

### 生命周期与结算

| 节点 | SG 与服务端 | 客户端与表现 |
|---|---|---|
| 进入 | 记录本次动作和目标，校验距离、权限、岗位、战斗资格和所需物品；创建可取消的上下文 | 选首段、朝向和正确 Build，清上次动作独占的临时覆盖 |
| 预备 | 目标仅按技能定义跟踪或锁点。预约不等于成功，也不预支命中产出 | 在预警时间显示方向与范围；发力声可领先触点，不能据此判命中 |
| 接触 | `workImpact/attackImpact/castImpact` 分送工种、攻击或战技逻辑。以本次动作、目标、击次去重。投射物分开发射与到达；多段按各拍重验 | 成功后才发命中、落物、树木反应或治疗反馈；主命中和副目标分档 |
| 恢复 | 显式标记可移动、可接下一指令。未完成的合法后续击由本次动作持有；禁止因释放控制重复提交 | 人物可先回待机，已经产生的合法余辉等自身播完，不为装饰锁住玩家 |
| 中断 / 离场 | 取消未提交的延迟击、预约与突进，清速度覆盖，恢复临时状态。已提交的击次不撤销、不补发 | 撤预警、停循环音，解绑监听和临时附件；恢复当前应有的朝向、倍率、皮肤与货物，不能复活死亡姿势 |

**时间只换算一次。** 服务端 SG 使用游戏时钟，物理动画按自身 FPS 播放。逻辑接触前后分别映射到可见片段的接触点与收招点；累计帧包括已经入队的前摇，切入主片时扣掉前摇帧数。例：名义 40 FPS 的第 16 个帧间隔是 0.4 秒，在 30 Hz 下对应 12 个游戏时钟间隔，不是同一编号的第 16 个游戏 tick。变速、慢动作回看和录屏采样不改变判定。不能把所有物种的命中统一写死在第 12 帧，也不能用 `animover` 代替业务接触。 `skill_cast.HitBeats` 优先使用有效的 `hit_beats`；炽焰连袭第二拍取显式延迟 0.20 秒，而非备用的 `hit_interval`。多段技能的权重分配同一次技能的伤害预算，不生成多份冷却。

**多次进入和退出必须幂等。** 迟到回调先确认实体有效且仍属于本次动作；不能只依赖 `onexit`，收球或隐藏可能直接停止状态图。处理改令、受击、死亡、冰冻、入睡、实体休眠、`enterlimbo`、移除及重新出现。恢复依据最新外观和库存重新解析，而非回写进场时的陈旧快照。受击闪色、进化亮色和阵营底色各用独立具名层；卸载只清自己持有的层。装备、岗位工具和背货互不覆盖。

**区分提交点。** 预备提示不付费。一次有效施放只提交一次冷却，伤害、治疗、强化或物资产出按各自规则发生。发射不等于命中：到达时还要检查目标，同一击不在两处扣血；多击技能按动作、对象和击次去重，不因中断重复扣费或无条件退还已提交的冷却。持续治疗不按画面每帧重选目标。进化按服务器成功提交的记录揭幕，离屏生产只由账本提交。回营只恢复姿态和库存对应的货物。详情页、技能排演、静态合成都不能给玩家存档授招或装卸物品，独立演示存档内的真实操作应另行标明。

**投射物与命中反馈。** [技能入口](../scripts/palcraft/pal_skills.lua)提交一次冷却后，由 [skill_cast.DispatchProjectile](../scripts/palcraft/skill_cast.lua)按释放时距离安排服务端到达任务（0.18 秒 + 每单位 0.014 秒，最高 0.32 秒）。`pal_projectile_launched` 只驱动飞行装饰，`pc_fx_projectile` 不持有结算回调。施法者或目标死亡、休眠、收起、移除时撤销任务；到达时复核目标、归属、装备和施法资格。仅真实命中的 `pal_skill_hit` 可触发命中反馈、蛛网协作与冰雷追踪。`pal_skill_used` 只表示已释放，主目标拒绝攻击不产生成功冲击。多击技能仍按每一击单独核验。视觉缺失和提前回收不得改变结算。

## 原生 2D 解耦与 40 FPS 世界 FX

L0 保留原生片段时钟。自制招牌与独立世界 FX 采用 40 FPS；手绘格数、编码帧数、游戏计时和录像采样分别记录。表现强度按动作语义、距离和同屏预算决定，不按 L0–L3 自动放大。基础攻击和劳作只在有效接触处保留少量局部材料反馈。详见[视觉标准](design/visual-and-ui.md#dst-combat-readability)和[效果清单](design/asset-inventory.md#fx-inventory)。

**渲染初始化。** 联网可见实体在 `SetPristine()` 和客户端提前返回前声明全部网络字段，并完成适用的朝向、地面方向、层级、排序、Bloom、LightOverride 和 Light 组件配置。纯装饰层只在非专服创建，首次播放前完成配置。仅用原版 `shaders/anim.ksh`；镜像用 `AnimState:SetScale(-1, 1)`，不对 Transform 施加负缩放。按物种与片段选择两面、四面或六面等真实支持的朝向，不能把一张侧面图当成六面素材。

**运行时接口。** `motion_effects.Resolve(cue)` 返回 `{bank,build,clip,opts}` 列表，输入沿用 `pal_motion_cue={id,clip,skill,target,frame}`。`OnCue` 保留 `pc_motion_fx` 身体挂点和 `trees.Impact`，战技按需组合地面、主体和非对称散射。普攻和劳作不使用这些魔法层；群攻副目标只做轻量属性反馈，连击末段另给重音。蓄力与护盾的循环环通过 `opts.attach=owner`、`entity:SetParent(owner.entity)` 和局部 `(0,0,0)` 跟随伙伴移动转身，主人死亡、休眠或移除即清理。有效目标的地面冲击固定 `(tx,0,tz)`；非地面冲击沿目标朝攻击者的单位向量偏移 `min(1.4, radius×0.85)`，高度由目标半径与体型标签决定，限制在基准上方 0.25～1.15，不随机跳高，缺半径固定回退 0.5，重合位置回退朝向。重击首段和投射物到达复用同一表面接触规则；无目标仍回退前方 `0.65 × 体型` 单位。斩击与前向散射按攻击向量旋转；small/medium/large/boss 尺度为 0.7/1/1.35/1.75，并乘成长尺度；非接触主体垂直锚点为 0.04/0.12/0.24/0.4，地面为零，散射按材料和接触强度分档。无世界、客户端、缺少生成器、失败生成和休眠实体安全退化。
**几何与时钟。** `skill_area.lua` 定义候选区域。服务端仍先纳入主目标，再查询以目标为心的圆盘；寒流吐息与向前的 90° 扇形相交，启迪光束与向前半宽 1 的带相交。坐标重合回退圆形，友方取施法者为心。蜂蜜急救筛选最低血量占比，生命绽放只在发招时选定受术者，并非站在圈内就不断选人。原生动作缺失 windup 时仅为技能提升合成的预备拍，不重写命中帧或损耗。

`area_preview.lua` 在地面代理 pristine 前声明技能序号与两个实体引用。客户端按引用跟随目标，只创建一个无 Network 的本地地贴。轮廓由 `tools/export_aim_tracks.lua` 从同一几何导出，`tools/build_fx.py --scatter-animation-only` 编为 `pc_fx_scatter` 的三个定帧片段。每帧 32 笔，距离间隔 1/8 世界单位，显示为近似值，判定不量化。命中、打空、施法中断、死亡、入睡、收球及实体离场清理；不为每个顶点复制实体，不使用额外着色器。

**成长与演示。** `pal_growth` 校验扣料后，`evolution_scene.Prepare` 只延缓外观；成长、技能、驮包和收藏按服务器结果提交。`Play` 依据成长记录的 `rift_affinity` 选择普通或裂隙时钟。`pal_evolution_started → pal_evolution_revealed → pal_evolution_finished` 是表现事件，不是三次结算。无法开场时可直接发送结果，演出中断时按已提交状态恢复，实体已移除时不能依赖结束通知做存档。附着光束随换形重新补偿缩放，颜色分键清理。C01 按位演示，不调用战斗、学习或消费函数。

**生命周期。** `pc_fx_myth.lua` 区分联网代理和客户端可见层。`fx_budget.lua` 限制并发散射、灯光、连线、声音与震屏；本地池最多保留 32 个实体。复用前清理父子关系、染色、方向、图层、播放状态和任务；`animover` 跳过已回池的实体，派发中被取消的监听再次执行前要检查有效性与所有者。一次性效果使用真实片长，安全超时严格大于片长。蓄力按 `pre → loop → pst` 幂等收束，已经生效的护盾按真实状态而非下一次普通动作清除。

`pc_fx_status` 也在 `pc_fx_myth.lua` 注册，按受术者与状态键去重复用减速、破甲、标记和持续治疗覆盖层，由真实状态剩余时长刷新，**不套用 6 秒战斗光环上限**；目标睡眠、死亡、离场或状态到期清理。父节点挂接保留局部零偏移，`parentScale` 补偿父级成长/体型缩放，避免挂接层被重复放大。前进震波逐段和沿途采样可通行地面，遇海洋/断崖取消后续段。炽焰连袭按技能表的两拍命中（42% / 58%，相隔 0.20 秒）逐拍播放命中 FX/音效，第二拍仍重验目标，中断取消未提交回调，不在首拍提前结算两次。

`motion_effects.Vocals` 已覆盖 **27/27 物种**并核对官方原生事件，四种猎犬共用原生猎犬表；物种发力声与武器/元素声分轨，经预算合并密集重复音。待机鸣声仍按 18–30 秒、清醒饱食且无工作/战斗的门控播放，劳作不滥用战斗发力声。

**边界与成本。** `motion_effects` 将地面、发光、斩击和散射效果交给 `pc_fx_myth.lua` 内对应实体的 `ConfigureFX`，只允许登记的 Bank、Build、片段和选项。装饰实体不可用或配置失败时放弃该效果，不改投射物、命中、消耗或冷却。地面冲击使用 `OnGround` 和背景排序；命中闪光、阵营底色与进化脉冲分键管理。纯装饰 FX 不提供生存照明，不改变物理碰撞；专服不创建只用于渲染的子实体。优先保证预警、角色剪影与有效命中可读，资源紧张时先减少重复灯光、尾迹和次要音效。

<a id="dst-reference-patterns"></a>

### 动作与外观的参考依据

以下只记录接口和设计依据，不引入外部作品的贴图、动作包或代码。Lua 注册 `Asset("ANIM", ...)` 本身不能证明是纯动作包，必须区分资源成员和实际使用的 Bank。

| 来源 | 可核对的事实 | 对本项目的含义 |
|---|---|---|
| 官方 `prefabs/beefalo.lua` | `beefalo_basic`、`beefalo_actions`、`beefalo_actions_domestic`、`beefalo_actions_quirky` 等动作包共享 `beefalo`；外观另有 `beefalo_build` | 按动作族组织资源，避免每换一次皮肤就复制走跑 |
| FunctionalMedal 的 `medal_beeguard.lua` | 普通与炸毛状态选择不同 Build，运行时选择 `bee_guard` | 换外观不等于换动作，不能仅由文件名推断其 ZIP 类型 |
| ReForged 的 `forge_assets.lua` | `lavaarena_peghook_cultist_actions` 给 `peghook` 补 `castspell`；`lavaarena_boaron_undead_actions` 给 `boaron` 补 `spawn_undead` | 只交付新增片段；项目新增名必须有命名空间 |
| Uncompromising Mode 的 `SGmagmahound.lua` | `clayhound` 上先用 `atk_pre`，再接 `magmaanims` 中的 `atk_magma`；第 14 游戏帧响声、16 帧攻击，结束按状态收招 | 复用首尾，新增核心；借鉴顺序，不复制帧数作为通用规则 |
| [Wuzzy 机制拆解](design/visual-and-ui.md#wuzzy-presentation) | 蜂种共用动作库，拟态换局部件，踩踏另有动作资源，治疗光与弹道独立 | 角色皮肤、动作片段、状态图和职业效果分离 |

#### FX：复制触发与状态，装饰在客户端展开

官方 `scripts/prefabs/fx.lua` 的 `MakeFx` **仍创建含 `Network` 的 proxy**；非专服端下一调度帧用 `SetFromProxy` 定位不联网的可见实体，播放音画，结束后回收（带 Follower 的直接移除）。`ClientSleepableEntityPool` 复用可见层，`EntityPool` 复用 proxy；所以它减少可见层复制与分配，不能称为零网络流量。`FunctionalMedal/scripts/prefabs/medal_fx.lua` 与 `scripts/medal_defs/medal_fx_defs.lua` 也把 bank/build、音效延迟、Bloom 与回收声明分离。

| 路径 | 采用边界 | 同步与生命周期 |
|---|---|---|
| 纯本地 FX | 碎屑、命中火星、飞行尾迹、装饰环；不参与碰撞、伤害、照明生存判定 | 客户端 `CreateEntity`，无 `AddNetwork`，`FX/NOCLICK`、`persists=false`；在 `not TheNet:IsDedicated()` 路径生成，动画结束或超时回收 |
| 既有实体上的表现事件 | 高频接触一次携带类型、位置/朝向、种子及序号，客户端展开多层 `pc_*` | 每次接触 O(1) 通知，不逐粒子/逐帧发包，不新增每粒子的复制实体。短促装饰可丢弃过期事件；连续同值 netvar 可能合并，须有界批次/序号，不能当可靠事件队列 |
| 联网实体或持有者持续状态 | 真实投射物、持续伤害区、护盾起止、所有观察者必须看到的危险预警 | 服务端权威；用阶段、位置/半径、起止时刻恢复当前状态，支持晚加入与重新进视野。纯事件不能替代持续状态；装饰子层仍可本地展开 |

客户端门控不等于取消联网：`UncompromisingMode/scripts/prefabs/hooded_forest_rubble.lua` 是联网载体配确定性本地碎石，`scripts/prefabs/wathom_heartbeat_ringfx.lua` 才是无 Network 的地面环；`ReForged/scripts/_common_equipment_functions.lua` 的 `CreateTail` 无 Network，由投射物 `_hastail` 开启客户端尾迹。`scripts/_common_functions.lua` 的 `CreateFXNetwork` 与 `scripts/components/fxnetwork_replica.lua` 展示 dirty 事件建/撤 FX 的思路，但含跟踪及重连 TODO，不整套照搬。

大规模注册与运行成本分开：`UncompromisingMode/modmain.lua` 从 `scripts/uncompromising_prefabs.lua` 集中登记 prefab，再按 `init/` 模块安装挂钩；本项目沿用依赖清单、通用构造与客户端/主模拟分界，不因登记数多而给每个实体增加常驻轮询。`motion_effects` 仍在主模拟创建联网代理，三层装饰由客户端及本地池展开；`fx_budget.lua` 已约束表现总量，基于既有伙伴的事件批次仍待实现。20 宠驻守、3 宠随行沿用蓝图编制；后续验收视口内活跃装饰、Light、声音、池容量和网络包数，超预算优先保留预警与主体。休眠/离场停止更新，60 FPS 仍是待测目标，零粒子复制不能保证帧率。

#### 状态图：预警、接触、回收共享权威时间线

- **先可读，再命中。** `UncompromisingMode/scripts/stategraphs/SGmoonmaw_dragonfly.lua` 将三次踩地与声效放在独立 `TimeEvent`；`ReForged/scripts/stategraphs/SGboarrior.lua` 的重砸区分先导声、接触和后续地裂。官方 `scripts/stategraphs/SGdeerclops.lua` 裂隙冰枪先锁定落点并生成 ping，稍后才发射。沿用项目接触标记，预备阶段显示范围/方向，接触时重验目标后结算一次并派发表现，恢复段允许回到移动；SG 的 `FRAMES` 与 40 FPS 资源采样时钟分别换算。
- **位移与中断成对收束。** `UncompromisingMode/scripts/stategraphs/SGhoodedwidow.lua` 展示跳跃与落地分段；安全退出以官方 `scripts/stategraphs/SGbearger.lua` 的碰撞恢复、`ClearMotorVelOverride` 和 `Physics:Stop` 为基准。项目同时清普通 `SetMotorVel`，中断取消未提交的延迟任务、关闭循环音/蓄力、恢复朝向模式和倍率。三段前进震波沿合法地面展开；若含判定则共享本次施法命中集合，现有纯视觉波段不重复结算或追加蓝图外伤害，禁止复制角色作半透明残影。
- **持续与短停顿有边界。** 官方 `scripts/stategraphs/SGwarg.lua` 用 `pre/loop/pst`、共享 targets 和退出分支管理喷吐，`scripts/stategraphs/SGwilson.lua` 的 `combat_lunge` 在退出时撤销 Bloom/加色及临时物理修改；`parry_hit` 的短状态锁定不是全局慢放。本项目冲击停顿遵循已定关键帧，不暂停服务器时钟、伤害或冷却。此快照没有独立 `SGbearger_mutated.lua`、`SGdeerclops_mutated.lua`、`SGwarg_mutated.lua`，裂隙逻辑位于上述共用 SG。

#### HUD：状态增量与本地动画分开

- `ReForged/scripts/components/pethealthbars.lua` 从生命变化生成客户端 dirty 事件，`scripts/widgets/debuff_display.lua` 复用状态图标并在换目标时解绑；`scripts/forge_ui.lua` 扩展官方队友徽章，`scripts/forge_main.lua` 连接宠物血条与装备充能显示。UM `scripts/widgets/ampbadge.lua` 也从 dirty 缓存数值，但仍逐帧写文字；本项目只在值变化时改控件。**不把 ReForged 整串宠物数据的 net_string 同步推广到 20 宠**：热路径仅传量化生命、状态枚举/位集与技能起止信息；大面板继续按需快照，静态名称/外观不随生命重发。
- netvar 在 `SetPristine()` 前声明，客户端读取 replica/网络字段；绑定时先读当前值，dirty 只刷新对应槽位。换宠、移除、销毁均解绑，主机本地更新另有明确入口。`FunctionalMedal/scripts/widgets/medal_buff_panel.lua` 预建最多 15 行、折叠限显 2 行、本地每秒倒计时并在服务器暂停时停表；本项目只保留三宠稳定槽位，以服务端剩余时长建立客户端计时锚点再插值，不直接相减两端 `GetTime`，暂停/重连校正，到点不自判技能可用。
- `combat_replication.IsPaused()` 在主模拟与专服只读取 `TheNet:IsServerPaused()`，忽略专服前端的 `IsPaused()`；客户端另检查本地暂停。HUD 与复制任务复用此入口，真实服务器暂停仍停表。
- 官方 `scripts/widgets/redux/skilltreewidget.lua` 管面板层级与说明，`skilltreebuilder.lua` 管按钮状态、焦点和短命 `UIAnim`。沿用这个边界：数据适配不操纵玩法，控件负责状态映射与动画回收；勋章的拖动坐标/折叠偏好留在本地，隐藏时停止装饰更新。字体、展示与战斗层级采用[视觉对照标准](design/visual-and-ui.md#dst-ui-reference)。


## 调度与资源

驻守上限为 `4/8/12/16/20`，随行上限为 `1/1/2/3/3`。监工台两秒派工、十二秒刷新候选；工作有预约、超时、成熟度和禁伐检查。基地作业使用独立货舱，跟着拾荒的产物直接进入可打开的随身驮包；驮包禁止嵌套容器和球袋。Lv.12 多分支物种等待玩家选择，单分支物种可自然进化。

60 世界单位是营地或工人离屏资格检查距离，单位不是地皮。单宠可见性另用 50 世界单位唤醒、68 世界单位休眠的迟滞环；距离不能单独替代引擎睡眠与安全条件。监工台每 0.5 天按近三天实测产出 ×0.85 暂记；每半日按伙伴去重口粮，并校验仓库底线、中转 `max-min`、采运双宠与真实林矿余量。回营重新验证后收集真实掉落并提交，失败回滚口粮和库存，不重复采集资源。

原生 `LongUpdate` 不运行普通周期任务。醒着的伙伴按 5 秒步长推进饱食并调用真实食槽；睡着的伙伴只走监工台离屏结算，避免双扣。监工台的 `LongUpdate` 同步移动结算起点并累计半日，保持后续普通时钟和回营提交不重复计时。工作与战斗模式切换缩小驮包时先关闭箱窗、掉出超额物品，再在 `WidgetSetup` 解锁属性期间更新原版容器容量；熔炉的物品白名单只在容器布局初始化时设置。

伙伴同时拥有工作 `inventory` 与随身 `container`。原版物品移除入口优先选择 `inventory`，因此 `pal_companion` 根据真实槽位将驮包物品的移除转给 `container`，覆盖丢弃、拆栈、腐烂和实体移除，避免留下隐藏槽位或丢货。工作货物继续使用原版库存路径。

`tools/dst_e2e.sh` 通过 FIFO 加载 `tools/blueprint_e2e_check.lua`，仅使用 `/tmp/palcraft-dst-qa` 的离线小世界，拒绝复用已有目录，退出时终止专服并删除存档，保留外部日志。专服断言不代表真实客户端或洞穴验收完成；`tools/package.sh` 独立生成源码包，不隐式执行测试。

`tools/camp_soak.py --days 20 --speed 64 --retill` 单独使用隔离世界验证两名控制实体、自然昼夜与冷重启。`--retill` 允许在空穴消失后人工重翻。测试实体没有真实网络会话，专服脚本只截取发给自身测试 ID 的消息。客户端快照中的仓装选择必须同时带本营 ID、仓库持久 ID、物品类型和服务端 GUID，提交时重验距离、主人、底线、在途和箱内原物，不能拿别人的授权仓当换装背包。

## 图鉴记录

`pal_society` 在 v4 存档中保留 `species_seen` 布尔表，另存 `collection[userid][species]` 的拥有、已进化、分支及特殊变异标记。写入通过 `pal_world_loop.RememberCompanion` 合并，读取旧档时以有效实体、球和收藏箱中的记录补录。营地快照仅包含当前玩家的收藏。预览由客户端切换，不发送写入请求。

## 经营升级

`palcraft/camp_progress.lua` 归集监工台本级的种植地块、伙伴实际获得的物品种类、入仓和食槽、厨房、冶炼或制板事件。`UpgradeQuote` 分开计算经营和讨伐报价。客户端只传路线与目标等级；服务端重新核验身份、等级、街区、成果与材料，再走原有仓库扣款。v4 存档的可选字段 `industry` 和 `supply_days` 缺失时不降级，不补造旧记录。现阶段按物品种类聚合，不承诺跨混堆逐件追溯。详见[实施范围](PLAN.md#veteran-review)。

<a id="ui-studio"></a>
## UI 实机工作台

从仓库根目录运行 `python3 tools/ui_studio.py --watch`，或用 `python3 tools/ui_studio.py profile growth` 单次重拍指定页面。工作台复用 `tools/game_review_qa.py` 的 Linux 本机环境、游戏安装、独立静音存档和 Xvfb :93，不要与正式截图流程同时运行。按 Ctrl+C 停止，`--idle 900` 指定空闲多少秒后释放客户端和专服；文件监听继续运行。

工作台把本地可信 UI 源码和测试存档的快照交给原版客户端，替换预览模块的网络请求，不回写正式存档。无装备、待孵化、空列表和升级样例有明确模拟标识，Lv.1 猎犬与同职伙伴、背包技能书、花圃与警报来自独立测试世界，不是玩法验证。修改 `tools/ui_studio.py` 中 MODULES 列出的 Lua 模块可热更新；修改已打包的 UI 图集或字符串表会重启测试客户端。其他脚本需手动重启，原画修改要先打包。

静态页面发布到 `/srv/pal-craft-preview/game-review/studio/`，保留每个场景最近两张不同截图供对比；不覆盖正式画廊图片。浏览器不能执行游戏命令。

### 运行要求

当前实现面向项目的 Linux 测试机，不是面向玩家的通用启动器。需要 Python 3、Pillow、Lua 5.1 的 `luac`、Xvfb、xdotool、scrot、PipeWire 的 `pw-dump` 和可用的 Steam 客户端及专服程序。游戏安装路径可用 `DST_DIR` 覆盖，`mods/pal-craft` 须指向当前仓库。启动器要有切换用户和读取 QA 进程音频路由的权限。换机器先检查 `tools/game_review_qa.py` 中的运行用户、UID、静音设备、显示器及本机端口 11018，以及工作台发布目录和静态站点映射。

单次和持续运行共用独立的 QA 存档，禁止复用玩家世界。启动后两次审计音频，拒绝物理 ALSA 或非空输出路由。空闲时短暂停顿测试进程以降低渲染开销。默认 15 分钟后关闭游戏，下一次编辑需要冷启动。更改监听器本身后需重启。持续运行可使用 `tmux new-session -s pal-ui 'python3 -u tools/ui_studio.py --watch'`，在该窗口按 Ctrl+C 正常退出。

### 场景与校验

已有画廊时，`python3 tools/ui_studio.py --watch --standby` 仅启动监听器，首次改动再唤醒客户端，不会因为重启监听服务替换对比画面。

| 场景名 | 内容 |
|---|---|
| `profile talent young growth evolved branches mentor gear gear_store skills medals` | 详情、天赋、幼年技能锁、进化前后、分支条件、同职对比、无装备与授权仓换装、换招、勋章 |
| `nursery pair archive vein` | 孵化中、选择双亲、收藏箱、矿脉 |
| `base summary upgrade jobs roles areas` | 营地、离营摘要、升级、派工、选工种、选区域 |
| `garden defense defense_active battle_stock` | 实际花谱、守点、真实警报与战备耗材快照 |
| `warehouse warehouse2 empty limits preset` | 仓库首页、翻页、空仓、仓库设置、备货预设 |
| `bosses wanderers tribute encyclopedia` | 讨伐录、访客、贡箱、图鉴 |

浏览器每 3 秒读取场景清单。前后对比按图片内容区分，背景动态、角色排序和存档差异也会被记录。页面地址可追加 `#growth` 等场景名。要发布正式画廊，仍需单独执行实机截图审计流程。

运行 `python3 tools/test_ui_studio.py` 检查依赖选择、Lua 编译和失败时保留旧图；该测试不启动游戏。`lua tools/ui_preview.lua` 仅导出离线模拟控件树，适合排查坐标，不用于生成工作台截图。

若页面停止刷新，先查看监听终端及 `.tmp/ui-studio-qa/` 日志，检查客户端是否收到 `SHOT_POLL_READY`。Lua 语法错误时修正对应源文件并保存。如果提示 QA 目录或显示器被占用，先确认之前的会话归属，不要删除正在使用的存档或结束桌面 Steam。

### 录制伙伴动作

QA 客户端用 `client_audio_null.c` 选择 FMOD 的无设备混音后端，启动时在独立存档目录编译并仅对该客户端注入；保留 SDL dummy、ALSA null 与断开的 Pulse/PipeWire 配置，不改变其他应用或系统音量。`tools/game_review_refresh.py` 每 0.5 秒调用 `qa.audio()`，三项实际路由指标必须为零；成功或异常均执行 `qa.stop()` 并核对零 DST/Xvfb 残留。当前引擎的 `-nosound` 会在音效库加载阶段崩溃，不能替代这个后端。

图形客户端默认 `PALCRAFT_QA_RENDERER=auto`。优先用 `vglrun -d egl0 -c proxy` 把显卡离屏画面送回 QA 的 Xvfb，找不到时回退软件渲染。明确指定 `gpu` 时，探测失败或客户端实际 `GL_RENDERER` 仍是软件渲染会报错；`software` 则强制使用 CPU。需在测试用户下能访问 GPU、`glxinfo` 和 [VirtualGL](https://github.com/VirtualGL/virtualgl/releases)；可设置 `PALCRAFT_VGLRUN` 指向可执行文件，或将核验过 SHA-256 的官方 amd64 deb 解包至 `.tmp/virtualgl`。只接受 `PALCRAFT_QA_GPU=egl0` 一类离屏设备名，不使用用户桌面。探测结果不能代替游戏实际日志；每轮记录真实渲染器和静音证据。不要在运行中替换加载中的 Lua、动作包或材质，正式验收需重新冷启动。

按[当前交付清单](PLAN.md#motion-delivery)确认加载条件并获准录制后，使用 `python3 tools/game_review_refresh.py --output <新目录>` 为正式画廊采集。不要覆盖旧原片。`tools/game_review_motion.lua` 组织基础动作，`tools/game_review_tour.lua` 编排成长、分支、特殊变异和技能；字幕和章节来自真实时间表。九组巡礼覆盖 27 种伙伴，每组三个位置与物种标签一致。每组必须保留片段、Bank、Build、朝向、可见姿势和实际演示动作的采集记录。对应工具接入与成片发布是两个不同的状态。

战斗和生活实录须保留真实位移、目标接触、收货或受术证据。训练靶、技能排演、独立元素样片及互斥分支并列展示须注明用途，不声称实际伤害、额外领悟或重复进化。基础动作与成长可分段录制，按原速合成。中途失败保留已录原片和上一版线上内容；旧录像不得作为新资源的验收结果。

### 实机与原画馆发布

`python3 tools/publish_game_review.py --prune --motion-source <新目录>/motion` 调用 `game_review_portal.py`，从完整采集目录与 `art_raw/` 构建门户。制作与发布分别授权；文档更新不触发录制或发布。

导航为 `index.html` → `animations.html` / `camp.html` / `ui.html` / `art.html`；原画再分为 `art/pets.html`、`art/buildings.html`、`art/fx.html`、`art/misc.html`，单伙伴与单建筑分别进入 `art/pet/<id>.html` 和 `art/building/<id>.html`。页面共用 `assets/gallery.css` / `gallery.js`，保留面包屑、上一级、返回总览和原图灯箱。`art/raw/` 原样复制 PNG 并核对内容哈希；`art/thumb/` 仅为入口网格生成轻量 WebP，详情页的手绘帧表直接使用完整 PNG。`assets/catalog.json` 保存精确数量、尺寸与来源。

从相邻空暂存目录构建，检查本地链接、章节、媒体、锚点、页面可达性和中文术语，再原子替换整棵目录。索引按内容哈希选活跃录像和海报，失败保留旧门户。清理只针对发布目录淘汰的文件，不删除源画或独立的录制证据。改变人物、技能、仪式或建筑后重拍所有受影响的巡礼、温泉、进化和营地 / 战斗等镜头，不能只改标题。

性能验收单列：同场景、镜头、角色数量和硬件对照主模拟与客户端开销，记录可见实体数、灯光、音效、网络负载、帧时间与回收情况。静音录屏、空渲染专服和离线合成都不能代替双客户端、洞穴与长期运行验收。
