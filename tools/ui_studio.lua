-- Loaded only inside the disposable DST client. The Python driver supplies
-- factories for the local UI source files, with a private require cache.
return function(factories)
    local q = assert(PCShotsClient)
    local cache = {
        ["palcraft/network"] = {
            Subscribe=function() end, Unsubscribe=function() end,
            Request=function() return false end, Track=function() end,
        },
    }
    local function ui(name)
        if not factories[name] then return require(name) end
        if not cache[name] then cache[name] = assert(factories[name](ui)) end
        return cache[name]
    end
    local Management = ui("screens/palmanagementscreen")
    local Archive = ui("screens/pcarchivescreen")
    local function copy(t)
        local result = {}
        for key, value in pairs(t) do result[key] = value end
        return result
    end
    local function show(id, page, species, level)
        if id == "garden" then
            q.Close()
            local data = assert(q.gardenData, "Missing native garden snapshot")
            local screen = ui("screens/pcgarden")(data, function() end)
            TheFrontEnd:PushScreen(screen)
            local plan = data.garden.bed
            if plan then
                screen.blooms[plan.flower].pc_action()
                screen.shapes[plan.kind].pc_action()
                if plan.mix then
                    for _ = 1, #screen.ids do
                        if screen.draft.mix == plan.mix then break end
                        screen.mix.pc_action()
                    end
                end
            end
            screen.studio_id = id
            return
        end
        local data = copy((id=="growth" or id=="branches") and assert(q.savedGrowth, "Missing pre-evolution snapshot")
            or id=="upgrade" and q.savedUpgrade
            or (id=="young" or id=="skills" or id=="mentor" or id=="gear_store")
                and assert(q.studyCamp, "Missing real comparison pair")
            or (id=="defense_active" or id=="battle_stock") and assert(q.guardCamp, "Missing native alarm snapshot")
            or page=="facilities" and q.savedNest or q.savedCamp)
        data.message = nil
        if id == "empty" then data.warehouses = {} end
        if id == "pair" then
            data.nursery = copy(data.nursery)
            assert(#(data.nursery.parents or {}) >= 2, "Need both nursery parents")
            data.nursery.ready = true
            data.nursery.locked, data.nursery.preview, data.nursery.reason = false, nil, nil
        end
        local selected
        if species then
            data.pals = copy(data.pals)
            for i, pal in ipairs(data.pals) do
                if pal.species_id == species and (not level or pal.level == level) and (id~="mentor" or pal.level>1) then
                    selected = copy(pal)
                    data.pals[i] = selected
                    if id == "gear" then selected.gear, selected.gear_choices = nil, {} end
                    break
                end
            end
            assert(selected, "Missing preview species: "..species)
        end
        if id=="warehouse2" then assert(#(data.warehouses or {})>4, "Need five warehouses") end
        q.Close()
        local screen = page == "archive" and Archive(q.savedArchive) or Management(data, page)
        -- Let the driver's finally block pop this screen even if a later action fails.
        TheFrontEnd:PushScreen(screen)
        if screen.refresh_task then screen.refresh_task:Cancel() screen.refresh_task = nil end
        if id=="roles" or id=="areas" then
            screen.work_plan = {id=selected.id,step=id=="roles" and 2 or 3,role="chop"}
            screen:Render()
        elseif id=="limits" then
            screen:Navigate("box_detail")
        elseif selected then
            screen.selected_pal = selected.id
            screen:Render()
            local card = assert(screen.controls.profile)
            if id == "growth" or id == "evolved" or id == "mentor" then
                card.tab = id == "mentor" and 3 or 2
                card:Render()
            elseif id == "branches" then
                card.tab = 2
                card:OpenDrawer("evolution")
            elseif id == "gear" or id == "gear_store" then
                if id == "gear_store" then
                    assert(selected.gear_choices[1] and selected.gear_choices[1].box_id, "Missing warehouse gear")
                end
                card:OpenDrawer("gear")
            elseif id == "skills" or id == "medals" or id == "talent" then
                card:OpenDrawer(id,1)
            end
        elseif id == "vein" then
            screen.facility_tab = "vein"
            screen:Render()
        elseif id == "warehouse2" then
            assert(screen.controls.bbox_pageNext, "Need five warehouses").onclick()
        end
        screen.studio_id = id
    end
    local function verify(id)
        local s = TheFrontEnd:GetActiveScreen()
        assert(s.studio_id == id, "Unexpected screen: "..tostring(s.name))
        if s.page == "pals" then
            local card = assert(s.controls.profile, "Missing C01 profile")
            assert(cache["palcraft/ui_motion"] and cache["widgets/pc_live_pet"]
                and card.Render == cache["widgets/pccompanionprofile"].Render, "Stale C01 UI modules")
            if id == "branches" then
                assert(card.drawer == "evolution" and card.pal.stage == "morphed", "Missing pre-evolution choices")
            end
            if id == "profile" or id == "young" or id == "growth" or id == "evolved" or id == "skills" then
                local face = assert(card.live_preview, "Missing C01 preview")
                assert(face.SetSpecies == cache["widgets/pc_live_pet"].SetSpecies and face.live and face.anim
                    and face.species == card.pal.species_id and face.anim:GetCurrentAnimationLength() > 0,
                    "C01 preview is stale or using the static fallback")
            end
        end
        local w,h = TheSim:GetScreenSize()
        assert(w == 1280 and h == 800, "Unexpected viewport")
    end
    return {show=show, verify=verify}
end
