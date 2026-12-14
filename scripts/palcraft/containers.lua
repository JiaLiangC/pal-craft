local M = {}

local function grid(xs, ys)
    local slots = {}
    for _, y in ipairs(ys) do
        for _, x in ipairs(xs) do slots[#slots + 1] = Vector3(x, y, 0) end
    end
    return slots
end

-- Native inventory actions handle full backpacks, stacking and locked items.
local function withdraw(inst, doer)
    if not require("palcraft/access").CanShare(inst, doer) then return end
    local container = inst.components.container
    for i = 1, container:GetNumSlots() do
        if container:GetItemInSlot(i) ~= nil then container:MoveItemFromAllOfSlot(i, doer, doer) end
    end
end

local function begin(inst, doer)
    inst.components.pal_nursery:Begin(doer)
end

local function button(text, x, y, fn, valid)
    return { text = text, position = Vector3(x, y, 0), validfn = valid, fn = function(inst, doer)
        local container = inst.components.container
        if container ~= nil then
            if container:IsOpenedBy(doer) and require("palcraft/rules").AlivePlayer(doer)
                and not container.readonlycontainer then fn(inst, doer) end
        elseif inst.replica.container ~= nil and not inst.replica.container:IsBusy() then
            -- DST resolves the button from the opened server container, not the client.
            SendRPCToServer(RPC.DoWidgetButtonAction, nil, inst)
        end
    end }
end

local function layouts()
    return {
        pc_sphere_bag = {
            skin = "leather", icon = "sphere_full", title = "伙伴球袋", width = 390, height = 442,
            slots = grid({ -90, 0, 90 }, { 81, -3, -87 }), trim = "slot_brass",
        },
        pc_pal_beefalo = {
            skin = "leather", icon = "cargo", title = "随行驮包", width = 510, height = 450,
            slots = grid({ -147, 0, 147 }, { 83, 3, -77 }), trim = "slot_leather",
            button = button("全部取出", 96, -161, withdraw),
        },
        pc_flesh_nursery = {
            skin = "nest", icon = "nursery", title = "血肉孵化巢", width = 604, height = 450,
            slots = { Vector3(-218, 46, 0), Vector3(-108, 46, 0),
                Vector3(6, 46, 0), Vector3(112, 46, 0), Vector3(231, 46, 0) },
            trim = "slot_iron", brass = { [1] = true, [2] = true, [5] = true },
            button = button("开始孵化", 0, -163, begin),
        },
        pc_pal_furnace = {
            skin = "furnace", icon = "smelt", title = "伙伴熔炉", width = 572, height = 430,
            slots = grid({ -212, -132, -52 }, { 74, -6, -86 }), trim = "slot_iron",
        },
        pc_pal_workshop = {
            skin = "panel", icon = "workshop", title = "自动补给台", width = 596, height = 430,
            slots = grid({ 65, 145, 225 }, { 74, -6, -86 }), trim = "slot_brass",
        },
        pc_pal_feeder = {
            skin = "leather", icon = "feeder", title = "伙伴食槽", width = 514, height = 358,
            slots = { Vector3(-168, 37, 0), Vector3(-84, 37, 0), Vector3(0, 37, 0),
                Vector3(84, 37, 0), Vector3(168, 37, 0), Vector3(-126, -45, 0),
                Vector3(-42, -45, 0), Vector3(42, -45, 0), Vector3(126, -45, 0) },
            trim = "slot_brass",
        },
        pc_pal_storage = {
            skin = "panel", icon = "storage", title = "伙伴分类箱", width = 386, height = 434,
            slots = grid({ -94, 0, 94 }, { 78, -6, -90 }), trim = "slot_iron",
        },
        pc_pal_supply_crate = {
            skin = "panel", icon = "supply", title = "伙伴补给仓", width = 540, height = 428,
            slots = grid({ -32, 55, 142 }, { 76, -6, -88 }), trim = "slot_brass",
        },
    }
end

function M.Install()
    local containers = require("containers")
    local UI = require("palcraft/forgeui")
    local specs = layouts()
    local function register(name, itemtest)
        local spec, slotbg = specs[name], {}
        for i = 1, #spec.slots do
            local key = spec.brass and spec.brass[i] and "slot_brass" or spec.trim
            slotbg[i] = { atlas = UI.atlas, image = UI.tex(key) }
        end
        local widget = {
            pos = Vector3(0, 206, 0), side_align_tip = spec.width / 2 + 8,
            bgatlas = UI.atlas, bgimage = UI.tex(spec.skin), buttoninfo = spec.button,
            slotpos = spec.slots, slotbg = slotbg,
            bganim_visualfn = function(bganim, inst, doer)
                require("widgets/pc_container").Decorate(bganim.parent, inst, doer, spec)
            end,
        }
        containers.params[name] = { widget = widget, type = "chest", itemtestfn = itemtest }
    end
    register("pc_sphere_bag", function(_, item)
        return item:HasTag("pal_sphere") and not (item._pal_inflight and item._pal_inflight:value())
    end)
    register("pc_pal_storage", function(_, item) return not item:HasTag("irreplaceable") end)
    register("pc_pal_beefalo")
    register("pc_pal_supply_crate", function(_, item) return not item:HasTag("pal_sphere") and not item:HasTag("irreplaceable") end)
    local workshop_items = { berries = true, seeds = true, rocks = true, twigs = true, flint = true,
        petals = true, nightmarefuel = true, pc_pal_ration = true, pc_pal_toolkit = true, pc_pal_spiritfeed = true }
    register("pc_pal_workshop", function(_, item) return workshop_items[item.prefab] == true end)
    register("pc_pal_feeder", function(_, item)
        if require("palcraft/ecology").IsSpecialFood(item.prefab) then return true end
        for _, tag in ipairs({ "edible_MEAT", "edible_VEGGIE", "edible_GENERIC", "edible_GOODIES", "edible_SEEDS", "edible_INSECT", "preparedfood" }) do
            if item:HasTag(tag) then return true end
        end
        return false
    end)
    local furnace_items = { rocks = true, charcoal = true, moonglass = true, thulecite_pieces = true,
        cutstone = true, moonrocknugget = true, thulecite = true }
    register("pc_pal_furnace", function(_, item) return furnace_items[item.prefab] == true end)
    register("pc_flesh_nursery", function(container, item, slot)
        local filled = item:HasTag("pal_sphere") and item._pal_filled ~= nil and item._pal_filled:value()
        if slot == nil then
            return filled or item.prefab == "honey" or item.prefab == "royal_jelly" or item.prefab == "tallbirdegg"
                or item.prefab == "lavae_egg" or item.prefab == "opalpreciousgem"
        end
        if slot == 1 or slot == 2 then
            return filled and (container:GetItemInSlot(slot) == nil or container:GetItemInSlot(slot) == item)
        end
        if slot == 3 then return item.prefab == "honey" or item.prefab == "royal_jelly" end
        if slot == 4 then return item.prefab == "tallbirdegg" or item.prefab == "lavae_egg" or item.prefab == "opalpreciousgem" end
        if slot == 5 then return container.inst._pal_insertoutput == true and item:HasTag("pal_sphere") end
        return false
    end)
    containers.params.pc_flesh_nursery.usespecificslotsforitems = true
end
return M
