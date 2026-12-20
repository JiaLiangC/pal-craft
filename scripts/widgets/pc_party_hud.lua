local Widget = require("widgets/widget")
local Portrait = require("widgets/pcportrait")
local UI = require("palcraft/forgeui")
local Species = require("palcraft/species")
local Combat = require("palcraft/combat_replication")
local skills = require("palcraft/pal_skills").Skills
local json = require("json")
local roles = require("palcraft/career_data").RoleNames
local C = UI.colors
local WIDTH, HEIGHT, STEP = 176, 52, 57
local PREFS_KEY = "pc_party_hud_prefs"
local latest_prefs, pending_prefs, writing_prefs
local function flushPreferences()
    if writing_prefs or not pending_prefs then return end
    local encoded = pending_prefs
    pending_prefs, writing_prefs = nil, true
    TheSim:SetPersistentString(PREFS_KEY, encoded, false, function()
        writing_prefs = false
        flushPreferences()
    end)
end
local element_colors = { fire = { 1, .57, .28 }, ice = { .57, .84, 1 },
    thunder = { 1, .88, .40 }, grass = { .49, .85, .53 }, rock = { .86, .73, .45 },
    dark = { .80, .58, .68 }, shadow = { .80, .58, .68 }, lunar = { .71, .88, 1 } }
local status_styles = {
    slow = { "缓", { .48, .77, .94, 1 } }, shred = { "破", { .96, .57, .30, 1 } },
    mark = { "印", { .87, .55, .65, 1 } }, regen = { "愈", { .34, .85, .57, 1 } },
    shield = { "盾", { .81, .83, .62, 1 } },
}
local tags = { protect = "护主", focus = "集火", hold = "守点", retreat = "撤回", combat = "交战",
    follow = "随行", idle = "待命", rest = "休息", sleep = "休息", guard = "守卫",
    attack = "攻击", attacking = "攻击", cast = "施法", casting = "施法", guarding = "守卫" }
local combat_activity = { combat = true, attack = true, attacking = true, cast = true, casting = true,
    guard = true, guarding = true, protect = true, focus = true }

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
    local combat = combat_activity[icon] == true or combat_activity[net(pet, "_pal_status", "")] == true
        or order:find("战斗", 1, true) ~= nil or order:find("集火", 1, true) ~= nil
    local replica = pet.replica and pet.replica.combat
    if replica and replica.GetTarget and replica:GetTarget() then combat = true end
    for _, label in ipairs({ "护主", "集火", "守点", "撤回", "待命" }) do
        if order:find(label, 1, true) then return label, combat end
    end
    if combat then return tags[icon] or "交战", true end
    return tags[order] or tags[icon] or roles[icon] or order:match("^([^ ·]+)") or "待命", false
end

local function tooltipOverlap(hover, x, y, bottom, scale)
    if not hover or not hover:IsVisible() then return false end
    local position, zoom = hover:GetPosition(), hover:GetScale()
    for _, entry in ipairs({ { hover.text, hover.str }, { hover.secondarytext, hover.secondarystr } }) do
        local text, value = entry[1], entry[2]
        if text and value and value ~= "" and text:IsVisible() then
            local width, height = text:GetRegionSize()
            local offset = text:GetPosition()
            local tx, ty = position.x+offset.x*zoom.x, position.y+offset.y*zoom.y
            if tx+width*zoom.x/2 > x-WIDTH*scale/2-8 and tx-width*zoom.x/2 < x+WIDTH*scale/2+8
                and ty+height*zoom.y/2 > y-bottom*scale-8 and ty-height*zoom.y/2 < y+14*scale+8 then
                return true
            end
        end
    end
    return false
end

local PartyHUD = Class(Widget, function(self)
    Widget._ctor(self, "MythCompanionPartyHUD")
    self.rows, self.pets, self.count = {}, {}, 0
    self.collapsed = false
    self.prefs_revision = 0
    self:SetHAnchor(ANCHOR_LEFT)
    self:SetVAnchor(ANCHOR_MIDDLE)
    self:SetScaleMode(SCALEMODE_PROPORTIONAL)
    self:SetPosition(202, -24)
    self.toggle = UI.Button(self, "伙伴 0  ‹", 15, 0, 146, 27, function()
        self.collapsed = not self.collapsed
        self:Layout()
        self:ClampPosition()
        self:SavePreferences()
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
        row.border = {
            UI.Rect(row, 0, HEIGHT/2-2, WIDTH-8, 1, C.gold),
            UI.Rect(row, 0, -HEIGHT/2+2, WIDTH-8, 1, C.gold),
            UI.Rect(row, -WIDTH/2+2, 0, 1, HEIGHT-8, C.gold),
            UI.Rect(row, WIDTH/2-2, 0, 1, HEIGHT-8, C.gold),
        }
        for _, edge in ipairs(row.border) do edge:Hide() end
        row.portrait = row:AddChild(Portrait({}, 38))
        row.portrait:SetPosition(-65, 0)
        row.crest = UI.Crest(row, "earth", -47, -14, 19)
        row.name = UI.Label(row, "", 18, -3, 12, 70, 28, C.ink, { align = ANCHOR_LEFT, font = UI.fonts.body })
        row.level = UI.Label(row, "", 16, 59, 12, 52, 26, C.muted, { align = ANCHOR_RIGHT, font = UI.fonts.body })
        row.health = UI.Bar(row, -5, -5, 66, 100, 100, C.green, 7)
        row.order = UI.Label(row, "", 16, 59, -5, 52, 26, C.green, { font = UI.fonts.body })
        row.pips = {}
        for slot = 1, 3 do
            local x = -30+(slot-1)*15
            row.pips[slot] = { ring = UI.Image(row, "ui_radial_ring", x, -18, 10),
                dot = UI.Image(row, "journal_seal", x, -18, 5),
                progress = UI.Rect(row, x, -24, 8, 1, C.gold) }
        end
        row.statuses = {}
        for index, status in ipairs(Combat.Statuses) do
            local x = 10+(index-1)*16
            local style = status_styles[status.id]
            local pip = UI.Label(row, style[1], 16, x, -19, 18, 27, style[2],
                { font = UI.fonts.body, wrap = false })
            pip:SetSize(12)
            pip.pc_size = 12
            pip:SetRegionSize(18, 18)
            pip:Hide()
            row.statuses[index] = pip
        end
        row:SetPosition(0, -43-(i-1)*STEP)
        row:Hide()
        self.rows[i] = row
    end
    self:Hide()
    self:LoadPreferences()
    self:StartUpdating()
end)

function PartyHUD:ClampPosition(x, y)
    local width, height = TheSim:GetScreenSize()
    local scale = math.max(.01, math.min(width/1280, height/720))
    local position = self:GetPosition()
    x, y = x or position.x, y or position.y
    local bottom = self.collapsed and 14 or 43+(math.max(1, self.count)-1)*STEP+HEIGHT/2
    local left, right = 110+WIDTH/2, width/scale-WIDTH/2-24
    local low, high = -height/(2*scale)+130+bottom, height/(2*scale)-30
    x = math.max(math.min(left, right), math.min(right, x))
    y = math.max(math.min(low, high), math.min(high, y))
    self:SetPosition(x, y)
    return x, y, bottom, scale
end

function PartyHUD:LoadPreferences()
    if not TheSim.GetPersistentString then return end
    local function restore(success, encoded)
        if self.destroyed or not self.inst:IsValid() or self.prefs_revision > 0 or not success then return end
        local ok, prefs = pcall(json.decode, encoded or "")
        if not ok or type(prefs) ~= "table" then return end
        local function finite(value)
            return type(value) == "number" and value == value and math.abs(value) < 100000
        end
        if finite(prefs.x) and finite(prefs.y) then self:SetPosition(prefs.x, prefs.y) end
        if type(prefs.collapsed) == "boolean" then self.collapsed = prefs.collapsed end
        self:Layout()
        self:ClampPosition()
    end
    if latest_prefs then restore(true, latest_prefs) else TheSim:GetPersistentString(PREFS_KEY, restore) end
end

function PartyHUD:SavePreferences()
    self.prefs_revision = self.prefs_revision + 1
    if not TheSim.SetPersistentString then return end
    local position = self:GetPosition()
    local encoded = json.encode({ x = position.x, y = position.y, collapsed = self.collapsed })
    if encoded ~= self.saved_prefs then
        self.saved_prefs = encoded
        latest_prefs, pending_prefs = encoded, encoded
        flushPreferences()
    end
end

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
            local level = math.max(1, net(pet, "_pal_level", 1))
            UI.SetLabel(row.level, "Lv." .. level, 52)
            local hp = math.max(0, math.min(100, net(pet, "_pc_health", 100)))
            if row.pet_guid ~= pet.GUID then
                row.pet_guid, row.hp, row.hp_target, row.hp_from = pet.GUID, hp, hp, hp
                row.hp_elapsed, row.hp_pulse = .18, 0
                for _, pip in ipairs(row.pips) do pip.id, pip.serial, pip.ready, pip.flash = nil, nil, nil, 0 end
            elseif hp ~= row.hp_target then
                row.hp_from, row.hp_elapsed = row.hp, 0
                row.hp_pulse, row.hp_heal = .32, hp > row.hp_target
                row.hp_target = hp
            end
            local label, combat = activity(pet)
            UI.SetLabel(row.order, label, 52)
            row.order:SetColour(unpack(combat and C.ink or C.muted))
            row.frame:Skin(UI.CardSkin(combat and "active" or "card"))
            local status_mask = net(pet, "_pc_combat_status", 0)
            for index, status in ipairs(Combat.Statuses) do
                if Combat.HasStatus(status_mask, status.bit) then row.statuses[index]:Show() else row.statuses[index]:Hide() end
            end
            for slot, pip in ipairs(row.pips) do
                local id, ready, remaining, serial = Combat.ReadSlot(pet, slot)
                if id and id == pip.id and (serial ~= pip.serial or ready and pip.ready == false) then pip.flash = .16 end
                if id ~= pip.id then pip.flash = 0 end
                pip.id, pip.ready, pip.remaining, pip.serial = id, ready, remaining, serial
                local skill = id and skills[id]
                pip.color = element_colors[skill and (skill.faction or skill.element)] or element_colors[UI.Element(data)] or C.gold
            end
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
    self.prefs_revision = self.prefs_revision + 1
    local cursor, position = TheInput:GetScreenPosition(), self:GetPosition()
    local width, height = TheSim:GetScreenSize()
    self.drag = { x = cursor.x, y = cursor.y, px = position.x, py = position.y,
        scale = math.min(width/1280, height/720) }
    self.drag_release = TheInput:AddMouseButtonHandler(function(button, down)
        if button == MOUSEBUTTON_LEFT and not down then self:EndDrag() end
    end)
end

function PartyHUD:EndDrag()
    local dragged = self.drag ~= nil
    self.drag = nil
    if self.drag_release then self.drag_release:Remove() self.drag_release = nil end
    if dragged then self:ClampPosition() self:SavePreferences() end
end

function PartyHUD:OnUpdate(dt)
    local player = ThePlayer
    local controls = player and player.HUD and player.HUD.controls
    local crafting = controls and controls.craftingmenu
    if not player or not player:IsValid() or not player.userid or player.userid == "" or not player.HUD
        or player:HasTag("playerghost") or TheFrontEnd:GetActiveScreen() ~= player.HUD
        or crafting and crafting.IsCraftingOpen and crafting:IsCraftingOpen()
        or player.HUD.IsVisible and not player.HUD:IsVisible() then
        self:EndDrag()
        self:Hide()
        self.scan_after = nil
        return
    end
    local paused = Combat.IsPaused()
    dt = paused and 0 or math.min(dt or 0, .1)
    local now = GetTime()
    if not self.scan_after or now >= self.scan_after then
        self.scan_after = now + .5
        self:Discover(player)
    end
    if self.count == 0 then self:EndDrag() self:Hide() return end
    self:Show()
    if not paused and (not self.labels_after or now >= self.labels_after) then
        self.labels_after = now + .2
        self:RefreshRows()
    end
    local _, height = TheSim:GetScreenSize()
    local position = self:GetPosition()
    local x, y = position.x, position.y
    if self.drag then
        local cursor = TheInput:GetScreenPosition()
        local drag = self.drag
        x, y = drag.px+(cursor.x-drag.x)/drag.scale, drag.py+(cursor.y-drag.y)/drag.scale
    end
    local bottom, scale
    x, y, bottom, scale = self:ClampPosition(x, y)
    if not self.drag and not self.toggle.pc_focus and not self.grip.pc_focus
        and tooltipOverlap(controls and controls.hover, x*scale, height/2+y*scale, bottom, scale) then
        self:Hide()
        return
    end
    for i = 1, self.count do
        local row = self.rows[i]
        row.hp_elapsed = math.min(.18, (row.hp_elapsed or .18)+dt)
        local t = row.hp_elapsed/.18
        row.hp = (row.hp_from or 100)+((row.hp_target or 100)-(row.hp_from or 100))*(t*t*(3-2*t))
        row.hp_pulse = math.max(0, (row.hp_pulse or 0)-dt)
        local pulse = row.hp_pulse/.32
        local base = row.hp > 60 and C.green or row.hp > 30 and C.food or C.red
        local flash = row.hp_heal and { .26, .93, .59 } or { 1, .18, .25 }
        row.health:SetSize(math.max(.01, 66*row.hp/100), 7)
        row.health:SetPosition(-5+33*(row.hp/100-1), -5)
        row.health:SetTint(base[1]+(flash[1]-base[1])*pulse, base[2]+(flash[2]-base[2])*pulse,
            base[3]+(flash[3]-base[3])*pulse, 1)
        for _, edge in ipairs(row.border) do
            if pulse > 0 then
                edge:SetTint(flash[1], flash[2], flash[3], .35+.65*pulse)
                edge:Show()
            elseif row.combat then edge:SetTint(unpack(C.gold)) edge:Show() else edge:Hide() end
        end
        for slot, pip in ipairs(row.pips) do
            pip.flash = math.max(0, (pip.flash or 0)-dt)
            local colour, flash = pip.color or C.gold, pip.flash/.16
            local brightness = pip.ready and 1 or .28+.18*(1-(pip.remaining or 1))
            pip.ring:SetTint(colour[1], colour[2], colour[3], pip.id and (pip.ready and .95 or .40) or .18)
            pip.dot:SetTint(colour[1]*brightness+(1-colour[1]*brightness)*flash,
                colour[2]*brightness+(1-colour[2]*brightness)*flash,
                colour[3]*brightness+(1-colour[3]*brightness)*flash, 1)
            if pip.id then pip.dot:Show() else pip.dot:Hide() end
            if pip.id and not pip.ready then
                local progress = 1-(pip.remaining or 1)
                pip.progress:SetSize(math.max(.01, 8*progress), 1)
                pip.progress:SetPosition(-34+(slot-1)*15+4*progress, -24)
                pip.progress:SetTint(colour[1], colour[2], colour[3], .65)
                pip.progress:Show()
            else pip.progress:Hide() end
        end
    end
end

function PartyHUD:Kill()
    self.destroyed = true
    self:EndDrag()
    self:StopUpdating()
    PartyHUD._base.Kill(self)
end

function PartyHUD.Install(controls, _env)
    if not controls.pc_party_hud then
        controls.pc_party_hud = controls:AddChild(PartyHUD())
        controls.pc_party_hud:MoveToBack()
    end
    return controls.pc_party_hud
end

return PartyHUD
