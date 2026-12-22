local Widget = require("widgets/widget")
local Portrait = require("widgets/pcportrait")
local UI = require("palcraft/forgeui")
local Motion = require("palcraft/ui_motion")
local timing = Motion.Timing
local trail_end = timing.hp_hold + timing.hp_trail
local Species = require("palcraft/species")
local Combat = require("palcraft/combat_replication")
local Skills = require("palcraft/pal_skills")
local json = require("json")
local roles = require("palcraft/career_data").RoleNames
local C = UI.colors
local WIDTH, HEIGHT, STEP = 176, 52, 57
local DISCOVERY_SECONDS, REFRESH_SECONDS = 1.5, 1
local TIP_WIDTH, TIP_HEIGHT = 360, 144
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
    slow = { "缓", { .48, .77, .94, 1 }, "减速：移动速度降低" },
    shred = { "破", { .96, .57, .30, 1 }, "易伤：受到的伤害增加" },
    mark = { "印", { .87, .55, .65, 1 }, "标记：被技能标记，留意后续攻击" },
    regen = { "愈", { .34, .85, .57, 1 }, "持续治疗：逐步恢复生命" },
    shield = { "盾", { .81, .83, .62, 1 }, "防护：减伤、抗击退或伙伴守护" },
}
local function sizeHealth(bar, hp)
    bar:SetSize(math.max(.01, 66*hp/100), 7)
    bar:SetPosition(-5+33*(hp/100-1), -5)
end
local function resetHealth(row, hp)
    row.hp, row.hp_target, row.hp_from, row.hp_elapsed = hp, hp, hp, timing.hp
    row.trail, row.trail_from, row.trail_elapsed = hp, hp, trail_end
    row.hp_pulse, row.warning_time, row.healing = 0, 0, false
    sizeHealth(row.health, hp)
    sizeHealth(row.damage, hp)
end
local function hideStatusTip(badge)
    if badge.hovertext_root then badge.hovertext_root:Hide() end
end
local function setStatus(badge, active, reset)
    if reset then
        badge.active, badge.phase, badge.age, badge.alpha = false, nil, 0, 0
        badge:SetScale(1)
        badge:SetFadeAlpha(1)
        badge:SetClickable(false)
        badge:Hide()
        hideStatusTip(badge)
    end
    if badge.active == active then return end
    badge.active, badge.age = active, 0
    badge.phase, badge.from = active and "in" or "out", badge.shown and badge:GetScale().x or .89
    badge.from_alpha = badge.alpha or 0
    badge:SetClickable(active)
    if active then badge:SetScale(badge.from) badge:SetFadeAlpha(badge.from_alpha) end
    badge:Show()
    if not active then hideStatusTip(badge) end
end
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

local function skillTip(hud)
    local tip = hud:AddChild(Widget("PartyCombatSkills"))
    tip:SetClickable(false)
    UI.Card(tip, 0, 0, TIP_WIDTH, TIP_HEIGHT, "dark")
    tip.title = UI.Label(tip, "", 18, 0, 49, 336, 24, C.gold)
    tip.lines = {}
    for i = 1, 3 do
        local y = 49-i*24
        tip.lines[i] = {
            name = UI.Label(tip, "", 17, -71, y, 188, 24, C.cream_light, { align = ANCHOR_LEFT }),
            status = UI.Label(tip, "", 17, 100, y, 134, 24, C.cream_light, { align = ANCHOR_RIGHT }),
        }
    end
    tip.note = UI.Label(tip, "", 16, 0, -50, 340, 24, C.cream_light)
    tip:Hide()
    return tip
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
        row.invalidate = function(source)
            if not hud.destroyed and row.pet == source then
                row.dirty, hud.rows_dirty = true, true
            end
        end
        row.membership = function(source)
            if row.pet ~= source or hud.destroyed then return end
            row.invalidate(source)
            if not ThePlayer or not source:IsValid() or source:IsInLimbo()
                or net(source,"_pal_owner","") ~= ThePlayer.userid or not follower(source, ThePlayer) then
                hud.scan_after = nil
            end
        end
        row.removed = function(source)
            if row.pet == source then
                hud:SetPet(row, nil)
                hud.scan_after = nil
            end
        end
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
        row.damage = UI.Bar(row, -5, -5, 66, 100, 100, { .94, .69, .48, 1 }, 7)
        row.health = UI.Rect(row, -5, -5, 66, 7, C.green)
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
            local pip = UI.Image(row, "hitbox", x, -19, 18, 18)
            pip:SetClickable(true)
            local label = UI.Label(pip, style[1], 16, 0, 0, 18, 27, style[2],
                { font = UI.fonts.body, wrap = false })
            label:SetRegionSize(18, 18)
            pip:SetHoverText(style[3], { font = UI.fonts.body, font_size = 18,
                attach_to_parent = self, offset_x = 88, offset_y = 26 })
            pip.active = false
            pip:Hide()
            row.statuses[index] = pip
        end
        row:SetPosition(0, -43-(i-1)*STEP)
        row:Hide()
        self.rows[i] = row
    end
    self.skill_tip = skillTip(self)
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
    if self.collapsed then self:HideSkills() end
    UI.Style(self.toggle, "伙伴 " .. self.count .. (self.collapsed and "  ›" or "  ‹"), false, "dark")
    for i, row in ipairs(self.rows) do
        if i <= self.count and not self.collapsed then row:Show()
        else
            row:Hide()
            for _, badge in ipairs(row.statuses) do hideStatusTip(badge) end
        end
    end
end

local row_events = {
    pc_combat_dirty = "invalidate", pc_gear_dirty = "invalidate", healthdelta = "invalidate",
    pal_dirty = "membership", leaderchanged = "membership", onremove = "removed",
}

function PartyHUD:SetPet(row, pet)
    if row.pet == pet then return end
    local old = row.pet
    row.pet, row.pet_guid, row.look, row.status_mask = pet, nil, nil, nil
    if old then
        for event, callback in pairs(row_events) do
            self.inst:RemoveEventCallback(event, row[callback], old)
        end
    end
    if self.skill_row == row then self:HideSkills() end
    for _, badge in ipairs(row.statuses) do setStatus(badge, false, true) end
    if pet then
        for event, callback in pairs(row_events) do
            self.inst:ListenForEvent(event, row[callback], pet)
        end
        row.dirty, self.rows_dirty = true, true
    else
        row:Hide()
    end
    self.roster_revision = (self.roster_revision or 0) + 1
end

function PartyHUD:ClearParty()
    for _, row in ipairs(self.rows) do self:SetPet(row, nil) end
    self.pets, self.count, self.player_guid = {}, 0, nil
    self.scan_after, self.labels_after, self.reset_health = nil, nil, true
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
    local old_count = self.count
    self.pets = {}
    for i, row in ipairs(self.rows) do
        self.pets[i] = found[i]
        self:SetPet(row, found[i])
    end
    self.count = #self.pets
    if old_count ~= self.count or self.rows_dirty then self:Layout() end
end

function PartyHUD:RefreshRows(only_dirty)
    self.rows_dirty = nil
    for i, pet in ipairs(self.pets) do
        local row = self.rows[i]
        if not pet:IsValid() or pet:IsInLimbo() then
            self:SetPet(row, nil)
            self.scan_after = nil
        elseif not only_dirty or row.dirty then
            row.dirty, row.tip_dirty = nil, true
            local def = pet.pal_species or Species.Get((pet.prefab or ""):gsub("^pc_pal_", ""):gsub("^pc_", ""))
            local synced_stage = net(pet, "_pal_stage", "")
            local data = { species_id = def and def.id, stage = synced_stage ~= "" and synced_stage or "stage1",
                form = net(pet, "_pal_form", ""), shiny = net(pet, "_pal_shiny", false),
                everstone = net(pet, "_pal_everstone", false), faction = net(pet, "_pal_faction", ""),
                rift_affinity = net(pet, "_pal_rift_affinity", "") }
            if data.rift_affinity == "" then data.rift_affinity = nil end
            local look = table.concat({ pet.GUID, data.stage, data.form, tostring(data.shiny), tostring(data.everstone) }, ":")
            if row.look ~= look then row.portrait:SetSpecies(data) row.look = look end
            row.crest:SetElement(data)
            local name = net(pet, "_pal_nickname", "")
            UI.SetLabel(row.name, name ~= "" and name or def and def.name or "伙伴", 70)
            local synced_level = net(pet, "_pal_level", 0)
            local level = math.max(1, synced_level)
            UI.SetLabel(row.level, "Lv." .. level, 52)
            row.noncombatant = def and def.can_fight == false
            row.unlocked = synced_level > 0 and synced_stage ~= ""
                and Skills.SlotCount({ level = synced_level, stage = synced_stage }) or nil
            local hp = math.max(0, math.min(100, net(pet, "_pc_health", 100)))
            local swapped = row.pet_guid ~= pet.GUID or self.reset_health
            if swapped then
                row.pet_guid = pet.GUID
                resetHealth(row, hp)
                for _, pip in ipairs(row.pips) do pip.id, pip.serial, pip.ready, pip.flash = nil, nil, nil, 0 end
            elseif row.hp_target == 0 and hp > 0 then
                resetHealth(row, hp)
            elseif hp ~= row.hp_target then
                row.hp_from, row.hp_elapsed = row.hp, 0
                if hp < row.hp_target then
                    row.hp_pulse, row.healing = timing.hp_flash, false
                    row.trail_from, row.trail_elapsed = math.max(row.trail, row.hp, row.hp_target), 0
                    row.trail = row.trail_from
                else
                    -- A heal cancels pending damage; the trail must not move backwards.
                    row.trail, row.trail_from, row.trail_elapsed = hp, hp, trail_end
                    row.hp_pulse, row.healing = timing.hp_flash, true
                end
                row.hp_target = hp
            end
            local label, combat = activity(pet)
            local downed = hp <= 0
            UI.SetLabel(row.order, downed and "倒下" or label, 52)
            row.order:SetColour(unpack(downed and C.muted or combat and C.ink or C.muted))
            row.name:SetColour(unpack(downed and C.muted or C.ink))
            row.frame:Skin(UI.CardSkin(not downed and combat and "active" or "card"))
            for _, tile in pairs(row.frame.tiles) do
                if downed then tile:SetTint(.69, .68, .65, .88) else tile:SetTint(1, 1, 1, 1) end
            end
            local status_mask = net(pet, "_pc_combat_status", 0)
            row.status_mask = status_mask
            for index, status in ipairs(Combat.Statuses) do
                setStatus(row.statuses[index], not downed and Combat.HasStatus(status_mask, status.bit), swapped)
            end
            for slot, pip in ipairs(row.pips) do
                local id, ready, remaining, serial, seconds = Combat.ReadSlot(pet, slot)
                if id and id == pip.id and (serial ~= pip.serial or ready and pip.ready == false) then pip.flash = timing.pip end
                if id ~= pip.id then pip.flash = 0 end
                pip.id, pip.ready, pip.remaining, pip.serial, pip.seconds = id, ready, remaining, serial, seconds
                local skill = id and Skills.Skills[id]
                pip.color = element_colors[skill and (skill.faction or skill.element)] or element_colors[UI.Element(data)] or C.gold
            end
            row.combat = combat
        end
    end
    self.reset_health = nil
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

function PartyHUD:HideSkills()
    if self.skill_row then
        self.skill_row = nil
        self.skill_tip:Hide()
    end
end

local function slotText(row, slot)
    local pip = row.pips[slot]
    local skill = pip.id and Skills.Skills[pip.id]
    if row.noncombatant then return "生活伙伴", "不参战" end
    if row.unlocked and slot > row.unlocked then
        return "尚未解锁", slot == 2 and "Lv.5 解锁" or "Lv.12 进化后"
    end
    -- The network does not distinguish a vacant slot from a life skill.
    if not skill then return "未显示战斗技能", "" end
    if not pip.ready then return skill.name, "冷却约 " .. pip.seconds .. " 秒" end
    return skill.name, skill.trigger == "passive" and "被动 · 条件触发" or "冷却已结束"
end

function PartyHUD:HoverSkills(x, y, width, height, scale)
    if self.collapsed or self.drag then self:HideSkills() return end
    -- A geometric hover region keeps all three pips transparent to clicks.
    local cursor = TheInput:GetScreenPosition()
    local mx, my = cursor.x/scale-x, (cursor.y-height/2)/scale-y
    local row, dy
    if mx >= -39 and mx <= 5 then
        for i = 1, self.count do
            local center = -43-(i-1)*STEP
            if math.abs(my-center+18) <= 8 and self.rows[i].pet_guid then
                row, dy = self.rows[i], center
                break
            end
        end
    end
    if not row then self:HideSkills() return end
    local tip = self.skill_tip
    if self.skill_row ~= row or row.tip_dirty then
        row.tip_dirty = nil
        tip.title:SetString(row.hp_target <= 0 and "战斗技能 · 伙伴已倒下" or "战斗技能 · 三槽")
        for i, line in ipairs(tip.lines) do
            local name, status = slotText(row, i)
            line.name:SetString(i .. "  " .. name)
            line.status:SetString(status)
        end
        tip.note:SetString(row.noncombatant and "普通蝴蝶只参与生活工作和避险"
            or "冷却结束不代表可施放，仍需满足触发条件")
        self.skill_row = row
        tip:MoveToFront()
        tip:Show()
    end
    local dx = (WIDTH+TIP_WIDTH)/2 + 10
    if x+dx+TIP_WIDTH/2 > width/scale-8 then dx = -dx end
    local bound = height/(2*scale)-TIP_HEIGHT/2-12
    tip:SetPosition(dx, math.max(-bound, math.min(bound, y+dy))-y)
end

function PartyHUD:OnUpdate(dt)
    local player = ThePlayer
    local controls = player and player.HUD and player.HUD.controls
    local crafting = controls and controls.craftingmenu
    if not player or not player:IsValid() or not player.userid or player.userid == "" or not player.HUD
        or player:HasTag("playerghost") or TheFrontEnd:GetActiveScreen() ~= player.HUD
        or crafting and crafting.IsCraftingOpen and crafting:IsCraftingOpen()
        or player.HUD.IsVisible and not player.HUD:IsVisible() then
        if self.player_guid and (not player or not player:IsValid() or player.GUID ~= self.player_guid
            or player:HasTag("playerghost")) then self:ClearParty() end
        self:EndDrag()
        if self.shown then self:Hide() end
        self.scan_after, self.labels_after, self.reset_health = nil, nil, true
        return
    end
    if self.player_guid ~= player.GUID then
        self:ClearParty()
        self.player_guid = player.GUID
    end
    local paused = Combat.IsPaused()
    dt = paused and 0 or math.min(dt or 0, .1)
    local now = GetTime()
    if not self.scan_after or now >= self.scan_after then
        self.scan_after = now + DISCOVERY_SECONDS
        self:Discover(player)
    end
    if self.count == 0 then
        self:EndDrag()
        if self.shown then self:Hide() end
        self.reset_health = true
        return
    end
    if self.reset_health or not self.labels_after or not paused and now >= self.labels_after then
        self.labels_after = now + REFRESH_SECONDS
        self:RefreshRows()
    elseif self.rows_dirty then
        self:RefreshRows(true)
    end
    local width, height = TheSim:GetScreenSize()
    local position = self:GetPosition()
    local x, y = position.x, position.y
    if self.drag then
        local cursor = TheInput:GetScreenPosition()
        local drag = self.drag
        x, y = drag.px+(cursor.x-drag.x)/drag.scale, drag.py+(cursor.y-drag.y)/drag.scale
    end
    local bottom, scale
    x, y, bottom, scale = self:ClampPosition(x, y)
    self:HoverSkills(x, y, width, height, scale)
    if not self.drag and not self.skill_row and not self.toggle.pc_focus and not self.grip.pc_focus
        and tooltipOverlap(controls and controls.hover, x*scale, height/2+y*scale, bottom, scale) then
        if self.shown then self:Hide() end
        return
    end
    if not self.shown then self:Show() end
    for i = 1, self.count do
        local row = self.rows[i]
        if row.pet_guid and row.shown and not self.collapsed then self:AnimateRow(row, dt) end
    end
end

function PartyHUD:AnimateRow(row, dt)
    row.hp_elapsed = math.min(timing.hp, row.hp_elapsed+dt)
    local t = row.hp_elapsed/timing.hp
    row.hp = row.hp_from+(row.hp_target-row.hp_from)*(t*t*(3-2*t))
    row.trail_elapsed = math.min(trail_end, row.trail_elapsed+dt)
    local tail = math.max(0, (row.trail_elapsed-timing.hp_hold)/timing.hp_trail)
    row.trail = math.max(row.hp, row.hp_target+(row.trail_from-row.hp_target)*(1-tail*tail*(3-2*tail)))
    row.hp_pulse = math.max(0, row.hp_pulse-dt)
    local pulse = Motion.Ease(row.hp_pulse/timing.hp_flash)
    local downed, low = row.hp_target <= 0, row.hp_target > 0 and row.hp_target <= 25
    row.warning_time = (row.warning_time+dt)%1.4
    local warning = low and (.5-.5*math.cos(row.warning_time*math.pi*2/1.4)) or 0
    local base = downed and C.muted or row.hp > 60 and C.green or row.hp > 30 and C.food or C.red
    local flash = row.healing and pulse > 0 and { .46, .93, .67 } or { 1, .29, .24 }
    local blend = math.max(pulse*.82, warning*.24)
    sizeHealth(row.damage, row.healing and row.hp or row.trail)
    sizeHealth(row.health, row.hp)
    row.damage:SetTint(downed and .54 or .94, downed and .48 or .69, downed and .45 or .48, .9)
    row.health:SetTint(base[1]+(flash[1]-base[1])*blend, base[2]+(flash[2]-base[2])*blend,
        base[3]+(flash[3]-base[3])*blend, 1)
    if row.hp <= 0 then row.health:Hide() else row.health:Show() end
    for _, edge in ipairs(row.border) do
        if downed then edge:SetTint(.51, .48, .43, .65) edge:Show()
        elseif pulse > 0 then edge:SetTint(flash[1], flash[2], flash[3], .35+.65*pulse) edge:Show()
        elseif low then edge:SetTint(.95, .36, .24, .22+.38*warning) edge:Show()
        elseif row.combat then edge:SetTint(unpack(C.gold)) edge:Show() else edge:Hide() end
    end
    for _, badge in ipairs(row.statuses) do
        if badge.phase then
            badge.age = badge.age+dt
            local entering = badge.phase == "in"
            local progress = math.min(1, badge.age/(entering and timing.badge_in or timing.badge_out))
            local eased = Motion.Ease(progress)
            badge.alpha = Motion.Lerp(badge.from_alpha, entering and 1 or 0, eased)
            badge:SetScale(Motion.Lerp(badge.from, entering and 1 or .89, eased))
            badge:SetFadeAlpha(badge.alpha)
            if progress >= 1 then
                badge.phase = nil
                if not entering then badge:Hide() end
            end
        end
    end
    for slot, pip in ipairs(row.pips) do
        pip.flash = math.max(0, (pip.flash or 0)-dt)
        local colour, flash = pip.color or C.gold, Motion.Ease(pip.flash/timing.pip)*.78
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

function PartyHUD:OnHide()
    self:HideSkills()
    for _, row in ipairs(self.rows) do
        for _, badge in ipairs(row.statuses) do hideStatusTip(badge) end
    end
end

function PartyHUD:Kill()
    self.destroyed = true
    self:ClearParty()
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
