local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local C = UI.colors
local network = require("palcraft/network")
local pages = require("screens/pc_managementpages")
local nav = { { "base", "营地总览" }, { "pals", "伙伴与备货" }, { "jobs", "派工与物流" }, { "facilities", "收藏箱与繁育" }, { "world", "图鉴与讨伐录" } }
local function find(list, id)
    for _, item in ipairs(list or {}) do if item.id == id then return item end end
end
local Management = Class(Screen, function(self, snapshot, page)
    Screen._ctor(self, "PalCraftManagement")
    self.root = self:AddChild(Widget("CampScroll"))
    self.root:SetHAnchor(ANCHOR_MIDDLE)
    self.root:SetVAnchor(ANCHOR_MIDDLE)
    self.root:SetScaleMode(SCALEMODE_PROPORTIONAL)
    UI.Frame(self.root, 0, 0, 930, 584)
    self.content = self.root:AddChild(Widget("CampContent"))
    self.controls, self.history, self.page = {}, {}, page or "base"
    self:UpdateSnapshot(snapshot)
    network.Subscribe(self, function(result)
        if result.message then self.notice = result.message end
        if self.waiting == result.request_id then self.waiting = nil self:Render() end
    end)
    self.refresh_task = self.inst:DoPeriodicTask(4, function()
        if TheFrontEnd:GetActiveScreen() == self and not self.waiting then self:Send("refresh") end
    end)
    self:StartUpdating()
end)
function Management:Keep(key, create)
    if not self.controls[key] then self.controls[key] = create() end
    self.controls[key].pc_generation = self.generation
    return self.controls[key]
end
function Management:Label(key, value, size, x, y, width, color, height)
    local control = self:Keep("t" .. key, function() return UI.Label(self.content, "", size, x, y, width, height, color) end)
    control:SetString(tostring(value or ""))
    control:SetPosition(x, y)
    control:SetColour(unpack(color or C.cream))
    return control
end
function Management:Image(key, asset, x, y, w, h)
    local control = self:Keep("i" .. key, function() return UI.Image(self.content, asset, x, y, w, h) end)
    local atlas, texture = UI.Resolve(asset)
    control:SetTexture(atlas, texture)
    control:SetSize(w, h or w)
    control:SetPosition(x, y)
    return control
end
function Management:Portrait(key, pal, x, y, size)
    local control = self:Keep("p" .. key, function() return self.content:AddChild(require("widgets/pcportrait")(pal, size, size)) end)
    control:SetSpecies(pal)
    control:SetPosition(x, y)
    return control
end
function Management:Button(key, caption, x, y, w, h, action, active, _, tip, texture)
    local control = self:Keep("b" .. key, function()
        local button = UI.Button(self.content, caption, x, y, w, h, nil, active, tip, texture)
        return button
    end)
    -- Rebinding keeps focused controls alive across incoming snapshots.
    control.pc_action = action
    control:SetOnClick(function() if control.pc_action then control.pc_action() end end)
    control:SetText(caption)
    control:SetPosition(x, y)
    control:SetTextColour(unpack(active and C.teal or C.cream))
    UI.Available(control, action ~= nil, tip)
    return control
end
function Management:Meter(key, x, y, width, ratio, color)
    local root = self:Keep("m" .. key, function() return self.content:AddChild(Widget("Meter")) end)
    root:KillAllChildren()
    UI.Bar(root, x, y, width, ratio, 1, color)
end
function Management:Pager(field, list, count, x, y)
    local total = math.max(1, math.ceil(#list / count))
    self[field] = math.max(1, math.min(self[field] or 1, total))
    if total > 1 then
        self:Button(field .. "Prev", "<", x - 58, y, 32, 27, function() self[field] = (self[field] - 2) % total + 1 self:Render() end)
        self:Label(field, self[field] .. "/" .. total, 16, x, y, 65)
        self:Button(field .. "Next", ">", x + 58, y, 32, 27, function() self[field] = self[field] % total + 1 self:Render() end)
    end
    return (self[field] - 1) * count
end
function Management:IsOwner() return ThePlayer and ThePlayer.userid == self.snapshot.owner end
function Management:Navigate(page, pal)
    if self.page ~= page then
        self.history[#self.history + 1] = { page = self.page, pal = self.selected_pal, focus = TheFrontEnd:GetFocusWidget() }
    end
    self.page, self.pending = page, nil
    if pal then self.selected_pal = pal.id end
    if page == "jobs" and pal then self.work_plan = { id = pal.id, step = 2 } end
    self:Render()
end
function Management:Send(action, palid, args)
    if self.waiting and action ~= "refresh" then return false end
    local ok, request = network.Request(action, { base_id = self.snapshot.id, pal_id = palid, facility_id = self.snapshot.facility_id }, args or {})
    if ok and action ~= "refresh" then self.waiting, self.waiting_since = request, GetTime() end
    self.notice = ok and "指令已送出，等伙伴回话。" or "现在无法提交这条指令。"
    self.pending = nil
    return ok
end
function Management:Confirm(message, operation, palid, args)
    self.pending = { message = message, operation = operation, palid = palid, args = args }
    self:Render()
end
function Management:UpdateSnapshot(data)
    self.snapshot = data
    local first = (data.pals or {})[1]
    if not find(data.pals, self.selected_pal) then self.selected_pal = first and first.id end
    if data.message then self.notice = data.message end
    self.waiting = nil
    self:Render()
end
function Management:Render()
    local data = self.snapshot
    self.generation = (self.generation or 0) + 1
    self:Label("title", (data.name or "我的营地") .. "  Lv." .. (data.level or 1), 25, -210, 251, 420, C.cream)
    self:Label("season", data.season_text or "营地与荒野", 17, 199, 257, 320, C.muted)
    self:Label("capacity", "驻守 " .. (data.workers or 0) .. "/" .. (data.worker_limit or 4) .. " · 随行 " .. (data.followers or 0) .. "/" .. (data.follower_limit or 1), 17, 199, 234, 320, C.teal)
    self:Button("close", "关闭", 403, 250, 65, 31, function() TheFrontEnd:PopScreen(self) end)
    if self.page ~= "base" then self:Button("back", "< 返回", -382, 206, 102, 30, function() self:Back() end) end
    pages[self.page](self, data, find(data.pals, self.selected_pal))
    for i, entry in ipairs(nav) do
        self:Button("nav" .. i, entry[2], -350 + (i - 1) * 175, -232, 168, 37,
            function() self:Navigate(entry[1]) end, self.page == entry[1])
    end
    if self.pending then
        local pending = self.pending
        self:Label("confirm", pending.message, 17, -90, -186, 630, C.red, 38)
        self:Button("confirmYes", "确认", 276, -184, 80, 31, function() self:Send(pending.operation, pending.palid, pending.args) self:Render() end)
        self:Button("confirmNo", "取消", 369, -184, 80, 31, function() self.pending = nil self:Render() end)
    else self:Label("notice", self.notice or "Esc 逐层返回 · 打开卷轴时世界继续运转", 16, 0, -276, 850, C.muted) end
    for key, control in pairs(self.controls) do
        if control.pc_generation ~= self.generation then control:Kill() self.controls[key] = nil end
    end
end
function Management:Back()
    if self.pending then self.pending = nil self:Render() return end
    local profile = self.controls.profile
    if profile and profile:Back() then return end
    if self.work_plan and self.page == "jobs" then
        if self.work_plan.step > 1 then self.work_plan.step = self.work_plan.step - 1 else self.work_plan = nil end
        self:Render()
        return
    end
    local previous = table.remove(self.history)
    if previous then
        self.page, self.selected_pal = previous.page, previous.pal
        self:Render()
        if previous.focus and previous.focus.inst:IsValid() then previous.focus:SetFocus() end
    else TheFrontEnd:PopScreen(self) end
end
function Management:OnControl(control, down)
    if not down and (control == CONTROL_CANCEL or control == CONTROL_PAUSE) then self:Back() return true end
    if self.page == "pals" and not down and (control == CONTROL_MOVE_UP or control == CONTROL_MOVE_DOWN) then
        local list = self.snapshot.pals or {}
        for i, pal in ipairs(list) do
            if pal.id == self.selected_pal and #list > 1 then
                self.selected_pal = list[(i - 1 + (control == CONTROL_MOVE_UP and -1 or 1)) % #list + 1].id
                self:Render()
                return true
            end
        end
    end
    return Management._base.OnControl(self, control, down)
end
function Management:OnUpdate(dt)
    if self.waiting and GetTime() - self.waiting_since > 8 then
        self.waiting = nil
        self.notice = "暂未收到回话，刷新查看实际结果后再操作。"
        self:Render()
    end
    return Management._base.OnUpdate(self, dt)
end
function Management:OnDestroy()
    if self.refresh_task then self.refresh_task:Cancel() end
    network.Unsubscribe(self)
    Management._base.OnDestroy(self)
end
return Management
