-- Run from the repository root with Lua 5.1. Only the engine API is stubbed.
package.path = "./scripts/?.lua;./tests/?.lua;" .. package.path
local S = require("support")
S.reset()
local Widget = require("ui_support")()
local UI = require("palcraft/strings")
local Management = require("screens/palmanagementscreen")
local Archive = require("screens/pcarchivescreen")

function Widget:SetColour(...) self.colour = {...} end
function Widget:EnableWordWrap(value) self.wrap = value end
function Widget:SetFont(font) self.font = font end
function Widget:SetTruncatedString(value, width, limit)
    self.text, self.limit = value, limit
end

local function emit(...)
    local fields = {...}
    for i, field in ipairs(fields) do
        fields[i] = tostring(field):gsub("[\t\r]", " "):gsub("\n", "\\n")
    end
    print(table.concat(fields, "\t"))
end

local function draw(node, x, y)
    if node.shown == false or node.inst.valid == false then return end
    local p = node:GetPosition()
    x, y = x+p.x, y-p.y
    if node.name == "text" and node.text and node.text ~= "" then
        local region = node.region or {0,0}
        emit("text", x, y, region[1], region[2], node.pc_size or node.size, node.align or 0,
            node.wrap and 1 or 0, node.limit or 0, table.concat(node.colour or {1,1,1,1}, ","), node.text)
    elseif node.texture and node.texture ~= "pc_hitbox.tex" then
        emit("image", x, y, assert(node.width), assert(node.height), node.atlas, node.texture,
            table.concat(node.tint or {1,1,1,1}, ","))
    end
    for _, child in ipairs(node.children) do draw(child, x, y) end
end

local function shot(id, title, screen, reference)
    emit("page", id, title, reference or "-")
    draw(screen, 480, 320)
end

-- Fixed sample data makes successive renders comparable without a world save.
local pals = {}
for i, species in ipairs({"icehound","hound","firehound","beefalo","pigman","bee","catcoon","rabbit"}) do
    pals[i] = {id=i, name=UI.Species[species], species_id=species, active=true,
        level=i == 5 and 20 or 12, stage="morphed", status="在岗", state="idle",
        health=138, maxhealth=200, hunger=86, mood=93, xp=76, xp_next=120,
        attribute=i == 1 and "ice" or "neutral", abilities={"tough_claws"},
        skills={"work_chant","timber_combo","replant"}, can_evolve=true}
end
local data = {name="灰松营地", level=5, workers=6, worker_limit=20, followers=1, follower_limit=3,
    pals=pals, season={name="autumn", days_remaining=16}, food_days=4.5,
    nursery={parents={pals[3],pals[1]}}, vein={durability=70, available=true},
    warehouses={}, stock={can_edit=true,items={}}, encyclopedia={},
    wanderers={{id=9,name="发条战车",species_id="rook",days_left=2,can_visit=true}},
    tribute={categories={timber={available=true}, honey_ore={available=true}}}}
for i, label in ipairs({"木材","石料","草料","口粮","蜂蜜"}) do
    data.warehouses[i] = {id=i, guid=i, name=label.."仓", authorized=true, can_edit=true}
    data.stock.items[i] = {label=label, count=i*9, days=i*1.4, shortage=i==1}
end
for _, pal in ipairs(pals) do data.encyclopedia[pal.species_id]={} end

local profile = Management(data, "pals")
shot("profile", "伙伴详情", profile, "12")
profile.controls.broster5.onclick()
local card = profile.controls.profile
card.tab = 2
card:Render()
shot("growth", "进化", profile, "12b")
card:OpenDrawer("gear")
shot("gear", "换装空状态", profile)
local nursery = Management(data, "facilities")
shot("nursery", "孵化巢", nursery, "15b")
nursery.controls.bparent11.onclick()
nursery.controls.bparent22.onclick()
nursery.controls.bnurseryStart.onclick()
shot("confirm", "孵化确认", nursery)
nursery:Back()
nursery.controls.bfacilityTab3.onclick()
shot("vein", "矿脉", nursery, "15c")
local warehouse = Management(data, "warehouse")
shot("warehouse", "备货", warehouse, "14")
warehouse.controls.bbox_pageNext.onclick()
shot("warehouse2", "仓库翻页", warehouse)
shot("archive", "收藏箱", Archive({entries=pals,capacity=48}), "15")
for _, scene in ipairs({
    {"base","营地","10"}, {"upgrade","升级","11"}, {"jobs","派工","13"},
    {"bosses","讨伐录","16"}, {"wanderers","访客","16b"},
    {"tribute","贡箱","16c"}, {"encyclopedia","图鉴","16d"},
}) do
    shot(scene[1], scene[2], Management(data, scene[1]), scene[3])
end
