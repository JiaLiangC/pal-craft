local M = {}
local registry = require("palcraft/registry")
local access = require("palcraft/access")
local logistics = require("palcraft/logistics")
local world = require("palcraft/pal_world_loop")
local function held(player, guid)
    local item = guid and Ents[guid]
    return item and item:IsValid() and item.components.inventoryitem
        and item.components.inventoryitem:GetGrandOwner() == player and item or nil
end
local function near(player, inst, range)
    return inst and inst:IsValid() and player:GetDistanceSqToInst(inst) <= (range or 6) ^ 2
end
function M.Handle(player, action, request)
    local args, management = request.args, require("palcraft/management")
    if action == "combat_order" or action == "combat_strategy" then
        local target = args.target_guid and Ents[args.target_guid] or args.x and { x = args.x, z = args.z }
        local ok, why
        if action == "combat_strategy" then
            ok, why = require("palcraft/pal_combat").ApplyOrder(player.userid, "cautious", args.strategy == "cautious")
        else
            ok, why = require("palcraft/field_order").Apply(player, args.order, target)
        end
        return ok and { message = "队伍指令已更新" } or nil, not ok and why or nil
    end
    local pet = request.pal_id and registry.Pal(request.pal_id)
    local base = request.base_id and management.Authorize(player, request.base_id)
    if not base then local inst = access.BaseFor(player, player.userid) base = inst and inst.components.pal_base_terminal end
    if action == "mentor_share" then
        local pupil = registry.Pal(args.pupil_id)
        if not pet or not pupil or pupil.components.pal_companion.owner ~= player.userid
            or not base or not logistics.CanManage(base, player) or pet.components.pal_worker.base ~= base.inst
            or pupil.components.pal_worker.base ~= base.inst then return nil, "PUPIL_OWNER_OR_CAMP_REQUIRED" end
        if pet.components.pal_companion.owner == player.userid then
            local ok, why = world.RegisterMentor(player.userid, pet, args.shared)
            if not ok then return nil, why end
        else
            local mentor = TheWorld.components.pal_society.mentors[request.pal_id]
            if not mentor or not mentor.shared or mentor.paused then return nil, "MENTOR_NOT_SHARED" end
        end
        local ok, why = world.MentorTeach(pet, pupil, args.skill_id)
        if not ok then return nil, why end
        return { snapshot = management.BuildCampSnapshot(base, player), message = "安全示范已记录" }
    end
    if not pet and action == "open_profile" then
        local sphere = require("palcraft/sphere_bag").Find(player, function(item)
            local data = item.components.pal_capture.record
            return data and data.owner == player.userid and data.id == request.pal_id
        end)
        if sphere then return { open = "profile", snapshot = { version = 4, id = "field-" .. player.userid,
            level = 1, stations = {}, pals = { require("palcraft/snapshot").Pal(sphere.components.pal_capture.record) } } } end
    end
    if pet and (pet.components.pal_companion.owner ~= player.userid
        or not near(player, pet, 8) and not (base and logistics.CanManage(base, player)
            and pet:GetDistanceSqToInst(base.inst) <= base.radius ^ 2)) then return nil, "NOT_OWNER_OR_RANGE" end
    local function result(ok, why)
        if not ok then return nil, why or "INVALID" end
        if base then return { snapshot = management.BuildCampSnapshot(base, player), message = "已更新" } end
        if pet then return { snapshot = { version = 4, id = "field-" .. player.userid, level = 1, stations = {},
            pals = { require("palcraft/snapshot").Pal(pet.components.pal_companion:GetRecord(), pet, player) } } } end
        return { message = "已更新" }
    end
    if action == "open_profile" or action == "open_management" then
        if pet then management.OpenProfile(player, pet, action == "open_management") return { message = "已打开伙伴档案" } end
        if not base then return nil, "NO_BASE" end
        return { snapshot = management.BuildCampSnapshot(base, player), open = "management" }
    elseif action == "capture_preview" then
        local target = Ents[args.target_guid]
        local definition = near(player, target, 30) and require("palcraft/species").FromWild(target.prefab, target)
        if not definition then return nil, "TARGET" end
        world.MarkSpeciesSeen(player.userid, definition.id)
        local rates = {}
        for prefab, art in pairs(require("palcraft/strings").SphereArt) do
            local capture = require("components/pal_capture")({ prefab = prefab })
            if capture:CanCaptureKind(definition, player) then
                rates[art] = require("palcraft/record").Chance(target.components.health:GetPercent(),
                    require("palcraft/rules").StatusMultiplier(target), require("palcraft/tuning").CAPTURE_BASE * capture:CaptureMultiplier(target, definition), require("palcraft/tuning").CAPTURE_CAP)
            end
        end
        return { capture_preview = { target_guid = target.GUID, species_id = definition.id, name = definition.name, rates = rates,
            shiny = target._pal_wild_roll and target._pal_wild_roll.shiny or false } }
    end
    if pet then
        local terminal = base and request.base_id == base.id and base or nil
        if (action == "skill_preset" or action == "skill_replace" or action == "gear_equip" or action == "gear_unequip")
            and not pet.components.pal_bond:CanManage(player, terminal) then return nil, "NOT_OWNER_OR_RANGE" end
        if action == "skill_preset" then
            return result(require("palcraft/pal_skills").SetPreset(pet, args.preset))
        elseif action == "skill_replace" then
            local skills = require("palcraft/pal_skills")
            local g = pet.components.pal_genetics
            if skills.IsDefending(pet) or args.preset and args.preset ~= skills.ActivePreset(pet) then return nil, "BUSY" end
            if type(args.slot) ~= "number" or args.slot % 1 ~= 0 or args.slot < 1 or args.slot > skills.SlotCount(pet)
                or args.slot > #g.skills + 1 or not skills.Compatible(pet, args.skill_id) then return nil, "SKILL_SLOT_OR_ROLE" end
            for slot, id in ipairs(g.skills) do if slot ~= args.slot and id == args.skill_id then return nil, "DUPLICATE" end end
            if args.book_guid then
                if skills.Knows(pet, args.skill_id) then return nil, "KNOWN" end
                local item = held(player, args.book_guid)
                local book = skills.ItemBook(item)
                if not book or book.skill ~= args.skill_id then return nil, "BOOK" end
                return result(pet.components.pal_bond:Study(player, item, terminal, args.slot, args.preset))
            end
            return result(skills.EquipSkill(pet, args.slot, args.skill_id))
        elseif action == "gear_equip" then
            if args.box_id and not terminal then return nil, "WAREHOUSE_CHANGED" end
            local item = Ents[args.item_guid]
            if not item or item.prefab ~= args.gear_id then return nil, "ITEM" end
            return result(pet.components.pal_bond:Equip(player, args.gear_id, item, terminal, args.box_id))
        elseif action == "gear_unequip" then return result(pet.components.pal_bond:Unequip(player, nil, terminal))
        elseif action == "everstone" then return result(require("palcraft/pal_growth").SetEverstone(pet, args.enabled))
        elseif action == "evolve" or action == "ascend" then
            local growth = require("palcraft/pal_growth")
            local item = held(player, args.catalyst_guid)
            if args.catalyst_guid and not item then return nil, "ITEM" end
            local ctx = growth.Context(pet, item)
            ctx.inventory = player.components.inventory
            if action == "evolve" then return result(growth.Evolve(pet, args.branch, ctx)) end
            pet.pal_evolution_context = ctx
            local ok, why = growth.Ascend(pet, args.faction)
            pet.pal_evolution_context = nil
            return result(ok, why)
        elseif action == "work_plan" and base then
            local area = args.area_id ~= base.id and registry.Station(args.area_id) or nil
            if args.area_id ~= base.id and not logistics.ManagedArea(base, area) then return nil, "AREA" end
            if args.transport == "relay" then
                local carrier = registry.Pal(args.carrier_id)
                local zone = area and area.components.pal_workplace
                local source
                for _, box in ipairs(zone and logistics.FieldStorage(base, area) or {}) do if logistics.ID(box) == args.box_id then source = box end end
                if not source or not carrier or carrier == pet or carrier.pal_species.id ~= "beefalo" or not pet.components.pal_worker:CanTakeOrder()
                    or args.role ~= "auto" and pet.components.pal_worker:Level(args.role) <= 0
                    or carrier.components.pal_companion.owner ~= player.userid or not carrier.components.pal_worker:CanTakeOrder() then return nil, "RELAY_CREW_OR_BOX" end
                local ready, why = carrier.components.pal_worker:SetFollowOnly(false, base.inst)
                if not ready then return nil, why end
                carrier.components.pal_career:SetDuty("haul", "only")
                zone:Assign(carrier, false)
                zone.source = args.box_id
            elseif area then area.components.pal_workplace.source = nil
            end
            local text = require("palcraft/work_plan").Apply(base, player, pet,
                { role = args.role, area = area and args.area_id or "", destination = args.transport == "self" and args.box_id or nil })
            return { snapshot = management.BuildCampSnapshot(base, player), message = text }
        elseif action == "work_repeat" and base then
            local text = require("palcraft/work_plan").Continue(base, player, pet)
            return { snapshot = management.BuildCampSnapshot(base, player), message = text }
        elseif action == "mentor_authorize" then
            return result(world.RegisterMentor(player.userid, pet, args.shared))
        end
    end
    if not base or not logistics.CanManage(base, player) then return nil, "NO_CAMP_PERMISSION" end
    if action=="guard_duty" or action=="supply_policy" then
        if request.base_id~=base.id then return nil,"NO_CAMP_PERMISSION" end
        if action=="guard_duty" then
            local post=args.post and Ents[args.post] or nil
            if args.post and not post then return nil,"INVALID_POST" end
            return result(require("palcraft/defense").Assign(base,player,pet,args.enabled,post))
        end
        local box=logistics.Find(base,args.box_id)
        return result(require("palcraft/battle_supply").Configure(base,player,box,args.purpose,args.mode,args.limit))
    elseif action == "refresh" then return result(true)
    elseif action == "terminal_upgrade" then return result(base:Upgrade(player,args.route,args.level))
    elseif action == "warehouse_authorize" or action == "warehouse_rename" then
        local box = Ents[args.box_guid]
        local storage = near(player, box) and box.components.pal_storage_owner
        if not storage or storage.owner ~= player.userid or not logistics.IsWarehouse(box)
            or box:GetDistanceSqToInst(base.inst) > base.radius ^ 2 then return nil, "WAREHOUSE_PERMISSION" end
        if action == "warehouse_authorize" then
            storage.auto = args.enabled
            if not storage.auto then require("palcraft/battle_supply").Revoke(storage) end
        else
            local name = require("palcraft/place_names").Clean(args.name)
            if not name then return nil, "NAME" end
            storage.box_name = name require("palcraft/place_names").Sync(storage)
        end
        if box.SyncPalWarehouse then box:SyncPalWarehouse() end
        return result(true)
    elseif action == "warehouse_limits" or action == "warehouse_samples" then
        local box = logistics.Find(base, args.box_id)
        local storage = box and box.components.pal_storage_owner
        if not storage or storage.owner ~= player.userid then return nil, "WAREHOUSE_PERMISSION" end
        if action == "warehouse_limits" then storage.reserve, storage.limit = args.minimum, args.maximum
        else
            base.storage_samples = base.storage_samples or {}
            local samples = {} for _, id in ipairs(args.samples) do samples[id] = true end
            base.storage_samples[args.box_id] = samples
        end
        return result(true)
    elseif action == "stock_preset" then
        logistics.ApplySupply(base, args.preset, args.days)
        return result(true)
    elseif action == "tribute_pack" then
        for _, box in ipairs(logistics.Warehouses(base)) do
            local crate = world.PackTributeCrate(player, box, args.category)
            if crate then return result(true) end
        end
        return nil, "RESERVE_FLOOR_OR_WEEKLY_LIMIT"
    elseif action == "tribute_deliver" then
        local crate
        for _, entity in pairs(Ents) do if entity._pal_tribute and entity._pal_tribute.id == args.crate_id then crate = entity break end end
        local king
        for _, entity in pairs(Ents) do if entity.prefab == "pigking" then king = entity break end end
        return result(world.DispatchTribute(player, crate, registry.Pal(args.carrier_id), king))
    elseif action == "wanderer_adopt" then
        local s = TheWorld.components.pal_society
        local visitor, entity = s.strays[base.id], s.stray_entities[base.id]
        if not visitor or visitor.id ~= args.visitor_id or not near(player, entity) then return nil, "VISITOR" end
        local sphere = require("palcraft/sphere_bag").Find(player, function(item)
            local c = item.components.pal_capture return not c.record and not c.binding and not c._flight and not c._busy
        end)
        if not sphere then return nil, "EMPTY_SPHERE_REQUIRED" end
        if args.method == "meal" then
            if not visitor.wish_met then
                local meal = args.item_guid and held(player, args.item_guid) or not args.item_guid and world.FindMeal(player)
                if not world.IsMeal(player, meal) then return nil, "HOT_MEAL_REQUIRED" end
                local owner = meal.components.inventoryitem.owner
                local source = owner and (owner.components.container or owner.components.inventory)
                local piece = require("palcraft/items").TakeOne(meal)
                if not piece then return nil, "MEAL_CHANGED" end
                visitor.wish_met = true
                local ok, why = world.AdoptStray(entity, player, sphere)
                if ok then piece:Remove() return result(true) end
                visitor.wish_met = false
                if not source or not source:GiveItem(piece) then require("palcraft/items").Drop(piece, player) end
                return nil, why
            end
        else
            local greeted = false
            for pal in registry.Owned(player.userid) do if world.MeetStrayWish(entity, player, pal) then greeted = true break end end
            if not greeted then return nil, "SAME_SPECIES_VISIT_REQUIRED" end
        end
        return result(world.AdoptStray(entity, player, sphere))
    elseif action == "nursery_start" then
        local nursery
        for station in registry.Stations() do
            local n = station.components.pal_nursery
            if n and (not request.facility_id or n.id == request.facility_id) and access.BaseFor(station, player.userid) == base.inst then nursery = n break end
        end
        if not nursery then
            for _, entity in pairs(Ents) do
                local n = entity.components.pal_nursery
                if n and (not request.facility_id or n.id == request.facility_id) and near(player, entity) then nursery = n break end
            end
        end
        if not nursery then return nil, "NURSERY" end
        local a, b, _, advanced, rainbow = nursery:Parents()
        if not a or a.id ~= args.parent1 or b.id ~= args.parent2 or advanced ~= args.advanced or rainbow ~= args.rainbow then return nil, "PARENTS_OR_MATERIALS_CHANGED" end
        if args.shared ~= (a.owner ~= b.owner) then return nil, "PARENTS_OR_MATERIALS_CHANGED" end
        if player.userid ~= a.owner and player.userid ~= b.owner then return nil, "PARENT_OWNER_REQUIRED" end
        for slot, data in ipairs({ a, b }) do
            local selected = args["trait" .. slot]
            if selected then
                local owned = false for _, id in ipairs(data.abilities) do if id == selected then owned = true end end
                if not owned or data.owner ~= player.userid then return nil, "PARENT_OWNER_REQUIRED" end
            end
        end
        for slot, data in ipairs({ a, b }) do
            if data.owner == player.userid then
                if not nursery:AuthorizeParent(player, slot, a.owner) then return nil, "BUSY_OR_TOO_FAR" end
                local selected = args["trait" .. slot]
                if selected then nursery.selection[slot] = { id = data.id, ability = selected } end
            end
        end
        return result(nursery:Begin(player))
    elseif action == "vein_maintain" then
        local vein = Ents[tonumber(args.vein_id)]
        if not near(player, vein) or vein.owner ~= player.userid or not vein.Maintain then return nil, "VEIN" end
        local item
        for _, candidate in pairs(player.components.inventory.itemslots) do if candidate.prefab == "pc_ley_essence" then item = candidate break end end
        return result(vein:Maintain(item, player))
    elseif action == "revive" then
        local entry = TheWorld.components.pal_society.revivals[request.pal_id]
        if not entry then return nil, "REVIVAL" end
        local text = require("palcraft/revival").Handle(base, player, entry.deadline and "revive_claim" or "revive_start", request.pal_id)
        return { snapshot = management.BuildCampSnapshot(base, player), message = text }
    end
    return nil, "ACTION_UNAVAILABLE"
end
return M
