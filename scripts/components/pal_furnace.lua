local items = require("palcraft/items")
local calendar = require("palcraft/calendar")
local recipes = {
    { id = "stone", input = "rocks", count = 3, fuel = 1, output = "cutstone", amount = 1, days = 0.025 },
    { id = "moon", input = "moonglass", count = 3, fuel = 1, output = "moonrocknugget", amount = 1, days = 0.05 },
    { id = "ancient", input = "thulecite_pieces", count = 6, fuel = 1, output = "thulecite", amount = 1, days = 0.075 },
}
local PalFurnace = Class(function(self, inst)
    self.inst = inst
    self.progress = 0
end)

function PalFurnace:Recipe()
    local container = self.inst.components.container
    for _, recipe in ipairs(recipes) do
        if items.Count(container, recipe.input) >= recipe.count and items.Count(container, "charcoal") >= recipe.fuel then
            return recipe
        end
    end
end
function PalFurnace:CanSmelt() return self:Recipe() ~= nil end

function PalFurnace:Work(dt, worker)
    local recipe = self:Recipe()
    if recipe == nil then self.progress, self.recipe = 0, nil return false end
    if self.recipe ~= recipe.id then self.progress, self.recipe = 0, recipe.id end
    local proficiency = worker ~= nil and worker.components.pal_career ~= nil and worker.components.pal_career:SkillMultiplier("smelt") or 1
    self.progress = self.progress + dt * proficiency
    local duration = calendar.ToSeconds(recipe.days)
    self.inst._pal_progress:set(math.min(100, math.floor(self.progress / duration * 100)))
    if self.progress >= duration then
        local output = SpawnPrefab(recipe.output)
        if output == nil then return false end
        if output.components.stackable ~= nil then output.components.stackable:SetStackSize(recipe.amount) end
        local container = self.inst.components.container
        items.Consume(container, recipe.input, recipe.count)
        items.Consume(container, "charcoal", recipe.fuel)
        self.progress = 0
        if not container:GiveItem(output) then items.Drop(output, self.inst) end
        if worker ~= nil and worker.components.pal_career ~= nil then
            local base = worker.components.pal_career:GetBase()
            local logistics = require("palcraft/logistics")
            logistics.Record(base, "used", recipe.input, recipe.count)
            logistics.Record(base, "used", "charcoal", recipe.fuel)
            logistics.Record(base, "produced", recipe.output, recipe.amount)
            worker.components.pal_career:AddMetric("production", recipe.amount)
            worker.components.pal_career:AddMetric("jobs", 1)
        end
    end
    return true
end

function PalFurnace:OnSave() return { progress = self.progress, recipe = self.recipe } end
function PalFurnace:OnLoad(data)
    if data ~= nil then self.progress, self.recipe = math.max(0, tonumber(data.progress) or 0), data.recipe end
end
return PalFurnace
