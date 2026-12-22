local UI = require("palcraft/forgeui")
local layout = require("palcraft/garden_layout")
local flowers = require("palcraft/flowers")
local gardening = require("palcraft/gardening")
local orders = require("palcraft/field_order")
local M = {}

local colors = { seen={1,.83,.45,1}, open={.66,.97,.79,1}, blocked={1,.64,.52,1} }
local MOVING, STILL = 1/12, .25

function M.Init(screen, root, plan, back, options)
    local info = options and options.info or {}
    screen.plan, screen.back, screen.info = {}, back, info
    for key, value in pairs(plan) do screen.plan[key] = value end
    screen.drawing = plan.kind == "free" and (not plan.path or options and options.editable)
    if screen.drawing then
        screen.plan.path, screen.plan.rotation = {}, 0
        for i,p in ipairs(plan.path or {}) do screen.plan.path[i] = {x=p.x,z=p.z} end
    end
    UI.Card(root, 0, -81, 825, 138, "dark")
    screen.title = UI.Label(root, "", 19, -170, -35, 440, 32, UI.colors.cream_light)
    local registration = info.bed and "确认将替换原登记" or "确认后登记新方案"
    UI.Label(root, registration .. (plan.save and " · 同时保存模板" or " · 原花不移除"),
        16, 226, -35, 324, 27, colors.seen)
    screen.totals = {}
    for i,key in ipairs({"seen","open","blocked"}) do
        screen.totals[key] = UI.Label(root, "", 18, -304+(i-1)*167, -66, 164, 28, colors[key])
    end
    local stock = info.supplies and info.remaining
        and string.format("打开时：材料 %d 株 · 今日余 %d",info.supplies,info.remaining)
        or "每株种子、花瓣各 1"
    UI.Label(root, stock, 16, 259, -66, 276, 27, UI.colors.cream_light)
    screen.reason = UI.Label(root, "", 16, 0, -95, 787, 27, UI.colors.cream_light)
    local hint = screen.drawing and "左键落笔 · 右键撤销 · 回车确认 · Esc 保留草稿返回"
        or plan.kind == "single" and "左键确认 · 右键返回"
        or (plan.kind == "free" and "" or "滚轮改大小 · ").."Q / E 旋转 · 左键确认 · 右键返回"
    UI.Label(root, hint .. "    红点跳过 · 同种不代表归属",16,0,-124,787,27,UI.colors.paper_deep)
end

local function show(screen, i, point, state, cursor)
    local mark = screen.marks[i]
    if not mark then
        mark = CreateEntity()
        mark.entity:AddTransform()
        mark.entity:AddAnimState()
        mark.Transform:SetTwoFaced()
        mark:AddTag("FX")
        mark:AddTag("NOCLICK")
        mark.persists = false
        mark.AnimState:SetLightOverride(.55)
        screen.marks[i] = mark
    end
    if mark.flower ~= point.flower then
        local wild = point.flower == "wild"
        local bank = wild and "flowers" or flowers.ByID[point.flower].prefab
        mark.AnimState:SetBuild(bank)
        mark.AnimState:SetBankAndPlayAnimation(bank, wild and "f1" or "idle", true)
        mark.flower = point.flower
    end
    mark.Transform:SetPosition(point.x, 0, point.z)
    if state == "seen" then mark.AnimState:SetMultColour(1,.76,.28,cursor and .4 or .64)
    elseif state == "open" then mark.AnimState:SetMultColour(.77,1,.84,cursor and .45 or .85)
    else mark.AnimState:SetMultColour(1,.17,.14,cursor and .5 or .78) end
end

local function trim(screen, count)
    for i = #screen.marks, count + 1, -1 do
        screen.marks[i]:Remove()
        screen.marks[i] = nil
    end
end

local function text(label, value, width)
    if label.pc_garden_text == value then return end
    label.pc_garden_text = value
    UI.SetLabel(label, value, width)
end

-- Evaluate the provisional stroke separately. Neither the counts nor the
-- submitted path ever include the floating cursor.
local function cursor(screen, pos, n, inspect)
    local plan = screen.plan
    if n == layout.MAX_POINTS then return 0, "已达点位上限，回车确认或右键撤销" end
    local candidate = { x=pos.x-plan.x, z=pos.z-plan.z }
    plan.path[n+1] = candidate
    local accepted = layout.Clean(plan) ~= nil
    plan.path[n+1] = nil
    local point = { x=pos.x, z=pos.z, flower=n%2==1 and plan.mix or plan.flower }
    local state, reason = "blocked", nil
    if not accepted then
        for _, p in ipairs(plan.path) do
            if (p.x-candidate.x)^2 + (p.z-candidate.z)^2 < .2^2 then return 0 end
        end
        reason = candidate.x^2 + candidate.z^2 > 64 and "超出首点八步" or "绘制点太近"
    elseif inspect then
        state, reason = inspect(point)
        if state == "open" then screen.candidate = candidate
        elseif state == "seen" then reason = "已见同种，请选空位" end
    end
    show(screen,n+1,point,state,true)
    return 1, reason and ("光标："..reason) or nil
end

local function feedback(screen, reason, tip)
    local info = screen.info
    local cost = info.remaining == 0 and "今日已满，明日再种"
        or info.supplies == 0 and "请将种子和花瓣放入主背包"
    local hint = reason or "每株种子、花瓣各 1 · 空位与权限仍需服务器核验"
    text(screen.reason,hint..((tip or cost) and ("    "..(tip or cost)) or ""),787)
end

local function refresh(screen,pos,query)
    local plan = screen.plan
    local drawn = screen.drawing and #plan.path or 0
    if drawn == 0 then plan.x, plan.z = pos.x, pos.z end
    local points = layout.Points(plan)
    local blocked
    if not orders.ValidPoint(ThePlayer,plan.x,plan.z,plan.radius) then
        blocked = "中心请选择离你六格内的陆地"
    elseif not gardening.Anchor(plan) then
        blocked = plan.kind == "hive" and "中心请对准蜂箱" or "中心请对准建筑"
    end
    local inspect = not blocked and (query or gardening.PreviewQuery(plan,points))
    local counts, reasons = { seen=0, open=0, blocked=0 }, {}
    local main, most = nil, 0
    for i,point in ipairs(points) do
        local state, reason = "blocked", blocked
        if inspect then state, reason = inspect(point) end
        show(screen,i,point,state,false)
        counts[state] = counts[state] + 1
        if reason then
            reasons[reason] = (reasons[reason] or 0) + 1
            if reasons[reason] > most then most,main = reasons[reason],reason end
        end
    end
    local extra, tip = 0,nil
    screen.candidate = nil
    if screen.drawing then extra,tip = cursor(screen,pos,drawn,inspect) end
    trim(screen,#points+extra)
    screen.valid = counts.open > 0
    local label = layout.Names[plan.kind].." · "..flowers.ByID[plan.flower].name
    if plan.mix then label = label.." / "..flowers.ByID[plan.mix].name end
    if screen.drawing then label = label.."    已绘 "..drawn.."/"..layout.MAX_POINTS end
    text(screen.title,label,440)
    text(screen.totals.seen,"已见同种 "..counts.seen,164)
    text(screen.totals.open,"空位可补 "..counts.open,164)
    text(screen.totals.blocked,"受阻 "..counts.blocked,164)
    local reason = blocked or main and ("主要受阻："..main.." ×"..most)
        or #points == 0 and "左键落下首点，后续点限八步内"
        or not screen.valid and "没有可补空位，请另选位置"
    screen.fixed = screen.drawing and { inspect=inspect, reason=reason, count=drawn, age=0 } or nil
    feedback(screen,reason,tip)
end

function M.Update(screen, pos, dt, force)
    if screen.closed then return end
    if not ThePlayer or not pos then
        if screen.x or force then
            trim(screen,0)
            screen.fixed = nil
            screen.x, screen.z, screen.candidate, screen.valid = nil,nil,nil,false
            text(screen.reason,"请将光标移回地面",787)
            for _,label in pairs(screen.totals) do text(label,"",164) end
        end
        return
    end
    screen.pointer_x, screen.pointer_z = pos.x, pos.z
    screen.elapsed = (screen.elapsed or 0) + (dt or 0)
    local fixed = screen.fixed
    if fixed then fixed.age = fixed.age + (dt or 0) end
    local moved = screen.x ~= pos.x or screen.z ~= pos.z
    if not force and screen.x and screen.elapsed < (moved and MOVING or STILL) then return end
    screen.x, screen.z, screen.elapsed = pos.x, pos.z, 0
    -- After the first stroke the origin is fixed. Only the pointer moves.
    -- A click or confirm always bypasses this short-lived observation.
    if not force and fixed and fixed.count > 0 and fixed.age < STILL then
        screen.candidate = nil
        local extra, tip = cursor(screen,pos,fixed.count,fixed.inspect)
        trim(screen,fixed.count+extra)
        feedback(screen,fixed.reason,tip)
        return
    end
    refresh(screen,pos)
end

local function now(screen)
    local pos
    if TheInput and TheInput.GetWorldPosition then pos = TheInput:GetWorldPosition()
    elseif screen.pointer_x then pos = {x=screen.pointer_x,z=screen.pointer_z} end
    M.Update(screen,pos,0,true)
    return pos
end

function M.Confirm(screen)
    if screen.closed then return end
    now(screen)
    if not screen.valid then return end
    local plan = layout.Clean(screen.plan)
    if not plan then return end
    plan.save = screen.plan.save
    screen.closed = true
    TheFrontEnd:PopScreen(screen)
    screen.submit(plan)
end

function M.Control(screen, control, down)
    if screen.closed then return true end
    local plan = screen.plan
    if control == CONTROL_ZOOM_IN or control == CONTROL_ZOOM_OUT then
        if down and plan.kind ~= "free" and plan.kind ~= "single" then
            plan.radius = math.min(8,math.max(2,plan.radius+(control == CONTROL_ZOOM_IN and 2 or -2)))
            now(screen)
        end
    elseif control == CONTROL_ROTATE_LEFT or control == CONTROL_ROTATE_RIGHT then
        if down and not screen.drawing and plan.kind ~= "single" then
            plan.rotation = (plan.rotation + (control == CONTROL_ROTATE_LEFT and -1 or 1)) % 8
            now(screen)
        end
    elseif control == CONTROL_SECONDARY or control == CONTROL_CANCEL or control == CONTROL_PAUSE then
        if not down then
            screen.armed = nil
            if control == CONTROL_SECONDARY and screen.drawing and #plan.path > 0 then
                table.remove(plan.path)
                now(screen)
            else
                screen.closed = true
                TheFrontEnd:PopScreen(screen)
                if screen.back then screen.back(plan) end
            end
        end
    elseif control == CONTROL_PRIMARY or control == CONTROL_ACCEPT then
        if down then screen.armed = true
        elseif screen.armed then
            screen.armed = nil
            if not screen.drawing then M.Confirm(screen)
            else
                local pos = now(screen)
                if screen.candidate then
                    plan.path[#plan.path+1] = screen.candidate
                    refresh(screen,pos,screen.fixed.inspect)
                end
            end
        end
    else return false end
    return true
end
return M
