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
function Q.Camera(distance, x, z)
    assert(distance == nil or distance >= 14 and distance <= 24, "QA camera must stay below fog layer")
    TheCamera.paused = false
    if x then TheCamera:SetTarget(nil) else TheCamera:SetTarget(ThePlayer) end
    TheCamera:SetDistance(distance or 18)
    TheCamera:SetPitchRange(32, 32)
    TheCamera:SetFOV(40)
    TheCamera:SetHeadingTarget(90)
    TheCamera:SetOffset(Vector3(x or 0, 1.5, z or -3))
    TheCamera:Snap()
    TheCamera.paused = true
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
    Q.Camera(24, position.x, position.z)
end
function Q.Page(page)
    local screen = TheFrontEnd:GetActiveScreen()
    if screen.name == "ConsoleScreen" then screen = TheFrontEnd.screenstack[#TheFrontEnd.screenstack - 1] end
    assert(screen.name == "PalCraftManagement", screen.name)
    screen:Navigate(page)
end
function Q.ProfileDesk(species, tab, drawer, slot)
    local s = TheFrontEnd:GetActiveScreen()
    for _,p in ipairs(s.snapshot.pals) do
        if p.species_id == species then
            if type(slot) == "string" then
                local requested = slot
                slot = nil
                for i,move in ipairs(p.skills) do if move == requested then slot = i break end end
                assert(slot, "No equipped "..requested.." for the profile reel")
            end
            s.selected_pal = p.id
            s:Navigate("pals")
            local profile = s.controls.profile
            profile.drawer, profile.tab = nil, tab
            profile:Render()
            if drawer then profile:OpenDrawer(drawer, slot) end
            return
        end
    end
    error("Missing subject for the profile reel: "..species)
end
function Q.PressProfile(label)
    local profile = TheFrontEnd:GetActiveScreen().controls.profile
    for _, button in ipairs(profile.focus_buttons) do
        if button.pc_caption == label and button.pc_enabled and button.pc_action then
            button:pc_action()
            return
        end
    end
    error("No active profile button: "..label)
end
function Q.GardenBook()
    local s = TheFrontEnd:GetActiveScreen()
    local menu = assert(s.menu, s.name)
    Q.gardenData = menu.data
    menu.buttons[1].pc_action()
    for _,button in pairs(menu.drawer.children) do
        if button.pc_caption == "花谱 · 种花与维护" then button.pc_action() break end
    end
    local book = TheFrontEnd:GetActiveScreen()
    assert(book.name == "PalCraftGarden" and book.data.garden.bed, book.name)
    local plan = book.data.garden.bed
    book.blooms[plan.flower].pc_action()
    book.shapes[plan.kind].pc_action()
    for _ = 1, #book.ids do
        if book.draft.mix == plan.mix then break end
        book.mix.pc_action()
    end
    assert(book.draft.mix == plan.mix)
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
        local scale = pet._pal_visual_scale:value() / 100
        pals[#pals + 1] = { species = pet.pal_species.id, x = sx, y = sy, level = pet._pal_level:value(),
            shiny = pet._pal_shiny:value(), mark = pet._pc_mark ~= nil, gear = pet._pal_gear:value(),
            stage = pet._pal_stage:value(), scale = scale, everstone = pet._pal_everstone:value(),
            gear_attached = pet._pc_effect_gear ~= nil,
            animation_length = pet.AnimState:GetCurrentAnimationLength() }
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
    for _, pal in ipairs(pals) do
        print("SHOT_PET_AUDIT " .. json.encode({ name = name, pet = pal }))
    end
    local bag_open = false
    for inst,w in pairs(controls.containers) do
        if inst.prefab == "pc_sphere_bag" and w:IsVisible() then bag_open = true end
    end
    local detail = controls.craftingmenu.craftingmenu.details_root.data
    if name:match("^26_") then
        local equipped
        for _, pal in ipairs(pals) do
            if pal.gear == "pc_queen_crown" then equipped = pal end
        end
        assert(equipped and equipped.gear_attached and equipped.x > 0 and equipped.x < 1280)
    end
    local nursery = screen.snapshot and screen.snapshot.nursery
    local bed = screen.name == "PalCraftGarden" and screen.data.garden
    local watch = screen.snapshot and screen.snapshot.defense
    -- Keep console output short: the engine's bitmap font has a fixed text buffer.
    print("SHOT_AUDIT " .. json.encode({ name = name, screen = screen.name, page = screen.page,
        widgets = widgets, buttons = buttons, pet_count = #pals, visible_pets = visible,
        shiny_pets = shiny, equipped_pets = equipped, label_count = #labels, outside = outside,
        district_links = kinds, line_dots = #lines.pool, event_entries = #controls.pc_eventlog.entries,
        crafting = controls.craftingmenu:IsCraftingOpen(), wheel = controls.pc_combat_wheel and controls.pc_combat_wheel.opened or false,
        capture_hint = controls.pc_capture_hint:IsVisible(), radial = names.CompanionFourQuadrants == true,
        bag_open = bag_open, recipe = detail and detail.recipe and detail.recipe.name,
        garden = bed and { planted = bed.planted, total = bed.count, remaining = bed.remaining, kind = screen.draft.kind },
        watch = watch and { active = watch.active, engaged = watch.engaged, assigned = watch.assigned },
        native_buttons = names.NativeWarehouseTools == true,
        bubbles = bubbles,
        day = TheWorld.state.cycles, season = TheWorld.state.season, distance = TheCamera:GetDistance(),
        pitch = TheCamera.pitch, phase = TheWorld.state.phase, rain = TheWorld.state.israining,
        snow = TheWorld.state.issnowing,
        profile = screen.controls and screen.controls.profile and { level = screen.controls.profile.pal.level,
            can_evolve = screen.controls.profile.pal.can_evolve, tab = screen.controls.profile.tab,
            drawer = screen.controls.profile.drawer },
        nursery = nursery and { locked = nursery.locked, progress = nursery.progress, preview = nursery.preview },
        vein = screen.snapshot and screen.snapshot.vein }))
end
print("SHOT_CLIENT_READY")
