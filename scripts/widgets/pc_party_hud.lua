local Widget = require("widgets/widget")
local Portrait = require("widgets/pcportrait")
local UI = require("palcraft/forgeui")
local Species = require("palcraft/species")
local roles = require("palcraft/career_data").RoleNames
local C = UI.colors
local WIDTH, HEIGHT, STEP = 176, 52, 57
local tags = { protect = "护主", focus = "集火", hold = "守点", retreat = "撤回", combat = "交战",
    follow = "随行", idle = "待命", rest = "休息", sleep = "休息", guard = "守卫" }

local function net(pet, key, default)
    local var = pet[key]
    local value = var and var:value()
    if value == nil then return default end
    return value
end

local function follower(pet, player)
    if net(pet, "_pal_followonly", false) then return true end
    local replica = pet.replica and pet.replica.follower
    if replica and replica.GetLeader then return replica:GetLeader() == player end
    local order = net(pet, "_pc_order", "")
    return order == "follow" or order:find("随行", 1, true) ~= nil
end

local function activity(pet)
    local icon, order = net(pet, "_pc_activity", "idle"), net(pet, "_pc_order", "")
    local combat = icon == "combat" or net(pet, "_pal_status", "") == "combat"
        or order:find("战斗", 1, true) ~= nil or order:find("集火", 1, true) ~= nil
    local replica = pet.replica and pet.replica.combat
    if replica and replica.GetTarget and replica:GetTarget() then combat = true end
    for _, label in ipairs({ "护主", "集火", "守点", "撤回", "待命" }) do
        if order:find(label, 1, true) then return label, combat end
    end
    if combat then return "交战", true end
    return tags[order] or tags[icon] or roles[icon] or order:match("^([^ ·]+)") or "待命", false
end

local PartyHUD = Class(Widget, function(self)
    Widget._ctor(self, "MythCompanionPartyHUD")
    self.rows, self.pets, self.count = {}, {}, 0
    self.collapsed = false
    self:SetHAnchor(ANCHOR_LEFT)
    self:SetVAnchor(ANCHOR_MIDDLE)
    self:SetScaleMode(SCALEMODE_PROPORTIONAL)
    self:SetPosition(196, -24)
    self.toggle = UI.Button(self, "伙伴 0  ‹", 15, 0, 146, 27, function()
        self.collapsed = not self.collapsed
        self:Layout()
    end, false, "收起 / 展开随行伙伴", "dark")
    self.grip = UI.Button(self, "::", -74, 0, 26, 27, function() end, false, "按住拖动伙伴栏", "dark")
    local hud, mouse, control = self, self.grip.OnMouseButton, self.grip.OnControl
    function self.grip:OnMouseButton(button, down, ...)
        if button == MOUSEBUTTON_LEFT then
            if down then hud:BeginDrag() else hud:EndDrag() end
            return true
        end
        if mouse then return mouse(self, button, down, ...) end
    end
    function self.grip:OnControl(key, down, ...)
        if (key == CONTROL_ACCEPT or key == CONTROL_PRIMARY)
            and (hud.drag or down and TheInput:IsMouseDown(MOUSEBUTTON_LEFT)) then
            if down then hud:BeginDrag() else hud:EndDrag() end
            return true
        end
        if control then return control(self, key, down, ...) end
    end
    for i = 1, 3 do
        local row = self:AddChild(Widget("PartyCompanion" .. i))
        row:SetClickable(false)
        row.frame = UI.Card(row, 0, 0, WIDTH, HEIGHT, "card")
        row.portrait = row:AddChild(Portrait({}, 38))
        row.portrait:SetPosition(-65, 0)
        row.crest = UI.Crest(row, "earth", -47, -14, 19)
        row.name = UI.Label(row, "", 18, -3, 12, 70, 30, C.ink, { align = ANCHOR_LEFT })
        row.level = UI.Label(row, "", 18, 59, 12, 52, 30, C.muted, { align = ANCHOR_RIGHT })
        row.health = UI.Bar(row, -5, -10, 66, 100, 100, C.green, 7)
        row.order = UI.Label(row, "", 18, 59, -10, 52, 30, C.green)
        row:SetPosition(0, -43-(i-1)*STEP)
        row:Hide()
        self.rows[i] = row
    end
    self:Hide()
    self:StartUpdating()
end)

function PartyHUD:Layout()
    UI.Style(self.toggle, "伙伴 " .. self.count .. (self.collapsed and "  ›" or "  ‹"), false, "dark")
    for i, row in ipairs(self.rows) do
        if i <= self.count and not self.collapsed then row:Show() else row:Hide() end
    end
end

function PartyHUD:Discover(player)
    local x, y, z = player.Transform:GetWorldPosition()
    local found, previous = {}, {}
    for i, pet in ipairs(self.pets) do previous[pet.GUID] = i end
    for _, pet in ipairs(TheSim:FindEntities(x, y, z, 32, { "pal_companion" }, { "INLIMBO" })) do
        if pet:IsValid() and net(pet, "_pal_owner", "") == player.userid and follower(pet, player) then
            found[#found+1] = pet
        end
    end
    -- Keep existing slots steady when companions circle the player.
    table.sort(found, function(a, b)
        local ai, bi = previous[a.GUID] or 4, previous[b.GUID] or 4
        if ai ~= bi then return ai < bi end
        return a.GUID < b.GUID
    end)
    self.pets = {}
    for i = 1, math.min(3, #found) do self.pets[i] = found[i] end
    self.count = #self.pets
    self:Layout()
end

function PartyHUD:RefreshRows()
    for i, pet in ipairs(self.pets) do
        local row = self.rows[i]
        if pet:IsValid() and not pet:IsInLimbo() then
            local def = pet.pal_species or Species.Get((pet.prefab or ""):gsub("^pc_pal_", ""):gsub("^pc_", ""))
            local data = { species_id = def and def.id, stage = net(pet, "_pal_stage", "stage1"),
                form = net(pet, "_pal_form", ""), shiny = net(pet, "_pal_shiny", false),
                everstone = net(pet, "_pal_everstone", false), faction = net(pet, "_pal_faction", ""),
                rift_affinity = net(pet, "_pal_rift_affinity", "") }
            if data.rift_affinity == "" then data.rift_affinity = nil end
            local look = table.concat({ pet.GUID, data.stage, data.form, tostring(data.shiny), tostring(data.everstone) }, ":")
            if row.look ~= look then row.portrait:SetSpecies(data) row.look = look end
            row.crest:SetElement(data)
            local name = net(pet, "_pal_nickname", "")
            UI.SetLabel(row.name, name ~= "" and name or def and def.name or "伙伴", 70)
            UI.SetLabel(row.level, "Lv." .. math.max(1, net(pet, "_pal_level", 1)), 52)
            local hp = math.max(0, math.min(100, net(pet, "_pc_health", 100)))
            local color = hp > 60 and C.green or hp > 30 and C.food or C.red
            row.health:SetSize(math.max(.01, 66*hp/100), 7)
            row.health:SetPosition(-5+33*(hp/100-1), -10)
            row.health:SetTint(unpack(color))
            local label, combat = activity(pet)
            UI.SetLabel(row.order, label, 52)
            row.order:SetColour(unpack(combat and C.red or C.muted))
            row.combat = combat
        else
            row:Hide()
            row.combat = false
            self.scan_after = nil
        end
    end
end

function PartyHUD:BeginDrag()
    if self.drag then return end
    local cursor, position = TheInput:GetScreenPosition(), self:GetPosition()
    local width, height = TheSim:GetScreenSize()
    self.drag = { x = cursor.x, y = cursor.y, px = position.x, py = position.y,
        scale = math.min(width/1280, height/720) }
    self.drag_release = TheInput:AddMouseButtonHandler(function(button, down)
        if button == MOUSEBUTTON_LEFT and not down then self:EndDrag() end
    end)
end

function PartyHUD:EndDrag()
    self.drag = nil
    if self.drag_release then self.drag_release:Remove() self.drag_release = nil end
end

function PartyHUD:OnUpdate()
    local player = ThePlayer
    if not player or not player:IsValid() or not player.userid or player.userid == "" or not player.HUD
        or player:HasTag("playerghost") or TheFrontEnd:GetActiveScreen() ~= player.HUD
        or player.HUD.IsVisible and not player.HUD:IsVisible() then
        self:EndDrag()
        self:Hide()
        self.scan_after = nil
        return
    end
    local now = GetTime()
    if not self.scan_after or now >= self.scan_after then
        self.scan_after = now + .5
        self:Discover(player)
    end
    if self.count == 0 then self:EndDrag() self:Hide() return end
    self:Show()
    if not self.labels_after or now >= self.labels_after then
        self.labels_after = now + .2
        self:RefreshRows()
    end
    if self.drag then
        local cursor, width, height = TheInput:GetScreenPosition(), TheSim:GetScreenSize()
        local drag = self.drag
        local x, y = drag.px+(cursor.x-drag.x)/drag.scale, drag.py+(cursor.y-drag.y)/drag.scale
        self:SetPosition(math.max(190, math.min(width/drag.scale-100, x)),
            math.max(-height/(2*drag.scale)+300, math.min(height/(2*drag.scale)-30, y)))
    end
    if not self.collapsed then
        for i = 1, self.count do
            local row = self.rows[i]
            local pulse = row.combat and (.1+.08*math.sin(now*5)) or 0
            for id, tile in pairs(row.frame.tiles) do
                if id ~= 22 then tile:SetTint(1+pulse, 1-pulse*.6, 1-pulse, 1) end
            end
        end
    end
end

function PartyHUD:OnDestroy()
    self:EndDrag()
    self:StopUpdating()
    PartyHUD._base.OnDestroy(self)
end

function PartyHUD.Install(controls, _env)
    if not controls.pc_party_hud then controls.pc_party_hud = controls:AddChild(PartyHUD()) end
    return controls.pc_party_hud
end

return PartyHUD
