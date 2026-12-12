PalWork = Class(BehaviourNode, function(self, inst, shadow)
    BehaviourNode._ctor(self, shadow and "PalShadowWork" or "PalWork")
    self.inst, self.shadow = inst, shadow
end)

function PalWork:Visit()
    local worker = self.inst.components.pal_worker
    local running
    if self.shadow == "recover" then running = worker:RecoveryStep()
    elseif self.shadow == "hold" then running = worker:HoldStep()
    elseif self.shadow == "quick" then running = require("palcraft/quick").Step(self.inst, 0.5)
    elseif self.shadow == "desert" then running = worker:DesertStep()
    elseif self.shadow == "leisure" then running = worker:LeisureStep()
    elseif self.shadow then running = worker:ShadowStep(0.5)
    else running = worker:Step(0.5) end
    self.status = running and RUNNING or FAILED
    self:Sleep(0.5)
end

function PalWork:OnStop()
    local worker = self.inst.components.pal_worker
    worker.working = false
    if not self.shadow then worker:CancelJob() end
    if self.shadow == "recover" then worker:ExitRoutine() end
end

return PalWork
