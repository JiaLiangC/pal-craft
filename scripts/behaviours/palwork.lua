local period = require("palcraft/utility_ai").PERIOD
local PalWork = Class(BehaviourNode, function(self, inst, mode)
    BehaviourNode._ctor(self, "PalWork")
    self.inst, self.mode = inst, mode
end)

function PalWork:Visit(target, reason)
    local worker = self.inst.components.pal_worker
    -- An event may wake the selector early. Do not credit another half
    -- second of work to the same running job just for reconsidering it.
    if (self.mode == "job" or self.mode == "quick") and self.status == RUNNING
        and self.nextupdatetime and GetTime() < self.nextupdatetime then return end
    local running
    if self.mode == "recover" then running = worker:RecoveryStep(target, reason)
    elseif self.mode == "defense" then running = require("palcraft/defense").Step(self.inst)
    elseif self.mode == "flee" then running = require("palcraft/talents").Flee(self.inst)
    elseif self.mode == "hold" then running = worker:HoldStep()
    elseif self.mode == "quick" then running = require("palcraft/quick").Step(self.inst, period)
    elseif self.mode == "leisure" then running = worker:LeisureStep()
    else running = worker:Step(period) end
    self.status = running and RUNNING or FAILED
    self:Sleep(period)
end

return PalWork
