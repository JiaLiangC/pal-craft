name = "Pet Together 宠伴同行 | 捉宠进化 · 宠物营地与探险"
description = [[【单人开荒与联机皆宜 · 种田探险随心切换】
专为《饥荒联机版》打造的木刻风宠物养成与营地陪伴模组！

▶ 无论你喜欢怎么玩，都能玩得舒服又尽兴
• 单人开荒 & 走位一般的玩家：带上亲手养大的宠物小队并肩作战——前排护主抗伤、蜜蜂治疗续航、长按 V 键（0.18秒）展开战斗轮盘一键集火或全员撤回，大幅降低 Boss 战与洞穴/远海探索难度，不再被一个人打怪、风筝走位劝退。
• 不喜欢战斗、偏爱种田建家的玩家：安心和宠物一起经营热闹温馨的营地，把巡逻打怪和守卫家园放心地交给守卫宠物！
• 种田腻了想换换口味：随时整队带上培养好的强力宠物走出家门，一起去探索未知、挑战 16 位原版强敌 Boss 与暗影/月亮双终局，让整局游戏体验越玩越丰富！

▶ 27 种伙伴，各有专长
猪人伐木补种、皮弗娄牛中转运货、草蜥蜴播种、兔人收菜，火猎犬可做饭也可随队出战。普通蝴蝶遇敌只避险，擅长种花和维护花圃，进化后还能围蜂箱造景。其余 26 种伙伴可以学习适合自己的攻击招式，生产专精的伙伴战斗加成较低。

27 种伙伴、44 个进化分支，冰火变种猎犬需要孵化获得。伙伴最高 Lv.20，可保存营地和冒险两套配招，每套最多 3 招，另可携带 1 件装备。两套共享已学技能与冷却。

▶ 从派工到守卫，经营自己的营地
安排伙伴照料农田、采矿采蜜、接力运输，给仓库设置取用权限和保留底线。伙伴饿了要吃饭，累了会回窝或泡温泉。离营后仍需有可用原料、食物和仓容，回营时按实际情况结算。值守伙伴平时照常工作，警报时截击、救护或避险；技能强化需由箱主另行授权，缺料也能使用基础技能。

▶ 饥荒木刻风美术 & 原生舒适手感
179 张木刻风原画，含 98 套伙伴形态、12 张建筑图与 18 种专属花卉，搭配沃尔特风战斗轮盘与不挡视野的深木动态铃铛；捕获率、快捷键与伙伴上限均可按需自由配置。]]
author = "Pal-Craft Project"
version = "0.8.0"
icon_atlas = "modicon.xml"
icon = "modicon.tex"
api_version = 10
dst_compatible = true
dont_starve_compatible = false
reign_of_giants_compatible = false
all_clients_require_mod = true
client_only_mod = false
server_filter_tags = { "Pet", "Pet Together", "Pets", "Companions", "Solo Friendly", "Automation" }

configuration_options = {
    {
        name = "combat_wheel_key",
        label = "战斗轮盘（长按 0.18 秒）",
        hover = "护主、守点、集火、全员撤回；松开按键下令。",
        options = { { description = "V（默认）", data = "KEY_V" },
            { description = "B", data = "KEY_B" }, { description = "G", data = "KEY_G" } },
        default = "KEY_V",
    },
    {
        name = "first_tips",
        label = "首次玩法提示",
        options = { { description = "开启", data = true }, { description = "关闭", data = false } },
        default = true,
    },
    {
        name = "capture_base",
        label = "满血基础捕获率",
        options = {
            { description = "15%", data = 0.15 },
            { description = "20%（默认）", data = 0.2 },
            { description = "30%", data = 0.3 },
        },
        default = 0.2,
    },
    {
        name = "companion_limit",
        label = "每人同层放出的伙伴总数（驻守和随行合计）",
        options = {
            { description = "6", data = 6 },
            { description = "9", data = 9 },
            { description = "12", data = 12 },
            { description = "16", data = 16 },
            { description = "25（默认）", data = 25 },
        },
        default = 25,
    },
    {
        name = "base_radius",
        label = "基地半径（地皮）",
        options = {
            { description = "12", data = 48 },
            { description = "18", data = 72 },
            { description = "25", data = 100 },
        },
        default = 100,
    },
}
