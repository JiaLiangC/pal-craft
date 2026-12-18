name = "Pet Together 宠伴同行 | 捉宠进化 · 宠物营地与探险"
description = [[【单人开荒与联机皆宜 · 种田探险随心切换】
专为《饥荒联机版》打造的原生手绘木刻风宠物养成与营地陪伴模组！

▶ 无论你喜欢怎么玩，都能玩得舒服又尽兴
• 单人开荒 & 走位一般的玩家：带上亲手养大的宠物小队并肩作战——前排护主抗伤、蜜蜂治疗续航、长按 V 键（0.18秒）展开战斗轮盘一键集火或全员撤回，大幅降低 Boss 战与洞穴/远海探索难度，不再被一个人打怪、风筝走位劝退。
• 不喜欢战斗、偏爱种田建家的玩家：安心和宠物一起经营热闹温馨的营地，把巡逻打怪和守卫家园放心地交给守卫宠物！
• 种田腻了想换换口味：随时整队带上培养好的强力宠物走出家门，一起去探索未知、挑战 16 位原版强敌 Boss 与暗影/月亮双终局，让整局游戏体验越玩越丰富！

▶ 27 种原版生态生物可收服，每种都有独特特色
猪人伐木补种、皮弗娄牛中转运货、猎犬巡逻守家、火犬帮忙做饭取暖、冰犬控温护主、蜜蜂采蜜治疗、兔人在开好的农田里播种收菜，还有洞穴蝙蝠与暗影猴夜间值守……27 种永恒领域原生生物各有专长，绝不重样！全部支持二阶分支进化（44 种进化形态），野外偶遇还有机会收服罕见稀有配色外观；最高培养至 Lv.20，自由搭配 3 技能 + 1 件贴身装备，支持血肉孵化巢亲代遗传与不变石留住幼崽模样。

▶ 会自己运转的热闹营地（出门探险也不停工）
只要让宠物吃饱睡好，它们就会像真正的营地伙伴一样忙活起来：伐木补苗、农田播种收获、采矿采蜜、在野外箱子与主仓之间接力运货、把钓上的活鱼乖乖存进船上的锡鱼宾（鱼仓）保鲜，累了还会自己去泡温泉、回窝睡觉。把合适的建筑摆在一起还能点亮温馨的营地加成，多余物资可以打包进贡箱跟猪王换稀有奖励。就算你出远门探图、下洞穴好几天，回家依然满仓补给；联机时路过树林和公路，还会偶遇正在干活、扛着木头从你身边经过的宠物！

▶ 纯手绘饥荒木刻美术 & 原生舒适手感
161 套纯手绘饥荒木刻素材（98 套独立宠物动画 + 12 座原创建筑 + 暖木羊皮纸管理界面），搭配沃尔特风战斗轮盘与不挡视野的深木动态铃铛；捕获率、快捷键与伙伴上限均可按需自由配置。]]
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
