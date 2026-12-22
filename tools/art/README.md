# Pal-Craft 项目级生图提示词与资源清单库

项目美术请求统一从 [`$pal-craft-art-director`](../../.agents/skills/pal-craft-art-director/SKILL.md) 开始。由它盘点资源、按动作定级、拆分提示词，确认缺口与请求范围后才交给 `sub2api-image` 执行。此目录是参考数据和制作工具，不是另一套流程。

- **风格规范与资产盘点**：见 [全量美术、动画与 UI 资源清单](../../docs/design/asset-inventory.md)
- **风格圣经（改一处全套联动）**：[style-bible.json](style-bible.json)（锁定「路线 A · 纯正饥荒手绘木刻风」）
- **身份与图集清单**：[基础资源](mvp-0.8.json)、[强敌与设施](pack-0.9.json)、[全图鉴与双阵营](pack-0.10.json)、[分支与特殊变异](pack-tierc.json)、[花艺](flowers.json)。文件名是资源索引，不表示动作等级或验收状态。
- **动作与 FX**：[六层职责与 L0–L3](../../docs/BLUEPRINT.md#s24) · [按物种与动作登记](../../docs/design/asset-inventory.md#motion-inventory) · [同库增量与运行时边界](../../docs/ARCHITECTURE.md#实体动作管线) · [世界特效](fx-40fps.json)。

## 生产与审阅

1. 先核对需求：L0 不画新身体动作；L1 只追加有缺口的独立效果；L2 在兼容 Bank 中补发力段；L3 先说明完整演出的必要性，再审批关键姿势与首尾衔接。已有原生片段不得按皮肤批量重画。
2. 以 `art_raw/pets/` 对应定稿为身份依据。核对原生符号、索引、挂点与方向，绘制项目完整部件；禁止只引用原画色板或把整张立绘当活动皮肤。只有需要新绘整身片段时才进入对应的母版与参考姿势审批流程。
3. **生成与返修须单独授权。** 先提交复用项、最小补绘范围、参考图职责、完整提示词、请求张数和暂存位置。没有生图许可时停在工单，不把单次批准扩展到其他形态、动作或覆盖原稿。
4. **质检防爆图约束**：批量视觉质检严禁在主会话直接读取原始 PNG；统一先拼为单张 `< 120 KB` 的压缩 WebP 网格图，交获准的独立临时子代理审阅并返回纯文字 `PASS / REDO` 结论。没有视觉证据时记“未审”。

<a id="pilot-builds"></a>

### 四宠离线编译

[本轮交付](../../docs/PLAN.md#motion-delivery)使用项目已有素材与获批增量，未运行测试、未实机验收、未发布。下列编译入口会写入产物，不是生图、运行游戏或发布授权。

| 对象 | 编译入口与写入范围 |
|---|---|
| 皮弗娄牛 | [build_beefalo_skin.py](../build_beefalo_skin.py) 写入基础、商队头牛和铁角护卫 3 个 Build，同时更新 `pc_prop_cargo_logs.zip` 的半载、满载鞍位别名。 |
| 普通猎犬 | [build_hound_skins.py](../build_hound_skins.py) 本轮限 `--skin pc_hound_skin --skin pc_hound_alpha_skin`（基础、群猎头犬）。省略 `--skin` 会编译整份犬类清单。 |
| 猪人、蜜蜂 | [build_native_skins.py](../build_native_skins.py) 默认只编译这两种各 4 个 Build，随附猪人纯动作包和配套 `scripts/palcraft/native_catalog.lua`。部分清单、试制物种及 `--chop-review` 候选须指定隔离的 `--output` 根目录。 |

[native_catalog.py](../native_catalog.py) 的 `--layout-only` 仅向标准输出打印候选布局，不写运行目录。布局键不能直接用作预载清单；其余 20 种未交付原生兼容皮肤，仍依赖原 `pc_buddy_*` 成品。

[猪人伐木](../../docs/design/asset-inventory.md#pigman-chop)由 [native_inserts.py](../native_inserts.py) 读取[获批返修登记](pigman-chop-repair.json)。独立增量条 `art_raw/pets_hd/pigman_base_chop_fix.png` 仅在编译时替换基础整表的零基格 7、8、9，不改身份原画和原整表。图像进入对应 Build 的 `pc_chop_body`；`pc_pigman_chop_anim.zip` 仅含原生 `pigman` Bank 下的项目动画。两段均为 30 帧、30 fps，接触标记 `F15`。

<a id="on-model"></a>

### 动作叠印台

[on_model.py](../on_model.py) 从本机游戏读取原生 ANIM 布局，配合项目 ZIP 中的 Build、贴图和增量片段，生成自带帧图的 `on-model.html`。导出需要 Python 3、Pillow 和游戏安装目录；打开成品只需支持 WebP、JavaScript 的浏览器，不用服务器、客户端或网络。不要直接打开未注入数据的 [HTML 模板](../on_model.html)。

在项目根目录执行。先将 `OUT` 和 `AB_OUT` 指向两个新的独立目录，`BEFORE_ANIM` 指向保留的修前 ZIP 目录。工具会写固定文件名，不复用已有输出目录。

```sh
# 默认从 anim/ 导出四宠
python3 tools/on_model.py --out "$OUT"

# 仅比猪人，另输出 pigman-chop-ab.webp
python3 tools/on_model.py --anim-dir anim --before "$BEFORE_ANIM" --only pigman --out "$AB_OUT"
```

- `--anim-dir` 和 `--before` 都指向包含 ZIP 的目录，不是模组根目录。隔离编译时使用对应的 `anim/` 子目录。游戏另装可用 `--dst` 指向安装根目录或设置 `DST_DIR`。只选部分伙伴时，`--only` 后可列 `pigman beefalo hound bee` 中的一项或多项。
- `--before` 用于猪人伐木。两版均需基础皮肤与 `pc_pigman_chop_anim.zip`，当前版还需领班皮肤；修前也有领班皮肤时可一并比对。HTML 按片段名、帧号和帧率配对；静态 A/B 板只列基础猪人关键帧。仅需四宠小图和 `pigman-seams.webp` 时，使用 [pilot_preview.py](../pilot_preview.py) 的 `--out`、`--anim-dir` 和 `--only`。

**先看真实根原点，再临时对齐。**

1. 选伙伴与动作，点「恢复原点」，以原速连续看两轮，再慢放或按 `←`、`→` 逐帧。用「下个接缝」和「动作标记」定位。帧条虚线是片段切换，橙色下沿是标记。`F` 从每个片段的 0 起算，停格也占时间，不能当作原画格号。猪人零基格 7、8、9 对应 `F12–F14`，下一格才到 `F15`。
2. 用「修前 · 同一帧」看同一时点的改动，或在接缝前按 `R` 固定参考再跨过接缝。先看脚底、肩根和工具相对原点是否跳动，再用前后洋葱皮看摆动方向。牛待机与冲撞分别按 30、40 fps 播放，不按整段统一帧率估算。
3. 如果整体错位妨碍观察，选「两点对齐」，依次点当前帧和参考帧的同一只眼或同一握点；也可拖动参考层或输入 X、Y。对齐后仍错开的下颚、斧柄或叶饰才是局部差异的线索。临时平移只影响预览和读数，不改锚点或资源。结论前恢复原点复看。
4. 「轮廓差」中青绿仅属于参考帧，橙色仅属于当前帧，深褐是共有区域。遮罩重合度 = Alpha 大于 55 的像素交集面积 / 并集面积；形心偏移按当前减参考计算，向右、向下为正，单位是**导出预览像素**。抬斧、展翅时低重合可能完全合理，高重合也发现不了轮廓内的握柄或眼睛错位。没有统一通过阈值。

这是离线姿势审阅，不包含游戏相机、实际行进、受益者、独立 FX 或玩法结算。不能据此判定无滑步、命中成功或实机验收通过。确需局部返修时回到[导演工单流程](../../.agents/skills/pal-craft-art-director/SKILL.md#cel-edit)。

### 独立手绘候选

只在确需新手绘演出时使用，普通动作由原生 Bank 提供。以下三个入口的新图均使用 `gpt-image-2.6-sunburst`，必须传 `--output`，输出到仓库外或项目 `.tmp/` 下。候选图不是定稿，不会自动进入 `art_raw/` 或替换游戏包。

| 入口 | 允许的对象与参考 |
|---|---|
| [基础牛](generate_flagship.py) | 仅 `charge`。传 `--approved-walk` 与 `--approved-walk-sha256` 指定外部已审批参考，不生成普通走跑。 |
| [进化片段](generate_evolved_flagships.py) | 商队牛仅 `--phase followup --actions sig_charge`，同样要求外部步态参考及摘要。蜂医先用 `--phase walk`；人工审阅并登记正式步态后才用 `--approve-walk` 记录摘要，再用 `--phase followup` 制作技能和状态。 |
| [第三批](generate_batch3.py) | 仅蜘蛛战士、树精、月蛾。先用 `--phase walk`；复核后在同一暂存目录用 `--phase followup`，按 `--characters` 顺序传入每张获批参考的 `--approved-walk-sha256`。 |

真实首尾姿态、身份和留边须人工审批。摘要只锁定获批文件，不代替审批。牛的两张冲撞表与蜂医帧表继续由各自编译器读取；四种猎犬不生成独立整身帧表，技能只组合原生动作和独立效果。

## 常用导演请求

- `$pal-craft-art-director 盘点基础猪人的伐木动作，区分可复用的 Build、斧头和需要补绘的握持姿势。只写分镜。`
- `$pal-craft-art-director 检查蜜蜂急救已有素材和受术者挂点，若仅挂点不对，列实现改动，不生图。`
- `$pal-craft-art-director 按已批准的动作工单，在独立暂存目录生成一张同一部件的连续表。不得覆盖定稿。`

执行前先读[工单与示例](../../.agents/skills/pal-craft-art-director/references/examples.md)。历史命令中的直接模型调用、整身重绘或旧提示词与当前规范冲突时，先更新工单，不照旧执行。生图凭据仍由本机 `sub2api-image` 管理，不写入项目、工单或日志。

## 后续迭代约定
1. 调整整体画风（描边、色温、纸纹）只改 [style-bible.json](style-bible.json)，不要在每条 `prompt` 里重复抄风格词；
2. 每个资源大类（`pets / spheres / gear / buildings / bosses / ui`）先定 1 张 `sunburst` 高质量风格锚图，同大类其余资产全部通过 `refs` 引用该锚图保证笔触与色板 100% 统一；
3. 补充皮肤只动对应的部件与 Build，调整招式只动必要的片段、标记或效果。审核需要同时查看动作接缝和目标反馈，不凭单张封面通过。
