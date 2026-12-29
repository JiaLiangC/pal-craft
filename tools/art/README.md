# Pal-Craft 项目级生图提示词与资源清单库

项目美术请求统一从 [`$pal-craft-art-director`](../../.agents/skills/pal-craft-art-director/SKILL.md) 开始。先盘点复用项，再按动作定级、拆分工单；[执行通道与额度](#generation-budget)另行确认。此目录是参考数据和制作工具，不是另一套流程。

- **风格规范与资产盘点**：见 [全量美术、动画与 UI 资源清单](../../docs/design/asset-inventory.md)
- **风格圣经（改一处全套联动）**：[style-bible.json](style-bible.json)（锁定「路线 A · 纯正饥荒手绘木刻风」）
- **身份与图集清单**：[基础资源](mvp-0.8.json)、[强敌与设施](pack-0.9.json)、[全图鉴与双阵营](pack-0.10.json)、[分支与特殊变异](pack-tierc.json)、[花艺](flowers.json)。文件名是资源索引，不表示动作等级或验收状态。
- **动作与 FX**：[六层职责与 L0–L3](../../docs/BLUEPRINT.md#s24) · [按物种与动作登记](../../docs/design/asset-inventory.md#motion-inventory) · [同库增量与运行时边界](../../docs/ARCHITECTURE.md#实体动作管线) · [世界特效](fx-40fps.json)。

## 生产与审阅

1. 先查[动作准入](../../docs/BLUEPRINT.md#motion-scope)和原生规格，按[换皮决策表](#reskin-workflow)决定改哪一层。L0 直接复用；L1 借用或组合已有片段；L2 用兼容骨架补局部增量；L3 独立编排完整的运动周期或演出。生产限 L0/L1，FX 在任一级独立制作。
2. 按[六阶段](../../docs/design/visual-and-ui.md#growth-visuals)、[27 种契约标志](../../docs/design/visual-and-ui.md#contract-marks)和[四宠方案](../../docs/design/visual-and-ui.md#pilot-parts)排单：以原生生物为底，收服只动头部，正式进化才加职业差分。旧整身稿、图标、部件和包留档，旧件须逐件重审。
3. **生成与返修须单独授权。** 先提交复用项、最小补绘范围、参考图职责、完整提示词、请求张数和暂存位置。没有生图许可时停在工单，不把单次批准扩展到其他形态、动作或覆盖原稿。
4. **只看缩略图**：先拼成单张小于 120 KB 的 WebP，不将原始大 PNG 载入会话。批量独立审阅须另获授权，无证据标“未审”。技术合成、人工认可、正式安装与画廊发布分别记录。

<a id="mac-art-sync"></a>

### Mac 美术镜像（WireGuard）

Mac 首次连接 WireGuard 后，在普通用户终端安装。使用现有 SSH 登录及已核对的主机指纹，定时拉取要求密钥能免交互登录；不要将密码或私钥写入脚本。无需 Mac 开启远程登录或公网服务。

```sh
scp root@10.10.10.2:/jialiangc/bigdata/prjs/pal-craft/tools/mac-art-sync.sh ~/mac-art-sync.sh
bash ~/mac-art-sync.sh install
```

登录后每 60 秒检查一次。仅当到宿主机的路由走 `utun*` 或 `wg*` 接口才拉取；断开时跳过。Mac 的 `~/PalCraft/Art/Originals/` 镜像仓库 `art_raw/` 下的 PNG，`~/PalCraft/Art/Latest/index.html` 离线查看最近一批参考图、视频和附件。**这两个目录是自动清旧的镜像，不是备份**；自留文件请另存。若安装前已有未标记的同名目录，脚本拒绝接管。

宿主机从仓库根运行一次下列命令（替换成实际标题和路径），**同批文件一起列出**。每次替换整个 `/srv/pal-craft-references/Latest`，不影响原稿、画廊与项目。仅选项目可分享成品和资料，压缩包须先核对成员；不要传原生纹理、密钥、日志或临时工作目录。工具只暂存，不代表 Mac 已收到。

```sh
python3 -B tools/publish_references.py '普通猎犬 · 头带试装' /mnt/data/hound-m2-sheet.webp
```

Mac 查看 `~/PalCraft/Art/.last-success` 和 `~/Library/Logs/io.palcraft.art-sync.log` 排查同步，手动拉取用 `bash ~/mac-art-sync.sh sync`，停用用 `bash ~/mac-art-sync.sh uninstall`（保留文件）。

<a id="generation-budget"></a>

### 生图通道与额度

1. 工单先列清缺件、用途、形态、参考职责、完整提示词、输出目录、执行通道和上限。分别确认**要交几张图**与**最多几次生成尝试**。无缺口只做本地装配。挂点、裁边、曝光和 UV 问题先本地修，合表只返修失败格。
2. 项目默认执行器为本地 `sub2api-image` Skill，当前指定站点 `https://s2a-us.moee.cc`，API 前缀 `/v1` 只配一次。只从 Skill 的本机安全配置读取该站专用凭据，不写入项目、工单、参数或日志。不得转发其他服务密钥。站点失效或凭据不足时停止并告知，不自动切换服务。用户点名 AGY 时才走 [Antigravity 内置图片子代理](https://antigravity.google/docs/subagents/)，不自动换服务、重投或开启额外积分。子代理每张可能尝试至多三次；硬限一次时须先确认能限制调用并明确禁止重试，无法保证就停在工单。不得复用上次授权。
3. [官方公告](https://antigravity.google/blog/nano-banana-3/)说明支持透明背景。优先要透明 PNG，核对实际 Alpha；纯色底仅在工单允许、可干净去底时用。合表不套单件居中、自动裁边或拉伸预设。只发送本次授权的项目素材，不上传游戏原图。
4. `agy usage --json` 只展示[账户额度组](https://antigravity.google/docs/plans/)，并非每张图片的账单。`agy --model` 选会话模型，不保证图片型号。官方 [SDK 可指定图像模型](https://antigravity.google/docs/sdk/models/)，但[认证与计费](https://antigravity.google/docs/gemini-api/)另核，不能假定沿用 CLI 个人订阅。未经授权不切 API Key、云计费或其他提供方。

**牛试点记录**：普通会话未直调到工具；获准后内置 `image-generator` 调用 `generate_image` 一次，`gemini-nano-banana-3` 返回 HTTP 503（服务端容量不足），未出图、未重试。不能据此断定额度耗尽、是否扣费或共享哪个额度池。本轮[九格饰件合表](../../art_raw/pets_hd/beefalo_contract.png)来自另行授权的生图请求，实际为 1254 × 1254 透明 PNG，不是 AGY 输出，也不是旧版九件身体表。

<a id="motion-brief"></a>

### 原生动作与部件分析

按照[混合制作](../../docs/BLUEPRINT.md#motion-production)先用哮天犬模式盘点既有运动，新增动作按需采用年兽模式。按[四种角色工单](../../.agents/skills/pal-craft-art-director/references/production.md)复用新基准下已批准的材料，一张工单只管一种用途。原画分层是辅助，不是先画整身再强行切骨。

在仓库根目录使用 Python 3、Pillow、Lua 和本机 DST 文件。默认游戏路径沿用原生编译器，也可以指定 `--dst` 或 `DST_DIR`。输出目录必须全新，位于仓外或项目 `.tmp/` 内。工具只读游戏布局、项目定稿与选定 Build，不读原版贴图，不写正式包，不请求网络，不运行测试或启动客户端。

```sh
python3 -B tools/art_workflow.py --species beefalo --out .tmp/ox-brief
```

- `brief.md`、`orders.json`：Character Design、Model Sheet、Parts Sheet、Key Pose Sheet 的处理状态、参考与交接。所有物种都先按登记的原生来源分析；只有牛配置了[专用计划](beefalo-workflow.json)和四张 WebP 示例，其他物种先输出待核对工单。没有专用计划不代表自动批准新图。
- `parts.csv`：原生符号、零基索引、持帧范围、共享图面编号、中心和宽高、同时出现的最大实例数与方向掩码。按图集页与 UV 去重只估算复用空间，不能把不同视角的左右纹样自动合并。排除显示层不等于擅自删索引。
- `spec.json`：按 Bank 筛选的片段、方向、帧率、帧数、引用索引、遗漏与外部符号。方向掩码不是美术张数；同一待机轨道可同时服务多个方向。未知挂点须人工核对，不自动归入身体或直接重画。
- 旧版牛工单默认读取项目 `anim/` 中的历史整身包；可传 `--anim-dir <隔离目录>/anim` 审阅暂存皮肤，冲撞只复用项目包。02 是真实动作布局的朝向对照而非手绘转面定稿；03 按首批原生共享组各取一个已编译项目件，不能跨格量尺寸；04 按实际曝光和项目事件标记展示，不是每格固定两帧。CSV 的 `batch` 分首批 `core`、常用增量 `common`、其他引用 `other`、未引用 `unused`、排除 `excluded`。

**旧输出不可直接续单。** 当前 [art_workflow.py](../art_workflow.py) 仍读取牛的旧专用计划、九件登记图和冲撞参考。表中的“复用定稿”“已批准”、旧 `refs`、历史哈希与提示词只说明生成当时的输入，不能自动成为新设计的参考。仅将原生布局、索引和动作分析作为拆单依据；新审批另记所用基底、差异、证据和获准图面。当前命令不会自动生成全物种的最小差分包。

**其余 20 种先查迁移缺口。** `python3 -B tools/art_workflow.py --native-gaps` 打印汇总，追加 `--species <候选物种键>` 查看该种片段与头槽引用，不带 `--out`。有 `swap_hat` 引用不等于能稳定佩戴；还要核对显隐、受击、转背与极端姿势。此模式不生成正式工单或皮肤。

<a id="reskin-workflow"></a>

### 换皮决策表：保留动作，按需改件

**先复现，再排单。** 从目标实体的资源引用和实际播放路线找 Bank、片段及可见形态的基础 Build。动作与外观可能分属不同 ZIP，不能由文件名猜配对。用[布局报告](#motion-brief)查出问题姿势的方向、帧、目标符号、索引与持帧，再查运行时覆盖和层显隐。对齐同一动作、同一帧、同一朝向和负载，比较原生基底、当前装配与拟改件。旧整包预览不能代替当前装配。

| 观察结果 | 最小操作 | 交付与停止条件 |
|---|---|---|
| 关掉错误覆盖就恢复，或只需换挂点、显隐、允许的毛色 | 只改对应形态的映射、层或染色，核对卸装和切形 | 无需生图、改图集或改 ANIM |
| 已批项目件只改纹样，现有轮廓和裁切范围足够 | 修项目源图，保持定位；从源重新编译，不直接涂改成品 TEX | 对比新旧 BILD、页码、UV、边缘；图集重排时 BILD 与全部相关页一起交付 |
| 新轮廓超界，或同一纹样要在多方向保持左右关系 | 优先稳定空槽；不足才替换完整符号，按所需姿势补项目图面。独立排 UV，裁边后补偿枢轴 | 只交差分 `build_only` 和必要映射。不得拉伸原图、整身缩放或用缺帧赌回退 |
| 身份已正确，但动作不对或无接触 | 先查意图、路由、原生片段和 SG 接触，优先换已有姿势或组合 | 不改皮肤。只有准入允许且现有运动不足，才另开 L2/L3 评审 |

**四宠对照**：下列是当前项目的映射例，不是所有形态的完整清单。对照[牛外观](../../scripts/palcraft/appearance.lua)、[鞍位](../../scripts/palcraft/motion_slots.lua)及[其他三组映射](../../scripts/palcraft/companion_parts.lua)，按[现役入口](#pilot-builds)暂存编译。

| 场景 | 应核对的结果 |
|---|---|
| 猪人一阶 → 林场领班 | 同为 `pig_build`，`swap_hat` 从 `pc_ear_knot` 换成 `pc_foreman_mane`，检查 `HAT` 和普通臂、持物臂的互斥。装卸看 `pig_pickup` F13，不用负重跑步作接触 |
| 牛一阶 → 铁角护卫 | 一阶 `beefalo_headbase ← pc_leaf`；铁角查 `pc_visor`、`pc_iron`、`pc_beard`。按 0 / 1 / 11 / 12 件核对 `swap_saddle` 的 `pc_plate`、两次 `pc_plate_half`、`pc_plate_full`，检查 `SADDLE` 显隐与卸空恢复 |
| 普通猎犬收服 | 仅 `hound_upperjaw ← pc_hound_braid`，眼和耳继承原生。查正面绳结压眼、背向遮挡与进食。其他犬种及进化态分别读自身映射 |
| 蜜蜂收服 → 蜂场管家 | 从 `face ← leaf` 到 `face ← wax`、`body ← hive`，用飞行查正背，不用同一待机姿势推断所有方向 |

<a id="ktools-review"></a>

### KTools 与 Spriter：可选的离线复核

国内外教程的两种做法解决的是**能否沿用原裁切范围**，不是两种动作等级。我们只借鉴分析方法，不采用覆盖野生生物、改原版图集或把原生 ANIM 经 SCML 回编的做法。游戏原件只读结构，原生纹理只用于本机装配预览，不拆出原版或第三方图面。下面命令仅用于项目自有资源，不是构建依赖，也没有自动接到工单、CI 或游戏里。

在仓库根目录使用已安装的 [DSTModders/ktools](https://github.com/dstmodders/ktools) 和 `unzip`。先用 `krane --help`、`ktech --help` 核对本机版本支持的选项，选择需要的示例。每次用新目录，保持各包的 `build.bin` 与其全部纹理页同目录、同版本，不混放不同包的同名文件。

```sh
mkdir -p .tmp
review=$(mktemp -d .tmp/ktools.XXXXXX)

# 项目差分皮肤：只有 Build 和纹理，查看裁切区及原始项目页
unzip -q anim/pc_ox_contract.zip -d "$review/ox"
krane --mark-atlases "$review/ox/build.bin" "$review/marked"
ktech "$review/ox/atlas-0.tex" "$review/ox/page.png"

# 项目自有完整 FX 包：演示 ANIM 与匹配 Build 的 SCML 转换诊断
unzip -q anim/pc_camp_ambient.zip -d "$review/camp"
krane --check-animation-fidelity "$review/camp/anim.bin" "$review/camp/build.bin" "$review/scml"
```

- **裁切**：对照 PNG 与灰区图，看项目纹样、角尖是否落入被裁区域。灰色不是游戏层遮挡，也不表示周围透明处都能画。改轮廓后检查新 BILD 顶点、页码、UV 和枢轴，再回到实际装配。
- **精度**：普通 SCML 导出需要匹配的动画与一个选定的 Build。差分包没有 `anim.bin`，纯动作包也没有完整外观，不能单包还原伙伴。Spriter 无法完整表达斜切；精度报告只针对转换，不能验证运行时换件、接触或联机同步。出现警告记录原片段和问题帧，不把 SCML 反编回游戏修正原生动作。
- **排错**：多手、双眼重影先查游戏隐藏层与覆盖清理；移动时偏移查同帧实例、枢轴和镜像；只在结束时闪回查循环标志、末帧显隐与 SG 退出。先用成品 ANIM/BILD 和运行时状态复现，确认是图面缺失才返修。
- **交接**：记录输入包与摘要、工具版本、命令、异常方向和帧、复核结论。工具缺失或格式不支持写“未交叉验证”及原因，不伪报通过，也不阻塞正常直写编译。未解释的实际装配差异仍按[七道门禁](../../docs/PLAN.md#art-gates)退回。PNG、标记图、SCML 和日志只留本地，不作模型参考、正式素材或发布输入。

**教程索引**：[l0rdgumby 换皮两法](https://steamcommunity.com/sharedfiles/filedetails/?id=1645792282)（原范围与扩大轮廓）、[atjiu 解压动画](https://github.com/atjiu/dstmod-tutorial/blob/master/unpack.md)（从 Prefab 查资源名）、[DSTmodutils](https://github.com/ZzzzzzzSkyward/DSTmodutils)（显隐、斜切与循环排错）、[Bagatur 道具](https://steamcommunity.com/sharedfiles/filedetails/?id=2355265448)和 [Orange 地毯](https://steamcommunity.com/sharedfiles/filedetails/?id=3154463152)（独立物件工程，不是生物换皮标准）。教程中的批处理、具体帧率与导出目录依版本而异，以本机文件和工具帮助为准。

<a id="part-batching"></a>

### 差分排单与装配

**先交部件决定表，再申请绘图。** 每项记录 `物种 / 可见阶段 / 原生基底与变体 / 要看出的变化 / 保留项 / 新增或替换符号 / 索引与方向 / 同帧实例 / 层序与挂点 / 隐藏余量 / 最小可见尺寸 / 复用证据 / 需补图面 / 暂存目录`。不把参考图尺寸当作屏幕尺寸。详情见[身份包](../../docs/design/asset-inventory.md#asset-production)和[差分选择](../../docs/design/visual-and-ui.md#skin-delta)。

1. 按实际动作提取引用并区分原生继承、独立挂件、整符号替换、动作增量。游戏运行时可直引兼容原生基底；排单和编译不复制游戏纹理。独立挂点已足够时只排挂件；替换符号先展开完整索引与持帧，再按方向、镜像、遮挡和已获准图形去重。一张图重复出现四次不等于画四件。
2. 优先沿用本轮合格件；仅从获准的项目图中无损取件，缺隐藏面积、方向或连接处才补绘。按同一角色、形态、语义与所需像素分批，连续姿势尽量同表。提示词逐格说明方向、发力、可见范围、允许的透视和不能变的部位，角色与 FX 分单。保留原稿，只返修失败格。
3. **计算网格预算**：实际返回宽高为 `W × H`，`C` 列、`R` 行，每侧预留 `p` 像素时，名义可用格约为 `(floor(W/C) − 2p) × (floor(H/R) − 2p)`，还要扣掉宽高比不符的空区。若返回 2048²，3×3、4×4、5×5、8×8 的格边下界约为 682、512、409、256，均未扣边。大头鬃和躯干优先宽格，角等中件试密度适中的网格，唇须用条带，小件需保证远景线重。不能靠放大低清小格弥补关键身份细节。
4. **以有效件数而非塞满格数优化成本**：同类同尺寸每批预计请求数取 `ceil(待补独立图面数 / 每张安全格数)`；按批累加，返修另计。无缺口即 0 次，不因旧九格或四类工单而触发请求。首次产出若出现粘连、错向或身份漂移，先减少单次格数或拆批。自动最优排单属于后续工具目标。
5. **生图格不是游戏 Atlas。** 先看真实返回尺寸、背景和 Alpha，按透明连通区域检查跨格、断开的装饰和互相粘连；保留一件中的独立小岛与接缝余量。核准后重新排成有明确边界的登记图，才允许按登记格切。旧牛候选原图为 1254²，跨格毛梢不能等分切；[旧装配工具](../beefalo_plate.py)取得的是重新登记后的 1536²、3×3、每格 512²，二者不能互换。

**装配与编译复核。** 下面是现有工具的不同能力，不是一个已上线的全自动命令。各步分别保留输入、输出和定位依据，按[增量交付](../../docs/design/asset-inventory.md#72-制作入口与增量交付)选择受影响范围。

| 步骤 | 操作与失败检查 |
|---|---|
| 裁切和枢轴 | 以部件原点而非整图中心注册。裁掉左 60、上 40 像素后，原局部支点 (180,120) 应为 (120,80)，若又加留边则加回偏移。BILD 写入需转换回本地几何尺度，不能把源图像素直接当世界坐标。先查索引、枢轴和层序，再决定是否补画 |
| 去重与装箱 | [旧牛编译器](../build_beefalo_skin.py)按图形尺寸和像素哈希去重，仍逐索引记录局部位置。[装箱器](../build_native_skins.py)用高度排序的 Shelf、4 像素 BC3 对齐及留边；不合尺寸会尝试整体缩小。检查小图清晰度和复现性，再用页数、占用率、缩放与耗时决定是否值得试 MaxRects 等算法 |
| UV 与编码 | 核对每张图的页码、顶点和 UV，检查外轮廓、透明边与跨格串色；[KTEX 编码](../dxt5.py)使用预乘透明度、mip 链与 BC3。块对齐不能保证所有低分辨率层不渗色；在明暗背景、远近镜头分别看边缘，必要时比较留边和边缘扩展，不能假定已自动扩色 |
| 输出与交接 | 只换外观交 `build.bin` 和所需图集，新增同库动作可独立交 `anim.bin`；引用的新增符号另验对应皮肤。SCML 是可选上游动画工程，不是已有直写工具的必经步骤。按[七道门禁](../../docs/PLAN.md#art-gates)检验成品而非只审原稿 |

<a id="ox-contract-preview"></a>

### 皮弗娄牛头部契约：差分编译与预览

[差分编译器](../beefalo_contract.py)使用[九格登记](beefalo-contract.json)与[盾卫六件登记](beefalo-guard.json)的摘要和实际裁切边界。后者上下排的列分隔不同，不能机械三等分，否则会截断肩甲。旧部件表只取项目头鬃打底；其余身体由原生 Build 提供。先读[映射与边界](../../docs/ARCHITECTURE.md#art-build-pipeline)。需要本机游戏与项目 Python 美术依赖；可选 `--video` 另需 `imageio-ffmpeg`。输出到仓库外或 `.tmp/` 下的全新目录：

```sh
python3 -B tools/beefalo_contract.py --video --out .tmp/ox-contract-review
```

- 编译阶段从游戏 `build.bin` 读取部件定位和索引，仅将项目图形写入 `anim/pc_ox_contract.zip`。预览阶段才在本机按原生动作合成 `beefalo-contract.webp`、`beefalo-detail.webp` 和可选的 `beefalo-contract.mp4`，不得单独导出、回传或重包原生贴图。
- [画廊发布](../../docs/ARCHITECTURE.md#实机与原画馆发布)时，`--pilot-source` 指向上述输出根目录（不是其 `anim/`）。`pc_ox_contract.sha256` 必须匹配项目中已安装的 `anim/pc_ox_contract.zip`。更换差分包后重新生成预览与摘要，再按授权补录对应场次；不要手改摘要。
- 离线合成展示三形态与模拟负载，不证明真实库存、变异、多人同步和受击恢复。旧 `pilot_preview.py`、`on_model.py` 与下方三包重建命令不用于验证新牛。实机记录与待验项见[牛试点](../../docs/PLAN.md#ox-contract)。

<a id="pigman-native-preview"></a>

### 猪人原生基底静态预览

在项目根运行 `python3 -B tools/pigman_evolution.py native-preview --out .tmp/pigman-native-review`，输出目录须为新目录。生成 F 版耳结与领班后梳硬鬃特写、三态总览及三张单体六姿势板（PNG、WebP）和来源摘要 `native.json`，原版资源仅在本机内存中用于合成，不写入模组包。六列使用同一倍率与地面基准。月猪近似档案页配色；出力列取基础和领班的 `atk` F13、月猪的 `were_atk` 局部 F2。不能用静态图验收实际位移、树木接触、世界光照或联机。仅变更领班时，用 `python3 tools/game_review_refresh.py --retake-foreman <原场次>/motion --output <新目录>` 补录成长、进化、领班对树、昼夜和第一组，并保留其他物种的独立证据。用 `python3 tools/publish_game_review.py --prune --motion-source <新目录>/motion --pigman-source .tmp/pigman-native-review` 同步更新实录、猪人专区、装配页、部件原图及目录。旧录像不得替代同版证据。

<a id="pilot-builds"></a>

### 四宠离线编译与历史复现

**群猎线 03 / 09。** [Klei SCML 工程](../../art_raw/parts/pack_coats/pc_hound_leaders.scml)每套只登记上颌 5、耳 4、眼 4、鼻 2、尾 1，共 5 个符号、16 条记录，见 [leader_parts](../companion_contracts.py)。以 `hound_ocean` 为底，`hound_basic` 播放原生动作。03/09 的 `hound_maw` 仅乘色 `(0.42,0.52,0.53,1)`，回基础态或切分支复白。额绳侧向随上颌，正面随鼻梁，不在躯干重复绘制。SCML 仅编译分件，不含实际运动时间轴，历史整表只作溯源。先以原生装配检查站姿、侧跑全周期、张嘴和进食，再改局部外观。原生躯干与下颌共同衔接四肢；只恢复原腿会使前爪悬空。腿片在跑步时还会被前后肢共用，不能根据单个站姿裁腿或拉伸。

Klei `scml` 编译后只保留 `build.bin` 与纹理，移除诊断 ANIM，更新[原画、裁切与包摘要登记](pack-coats.json)。用 `--only hound` 暂存时同时交付 `pc_canine_contract.zip` 和独立 `pc_hound_leaders.zip`，后者只给普通猎犬预载。保持两包分离：旧上颌并作第三页曾在本机离线正常、实机 C01 消失且世界串图，不据此推断引擎的通用页数限制。

**普通猎犬一阶。** [Spriter 源工程](../../art_raw/parts/hound_braid/pc_hound_braid.scml)只登记五张原创上颌与加宽头绳，`pc_sheet_only` 是检查索引的试看序列，并无原生全身轨道。要改图时在独立目录保持 SCML 与同名 PNG 子目录相邻，用 Klei `scml` 编译后只取 `build.bin`、`atlas-0.tex`，去掉试看 ANIM，再核对 [Build 输入](../../art_raw/parts/hound_braid/pc_hound_braid.zip)的名称、索引 0～4 和挂点。源文件有变化时必须同步重新编译该输入，下面的合包命令不调用 Spriter。按 `--only hound` 暂存，把已编译页原样追加到犬包第二页，最终按原生 `hound_basic` 预览。不可直接将上颌差分作为完整身体或把旧版普通犬的眼、耳再挂一遍。

皮弗娄牛使用[头部契约编译器](#ox-contract-preview)。[三组差分编译器](../companion_contracts.py)按[合表登记](companion-contracts.json)取件。猪人编译 F 版耳结、后梳硬鬃与月晶。领班取已审三格合表并按同一倍率挂到原耳结后方，扩大透明画布，不改原绳位置。侧面从[项目原稿裁切](pigman-ear-knot.json)，正背从上下两格按透明边界切出，背向抵消原生轨道的镜像。月晶只用独立的三格月晶表。蜜蜂待机共用同一姿势，正背对照用飞行。四种猎犬分别核对原生索引与项目来源，不假设红犬、冰犬共用一套身体索引。

~~~sh
python3 -B tools/companion_contracts.py --out .tmp/contract-review
~~~

使用新目录。局部试装追加 `--only pigman`、`--only bee` 或 `--only hound`。猪人单编保留完整映射表中的其他物种与调色，只生成猪人包、`pigman/` 姿势板及同批 `pigman0.webp`。复核映射、SHA、符号、方向和接缝后才安装对应包。全量编译另交付四包摘要 `outfits.json`。原生纹理仅用于本地合成。

下表维护现有项目源包和旧整身演出，不能用于直接重建现役差分。源包变更后须重新审阅引用它的局部件。不得直接覆盖旧母版、正式目录或发布物。

[四宠交付状态](../../docs/PLAN.md#motion-delivery)区分离线编译、实机录制、画廊发布和游戏验收。下列编译入口会写入产物，不是生图、运行游戏或发布授权。

| 对象 | 编译入口与写入范围 |
|---|---|
| 皮弗娄牛（历史三包） | [build_beefalo_skin.py](../build_beefalo_skin.py) 用 `--skin pc_beefalo_skin` 只写基础牛；省略 `--skin` 才写基础、商队头牛和铁角护卫 3 个 Build，并更新 `pc_prop_cargo_logs.zip` 的半载、满载鞍位别名。 |
| 普通猎犬 | [build_hound_skins.py](../build_hound_skins.py) 本轮限 `--skin pc_hound_skin --skin pc_hound_alpha_skin`（基础、群猎头犬）。省略 `--skin` 会编译整份犬类清单。 |
| 猪人、蜜蜂 | [build_native_skins.py](../build_native_skins.py) 默认只编译这两种各 4 个 Build，随附猪人纯动作包和配套 `scripts/palcraft/native_catalog.lua`。部分清单、试制物种及 `--chop-review` 候选须指定隔离的 `--output` 根目录。 |

[native_catalog.py](../native_catalog.py) 的 `--layout-only` 仅向标准输出打印候选布局，不写运行目录。布局键不能直接用作预载清单；其余 20 种未交付原生兼容皮肤，仍依赖原 `pc_buddy_*` 成品。

**仅供历史复现。** [猪人伐木](../../docs/design/asset-inventory.md#pigman-chop)由 [native_inserts.py](../native_inserts.py) 读取[获批返修登记](pigman-chop-repair.json)。独立增量条 `art_raw/pets_hd/pigman_base_chop_fix.png` 仅在编译时替换基础整表的零基格 7、8、9，不改身份原画和原整表。图像进入对应 Build 的 `pc_chop_body`；`pc_pigman_chop_anim.zip` 仅含原生 `pigman` Bank 下的项目动画。两段均为 30 帧、30 fps，接触标记 `F15`。

<a id="beefalo-coat"></a>

### 基础牛部件表（旧路线，保留复现）

[L0 工单](beefalo-base-coat.json)记录身份母版、冲撞第 2 格参考、九件分区、原始输出与登记件的 SHA-256。获批的 `art_raw/pets_hd/beefalo_coat.png` 是分件后的 3×3 透明图，不是动画帧表。原始请求尺寸不等于返回尺寸；先看[装配失败记录](../../docs/design/visual-and-ui.md#build-fit)，不要等分裁未登记候选。不要改母版、冲撞表或其他分支。

1. 已登记工单不再发图。新任务须重新确认缺口、参考、范围和授权。仅在新工单未获批时用 [prepare_coat.py](prepare_coat.py) 准备独立目录和请求清单；它不调用图像服务。把实际尺寸、有效连通边界、排除区域和候选哈希写回对应工单，`--register` 只把候选分件到暂存目录。
2. 暂存预览用 `python3 tools/build_beefalo_skin.py --skin pc_beefalo_skin --coat "$STAGE/beefalo_coat.png" --output "$STAGE/anim"`。用 `pilot_preview.py --only beefalo --anim-dir "$STAGE/anim" --aux-dir anim --out "$OUT"` 查看基础牛接缝；只带基础包时不会借正式分支伪装已交付。
3. 正式编译只读取游戏 BILD 中的符号、索引、持帧及定位，不读取原版贴图，不以上一版成品为模板。九件登记图与项目部件合成基础牛，商队、铁角从相同的部件源叠加自己母版的饰件。新图集独立排 UV，裁透明边及向外扩展时反向补偿挂点，不写 ANIM。 九件路线仅是这个旧编译器的默认值，不是新工单的身份依据；另加 `--layered` 仅允许输出到独立暂存目录。静态可见分层候选未获准用于正式重建。
4. 改基础牛的头鬃、身体或角时，两个分支都依赖这些部件，三包一起生成；仅改独立饰件时用 `--skin pc_beefalo_caravan_skin` 或 `--skin pc_beefalo_iron_skin`。项目根目录下快速导出三形态，目标暂存目录应为新目录：

```sh
python3 tools/build_beefalo_skin.py --skin pc_beefalo_skin --skin pc_beefalo_caravan_skin --skin pc_beefalo_iron_skin --output "$STAGE/anim"
python3 tools/pilot_preview.py --only beefalo --anim-dir "$STAGE/anim" --aux-dir anim --out "$OUT"
```

对照 `beefalo-forms.webp` 同列的待机、侧走、背走、跑、吃草和普攻。不要把进化包当成独立角色加载：`SetBuild` 使用基础包，`AddOverrideBuild` 只叠一份进化件，装货后最后覆盖鞍位。空载卷筒与原木货物必须能分辨。仅在隔离目录复现，不替换现役牛。

<a id="on-model"></a>

### 动作叠印台（本地历史诊断）

[on_model.py](../on_model.py) 从本机游戏读取原生 ANIM 布局，配合项目 ZIP 中的 Build、贴图和增量片段，生成自带帧图的 `on-model.html`。导出需要 Python 3、Pillow 和游戏安装目录；打开成品只需支持 WebP、JavaScript 的浏览器，不用服务器、客户端或网络。不要直接打开未注入数据的 [HTML 模板](../on_model.html)。

在项目根目录执行。先将 `OUT` 和 `AB_OUT` 指向两个新的独立目录，`BEFORE_ANIM` 指向保留的修前 ZIP 目录。工具会写固定文件名，不复用已有输出目录。

```sh
# 默认从 anim/ 导出四宠
python3 tools/on_model.py --out "$OUT"

# 仅比猪人，另输出 pigman-chop-ab.webp
python3 tools/on_model.py --anim-dir anim --before "$BEFORE_ANIM" --only pigman --out "$AB_OUT"

# 旧四宠对照目录，不作为线上画廊输入：PILOT_OUT 另取新目录。两份历史 anim 可以是不同目录。
python3 tools/on_model.py --gallery --out "$PILOT_OUT" --before "$BEFORE_ANIM" --beefalo-before "$BEFORE_OX_ANIM"
```

- `--anim-dir` 和 `--before` 都指向包含 ZIP 的目录，不是模组根目录。隔离编译时使用对应的 `anim/` 子目录。游戏另装可用 `--dst` 指向安装根目录或设置 `DST_DIR`。只选部分伙伴时，`--only` 后可列 `pigman beefalo hound bee` 中的一项或多项。
- `--before` 仅用于历史猪人整身插入的修订对照。两版均需基础皮肤与 `pc_pigman_chop_anim.zip`，对照中的较新版还需领班皮肤；修前也有领班皮肤时可一并比对。HTML 按片段名、帧号和帧率配对；静态 A/B 板只列基础猪人关键帧。
- `--beefalo-before` 只读旧 `pc_beefalo_skin.zip`，保留当时的日常显示比例。两版冲撞共用历史手绘 32 帧，输出 `beefalo-l0-review.webp`。只需四宠小图以及牛、猪两张接缝板时可单独使用 [pilot_preview.py](../pilot_preview.py)。
- `--gallery` 生成的 HTML 与十张 WebP 仅供本地复现。门户不再接收该目录，换用[牛差分预览](#ox-contract-preview)。
- 本地 `on-model.html?pet=beefalo` 默认显示当时的待机末帧 F71。加 `&charge=3` 直接并排显示左侧当时的待机 F71、右侧原有冲撞 F03；左侧不是修前。原画格从 1 数，F 从 0 数，按实际曝光顺序对应。

**先看真实根原点，再临时对齐。**

1. 选伙伴与动作，点「单帧」和「恢复原点」，以原速连续看两轮，再慢放或按 `←`、`→` 逐帧。用「下个接缝」和「动作标记」定位。帧条虚线是片段切换，橙色下沿是标记。`F` 从每个片段的 0 起算，停格也占时间，不能当作原画格号。猪人零基格 7、8、9 对应 `F12–F14`，下一格才到 `F15`。
2. 用「修前 · 同一帧」看同一时点的改动，或在接缝前按 `R` 固定参考再跨过接缝。先看脚底、肩根和工具相对原点是否跳动，再用前后洋葱皮看摆动方向。旧版牛待机与手绘冲撞分别按 30、40 fps 播放，不按整段统一帧率估算。
   「并排」左侧是参考，右侧是当前帧。暂停后点击缩略图，再点「用当前帧作参考」即可固定左侧；想让左右都随时间轴动，选择「跟随上一帧」。不是每个动作都有修前数据。
3. 如果整体错位妨碍观察，选「两点对齐」，依次点当前帧和参考帧的同一只眼或同一握点；也可拖动参考层或输入 X、Y。对齐后仍错开的下颚、斧柄或叶饰才是局部差异的线索。临时平移只影响预览和读数，不改锚点或资源。结论前恢复原点复看。
4. 「轮廓差」中青绿仅属于参考帧，橙色仅属于当前帧，深褐是共有区域。遮罩重合度 = Alpha 大于 55 的像素交集面积 / 并集面积；形心偏移按当前减参考计算，向右、向下为正，单位是**导出预览像素**。抬斧、展翅时低重合可能完全合理，高重合也发现不了轮廓内的握柄或眼睛错位。没有统一通过阈值。

这是离线姿势审阅，不包含游戏相机、实际行进、受益者、独立 FX 或玩法结算。不能据此判定无滑步、命中成功或实机验收通过。确需局部返修时回到[导演工单流程](../../.agents/skills/pal-craft-art-director/SKILL.md#cel-edit)。

### 旧整身演出工具（非默认）

以下脚本的步态输入与模型要求不是新伙伴的审批模板。不得为满足旧脚本自动新增朝右步态或整身参考。仅在独立演出获专项批准、已有合法输入且通道匹配时考虑复用；否则停止。以下三个入口的新图均使用 `gpt-image-2.6-sunburst`，必须传 `--output`，输出到仓库外或项目 `.tmp/` 下。候选图不是定稿，不会自动进入 `art_raw/` 或替换游戏包。

| 入口 | 允许的对象与参考 |
|---|---|
| [基础牛](generate_flagship.py) | 仅 `charge`。传 `--approved-walk` 与 `--approved-walk-sha256` 指定外部已审批参考，不生成普通走跑。 |
| [进化片段](generate_evolved_flagships.py) | 商队牛仅 `--phase followup --actions sig_charge`，同样要求外部步态参考及摘要。蜂医先用 `--phase walk`；人工审阅并登记正式步态后才用 `--approve-walk` 记录摘要，再用 `--phase followup` 制作技能和状态。 |
| [第三批](generate_batch3.py) | 仅蜘蛛战士、树精、月蛾。先用 `--phase walk`；复核后在同一暂存目录用 `--phase followup`，按 `--characters` 顺序传入每张获批参考的 `--approved-walk-sha256`。 |

真实首尾姿态、身份和留边须人工审批。摘要只锁定获批文件，不代替审批。牛的两张冲撞表与蜂医帧表继续由各自编译器读取；四种猎犬不生成独立整身帧表，技能只组合原生动作和独立效果。

## 常用导演请求

- `$pal-craft-art-director 盘点林场领班的原生头部索引、青金编织绳和表情遮挡，只列成熟鬃眉牙的必要差分。身体、手臂和动作直接复用，不做木系装饰，不生成整身。只出工单。`
- `$pal-craft-art-director 检查蜜蜂急救已有素材和受术者挂点，若仅挂点不对，列实现改动，不生图。`
- `$pal-craft-art-director 按已批准的动作工单，在独立暂存目录生成一张同一部件的连续表。不得覆盖定稿。`

执行前先读[工单与示例](../../.agents/skills/pal-craft-art-director/references/examples.md)。历史命令中的直接模型调用、整身重绘或旧提示词与当前规范冲突时，先更新工单，不照旧执行。凭据交由获准通道的本机官方登录或工具管理，不写入项目、工单或日志。

## 后续迭代约定
1. 调整整体画风（描边、色温、纸纹）只改 [style-bible.json](style-bible.json)，不要在每条 `prompt` 里重复抄风格词；
2. 风格参考只约束笔触和配色，不能保证角色身份或动作接缝。伙伴按当前已批准的差分设计和真实引用分批，旧大类锚图不得自动作为新稿参考；
3. 补充皮肤只动对应的部件与 Build，调整招式只动必要的片段、标记或效果。审核需要同时查看动作接缝和目标反馈，不凭单张封面通过。
