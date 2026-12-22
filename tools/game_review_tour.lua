-- Second reel only. Load after game_review_scenes.lua and game_review_motion.lua.
assert(TheWorld and TheWorld.ismastersim and TheNet:GetServerName() == "PalCraftScreenshotQA")
local q = assert(PCShots)
local species = require("palcraft/species")
local record = require("palcraft/record")
local growth = require("palcraft/pal_growth")
local skills = require("palcraft/pal_skills")
local animations = require("palcraft/animations")
local evolution = require("palcraft/evolution_scene")
local current

-- A cast always names a natural unlock on the indicated specimen. A job is
-- a profession, not a claim that a passive skill can be manually triggered.
local function cast(id, branch, level)
    local d = assert(skills.Skills[id])
    return { mode="cast", skill=id, name=d.name, clip=d.power and "cast" or "guard",
        prop=d.power and "punchingbag" or nil, branch=branch or 1, level=level or 12 }
end

local function work(role, clip, prop, title, branch, skill)
    return { mode="work", role=role, clip=clip, prop=prop, name=title,
        branch=branch or 1, level=12, skill=skill }
end

local features = {
    pigman = { work("chop","chop","evergreen","连斧破木",1,"timber_combo"), cast("horn_intercept",2) },
    beefalo = { work("haul","walk","treasurechest","大宗驮运",1,"bulk_haul"), cast("horn_intercept",2) },
    hound = { cast("pack_pounce"), cast("cold_breath",4) },
    firehound = { work("kindle","work","cookpot","灶火掌勺",1,"hearth_cook"), cast("flame_combo",2) },
    icehound = { work("cool","work","icebox","冷藏巡查"), cast("cold_breath",2) },
    frostfirehound = { work("kindle","work","cookpot","灶火掌勺",1,"hearth_cook"),
        work("cool","work","icebox","冰箱制冷") },
    bee = { work("apiary","work","beebox","蜂房照料",1,"honey_tend"), cast("honey_aid",2) },
    rabbit = { work("gather","pick","berrybush","浆果采集"), work("haul","work","treasurechest","轻装搬运") },
    grassgekko = { work("plant","dig","farm_soil","耕穴播种"), work("water","tend","farm_plant_carrot","作物浇水") },
    otter = { work("harvest","pick","farm_plant_carrot","稻田收割"), work("fish","fish","pond","池塘垂钓",2) },
    penguin = { work("cool","work","icebox","冰箱制冷"), work("cool","walk","icebox","保鲜鞍囊",1,"fresh_saddle") },
    rocky = { work("mine","mine","rock1","重锤碎石",1,"rock_smash"), cast("rock_shell",2) },
    rook = { work("chop","chop","evergreen","连斧破木",1,"timber_combo"), cast("horn_intercept",3) },
    spider_warrior = { cast("web_ambush",1,5), cast("shadow_fang",2) },
    tallbird = { work("harvest","pick","farm_plant_carrot","田间收割",2), cast("horn_intercept") },
    leif = { work("tend","tend","farm_plant_carrot","农田照料",1,"farm_care"),
        work("water","work","farm_plant_carrot","浇水护苗") },
    lavae = { work("smelt","work","pc_pal_furnace","熔炉看火"), cast("flame_combo",2) },
    bunnyman = { work("harvest","pick","farm_plant_carrot","作物收割"),
        work("tend","tend","farm_plant_carrot","农田照料",1,"farm_care") },
    mole = { work("mine","mine","rock1","重锤碎石",1,"rock_smash"), work("haul","work","treasurechest","矿石搬运") },
    crow = { work("gather","pick","carrot_planted","野外采集"), work("haul","work","treasurechest","急单飞运",1,"rush_delivery") },
    butterfly = { work("flower","dig","farm_soil","播撒花种",1,"flower_sow"),
        work("flower","tend","flower","花圃维护",1,"flower_maintain") },
    lightninggoat = { cast("thunder_interrupt",1,5), cast("horn_intercept") },
    catcoon = { work("gather","pick","berrybush","野果采集"), work("sort","work","treasurechest","样品整理",1,"sample_sort") },
    moonmoth = { work("tend","tend","farm_plant_carrot","月光园艺"), cast("lunar_shelter") },
    saladmander = { work("gather","pick","berrybush","温室采果"), cast("flame_combo") },
    shadow_monkey = { work("haul","haul","treasurechest","急单搬运",1,"rush_delivery"), cast("shadow_fang") },
    cave_bat = { cast("echo_strike"), cast("shadow_fang") },
}

local function later(t, delay, fn)
    local task = q.player:DoTaskInTime(delay, function()
        if current ~= t or q.evidence.tour ~= t.proof then return end
        local ok, why = pcall(fn)
        if not ok then
            t.proof.errors[#t.proof.errors+1] = tostring(why)
            print("SHOT_TOUR_ERROR", t.proof.count, tostring(why))
        end
    end)
    q.tasks[#q.tasks+1] = task
end

local function idle(pet)
    pet.components.locomotor:Stop()
    pet.sg:GoToState("idle")
    pet.Transform:SetRotation(0)
    pet.components.talker:ShutUp()
end

local function apply(lane, data)
    local pet = lane.pet
    assert(pet.components.pal_companion:ApplyRecord(data), "invalid specimen for "..lane.id)
    assert(pet.components.pal_worker:SetStandby(true))
    idle(pet)
end

local function stage(lane, expected)
    local pet, proof = lane.pet, lane.proof
    local g = growth.State(pet)
    local look = assert(pet._pc_appearance, lane.id..": no appearance")
    assert(g.stage == expected and look.stage == expected and look.form == g.form, lane.id..": stale stage")
    proof.stages[expected] = g.level
    return pet._pc_native_skin or pet.AnimState:GetBuild()
end

local function branch(lane, index)
    local form = lane.def.forms[index]
    assert(growth.State(lane.pet).form == form.id, lane.id..": wrong branch")
    local skin = stage(lane, "evolved")
    lane.proof.branches[#lane.proof.branches+1] = form.id
    lane.proof.skins[#lane.proof.skins+1] = skin
end

local function walk(t, lane, distance, run)
    local point = Vector3(q.x + lane.x + distance/t.zoom, 0, q.z)
    lane.pet.components.locomotor:GoToPoint(point, nil, run == true)
end

local function grow(t, lane, phase)
    local pet, companion = lane.pet, lane.pet.components.pal_companion
    if phase == "cub" then
        stage(lane, "cub")
        later(t, .45, function() walk(t,lane,-.85) end)
        later(t, 1.6, function() walk(t,lane,0) end)
    elseif phase == "stage1" then
        apply(lane, lane.initial)
        stage(lane, "stage1")
        later(t, .25, function() walk(t,lane,-1.12) end)
        later(t, 1.52, function()
            local x = pet.Transform:GetWorldPosition()
            lane.proof.stride = math.abs(x-q.x-lane.x)
            walk(t,lane,.86,true)
        end)
        later(t, 2.62, function() walk(t,lane,0) end)
    elseif phase == "morphed" then
        -- Seed the final point of the level in the disposable record.
        -- AddXp, not the director, unlocks the second natural move.
        local d = assert(companion:GetRecord())
        d.level, d.xp = 4, growth.XpThresholds[5]-1
        apply(lane,d)
        assert(growth.AddXp(pet,1,"contribution") == 1)
        stage(lane, "morphed")
        later(t, .60, function() walk(t,lane,.9) end)
        later(t, 1.95, function() walk(t,lane,0) end)
    else
        local d = assert(companion:GetRecord())
        d.level, d.xp = 12, growth.XpThresholds[12]
        apply(lane,d)
        local first = lane.order[1]
        local form, inv = lane.def.forms[first], pet.components.inventory
        -- The goat starts with its non-storm branch. Never supply a fictitious
        -- weather flag, boss kill or a callback that waives a material cost.
        for prefab, n in pairs(form.materials or {}) do
            for _ = 1, n do assert(inv:GiveItem(q.Spawn(prefab,lane.x,0))) end
        end
        lane.evolution_start = GetTime()
        assert(growth.Evolve(pet,form.id,{ inventory = inv }))
        assert(pet._pal_evolving and pet._pc_evolution and not pet._pc_evolution.revealed,
            lane.id..": missing evolution scene")
        later(t, evolution.evolve.duration+.18, function()
            assert(lane.proof.reveal == form.id and lane.proof.finished == form.id
                and lane.proof.finish_time > lane.proof.reveal_time, lane.id..": interrupted evolution")
            branch(lane, first)
        end)
    end
end

local function specimen(t, lane, kind, number)
    if kind == "branch" then
        local at = lane.order[number]
        if at then
            apply(lane,q.Data(lane.id,12,false,nil,{branch=at}))
            branch(lane,at)
        end
    elseif kind == "variant" then
        apply(lane,q.Data(lane.id,12,true,nil,{branch=lane.order[1]}))
        local skin = stage(lane,"evolved")
        assert(lane.pet._pc_appearance.shiny and lane.pet._pal_shiny:value())
        lane.proof.variant, lane.proof.variant_skin = true, skin
    elseif kind == "rift" and lane.faction then
        local data = q.Data(lane.id,12,false,nil,{branch=lane.rift or lane.order[1]})
        -- The rift branch and native rift species are independent specimens,
        -- not an account progression grant or a second evolution of this pet.
        if data.rift_affinity then evolution.Prepare(lane.pet) end
        apply(lane,data)
        if data.rift_affinity then
            local g = growth.State(lane.pet)
            evolution.Play(lane.pet,g,g.form)
        end
        later(t, evolution.rift.duration+.12, function()
            stage(lane,"evolved")
            assert(lane.pet._pc_appearance.faction == lane.faction)
            lane.proof.rift = lane.faction
        end)
    end
    if kind ~= "rift" then
        later(t,.55,function() walk(t,lane,-.85) end)
        later(t,1.88,function() walk(t,lane,0) end)
    end
end

local function prop(t, name, x, z, built)
    local obj = q.Spawn(name,x,z,built)
    if obj.components.childspawner then obj.components.childspawner:StopSpawning() end
    t.props[#t.props+1] = obj
    return obj
end

local function props(t, lane, feature)
    if not feature.prop then return end
    local name = feature.prop
    local reach = math.min(1.38, 1.46/t.zoom)
    local x, z = lane.x+reach, -.53
    if name == "pond" then z = -1.55 end
    if name == "farm_soil" or name == "farm_plant_carrot" then
        local map = TheWorld.Map
        local tx,tz = map:GetTileCoordsAtPoint(q.x+x,0,q.z+z)
        local key = tx..":"..tz
        if not q.turf[key] then
            q.turf[key] = { x=tx, z=tz, original=map:GetTile(tx,tz) }
            map:SetTile(tx,tz,WORLD_TILES.FARMING_SOIL)
        end
    end
    local target = prop(t,name,x,z)
    local grow = target.components.growable
    if grow and name=="farm_plant_carrot" then grow:SetStage(feature.role=="harvest" and 5 or 3)
    elseif grow and name=="evergreen" then grow:SetStage(3) end
    if lane.id=="butterfly" then
        local flowers = require("palcraft/flowers")
        local garden = lane.pet.components.pal_genetics.career.garden
        for i,id in ipairs(garden.known) do
            if i>3 then break end
            prop(t,flowers.ByID[id].prefab,x+(i-2)*.51,z-.64-.15*(i%2))
        end
    end
    if feature.clip=="walk" then
        local bull = lane.id=="beefalo"
        local item = prop(t,bull and "log" or "berries",lane.x,0)
        item.components.stackable:SetStackSize(bull and 12 or 2)
        assert(lane.pet.components.inventory:GiveItem(item))
    end
    return target
end

local function observed(lane, clip, frame, transitions)
    local shot, pet = lane.shot, lane.pet
    if not shot then return end
    local f = shot.feature
    local anim = pet.AnimState
    local route = animations.Route(pet,clip,f.mode=="cast" and f.skill or nil)
    if not anim:IsCurrentAnimation(route.name) or anim:GetCurrentAnimationLength() <= 0 then return end
    if shot.target and not shot.target:IsValid() then return end
    if frame and anim:GetCurrentAnimationFrame() ~= frame then return end
    local rows = lane.proof.skills
    rows[#rows+1] = { id=f.skill or f.role, clip=clip, mode=f.mode, prop=f.prop,
        physical=route.name, level=route.level, build=anim:GetBuild(), skin=pet._pc_native_skin,
        source=route.source, fallback=route.fallback,
        bank=pet._pc_rig_bank or pet._pc_beefalo_bank or route.bank,
        actor=pet.GUID, receipt=shot.receipt, transitions=transitions,
        frame=anim:GetCurrentAnimationFrame(), name=f.name, form=growth.State(pet).form }
    lane.shot = nil
end

local function equipped(pet, id)
    return skills.Knows(pet,id) and skills.Compatible(pet,id) and skills.IsEquipped(pet,id)
end

local function healAlly(t, lane, shot, skill)
    -- Only ever touch this offline scene's other disposable specimens.
    -- No player health, account inventory, advancement or fake release.
    assert(TheNet:IsDedicatedOfflineCluster() and TheNet:GetServerName()=="PalCraftScreenshotQA")
    local actor, ally = lane.pet
    local radius = skill.radius or 4
    for _, other in ipairs(t.lanes) do
        local candidate = other.pet
        if candidate ~= actor and candidate:IsValid() and not candidate:IsInLimbo()
            and actor:GetDistanceSqToInst(candidate) <= radius*radius then
            ally = candidate
            break
        end
    end
    assert(ally, lane.id..": no nearby demonstration ally")
    local worker, health = actor.components.pal_worker, ally.components.health
    local saved, protected, standby = health:GetPercent(), health:IsInvincible(), worker.standby
    later(t,1.9,function()
        if ally:IsValid() then
            health:SetPercent(saved)
            health:SetInvincible(protected)
        end
        if actor:IsValid() then worker:SetStandby(standby) end
    end)
    assert(worker:SetStandby(false))
    health:SetInvincible(false)
    health:SetPercent(.4)
    shot.patient, shot.before = ally, health.currenthealth
    local issued, why = skills.RequestSkill(actor,skill.id,nil,{manual=true})
    assert(issued,lane.id..": "..tostring(why))
end

local function perform(t, lane, number)
    local pet, f = lane.pet, features[lane.id][number]
    assert(not lane.shot, lane.id..": previous action did not play")
    apply(lane,q.Data(lane.id,f.level,false,nil,{branch=f.branch}))
    local combat = f.mode=="cast"
    assert(skills.SetMode(pet,combat and "combat" or "work"))
    if f.skill then
        assert(skills.Knows(pet,f.skill) and skills.Compatible(pet,f.skill), lane.id..": "..f.skill)
        if not skills.IsEquipped(pet,f.skill) then assert(skills.EquipSkill(pet,1,f.skill)) end
        assert(equipped(pet,f.skill))
    end
    local target = props(t,lane,f)
    local shot = { feature=f, target=target }
    lane.shot = shot
    local delay = .52 + (lane.index-1)*.65
    if combat and lane.id=="saladmander" then
        prop(t,"campfire",lane.x-.8,-1.8,true)
        delay = 2.45 -- let the normal two-second heat observation run
    end
    if f.clip=="walk" then
        walk(t,lane,-1.12)
        delay = 1.6
    end
    later(t,delay,function()
        if lane.shot ~= shot then return end
        if target then
            assert(target:IsValid(),lane.id..": missing prop "..f.prop)
            pet:ForceFacePoint(target:GetPosition())
        end
        if combat then
            assert(lane.def.can_fight and not lane.def.noncombatant and equipped(pet,f.skill))
            local skill = skills.Skills[f.skill]
            if skill.friendly and skill.heal then
                healAlly(t,lane,shot,skill)
                return
            end
            if lane.id=="saladmander" then
                if not pet._pal_heated then pet.components.pal_genetics:Tick() end
                assert(pet._pal_heated, "missing real heat source")
            end
            -- The real state graph selects the native bank or authored signature.
            -- Only authorise its presentation cue, not a hit, heal or cooldown.
            pet.sg:GoToState("pal_cast", { clip=f.clip, skill=f.skill, target=target,
                release=function(actor, request)
                    return lane.shot==shot and actor==pet and equipped(actor,request.skill)
                        and (not target or target:IsValid())
                end })
        elseif f.clip=="walk" then
            local start = pet:GetPosition()
            walk(t,lane,.2)
            for tick=1,10 do
                later(t,tick*.075,function()
                    if lane.shot==shot and pet.sg.currentstate.name=="walk"
                        and pet:GetDistanceSqToPoint(start) > .05^2 then observed(lane,"walk") end
                end)
            end
        else
            local anim = pet.AnimState
            local route = animations.Route(pet,f.clip)
            if route.insert then
                q.ShowInsert(pet,route,function(seconds,fn) later(t,seconds,fn) end,function(stages)
                    if lane.shot==shot then observed(lane,f.clip,route.contact,stages) end
                end)
                return
            end
            local clip = animations.Prepare(pet,f.clip)
            local spec = assert(animations.Clip(pet,f.clip),lane.id..": "..f.clip)
            if spec.pre then
                anim:PlayAnimation(spec.pre)
                anim:PushAnimation(clip,false)
            else anim:PlayAnimation(clip,false) end
            if animations.SameBank(pet,f.clip,"idle") then
                anim:PushAnimation(animations.Name(pet,"idle"),true)
            else
                later(t,(spec.frames+.5)/(spec.fps or 30),function()
                    if pet:IsValid() and anim:IsCurrentAnimation(clip) then
                        anim:PlayAnimation(animations.Prepare(pet,"idle"),true)
                    end
                end)
            end
            later(t,(spec.impact or 6)/(spec.fps or 30),function()
                if lane.shot==shot then observed(lane,f.clip) end
            end)
        end
    end)
end

local function buildPlan(t)
    local total = 0
    local function chapter(length, kind, title, key, number)
        local row = { start=total, kind=kind, title=title, labels={} }
        if key=="skill" then row.lanes={} end
        for i,lane in ipairs(t.lanes) do
            local label
            if key=="skill" then
                local f = features[lane.id][number]
                row.lanes[i] = { id=lane.id, mode=f.mode, skill=f.skill, role=f.role, prop=f.prop,
                    clip=f.clip, form=f.level < 12 and "base" or lane.def.forms[f.branch].id }
                label = f.name
            elseif key=="branch" then
                local at = lane.order[number]
                label = at and lane.def.forms[at].name or "原分支对照"
            elseif key=="rift" then
                label = lane.faction=="lunar" and "月亮亲和" or lane.faction=="shadow" and "暗影亲和" or "常规对照"
            elseif key=="variant" then label="特殊变异"
            elseif key=="evolved" then label=lane.def.forms[lane.order[1]].name
            elseif key=="morphed" then label="开放第二槽"
            elseif key=="stage1" then label="初阶原貌"
            else label="孵化幼崽" end
            row.labels[i] = lane.def.name.." · "..label
        end
        t.plan.chapters[#t.plan.chapters+1] = row
        t.steps[#t.steps+1] = { key=key, number=number }
        total = total + length
    end
    chapter(3.2,"growth","幼崽 · 孵化样本","cub")
    chapter(3.6,"growth","初阶 · 同立绘对照","stage1")
    chapter(3.8,"growth","Lv.5 蜕变 · 同立绘","morphed")
    chapter(5.2,"growth","Lv.12 正式进化","evolved")
    for i=2,t.branches do chapter(3.65,"branch","并列分支 "..i.." · 互斥","branch",i) end
    if t.rifts then chapter(3.9,"variant","裂隙亲和 · 独立样本","rift") end
    chapter(4.2,"variant","特殊变异 · 独立样本","variant")
    chapter(5,"skill","第一招 · 动作排演","skill",1)
    chapter(5,"skill","第二招 · 动作排演","skill",2)
    t.plan.duration = total
end

local function actor(t, id, index)
    local def = assert(species.Get(id),id)
    local order = {}
    local proof = { id=id, stages={}, branches={}, skins={}, skills={} }
    local lane = { id=id, index=index, def=def, order=order, proof=proof, x=(2-index)*3.3/t.zoom }
    for i,form in ipairs(def.forms) do
        order[i] = i
        if form.faction and not lane.rift then lane.rift, lane.faction = i,form.faction end
    end
    if def.forms[1].thunderstorm then order[1],order[2] = order[2],order[1] end
    lane.faction = lane.faction or def.faction
    t.rifts = t.rifts or lane.faction
    t.branches = math.max(t.branches,#order)
    for _, f in ipairs(assert(features[id],id)) do
        if f.mode=="work" then assert((def.work_roles[f.role] or 0)>0,id..": "..f.role)
        else assert(def.can_fight and skills.Skills[f.skill].trigger ~= "passive") end
    end
    local pet = q.Pet(id,1,false,lane.x,0)
    pet.persists = false
    proof.guid = pet.GUID
    lane.pet, lane.initial = pet, assert(pet.components.pal_companion:GetRecord())
    local born = assert(record.New(id,q.player.userid,{origin="born"}))
    born.shiny = false
    apply(lane,born)
    q.Track(pet)
    pet:ListenForEvent("pal_evolution_revealed",function(_,event)
        if not event.interrupted and t.phase=="evolved" then
            proof.reveal, proof.reveal_time = event.form, GetTime()-lane.evolution_start
        end
    end)
    pet:ListenForEvent("pal_evolution_finished",function(_,event)
        if not event.interrupted and t.phase=="evolved" then
            proof.finished, proof.finish_time = event.form, GetTime()-lane.evolution_start
        end
    end)
    pet:ListenForEvent("pal_motion_cue",function(_,cue)
        local shot = lane.shot
        if shot and not shot.patient and shot.feature.mode=="cast" and cue.id=="impact" and cue.skill==shot.feature.skill then
            local clip = animations.Clip(pet,cue.clip)
            observed(lane, cue.clip, cue.frame-(clip and clip.preframes or 0))
        end
    end)
    pet:ListenForEvent("pal_skill_hit",function(_,hit)
        local shot = lane.shot
        if not shot or not shot.patient or not hit.healing or hit.skill ~= shot.feature.skill
            or hit.target ~= shot.patient or hit.target == pet or not hit.target:IsValid() then return end
        local after = hit.target.components.health.currenthealth
        if type(hit.actual) ~= "number" or hit.actual <= 0 or after <= shot.before then return end
        shot.receipt = { target=hit.target.GUID, source=pet.GUID,
            before=shot.before, after=after, actual=hit.actual }
        observed(lane,pet.sg.statemem.clip)
    end)
    t.lanes[index], t.proof.members[index] = lane, proof
end

function q.TourSetup(ids, zoom)
    assert(#ids == 3 and (zoom or 1)>0)
    q.Clear()
    q.Park()
    local t = { zoom=zoom or 1, branches=0, props={}, lanes={}, steps={}, plan={chapters={}},
        proof={count=0, done=false, members={}, errors={}} }
    current, q.evidence.tour = t, t.proof
    for i,id in ipairs(ids) do actor(t,id,i) end
    buildPlan(t)
    print("SHOT_TOUR_PLAN "..json.encode(t.plan))
end

local function begin(t, index)
    for _, obj in ipairs(t.props) do if obj:IsValid() then obj:Remove() end end
    t.props = {}
    local spec = t.steps[index]
    t.phase, t.proof.count = spec.key, index
    for _,lane in ipairs(t.lanes) do
        if spec.key=="skill" then perform(t,lane,spec.number)
        elseif t.plan.chapters[index].kind=="growth" then grow(t,lane,spec.key)
        else specimen(t,lane,spec.key,spec.number) end
    end
end

function q.TourGo()
    local t = assert(current, "call TourSetup first")
    assert(q.evidence.tour==t.proof and not t.started, "stale or already started tour")
    t.started = true
    for i,chapter in ipairs(t.plan.chapters) do
        local index = i
        later(t,chapter.start,function() begin(t,index) end)
    end
    later(t,t.plan.duration-.12,function()
        for _,lane in ipairs(t.lanes) do
            local p = lane.proof
            assert(p.stages.evolved==12 and #p.branches==#lane.def.forms and p.variant, lane.id..": incomplete growth")
            assert(#p.skills==2 and not lane.shot, lane.id..": incomplete feature clips")
        end
        t.proof.done = #t.proof.errors==0
    end)
end
