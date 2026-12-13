local registry = require("palcraft/registry")
local calendar = require("palcraft/calendar")
local access = require("palcraft/access")

local PalRest = Class(function(self, inst)
    self.inst = inst
    self.spa = false
    inst:ListenForEvent("onbuilt", function(_, data) self.owner = data ~= nil and data.builder ~= nil and data.builder.userid or nil end)
    self.task = inst:DoPeriodicTask(2, function() self:Tick() end)
end)

function PalRest:Tick()
    -- Night recovery is settled by the sleeping pet, including its station bonus.
    if TheWorld.state.isnight then return end
    for pet in registry.Members() do
        if pet:IsValid() and pet.components.pal_sanity ~= nil
            and not pet.components.health:IsDead() and pet:GetDistanceSqToInst(self.inst) <= 5 ^ 2 then
            local sanity = pet.components.pal_sanity
            local worker = pet.components.pal_worker
            if not pet.components.combat.target and not sanity:IsShadow() and access.CanShare(self.inst, pet)
                and (worker.rest_target == self.inst or (worker.rest_target == nil and self.spa and sanity.stage == "broken"))
                and (pet._pal_rest_tick == nil or GetTime() - pet._pal_rest_tick >= 1.9) then
                pet._pal_rest_tick = GetTime()
                local workplace = self.inst.components.pal_workplace
                local career = pet.components.pal_career
                local quality = workplace ~= nil and career ~= nil and career:GetHome() == self.inst and workplace.quality or 1
                local recovery = pet.components.pal_genetics:Multiplier("rest_sanity")
                if self.spa then sanity:Calm(96 * calendar.ToDays(2) * recovery)
                elseif not worker.working then sanity:Calm(24 * quality * calendar.ToDays(2) * recovery) end
                if self.spa and sanity.hunger > 0 then pet.components.health:DoDelta(120 * calendar.ToDays(2), true, "pal_spa") end
            end
        end
    end
end

function PalRest:OnSave() return { owner = self.owner } end
function PalRest:OnLoad(saved) if type(saved) == "table" then self.owner = saved.owner end end

function PalRest:OnRemoveFromEntity()
    if self.task ~= nil then self.task:Cancel() end
end
return PalRest
