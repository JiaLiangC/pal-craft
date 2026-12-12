local tuning = require("palcraft/tuning")
local economy = require("palcraft/economy")
local items = require("palcraft/items")
local access = require("palcraft/access")
local calendar = require("palcraft/calendar")
local logistics = require("palcraft/logistics")
local function recipe(id)
    for _, value in ipairs(tuning.AUTOSUPPLY_RECIPES) do if value.id == id then return value end end
end
local function copy(source)
    local result = {}
    for key, value in pairs(source or {}) do result[key] = value end
    return result
end
local PalAutosupply = Class(function(self, inst)
    self.inst, self.enabled, self.status = inst, true, "no_base"
    self.progress, self.elapsed, self.produced_rations = 0, 0, 0
    self.targets, self.produced, self.consumed, self.missing = {}, {}, {}, {}
    self.task = inst:DoPeriodicTask(2, function() self:Tick(2) end)
end)
function PalAutosupply:GetBase()
    local owner = access.Owner(self.inst)
    return owner ~= nil and access.BaseFor(self.inst, owner) or nil
end
function PalAutosupply:Targets()
    local base = self:GetBase()
    local level = base ~= nil and base.components.pal_base_terminal.level or 1
    return {
        pc_pal_ration = self.targets.pc_pal_ration or math.min(40, (tuning.BASE_LEVELS[level].workers or 3) * 4),
        pc_pal_toolkit = self.targets.pc_pal_toolkit or (2 + level * 2),
        pc_pal_spiritfeed = self.targets.pc_pal_spiritfeed or (1 + level),
    }
end
function PalAutosupply:SetTarget(prefab, count)
    if self:Targets()[prefab] == nil or type(count) ~= "number" or count ~= count then return false end
    self.targets[prefab] = math.floor(math.max(0, math.min(40, count)))
    return true
end
function PalAutosupply:Accepts(prefab)
    if not self.enabled then return false end
    local base = self:GetBase()
    if base == nil then return false end
    local level, targets = base.components.pal_base_terminal.level, self:Targets()
    for _, value in ipairs(tuning.AUTOSUPPLY_RECIPES) do
        if value.level <= level and value.cost[prefab] ~= nil and targets[value.output] > 0 then
            local reserve = prefab == "seeds" and tuning.AUTOSUPPLY_SEED_RESERVE or 0
            if items.Count(self.inst.components.container, prefab) < math.min(40, value.cost[prefab] * 3 + reserve) then return true end
        end
    end
    return false
end
function PalAutosupply:GetStatus()
    local current = recipe(self.recipe)
    local available, stored_reserved = {}, {}
    local sources = economy.WorkshopSources(self.inst)
    for _, entry in ipairs(tuning.AUTOSUPPLY_RECIPES) do
        available[entry.output] = economy.Count(sources, entry.output)
        local total = items.Count(self.inst.components.container, entry.output)
        for _, source in ipairs(sources) do
            if source.warehouse then total = total + items.Count(source.component, entry.output) end
        end
        stored_reserved[entry.output] = total - available[entry.output]
    end
    return { status = self.status, recipe = self.recipe, progress = current ~= nil and self.progress / current.duration * 100 or 0,
        remaining_time = current ~= nil and math.max(0, current.duration - self.progress) or 0, missing = copy(self.missing),
        enabled = self.enabled, targets = self:Targets(), produced = copy(self.produced), consumed = copy(self.consumed),
        elapsed = self.elapsed, remaining = self.remaining, reserved = { seeds = tuning.AUTOSUPPLY_SEED_RESERVE },
        available = available, stored_reserved = stored_reserved }
end
function PalAutosupply:DailyRationProduction()
    return self.elapsed > 0 and self.produced_rations / self.elapsed * calendar.SecondsPerDay() or 0
end
function PalAutosupply:Tick(dt)
    self.elapsed = math.min(1000000000, self.elapsed + dt)
    if not self.enabled then self.status = "disabled" return end
    local base = self:GetBase()
    if base == nil then self.status = "no_base" return end
    self.missing = {}
    local current = recipe(self.recipe)
    if current == nil then
        local sources, targets = economy.WorkshopSources(self.inst), self:Targets()
        local requested, unlocked = false, false
        for _, value in ipairs(tuning.AUTOSUPPLY_RECIPES) do
            if economy.Count(sources, value.output) < targets[value.output] then
                requested = true
                if value.level <= base.components.pal_base_terminal.level then
                    unlocked = true
                    local missing = {}
                    for prefab, count in pairs(value.cost) do
                        local reserve = prefab == "seeds" and tuning.AUTOSUPPLY_SEED_RESERVE or 0
                        local need = count + reserve - economy.Count(sources, prefab)
                        if need > 0 then missing[prefab] = need end
                    end
                    if next(missing) == nil and economy.SpendSources(sources, value.cost) then
                        self.recipe, self.progress, self.remaining, current = value.id, 0, value.amount, value
                        self.missing = {}
                        for prefab, count in pairs(value.cost) do self.consumed[prefab] = (self.consumed[prefab] or 0) + count end
                        break
                    end
                    for prefab, count in pairs(missing) do self.missing[prefab] = count end
                end
            end
        end
        if current == nil then self.status = unlocked and "missing_materials" or (requested and "locked" or "idle") return end
    end
    self.progress = math.min(current.duration, self.progress + dt)
    self.status = "crafting"
    if self.inst._pal_progress ~= nil then self.inst._pal_progress:set(math.floor(self.progress / current.duration * 100)) end
    if self.progress < current.duration then return end
    local output = SpawnPrefab(current.output)
    if output == nil then self.status = "output_full" return end
    local amount = self.remaining or current.amount
    if output.components.stackable ~= nil then output.components.stackable:SetStackSize(amount) end
    local container = self.inst.components.container
    if container:CanAcceptCount(output) < amount then output:Remove() self.status = "output_full" return end
    if not container:GiveItem(output, nil, nil, false) then
        if output:IsValid() then output:Remove() end
        self.status = "output_full"
        return
    end
    self.produced[current.output] = (self.produced[current.output] or 0) + amount
    logistics.Record(base.components.pal_base_terminal, "produced", current.output, amount)
    if current.output == "pc_pal_ration" then self.produced_rations = self.produced_rations + amount end
    self.recipe, self.remaining, self.progress, self.status = nil, nil, 0, "idle"
end
function PalAutosupply:OnSave()
    return { version = 1, enabled = self.enabled, targets = copy(self.targets), recipe = self.recipe,
        progress = self.progress, remaining = self.remaining, elapsed = self.elapsed,
        produced_rations = self.produced_rations, produced = copy(self.produced), consumed = copy(self.consumed) }
end
function PalAutosupply:OnLoad(saved)
    if type(saved) ~= "table" or saved.version ~= 1 then return end
    self.enabled = saved.enabled ~= false
    for prefab, count in pairs(type(saved.targets) == "table" and saved.targets or {}) do self:SetTarget(prefab, count) end
    local current = recipe(saved.recipe)
    if current ~= nil then
        self.recipe = current.id
        self.progress = math.max(0, math.min(current.duration, tonumber(saved.progress) or 0))
        self.remaining = math.max(1, math.min(current.amount, tonumber(saved.remaining) or current.amount))
    end
    for _, key in ipairs({ "elapsed", "produced_rations" }) do
        local value = tonumber(saved[key]) or 0
        self[key] = value == value and math.max(0, math.min(1000000000, value)) or 0
    end
    for _, key in ipairs({ "produced", "consumed" }) do
        for prefab, count in pairs(type(saved[key]) == "table" and saved[key] or {}) do
            if type(prefab) == "string" and #prefab <= 64 and type(count) == "number" and count == count and count >= 0 then
                self[key][prefab] = math.min(1000000000, count)
            end
        end
    end
end
function PalAutosupply:OnRemoveFromEntity() if self.task ~= nil then self.task:Cancel() end end
return PalAutosupply
