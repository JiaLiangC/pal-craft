-- Client-side inspection reads real replicated entities and real widget state.
assert(ThePlayer and not TheWorld.ismastersim)
local Q = rawget(_G, "PCShotsClient") or {}
PCShotsClient = Q
function Q.Poll()
    if ThePlayer._shot_poll then ThePlayer._shot_poll:Cancel() end
    ThePlayer._shot_poll = ThePlayer:DoPeriodicTask(.25, function()
        local loaded, serial, command = pcall(dofile, "/tmp/palcraft-client-qa/client-command.lua")
        if not loaded or type(command) ~= "function" then return end
        if serial == Q.last_serial then return end
        Q.last_serial = serial
        local ok, reason = pcall(command)
        print("SHOT_COMMAND", serial, ok and "OK" or tostring(reason))
    end)
    print("SHOT_POLL_READY")
end
function Q.Camera(distance)
    TheCamera.paused = false
    TheCamera:SetTarget(ThePlayer)
    TheCamera:SetDistance(distance or 40)
    TheCamera:SetHeadingTarget(90)
    TheCamera:SetOffset(Vector3(0, 0, -8))
    TheCamera:Snap()
end
function Q.Close()
    while TheFrontEnd:GetActiveScreen() ~= ThePlayer.HUD do TheFrontEnd:PopScreen() end
    TheFrontEnd:HideConsoleLog()
end
function Q.FrameCamp()
    local x, _, z = ThePlayer.Transform:GetWorldPosition()
    local base, best
    for _, entity in ipairs(TheSim:FindEntities(x, 0, z, 50)) do
        if entity.prefab == "pc_dark_terminal" then
            local distance = ThePlayer:GetDistanceSqToInst(entity)
            if not best or distance < best then base, best = entity, distance end
        end
    end
    assert(base, "Camp must be replicated before framing")
    local position = base:GetPosition()
    TheCamera:SetTarget(nil)
    TheCamera:SetOffset(Vector3(position.x, 0, position.z))
    TheCamera:SetDistance(50)
    TheCamera:SetHeadingTarget(90)
    TheCamera:Snap()
    TheCamera.paused = true
end
function Q.Page(page)
    local screen = TheFrontEnd:GetActiveScreen()
    if screen.name == "ConsoleScreen" then screen = TheFrontEnd.screenstack[#TheFrontEnd.screenstack - 1] end
    assert(screen.name == "PalCraftManagement", screen.name)
    screen:Navigate(page)
end
function Q.Audit(name)
    local width, height = TheSim:GetScreenSize()
    assert(width == 1280 and height == 800, "Incorrect actual game viewport")
    local screen = TheFrontEnd:GetActiveScreen()
    if screen.name == "ConsoleScreen" then screen = TheFrontEnd.screenstack[#TheFrontEnd.screenstack - 1] end
    local labels, buttons, widgets, names = {}, 0, 0, {}
    local function scan(widget)
        if not widget:IsVisible() then return end
        widgets = widgets + 1
        if type(widget.name) == "string" then names[widget.name] = true end
        if widget.onclick then buttons = buttons + 1 end
        if widget.GetString then
            local value = widget:GetString()
            if value and value ~= "" then labels[#labels + 1] = value end
        end
        for child in pairs(widget.children or {}) do scan(child) end
    end
    scan(screen)
    local pals = {}
    local x, _, z = ThePlayer.Transform:GetWorldPosition()
    for _, pet in ipairs(TheSim:FindEntities(x, 0, z, 45, { "pal_companion" })) do
        local px, py, pz = pet.Transform:GetWorldPosition()
        local sx, sy = TheSim:GetScreenPos(px, py + pet.pal_species.mark_height, pz)
        pals[#pals + 1] = { species = pet.pal_species.id, x = sx, y = sy, level = pet._pal_level:value(),
            shiny = pet._pal_shiny:value(), mark = pet._pc_mark ~= nil, gear = pet._pal_gear:value() }
    end
    local visible, shiny, equipped, outside, bubbles = 0, 0, 0, {}, 0
    for _, pet in pairs(Ents) do
        if pet._pc_mark and pet._pc_mark.bubble:IsVisible() then bubbles = bubbles + 1 end
    end
    for _, pal in ipairs(pals) do
        if pal.x > 90 and pal.x < 1190 and pal.y > 80 and pal.y < 720 then visible = visible + 1
        else outside[#outside + 1] = pal.species .. ":" .. math.floor(pal.x) .. "," .. math.floor(pal.y) end
        if pal.shiny then shiny = shiny + 1 end
        if pal.gear ~= "" then equipped = equipped + 1 end
    end
    local controls = ThePlayer.HUD.controls
    local lines, kinds = controls.pc_district_lines, {}
    for _, link in ipairs(lines.supplied or {}) do kinds[link.kind] = (kinds[link.kind] or 0) + 1 end
    -- Keep console output short: the engine's bitmap font has a fixed text buffer.
    print("SHOT_AUDIT " .. json.encode({ name = name, screen = screen.name, page = screen.page,
        widgets = widgets, buttons = buttons, pet_count = #pals, visible_pets = visible,
        shiny_pets = shiny, equipped_pets = equipped, label_count = #labels, outside = outside,
        district_links = kinds, line_dots = #lines.pool, event_entries = #controls.pc_eventlog.entries,
        crafting = controls.craftingmenu:IsCraftingOpen(), wheel = controls.pc_combat_wheel and controls.pc_combat_wheel.opened or false,
        capture_hint = controls.pc_capture_hint:IsVisible(), radial = names.CompanionFourQuadrants == true,
        native_buttons = names.NativeWarehouseTools == true,
        bubbles = bubbles,
        day = TheWorld.state.cycles, season = TheWorld.state.season, distance = TheCamera:GetDistance() }))
end
print("SHOT_CLIENT_READY")
