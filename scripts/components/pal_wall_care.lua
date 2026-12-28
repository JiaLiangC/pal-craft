-- Only added to a verified new deployment. A native wall begins at half
-- health, so being below max health alone is not evidence of damage.
local WallCare = Class(function(self, inst)
    self.inst, self.revision = inst, 0
    self.peak = inst.components.health.currenthealth
    inst:ListenForEvent("healthdelta", function(_, data)
        if not data or data.cause == "file_load" or type(data.oldpercent) ~= "number"
            or type(data.amount) ~= "number" or data.amount == 0 then return end
        local health = inst.components.health
        local before = data.oldpercent * health.maxhealth
        if before == health.currenthealth then return end
        self.revision = self.revision+1
        self.peak = math.max(self.peak,before,health.currenthealth)
        if data.amount < 0 and health.currenthealth < before then self.damaged = true end
        if health.currenthealth >= self.peak then self.damaged = nil end
    end)
end)

function WallCare:OnSave()
    if not self.owner then return end
    return {version=4, add_component_if_missing=true, owner=self.owner, prefab=self.inst.prefab,
        peak=self.peak, damaged=self.damaged}
end

function WallCare:OnLoad(data)
    if type(data) ~= "table" or data.version ~= 4 or data.prefab ~= self.inst.prefab
        or type(data.owner) ~= "string" or #data.owner == 0 or #data.owner > 128
        or type(data.peak) ~= "number" or not (data.peak > 0 and data.peak <= self.inst.components.health.maxhealth) then return end
    self.owner, self.peak, self.damaged = data.owner, data.peak, data.damaged == true
end

return WallCare
