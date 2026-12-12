name = "Pal-Craft: Eternal Realms"
description = "23 种伙伴、14 类工种和 56 项词条，涵盖打工、摸鱼、干饭、社交等网梗。各有专精、短板和食性，按游戏天经营后勤。开发预览版；本地检查及专服冒烟已通过，联机与长期平衡待验收。"
author = "Pal-Craft Project"
version = "0.3.3"
api_version = 10
dst_compatible = true
dont_starve_compatible = false
reign_of_giants_compatible = false
all_clients_require_mod = true
client_only_mod = false
server_filter_tags = { "Pal-Craft", "Companions" }

configuration_options = {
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
        label = "每人当前世界人数硬上限（仍需资源支持）",
        options = {
            { description = "6", data = 6 },
            { description = "9（默认）", data = 9 },
            { description = "12", data = 12 },
        },
        default = 9,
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
