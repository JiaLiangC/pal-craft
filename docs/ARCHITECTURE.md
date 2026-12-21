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

`pc_live_pet` 为 C01 当前伙伴创建单个 `UIAnim`，使用 `appearance.Resolve` 的实际 bank/build；“演示动作”依次选择可用签名、攻击、工作、行走和施法，攻击/施法配本地元素 FX，结束后锁回待机首帧。隐藏、换宠和销毁清理演示，加载失败回退静态头像；不生成世界实体或提交技能请求。中文界面统一称“特殊变异”，存档字段 `shiny` 与资源后缀 `_shiny` 保持兼容。

## 营地建筑交互与持续表现

Waves 15C–16B：`ui_motion.lua` 统一可取消的面板/按钮微动效；`audio.lua` 提供 tab/confirm/deny/unlock/evolve 五类 UI 声及 0/1/2 帧三层声音，退出/受击取消，营地按邻域限额。`music.lua` 对本地玩家触发官方 Boss 动态音乐，服从原版开关。HUD 主血条 0.14 秒追随，伤害底条延迟 0.20 秒后用 0.40 秒收束，状态徽标独立弹出；成长庆祝不改变成长结算。`flame_combo` 四拍为预备、42% 轻击、间隔、58% 重击，两次命中相隔 0.20 秒，服务端权威结算。

普通 chop/mine/dig/pick/tend/haul/fish/attack 只保留成功接触的少量碎屑/火星/水滴；禁止 ground/shock、glow、fountain、身体插槽光环及震屏。技能采用横向火浪、顶落雷电、内收暗影、放射冰刺、低矮呼吸治疗环和曲线斩弧；16 档 BILD Alpha 含真实零端点，八方向散射保留垂直重力。闪光通过已有 `colouradder` 独立键叠加并清理，技能震屏分 light/medium/heavy 三级并受预算限制。

独立营地 bank `anim/pc_camp_ambient.zip` 由 `tools/art/camp-fx.json` 的 15 个 40 FPS 片段与 `art_raw/camp_fx/` 的 16 张 PNG（含水滴）确定性编译，全部片段解码端点透明。Wave 18B 的三缕 `spa_steam*`、两缕 `chimney_smoke*` 和 `cool_mist` 独立错峰、非循环，中心与上下边缘逐帧严格上升、膨胀后溶至零 Alpha；温泉建筑只保留固定盆体与局部水纹。烟、炉光、巢光和交接碎屑不引用战斗 bank、不缩放整栋建筑。`asset_contracts.validate_camp_ambient` 校验原图、16 阶透明度、归档字节、全部原生帧和运行时 bank/clip。

`camp_state.lua` 声明设施类型、工作阶段、等级、昼夜、就绪状态及带序号/时间戳的交互事件；服务端从真实容器、工人和设施状态更新。`camp_hooks.lua` 包装既有生产、搬运、用餐、恢复与收藏入口，只在成功交互后发送表现；离屏虚拟账本不补演、不重复扣料。`camp_visuals.lua` 在非专服端展开火光、蒸汽、水纹、花瓣、运输连线与声音，处理 dirty、休眠、焚毁和移除清理。

原版箱子等没有营地网络字段的设施由专用 `pc_camp_fx.lua` 提供联网载体，通过父节点和 owner 字段跟随。载体 `persists=false`（不写存档），可随设施持续存活，**不受战斗 FX 的 6 秒上限约束**；owner 移除/烧毁即回收。`camp.Init` 的 Light、netvar 和客户端监听均在 `SetPristine()` 前建立；夜灯与夜光花卉同样在双方可执行的构造路径创建 Light/Bloom，再由昼夜状态控制，不能只在服务端初始化。

Wave 11A 的 **16 个固定地基、局部动画包**由 `tools/build_camp_anims.py` 和 `tools/art/camp-anims.json` 编译：11 个通用建筑/设施包（含补给箱）加监工台 Lv.1～5。静态 `body` 与掩膜 `body_local` 分离，火苗、蛋、符文、水面、粮食及垫子在局部变格，地基矩阵固定；保留 bank、五个 clip 名和交互接口，避免整体 ±1.5% Y 缩放。`build_world.py` 默认保留这些 ZIP，空暂存目录复制已认可版本，缺包明确报错并指向专用编译器；仅显式 `--force-legacy` 或 API 的 `force_legacy=True` 允许旧式重建。

## 美术物料强绑定契约 (Asset Binding Contract)

`tools/art/` 下的 `mvp-0.8.json`、`pack-0.9.json`、`pack-0.10.json`、`pack-tierc.json`、`flowers.json` 索引既有 179 张定稿；`fx-40fps.json` 登记 `art_raw/fx/` 的 23 张原创 FX 帧表，202 张是该阶段清单基线，后续手绘表另见[资源清单](design/asset-inventory.md#2-宠物全生命周期动作与外界交互资源22-类)。保留既有身份原画与 98 套伙伴外观的包名/接口，已升级包使用新手绘内容。完整基础重建先运行 `python3 tools/art_pipeline.py --output /tmp/pc-stage`，默认复制已认可的手绘伙伴/建筑 ZIP，再用各专用编译器更新所需增量；`tools/build_fx.py --output /tmp/pc-stage` 追加独立 FX。仅更新仓库 FX 时不重编伙伴。所有伙伴、建筑、球、装备和补给均绑定自定义 `pc_*` 资源，背包和配方必须引用所属 XML 中的真实纹理。

当前 **33 个纯整身 16-cel 手绘伙伴包**覆盖 **27/27 基础种 + 森林领班 + 5 个 Wave 11C 进化旗舰**：群猎头犬、灶火大厨、冰霜巡查员、商队头牛、圣蜜医蜂。Batch 4/5/6 分别补齐 5/5/4 个基础种；各核心动作按 4×4 独立原画注册，低频状态遵守绿档预算。`build_pets.HANDDRAWN_PACKS` 将这 33 包映射到各自专用编译器，新增五包指向 `build_handdrawn_evolved_flagships.py`；默认保留/复制原 ZIP，缺包报错，只有 `--force-legacy` 允许回退切骨。

Wave 19 的原生 rig 由 `appearance.NativeAssets` 显式预载，覆盖世界预制体、洞穴、客户端与 UI。牛使用六面 `beefalo` / `beefalo_build`，基础/幼崽/不变之石始终覆盖 `pc_beefalo_skin`，进化覆盖 `pc_beefalo_caravan_skin` 或 `pc_beefalo_iron_skin`；七个关键符号及原版其余符号的完整 BILD v6 几何、UV、索引保持原字节。正常乘色为白，特殊变异保持皮肤并叠加银蓝色。基础/商队的 `sig_charge` 临时使用对应手绘 bank；实际不透明高度为原生 611px、基础签名入口 455px、商队入口 489px，标准精灵缩放 0.60，签名分别为 0.805714/0.749693。铁角无匹配签名时使用原生技能动作以保留装甲。退出、死亡、睡眠、冰冻及移除恢复原生 bank/facing，切换以 `SetBuild` + `SetBankAndPlayAnimation` 原子完成。

四种猎犬的所有阶段、分支与特殊变异统一使用 `hound_basic` / 四面 `hound` bank；基础 build 分别为 `hound/hound_red/hound_ice/hound`，始终覆盖四基础或三主进化 `pc_*hound*_skin`。次分支保留对应物种基础皮肤，禁止回退旧手绘长细腿。精灵缩放 0.86，世界与 `pc_live_pet` 共用 `HoundStyle`；圆形眼白、瞳孔和柔和眉线只改纹理，不改 BILD。`animations` 使用真实 ANIM 时序：跑步 8 帧、攻击 14 帧预备 + 9 帧动作，接触按官方 `SGhound` 总 F16（动作 F2）；工作为进食、施法为 howl、守卫为 taunt、突袭为 jump + jump_pst。技能效果继续使用独立 40 FPS FX，不切回 `pc_buddy_*hound` bank。采集断言把逻辑动作映射为真实片段，并减去预备帧核对物理接触帧。`vanilla_skin.py` 直接读取 ANIM 层级、矩阵及 BILD 分块 UV 合成预览，两个编译器以 `--twice` 校验确定性；资源契约逐字节对照原版几何。牛的在途货物绑定真实原版 `swap_saddle`/`SADDLE`，既有 `pc_prop_cargo_logs` 增加三个朝向索引均可用的半载/满载符号别名；原图、纹理和原有 ANIM 不变，构建幂等。货物依真实堆叠事件显隐，由 AnimState 复制，独立于装备槽且不新增客户端实体/轮询。兔子保持整身手绘及母版单格待机；27/27 展示高度与原生牛犬演示边界独立维护。

Wave 18C 的斩弧/冲击/火/冰/雷/暗影/月亮/治疗片长分别为 0.6/1.0/1.6/1.6/1.0/1.6/1.8/2.0 秒；16 阶 Alpha 与缩放独立、端点为零，普通技能 LightOverride 为 0.45–0.62 并叠加平滑光衰。`evolve` 为 128 帧 / 40 FPS，即 3.2 秒：0–0.9 秒汇聚、0.9–1.7 秒绽光、1.7–3.2 秒余辉；载体超时为片长加 0.1 秒，保证完整尾迹。ZIP 时钟、Lua 运行时和回收路径均由契约测试核对。

**11/27 物种已内嵌 40 FPS 签名**：猪人、牛、猎犬、火猎犬、冰猎犬、冰火猎犬，以及 Wave 11B 的战车、蜘蛛战士、伏特羊、树精、小火龙蝇。`motion_catalog.signature` 按 bank 白名单路由；森林领班、群猎头犬、灶火大厨、冰霜巡查员和商队头牛允许各自包内签名，圣蜜医蜂不新增签名。其他进化/特殊变异 bank 缺少获准签名时回退普通动作，不能只按物种强行播放。剩余 **38 个进化分支 + 27 套特殊变异外观**仍待整身手绘升级，另 **16 个物种**待补签名。

`species.Ordered` 和 `def.forms` 定义 27 个基础种、44 个分支和 27 个物种特殊变异。98 套动画按 `anim/pc_buddy_<species>[_<form>|_shiny].zip` 命名。世界模型和头像共用 `appearance.Resolve`。进化或升华后优先显示物种特殊变异，否则显示对应分支，旧档缺失或未知分支回退首个形态。进阶手绘本体与头像的乘色固定为纯白 `(1,1,1,1)`。仅幼崽、一阶、蜕变或不变之石锁定基础外观时按特殊变异调色板着色。裂隙亲和与沙拉蝾螈加热仍使用独立叠加光效。

图集只保留四对 XML/TEX。界面使用 `images/pc_forge.xml` 和 `images/pc_forge.tex`，背包与精灵球共用 `images/inventoryimages/pc_items`，头像与 Boss 卡分别使用 `images/ui/pc_portraits` 和 `images/ui/pc_bosses`。四张图集与所有带外观动画包的 `atlas-0.tex` 均采用 Klei DXT5 (BC3) KTEX。生成器先预乘透明度，逐级用盒式滤波缩至 1×1，编码前逐层上下翻转。原有 166 包加 24 个解耦 FX 包的 190 包为 Wave 2A 基线，后续签名/FX 增量另计；`anim_only` 不携带纹理。实际数量与大小以对应清单及本次构建为准。

`tools/dxt5.py` 用 GCC 按需编译 C99 编码器，按源码 SHA-256 在系统临时目录缓存动态库。无 GCC 时自动使用 Python 实现。`python3 tools/art_pipeline.py --check-only` 在临时目录核对图集集合、KTEX 标志、逐级尺寸、行跨度和字节数。

CI 入口 `sh tools/check.sh` 通过 `tests/run.lua` 加载 `tests/assets.lua`。Lua 5.1 实例化预制体、配方和头像，Python 3 与 Pillow 核对清单、ZIP 内容、图集元素、终端层级、全部 KTEX 结构及合成图编码的保真度与确定性。重复、缺失、原版占位或着色回归均阻断检查。

## 原生 2D 解耦与 40 FPS 世界 FX

正式模板采用 Myth Words 等成熟 DST 工坊作品的结构思路：外观、动作和世界 FX 分离。全部代码、原画、符号表和二进制由本项目原创生成，禁止复制第三方模组代码、贴图或 `.bin`。仅使用原生 BILD v6 / ANIM v4 / KTEX DXT5；自定义 `.ksh` 为零。3D、Image-to-3D、Blender、网格烘焙和相关导出路线永久弃用，不进入主动工作流。既有手绘木刻 `art_raw/` 与全部伙伴、世界、UI 的 2D `pc_*` 资源必须保留。

| 包类型 | ZIP 精确成员 | 适用边界 |
|---|---|---|
| `build_only` | `build.bin`、`atlas-*.tex`，无 `anim.bin`；原生牛保留原版两张图集 | 元素、阵营、外观换皮；与共享 bank 的符号 hash、索引及尺寸完全匹配，不重复动画 |
| `anim_only` | 仅 `anim.bin` | 向已有 bank 注入增量技能或共享散射/环绕/下落动作，不重写基础移动 |
| `build+anim` | `anim.bin`、`build.bin`、`atlas-0.tex` | 完整伙伴基础包、旗舰爆发 FX |

`encoder.encode(..., package="build+anim", bank=None)` 保持旧调用与二进制输出兼容。`build_only` 的 clips 必须为空；`anim_only` 的 images 可仅声明符号的 `(width,height)` 列表，不创建贴图。`bank` 指定动画根 hash，与输出包名解耦；例如 `pc_fx_scatter_anim.zip` 注册 `pc_fx_scatter` bank。增量包的 clip/facing 不得与已加载动作重名覆盖。

标准伙伴走跑、工作与休息保持 **30 FPS** 和现有 Tier-1 几何 QA。招牌技能增量与所有独立世界 FX 使用 **40.0 FPS**。提高帧率只改变表现采样，不改变 SG 接触时刻、工效、伤害、资源或冷却；Wave 2A 只升级世界 FX，不重编伙伴基础动作。

**三档 Myth 帧预算（80/20 正式标准）。** FPS 是原生播放时钟，独立原画数除以片长才是整段有效换格率；不得用 40 FPS 文件头掩盖 1-on-4 / 1-on-5 的低密度动作。80% 精修工时投向核心动作与反馈，20% 维护低频状态、兼容性与 QA。此帧预算与既有物种 Tier-1、模板 A/B/C 分别计量。

| 档位 | 适用资产 | 固定规格 | 预算理由 |
|---|---|---|---|
| 红档：高密度整身手绘 | `sig_cleave/sig_pounce/sig_charge`；旗舰伙伴 `walk/run/chop`；旗舰 `fire/ice/bolt/shadow/lunar/heal` 爆发 | 技能与 FX **40 FPS**，走跑/劳动 **30 FPS**；每核心动作 **12–16+ 张独立整身原画**，16 格采用 **4×4** 表；高速斩弧/冲刺按 **1s**（30–40 有效 FPS），蓄力/步幅按 **1s–2s**（15–20+ 有效 FPS）；主导爆发尺度 **192–224 px**；旗舰伙伴永久退出纸片切骨路线 | 玩家视线集中于步幅、砍击与爆发；核心运动低于 15 有效 FPS 会读成卡顿/PPT。冲击短停顿可明确保留，不以其替代高速动作 |
| 黄档：少贴图、高曲线 | 碎屑、火星、花瓣、霜片、涡流、旋转地面符文/震环（`OnGround`） | **40 FPS** 时钟，**1–7 张手绘素材**；**14–18 个错峰粒子**，多元素非对称拖曳/重力/螺旋/喷泉曲线，**8 档原生 BILD Alpha** 淡出 | 以轨迹采样获得密集流动，节省图集；不要求每个粒子绘制 16 格 |
| 绿档：极简低格数 | `idle/sleep_loop/guard/hit/frozen/death` 与调色/进化换皮 | 旗舰待机固定单格、`sx=sy=1`；睡眠单格纵向呼吸最大 **0.6%**；其余状态 **1–4 张独立原画**；兼容换皮采用轻量 **`build_only`**，符号、索引与尺寸须匹配共享 bank | 周边与慢状态不占 16 格预算，把美术和图集留给红档 |

**原生 DST 客户端渲染铁律。** 联网可见实体的所有视觉/渲染初始状态必须在客户端也执行的专用 prefab 构造器中，置于 `SetPristine()` 和 `if not TheWorld.ismastersim` 提前返回之前：`AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)`、`SetLayer(LAYER_BACKGROUND)`、`SetSortOrder`、`SetBloomEffectHandle("shaders/anim.ksh")`、`SetLightOverride`、`Transform:SetTwoFaced()`、`entity:AddLight()`。纯代理在此边界前声明 netvar；其不联网可见子层在专用客户端构造路径首次播放前配置全部渲染状态。服务端专用初始化不会替远端客户端配置这些渲染状态；后续表现更新也须有明确的客户端执行路径。

自定义 `.ksh` 数量固定为零，Bloom 只允许原版 `"shaders/anim.ksh"`。朝向使用原生 `SetTwoFaced()` 与 `Transform:SetRotation(angle)`，显式水平镜像使用 `AnimState:SetScale(-1, 1)`，禁止负数 `Transform:SetScale`；升级后的整身手绘伙伴禁止 3D、Blender 及旧切骨分件。重型招牌技能的标准组合为 **40 FPS 手绘剪辑 + `Physics:SetMotorVel` 有界突进 + 三段前进的 `OnGround`/发光震波链 + 有守卫条件的 `ShakeAllCameras`**；`motion_dash.lua` 不生成角色复制残影，接触、回收、退出与中断均制动，专服或缺少相机时安全退化。该标准不改变服务端判定，也不把文档要求冒充已完成的客户端实机验收。

| 木刻模板 | 动作与资源 | Wave 2A |
|---|---|---|
| A 独立爆发轮廓 | `build+anim`，16 编码帧 / 0.40 秒，缩入、爆发、停顿和缓出 | `pc_fx_slash`、`pc_fx_burst` 保留八张物理笔触；`pc_fx_fire/ice/bolt/shadow/lunar/heal` 各有独立 bank、符号和十二张原画，分别为火柱、冰簇、叉雷、墨涡、月玻璃和植物光柱。落雷先导闪固定在柱顶，火/治疗尾部光点继续上飘 |
| B 少贴图、多曲线 | `pc_fx_scatter_anim`，16 粒子，固定种子、错峰、拖曳、重力、自旋和深度排序 | `burst1/2` 各 24 帧；`fall/fountain` 各 28 帧；`vortex` 32 帧；`orbit_pre/loop/pst` 为 12/40/12 帧。六种三纹理 `build_only` 材质 |
| C 共享地面几何与斩击换皮 | `pc_fx_ground` 完整包 + 六元素地面 `build_only`；暗影/月亮斩击仍共享物理 bank | 地面 `shock` 16 帧、`rune_pre/loop/pst` 为 12/40/12 帧；三张俯视空心环，各派生八档 Alpha，共 24 个 BILD 帧，运行时投到地面并原生淡出。旧元素冲击星换皮及对应 PNG/ZIP 已移除 |

**运行时接口。** `motion_effects.Resolve(cue)` 返回 `{bank,build,clip,opts}` 列表，输入沿用 `pal_motion_cue={id,clip,skill,target,frame}`。`OnCue` 保留 `pc_motion_fx` 身体挂点和 `trees.Impact`，每次成功接触另生成三层：地面震环、主体、非对称散射。蓄力与护盾的循环环通过 `opts.attach=owner`、`entity:SetParent(owner.entity)` 和局部 `(0,0,0)` 跟随伙伴移动转身，主人死亡、休眠或移除即清理。有效目标的地面冲击固定 `(tx,0,tz)`；非地面冲击沿目标朝攻击者的单位向量偏移 `min(1.4, radius×0.85)`，高度为目标基准 `y+0.55±0.225`，缺半径固定回退 0.5，重合位置回退朝向。重击首段和投射物到达复用同一表面接触规则；无目标仍回退前方 `0.65 × 体型` 单位。斩击与前向散射按攻击向量旋转；small/medium/large/boss 尺度为 0.7/1/1.35/1.75，并乘成长尺度；非接触主体垂直锚点为 0.04/0.12/0.24/0.4，地面为零，散射使用主体 0.64 倍尺度。无世界、客户端、缺少生成器、失败生成和休眠实体安全退化。

Waves 8–11 的 `pc_fx_myth.lua` 将地面、主体与散射的可见层放到客户端：联网代理只复制白名单配置及 Transform，非专服创建无 `Network` 子层，主机不重复播放；专服不创建可见层或视觉淡出任务。`fx_budget.lua` 提供每世界/进程的全局表现预算，限制散射、可见层、Light、连线、声音与震屏；客户端可见层池最多缓存 32 个实体，复用前清父节点、颜色、层级、动画与任务。瞬时/蓄力 FX 继续按片长和有界循环回收；仍有联网代理，伙伴实体上的有界事件批次与真实视口性能测量留作后续，不能称为零网络流量。

Wave 13A 修正纯本地层的客户端动画状态：首次播放、跨 bank 池复用及散射阶段切换均使用官方 `SetBankAndPlayAnimation`，营地装饰与事件层采用相同入口。拆开的 `SetBank` / `PlayAnimation` 会让客户端使用未初始化 bank（`FROMNUM`），或在切 bank 时查询上一段 clip。`rune_*` 只属于 `pc_fx_ground`，八种散射 clip 只属于 `pc_fx_scatter`，元素 glow bank 只播 `burst`。`tests/fx_runtime.lua` 从实际 ZIP 读取表，检查三份发射源码的静态引用、全部白名单组合、池复用、营地状态/事件及 11 类实机错配反例；离线通过不替代重新录制实机。

`pc_fx_status` 也在 `pc_fx_myth.lua` 注册，按受术者与状态键去重复用减速、破甲、标记和持续治疗覆盖层，由真实状态剩余时长刷新，**不套用 6 秒战斗光环上限**；目标睡眠、死亡、离场或状态到期清理。父节点挂接保留局部零偏移，`parentScale` 补偿父级成长/体型缩放，避免挂接层被重复放大。前进震波逐段和沿途采样可通行地面，遇海洋/断崖取消后续段。炽焰连袭按真实两拍命中（间隔 0.18 秒）逐拍播放命中 FX/音效，第二拍仍重验目标，中断取消未提交回调，不在首拍提前结算两次。

`motion_effects.Vocals` 已覆盖 **27/27 物种**并核对官方原生事件，四种猎犬共用原生猎犬表；物种发力声与武器/元素声分轨，经预算合并密集重复音。待机鸣声仍按 18–30 秒、清醒饱食且无工作/战斗的门控播放，劳作不滥用战斗发力声。

`pc_skill_fx:SetFX(bank,build,clip,opts)` 只接受白名单组合，支持 `scale/y_offset/rotation/flip/ground/bloom/light/loop/duration/owner`。`ground=true` 设置 `ANIM_ORIENTATION.OnGround`、`LAYER_BACKGROUND`、排序 3。元素使用原生 `SetBloomEffectHandle("shaders/anim.ksh")` 及 0.45～0.65 的 LightOverride，方法缺失时安全退化；仓库不含自定义 shader。实体有 `Transform`、`AnimState`、`Network`、`FX/NOCLICK`，无物理或玩法组件、不持久化。一次性 FX 在 `animover` 回收，安全超时 2.5 秒；光环按 `pre → loop → pst` 播放，`FinishFX(pst_clip)` 幂等收束，pst 另有 0.5 秒兜底，总生存硬上限 6 秒。命中、换状态结束蓄力；已命中的护盾保留声明时长，新护盾替换旧护盾，普通动作不提前撤掉护盾表现。主人 `onremove/death/entitysleep` 立即清理，注销监听、计时器及持有者的 FX 引用。命中可调用有保护的原版音效，战斗目标加色闪光 0.09 秒后恢复原色，重叠闪光与目标离场均安全回收，劳作不新增目标计时器。专服无需音频设备；所有表现都不结算玩法。

**构建与验收。** `python3 tools/build_fx.py` 纯离线编译；显式 `--generate --jobs 4` 才调用 `sub2api-image`，以 `gpt-image-2.6-flare`、`dst-woodcut`、透明背景生成原创帧表，凭据仅从技能环境读取。新生成表可加 `--register-sources`：从真实透明行列间隙裁出完整笔触，整表统一缩放、注册为固定 256 格，保留帧间大小变化；地面居中、元素落脚线对齐。编译缩至 128×128，alpha/bbox/边距检查拒绝裁边、格框和不透明背景。`tests/assets.lua` 原样执行旧 166 包检查，再检查全部 24 个 FX 包的精确成员、原生版本、40 FPS、DXT5 mip 链和跨包符号引用。Python 还检查六元素 alpha 非克隆、16 粒子、方向锥、循环接缝与离线确定性。

旧 `art_pipeline.py` 和底层验证器保留固定 166 个完整包、四图集的严格契约，仅在隔离暂存目录重建；不要将其默认输出指向已含解耦 FX 的目录。当前完整入口 `sh tools/check.sh` / `build_sig_anims.validate_assets` 显式纳入 35 个 FX 包、六个兼容签名包与第五张 Myth UI 图集，共 207 包。`asset_contracts.py` 核对 373 张原画、33 个手绘伙伴包的原图几何与逐帧曝光，以及 16 个固定地基建筑包。旧骨骼采样时钟与手绘运行时时钟分开，猪人旧骨骼 run 保留 18 帧，手绘 run 保留 16 帧。未知包、孤立 PNG 及伙伴 QA 继续严格阻断。

`python3 tools/build_fx.py --preview /srv/pal-craft-preview/game-review` 从实际 ZIP 解码 86 个包/clip 组合及 16 个合成场景，40 FPS、21 秒、无音轨。视频与 WebP 包含六元素昼夜底色、三层、左右方向和光环生命周期；地面透视为离线近似，夜底色不模拟引擎 Bloom。小于 120 KB 的原画总览用于人工风格与透明度 QA。[浏览器预览](https://pal-craft-2f692e95.sslip.io/game-review/fx-preview.html)是离线证据，真实双客户端、洞穴、昼夜渲染与长期负载验收仍待完成。生产分配遵守上表三档 80/20 标准。

<a id="dst-reference-patterns"></a>

### 主流开源模组与官方引擎工程精华（DST 对照基准）

以下仅提炼 `/jialiangc/bigdata/prjs/dst-mod-refs/` 四个只读源码快照的结构，不复制实现或资源；Wave 8A 首先采用下列五项，后续完成状态与剩余工作见 [Waves 8–11 进度与待办](PLAN.md#wave8-reference-backlog)。代码完成不代表客户端观感或性能验收。

| Wave 8A 已实现 | 边界 |
|---|---|
| ReForged 表面接触锚点 | 原创半径偏移与小幅随机接触高度；地面独立，重击首段/远程到达共用，不改伤害 |
| 官方/勋章客户端 FX 与原生挂接 | 散射联网代理＋不联网可见子层；蓄力/护盾零偏移父节点挂接，显式镜像仅改 AnimState |
| 官方精英猪人双轨音效 | 重击/招牌蓄力时由攻击者播放低音量物种发力声，另保留武器/元素声；劳作无发力声。`motion_effects.Vocals` 使用官方事件，四种猎犬共表；伏特羊用 DLC001 `bleet`、蜘蛛战士用 `attack_grunt`，浣猫亲昵用官方幼猫 `emote_nuzzle`，不虚构 attack/purr 路径 |
| 官方精英猪人恢复取消 | `attack/pal_cast` 只在成功接触后的 recover 且无突进/睡眠/冻结时移除 attack/busy；允许移动和后续指令，已排队技能可在窗口接续。普攻无原生 recover 时仅扩展本次调度副本，不改共享 catalog |
| 官方小宠物生活反应 | `oneat/pal_fed/feed/petted/celebrate/celebration` 安全触发 0.6 秒 `pal_joy`，可被移动/战斗/工作打断，声音与原创花瓣不改数值；待机按 18–30 秒冷却，仅清醒、饱食且无工作/战斗时低声鸣叫，身体姿态与缩放不变 |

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

## 实体动作管线

**先做一个完整动作，再推广骨架。** 不用「能播放」「有很多层」「武器跟手」「60 FPS」替代动作验收。角色在实际游戏镜头下，即使没有特效，玩家也应能分清蓄力、发力方向、接触、余势和复位。第一轮基准是林木工头连续砍倒一棵成熟常青树。

### 从参考到成片

1. **定动作来源。** 走、跑、待机、受击和睡眠用项目自制的体型步态与关键姿势，不依赖外部录像，也不复制其他游戏的分件或动画曲线。特殊技能才按需使用有权改编的轨迹。先标支撑脚、身体转轴、接触点和运动弧线；没有实际位移的跑步机表演不能证明不滑步。
2. **先排大姿势。** 在骨架上画负重、蹬地、甩出、碰撞和制动，不先给每根骨头加正弦函数。分开记录重心与工具：先由脚和髋启动，肩带、肘和远端逐级跟随；收势不能把出招倒播。紧张、释放和停顿需要不对称的时间分配。
3. **锁定物理约束。** 工具是一个刚体，两只手共用一根柄，辅助手可沿柄换握；不能给两只手各画一把工具。站立时脚掌锁地，抬脚才改变支撑；腾空由真实足相决定。检查投影前后的转角、手臂可达性、头部净空、支撑点速度、姿势穿插。接触靠真实墨线边沿，不用透明画布边界。
4. **检查连续性。** 调参默认用数值报告比较接触前后、循环接缝、状态切换及最坏视角，不必每改一项就启动客户端或录屏。支撑脚、握点、接触、停顿和共边网格优先于跟随。用调试台切换原画、骨架和叠加，人工检查轮廓时再用三视图。不能用闪光掩盖关节翻面。
5. **最终实机验收。** 区分数值验收与观感验收。实机还要正常速度、半速、逐帧对照空闲→接近→工作→继续工作→收工、目标移除、改令、受击、不同成长速度、进化、特殊变异和前后朝向。帧号同时取自动作和目标回调。看到了动作还要核对物品、耗材和冷却；未录制的新动作不能用服务端日志或旧录像冒充。

### 猪人基准

**当前 Wave 4A 整身手绘基准优先于下列旧骨骼诊断记录。** 基础猪人与森林领班各使用三张 `1024×1024 / 4×4 / 16-cel` 红档动作表（walk/chop/cleave），既有 `1024×512 / 4×2` 状态表与原始身份图逐字节保留。`tools/build_handdrawn_pet.py` 只处理整格原画、正比例注册和脚底基线，右向 `side=5`，原生双向镜像；不调用旧切骨模块。每包含 57 张本体图（原画 1 + 动作 48 + 状态 8），目标图集不超过 `2048×2048`，必要时上限 `4096×2048`，尺寸与压缩 ZIP 字节数以当前编译报告为准。

16 格动作保持既有运行时长度：run 为 16 帧全 1s（30 有效 FPS）；walk 为 24 帧交替 2s/1s（20 有效 FPS）；haul/secondary 为 30 帧（16 有效 FPS）；chop/work 为 30 帧、F15–16 接触停顿，高速下挥 F12–14 全 1s；attack/cast 为 24 帧、F12 首次接触；sig_cleave 为 32 帧 / 40 FPS，F12–15 全 1s 下挥、F16–18 三帧冲击停顿，标记 F6/F16/F24。动作表 cel 10 对应三类精确接触，cel 11 起回收。idle 固定原始身份图 body[0] 24 帧、缩放恒为 1；sleep_loop 使用卧姿单格加最大 0.6% 纵向呼吸，不新增状态表。走跑搬运不叠加程序拉伸，重劈冲击也不缩身；站立/接触高度为原始高度的 0.99–1 倍，只有过顶武器将整格高度扩至 1.05–1.18 倍。四种旗舰伙伴 idle 保留 50 帧，猎犬固定 body[0]，牛固定右向 states[0]，不切换其他状态图。双方基础包嵌入重劈，`pc_sig_pigman.zip` 同步相同基猪重劈与 body 索引。默认 `python3 -u tools/build_handdrawn_pet.py` 只编译这三个包，生成 `/tmp/pigman-16cel-sheet.webp` 及相邻构建报告；不会发布预览或隐式运行测试套件。

旧版侧视工头在第 4→5 帧上臂突转约 80°，手腕却始终握住斧头。原因是握点接近肩膀投影，逐帧独立的平面 IK 丢失朝向连续性，且躯干和腰带共用刚性旋转。只查一个关键帧会漏检接触前后的跳变。

- `tools/petanim/woodcut.py` 与 `tools/petanim/scripts/woodcut.json` 用 30 帧循环：0～3 低位预备，髋先向后蓄力，8～11 斧头抬至高点，12～14 加速，15 接触，16～17 整体停顿。18～20 躯干继续制动，斧柄绕锁住的刃口回弹，随后拔斧回到低位。近侧手沿柄滑动，髋与肩的拐点错开。伐木挥动的 30% 分给躯干与头。伐木有阻力，战斗挥斧有跟进，不能复用触树停顿。走路起伏增益 2.5、疾跑 1.25，摆幅 ±8°，前进速度不变。疾跑不照搬重步增益，否则悬空时会把双腿拉成直杆。
- `haft.py` 在原画分件投影后处理镜头里的握柄、指关节与肩胛。侧面避开脸和冠冕，正背面解开透视重叠，握点反推手腕、肘和肩。持柄整体旋转，不能把两只手和工具各做一条互不相关的轨道。背视工具允许固定镜像，跨帧翻面则单独报错。标记锁定后还要核实同一个实际刃口像素，不能靠修改标记点修正画面。
- `mechanics.py` 提供非等距、保形三次 Hermite 控制曲线；手、肩固定后，肘部在上臂与前臂两球的交圆上选解。`continuity.py` 在每帧候选肘位间找代价最低的闭合路径，同时考虑头部净空、三个相机角度下的投影长度、相邻角速度与末首拼接，不能为一个视角牺牲另一个。生成时每条轨迹求一次，不在客户端搜索。
- `tools/stroke_review.py` 仅用 Pillow 输出小尺寸多视角关节点复核图，帧号从 0 起算；不再包含外部建模工程导出。没有测试导入该复核脚本，保留 `--out` 图板入口。
- 回归用 `tools/test_pet_motion.py`：检查所有视角与循环接缝，上臂、前臂、柄的单帧转角须小于 49°，重点查蓄力第 4→5 帧；双手落在斧柄上、双蹄站稳，四套原画的刃口在停驻期偏移不超过 3 制作单位。这里的阈值只约束这一条表演，不是昆虫和其他动物的生理参数。

### 接口边界

| 层 | 负责 | 不负责 |
|---|---|---|
| `core.Rig / Pose / Frame` | 统一 400×400 绑定画布，父子 FK、平面两段 IK、端点投影、关节遮罩和最短弧混合；`deform.Ribbon` 用共边三角形处理柔软轮廓 | 物种职业、冷却、打包 |
| 体型模块、`dynamics`、`layers` | `facings(kind)` 与 `build(rig)`；`rig.action` 注册专属表演，`rig.socket` 定挂点，`frame.markers` 给出刃口等位置；默认技能复用动作或上身遮罩。支撑相匀速反向补偿，摆动相平滑回收，冲击后可用衰减振动 | 掉落、命中和资源支付 |
| `script / stylize / take` | 校验导演参数，保留猪人的专属姿态、前后景和握持，按需叠加特殊轨迹。跟踪点以世界坐标相对首帧，扣除已跟踪父骨的位移，不给子骨重复加一次 | 重新定义服务端时钟或导入任意代码 |
| `playback / solver.js / second_order.js` | 烘焙与浏览器共用同一份解算代码；一个 Node 进程逐片段计算，绑定矩阵只用来求挂点，居中矩阵直接送编码器，避免脚底因重复逆变换跨过量化中点 | 启动游戏、运行时模拟、捆绑 Node |
| `catalog / compiler / encoder` | 一套时钟、矩阵、朝向、描边投影、打包和校验；侧视原画面向左，导出同时反射贴图与矩阵，正背面不反射。以根部 (200,380) 为原点，按物种统一尺寸。BC3 按块留边、MaxRects 排图、稀疏裁片、子像素量化 | 运行时 IK、每肢体实体 |
| `motion_catalog / motion_skin` | 自动生成的时长、速度、接触标记、方向数和基础外观可染色部件；后者从 BILD 符号表复核，排除所有 `slot_*` | 手改配表、改变存档 |
| `motion_timeline / SGpc_grassgekko` | SG 只唤醒到下个稀疏事件；同一接触先判定再发 `pal_motion_cue`，打断、失效或过期不追补，退出复原倍率；走跑换挡保留相位 | 每帧轮询、在客户端结算 |
| `pal_worker / gardening / skill_cast` | 服务端在接触时重验目标、权限、距离、物资和模式。伐木采矿按工效调周期，一次性工种长准备只播一次接触。战斗请求先检查、到第 12 帧重验后再提交。普通攻击最多衔接一个可用技能 | 装备显示、特效和贴图 |
| `motion_slots / motion_effects` | 一个逻辑装备槽选头、身体或背袋挂点；牛的半载/满载由实际任务库存决定。保留身体提示，另以 `{bank,build,clip,opts}` 生成三层 40 FPS FX；方向、体型、原生夜光、音效和有界光环均只负责表现 | 修改技能效果、重复结算、无限跟随实体 |

**推广原则**：共享时钟与约束，不共享所有动作曲线。四足看肩胯错拍、承重和背部弹性；飞行动物看翼根驱动、翼端延迟和滑翔；鸟看支撑腿、颈部反向稳定与啄击；软体看局部体积传递。两向使用左右镜像，四向及六向增加独立前后姿势，不能把单张侧面算作多个视角。持续烹饪、制冷等站点按生产进度，离屏 A-Life 按账本，不为补演动画重做生产。

### 双足绑定

`tools/petanim/scripts/biped.json` 把根、颈、肩、肘、手、髋、足锚点与轮廓分开。以 400 像素制作画布为标尺，`biped_rig.Binding` 归一到骨盆坐标，按端点推导肢段长度；继承顺序为物种默认、外观覆盖、朝向覆盖。共用骨链、Z 层与 ROM（活动度）按角色命名，镜像肩和正面下沉必须同时作用于墨线和锚点。服装上的裙边不是解剖髋点。此接口先覆盖猪人、兔人和暗影猴，不代表其他七类体型已迁完。

`biped_skin.py` 用真实鬃毛、肩口、纹身与衣料分件补齐被工具盖住的区域；沿骨轴法线收窄前后臂，不移动端点，股骨、胫骨与蹄部留出实际覆盖。支撑腿由 `dynamics.plant` 先分配髋位和屈膝，`biped_gait.reseat` 与共享 `solver.js` 在风格化和二阶跟随后分别合拢胫骨与脚踝。暗影猴支撑手只在走跑时参与足相。休息与倒地由 `biped_rest.py` 分段求解：屈膝、伸臂支撑、骨盆翻滚、头落到支撑面；睡前/睡中/醒来要连贯，死亡终姿与睡眠不能共用刚体旋转。

既有非旗舰分件外观的维护可交分层 2D 原画，提供躯干遮挡补全、耳尾、上臂、前臂、握持手、股/胫/足、道具和挂点的独立透明 PNG 层，以原创 JSON 描述父子、枢轴、像素尺寸、层次与曝光表，适配至 `Rig.part`、`Rig.socket` 和同一绑定坐标。此维护接口不适用于红档旗舰整身手绘升级，不得把猪人等已升级伙伴送回切骨路线。导入器需以参考姿势逐层对齐、比较遮罩和极端姿势后方可替代现有切件。可选 ktools/krane 仅用于核对自有 BILD/ANIM；目前未接入自动导入，也不是玩家依赖。

### 三级动作审计

旧的转角、滑步、待机变号和矩阵完好性检查不能看见切件穿插。新审计用 Python 标准库和 Pillow 处理最终姿势；姿势仍来自同一套 Node 解算器。审核不启动游戏。

1. **几何门禁。** `qa_geometry.Snapshot` 使用居中矩阵、全局有符号坐标和 64/255 的透明度边界。用遮罩交集除以两者较小面积，并额外检查可识别的眼区；可被头部正常挡住的后层不当成前景遮脸。关节在半径 6～14 像素的圆域内测共有墨线，低于 8% 复核，整片交集不到 4 像素时判脱节。物理连接不一定等同 FK 父子，例如树皮到脚根、跗骨到脚掌。缺少必需部件或持斧轨迹不是零错误。
2. **诊断板。** `motion_sheet.py` 为 Top-K 或指定动作选至多 8 个关键帧。橙色刃口轨迹和头、手、双脚的近 5 帧洋葱线与红色交叠、黄色锚点、青色重心及支撑区间分层显示。A/B 共用帧号和取景框。展示的告警数是整段计数，不是图中可见帧数。加 `--context` 以整个同外观同视角为参照，才能比较相近的两段动作；前后两侧必须使用相同审计规则与上下文。新增的画外问题帧也会显式列出。
3. **视觉判读。** 使用 `tools/petanim/scripts/visual_review.schema.json`，对解剖、握持与穿插、语义、重心节奏各打 1～5 分，附前后侧、帧号、部件与依据。任一项下降、修后低于 3 分、对照缺失、重复或证据不落在展示帧均不能通过。评分是观察者判断，不能从几何损失自动换算。默认使用本地图板；`--batch` 只写出兼容 Vision 的离线请求 JSONL，不访问网络、不携带凭据。`--responses` 读取已有批量结果。

其中 `qa_ink.py` 从绑定图透明度二阶中心矩求主轴与长宽，按 AΣAᵀ 投影，核对骨轴夹角、质心偏移、薄腿、厚臂与可见补块。`qa_rom.py` 覆盖八体型，以父骨局部轴和有向折角分辨反折；二维透视不确定值作为警告。`qa_support.py` 用真正承重脚的鞋底窄带估计支撑区间，按视角、速度与足相预留动态重心余量；不能把飞行或摆动算作站立。`qa_semantic.py` 比较躯干坐标中的相对折叠、站姿对照高度、重心离地高度及 48×48 位图剪影差，拦截站睡、刚体倒地、静止动作和跨动作雷同。数值 QA 仍需多视角原画人工复核。

常用命令（先按下节生成 `/tmp/pet-refs`；输出放在模组外）：

```sh
python3 tools/motion_qa.py --inputs /tmp/pet-refs --jobs 3 --details --out /tmp/motion-a
python3 tools/motion_sheet.py --inputs /tmp/pet-refs --context --report /tmp/motion-a/defect_leaderboard.json --top 8 --out /tmp/boards-a
python3 tools/motion_sheet.py pet_pigman_foreman --inputs /tmp/pet-refs --context --action chop,walk,run,sleep_loop,death --out /tmp/pilot-a
python3 tools/optimize_motion.py pet_pigman_foreman --inputs /tmp/pet-refs --actions chop --budget 48 --out /tmp/motion-search
python3 tools/motion_sheet.py pet_pigman_foreman --inputs /tmp/pet-refs --context --action chop,walk,run,sleep_loop,death --before /tmp/pilot-a --out /tmp/pilot-b
python3 tools/review_motion.py /tmp/pilot-b/boards --reviews /tmp/grades.json
python3 tools/publish_motion_qa.py --boards /tmp/pilot-b/boards --dest /tmp/game-review-diagnostics
```

先生成 A，变更绑定或参数并选定候选后再生成 B。若需历史回放，取 Git 中的旧作者模块和旧配置，使用**当前相同**的 `motion_qa.py`、`motion_sheet.py`、`petanim/qa_*.py`、指标模块和同一原画输入测量；不是拿旧版缺少检测项的分数比较。全量排行输出 `defect_leaderboard.json`；`--details` 另写逐帧 `defects.jsonl.gz`。按同体型、同规则、同部件对，涉及至少两种物种记为 `archetype`，只观测到一种记为 `species_only`，这是定位线索而非已证实的制作根因。榜单保留每个签名的最坏帧、受影响帧、出现次数及证据。

`qa_audit.py` 将逐帧违约量的均值与峰值等权混合，叠加弧线反折和发力节奏偏差。硬错误先于分数，警告权重为 1/4。寻优器在副本中做有界坐标搜索，保留多目标非支配候选，拒绝改变命中/停帧、恶化时钟、显著缩小动作幅度等试验。输出 `report.json`、`winner/` 和 `frontier/`。通过 `--woodcut DIR/woodcut.json --preset DIR/presets.json` 在调试台、复核器或烘焙器试用；不能只凭工头一段的低损失覆盖整个家族。此次保留头/尾 2/4 帧和原二阶预设，只采纳通过对照的五处挥斧关键点。

迭代时按外观、`--action`、`--view` 局部检查。最后一次 `sh tools/check.sh` 生成全量排行榜并强制双足无硬错误；可用 `PALCRAFT_QA_INPUTS`、`PALCRAFT_QA_JOBS`、`PALCRAFT_QA_REPORTS` 指定输入、进程数和输出。设置 `PALCRAFT_QA_BASELINE` 指向旧姿势在相同规则下的榜单时，还会拦截覆盖缺失、时钟变化、新增或加重的逐帧硬错误、超出 0.05 或旧分 5% 较大者的片段损失增长。单独运行 `motion_qa.py --strict` 会对所有家族执行零硬错要求；并非所有家族已完成迁移。

### 参数与复核

制作环境：Python 3.10+、Pillow、Node.js 18+。普通动作不需要 PyTorch、客户端或外部视频。玩家只装生成好的模组。

- `tools/petanim/scripts/presets.json` 是全局预设。八体型各有 `f`（自然频率 Hz）、`z`（阻尼比）、`r`（阶跃响应）、`squash_factor`、`anticipation_frames`、`head_lag`、`tail_lag`、`root_weight`、`overshoot_damping`。另外两组是待机和附属跟随。体型名与 `catalog.FAMILIES` 一致。调试页完整导入导出这份 JSON，不覆盖 `motion.json` 的物种特写与 `woodcut.json` 的原画姿势。
- 发力默认以 30 帧中 12 帧为蓄力，按总长缩放并四舍五入边界，命中固定在中点。20/24/30 帧分别为 8+2+10、10+2+12、12+3+15。脚步与睡眠不套发力时间扭曲。根部权重 0.60 指新增表现的混合权重，不是把位移放大 60%。纵向形变量限制在 0.8～1.25，横向按纵向的平方根倒数补偿。头滞后 2 帧，耳尾和整组武器跟随滞后 4 帧；不能推迟握点或命中。
- `second_order.js` 与 `second_order.py` 使用分段常值输入的解析响应，循环直接解周期稳态，非循环从首帧静止开始；旋转走最短弧。双足默认 `(3.5,0.45,-0.8)`，附属跟随 `(2,0.5,0.5)`。负响应不保证在低采样率下单独形成可见预备帧，仍保留明确的蓄力姿势。待机从中性姿势取一轮 50 帧、30 FPS 的单正弦，`(1.2,1,0)` 是滤波参数，不是每秒呼吸次数。滤波后归一，纵向不超 0.96～1.04，脚锁定，不混入随机抖动。
- `metrics.py` 在挂点完成后、反射和量化前记录每帧末端速度、躯干纵向尺度、重心、最大转角、接触与停顿。末端优先用动作标记，无标记时按墨线上的固定点估算，重心是按透明度面积加权的代理值。待机闭环角速度变号忽略不超过 0.05° 的噪声，每周期超过 4 次报警；单帧转角超过 49° 也报警。侧视步态的漂移按连续承重帧的足底位移减去前进补偿计算；只统计同一支撑期，无足相或采样不足记为不可测，不能当作零。解包后再检查足部逐帧完全一致、待机角速度和尺度，尺度允许编码器的半步量化误差。

用缓存输入做一次调参循环（目录取未使用的路径；第一条仅在初次或换原画后执行）：

```sh
python3 tools/pose_preview.py --cache /tmp/pet-refs
python3 tools/build_motion_tuner.py --inputs /tmp/pet-refs --out /tmp/tuner.html --data-out /tmp/rig.json
python3 tools/motion_report.py pet_pigman_foreman --inputs /tmp/pet-refs --action idle,walk,run,chop --format summary
python3 tools/build_pets.py --inputs /tmp/pet-refs --species pigman --preset /tmp/motion-presets-pigman.json --output /tmp/pc-pig
```

在本地生成的 `/tmp/tuner.html` 中选动作，拖动滑块再导出预设；上例的 `--preset` 填实际导出路径。未指定则走仓库默认值。`--data-out` 是可重放的数值输入，不含图片；`--script` 指物种导演文件，不能拿它代替 `--preset`。可在命令行给 `build_motion_tuner.py` 加首个位置参数指定其他物种或外观。页面只预览侧面分件与示意目标，非客户端着色器、服务器判定或实机视频。浏览器测试需 Playwright Core 和 Chrome，运行 `CHROME=/usr/bin/google-chrome node tools/test_motion_tuner.cjs /tmp/tuner.html`，检查默认猪人的矩阵、导出回读、桌面与手机布局，不抓取像素。

两种构建都会输出最多 30 行摘要。`build_pets.py` 默认将 `motion_metrics.json` 与 `motion_metrics.csv` 放在输出目录的 `reports/`；`art_pipeline.py` 默认放在项目 `.tmp/pet-motion/`，可传 `--metrics-dir` 指向发布目录外。正式构建覆盖全部动作和朝向；`--check-only` 无显式报告路径时不留文件。用 `motion_report.py --species all --view all --action all --format json --out /tmp/all.json` 可单独复核。普通调参不重新录屏。

### 叠加录像

旧猪人动作合集是原画与骨架同时显示的静音 MP4，不计入实机清单，也不再进入正式门户。行走和疾跑各走 5 轮，伐木连续 5 刀。全片按 30 FPS 逐帧取样，低帧率片段按原时长重复曝光，冻结和倒地末姿另作停留。15 个章节精确到视频帧，不以秒数取整跳转。

可在独立暂存目录单独重录，不需要客户端。安装 Playwright Core，设置 `CHROME` 指向 Chrome，`FFMPEG` 指向带 libx264 的 FFmpeg（默认从 PATH 取 `ffmpeg`）。旧截图审计发布必须显式指定 `--legacy-shots` 并使用独立 `--dest`；`--overlay`、`--tuner`、`--qa-boards` 仅用于该兼容流程。现代门户不生成这些开发页面。

```sh
python3 tools/build_motion_tuner.py --out /tmp/game-review/tuner.html
node tools/record_pigman_overlay.cjs /tmp/game-review/tuner.html /tmp/game-review/motion
```

发布时先同步 `motion/pigman-overlay-<内容哈希>.mp4` 与 `motion/overlay.json`，再替换同级的 `overlay.html`。不覆盖实机 `motion/index.json`，不将录像打进模组。

### 可选视频轨迹

仅处理有权使用与改编的素材。常规动作不走视频追踪。特殊轨迹限 `cast`、`guard`、`haul`；动作和侧面物种必须匹配。用固定镜头、尽量恒定帧率的短片，首帧选 4～5 个始终可见的真实分件，不得选装备槽、网格三角或遮挡的关节。仅当需要视频输入时在独立环境安装 PyAV、NumPy、PyTorch，以及所选版本的 [CoTracker3 源码](https://github.com/facebookresearch/co-tracker)依赖；[源码许可](https://github.com/facebookresearch/co-tracker/blob/main/LICENSE.md)和[权重](https://huggingface.co/facebook/cotracker3)标注 CC BY-NC 4.0，不能默认用于商业用途。工具不下载依赖、不随模组分发模型，仅加载用户指定的可信本地源码和权重。

调试台右上角点「标点」，选择浏览器支持的本地 MP4 或 WebM，选择战技、防护或搬运。首帧选 4～5 个部件，在对应位置点击。拖动时间线，按「设为接触」再「导出点位」。视频只在本机解码，不上传；关闭面板会清除本次标点。导出的文件包含物种、目标动作、源尺寸、点位和接触秒数。脚本按解码得到的时间戳选帧，不假设视频帧率等于游戏帧率。请使用同一视频，画面尺寸、物种或动作不匹配会拒绝处理。

也可手写最小点文件：`{"points":{"body":[143,142],"head":[111,55],"near_arm":[69,102],"far_arm":[220,97]}}`。坐标单位为源像素，左上为原点，向下为正。手写文件需另传 `--contact 12`，表示从 0 起算的**源**接触帧，可覆盖标点工具给出的秒数。`--scale` 是每个源像素对应的绑定单位，朝右运动可用 `--flip-x`。若只有手工轨迹，可用 `--tracks points-track.json --contact 12` 替换视频、源码、权重、授权与首帧点选项；顶层 `tracks` 中每个部件提供等长的 `[x,y,可见度]` 数组，纯数值入口只依赖标准库。

```sh
python3 tools/test_cotracker3.py --source /path/to/co-tracker --checkpoint /path/to/scaled_offline.pth
python3 tools/track_motion.py --video /tmp/skill.mp4 --confirm-rights --points /tmp/points-pigman-cast.json --source /path/to/co-tracker --checkpoint /path/to/scaled_offline.pth --species pigman --action cast --scale 0.5 --out /tmp/take.json
python3 tools/build_motion_tuner.py --take /tmp/take.json --out /tmp/skill-tuner.html
python3 tools/build_pets.py --inputs /tmp/pet-refs --species pigman --take /tmp/take.json --output /tmp/pc-take
```

第一条只使用本地生成的标定片，不依赖第三方视频。可加 `--browser-fixture /tmp/calibration.mp4` 生成浏览器用的测试片（需要 libx264），再给浏览器测试命令传环境变量 `MOTION_TEST_VIDEO=/tmp/calibration.mp4`，会额外检查四点选取、第五点撤销、时间定位与导出。每条轨迹按首帧、接触、末帧三锚点对齐到项目时钟，在区间内做二阶平滑。首尾及接触必须可见，默认不补丢点，`--max-gap` 最多允许 2 帧。累计不得超过 240 帧或 6400 万像素。导入只改变指定动作与物种的侧面，同名不同外观同步验证，其他视角不硬套。每轴偏移上限 160 制作单位，父子偏差过大则报错。摄像机平移、遮挡、透视翻转和语义错点不能靠滤波自动修复；先稳定镜头或重选锚点。

### 本地复核

```sh
python3 tools/stroke_review.py --out /tmp/woodcut.webp
python3 tools/pose_preview.py pet_pigman_foreman --action chop --frames 10 --cols 5 --zoom .68 --out /tmp/chop.webp
python3 tools/petanim/catalog.py --write
python3 tools/art_pipeline.py --output /tmp/pc-stage
python3 tools/build_fx.py --output /tmp/pc-stage
python3 tools/check_pet_banks.py --root /tmp/pc-stage
sh tools/check.sh
```

原画标准化较慢，反复调姿时先用 `python3 tools/pose_preview.py --cache /tmp/pet-refs` 建新目录，随后给预览器传 `--inputs /tmp/pet-refs`；`python3 tools/build_pets.py --inputs /tmp/pet-refs --species pigman --output /tmp/pc-pig` 只写指定物种和共享效果到空目录。正式交付仍须全量构建。缓存不随原画自动刷新。打包后的动画和服务端模块改动需要冷启动；UI 热重载不能代替。

**公开方法参考**（独立实现，不附带外部游戏资源或其运行库）：[Skullgirls：在有限帧内设计预备、强关键姿势与节奏](https://www.gdcvault.com/play/1020575/Animation-Bootcamp-Fluid-and-Powerful)、[Overgrowth：关键姿势与过程动画结合](https://www.gdcvault.com/play/1020583/Animation-Bootcamp-An-Indie-Approach)、[Horizon Zero Dawn：从动物参考到机械兽行为和打磨](https://www.gdcvault.com/play/1025040/Animation-Bootcamp-Bringing-Life-to)、[Ubisoft：Motion Matching 与动作标记](https://www.gdcvault.com/play/1022985/Motion-Matching-and-The-Road)、[Godot 的混合、遮罩和时间缩放](https://docs.godotengine.org/en/stable/tutorials/animation/animation_tree.html)、[ozz-animation 的局部到模型空间计算](https://github.com/guillaumeblanc/ozz-animation/blob/master/src/animation/runtime/local_to_model_job.cc)、[MaxRects](https://github.com/juj/RectangleBinPack)。这里采用的是离线曲线与闭环选解，不部署整套运动匹配数据库。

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

QA 客户端用 `client_audio_null.c` 选择 FMOD 的无设备混音后端，启动时在独立存档目录编译并仅对该客户端注入；保留 SDL dummy、ALSA null 与断开的 Pulse/PipeWire 配置，不改变其他应用或系统音量。`game_review_refresh.py --output /tmp/wave18d-live` 每 0.5 秒调用 `qa.audio()`，三项实际路由指标必须为零；成功或异常均执行 `qa.stop()` 并核对零 DST/Xvfb 残留。当前引擎的 `-nosound` 会在音效库加载阶段崩溃，不能替代这个后端。

图形客户端默认 `PALCRAFT_QA_RENDERER=auto`。优先用 `vglrun -d egl0 -c proxy` 把显卡离屏画面送回 QA 的 Xvfb，找不到时回退软件渲染。明确指定 `gpu` 时，探测失败或客户端实际 `GL_RENDERER` 仍是软件渲染会报错；`software` 则强制使用 CPU。需在测试用户下能访问 GPU、`glxinfo` 和 [VirtualGL](https://github.com/VirtualGL/virtualgl/releases)；可设置 `PALCRAFT_VGLRUN` 指向可执行文件，或将核验过 SHA-256 的官方 amd64 deb 解包至 `.tmp/virtualgl`。只接受 `PALCRAFT_QA_GPU=egl0` 一类离屏设备名，不使用用户桌面。探测结果不能代替游戏实际日志；每轮记录真实渲染器和静音证据。不要在运行中替换加载中的 Lua、动作包或材质，正式验收需重新冷启动。

猪人整身帧入口：`python3 tools/art/generate_pigman.py --jobs 4` 使用 `tools/art/pigman-handdrawn.json` 和 sub2api-image，统一 `gpt-image-2.6-flare`、high 质量。walk 绑定原画并先完成；chop/cleave 绑定原画和对应已认可 walk 双参考。默认只生成六张 `art_raw/pets_hd/` 红档 4×4 帧表，拒绝重画两张既有状态表；`--only` 可限定重绘，既有工头 walk 可保留。`--register-only` 只按真实透明间隙取出完整轮廓、整表统一缩放并注册到每格 y=216，保留至少 40 px 空边，不调用 API。`python3 -u tools/build_handdrawn_pet.py --sheet /tmp/pigman-upright-sheet.webp` 编译两个独立 BILD 6 / ANIM 4 / DXT5 本体包并同步 `pc_sig_pigman.zip`，不导入旧双足作者；每个外观单图集预算 2048²，整身 `body` 加独立透明装备/提示槽。原画完整休止姿势注册为 280 动画单位高，逐格底部锁定 Y=0，卧姿按统一状态表比例缩放。标准动作 30 FPS，`sig_cleave` 40 FPS；相邻 JSON 记录原画哈希、独立格数、帧序、接触、实际图集尺寸与 ZIP 字节。全 96 格预览只写相邻紧凑 WebP，不触碰共享发布目录；仅限基础与森林领班，其他外观仍保留其既有包。

在已载入 `PCShots` 与 `PCShotsClient.Poll()` 的独立 QA 测试世界运行 `python3 tools/game_review_motion.py`，也可指定 `logger chop combat pigman_fx cast1` 只刷新重点场次。录制器检查静音后仅采集 Xvfb :93，不录音。需带有 x11grab、libx264、WebP 的 FFmpeg，可从 PATH 或 Python 包 imageio-ffmpeg 取得。不要和工作台同时抢占同一 QA 会话。

十二段日常场景录像（含猪人走跑伐木、花圃、守卫与池塘垂钓）取自实际任务，另有 `pigman_fx` 专用演出。Wave 3 的后者以 40 FPS 采集基础猪人和森林领班各自包内的 `sig_cleave`、昼夜与五类 FX，并按双方 build 回读客户端签名片段；演出不授予猪人额外元素技能。`combat` 保留火犬和冰犬的进化技能条件，以基础猎犬展示签名扑击。原生 DST 没有 `AnimState:HasAnimation` 时，状态图在启动时间线前以实际片段长度探测签名；未列入签名 banks 的进化及特殊变异外观仍安全回退。

九组近拍在客户端隐藏角色与 HUD，依次演示原生动作；服务器逐一检查三只伙伴的播放状态，普通蝴蝶在攻击片段继续工作。录像按内容哈希命名，输出到 `/tmp/palcraft-final-shots-raw/motion/`。录完按原流程停止 QA。正式门户以目标目录 `motion/index.json` 为活跃版本的唯一索引；更新录像时先将选定 MP4、poster 和相应索引一起放入目标 `motion/`，然后执行 `python3 tools/publish_game_review.py --prune`，不会隐式读取或合并旧临时采集目录。

### 实机与原画馆发布

`publish_game_review.py` 默认调用 `game_review_portal.py`，从仓库 `art_raw/` 与目标中已有活跃录像生成门户，不依赖临时 `audits.json`，不启动游戏或检查套件。`validate_capture` 继续由原模块导出，供采集 QA 使用。`--legacy-shots --source <目录> --dest <独立目录>` 才进入旧截图审计流程。

导航为 `index.html` → `animations.html` / `camp.html` / `ui.html` / `art.html`；原画再分为 `art/pets.html`、`art/buildings.html`、`art/fx.html`、`art/misc.html`，单伙伴与单建筑分别进入 `art/pet/<id>.html` 和 `art/building/<id>.html`。页面共用 `assets/gallery.css` / `gallery.js`，保留面包屑、上一级、返回总览和原图灯箱。`art/raw/` 原样复制 PNG 并核对内容哈希；`art/thumb/` 仅为入口网格生成轻量 WebP，详情页的手绘帧表直接使用完整 PNG。`assets/catalog.json` 保存精确数量、尺寸与来源。

每次发布都从空的相邻暂存目录构建，校验所有 HTML 的本地链接、媒体、锚点、页面可达性与中文术语后替换整棵目录；失败保留旧门户，切换异常时恢复。只复制索引每个活跃 ID 的一对录像／poster 与指定昼夜、HUD 实拍；旧骨架叠加、诊断板、工作台、形态联系表和历史哈希不会累积。`--prune` 明确执行相同的清理流程。

同一存档执行 `python3 tools/review_pet_forms.py`，或追加物种 ID 只重拍某几行。基础、分支、特殊变异各取 4 个姿势，客户端读回外观包名、动作名、帧号、可见坐标后才允许裁切实机像素。输出到临时 `forms/`，仅旧审计流程校验种类、尺寸、清单和哈希；现代门户不收录这些形态联系表。这不是手绘预览器生成的图片，也不是 392 场实际生产。普通蝴蝶只展示飞行和工作。

实机成本对照：`python3 tools/bench_pet_motion.py --seconds 5` 在同一相机下按原生、伙伴、伙伴、原生顺序测试 18 个可见角色。记录每组客户进程 FPS 的中位数、最小采样值及两进程 CPU 用时占一核的百分比。双方停用行为树，运行各自原生动作，测到的是整场景而非 GPU 单次绘制耗时。帧率受 60 FPS 限制，不能据此宣称超过原版。

正式重拍：在有 `PCShots`、`PCShotsClient.Poll()` 的专用存档执行 `python3 tools/game_review_qa.py capture`，也可单独传 `world`、`lineups`、`ui`、`panels`、`careers` 或 `actions`。花圃和警报属于 `careers`。客户端与服务器角色列表一致后才录制视频；工作台重绘、截图批次与录像使用同一把会话锁。正式发布需通过全部 39 张的场景核验。工作台显示 34 个布局状态，其中模拟数据单独标明。
