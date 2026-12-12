local M = {}
function M.Install()
    local containers = require("containers")
    local widget = containers.params.treasurechest.widget
    local function register(name, itemtest)
        containers.params[name] = { widget = widget, type = "chest", itemtestfn = itemtest }
    end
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
            return filled or item.prefab == "honey" or item.prefab == "royal_jelly" or item.prefab == "tallbirdegg" or item.prefab == "lavae_egg"
        end
        if slot == 1 or slot == 2 then
            return filled and (container:GetItemInSlot(slot) == nil or container:GetItemInSlot(slot) == item)
        end
        if slot == 3 then return item.prefab == "honey" or item.prefab == "royal_jelly" end
        if slot == 4 then return item.prefab == "tallbirdegg" or item.prefab == "lavae_egg" end
        if slot == 5 then return container.inst._pal_insertoutput == true and item:HasTag("pal_sphere") end
        return false
    end)
    containers.params.pc_flesh_nursery.usespecificslotsforitems = true
end
return M
