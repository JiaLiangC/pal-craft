# Pal-Craft 发布信息

| 项目 | 当前记录 |
|---|---|
| 游戏 | 饥荒联机版，Steam App ID 322330 |
| 工坊 | [暗影工坊 Pal-Craft](https://steamcommunity.com/sharedfiles/filedetails/?id=3854783159)，物品 ID 3854783159 |
| 公开版本 | 0.7.0，开发预览版。发布记录对应 `8038b9c`，更名对应 `4c4e1ad` |
| 源码 | [JiaLiangC/pal-craft](https://github.com/JiaLiangC/pal-craft)，主分支 `main` |
| 网页 | [交互演示](https://pal-craft-2f692e95.sslip.io/) 使用假数据。功能进度见[开发计划](PLAN.md) |
| 标题与版本 | [modinfo.lua](../modinfo.lua) |
| 双语文案 | [工坊描述](../workshop/description.txt)、[玩家指南](../README.md) |

## 版本与差异

- 0.7.0 加入专属捕捉球、球袋、伙伴工作动作、分步派工和遇袭、死亡记录。
- 0.6.4 把工种与工作范围分开，按实际睡眠时长恢复生命和理智。
- 0.6.3 支持空手右键木牌和箱子改名。
- 仓库开发版已推进至 0.8.0，使用独立的 v4 记录，包含四季核心与矿脉耐久。尚未上传工坊，不能将源码集成或单元测试视为公开发布。

## 打包和更新

1. 发布前核对 `modinfo.lua`、包名、玩家指南、双语描述和更新说明。脚本里的发布备注需替换为本次内容。
2. 在项目根目录运行 `sh tools/package.sh`。从 `dist/` 解压对应版本的压缩包，在解压后的 `pal-craft/` 一级应能直接看到 `modmain.lua` 和 `modinfo.lua`。包内 README 从项目首页的玩家部分生成。
3. 只有明确授权发布后才更新现有工坊条目。使用已登录 Steam 的同一用户，在游戏 `bin64/` 下执行下列命令。先将三个目录变量设为绝对路径，`CONTENT` 指向解压后的模组目录。

```sh
SteamAppId=322330 SteamGameId=322330 DST_INSTALL_DIRECTORY="$DST" \
  python3 "$REPO/tools/workshop_update.py" "$CONTENT"
```

4. 修改标题或描述时分别追加 `--title`、`--description`。核对返回的物品 ID、公开页面和订阅版本后更新此页。推送源码、发布演示和更新工坊是三个独立操作。

## 存档与已知限制

房主、客户端、地面和洞穴须使用同一版本，切换分片前收回伙伴。0.8.0 开发版仅接受 v4 记录，使用独立测试世界。完整双客户端、实际洞穴迁移、客户端视觉挂点与长期平衡仍需实机验证；空渲染专服的动作长度和存档检查不替代这些验收。网页进度与实际游戏存档独立。

## Steam 创意工坊发布文案（开发版候选，发布前逐项验收）

以下不是已发布功能清单。不得把规划中的双路线升级、通用自动守卫或强化技写成当前公开版承诺。

### 标题

Pet Together 宠伴同行 | 捉宠进化 · 宠物营地与探险

### 服务器筛选标签

```lua
server_filter_tags = { "Pet", "Pet Together", "Pets", "Companions", "Solo Friendly", "Automation" }
```

### 描述（BBCode）

```text
[h1]单人开荒与联机皆宜 · 种田探险随心切换[/h1]
专为《饥荒联机版》打造的木刻风宠物养成与营地陪伴模组！

[h2]无论你喜欢怎么玩，都能玩得舒服又尽兴[/h2]
[list]
[*][b]单人开荒 & 走位一般的玩家[/b]：带上亲手养大的宠物小队并肩作战——前排护主抗伤、蜜蜂治疗续航、长按 V 键（0.18秒）展开战斗轮盘一键集火或全员撤回，大幅降低 Boss 战与洞穴/远海探索难度，不再被一个人打怪、风筝走位劝退。
[*][b]偏爱种田建家的玩家[/b]：安排伙伴采集、种植、运输，遇袭时可指挥有战斗能力的伙伴协防。
[*][b]种田腻了想换换口味[/b]：随时整队带上培养好的强力宠物走出家门，一起去探索未知、挑战 16 位原版强敌 Boss 与暗影/月亮双终局，让整局游戏体验越玩越丰富！
[/list]

[h2]27 种伙伴，探索、繁育与进化[/h2]
猪人伐木补种、皮弗娄牛中转运货、草蜥蜴播种、兔人收菜，火猎犬可做饭也可随队出战。普通蝴蝶遇敌只避险，擅长种花和维护花圃，进化后还能围蜂箱造景。其余 26 种伙伴可以学习适合自己的攻击招式，生产专精的伙伴战斗加成较低。

27 种伙伴、44 个进化分支，冰火变种猎犬需要孵化获得。伙伴最高 Lv.20，可保存营地和冒险两套配招，每套最多 3 招，另可携带 1 件装备。两套共享已学技能与冷却。

[h2]从派工到守卫，经营自己的营地[/h2]
安排伙伴照料农田、采矿采蜜、接力运输，给仓库设置取用权限和保留底线。伙伴饿了要吃饭，累了会回窝或泡温泉。离营后仍需有可用原料、食物和仓容，回营时按实际情况结算。值守伙伴平时照常工作，警报时截击、救护或避险；技能强化需由箱主另行授权，缺料也能使用基础技能。

[h2]饥荒木刻风美术 & 原生舒适手感[/h2]
179 张木刻风原画，含 98 套伙伴形态、12 张建筑图与 18 种专属花卉，搭配沃尔特风战斗轮盘与不挡视野的深木动态铃铛；捕获率、快捷键与伙伴上限均可按需自由配置。

[h2]English | Pet Together[/h2]
Play solo or bring friends. Collect 27 companion species, discover rare colors and choose from 44 evolved forms. Raise companions to level 20, save two three-skill loadouts and equip one item, or breed a youngster that inherits its parents’ traits.

Let pigs replant your forest, beefalo haul supplies and hounds patrol your camp. Keep everyone fed and rested so work can continue while you explore. When you’re ready to face the 16 bosses, take up to three companions along. Hold V for 0.18 seconds and release to order them to protect you, hold a position, focus fire or fall back. The key is configurable.
```

### 工坊封面与首图海报

开发版[实机画廊](https://pal-craft-2f692e95.sslip.io/game-review/)另有 39 张审图用 WebP，含新增天赋、花谱、警报、战备和两张蝴蝶对照/造景图。以下 33 张为早期工坊候选顺序，不等于已上传。发布前从独立 QA 拍摄目录取原始 PNG，逐一核对：

- [ ] `00_workshop_cover.png`（1024 × 1024）用作工坊方形封面，确认列表缩略图中能看清 Pet Together。
- [ ] `00_workshop_banner_4grid.png`（1920 × 1080）放在轮播第 1 位，随后按下表顺序放入 33 张实机截图。

### 33 张实机截图黄金上传顺序

| 顺序 | 原图文件名 | 玩家图注 |
| ---: | --- | --- |
| 1 | `01_pets_tier1_evo_shiny.png` | 初遇、进化、罕见稀有配色，看看六位老朋友的新模样 |
| 2 | `22_action_combat_skills.png` | 前排扛住，队友集火，三只宠物一起上阵 |
| 3 | `03_buildings_camp_panoramic.png` | 从第一间宠物窝到热闹的木刻营地 |
| 4 | `25_action_evolution_flash.png` | 迎来 Lv.12，见证伙伴进化的瞬间 |
| 5 | `19_action_haul_relay.png` | 皮弗娄牛背起货物，把野外收成运回主仓 |
| 6 | `20_action_plant_farm.png` | 兔人在开好的农田里播种、浇水、照料作物 |
| 7 | `24_action_hotspring_soak.png` | 忙了一天，约上伙伴一起泡温泉 |
| 8 | `02_pets_rift_and_ecology.png` | 从林间到裂隙，认识更多能带回家的伙伴 |
| 9 | `07_ui_A01_capture_field.png` | 野外遇见罕见稀有配色，拿出精灵球试试 |
| 10 | `08_ui_A02_bag_and_radial.png` | 九格球袋装好球，空手右键就能招呼伙伴 |
| 11 | `09_ui_A03_combat_wheel_and_log.png` | 长按 V 键 0.18 秒下令，铃铛旁随时查看队伍近况 |
| 12 | `12_ui_C01_pet_profile_card.png` | 一张卡看清伙伴的性格、特性和技能 |
| 13 | `12b_pet_evolution.png` | 挑选进化方向，也能用不变之石留住幼崽模样 |
| 14 | `26_state_equipped_gear_compare.png` | 换上装备，看看同伴长大前后的样子 |
| 15 | `05_gear_paperdolls_and_spheres.png` | 挑选贴身装备和六类精灵球，备好送给猪王的贡箱 |
| 16 | `06_crafting_menu_recipes.png` | 在熟悉的制作栏查看配方和解锁条件 |
| 17 | `10_ui_B01_camp_home.png` | 打开监工台，看看谁在上工、谁该歇一歇 |
| 18 | `11_ui_B02_camp_upgrade_districts.png` | 升级监工台，给更多伙伴腾出位置 |
| 19 | `04_district_lines_and_bubbles.png` | 把合适的建筑摆在一起，和伙伴点亮营地加成 |
| 20 | `13_ui_D01_work_plan.png` | 四步安排谁去干活、去哪儿、把收成交到哪里 |
| 21 | `18_action_chop_forestry.png` | 林场领班空手伐木并收取原木（发布前用同版截图替换旧图） |
| 22 | `21_action_gather_mine.png` | 一边开采矿脉，一边采摘浆果 |
| 23 | `14b_container_buttons.png` | 给箱子起个名字，再授权伙伴存取物资 |
| 24 | `14_ui_D02_warehouse_stock.png` | 设好仓库要留的份量，换季前备足物资 |
| 25 | `23_action_sleep_rest.png` | 夜幕降临，伙伴们在火光旁吃饭、回窝睡觉 |
| 26 | `15_ui_E02_archive_squads_nursery.png` | 收藏三套小队，出发前一键换阵 |
| 27 | `15b_nursery_vein.png` | 在孵化巢挑选双亲，让幼崽继承喜欢的特性 |
| 28 | `16b_stray_visitors.png` | 热饭引来流浪伙伴，满足心愿就能和平收留 |
| 29 | `16c_pigking_tribute.png` | 把富余物资打包送给猪王，看看这周还能换几箱 |
| 30 | `16d_species_encyclopedia.png` | 翻开物种图鉴，找找还没遇见的伙伴 |
| 31 | `16_ui_F01_boss_ledger_stray_tribute.png` | 从四季巨兽到暗影与月亮，逐一挑战 16 位 Boss |
| 32 | `15c_ancient_vein.png` | 集齐四季核心，建造能再生的远古矿脉 |
| 33 | `17_fastforward_winter_camp.png` | 十天过去，回到白雪覆盖的冬季营地 |
