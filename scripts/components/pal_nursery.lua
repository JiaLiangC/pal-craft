local record = require("palcraft/record")
local species = require("palcraft/species")
local traits = require("palcraft/traits")
local tuning = require("palcraft/tuning")
local items = require("palcraft/items")
local PalNursery = Class(function(self, inst)
    self.inst = inst
    self.owner = nil
    inst:ListenForEvent("onbuilt", function(_, data)
        self.owner = data ~= nil and data.builder ~= nil and data.builder.userid or nil
    end)
    inst:ListenForEvent("itemget", function() self:Refresh() end)
    inst:ListenForEvent("itemlose", function() self:Refresh() end)
end)

function PalNursery:Parents()
    local container = self.inst.components.container
    local first, second = container:GetItemInSlot(1), container:GetItemInSlot(2)
    if first == nil or second == nil or first.components.pal_capture == nil or second.components.pal_capture == nil then return end
    local a, b = record.Validate(first.components.pal_capture.record), record.Validate(second.components.pal_capture.record)
    if a == nil or b == nil or a.owner ~= b.owner or a.owner ~= self.owner then return end
    if species.Get(a.species).family ~= species.Get(b.species).family then return end
    local jelly = container:GetItemInSlot(3)
    if jelly == nil or jelly.prefab ~= "royal_jelly" then return end
    local family = species.Get(a.species).family
    local catalyst = container:GetItemInSlot(4)
    if family == "bird" and (catalyst == nil or catalyst.prefab ~= "tallbirdegg") then return end
    if family == "lavae" and (catalyst == nil or catalyst.prefab ~= "lavae_egg") then return end
    return a, b, family
end

function PalNursery:Refresh()
    self.inst._pal_ready:set(self.offspring == nil and self:Parents() ~= nil)
end

function PalNursery:Begin(doer)
    if self.owner ~= doer.userid or self.offspring ~= nil then return false end
    local first, second, family = self:Parents()
    if first == nil then return false end
    local kind = math.random() < 0.5 and first.species or second.species
    if family == "hound" and ((first.species == "firehound" and second.species == "icehound")
        or (first.species == "icehound" and second.species == "firehound")) and math.random() < 0.1 then
        kind = "frostfirehound"
    end
    local offspring = record.Validate({ version = 3, species = kind, health = 1, tail = true,
        career = require("palcraft/career_data").New(kind, "born"),
        owner = self.owner, hunger = 100, sanity = 100, traits = traits.Breed(first.traits, second.traits) })
    if offspring == nil then return false end
    local container = self.inst.components.container
    container:Close()
    self.offspring = offspring
    container.canbeopened = false
    items.Consume(container, "royal_jelly", 1)
    if family == "bird" then items.Consume(container, "tallbirdegg", 1) end
    if family == "lavae" then items.Consume(container, "lavae_egg", 1) end
    self:Schedule(tuning.INCUBATION_TIME)
    self:Refresh()
    return true
end

function PalNursery:Schedule(remaining)
    if self.task ~= nil then self.task:Cancel() end
    self.endtime = GetTime() + remaining
    self.inst._pal_progress:set(1)
    self.task = self.inst:DoTaskInTime(remaining, function() self:Finish() end)
end

function PalNursery:Finish()
    if self.offspring == nil then return end
    local data = record.Validate(self.offspring)
    if data == nil then return end
    local sphere = SpawnPrefab(species.Get(data.species).tier > 1 and "pc_ancient_sphere" or "pc_pal_sphere")
    if sphere == nil then self:Schedule(10) return end
    sphere.components.pal_capture:SetRecord(data)
    self.offspring, self.endtime, self.task = nil, nil, nil
    local container = self.inst.components.container
    container.canbeopened = true
    self.inst._pal_progress:set(100)
    self.inst._pal_insertoutput = true
    local stored = container:GiveItem(sphere, 5)
    self.inst._pal_insertoutput = nil
    if not stored then items.Drop(sphere, self.inst) end
    self:Refresh()
end

function PalNursery:OnSave()
    return { owner = self.owner, offspring = self.offspring,
        remaining = self.endtime ~= nil and math.max(0, self.endtime - GetTime()) or nil }
end
function PalNursery:OnLoad(data)
    if data ~= nil then
        self.owner, self.offspring = data.owner, data.offspring
        if self.offspring ~= nil then
            self.inst:DoTaskInTime(0, function()
                self.inst.components.container.canbeopened = false
                self:Schedule(math.max(0, tonumber(data.remaining) or tuning.INCUBATION_TIME))
            end)
        end
        self.inst:DoTaskInTime(0, function() self:Refresh() end)
    end
end
function PalNursery:OnRemoveFromEntity()
    if self.task ~= nil then self.task:Cancel() end
end
return PalNursery
