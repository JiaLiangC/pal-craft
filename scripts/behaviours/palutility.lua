local utility = require("palcraft/utility_ai")

-- Children are executors, not a priority list. Keep DST's child traversal
-- for sleep, debugging and teardown; reset only the displaced behaviour.
local UtilitySelector = Class(BehaviourNode, function(self, inst, actions)
    local children = {}
    for _, node in pairs(actions) do children[#children + 1] = node end
    BehaviourNode._ctor(self, "PalUtility", children)
    self.inst, self.actions = inst, actions
end)

function UtilitySelector:GetSleepTime()
    return math.max(0, (self.nextupdatetime or 0) - GetTime())
end

function UtilitySelector:DBString()
    local w = self.inst.components.pal_worker
    local choice = w and w.decision
    if not choice then return "no decision" end
    return choice.mode .. ": " .. choice.reason .. (choice.score and string.format(" %.1f", choice.score) or "")
end

function UtilitySelector:Visit()
    local pet = self.inst
    local w = pet.components.pal_worker
    local mode, target, reason, score = utility.Choose(w)
    local node = self.actions[mode]
    local previous = w.decision
    if self.active and (node ~= self.active or not previous or previous.target ~= target) then
        -- Stop() is tree teardown: it would unsubscribe ChaseAndAttack.
        self.active:Reset()
    end
    if mode ~= "recover" and not w.virtual and (w.in_routine or w.rest_reservation) then
        w:ExitRoutine()
    end
    if mode ~= "leisure" then w.invite_until = nil end
    if reason == "cautious" and (not previous or previous.reason ~= reason or pet.components.combat.target) then
        require("palcraft/pal_combat").Escape(pet)
    end
    if mode ~= "combat" and pet.components.combat.target and not w.virtual and
        (mode ~= "wait" or reason == "recall") and not pet._pal_defense then
        pet.components.combat:SetTarget(nil)
    end
    local choice = previous or {}
    choice.mode, choice.target, choice.reason, choice.score = mode, target, reason, score
    w.decision, self.active = choice, node
    self.status = RUNNING
    self:Sleep(utility.PERIOD)
    -- No executor while a forced movement or a committed SG state owns control.
    if not node then return end
    node:Visit(target, reason)
    if node.status == FAILED and (mode == "follow" or mode == "leisure") then
        self.active = self.actions.idle
        self.active:Visit()
    end
end

function UtilitySelector:OnStop()
    local w = self.inst.components.pal_worker
    if w then
        w:ForgetDecisions()
        if not w.virtual then
            w:CancelJob()
            w:ExitRoutine()
        end
    end
end

return UtilitySelector
