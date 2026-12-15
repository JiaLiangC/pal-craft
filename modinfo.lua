name = "暗影工坊 Pal-Craft | 宝可梦式捕捉 · 幻兽帕鲁式建家"
description = "结识27种伙伴，培养至Lv.20，搭配3个技能与1件装备。吃饱睡好建营地，挑战饥荒Boss与暗影/月亮双终局。长按V一秒下达战斗指令，按键可配置。0.8.0开发预览版，仅使用v4独立测试存档。"
author = "Pal-Craft Project"
version = "0.8.0"
api_version = 10
dst_compatible = true
dont_starve_compatible = false
reign_of_giants_compatible = false
all_clients_require_mod = true
client_only_mod = false
server_filter_tags = { "Pal-Craft", "Companions" }

configuration_options = {
    {
        name = "combat_wheel_key",
        label = "战斗轮盘（长按 1 秒）",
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
