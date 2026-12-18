local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local S = require("palcraft/strings")
local network = require("palcraft/network")
local C = UI.colors
local team_names = { "常规探险队", "暗影裂隙队", "月亮裂隙队" }
local Archive = Class(Screen, function(self, data)
    Screen._ctor(self, "PalCraftArchive")
    self.root = self:AddChild(Widget("ArchiveScroll"))
    self.root:SetHAnchor(ANCHOR_MIDDLE)
    self.root:SetVAnchor(ANCHOR_MIDDLE)
    self.root:SetScaleMode(SCALEMODE_PROPORTIONAL)
    UI.Frame(self.root, 0, 0, 930, 610, true)
    self.content = self.root:AddChild(Widget("Collection"))
    self.slot, self.page, self.filter = 1, 1, "all"
    self:UpdateSnapshot(data)
    network.Subscribe(self, function(result)
        if result.request_id == self.waiting then
            self.waiting = nil
            self.notice = result.message
            self:Render()
        end
    end)
    self.refresh_task = self.inst:DoPeriodicTask(4, function()
        if TheFrontEnd:GetActiveScreen() == self and not self.waiting then self:Send("archive_refresh") end
    end)
    self:StartUpdating()
end)
function Archive:Send(action, args)
    if self.waiting then return end
    local ok, id = network.Request(action, { facility_id = self.snapshot.id, base_id = self.snapshot.base_id }, args or {})
    if ok and action ~= "archive_refresh" then self.waiting, self.waiting_at = id, GetTime() end
    if action ~= "archive_refresh" then self.notice = ok and "正在办理，请等回话。" or "当前无法提交，请靠近收藏箱。" end
    self:Render()
end
function Archive:UpdateSnapshot(data)
    self.snapshot, self.waiting = data, nil
    if data.message then self.notice = data.message end
    if self.profile_root then
        local entry
        for _, pal in ipairs(data.entries or {}) do if pal.id == self.selected.id then entry = pal end end
        if entry then self.selected = entry self.profile:SetPal(entry, data)
        else self.profile_root:Kill() self.profile_root, self.profile = nil, nil end
    end
    self:Render()
end
function Archive:EditTeam()
    local members = ((self.snapshot.squads or {})[self.slot] or {}).members or {}
    self.draft, self.editing = {}, true
    for i, id in ipairs(members) do self.draft[i] = id end
    self:Render()
end
function Archive:Toggle(id)
    for i, member in ipairs(self.draft) do
        if member == id then table.remove(self.draft, i) self:Render() return end
    end
    if #self.draft < 3 then self.draft[#self.draft + 1] = id end
    self:Render()
end
function Archive:Render()
    local parent, data = self.content, self.snapshot
    parent:KillAllChildren()
    UI.Image(parent, "journal_knot", -406, 262, 60)
    UI.Label(parent, "伙伴收藏箱", 24, -154, 262, 440, 38, C.cream_light, { font = HEADERFONT, align = ANCHOR_LEFT })
    UI.Label(parent, (data.count or #(data.entries or {})) .. "/" .. (data.capacity or 0) .. " 藏位", 18, 250, 262, 205, 30, C.cream_light)
    UI.Button(parent, "关闭", 401, 262, 76, 31, function() TheFrontEnd:PopScreen(self) end, false, nil, "dark")
    for slot = 1, 3 do
        local index, x = slot, -285 + (slot - 1) * 285
        local team = (data.squads or {})[slot] or {}
        local members = self.editing and self.slot == slot and self.draft or team.members or {}
        UI.Button(parent, "", x, 186, 273, 56, function() self.slot, self.editing, self.draft = index, false, nil self:Render() end, self.slot == slot, nil, "card")
        UI.Label(parent, team.name or team_names[slot], 18, x, 197, 238, 24)
        UI.Label(parent, #members .. "/3 位伙伴", 15, x, 174, 243, 20, C.teal)
    end
    UI.Button(parent, self.editing and "保存当前小队" or "编辑这套小队", -252, 126, 313, 34, function()
        if self.editing then self.editing = false self:Send("squad_save", { slot = self.slot, members = self.draft })
        else self:EditTeam() end
    end)
    local team = (data.squads or {})[self.slot] or {}
    UI.Button(parent, "一键整队换出", 176, 126, 393, 38, not self.waiting and team.can_swap and function()
        self:Send("squad_swap", { slot = self.slot })
    end or nil, true, team.reason or "需要脱战、亲代未锁定、球袋空位与当前随行上限。", "primary")
    local filters = { { "all", "全部" }, { "shadow", "暗影" }, { "lunar", "月亮" }, { "fire", "火" }, { "ice", "冰" }, { "thunder", "雷" }, { "grass", "草" }, { "rock", "岩" }, { "dark", "暗" } }
    for i, entry in ipairs(filters) do UI.Button(parent, entry[2], -376 + (i - 1) * 94, 77, 88, 28, function() self.filter, self.page = entry[1], 1 self:Render() end, self.filter == entry[1]) end
    local entries = {}
    for _, entry in ipairs(data.entries or {}) do
        if self.filter == "all" or self.filter == entry.attribute or self.filter == entry.faction then entries[#entries + 1] = entry end
    end
    local pages = math.max(1, math.ceil(#entries / 6))
    self.page = math.max(1, math.min(self.page, pages))
    for i = 1, 6 do
        local entry = entries[(self.page - 1) * 6 + i]
        if entry then
            local x, y = -282 + (i - 1) % 3 * 282, i <= 3 and 7 or -101
            local selected = false
            for _, id in ipairs(self.draft or {}) do if id == entry.id then selected = true end end
            local card = UI.Button(parent, "", x, y, 273, 100, function()
                if self.editing then self:Toggle(entry.id)
                else self.selected = entry self:OpenProfile() end
            end, selected, entry.lock_reason, "panel")
            local portrait = card:AddChild(require("widgets/pcportrait")(entry, 82, 82))
            portrait:SetPosition(-87, 0)
            UI.Label(card, entry.name or S.Species[entry.species_id], 18, 42, 26, 162, 25)
            UI.Label(card, "Lv." .. (entry.level or 1) .. " " .. (S.Attributes[entry.faction] or S.Attributes[entry.attribute] or ""), 15, 42, 0, 162, 24, C.teal)
            UI.Label(card, selected and "已编入小队" or entry.lock_reason or (entry.active and "正在随行" or "球内休息"), 14, 42, -27, 162, 23, C.muted)
        end
    end
    if #entries == 0 then UI.Label(parent, "这里还没有符合筛选的伙伴。", 22, 0, -35, 800, 60, C.muted) end
    UI.Card(parent, 0, -182, 308, 40, "inset")
    UI.Button(parent, "<", -110, -182, 66, 29, function() self.page = (self.page - 2) % pages + 1 self:Render() end)
    UI.Label(parent, self.page .. "/" .. pages, 17, 0, -182, 100, 27)
    UI.Button(parent, ">", 110, -182, 66, 29, function() self.page = self.page % pages + 1 self:Render() end)
    UI.Label(parent, self.notice or "整队换阵由服务端一次完成；随行上限 Lv.1～5 为 1 / 1 / 2 / 3 / 3。", 17, 0, -240, 840, 50, C.muted)
end
function Archive:OpenProfile()
    if self.profile_root then self.profile_root:Kill() end
    self.profile_root = self.root:AddChild(Widget("ArchiveDetail"))
    UI.Frame(self.profile_root, 0, 0, 680, 477)
    self.profile = self.profile_root:AddChild(require("widgets/pccompanionprofile")(self.selected, function(action, args)
        local teacher = args and args.teacher_id
        if args then args.teacher_id = nil end
        network.Request(action == "work" and "open_management" or action, { pal_id = teacher or self.selected.id, base_id = self.snapshot.base_id, facility_id = self.snapshot.id }, args)
    end))
    self.profile:SetPal(self.selected, self.snapshot)
    local entry = self.selected
    UI.Button(self.profile_root, entry.stored == true and "单只取出" or "存回收藏箱", -132, -217, 248, 31,
        not entry.lock_reason and function() self:Send(entry.stored == true and "archive_take" or "archive_store", { entry_id = entry.id }) end or nil, false, entry.lock_reason)
    UI.Button(self.profile_root, "返回收藏箱", 151, -217, 248, 31, function() self.profile_root:Kill() self.profile_root, self.profile = nil, nil end)
end
function Archive:OnControl(control, down)
    if not down and (control == CONTROL_CANCEL or control == CONTROL_PAUSE) then
        if self.profile and self.profile:Back() then return true end
        if self.profile_root then self.profile_root:Kill() self.profile_root, self.profile = nil, nil
        elseif self.editing then self.editing, self.draft = false, nil self:Render()
        else TheFrontEnd:PopScreen(self) end
        return true
    end
    return Archive._base.OnControl(self, control, down)
end
function Archive:OnUpdate(dt)
    if self.waiting and GetTime() - self.waiting_at > 8 then
        self.waiting = nil
        self.notice = "未收到回话，请刷新确认实际队伍后再操作。"
        self:Render()
    end
    return Archive._base.OnUpdate(self, dt)
end
function Archive:OnDestroy()
    if self.refresh_task then self.refresh_task:Cancel() end
    network.Request("archive_close", { facility_id = self.snapshot.id, base_id = self.snapshot.base_id })
    network.Unsubscribe(self)
    Archive._base.OnDestroy(self)
end
return Archive
