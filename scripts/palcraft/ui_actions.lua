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
    local field = request.base_id == "field-" .. player.userid
    if not request.base_id then local inst = access.BaseFor(player, player.userid) base = inst and inst.components.pal_base_terminal end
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
        elseif action == "pack_training" then
            return result(require("palcraft/pack_training").Apply(pet,player,args.actor))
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
            if request.base_id ~= base.id then return nil, "营地已变化，请重新打开派工" end
            local text, receipt = require("palcraft/work_plan").FromScreen(base, player, pet, args)
            if not receipt or receipt.step then return nil, text end
            return { snapshot = management.BuildCampSnapshot(base, player), message = text }
        elseif action == "work_repeat" and base then
            local text = require("palcraft/work_plan").Continue(base, player, pet)
            return { snapshot = management.BuildCampSnapshot(base, player), message = text }
        elseif action == "mentor_authorize" then
            return result(world.RegisterMentor(player.userid, pet, args.shared))
        end
    end
    if action == "refresh" and field and pet then return result(true) end
    if not base or not logistics.CanManage(base, player) then return nil, "NO_CAMP_PERMISSION" end
    if action == "work_preview" then
        if request.base_id ~= base.id or not pet or pet.components.pal_worker.base ~= base.inst then
            return nil, "请先将伙伴派到本营地"
        end
        local w = pet.components.pal_worker
        local trace = w.last_bids
        local report = {rows={},status=w.status_text}
        if trace and trace.base == base.id then
            report.round, report.direct = trace.round, trace.direct
            for i, row in ipairs(trace.rows) do
                report.rows[i] = {kind=row.kind, prefab=row.prefab, tier=row.tier,
                    score=row.score, eta=row.eta, chosen=trace.winner==row.guid}
            end
        end
        return {planning=report, message="上次派工记录，不重新寻路或预约"}
    elseif action == "work_preference" then
        if request.base_id ~= base.id or not pet then return nil, "NO_CAMP_PERMISSION" end
        local ok, message = require("palcraft/work_preferences").Set(base, player, pet, args.role, args.previous, args.mode)
        if not ok then return nil, message end
        return {snapshot=management.BuildCampSnapshot(base, player), message=message}
    elseif action == "production_preview" or action == "replenishment" then
        if request.base_id ~= base.id then return nil, "NO_CAMP_PERMISSION" end
        local orders = require("palcraft/production_ledger")
        local message = "已按营地当前目标核算"
        if action == "replenishment" then
            local ok, why = orders.Set(base,player,args.item,args.target,args.revision,args.order_id)
            if not ok then return nil, why end
            message = why
        end
        local report = require("palcraft/production_plan").Snapshot(base)
        report.ledger = orders.Snapshot(base,player)
        return {planning=report,message=message}
    elseif action == "expedition_preview" or action == "expedition_transfer"
        or action == "wall_preview" or action == "wall_repair" then
        if request.base_id ~= base.id then return nil, "NO_CAMP_PERMISSION" end
        local box = logistics.Find(base, args.box_id)
        if not box or box.GUID ~= args.box_guid or access.Owner(box) ~= player.userid
            or not logistics.AllowsWithdrawal(base, box) then return nil, "WAREHOUSE_PERMISSION" end
        if action == "wall_preview" then
            return {planning=require("palcraft/wall_repair").Snapshot(base,player,box),message="修缮预览，不扣材料"}
        elseif action == "wall_repair" then
            local ok, message = require("palcraft/wall_repair").Apply(base,player,box,args.token)
            if not ok then return nil, message end
            return {snapshot=management.BuildCampSnapshot(base,player),message=message}
        end
        local expedition = require("palcraft/expedition")
        if action == "expedition_transfer" then
            local ok, message = expedition.Apply(base, player, box, args.kind, args.trips, args.direction, args.token)
            if not ok then return nil, message end
            return {snapshot=management.BuildCampSnapshot(base, player), message=message}
        end
        local quote = expedition.Snapshot(base, player, box, args.kind, args.trips)
        quote.box_id, quote.box_guid = args.box_id, box.GUID
        local targets = {}
        for _, row in ipairs(quote.items) do targets[row.prefab] = math.max(0, row.target - row.carried) end
        if next(targets) then quote.restock = require("palcraft/production_plan").Snapshot(base, targets) end
        return {planning=quote, message="本仓试算，不占用库存"}
    elseif action=="guard_duty" or action=="supply_policy" then
        if request.base_id~=base.id then return nil,"NO_CAMP_PERMISSION" end
        if action=="guard_duty" then
            local post=args.post and Ents[args.post] or nil
            if args.post and not post then return nil,"INVALID_POST" end
            return result(require("palcraft/defense").Assign(base,player,pet,args.enabled,post))
        end
        local box=logistics.Find(base,args.box_id)
        if not box or box.GUID ~= args.box_guid or not logistics.AllowsWithdrawal(base, box)
            or access.Owner(box) ~= player.userid then return nil, "WAREHOUSE_PERMISSION" end
        local supply = require("palcraft/battle_supply")
        local rule = supply.Snapshot(base, box)[args.purpose]
        if rule and rule.mode == args.mode and rule.limit == args.limit then return nil, "战备授权已生效，无需重复设置。" end
        return result(supply.Configure(base,player,box,args.purpose,args.mode,args.limit))
    elseif action == "refresh" then
        if request.base_id ~= base.id then return nil, "NO_CAMP_PERMISSION" end
        return result(true)
    elseif action == "terminal_upgrade" then return result(base:Upgrade(player,args.route,args.level))
    elseif action == "warehouse_authorize" or action == "warehouse_rename" then
        local box = Ents[args.box_guid]
        local storage = near(player, box) and box.components.pal_storage_owner
        if request.base_id ~= base.id or not storage or storage.owner ~= player.userid
            or args.box_id and args.box_id ~= storage.id or logistics.Find(base, storage.id) ~= box then
            return nil, "WAREHOUSE_PERMISSION"
        end
        if action == "warehouse_authorize" then
            if storage.auto == args.enabled then return nil, "仓库授权已变化，请刷新后核对。" end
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
        if request.base_id ~= base.id or not storage or storage.owner ~= player.userid then return nil, "WAREHOUSE_PERMISSION" end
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
        if request.base_id ~= base.id or not request.facility_id then return nil, "NURSERY" end
        local x, y, z = player.Transform:GetWorldPosition()
        for _, entity in ipairs(TheSim:FindEntities(x, y, z, 6, nil, { "INLIMBO" })) do
            local nest = entity.components.pal_nursery
            if nest and nest.id == request.facility_id and access.BaseFor(entity, nest.owner) == base.inst then
                local ok, why = nest:Confirm(player, base.id, args)
                if not ok then return nil, why end
                return { snapshot = management.BuildCampSnapshot(base, player), message = why or "已开孵，双亲与幼崽已锁定。" }
            end
        end
        return nil, "请靠近本营地的原孵化巢。"
    elseif action == "vein_maintain" then
        local vein = Ents[tonumber(args.vein_id)]
        if not near(player, vein) or vein.owner ~= player.userid or not vein.Maintain then return nil, "VEIN" end
        local item
        for _, candidate in pairs(player.components.inventory.itemslots) do if candidate.prefab == "pc_ley_essence" then item = candidate break end end
        return result(vein:Maintain(item, player))
    elseif action == "revive" then
        local entry = TheWorld.components.pal_society.revivals[request.pal_id]
        if request.base_id ~= base.id or not entry or entry.record.owner ~= player.userid then return nil, "REVIVAL" end
        local state = not entry.deadline and "lost" or entry.deadline <= GetTime() and "ready" or "healing"
        if state ~= args.state or state == "healing" then return nil, "复活状态已变化，请刷新后核对。" end
        local text = require("palcraft/revival").Handle(base, player, state == "ready" and "revive_claim" or "revive_start", request.pal_id)
        return { snapshot = management.BuildCampSnapshot(base, player), message = text }
    end
    return nil, "ACTION_UNAVAILABLE"
end
return M
