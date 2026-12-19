# 架构与持久化

玩法与数值以[蓝图](BLUEPRINT.md)和[专项设计](design/README.md)为准；本文描述 0.8.0 源码集成边界。已增加真实 DST 专服的控制台 E2E，验证范围与联机验收见[计划](PLAN.md)。

## 数据与服务

| 模块 | 职责 |
|---|---|
| `species`、`pal_traits`、`pal_skills`、`pal_gear` | 27 物种、12 纯气质性格、20 特性、46 技能、40 种技能书、14 单槽装备的权威清单 |
| `pal_genetics`、`pal_growth` | 个体身份、Lv.1～20、经验日预算、阶段、形态、异色、不变之石、裂隙亲和、特性、技能、装备、勋章与成长倍率 |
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
| `boss_progress`、`appearance` | 玩家 Boss 进度持久化与分片缓存合并；木刻伙伴的分阶段体型、分支外形、专属异色和阵营微光 |
| `pal_nursery`、`pal_archive`、`revival` | 锁果繁育、收藏与三套整队换阵、按世界层复活 |
| `pal_alife_core` / `pal_alife_policies` / `pal_alife`（解耦升级基线） | 按 [派工物流 §07](design/work-and-logistics.md#7-完整版-pal-craft-a-life-活世界仿真引擎离屏多层级仿真基线) 采用「通用仿真内核（不变层，零业务硬编码）× 玩法策略插件（易变业务层）× DST 宿主适配桥」三层解耦；`pal_offscreen` 作为兼容薄入口；`Layer 1 + Layer 2` 纯 Lua 直供真源码数值模拟器共核 |

`modmain.lua` 安装资源、配方、动作、世界与客户端挂钩。`bond_install` 注册六球及十四件装备，以科技树、Boss 门锁及服务端 builder 校验约束制作；升级球通过原版材料实体映射仅消耗空未绑球，可与已装或已绑球共存。换装由 `pal_bond` 原子处理实体物品。建筑配方集中在 `pal_world_loop.BuildingRecipes`，同样包装 builder 的 `CanBuild` / `DoBuild`，强制执行营地等级和完整远古站限制。

## 存档协议

v4 个体记录包含稳定 `id`、`species`、`owner`、昵称、生命比例、饱食、心情、等级与经验日预算、阶段和形态、异色、不变之石、裂隙亲和、性格、1～2 特性、最多 3 个技能及已学技能、单槽装备、数值亲密与参战勋章。`career` 保存球壳 ID、按技能剩余冷却、当前 `preset`、另一组 `reserve_skills`、稳定偏移 `aptitude_offset`、升华前分支 `ascended_from` 和普通蝴蝶 `garden`。升级不洗点，旧 v4 无偏移按 0；临时守卫序列化原组而非借用的技能；岗位统计由独立 v4 career 组件保存。

球的 `record` 与放出后的 `binding` 互斥。主人、个体 ID 与球壳 ID 必须同时匹配。补绑作废旧壳；飞行、装载、召回、释放均由服务器校验。8 秒放出、5 秒收回、10 秒脱战限制按剩余时长存档，避免世界时钟变化绕过冷却。

倒下先保存去除装备的成长档案，再掉落装备和两类库存；复活保留成长与勋章。收藏箱保存完整记录。整队换阵先分配目标实体、校验所有记录、仓容与球壳，再可逆转移空壳；成功后才移除原随行宠并存入收藏箱。失败保留原宠、原壳和原收藏记录。

生成换阵实体前先验证 `当前总数 - 退役数 + 新生成数 <= COMPANION_LIMIT`。Boss 首杀通过玩家 `OnSave` / `OnLoad` 的 `pc_boss_progress` v4 数据携带到地面或洞穴，进入分片及查询时与 `pal_society.boss_personal` 双向合并；重复同步取计数最大值，不重复累加首杀。原版玩家库存、手持和溢出背包统一通过 `items.Visit` 读取，独立物流来源避免重复统计溢出背包。

孵化开始时一次确定幼崽与遗传、支付材料并记录双亲锁和结果。世界存档同步保底次数和孤立孵化锁；重载与建筑移除不会重新随机。贡箱 ID、已兑换集合、每周总数和同类计数由世界持久化，奖励仅来自第一阶白名单。

## UI 与网络

来自世界点击的捕捉目标、集火目标与原版仓库通过独立实体 RPC 参数交给引擎映射 GUID；捕捉预览回执保留请求中的客户端引用用于悬停关联。服务端快照中的装备、技能书与催化物引用仍按服务端 GUID 回传，并继续校验归属和距离。紧凑日志先对自动宽度文字执行原版截断，再设固定区域，避免原版 `SetTruncatedString` 的固定区域死循环。`forgeui.SetLabel` 向上取整裁切上限，保证引擎四舍五入后的固定宽度不会超出它。

`network` 提供 v4 RPC 信封、字段与枚举白名单、距离与归属分发、限流、防重复请求、分块响应和客户端订阅。`ui_actions` 对接玩法服务，`snapshot` 将权威记录、物流和世界状态投影为十屏 UI 所需字段。客户端不提交成长结果、奖励或资源数量。

倒下档案以 `downed` 条目进入伙伴列表和营地提醒，在同一详情卡完成付款、倒计时和原球领回。师徒快照给出可教技能、共享状态及可借师傅，借用请求要求师傅已共享且请求者拥有徒弟。访客快照提供料理预览，未给 GUID 时由服务端选择合法料理，收留失败回滚料理与球记录。生活工种与 `guard` 派工切换对应模式，执行器再次校验模式。

`strings` 的 `SphereArt`、`GearArt`、`SkillArt`、`BossArt` 显式映射玩法 ID 与稳定美术清单 ID；`forgeui.Resolve` 统一贴图引用。详情卡与图鉴使用实际 v4 字段。客户端 controls 安装捕获提示、V 轮盘、街区线和三态免打扰日志；原版箱窗增加改名、授权按钮。仓库授权与所属基地通过网络字段同步。

## 美术物料强绑定契约 (Asset Binding Contract)

`tools/art/` 下的 `mvp-0.8.json`、`pack-0.9.json`、`pack-0.10.json`、`pack-tierc.json`、`flowers.json` 共同索引 `art_raw/` 的 179 张定稿。运行 `python3 tools/art_pipeline.py` 生成动画包与图集。所有伙伴、建筑、球、装备和补给均绑定自定义 `pc_*` 资源，背包和配方必须引用所属 XML 中的真实纹理。

`species.Ordered` 和 `def.forms` 定义 27 个基础种、44 个分支和 27 个物种异色。98 套动画按 `anim/pc_buddy_<species>[_<form>|_shiny].zip` 命名。世界模型和头像共用 `appearance.Resolve`。进化或升华后优先显示物种异色，否则显示对应分支，旧档缺失或未知分支回退首个形态。进阶手绘本体与头像的乘色固定为纯白 `(1,1,1,1)`。仅幼崽、一阶、蜕变或不变之石锁定基础外观时按异色调色板着色。裂隙亲和与沙拉蝾螈加热仍使用独立叠加光效。

图集只保留四对 XML/TEX。界面使用 `images/pc_forge.xml` 和 `images/pc_forge.tex`，背包与精灵球共用 `images/inventoryimages/pc_items`，头像与 Boss 卡分别使用 `images/ui/pc_portraits` 和 `images/ui/pc_bosses`。四张图集和 165 个动画包的 `atlas-0.tex` 均采用 Klei DXT5 (BC3) KTEX。生成器先预乘透明度，逐级用盒式滤波缩至 1×1，编码前逐层上下翻转。压缩并去重后，`anim/` 与 `images/` 合计约 46 MiB，实际大小以本次构建为准。

`tools/dxt5.py` 用 GCC 按需编译 C99 编码器，按源码 SHA-256 在系统临时目录缓存动态库。无 GCC 时自动使用 Python 实现。`python3 tools/art_pipeline.py --check-only` 在临时目录核对图集集合、KTEX 标志、逐级尺寸、行跨度和字节数。

CI 入口 `sh tools/check.sh` 通过 `tests/run.lua` 加载 `tests/assets.lua`。Lua 5.1 实例化预制体、配方和头像，Python 3 与 Pillow 核对清单、ZIP 内容、图集元素、终端层级、全部 KTEX 结构及合成图编码的保真度与确定性。重复、缺失、原版占位或着色回归均阻断检查。

## 调度与资源

驻守上限为 `4/8/12/16/20`，随行上限为 `1/1/2/3/3`。监工台两秒派工、十二秒刷新候选；工作有预约、超时、成熟度和禁伐检查。基地作业使用独立货舱，跟着拾荒的产物直接进入可打开的随身驮包；驮包禁止嵌套容器和球袋。Lv.12 多分支物种等待玩家选择，单分支物种可自然进化。

60 世界单位是营地或工人离屏资格检查距离，单位不是地皮。单宠可见性另用 50 世界单位唤醒、68 世界单位休眠的迟滞环；距离不能单独替代引擎睡眠与安全条件。监工台每 0.5 天按近三天实测产出 ×0.85 暂记；每半日按伙伴去重口粮，并校验仓库底线、中转 `max-min`、采运双宠与真实林矿余量。回营重新验证后收集真实掉落并提交，失败回滚口粮和库存，不重复采集资源。

原生 `LongUpdate` 不运行普通周期任务。醒着的伙伴按 5 秒步长推进饱食并调用真实食槽；睡着的伙伴只走监工台离屏结算，避免双扣。监工台的 `LongUpdate` 同步移动结算起点并累计半日，保持后续普通时钟和回营提交不重复计时。工作与战斗模式切换缩小驮包时先关闭箱窗、掉出超额物品，再在 `WidgetSetup` 解锁属性期间更新原版容器容量；熔炉的物品白名单只在容器布局初始化时设置。

伙伴同时拥有工作 `inventory` 与随身 `container`。原版物品移除入口优先选择 `inventory`，因此 `pal_companion` 根据真实槽位将驮包物品的移除转给 `container`，覆盖丢弃、拆栈、腐烂和实体移除，避免留下隐藏槽位或丢货。工作货物继续使用原版库存路径。

`tools/dst_e2e.sh` 通过 FIFO 加载 `tools/blueprint_e2e_check.lua`，仅使用 `/tmp/palcraft-dst-qa` 的离线小世界，拒绝复用已有目录，退出时终止专服并删除存档，保留外部日志。专服断言不代表真实客户端或洞穴验收完成；`tools/package.sh` 独立生成源码包，不隐式执行测试。

`tools/camp_soak.py --days 20 --speed 64 --retill` 单独使用隔离世界验证两名控制实体、自然昼夜与冷重启。`--retill` 允许在空穴消失后人工重翻。测试实体没有真实网络会话，专服脚本只截取发给自身测试 ID 的消息。客户端快照中的仓装选择必须同时带本营 ID、仓库持久 ID、物品类型和服务端 GUID，提交时重验距离、主人、底线、在途和箱内原物，不能拿别人的授权仓当换装背包。

## 图鉴记录

`pal_society` 在 v4 存档中保留 `species_seen` 布尔表，另存 `collection[userid][species]` 的拥有、已进化、分支及异色标记。写入通过 `pal_world_loop.RememberCompanion` 合并，读取旧档时以有效实体、球和收藏箱中的记录补录。营地快照仅包含当前玩家的收藏。预览由客户端切换，不发送写入请求。

## 经营升级

`palcraft/camp_progress.lua` 归集监工台本级的种植地块、伙伴实际获得的物品种类、入仓和食槽、厨房、冶炼或制板事件。`UpgradeQuote` 分开计算经营和讨伐报价。客户端只传路线与目标等级；服务端重新核验身份、等级、街区、成果与材料，再走原有仓库扣款。v4 存档的可选字段 `industry` 和 `supply_days` 缺失时不降级，不补造旧记录。现阶段按物品种类聚合，不承诺跨混堆逐件追溯。详见[实施范围](PLAN.md#veteran-review)。

<a id="ui-studio"></a>
## UI 实机工作台

从仓库根目录运行 `python3 tools/ui_studio.py --watch`，或用 `python3 tools/ui_studio.py profile growth` 单次重拍指定页面。工作台复用 `tools/game_review_qa.py` 的 Linux 本机环境、游戏安装、独立静音存档和 Xvfb :93，不要与正式截图流程同时运行。按 Ctrl+C 停止，`--idle 900` 指定空闲多少秒后释放客户端和专服；文件监听继续运行。

工作台把本地可信 UI 源码和测试存档的快照交给原版客户端，替换预览模块的网络请求，不回写正式存档。无装备、待孵化、空列表和升级样例有明确模拟标识，Lv.1 猎犬与同职伙伴、背包技能书、花圃与警报来自独立测试世界，不是玩法验证。修改 `tools/ui_studio.py` 中 MODULES 列出的 Lua 模块可热更新；修改已打包的 UI 图集或字符串表会重启测试客户端。其他脚本需手动重启，原画修改要先打包。

静态页面发布到 `/srv/pal-craft-preview/game-review/studio/`，保留每个场景最近两张不同截图供对比；不覆盖正式画廊图片。浏览器不能执行游戏命令。

### 运行要求

当前实现面向项目的 Linux 测试机，不是面向玩家的通用启动器。需要 Python 3、Pillow、Lua 5.1 的 `luac`、Xvfb、xdotool、scrot、PipeWire 的 `pw-dump` 和可用的 Steam 客户端及专服程序。游戏安装路径可用 `DST_DIR` 覆盖，`mods/pal-craft` 须指向当前仓库。启动器要有切换用户和读取 QA 进程音频路由的权限。换机器先检查 `tools/game_review_qa.py` 中的运行用户、UID、静音设备、显示器及本机端口 11018，以及工作台发布目录和静态站点映射。

单次和持续运行共用独立的 QA 存档，禁止复用玩家世界。启动后两次审计音频，拒绝物理 ALSA 或非空输出路由。空闲时短暂停顿测试进程以降低软件渲染开销。默认 15 分钟后关闭游戏，下一次编辑需要冷启动。更改监听器本身后需重启。持续运行可使用 `tmux new-session -s pal-ui 'python3 -u tools/ui_studio.py --watch'`，在该窗口按 Ctrl+C 正常退出。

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

在已载入 `PCShots` 与 `PCShotsClient.Poll()` 的独立 QA 测试世界运行 `python3 tools/game_review_motion.py`，也可指定 `cast1`、`combat` 等场次。录制器检查静音后仅采集 Xvfb :93，不录音。需带有 x11grab、libx264、WebP 的 FFmpeg，可从 PATH 或 Python 包 imageio-ffmpeg 取得。不要和工作台同时抢占同一 QA 会话。

十段场景录像（含花圃和守卫）取自实际测试任务。九组近拍在客户端隐藏角色与 HUD，依次演示原生动作；服务器逐一检查三只伙伴的播放状态，普通蝴蝶在攻击片段继续工作。录像按内容哈希命名，输出到 `/tmp/palcraft-final-shots-raw/motion/`。录完按原流程停止 QA，然后执行 `python3 tools/publish_game_review.py`。仅在 19 段齐全时切换录像清单。页面按需加载单段 MP4；界面页直接读取工作台清单。

正式重拍：在有 `PCShots`、`PCShotsClient.Poll()` 的专用存档执行 `python3 tools/game_review_qa.py capture`，也可单独传 `world`、`lineups`、`ui`、`panels`、`careers` 或 `actions`。花圃和警报属于 `careers`。客户端与服务器角色列表一致后才录制视频；工作台重绘、截图批次与录像使用同一把会话锁。正式发布需通过全部 39 张的场景核验。工作台显示 34 个布局状态，其中模拟数据单独标明。
