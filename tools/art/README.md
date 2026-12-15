# Pal-Craft 项目级生图提示词与资源清单库

本目录在 Git 仓库中版本化维护 `pal-craft` 的**美术风格圣经、提示词预设、参考图串联关系与分批生图清单**，配合全局 `sub2api-image` Skill（`/root/.agents/skills/sub2api-image/scripts/sub2api_image.py`）实现一键批量生产与风格迭代。

- **风格规范与资产盘点**：见 [全量美术、动画与 UI 资源清单](../../docs/design/asset-inventory.md)
- **风格圣经（改一处全套联动）**：[style-bible.json](style-bible.json)（锁定「路线 A · 纯正饥荒手绘木刻风」）
- **0.8 最小可玩美术包清单**：[mvp-0.8.json](mvp-0.8.json)（41 项：4 主力宠基础/进化/异色、4 常规球、6 第一阶装 + 猪王贡箱、5 核心建筑、四季 4 Boss 卡、劳作挂件与木刻 UI 套件）
- **0.9 强敌与主力 6 宠完整包**：[pack-0.9.json](pack-0.9.json)（17 项：火/冰猎犬 Tier-1 精修与异色、孵化巢/收藏箱/熔炉/远古矿脉 4 建筑、龙鳞/蜂冠/发条齿轮 3 强敌装、龙蝇/蜂王/克劳斯/拾荒疯猪 4 Boss 卡）
- **0.10 全 27 物种与暗影/月亮双终局包**：[pack-0.10.json](pack-0.10.json)（36 项：其余 17 基础种 + 4 裂隙新宠、虚空/辉煌 2 终局球、5 件暗影/月亮位面装、8 张双终局 Boss 卡）
- **全量总计**：**94 项核心底图**，全部通过 `refs` 串联锚图锁定纯正饥荒木刻风。

## 生产与审阅状态

1. **全量 94 / 94 核心资产已按定调标准重绘完毕并上线纯净画廊**：`https://pal-craft-2f692e95.sslip.io/art-review/`（旧版对比样张与临时目录已清空，仅保留最终 94 项正式资产 + 16 张 Boss 自动派生剪影/通关章）。
2. **已锁定的伙伴造型标准**：**原版 DST 物种基因锚定（对照 `art_raw/_vanilla_refs/`）+ 顺应物种骨骼的 1 阶紧凑灵动伙伴体态 + 暗红营地契约信物 + 宝可梦式 2 阶体型/职业装蜕变 + 复古低饱和异色**。
3. **质检防爆图约束**：批量视觉质检严禁在主会话直接读取原始 PNG；统一先拼为单张 `< 120 KB` 的压缩 WebP 网格图，交独立临时子代理验收并返回纯文字 `PASS / REDO` 结论。

## 常用生产命令

> 原始生成底图统一输出到仓库外或被忽略的 `art_raw/` 目录（`tools/package.sh` 不会把 `art_raw/` 打进工坊源码包）；API Key 仅保存在本机 `~/.config/sub2api-image/env`（`chmod 600`），严禁写入仓库。

### 1. 先单张试跑某类锚图（检查画风满意再跑整批）
```bash
python3 /root/.agents/skills/sub2api-image/scripts/sub2api_image.py batch \
  --manifest tools/art/mvp-0.8.json \
  --out-dir art_raw \
  --only pet_pigman_base --only sphere_shadow --only gear_craftsman --only bldg_terminal_lv1
```

### 2. 批量生产全部 0.8 美术包（支持断点续跑）
```bash
python3 /root/.agents/skills/sub2api-image/scripts/sub2api_image.py batch \
  --manifest tools/art/mvp-0.8.json \
  --out-dir art_raw \
  --skip-existing
```

### 3. 单独精修重出某一张图
修改 `tools/art/mvp-0.8.json` 中对应条目的 `prompt`（或把 `model` 改为 `gpt-image-2.6-sunburst`、`quality` 改为 `high`），删除旧图后只重跑该 `id`：
```bash
rm -f art_raw/buildings/camp_spa.png
python3 /root/.agents/skills/sub2api-image/scripts/sub2api_image.py batch \
  --manifest tools/art/mvp-0.8.json \
  --out-dir art_raw \
  --only bldg_spa
```

## 后续迭代约定
1. 调整整体画风（描边、色温、纸纹）只改 [style-bible.json](style-bible.json)，不要在每条 `prompt` 里重复抄风格词；
2. 每个资源大类（`pets / spheres / gear / buildings / bosses / ui`）先定 1 张 `sunburst` 高质量风格锚图，同大类其余资产全部通过 `refs` 引用该锚图保证笔触与色板 100% 统一；
3. 0.9 强敌包与 0.10 全图鉴/暗影月亮终局包按相同结构新增 `tools/art/pack-0.9.json` 与 `tools/art/pack-0.10.json` 即可无缝延续同一风格锚点。
