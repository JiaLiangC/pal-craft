local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local Motion = require("palcraft/ui_motion")
local C = UI.colors
local network = require("palcraft/network")
local titles = {
    defense="守卫排班", battle_stock="战备授权",
    wall_care="墙体修缮",
    production="生产缺口", expedition="出征装包", work_preview="派工依据", restock="持续补库",
    upgrade="建造与升级", pals="伙伴详情", jobs="派工与物流", warehouse="仓库与备货",
    stock_preview="备货预览", box_detail="授权仓设置", summary="离营摘要", facilities="营地设施",
    world="荒野见闻", wanderers="流浪伙伴", tribute="猪王贡箱", tribute_delivery="贡箱运输",
    bosses="讨伐录", encyclopedia="物种图鉴",
}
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
    local scroll = UI.Frame(self.root, 0, 0, 930, 610, true)
    UI.CornerFlourishes(scroll, 930, 610)
    UI.Card(self.root, 0, -232, 886, 49, "inset")
    self.content = self.root:AddChild(Widget("CampContent"))
    self.controls, self.history, self.page = {}, {}, page or "base"
    self:UpdateSnapshot(snapshot)
    network.Subscribe(self, function(result)
        if self.closing or self.cleaned then return end
        if self.refresh_id and self.refresh_id == result.request_id then
            self.refresh_id = nil
            if self.checking then
                if result.ok and self.snapshot == result.snapshot then
                    self.checking = nil
                    self.notice = "已刷新实际结果，请核对后再操作。"
                else
                    self.notice = "暂时无法核对。将自动刷新，也可关闭后重新打开。"
                end
                self:Render()
            end
            return
        end
        if not self.waiting or self.waiting ~= result.request_id then return end
        if result.action == "expedition_transfer" then self.trip_quote = nil end
        if result.action == "wall_repair" then self.wall_quote = nil end
        if result.unverified then return self:CheckResult() end
        if result.action == "wall_preview" and self.page == "wall_care" then
            self.wall_quote = result.ok and result.planning or nil
        elseif result.action == "work_preview" and self.page == "work_preview" then
            self.work_report = result.ok and result.planning or nil
        elseif (result.action == "production_preview" or result.action == "replenishment")
            and (self.page == "production" or self.page == "restock") then
            self.production_report = result.ok and result.planning or nil
            self.restock_target = nil
        elseif result.action == "expedition_preview" and self.page == "expedition" then
            self.trip_quote = result.ok and result.planning or nil
        end
        if result.message then self.notice = result.message end
        local request = self.staff_request
        if request and request.id == result.request_id then
            self.staff_request = nil
            if result.ok and self.page == "jobs" and request.draft == self.work_plan and request.draft.repair == request.repair then
                local draft = request.draft
                for _, relay in ipairs(self.snapshot.relays or {}) do
                    if relay.area_id == draft.area_id and relay.box_id == request.box_id and
                        relay.carrier_id == request.carrier_id and not relay.reason then
                        draft.step, draft.transport, draft.box_id = 4, "relay", request.box_id
                        draft.carrier_id, draft.repair = request.carrier_id, nil
                        self.notice = "运输伙伴已到岗。请核对原草稿，再确认开工。"
                        self.job_focus = "startWork"
                        break
                    end
                end
                if draft.repair then self.notice = "未确认原路线的运输岗位，请检查区域与中转箱。" end
            end
        end
        if result.ok == false then UI.PlayUI("deny") end
        self.waiting = nil
        self:Render()
    end)
    self.refresh_task = self.inst:DoPeriodicTask(4, function()
        if TheFrontEnd:GetActiveScreen() == self and not self.waiting then self:Send("refresh") end
    end)
    self:StartUpdating()
    Motion.Open(self.root)
end)
function Management:Keep(key, create)
    if not self.controls[key] then self.controls[key] = create() end
    self.controls[key].pc_generation = self.generation
    return self.controls[key]
end
function Management:Label(key, value, size, x, y, width, color, height, align)
    size = math.max(16, size or 18)
    local font = size >= 21 and UI.fonts.heading or UI.fonts.body
    local control = self:Keep("t" .. key, function() return UI.Label(self.content, "", size, x, y, width, height, color, { align = align, font = font }) end)
    control.pc_size = size
    control:SetSize(size)
    control:SetFont(font)
    control:SetHAlign(align or ANCHOR_MIDDLE)
    control.pc_wrap = height ~= nil and height >= size * 2
    control:EnableWordWrap(control.pc_wrap)
    control:SetRegionSize(width, math.max(height or 0, math.ceil(size * 1.65)))
    UI.SetLabel(control, value, width, control.pc_wrap)
    control:SetPosition(x, y)
    control:SetColour(unpack(color or C.cream))
    return control
end
function Management:Card(key, x, y, w, h, style)
    local card = self:Keep("c" .. key, function() return UI.Card(self.content, x, y, w, h, style) end)
    card:Resize(w,h)
    card:SetPosition(x, y)
    card:Skin(UI.CardSkin(style))
    return card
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
function Management:Crest(key, element, x, y, size)
    local control = self:Keep("crest" .. key, function() return UI.Crest(self.content, element, x, y, size) end)
    control:SetElement(element)
    control:SetPosition(x, y)
    return control
end
function Management:Button(key, caption, x, y, w, h, action, active, _, tip, texture)
    if self.pending and key ~= "confirmYes" and key ~= "confirmNo" then action = nil end
    local control = self:Keep("b" .. key, function()
        local button = UI.Button(self.content, caption, x, y, w, h, nil, active, tip, texture)
        return button
    end)
    -- Rebinding keeps focused controls alive across incoming snapshots.
    control:Resize(w,h)
    control.pc_action = action
    if self.job_buttons and action then self.job_buttons[#self.job_buttons+1] = "b"..key end
    UI.Style(control, caption, active, texture)
    if texture == "tab" or key:find("Tab", 1, true) or key:find("Filter", 1, true)
        or key:find("Prev", 1, true) or key:find("Next", 1, true) or key == "back" then control.pc_sound = "tab" end
    control:SetPosition(x, y)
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
        self:Button(field .. "Prev", "<", x - 58, y, 32, 27, function() self[field] = (self[field] - 2) % total + 1 self.switch_content = true self:Render() end, false, nil, nil, "tab")
        self:Label(field, self[field] .. "/" .. total, 16, x, y, 65)
        self:Button(field .. "Next", ">", x + 58, y, 32, 27, function() self[field] = self[field] % total + 1 self.switch_content = true self:Render() end, false, nil, nil, "tab")
    end
    return (self[field] - 1) * count
end
function Management:IsOwner() return ThePlayer and ThePlayer.userid == self.snapshot.owner end
function Management:ViewKey()
    return table.concat({ self.page, self.selected_pal or "", self.facility_tab or "nursery",
        self.dex_filter or 1, self.dex_selected or "", self.dex_form or 1, self.view_level or "", self.upgrade_route or "" }, ":")
end
function Management:FocusKey()
    local focus = TheFrontEnd:GetFocusWidget()
    while focus and focus ~= self.content do
        for key, widget in pairs(self.controls) do if widget == focus then return key end end
        focus = focus.parent
    end
end
function Management:Navigate(page, pal, context)
    if self.page ~= page then
        self.history[#self.history + 1] = { page = self.page, pal = self.selected_pal, focus = self:FocusKey() }
    end
    self.page, self.pending = page, nil
    if pal then self.selected_pal = pal.id end
    if page == "jobs" and pal then
        local draft = { id=pal.id, step=context and context.step or 2, role=context and context.role }
        self.plan_relay_page, self.plan_role_page, self.plan_area_page = nil, 1, 1
        self.job_focus = draft.step == 3 and "planBase" or "planRole1"
        local area = context and find(self.snapshot.routes, context.area_id)
        if area then
            draft.area_id, draft.source_id, draft.destination_id = area.id, area.source, area.destination
            if context.box_id then
                draft.transport, draft.box_id = "relay", context.box_id
                self.job_focus = "repairRelay"
            end
        end
        self.work_plan = draft
    end
    self:Render()
end
function Management:Send(action, palid, args)
    if self.closing or self.cleaned then return false end
    if self.waiting or self.checking and action ~= "refresh" then UI.PlayUI("deny") return false end
    if action == "refresh" and self.refresh_id and GetTime() - self.refresh_since <= 8 then return false end
    if action == "refresh" and self.checking and self.refresh_id then
        self.notice = "核对超时，正在重新刷新。也可关闭后重新打开。"
        self:Render()
    end
    if action == "refresh" and ThePlayer and self.snapshot.id == "field-" .. ThePlayer.userid then
        palid = self.selected_pal
    end
    network.Forget(self.refresh_id)
    self.refresh_id = nil
    local ok, request = network.Request(action, { base_id = self.snapshot.id, pal_id = palid, facility_id = self.snapshot.facility_id }, args or {})
    if action == "refresh" then
        if ok then self.refresh_id, self.refresh_since = request, GetTime() end
        return ok
    end
    if not ok then UI.PlayUI("deny") end
    if ok then self.waiting, self.waiting_since = request, GetTime() end
    if ok and action == "work_plan" and args and args.transport == "staff" then
        self.staff_request = {id=request, draft=self.work_plan, repair=self.work_plan.repair,
            carrier_id=palid, box_id=args.box_id}
    end
    self.notice = ok and "指令已送出，等伙伴回话。" or "现在无法提交这条指令。"
    self.pending = nil
    return ok
end
function Management:Confirm(message, operation, palid, args)
    if self.pending or self.waiting or self.checking then return end
    -- Confirmation actions only carry scalar RPC fields. Never retain the editable draft.
    local frozen = {}
    for key, value in pairs(args or {}) do frozen[key] = value end
    self.pending = { message = message, operation = operation, palid = palid, args = frozen,
        base = self.snapshot.id, page = self.page, facility = self.snapshot.facility_id }
    if self.page == "jobs" then
        local key = self:FocusKey()
        self.pending.focus = key and key:sub(2)
    end
    self:Render()
end
function Management:InvalidateConfirmation(operation)
    if self.pending and self.pending.operation == operation then
        self.pending = nil
        self.notice = "目标或材料已变化，请重新核对。"
    end
end
function Management:UpdateSnapshot(data)
    if self.closing or self.cleaned then return end
    if self.snapshot and data.id ~= self.snapshot.id then return end
    self.snapshot = data
    if self.production_report and self.production_report.ledger and data.order_revision
        and self.production_report.ledger.revision ~= data.order_revision then
        self:InvalidateConfirmation("replenishment")
        self.production_report, self.restock_target = nil, nil
    end
    local first = (data.pals or {})[1]
    if not find(data.pals, self.selected_pal) then self.selected_pal = first and first.id end
    if data.message then self.notice = data.message end
    self:Render()
end
function Management:Render()
    if self.closing or self.cleaned then return end
    local focus_key = self:FocusKey()
    local view = self:ViewKey()
    local switched = self.render_view ~= nil and (self.render_view ~= view or self.switch_content)
    if switched then Motion.Cancel(self.content) end
    local data = self.snapshot
    self.job_buttons = self.page == "jobs" and {} or nil
    self.generation = (self.generation or 0) + 1
    self:Image("clasp", "journal_knot", -406, 262, 60)
    local title = titles[self.page] or data.name or "我的营地"
    self:Label("title", title .. "  ·  营地 Lv." .. (data.level or 1), 24, -214, 262, 319, C.cream_light, 34, ANCHOR_LEFT)
    local season = data.season or {}
    local seasonName = ({ spring="春季", summer="夏季", autumn="秋季", winter="冬季" })[season.name]
    local remaining = season.days_remaining and (" · 剩余 " .. season.days_remaining .. " 天") or ""
    self:Label("season", data.season_text or (seasonName or "营地与荒野") .. remaining, 16, 140, 273, 395, C.paper_deep, 20, ANCHOR_RIGHT)
    self:Label("capacity", "驻守 " .. (data.workers or 0) .. "/" .. (data.worker_limit or 4) .. " · 随行 " .. (data.followers or 0) .. "/" .. (data.follower_limit or data.followers_limit or 1), 16, 140, 251, 395, C.cream_light, 20, ANCHOR_RIGHT)
    self:Button("close", "关闭", 395, 262, 76, 33, function() self:Close() end, false, nil, nil, "dark")
    if self.page ~= "base" then self:Button("back", "< 返回", -382, 201, 102, 30, function() self:Back() end, false, nil, nil, "dark") end
    pages[self.page](self, data, find(data.pals, self.selected_pal))
    local sections = { upgrade="base", summary="base", defense="jobs", battle_stock="pals", production="pals", expedition="pals",
        warehouse="pals", stock_preview="pals", box_detail="pals", work_preview="jobs", restock="pals", wall_care="pals",
        wanderers="world", tribute="world", tribute_delivery="world", bosses="world", encyclopedia="world" }
    if not self.pending then
        for i, entry in ipairs(nav) do
            local selected = (sections[self.page] or self.page) == entry[1]
            self:Button("nav" .. i, entry[2], -350 + (i - 1) * 175, selected and -227 or -234, 168, selected and 41 or 34,
                function() self:Navigate(entry[1]) end, selected, nil, nil, "tab")
        end
    else
        local pending = self.pending
        self:Card("confirm", 0, -232, 866, 44, "strip")
        self:Label("confirm", pending.message, 17, -90, -232, 630, C.red, 38)
        self:Button("confirmYes", "确认", 276, -232, 80, 31, function()
            if self.pending ~= pending or pending.page ~= self.page or pending.base ~= self.snapshot.id then return end
            self:Send(pending.operation, pending.palid, pending.args)
            self:Render()
        end, false, nil, nil, "primary")
        self:Button("confirmNo", "取消", 369, -232, 80, 31, function() self:Back() end)
    end
    self:Label("notice", self.notice or "Esc 逐层返回 · 打开卷轴时世界继续运转", 16, 0, -266, 850, C.ink)
    for key, control in pairs(self.controls) do
        if control.pc_generation ~= self.generation then control:Kill() self.controls[key] = nil end
    end
    if switched then
        Motion.Content(self.content)
        local focus = focus_key and self.controls[focus_key]
        if focus and focus.inst:IsValid() then focus:SetFocus()
        else
            for i, entry in ipairs(nav) do
                if entry[1] == (sections[self.page] or self.page) and self.controls["bnav" .. i] then
                    self.controls["bnav" .. i]:SetFocus()
                    break
                end
            end
        end
    end
    if self.content.pc_content_active then self.content:SetFadeAlpha(self.content.pc_content_alpha) end
    if self.page == "jobs" and self.job_focus then
        local focus = self.controls["b"..self.job_focus]
        if not focus or not focus.pc_action then
            focus = self.controls.bback
            for _, key in ipairs(self.job_buttons) do
                if key:find("^bcrew") or key:find("^bchoosePal") or key:find("^bplan") then
                    focus = self.controls[key]
                    break
                end
            end
        end
        if focus then focus:SetFocus() end
        self.job_focus = nil
    end
    self.render_view, self.switch_content = self:ViewKey(), nil
end
function Management:Back()
    if self.pending then
        if self.page=="jobs" then self.job_focus=self.pending.focus end
        self.pending = nil self:Render() return
    end
    local profile = self.controls.profile
    if profile and profile:Back() then return end
    if self.work_plan and self.page == "jobs" then
        if self.work_plan.repair then
            self.work_plan.repair, self.job_focus = nil, "repairRelay"
            self:Render()
            return
        end
        if self.work_plan.step > 1 then
            self.work_plan.step = self.work_plan.step - 1
            self.job_focus = ({"choosePal1","planRole1","planBase"})[self.work_plan.step]
            self:Render()
            return
        end
        self.work_plan = nil
    end
    local previous = table.remove(self.history)
    if previous then
        self.page, self.selected_pal = previous.page, previous.pal
        self:Render()
        local focus = previous.focus and self.controls[previous.focus]
        if focus and focus.inst:IsValid() then focus:SetFocus() end
    else self:Close() end
end
function Management:OnControl(control, down)
    if self.closing then return true end
    if not down and (control == CONTROL_CANCEL or control == CONTROL_PAUSE) then self:Back() return true end
    if self.job_buttons and #self.job_buttons > 0 then
        local previous = control == CONTROL_MOVE_UP or control == CONTROL_MOVE_LEFT
        if previous or control == CONTROL_MOVE_DOWN or control == CONTROL_MOVE_RIGHT then
            if not down then
                local focus, current = self:FocusKey(), 0
                for i, key in ipairs(self.job_buttons) do if key==focus then current=i break end end
                local index = (current-1+(previous and -1 or 1)) % #self.job_buttons + 1
                self.controls[self.job_buttons[index]]:SetFocus()
            end
            return true
        end
    end
    if self.pending then return Management._base.OnControl(self, control, down) end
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
function Management:CheckResult()
    self.trip_quote, self.production_report, self.wall_quote = nil, nil, nil
    network.Forget(self.waiting)
    self.waiting, self.staff_request, self.checking = nil, nil, true
    self.notice = "暂未确认指令结果，正在刷新。"
    self:Send("refresh")
    self:Render()
end
function Management:OnUpdate(dt)
    if self.closing or self.cleaned then return end
    if self.waiting and GetTime() - self.waiting_since > 8 then
        self:CheckResult()
    end
    return Management._base.OnUpdate(self, dt)
end
function Management:Cleanup()
    Motion.CancelTree(self.root)
    if self.cleaned then return end
    self.cleaned = true
    network.Forget(self.waiting)
    network.Forget(self.refresh_id)
    if self.refresh_task then self.refresh_task:Cancel() self.refresh_task = nil end
    network.Unsubscribe(self)
    self:StopUpdating()
    for _, control in pairs(self.controls) do
        if control.OnHide then control:OnHide() end
    end
end
function Management:Close()
    if self.closing or self.cleaned then return end
    self.closing = true
    self:Cleanup()
    if not self:IsVisible() then TheFrontEnd:PopScreen(self) return end
    self.root:Disable()
    Motion.Close(self.root, function()
        self:Cleanup()
        TheFrontEnd:PopScreen(self)
    end)
end
function Management:OnHide()
    Motion.CancelTree(self.root, true)
    for _, control in pairs(self.controls) do if control.OnHide then control:OnHide() end end
    if self.closing then self:Cleanup() TheFrontEnd:PopScreen(self) end
end
function Management:OnDestroy()
    self:Cleanup()
    Management._base.OnDestroy(self)
end
function Management:Kill()
    self:Cleanup()
    Management._base.Kill(self)
end
return Management
