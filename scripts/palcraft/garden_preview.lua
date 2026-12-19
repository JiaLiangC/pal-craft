local UI = require("palcraft/forgeui")
local layout = require("palcraft/garden_layout")
local flowers = require("palcraft/flowers")
local gardening = require("palcraft/gardening")
local M = {}

function M.Init(screen, root, plan, back)
    screen.plan, screen.back = {}, back
    for key, value in pairs(plan) do screen.plan[key] = value end
    screen.drawing = plan.kind == "free" and not plan.path
    if screen.drawing then screen.plan.path = {} end
    UI.Card(root, 0, -74, 816, 100, "dark")
    screen.title = UI.Label(root, "", 21, 0, -55, 786, 32, UI.colors.cream_light)
    local hint = screen.drawing and "左键加点    右键撤销    回车确认    Esc 返回"
        or plan.kind == "single" and "左键确认    右键返回"
        or "滚轮调范围    Q / E 旋转    左键确认    右键返回"
    UI.Label(root, hint .. "    红色跳过 · 每株种子、花瓣各 1", 17, 0, -91, 788, 29, UI.colors.paper_deep)
end

local function show(screen, i, point, valid, cursor)
    local mark = screen.marks[i]
    if not mark then
        mark = CreateEntity()
        mark.entity:AddTransform()
        mark.entity:AddAnimState()
        mark.Transform:SetTwoFaced()
        mark:AddTag("FX")
        mark:AddTag("NOCLICK")
        mark.persists = false
        mark.AnimState:SetLightOverride(.6)
        screen.marks[i] = mark
    end
    if mark.flower ~= point.flower then
        local wild = point.flower == "wild"
        local bank = wild and "flowers" or flowers.ByID[point.flower].prefab
        mark.AnimState:SetBank(bank)
        mark.AnimState:SetBuild(bank)
        mark.AnimState:PlayAnimation(wild and "f1" or "idle", true)
        mark.flower = point.flower
    end
    mark.Transform:SetPosition(point.x, 0, point.z)
    if valid then mark.AnimState:SetMultColour(1, 1, 1, cursor and .45 or .82)
    else mark.AnimState:SetMultColour(1, .14, .12, .78) end
end

function M.Update(screen, pos, dt)
    screen.elapsed = (screen.elapsed or 0) + (dt or 0)
    if screen.x == pos.x and screen.z == pos.z and screen.elapsed < .25 then return end
    screen.x, screen.z, screen.elapsed = pos.x, pos.z, 0
    local plan = screen.plan
    if not screen.drawing or #plan.path == 0 then plan.x, plan.z = pos.x, pos.z end
    local center = require("palcraft/field_order").ValidPoint(ThePlayer, plan.x, plan.z, plan.radius)
    local anchored = center and gardening.Anchor(plan)
    local n = 0
    screen.candidate = nil
    if screen.drawing then
        n = #plan.path
        if n < layout.MAX_POINTS then
            plan.path[n + 1] = { x = pos.x - plan.x, z = pos.z - plan.z }
            if layout.Clean(plan) then screen.candidate = plan.path[n + 1] end
        end
    end
    local points, open = layout.Points(plan), 0
    if screen.drawing then plan.path[n + 1] = nil end
    for i, point in ipairs(points) do
        local cursor = screen.drawing and i > n
        local valid = anchored and (not cursor or screen.candidate ~= nil) and gardening.OpenPoint(point)
        show(screen, i, point, valid, cursor)
        if cursor and not valid then screen.candidate = nil end
        if valid and not cursor then open = open + 1 end
    end
    for i = #screen.marks, #points + 1, -1 do
        screen.marks[i]:Remove()
        screen.marks[i] = nil
    end
    screen.valid = open > 0
    local label = layout.Names[plan.kind] .. " · " .. flowers.ByID[plan.flower].name
    if plan.mix then label = label .. " / " .. flowers.ByID[plan.mix].name end
    if not center then label = "中心请选择离你六格内的陆地"
    elseif not anchored then label = plan.kind == "hive" and "请对准蜂箱" or "请对准建筑"
    elseif screen.drawing then label = label .. "    已绘 " .. n .. " / " .. layout.MAX_POINTS .. "    首点八步内"
    else label = label .. "    可种 " .. open .. " / " .. #points .. " 株    确认后替换登记" end
    UI.SetLabel(screen.title, label, 786)
end

function M.Confirm(screen)
    if not screen.valid then return end
    local plan = layout.Clean(screen.plan)
    if not plan then return end
    plan.save = screen.plan.save
    TheFrontEnd:PopScreen(screen)
    screen.submit(plan)
end
function M.Control(screen, control, down)
    local plan = screen.plan
    if control == CONTROL_ZOOM_IN or control == CONTROL_ZOOM_OUT then
        if down and plan.kind ~= "free" then
            plan.radius = math.min(8, math.max(2, plan.radius + (control == CONTROL_ZOOM_IN and 2 or -2)))
            screen.x = nil
        end
    elseif control == CONTROL_ROTATE_LEFT or control == CONTROL_ROTATE_RIGHT then
        if down and not screen.drawing then
            plan.rotation = (plan.rotation + (control == CONTROL_ROTATE_LEFT and -1 or 1)) % 8
            screen.x = nil
        end
    elseif control == CONTROL_SECONDARY or control == CONTROL_CANCEL or control == CONTROL_PAUSE then
        if not down then
            if control == CONTROL_SECONDARY and screen.drawing and #plan.path > 0 then
                table.remove(plan.path)
                screen.x, screen.valid = nil, false
            else
                TheFrontEnd:PopScreen(screen)
                if screen.back then screen.back() end
            end
        end
    elseif control == CONTROL_PRIMARY or control == CONTROL_ACCEPT then
        if down then screen.armed = true
        elseif screen.armed then
            screen.armed = nil
            if not screen.drawing then M.Confirm(screen)
            elseif screen.candidate then
                plan.path[#plan.path + 1] = screen.candidate
                screen.x, screen.candidate, screen.valid = nil, nil, true
            end
        end
    else return false end
    return true
end
return M
