local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local Motion = require("palcraft/ui_motion")
local network = require("palcraft/network")
local C = UI.colors
local modes = { normal = "urgent", urgent = "silent", silent = "normal" }
local activity = require("palcraft/activity_log")
local urgent = activity.Urgent
local EventLog = Class(Widget, function(self)
    Widget._ctor(self, "PalCraftEventLog")
    self:SetPosition(-242, -172)
    self.expanded, self.unread = false, 0
    self:StartUpdating()
    self.entries, self.mode, self.muted, self.page = {}, "normal", {}, 1
    self.content = self:AddChild(Widget("EventLogContent"))
    network.Subscribe(self, function(message)
        if message.preferences then
            self.mode, self.muted = message.preferences.mode or "normal", message.preferences.muted or {}
            self:Render()
        end
    end)
    self:Render()
end)
function EventLog:CycleMode()
    self.mode = modes[self.mode]
    network.Request("dnd", {}, { mode = self.mode })
    self:Render()
end
function EventLog:Mute(id)
    self.muted[id] = not self.muted[id] or nil
    network.Request("mute_pal", {}, { id = id, muted = self.muted[id] == true })
    self:Render()
end
function EventLog:Expand(open)
    self.expanded, self.page = open, 1
    if open then
        if self.toast and urgent(self.toast) then self.pending_urgent = self.toast end
        self.toast, self.unread, self.next_toast = nil, 0, nil
        self.reading = {}
        for i, entry in ipairs(self.entries) do self.reading[i] = entry end
    else
        self.reading = nil
        if self.pending_urgent and GetTime() < self.expires_at then self.toast = self.pending_urgent end
        self.pending_urgent = nil
    end
    self:Render()
end
function EventLog:Allowed(entry)
    return not self.muted[entry.id] and self.mode ~= "silent" and (self.mode == "normal" or urgent(entry))
end
function EventLog:OnUpdate()
    local now = GetTime()
    if self.next_toast and now >= self.started_at + 2.6 then
        self.toast, self.next_toast = self.next_toast, nil
        self.started_at, self.expires_at = now, now + 6
        self:Render()
    elseif (self.toast or self.pending_urgent) and now >= self.expires_at then
        self.toast, self.pending_urgent = nil, nil
        self:Render()
    end
    if self.toast_card and self.toast then
        local remaining = (self.next_toast and self.started_at + 2.6 or self.expires_at) - now
        local alpha = Motion.NoticeAlpha(now - self.started_at, remaining)
        if alpha ~= self.toast_alpha then
            self.toast_card:SetFadeAlpha(alpha)
            self.toast_alpha = alpha
        end
    end
    if ThePlayer and ThePlayer.HUD and TheFrontEnd and TheFrontEnd:GetActiveScreen() == ThePlayer.HUD then
        self.content:Show()
    else self.content:Hide() end
end

local function retreat()
    network.Request("combat_order", {}, { order = "retreat" })
end
function EventLog:Render()
    local parent = self.content
    self.toast_card, self.toast_alpha = nil, nil
    parent:KillAllChildren()
    local pill = UI.Button(parent, (self.expanded and "收起动态  " or "伙伴动态  ") .. self.unread, -19, 0, 168, 30,
        function() self:Expand(not self.expanded) end, false, nil, "dark")
    UI.Image(pill, "bell", -63, 0, 21)
    local mode = UI.Button(parent, "", 86, 0, 34, 30, function() self:CycleMode() end, false,
        require("palcraft/strings").DND[self.mode] .. " · 切换正常 / 仅紧急 / 静默", "dark")
    UI.Image(mode, self.mode == "normal" and "bell" or self.mode == "urgent" and "bell_urgent" or "bell_muted", 0, 0, 19)
    if self.toast and not self:Allowed(self.toast) then self.toast = nil end
    if self.pending_urgent and not self:Allowed(self.pending_urgent) then self.pending_urgent = nil end
    local entries = self.expanded and self.reading or {self.toast}
    local pages = math.max(1, math.ceil(#entries / 5))
    self.page = math.min(self.page, pages)
    if self.expanded then UI.Card(parent, -46, -152, 370, 260, "dark") end
    for i = 1, 5 do
        local entry = entries[(self.page - 1) * 5 + i]
        if entry then
            local alert = urgent(entry)
            local growth = entry.kind == "learned" or entry.kind == "growth"
            local w, x, y = (self.expanded or growth) and 350 or 270, self.expanded and -46 or -32, -47 - (i-1)*42
            local card = UI.Button(parent, "", x, y, w, 34, function()
                if growth and entry.id then
                    network.Request("open_profile", { pal_id = entry.id })
                elseif entry.x and entry.z then network.Track(entry) end
            end, false, entry.text .. (growth and " · 点击查看伙伴" or ""), "dark")
            if not self.expanded then self.toast_card = card end
            for _,tile in pairs(card.pc_skin.tiles) do tile:SetTint(1,1,1,.9) end
            UI.Rect(card, 7-w/2, 0, 4, 23, alert and C.red or C.teal)
            local right = w/2-6
            if self.expanded and entry.id and not activity.Camp(entry) then
                UI.Button(card, self.muted[entry.id] and "开" or "静", right-16, 0, 32, 26, function() self:Mute(entry.id) end, false, "单宠静音")
                right = right-36
            end
            if alert and not activity.Camp(entry) then UI.Button(card, "撤回", right-26, 0, 52, 26, retreat, false, nil, "danger") right = right-56 end
            local left = 14-w/2
            local text = (entry.name and entry.name .. " · " or "") .. entry.text:gsub("[\r\n]+"," ")
            UI.Label(card, text, 16, (right+left)/2, 0, right-left, 26,
                growth and C.gold or C.cream_light, {align=ANCHOR_LEFT})
        end
    end
    if self.expanded then
        UI.Button(parent, "较新", -166, -256, 86, 28, function() self.page = (self.page - 2) % pages + 1 self:Render() end)
        UI.Label(parent, self.page .. "/" .. pages, 15, -46, -256, 100, 26, C.cream_light)
        UI.Button(parent, "较早", 74, -256, 86, 28, function() self.page = self.page % pages + 1 self:Render() end)
    end
end
function EventLog:Push(entry)
    if type(entry) ~= "table" or type(entry.text) ~= "string" then return end
    if entry.owner and (not ThePlayer or entry.owner ~= ThePlayer.userid) then return end
    if entry.kind == "camp_clear" then
        for _, key in ipairs({ "toast", "pending_urgent", "next_toast" }) do
            local alert = self[key]
            if alert and alert.kind == "camp_alarm" and alert.id == entry.id then self[key] = nil end
        end
    end
    if entry.seq then
        for i, old in ipairs(self.entries) do if old.seq == entry.seq then table.remove(self.entries, i) break end end
    end
    if self:Allowed(entry) then
        local now, current = GetTime(), self.toast or self.pending_urgent
        local same = entry.seq and current and current.seq == entry.seq
        if not same then self.unread = math.min(30,self.unread+1) end
        if urgent(entry) then
            if self.expanded then self.pending_urgent = entry else self.toast = entry end
            self.next_toast = nil
            if not same then self.started_at = now end
            self.expires_at = now + 12
        elseif not self.expanded and not (current and urgent(current) and now < self.expires_at) then
            if same then self.toast = entry
            elseif current and now < self.started_at + 2.6 then
                -- Only the most recent pending notice competes for HUD space.
                -- The full history still records every event.
                self.next_toast = entry
            else
                self.toast, self.next_toast = entry, nil
                self.started_at, self.expires_at = now, now + 6
            end
        end
    end
    table.insert(self.entries, 1, entry)
    while #self.entries > 30 do table.remove(self.entries) end
    self:Render()
end
function EventLog:OnDestroy()
    network.Unsubscribe(self)
    EventLog._base.OnDestroy(self)
end
return EventLog
