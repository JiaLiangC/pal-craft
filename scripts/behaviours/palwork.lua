PalWork = Class(BehaviourNode, function(self, inst, mode)
    BehaviourNode._ctor(self, "PalWork")
    self.inst, self.mode = inst, mode
end)

function PalWork:Visit()
    local worker = self.inst.components.pal_worker
    local running
    if self.mode == "recover" then running = worker:RecoveryStep()
    elseif self.mode == "flee" then running = require("palcraft/talents").Flee(self.inst)
    elseif self.mode == "hold" then running = worker:HoldStep()
    elseif self.mode == "quick" then running = require("palcraft/quick").Step(self.inst, 0.5)
    elseif self.mode == "leisure" then running = worker:LeisureStep()
    else running = worker:Step(0.5) end
    self.status = running and RUNNING or FAILED
    self:Sleep(0.5)
end

function PalWork:OnStop()
    local worker = self.inst.components.pal_worker
    worker.working = false
    if not self.mode then worker:CancelJob() end
    if self.mode == "recover" then worker:ExitRoutine() end
end

return PalWork
