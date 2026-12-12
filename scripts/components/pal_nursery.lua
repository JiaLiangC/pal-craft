local record = require("palcraft/record")
local species = require("palcraft/species")
local traits = require("palcraft/traits")
local tuning = require("palcraft/tuning")
local items = require("palcraft/items")
local access = require("palcraft/access")
local calendar = require("palcraft/calendar")
local PalNursery = Class(function(self, inst)
    self.inst = inst
    self.owner = nil
    self.mutation_misses = 0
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
    if a == nil or b == nil or a.owner ~= b.owner then return end
    local base = access.BaseFor(self.inst, a.owner)
    if a.owner ~= self.owner and (base == nil or not access.CanUse(base, self.owner)) then return end
    if species.Get(a.species).family ~= species.Get(b.species).family then return end
    local ingredient = container:GetItemInSlot(3)
    if ingredient == nil or (ingredient.prefab ~= "honey" and ingredient.prefab ~= "royal_jelly") then return end
    local advanced = ingredient.prefab == "royal_jelly"
    local count = ingredient.components.stackable ~= nil and ingredient.components.stackable:StackSize() or 1
    if count < (advanced and 1 or 3) then return end
    local family = species.Get(a.species).family
    local catalyst = container:GetItemInSlot(4)
    if family == "bird" and (catalyst == nil or catalyst.prefab ~= "tallbirdegg") then return end
    if family == "lavae" and (catalyst == nil or catalyst.prefab ~= "lavae_egg") then return end
    return a, b, family, advanced
end

function PalNursery:Refresh()
    self.inst._pal_ready:set(self.offspring == nil and self:Parents() ~= nil)
end

function PalNursery:Begin(doer)
    if not require("palcraft/rules").AlivePlayer(doer) or self.offspring ~= nil then return false end
    local first, second, family, advanced = self:Parents()
    if first == nil or first.owner ~= doer.userid then return false end
    local kind = math.random() < 0.5 and first.species or second.species
    local mutation = advanced and family == "hound" and ((first.species == "firehound" and second.species == "icehound")
        or (first.species == "icehound" and second.species == "firehound"))
    local society = TheWorld.components.pal_society
    if mutation then
        local misses = society ~= nil and society:MutationMisses(doer.userid) or self.mutation_misses
        if misses >= (tuning.MUTATION_PITY or 10) - 1 or math.random() < 0.1 then kind = "frostfirehound" end
    end
    local offspring = record.Validate({ version = 3, species = kind, health = 1, tail = true,
        career = require("palcraft/career_data").New(kind, "born"),
        owner = doer.userid, hunger = 100, sanity = 100, traits = traits.Breed(first.traits, second.traits, advanced) })
    if offspring == nil then return false end
    local container = self.inst.components.container
    container:Close()
    self.offspring = offspring
    if mutation then
        local success = kind == "frostfirehound"
        if society ~= nil then society:RecordMutation(doer.userid, success) end
        self.mutation_misses = success and 0 or math.min((tuning.MUTATION_PITY or 10) - 1, self.mutation_misses + 1)
    end
    container.canbeopened = false
    items.Consume(container, advanced and "royal_jelly" or "honey", advanced and 1 or 3)
    if family == "bird" then items.Consume(container, "tallbirdegg", 1) end
    if family == "lavae" then items.Consume(container, "lavae_egg", 1) end
    self:Schedule(advanced and (tuning.INCUBATION_ADVANCED_TIME or tuning.INCUBATION_TIME)
        or (tuning.INCUBATION_BASIC_TIME or calendar.ToSeconds(1)))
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
        mutation_misses = self.mutation_misses,
        remaining = self.endtime ~= nil and math.max(0, self.endtime - GetTime()) or nil }
end
function PalNursery:OnLoad(data)
    if data ~= nil then
        self.owner, self.offspring = data.owner, data.offspring
        self.mutation_misses = type(data.mutation_misses) == "number" and math.max(0, math.min(999, math.floor(data.mutation_misses))) or 0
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
