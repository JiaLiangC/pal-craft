local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local S = require("palcraft/strings")
local M = {}
local role_icons = { rest = "bed", sleep = "bed", follow = "paw", carry = "haul", idle = "paw", combat = "guard" }
local function net(inst, key, default)
    local value = inst[key]
    return value and value:value() or default
end
local Mark = Class(Widget, function(self, target)
    Widget._ctor(self, "CompanionMicroHUD")
    self.target = target
    self:SetClickable(false)
    self.icon = UI.Image(self, "paw", 0, 0, 17)
    self.star = UI.Label(self, "★", 16, 20, 1, 23, 24, UI.colors.gold)
    self.health = self:AddChild(Widget("MiniHealth"))
    self.caption = UI.Label(self, "", 15, 0, 29, 144, 20, UI.colors.cream_light, { font = HEADERFONT })
    self.bubble = self:AddChild(Widget("CompanionBubble"))
    UI.Card(self.bubble, 0, 72, 236, 45, "strip")
    self.message = UI.Label(self.bubble, "", 15, 0, 72, 216, 32)
    self.bubble:Hide()
    self:StartUpdating()
end)
function Mark:Say(text, seconds)
    UI.SetLabel(self.message, text, 216)
    self.bubble_until = GetTime() + (seconds or 3)
    self.bubble:Show()
end
function Mark:OnUpdate()
    local inst, player = self.target, ThePlayer
    if not inst:IsValid() then self:Kill() return end
    if not player or not player:IsValid() or inst:IsInLimbo() or not inst.entity:IsVisible()
        or player:GetDistanceSqToInst(inst) > 28 ^ 2 then self:Hide() return end
    if player.HUD and player.HUD.IsVisible and not player.HUD:IsVisible() then return end
    if not self.shown then self:Show() end
    local x, y, z = inst.Transform:GetWorldPosition()
    local sx, sy = TheSim:GetScreenPos(x, y + (inst.pal_species and inst.pal_species.mark_height or 2) * 1.12 + .32, z)
    if sx ~= self.sx or sy ~= self.sy then
        self.sx, self.sy = sx, sy
        self:SetPosition(sx, sy)
    end
    -- Track the camera every frame. Network labels and log preferences don't
    -- need rebuilding at render frequency; dirty events bypass the short cache.
    local now = GetTime()
    if self.labels_after and now < self.labels_after then return end
    self.labels_after = now + .15
    local role = net(inst, "_pc_role") or net(inst, "_pc_activity", "paw")
    local faction = net(inst, "_pal_faction", "")
    role = role_icons[role] or (S.Roles[role] and role or "paw")
    local asset = faction == "lunar" and "attribute_lunar" or faction == "shadow" and "attribute_shadow" or role
    if self.asset ~= asset then
        local atlas, texture = UI.Resolve(asset)
        self.icon:SetTexture(atlas, texture)
        self.icon:SetSize(17, 17)
        self.asset = asset
    end
    local shiny = net(inst, "_pal_shiny", false)
    if self.shiny ~= shiny then
        self.shiny = shiny
        if shiny then self.star:Show() else self.star:Hide() end
    end
    local health = net(inst, "_pc_health", 100)
    local name = net(inst, "_pal_nickname", "")
    local level = math.max(1, net(inst, "_pal_level", 1))
    if name ~= self.last_name or level ~= self.last_level then
        self.last_name, self.last_level = name, level
        UI.SetLabel(self.caption, (name ~= "" and name or S.Species[inst.pal_species.id] or "伙伴") .. " Lv." .. level, 144)
    end
    if self.last_health ~= health then
        self.health:KillAllChildren()
        UI.Bar(self.health, 0, 15, 40, health, 100, UI.colors.red)
        self.last_health = health
    end
    local bubble = net(inst, "_pc_bubble", "")
    local prefs = player.HUD and player.HUD.controls and player.HUD.controls.pc_eventlog
    local id = net(inst, "_pal_identity", "")
    local muted = prefs and (prefs.mode ~= "normal" or prefs.muted[id])
    if bubble ~= "" and bubble ~= self.last_bubble and not muted then self:Say(bubble) end
    self.last_bubble = bubble
    if self.bubble_until and (now > self.bubble_until or muted) then
        self.bubble_until = nil
        self.bubble:Hide()
    end
end
local function dirty(inst)
    if inst._pc_mark then inst._pc_mark.labels_after = nil end
end
function M.Attach(inst)
    local function attach()
        if inst._pc_mark or not ThePlayer or not ThePlayer.HUD or not ThePlayer.HUD.controls then return end
        local mark = ThePlayer.HUD.controls:AddChild(Mark(inst))
        inst._pc_mark = mark
        mark:MoveToBack()
    end
    inst:DoTaskInTime(0, attach)
    inst:ListenForEvent("pal_dirty", dirty)
    inst:ListenForEvent("pc_gear_dirty", dirty)
    inst:ListenForEvent("playeractivated", attach, TheWorld)
    inst:ListenForEvent("onremove", function() if inst._pc_mark then inst._pc_mark:Kill() inst._pc_mark = nil end end)
end
function M.Captured(id, name, record)
    if not ThePlayer or not ThePlayer.HUD then return end
    local controls = ThePlayer.HUD.controls
    if controls._pc_capture then controls._pc_capture:Kill() end
    local toast = controls:AddChild(Widget("CaptureCard"))
    controls._pc_capture = toast
    toast:SetHAnchor(ANCHOR_MIDDLE)
    toast:SetVAnchor(ANCHOR_MIDDLE)
    toast:SetPosition(0, -180)
    UI.Frame(toast, 0, 0, 500, 205)
    record = record or {}
    local face = toast:AddChild(require("widgets/pcportrait")({ species_id = id, shiny = record.shiny, stage = record.stage }, 107, 118))
    face:SetPosition(-174, 0)
    UI.Label(toast, "捕捉成功！ " .. (name or S.Species[id] or "新伙伴") .. " Lv.1", 23, 57, 48, 354, 34, UI.colors.teal)
    UI.Label(toast, (S.Personalities[record.nature] or "稳重") .. " · 初亲密 25 · 已收入九格球袋", 15, 55, 16, 355, 27)
    local trait = S.Traits[(record.abilities or {})[1]]
    UI.Label(toast, trait and trait.name .. "：" .. trait.effect or "一段新旅程开始了。", 15, 55, -14, 355, 38, UI.colors.muted)
    local skill = S.Skills[(record.skills or {})[1]]
    UI.Label(toast, skill and skill.name .. "：" .. skill.effect or "手持食物左键喂一口，空手右键展开指令。", 14, 55, -48, 355, 35, UI.colors.muted)
    UI.Button(toast, "立即放出", -84, -81, 191, 30, record.id and function()
        require("palcraft/network").Request("release", { pal_id = record.id })
        toast:Kill()
        controls._pc_capture = nil
    end or nil)
    UI.Button(toast, "查看伙伴", 125, -81, 191, 30, record.id and function()
        require("palcraft/network").Request("open_profile", { pal_id = record.id })
        toast:Kill()
        controls._pc_capture = nil
    end or nil)
    require("palcraft/ui_motion").Notice(toast, 6)
    toast.inst:DoTaskInTime(6, function() if controls._pc_capture == toast then controls._pc_capture = nil end toast:Kill() end)
end
local CaptureHint = Class(Widget, function(self)
    Widget._ctor(self, "CaptureRateHint")
    self:SetHAnchor(ANCHOR_MIDDLE)
    self:SetVAnchor(ANCHOR_MIDDLE)
    self:SetScaleMode(SCALEMODE_PROPORTIONAL)
    self:SetPosition(0, -173)
    self:SetClickable(false)
    UI.Frame(self, 0, 0, 730, 114)
    self.heading = UI.Label(self, "", 19, 0, 17, 690, 28)
    self.rates = UI.Label(self, "", 17, 0, -17, 690, 32, UI.colors.teal)
    self:Hide()
    self:StartUpdating()
end)
function CaptureHint:OnUpdate()
    local player = ThePlayer
    local item = player and player.replica.inventory and player.replica.inventory:GetActiveItem()
    local kind = item and S.SphereArt[item.prefab]
    local target = TheInput:GetWorldEntityUnderMouse()
    if not S.Spheres[kind] or not target or target:HasTag("pal_companion") or not player.HUD
        or TheFrontEnd:GetActiveScreen() ~= player.HUD then self:Hide() self.target = nil return end
    self.target = target.GUID
    if not self.next_query or GetTime() >= self.next_query then
        self.next_query = GetTime() + .5
        require("palcraft/network").Request("capture_preview", {}, { target_guid = target.GUID }, { key = "target_guid", entity = target })
    end
    if self.preview and self.preview.target_guid == target.GUID and GetTime() < self.valid_until then self:Show() else self:Hide() end
end
function CaptureHint:SetPreview(data)
    if type(data) ~= "table" or type(data.rates) ~= "table" then return end
    self.preview, self.valid_until = data, GetTime() + 2
    self.heading:SetString((data.shiny and "★ " or "") .. (data.name or "野外遭遇") .. " · " .. (data.status or "可投球") .. " · 投球消耗 5 理智")
    local labels = {}
    for _, kind in ipairs({ "shadow", "bait", "dusk", "heavy", "void", "brilliant" }) do
        local rate = data.rates[kind]
        if type(rate) == "number" then labels[#labels + 1] = S.Spheres[kind] .. " " .. math.floor(math.max(0, math.min(1, rate)) * 100) .. "%"
        else labels[#labels + 1] = S.Spheres[kind] .. " 未解锁" end
    end
    self.rates:SetString(table.concat(labels, " · ", 1, 3) .. "\n" .. table.concat(labels, " · ", 4, 6))
end
function M.Install(controls)
    if not controls.pc_capture_hint then controls.pc_capture_hint = controls:AddChild(CaptureHint()) end
end
function M.CapturePreview(data)
    local controls = ThePlayer and ThePlayer.HUD and ThePlayer.HUD.controls
    if controls and controls.pc_capture_hint then controls.pc_capture_hint:SetPreview(data) end
end
return M
