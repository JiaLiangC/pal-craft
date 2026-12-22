# Pal-Craft 项目级生图提示词与资源清单库

本目录在 Git 仓库中版本化维护 `pal-craft` 的**美术风格圣经、提示词预设、参考图串联关系与分批生图清单**，配合全局 `sub2api-image` Skill（`/root/.agents/skills/sub2api-image/scripts/sub2api_image.py`）实现一键批量生产与风格迭代。

- **风格规范与资产盘点**：见 [全量美术、动画与 UI 资源清单](../../docs/design/asset-inventory.md)
- **风格圣经（改一处全套联动）**：[style-bible.json](style-bible.json)（锁定「路线 A · 纯正饥荒手绘木刻风」）
- **身份与图集清单**：[基础资源](mvp-0.8.json)、[强敌与设施](pack-0.9.json)、[全图鉴与双阵营](pack-0.10.json)、[分支与特殊变异](pack-tierc.json)、[花艺](flowers.json)。文件名是资源索引，不表示动作等级或验收状态。
- **动作与 FX**：[六层职责与 L0–L3](../../docs/BLUEPRINT.md#s24) · [按物种与动作登记](../../docs/design/asset-inventory.md#motion-inventory) · [同库增量与运行时边界](../../docs/ARCHITECTURE.md#实体动作管线) · [世界特效](fx-40fps.json)。

## 生产与审阅

1. 先核对需求：L0 不画新身体动作；L1 只追加有缺口的独立效果；L2 在兼容 Bank 中补发力段；L3 先说明完整演出的必要性，再审批关键姿势与首尾衔接。已有原生片段不得按皮肤批量重画。
2. 以 `art_raw/pets/` 对应定稿为身份依据。核对原生符号、索引、挂点与方向，绘制项目完整部件；禁止只引用原画色板或把整张立绘当活动皮肤。只有需要新绘整身片段时才进入对应的母版与参考姿势审批流程。
3. **质检防爆图约束**：批量视觉质检严禁在主会话直接读取原始 PNG；统一先拼为单张 `< 120 KB` 的压缩 WebP 网格图，交独立临时子代理验收并返回纯文字 `PASS / REDO` 结论。

### 独立手绘候选

只在确需新手绘演出时使用，普通动作由原生 Bank 提供。以下三个入口的新图均使用 `gpt-image-2.6-sunburst`，必须传 `--output`，输出到仓库外或项目 `.tmp/` 下。候选图不是定稿，不会自动进入 `art_raw/` 或替换游戏包。

| 入口 | 允许的对象与参考 |
|---|---|
| [基础牛](generate_flagship.py) | 仅 `charge`。传 `--approved-walk` 与 `--approved-walk-sha256` 指定外部已审批参考，不生成普通走跑。 |
| [进化片段](generate_evolved_flagships.py) | 商队牛仅 `--phase followup --actions sig_charge`，同样要求外部步态参考及摘要。蜂医先用 `--phase walk`；人工审阅并登记正式步态后才用 `--approve-walk` 记录摘要，再用 `--phase followup` 制作技能和状态。 |
| [第三批](generate_batch3.py) | 仅蜘蛛战士、树精、月蛾。先用 `--phase walk`；复核后在同一暂存目录用 `--phase followup`，按 `--characters` 顺序传入每张获批参考的 `--approved-walk-sha256`。 |

真实首尾姿态、身份和留边须人工审批。摘要只锁定获批文件，不代替审批。牛的两张冲撞表与蜂医帧表继续由各自编译器读取；四种猎犬不生成独立整身帧表，技能只组合原生动作和独立效果。

## 常用生产命令

> 生成候选图统一输出到仓库外或项目 `.tmp/` 目录。正式原画只读，`tools/package.sh` 不把 `art_raw/` 打进工坊源码包。API Key 仅保存在本机 `~/.config/sub2api-image/env`（`chmod 600`），严禁写入仓库。

### 1. 先单张试跑某类锚图（检查画风满意再跑整批）
```bash
python3 /root/.agents/skills/sub2api-image/scripts/sub2api_image.py batch \
  --manifest tools/art/mvp-0.8.json \
  --out-dir /tmp/pc-art-review \
  --only pet_pigman_base --only sphere_shadow --only gear_craftsman --only bldg_terminal_lv1
```

### 2. 按资源清单补充缺失底图（支持断点续跑）
```bash
python3 /root/.agents/skills/sub2api-image/scripts/sub2api_image.py batch \
  --manifest tools/art/mvp-0.8.json \
  --out-dir /tmp/pc-art-review \
  --skip-existing
```

### 3. 单独精修重出某一张图
只重出获准修改的单项候选图，输出到独立暂存目录；不要先删除定稿或覆盖伙伴母版。以下为建筑示例：
```bash
python3 /root/.agents/skills/sub2api-image/scripts/sub2api_image.py batch \
  --manifest tools/art/mvp-0.8.json \
  --out-dir /tmp/pc-art-review \
  --only bldg_spa
```

## 后续迭代约定
1. 调整整体画风（描边、色温、纸纹）只改 [style-bible.json](style-bible.json)，不要在每条 `prompt` 里重复抄风格词；
2. 每个资源大类（`pets / spheres / gear / buildings / bosses / ui`）先定 1 张 `sunburst` 高质量风格锚图，同大类其余资产全部通过 `refs` 引用该锚图保证笔触与色板 100% 统一；
3. 补充皮肤只动对应的部件与 Build，调整招式只动必要的片段、标记或效果。审核需要同时查看动作接缝和目标反馈，不凭单张封面通过。
