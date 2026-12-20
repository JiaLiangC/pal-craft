local logistics = require("palcraft/logistics")
local items = require("palcraft/items")
local camp = require("palcraft/camp_state")
local recipes = {
    { id = "stone", cost = { rocks = 3, charcoal = 1 }, output = "cutstone", seconds = 12 },
    { id = "moon", cost = { moonglass = 3, charcoal = 1 }, output = "moonrocknugget", seconds = 24 },
    { id = "ancient", cost = { thulecite_pieces = 6, charcoal = 1 }, output = "thulecite", seconds = 36 },
    { id = "ley", cost = { nightmarefuel = 2, livinglog = 1, charcoal = 4 }, output = "pc_ley_essence", seconds = 36 },
}
local PalFurnace = Class(function(self, inst)
    self.inst, self.progress = inst, 0
    -- The native container freezes itemtestfn after WidgetSetup. Its canonical
    -- input/output whitelist lives in palcraft/containers with the widget.
end)
function PalFurnace:Sources()
    local access = require("palcraft/access")
    local baseinst = access.BaseFor(self.inst, access.Owner(self.inst))
    local base = baseinst and baseinst.components.pal_base_terminal
    local result = base and logistics.Sources(base) or {}
    table.insert(result, 1, { inst = self.inst, component = self.inst.components.container })
    return result, base
end
function PalFurnace:Recipe()
    local sources = self:Sources()
    for _, recipe in ipairs(recipes) do
        if not self.selected_recipe or self.selected_recipe == recipe.id then
            local enough = true
            for prefab, wanted in pairs(recipe.cost) do
                local count = 0
                for _, source in ipairs(sources) do count = count + (source.base and logistics.Available(source.base, source.inst, prefab) or items.Count(source.component, prefab)) end
                if count < wanted then enough = false end
            end
            if enough then return recipe end
        end
    end
end
function PalFurnace:CanSmelt() return self:Recipe() ~= nil end
function PalFurnace:HasOutput()
    local container = self.inst.components.container
    for _, recipe in ipairs(recipes) do
        if container and items.Count(container, recipe.output) > 0 then return true end
    end
    return false
end
function PalFurnace:Work(dt, worker)
    local recipe = self:Recipe()
    if not recipe or type(dt) ~= "number" or dt < 0 or dt ~= dt or dt == math.huge then return false end
    if self.recipe ~= recipe.id then self.progress, self.recipe = 0, recipe.id end
    self.progress = self.progress + dt
    self.inst._pal_progress:set(math.min(99, math.floor(self.progress / recipe.seconds * 100)))
    camp.Refresh(self.inst)
    if self.progress < recipe.seconds then return true end
    local output = SpawnPrefab(recipe.output)
    if not output then return false end
    local container = self.inst.components.container
    if container:CanAcceptCount(output) < 1 then output:Remove() return false end
    local stock, base = self:Sources()
    local escrow = logistics.Extract(stock, recipe.cost)
    if not escrow then output:Remove() return false end
    if not container:GiveItem(output) then if output:IsValid() then output:Remove() end logistics.Rollback(escrow) return false end
    logistics.ConsumeEscrow(escrow, base)
    logistics.Record(base, "produced", recipe.output, 1)
    if base then
        require("palcraft/camp_progress").Process(base,recipe.cost,recipe.output)
        base:MarkActivity("smelted", self.inst, worker)
        if worker then require("palcraft/field_skills").Cooperate(worker, "smelted", self.inst) end
        local chance = require("palcraft/pal_district").GetBonus(base, "fuel_refund_chance")
        if worker and require("palcraft/field_skills").Has(worker, "frugal_recipe") then chance = math.max(chance, .20) end
        if math.random() < chance then local fuel = SpawnPrefab("charcoal") if fuel and not container:GiveItem(fuel) then items.Drop(fuel, self.inst) end end
    end
    self.progress = 0 self.inst._pal_progress:set(0)
    self.inst:PushEvent("pal_smelted", { worker = worker, recipe = recipe.id })
    camp.Refresh(self.inst)
    if not (worker and worker.components.pal_worker and worker.components.pal_worker.virtual) then camp.Pulse(self.inst, "complete") end
    return true
end
function PalFurnace:OnSave() return { version = 4, recipe = self.recipe, progress = self.progress, selected_recipe = self.selected_recipe } end
function PalFurnace:OnLoad(saved)
    if not saved or saved.version ~= 4 then return end
    self.progress = type(saved.progress) == "number" and saved.progress == saved.progress and saved.progress < math.huge and math.max(0, saved.progress) or 0
    for _, recipe in ipairs(recipes) do
        if saved.recipe == recipe.id then self.recipe = recipe.id end
        if saved.selected_recipe == recipe.id then self.selected_recipe = recipe.id end
    end
    self.inst:DoTaskInTime(0, camp.Refresh)
end
return PalFurnace
