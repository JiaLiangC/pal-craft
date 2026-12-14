local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local Locator = Class(Widget, function(self, entry)
    Widget._ctor(self, "PalCraftLocator")
    self.entry, self.until_time = entry, GetTime() + 90
    self:SetHAnchor(ANCHOR_MIDDLE)
    self:SetVAnchor(ANCHOR_TOP)
    self:SetScaleMode(SCALEMODE_PROPORTIONAL)
    self:SetPosition(0, -100)
    UI.Image(self, "panel", 0, 0, 380, 72)
    self.arrow = UI.Label(self, ">", 36, -155, 0, 50)
    self.text = UI.Label(self, "", 19, 27, 0, 292, 60)
    self:StartUpdating()
end)
function Locator:OnUpdate()
    if GetTime() >= self.until_time or ThePlayer == nil then self:Kill() return end
    local entry = self.entry
    if GetTime() >= (self.next_scan or 0) then
        self.next_scan, self.pet = GetTime() + 1, nil
        for _, candidate in pairs(entry.id and Ents or {}) do
            if candidate:IsValid() and candidate:HasTag("pal_companion") and candidate._pal_identity ~= nil
                and candidate._pal_identity:value() == entry.id and candidate._pal_owner:value() == ThePlayer.userid then
                self.pet = candidate
                break
            end
        end
    end
    local pet = self.pet
    local x, z = entry.x, entry.z
    local live = pet ~= nil and pet:IsValid() and pet:HasTag("pal_companion")
    if live then
        local lx, _, lz = pet.Transform:GetWorldPosition()
        x, z = lx, lz
    end
    local px, _, pz = ThePlayer.Transform:GetWorldPosition()
    local dx, dz = x - px, z - pz
    local right, down = TheCamera:GetRightVec(), TheCamera:GetDownVec()
    local sx, sy = dx * right.x + dz * right.z, -(dx * down.x + dz * down.z)
    self.arrow:SetRotation(-math.atan2(sy, sx) * 180 / math.pi)
    self.text:SetString(entry.name .. " · " .. string.format("%.1f 格", math.sqrt(dx * dx + dz * dz) / 4)
        .. "\n" .. (not entry.id and "倒下的位置" or live and "伙伴当前位置" or "上次定位处，靠近后更新")
        .. " · " .. math.ceil(self.until_time - GetTime()) .. "秒")
end
function Locator:Kill()
    if ThePlayer ~= nil and ThePlayer.HUD ~= nil and ThePlayer.HUD.pc_locator == self then ThePlayer.HUD.pc_locator = nil end
    Locator._base.Kill(self)
end
return Locator
