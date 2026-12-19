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
            return rules.CanFight(self.inst, self.inst.components.combat.target)
        end, "Assist owner", ChaseAndAttack(self.inst, 8, 16)),
        WhileNode(function()
            local worker = self.inst.components.pal_worker
            return worker.returning or worker.standby or worker.pending_base_id ~= nil
        end, "Hold position or return", PalWork(self.inst, "hold")),
        WhileNode(function()
            return not self.inst._pal_defense and self.inst.pal_species.id == "butterfly"
                and require("palcraft/talents").Threatened(self.inst)
        end, "Flee without attacking", PalWork(self.inst, "flee")),
        WhileNode(function()
            -- WhileNode can reset a child without OnStop. Let RecoveryStep
            -- release the bed and clear in_routine once recovery ends.
            local worker = self.inst.components.pal_worker
            return worker.in_routine or worker:NeedsRecovery()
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
            local station = inst.components.pal_career ~= nil and inst.components.pal_career:GetStation() or nil
            if station ~= nil then return station end
            if base ~= nil and base:IsValid() then return base end
            return inst.components.pal_companion:GetOwnerPlayer()
        end, 2, 3, 5),
        StandStill(self.inst),
    }, 0.5))
end

return PalBrain
