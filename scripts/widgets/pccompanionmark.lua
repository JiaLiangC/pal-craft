local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local species = require("palcraft/species")
local traits = require("palcraft/traits")
local C = UI.colors
local M = {}
local warnings = { heart = true, alert = true, toolkit = true, supply = true, storage = true }

local function badge(inst, owner)
    if inst._pal_state:value() ~= 0 or inst._pal_labor:value() >= 2 then return "alert", C.red end
    if inst._pal_hunger:value() < 30 then return "ration", C.red end
    if inst._pal_sanity:value() < 20 then return "brain", C.red end
    local activity = inst._pc_activity and inst._pc_activity:value() or ""
    if activity ~= "" and warnings[activity] then return activity, activity == "heart" and C.red or C.gold end
    if inst._pal_labor:value() == 1 then return "alert", C.gold end
    local color = inst._pal_owner:value() == owner.userid and C.gold or C.teal
    if activity ~= "" then return activity, color end
    return inst._pal_followonly:value() and "paw" or inst.pal_species.primary, color
end

local Mark = Class(Widget, function(self, target)
    Widget._ctor(self, "PalCraftMark")
    self:SetClickable(false)
    self.target = target
    self.back = UI.Image(self, "slot_brass", 0, 0, 28)
    self.symbol = UI.Image(self, "paw", 0, 0, 21)
    self.hint = self:AddChild(Widget("PalCraftNeeds"))
    self.hint:SetClickable(false)
    UI.Image(self.hint, "panel", 0, 77, 364, 122)
    UI.Image(self.hint, "ration", -143, 111, 21)
    UI.Image(self.hint, "brain", -50, 111, 21)
    self.food = UI.Label(self.hint, "", 17, -104, 111, 55, 24, C.cream)
    self.sanity = UI.Label(self.hint, "", 17, -12, 111, 55, 24, C.cream)
    self.action = UI.Label(self.hint, "", 16, 96, 111, 128, 24, C.teal)
    self.order = UI.Label(self.hint, "", 18, 0, 84, 330, 24, C.gold)
    self.advice = UI.Label(self.hint, "", 16, 0, 49, 326, 46, C.cream)
    self.advice:EnableWordWrap(true)
    self.hint:Hide()
    self:StartUpdating()
    self:OnUpdate()
end)

function Mark:OnUpdate()
    local inst = self.target
    if not inst:IsValid() then self:Kill() return end
    local owner = ThePlayer
    if owner == nil or not owner:IsValid() or owner:GetDistanceSqToInst(inst) > 22 ^ 2
        or inst:IsInLimbo() or not inst.entity:IsVisible() or inst:HasTag("dead")
        or (inst._pal_owner:value() == "" and inst._pal_labor:value() ~= 3) then
        if self.shown then self:Hide() end
        return
    end
    local x, y, z = inst.Transform:GetWorldPosition()
    local sx, sy = TheSim:GetScreenPos(x, y + (inst.pal_species.mark_height or 2.1), z)
    self:SetPosition(sx, sy)
    if not self.shown then self:Show() end
    local icon, color = badge(inst, owner)
    if self.icon ~= icon then
        self.symbol:SetTexture(UI.atlas, UI.tex(icon))
        self.symbol:SetSize(21, 21)
        self.icon = icon
    end
    if self.color ~= color then self.back:SetTint(unpack(color)) self.color = color end
    if TheInput:GetWorldEntityUnderMouse() == inst then
        if not self.hint.shown then self.hint:Show() end
        if TheSim.GetScreenSize then
            local width, height = TheSim:GetScreenSize()
            self.hint:SetPosition(math.max(192, math.min(width - 192, sx)) - sx, sy + 150 > height and -154 or 0)
        end
        local mine = inst._pal_state:value() ~= 2 and inst._pal_owner:value() == owner.userid
        local order = inst._pc_order and inst._pc_order:value() or ""
        local tip = inst._pc_advice and inst._pc_advice:value() or ""
        if inst._pal_state:value() == 2 then
            order, tip = "暗影暴走", "保持距离。"
        elseif inst._pal_labor:value() == 3 then
            order, tip = "已离开营地", "可尝试用捕捉球追回。"
        elseif not mine then
            order, tip = inst.pal_species.name, "这位伙伴由其他玩家管理。"
        elseif tip == "空手右键下令" then
            tip = "拿食物右键投喂，靠近后右键它的球召回。"
        end
        if self.mine ~= mine then
            self.action:SetString(mine and "空手右键下令" or "")
            self.mine = mine
        end
        if self.lastorder ~= order then self.order:SetString(order) self.lastorder = order end
        if self.lasttip ~= tip then self.advice:SetString(tip) self.lasttip = tip end
        local food, sanity = inst._pal_hunger:value(), inst._pal_sanity:value()
        if self.lastfood ~= food then self.food:SetString(food .. "%") self.lastfood = food end
        if self.lastsanity ~= sanity then self.sanity:SetString(sanity .. "%") self.lastsanity = sanity end
    elseif self.hint.shown then self.hint:Hide() end
end

local function attach(inst)
    local controls = ThePlayer ~= nil and ThePlayer.HUD ~= nil and ThePlayer.HUD.controls or nil
    if controls == nil or inst._pc_mark ~= nil then return end
    local mark = controls:AddChild(Mark(inst))
    inst._pc_mark = mark
    mark:MoveToBack()
    mark.inst:ListenForEvent("onremove", function() inst._pc_mark = nil end)
end

function M.Attach(inst)
    inst:ListenForEvent("playeractivated", function() attach(inst) end, TheWorld)
    inst:DoTaskInTime(0, attach)
    inst:ListenForEvent("onremove", function()
        if inst._pc_mark ~= nil then inst._pc_mark:Kill() end
    end)
end

function M.Captured(id, name, genes)
    local data = species.Get(id)
    local controls = ThePlayer ~= nil and ThePlayer.HUD ~= nil and ThePlayer.HUD.controls or nil
    if data == nil or controls == nil then return end
    local parent = controls.top_root or controls
    if controls._pc_capture ~= nil then controls._pc_capture:Kill() end
    local toast = parent:AddChild(Widget("PalCraftCaptured"))
    controls._pc_capture = toast
    toast:SetClickable(false)
    toast:SetPosition(0, -105)
    UI.Image(toast, "panel", 0, 0, 380, 106)
    UI.Image(toast, "gear", -129, 0, 87):SetTint(.58, .42, .24, .62)
    local portrait = toast:AddChild(Widget("PalCapturePortrait"))
    portrait:SetPosition(-129, 0)
    portrait:SetClickable(false)
    portrait:AddChild(require("widgets/pcportrait")(data, 82, 80))
    local labels = {}
    for _, key in ipairs(genes) do
        if traits.Pool[key] and #labels < 2 then labels[#labels + 1] = traits.Pool[key].name end
    end
    UI.Label(toast, "捕捉成功", 19, 40, 28, 220, 23, C.teal)
    UI.Label(toast, (name ~= "" and name .. " · " or "") .. data.name, 25, 40, 1, 260, 32, C.gold)
    UI.Label(toast, table.concat(labels, " / "), 16, 40, -27, 260, 24, C.cream)
    toast.inst:DoStaticTaskInTime(2, function()
        controls._pc_capture = nil
        toast:Kill()
    end)
end

return M
