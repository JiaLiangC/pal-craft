require("behaviours/chaseandattack")
require("behaviours/follow")
require("behaviours/standstill")
local PalWork = require("behaviours/palwork")
local UtilitySelector = require("behaviours/palutility")
local wake_events = { "attacked", "pal_combat_order", "pal_fed", "freeze", "unfreeze" }

local PalBrain = Class(Brain, function(self, inst)
    Brain._ctor(self, inst)
end)

function PalBrain:OnStart()
    local inst = self.inst
    self.bt = BT(inst, UtilitySelector(inst, {
        combat = ChaseAndAttack(inst, 8, 16),
        hold = PalWork(inst, "hold"),
        flee = PalWork(inst, "flee"),
        defense = PalWork(inst, "defense"),
        recover = PalWork(inst, "recover"),
        quick = PalWork(inst, "quick"),
        job = PalWork(inst, "job"),
        leisure = PalWork(inst, "leisure"),
        follow = Follow(inst, function()
            local choice = inst.components.pal_worker.decision
            return choice and choice.target
        end, 2, 3, 5),
        idle = StandStill(inst),
    }))
    self._wake = function()
        if not self.stopped and not self.paused then self:ForceUpdate() end
    end
    for _, event in ipairs(wake_events) do inst:ListenForEvent(event, self._wake) end
end

function PalBrain:OnStop()
    for _, event in ipairs(wake_events) do self.inst:RemoveEventCallback(event, self._wake) end
end

return PalBrain
