local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local network = require("palcraft/network")
local S = require("palcraft/strings")
local C = UI.colors
local modes = { normal = "urgent", urgent = "silent", silent = "normal" }
local urgent = { hit = true, death = true, boss_aoe = true, danger = true }
local EventLog = Class(Widget, function(self)
    Widget._ctor(self, "PalCraftEventLog")
    self:SetPosition(-225, -170)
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
        self.reading = {}
        for i, entry in ipairs(self.entries) do self.reading[i] = entry end
    else self.reading = nil end
    self:Render()
end
function EventLog:Render()
    local parent = self.content
    parent:KillAllChildren()
    UI.Button(parent, self.expanded and "收起日志" or "伙伴日志 " .. #self.entries, -71, 0, 221, 31, function() self:Expand(not self.expanded) end)
    local bell = UI.Button(parent, S.DND[self.mode], 119, 0, 154, 31, function() self:CycleMode() end, false, "仅影响自己的伙伴提醒；点击切换正常 / 仅紧急 / 全部静默。")
    UI.Image(bell, self.mode == "normal" and "bell" or self.mode == "urgent" and "bell_urgent" or "bell_muted", -59, 0, 22)
    local entries = {}
    if self.expanded then entries = self.reading or self.entries
    else
        for _, entry in ipairs(self.entries) do
            if not self.muted[entry.id] and self.mode ~= "silent" and (self.mode == "normal" or urgent[entry.kind] or entry.urgent) then entries[#entries + 1] = entry end
            if #entries >= 3 then break end
        end
    end
    local count = self.expanded and 5 or 3
    local pages = math.max(1, math.ceil(#entries / count))
    self.page = math.max(1, math.min(self.page, pages))
    for i = 1, count do
        local entry = entries[(self.page - 1) * count + i]
        if entry then
            local y = -49 - (i - 1) * 64
            local card = UI.Button(parent, "", 0, y, 396, 61, function()
                if entry.x and entry.z then network.Track(entry) end
            end, false, entry.text, "log_strip")
            UI.Label(card, (entry.urgent or urgent[entry.kind]) and "!" or "+", 21, -178, 9, 25, 25, urgent[entry.kind] and C.red or C.teal)
            -- Native truncation measures autosized text; a fixed region never shrinks.
            local heading = UI.Label(card, entry.name or "营地动态", 16, -36, 15)
            heading:SetTruncatedString(entry.name or "营地动态", 247, 64, true)
            heading:SetRegionSize(254, 23)
            local text = UI.Label(card, entry.text or "", 15, -2, -12, nil, nil, C.muted)
            text:SetTruncatedString(entry.text or "", 310, 96, true)
            text:SetRegionSize(318, 28)
            if entry.id then UI.Button(card, self.muted[entry.id] and "开" or "静", 174, 13, 30, 25, function() self:Mute(entry.id) end, false, "仅静音这位伙伴") end
            if entry.kind == "boss_aoe" then UI.Button(card, "撤回", 162, -15, 58, 24, function() network.Request("combat_order", {}, { order = "retreat" }) end) end
        end
    end
    if self.expanded then
        UI.Button(parent, "< 较新", -126, -383, 111, 28, function() self.page = (self.page - 2) % pages + 1 self:Render() end)
        UI.Label(parent, self.page .. "/" .. pages .. " · 最多30条", 15, 0, -383, 170, 26)
        UI.Button(parent, "较早 >", 126, -383, 111, 28, function() self.page = self.page % pages + 1 self:Render() end)
    end
end
function EventLog:Push(entry)
    if type(entry) ~= "table" or type(entry.text) ~= "string" then return end
    if entry.owner and (not ThePlayer or entry.owner ~= ThePlayer.userid) then return end
    if entry.seq then
        for i, old in ipairs(self.entries) do if old.seq == entry.seq then table.remove(self.entries, i) break end end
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
