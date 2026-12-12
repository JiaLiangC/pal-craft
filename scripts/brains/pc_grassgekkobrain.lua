require("behaviours/chaseandattack")
require("behaviours/follow")
require("behaviours/standstill")
require("behaviours/palwork")
local rules = require("palcraft/rules")

local PalBrain = Class(Brain, function(self, inst)
    Brain._ctor(self, inst)
end)

function PalBrain:OnStart()
    self.bt = BT(self.inst, PriorityNode({
        WhileNode(function()
            return self.inst.components.pal_sanity:IsShadow()
        end, "Destroy base", PalWork(self.inst, true)),
        WhileNode(function()
            return self.inst.components.pal_upkeep ~= nil and self.inst.components.pal_upkeep.data.deserted
        end, "Leave the camp", PalWork(self.inst, "desert")),
        WhileNode(function()
            return rules.CanFight(self.inst, self.inst.components.combat.target)
        end, "Assist owner", ChaseAndAttack(self.inst, 8, 16)),
        WhileNode(function()
            local worker = self.inst.components.pal_worker
            return worker.returning or worker.standby or worker.pending_base_id ~= nil
        end, "Hold position or return", PalWork(self.inst, "hold")),
        WhileNode(function()
            return self.inst.components.pal_worker:NeedsRecovery()
        end, "Food and rest", PalWork(self.inst, "recover")),
        WhileNode(function()
            return self.inst.components.pal_worker.quick ~= nil
        end, "Field command", PalWork(self.inst, "quick")),
        WhileNode(function()
            return self.inst.components.pal_worker.job ~= nil
        end, "Base work", PalWork(self.inst, false)),
        PalWork(self.inst, "leisure"),
        Follow(self.inst, function(inst)
            if not inst.components.pal_sanity:CanAct() then return nil end
            local worker = inst.components.pal_worker
            if worker.standby then return nil end
            local base = worker.base
            if worker:Level("guard") > 0 and base ~= nil and base:IsValid()
                and not require("palcraft/readiness").CanPatrol(inst) then return base end
            local station = inst.components.pal_career ~= nil and inst.components.pal_career:GetStation() or nil
            if station ~= nil then return station end
            if base ~= nil and base:IsValid() then return base end
            return inst.components.pal_companion:GetOwnerPlayer()
        end, 2, 3, 5),
        StandStill(self.inst),
    }, 0.5))
end

return PalBrain
