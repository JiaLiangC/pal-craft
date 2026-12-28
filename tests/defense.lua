local H, S = require("harness"), require("support")
local defense = require("palcraft/defense")
local supply = require("palcraft/battle_supply")
local logistics = require("palcraft/logistics")
local skills = require("palcraft/pal_skills")
local combat = require("palcraft/pal_combat")
local items = require("palcraft/items")
local expedition = require("palcraft/expedition")
local repairs = require("palcraft/wall_repair")

local function camp()
    local p = S.player()
    local _, b = S.base(p, 5)
    return p, b
end

local function worker(p, b, id, guard, post)
    local pet = S.pet(id, p)
    local w = pet.components.pal_worker
    assert(w:SetFollowOnly(false, b.inst))
    if guard then assert(defense.Assign(b, p, pet, true, post)) end
    return pet, w
end

local function stock(p, b, prefab, count)
    local box = S.box(p, b)
    assert(box.components.container:GiveItem(S.item(prefab, count)))
    return box
end

local function expeditionCamp()
    local p, base = camp()
    local box = stock(p,base,"meatballs",6)
    assert(box.components.container:GiveItem(S.item("pc_pal_ration",8)))
    assert(box.components.container:GiveItem(S.item("healingsalve",4)))
    local pet = S.pet("beefalo",p)
    pet:AddComponent("container")
    return p, base, box, pet
end

H.test("Expedition: quote only free stock, transfer once, return only the original parcels", function()
    local p, base, box, pet = expeditionCamp()
    local bag = pet.components.container
    local personal = S.item("pc_pal_ration",1)
    assert(bag:GiveItem(personal))
    local private = S.item("healingsalve",15)
    assert(p.components.inventory:GiveItem(private))
    box.components.pal_storage_owner.reserve = 1
    base.withdrawals = {[logistics.ID(box)]={healingsalve=2}}
    local preview = expedition.Snapshot(base,p,box,"hunt",2)
    H.equal(preview.items[3].available,1)
    H.equal(preview.items[3].missing,1)
    H.equal(preview.ready,0)
    H.equal(preview.possible,1)
    H.equal(preview.pack,6)
    H.equal(expedition.Snapshot(base,p,box,"hunt",2).token,preview.token)
    assert(expedition.Apply(base,p,box,"hunt",2,"pack",preview.token))
    H.equal(expedition.Apply(base,p,box,"hunt",2,"pack",preview.token),false)
    H.equal(items.Count(bag,"pc_pal_ration"),4)
    H.equal(items.Count(box.components.container,"healingsalve"),3)
    H.equal(logistics.Quantity(private),15)
    local after = expedition.Snapshot(base,p,box,"hunt",2)
    H.equal(after.ready,1)
    H.equal(after.unpack,6)
    assert(expedition.Apply(base,p,box,"hunt",2,"unpack",after.token))
    H.equal(items.Count(bag,"pc_pal_ration"),1)
    H.equal(personal.components.inventoryitem.owner,pet)
    H.equal(items.Count(box.components.container,"meatballs"),6)
    H.equal(items.Count(box.components.container,"pc_pal_ration"),8)
    H.equal(items.Count(box.components.container,"healingsalve"),4)
    H.equal(expedition.Snapshot(base,p,box,"hunt",2).unpack,0)
end)

H.test("Expedition: no stale offers across crew, storage, permission and plan changes", function()
    local p, base, box, pet = expeditionCamp()
    local function quote() return assert(expedition.Snapshot(base,p,box,"short",1).token) end
    local function apply(token) return expedition.Apply(base,p,box,"short",1,"pack",token) end
    local old = quote()
    pet.components.pal_worker.standby = true
    H.equal(apply(old),false)
    pet.components.pal_worker.standby = false
    old = quote()
    box.components.pal_storage_owner.reserve = 2
    H.equal(apply(old),false)
    old = quote()
    H.equal(expedition.Apply(base,p,box,"rift",1,"pack",old),false)
    old = quote()
    box.components.pal_storage_owner.auto = false
    H.equal(apply(old),false)
    box.components.pal_storage_owner.auto = true
    old = quote()
    supply.Revoke(box.components.pal_storage_owner)
    H.equal(apply(old),false)
    old = quote()
    S.time = S.time + 61
    H.equal(apply(old),false)
    local other = S.player("KU_other")
    base.members[other.userid] = true
    H.equal(expedition.Snapshot(base,other,box,"short",1).token,nil)
    H.equal(items.Count(box.components.container,"meatballs"),6)
end)

H.test("Expedition: stale food, work cargo and unavailable slots do not count as supplies", function()
    local p, base, box, pet = expeditionCamp()
    local bag = pet.components.container
    bag.maxslots = 2
    local transit = S.item("meatballs",6)
    transit._alife_route = pet.components.pal_genetics.id
    assert(bag:GiveItem(transit))
    box.components.container:GetItemInSlot(1).components.perishable = {GetPercent=function() return .1 end}
    local q = expedition.Snapshot(base,p,box,"hunt",1)
    H.equal(q.ready,0)
    H.equal(q.possible,0)
    H.equal(q.items[1].missing,1)
    H.equal(q.items[1].carried,0)
    H.equal(q.pack,2)
    assert(expedition.Apply(base,p,box,"hunt",1,"pack",q.token))
    H.equal(logistics.Quantity(transit),6)
    H.equal(items.Count(bag,"pc_pal_ration"),2)
    H.equal(items.Count(box.components.container,"healingsalve"),4)
end)

H.test("Expedition: merged supplies become ordinary personal cargo, never guessed refunds", function()
    local p, base, box, pet = expeditionCamp()
    local quote = expedition.Snapshot(base,p,box,"short",1)
    assert(expedition.Apply(base,p,box,"short",1,"pack",quote.token))
    local bag = pet.components.container
    local meal = bag:GetItemInSlot(1)
    meal.components.stackable:Put(S.item("meatballs",1))
    meal.components.stackable:Get(1)
    local nextQuote = expedition.Snapshot(base,p,box,"short",1)
    H.equal(nextQuote.ready,1)
    H.equal(nextQuote.unpack,1)
    assert(expedition.Apply(base,p,box,"short",1,"unpack",nextQuote.token))
    H.equal(items.Count(bag,"meatballs"),1)
    H.equal(items.Count(bag,"pc_pal_ration"),0)
end)

H.test("Expedition: withdrawal callback may revoke automatic use without losing a split", function()
    local p, base, box, pet = expeditionCamp()
    local quote = expedition.Snapshot(base,p,box,"short",1)
    local meal = box.components.container:GetItemInSlot(1)
    meal:ListenForEvent("stacksizechange",function()
        box.components.pal_storage_owner.auto = false
        H.equal(expedition.Snapshot(base,p,box,"short",1).token,nil)
    end)
    H.equal(expedition.Apply(base,p,box,"short",1,"pack",quote.token),false)
    H.equal(items.Count(pet.components.container,"meatballs"),0)
    H.equal(items.Count(box.components.container,"meatballs"),6)
    H.equal(base.battle_busy,nil)
    H.equal(p._pc_packing,nil)
end)

local function wallStock(box, kind, count)
    local item = S.item("wall_"..kind.."_item",count)
    item.components.repairer = {repairmaterial=kind,healthrepairvalue=10}
    local stack = item.components.stackable
    local split = stack.Get
    function stack:Get(amount)
        local part = split(self,amount)
        part.components.repairer = item.components.repairer
        return part
    end
    assert(box.components.container:GiveItem(item))
    return item
end

local function changeWall(wall,amount)
    local h = wall.components.health
    local before = h:GetPercent()
    h:DoDelta(amount)
    wall:PushEvent("healthdelta",{oldpercent=before,newpercent=h:GetPercent(),amount=amount})
end

local function deployWall(player, kind, x, duplicate)
    local hooks, wall = {}
    repairs.Install({AddPrefabPostInit=function(id,fn) hooks[id]=fn end})
    local name = "wall_"..kind
    local item = S.item(name.."_item")
    item.components.deployable = {ondeploy=function(segment, point)
        for i=1,(duplicate and 2 or 1) do
            wall = S.entity(name,math.floor(point.x)+.5,math.floor(point.z)+.5)
            wall:AddTag("wall")
            wall:AddComponent("health")
            wall.components.health:SetPercent(.5)
            wall.components.repairable = {repairmaterial=kind,Repair=function(_,doer,part)
                assert(doer == player and part.prefab == name.."_item")
                H.equal(logistics.Quantity(part),1)
                H.equal(part.components.inventoryitem.owner,nil)
                changeWall(wall,part.components.repairer.healthrepairvalue)
                part:Remove()
                return true
            end}
            hooks[name](wall)
        end
        segment:Remove()
        return true, "native"
    end}
    hooks[item.prefab](item)
    local ok, reason = item.components.deployable.ondeploy(item,{x=x,z=1},player)
    assert(ok and reason=="native")
    return wall
end

H.test("Wall repair: only one new placement and actual lost health establish repair eligibility",function()
    local p,b = camp()
    local box = S.box(p,b)
    wallStock(box,"wood",3)
    local overlap = deployWall(p,"wood",2,true)
    H.equal(overlap.components.pal_wall_care,nil)
    local unknown = deployWall(p,"wood",2)
    H.equal(unknown.components.pal_wall_care,nil)
    local foreign = deployWall(S.player("KU_neighbour"),"wood",3)
    changeWall(foreign,-10)
    local wall = deployWall(p,"wood",4)
    local care = wall.components.pal_wall_care
    H.equal(care.owner,p.userid)
    H.equal(repairs.Snapshot(b,p,box).token,nil)
    changeWall(wall,-10)
    local saved = care:OnSave()
    assert(saved.damaged and saved.add_component_if_missing)
    care.owner,care.damaged = nil,nil
    care:OnLoad(saved)
    local offer = repairs.Snapshot(b,p,box)
    H.equal(offer.wall_guid,wall.GUID)
    H.equal(offer.available,3)
    H.equal(items.Count(box.components.container,"wall_wood_item"),3)
    local nested
    wall:ListenForEvent("healthdelta",function() nested = repairs.Apply(b,p,box,offer.token) end)
    assert(repairs.Apply(b,p,box,offer.token))
    H.equal(nested,false)
    H.equal(repairs.Apply(b,p,box,offer.token),false)
    H.equal(items.Count(box.components.container,"wall_wood_item"),2)
    H.equal(b.ledger[1].used.wall_wood_item,1)
    H.equal(wall.components.health.currenthealth,50)
    H.equal(repairs.Snapshot(b,p,box).token,nil)
end)

H.test("Wall repair: no substitution, no burnt or fallen walls, no expired or stale confirmations",function()
    local p,b = camp()
    local box = S.box(p,b)
    local wall = deployWall(p,"stone",2)
    changeWall(wall,-20)
    wallStock(box,"hay",5)
    H.equal(repairs.Snapshot(b,p,box).token,nil)
    wallStock(box,"stone",2)
    box.components.pal_storage_owner.reserve = 2
    H.equal(repairs.Snapshot(b,p,box).token,nil)
    box.components.pal_storage_owner.reserve = 1
    local offer = repairs.Snapshot(b,p,box)
    H.equal(offer.available,1)
    S.advance(60)
    H.equal(repairs.Apply(b,p,box,offer.token),false)
    offer = repairs.Snapshot(b,p,box)
    changeWall(wall,-5)
    changeWall(wall,5)
    H.equal(repairs.Apply(b,p,box,offer.token),false)
    for _, tag in ipairs({"fire","burnt","smolder"}) do
        wall:AddTag(tag)
        H.equal(repairs.Snapshot(b,p,box).token,nil)
        wall:RemoveTag(tag)
    end
    wall.components.health:SetPercent(0)
    H.equal(repairs.Snapshot(b,p,box).token,nil)
    H.equal(items.Count(box.components.container,"wall_stone_item"),2)
end)

H.test("Wall repair: native rejection and revoked permission after splitting restore the original item",function()
    for _, revoke in ipairs({false,true}) do
        local p = S.player(revoke and "KU_revoke" or "KU_reject")
        local _,b = S.base(p,5)
        local box = S.box(p,b)
        local wall = deployWall(p,"hay",revoke and 4 or 2)
        changeWall(wall,-10)
        local stock = wallStock(box,"hay",2)
        local attempts = 0
        wall.components.repairable.Repair = function()
            attempts = attempts+1
            return false
        end
        local token = assert(repairs.Snapshot(b,p,box).token)
        if revoke then
            stock:ListenForEvent("stacksizechange",function() box.components.pal_storage_owner.auto = false end)
        end
        H.equal(repairs.Apply(b,p,box,token),false)
        H.equal(attempts,revoke and 0 or 1)
        H.equal(items.Count(box.components.container,"wall_hay_item"),2)
        H.equal(wall.components.health.currenthealth,40)
        H.equal(b.battle_busy,nil)
    end
end)

local function enemy(victim, x)
    local e = S.entity("hound", x or 2)
    e:AddTag("_combat")
    e:AddTag("hostile")
    for _, component in ipairs({ "combat", "health", "locomotor" }) do e:AddComponent(component) end
    e.components.combat.target = victim
    return e
end

local function fire(x)
    local target = S.entity("beebox", x)
    target:AddTag("fire")
    target.components.burnable = {
        IsBurning = function() return target:HasTag("fire") end,
        Extinguish = function() target:RemoveTag("fire") end,
    }
    return target
end

local function facility(p, b, id, component, x, z)
    local post = S.station(b, "area", id, x, z)
    if component ~= "pal_rest" then post:AddComponent("container") post:AddComponent("pal_storage_owner") end
    post:AddComponent(component)
    if component == "pal_feeder" then post:AddComponent("pal_supply") end
    post:PushEvent("onbuilt", { builder = p })
    return post
end

H.test("Defense: an empty camp can guard existing facilities and named local signs without warehouse permissions", function()
    local p, b = camp()
    local pet = worker(p, b, "pigman")
    local posts = {
        facility(p, b, "pc_pal_feeder", "pal_feeder", 0, 4),
        facility(p, b, "pc_pal_bed", "pal_rest", 0, -8),
        facility(p, b, "pc_pal_bed_improved", "pal_rest", 0, -12),
        facility(p, b, "pc_shadow_spa", "pal_rest", -16, 0),
        facility(p, b, "pc_flesh_nursery", "pal_nursery", 20, 0),
        facility(p, b, "pc_pal_furnace", "pal_furnace", 24, 0),
        facility(p, b, "cookpot", "stewer", 28, 0),
        facility(p, b, "pc_pal_bed", "pal_rest", 32, 0),
    }
    local sign, site = S.station(b, "area", "pc_pal_workpost", 36, 0)
    site.route_name = "North Garden"
    posts[#posts + 1] = sign
    local snapshot = require("palcraft/management").BuildCampSnapshot(b.inst, p)
    H.equal(#snapshot.warehouses, 0)
    H.equal(#snapshot.guard_posts, #posts)
    H.equal(snapshot.guard_posts_omitted, 0)
    H.equal(snapshot.guard_posts[1].location, "北")
    H.equal(snapshot.guard_posts[2].location, "南")
    H.equal(snapshot.guard_posts[#posts].name, "North Garden")
    for i, anchor in ipairs(posts) do
        local row = snapshot.guard_posts[i]
        H.equal(row.guid, anchor.GUID)
        H.equal(row.prefab, anchor.prefab)
        H.equal(row.distance, i)
        H.equal(defense.Assign(b, p, pet, true, anchor), true)
    end
    H.equal(require("palcraft/management").BuildCampSnapshot(b.inst, p).pals[1].guard_post, sign.GUID)
    H.equal(supply.Configure(b, p, posts[1], "guard", "auto", 2), false)
end)

H.test("Defense: rejects stale, unowned, cross-camp, unbound and remote guard posts, even when manually forged", function()
    local p, b = camp()
    local guest = S.player("KU_guest")
    local _, neighbor = S.base(p, 5)
    neighbor.inst.x = 70
    local pet, w = worker(p, b, "pigman")
    local valid = facility(p, b, "pc_shadow_spa", "pal_rest", 6, 0)
    assert(defense.Assign(b, p, pet, true, valid))
    local unrelated = S.entity("beebox")
    unrelated:AddComponent("pal_storage_owner")
    unrelated.components.pal_storage_owner.owner = p.userid
    local remote = S.station(b, "area", "pc_pal_workpost", b.radius + 1)
    local moved = S.station(b, "area", "pc_pal_workpost", 69)
    local unbound, site = S.station(b, "area", "pc_pal_workpost", 10)
    site.unbound = true
    local stale = S.box(p, b, nil, 4)
    stale:Remove()
    local burnt = S.box(p, b, nil, 5)
    burnt:AddTag("burnt")
    local limbo = S.box(p, b, nil, 6)
    limbo.limbo = true
    for _, anchor in ipairs({ unrelated, remote, moved, unbound, stale, burnt, limbo, neighbor.inst,
            S.box(p, neighbor, nil, 69), facility(guest, b, "pc_pal_bed", "pal_rest", 3),
            facility(p, neighbor, "pc_pal_bed", "pal_rest", 3) }) do
        H.equal(defense.Assign(b, p, pet, true, anchor), false)
        H.equal(w.guard_anchor, valid)
    end
    H.equal(#defense.Posts(b), 1)
    p.x = 13
    H.equal(defense.Assign(b, p, pet, false), false)
    p.x, pet.x = 0, b.radius + 1
    H.equal(defense.Assign(b, p, pet, true, valid), false)
    pet.x = 0
    local foe = enemy(p)
    b:Dispatch()
    H.equal(combat.CanTarget(pet, foe), true)
    valid.x = 69
    H.equal(combat.CanTarget(pet, foe), false)
    b:Dispatch()
    H.equal(w.guard, false)
    H.equal(pet._pal_defense, nil)
    H.equal(skills.ActivePreset(pet), "camp")
end)

H.test("Defense: identical nearby post labels stay distinct and stable after the selected post moves to the top", function()
    local p, b = camp()
    local first = facility(p, b, "pc_pal_bed", "pal_rest", 12, -1)
    local second = facility(p, b, "pc_pal_bed", "pal_rest", 12, 1)
    local before = defense.Posts(b)
    H.equal(before[1].location, before[2].location)
    H.equal(before[1].distance, before[2].distance)
    H.equal(before[1].name ~= before[2].name, true)
    worker(p, b, "pigman", true, second)
    local after = defense.Posts(b)
    H.equal(after[1].guid, second.GUID)
    H.equal(after[2].guid, first.GUID)
    H.equal(after[1].name, before[2].name)
end)

H.test("Defense: large camp snapshot bounds posts and retains assigned landmarks within the 24-chunk reply", function()
    local p, b = camp()
    local function fullBox(x)
        local box = S.box(p, b, nil, x)
        box.components.pal_storage_owner.box_name = string.rep("a", 36)
        for _ = 1, 9 do assert(box.components.container:GiveItem(S.item("honey", 40))) end
        return box
    end
    local anchor = fullBox(80)
    local first
    for i = 1, 20 do
        local pet = S.pet("pigman", p, 20)
        assert(pet.components.pal_worker:SetFollowOnly(false, b.inst))
        if i == 1 then first = pet assert(defense.Assign(b, p, pet, true, anchor)) end
    end
    for _ = 1, 3 do S.pet("hound", p, 20) end
    local far
    for i = 1, 95 do far = fullBox(i * 0.7) end
    local snapshot = require("palcraft/management").BuildCampSnapshot(b.inst, p)
    H.equal(#snapshot.guard_posts, 64)
    H.equal(snapshot.guard_posts_omitted, 32)
    H.equal(snapshot.guard_posts[1].guid, anchor.GUID)
    H.equal(defense.Assign(b, p, first, true, far), false)
    H.equal(first.components.pal_worker.guard_anchor, anchor)
    -- tests/support's transport uses short tokens. Exercise real JSON here.
    local json = dofile("tools/sim/json.lua")
    local encoded = json.encode({ version = 4, request_id = 1, ok = true, snapshot = snapshot })
    H.equal(#encoded <= 24 * 16000, true)
    local decoded = json.decode(encoded).snapshot
    H.equal(#decoded.warehouses, 96)
    H.equal(#decoded.pals, 23)
    H.equal(decoded.guard_posts[1].guid, anchor.GUID)
end)

H.test("Defense: all 26 combat-capable species can serve, only ordinary butterflies always evacuate", function()
    local p, b = camp()
    local count = 0
    for id in pairs(require("palcraft/species").All) do
        local pet, w = worker(p, b, id)
        local legal = id ~= "butterfly"
        H.equal(w:Level("guard") > 0, legal)
        H.equal(defense.Assign(b, p, pet, true), legal)
        local threat = enemy(p)
        b:Dispatch()
        H.equal(pet.components.combat.target == threat, legal)
        H.equal(pet._pal_defense.kind, legal and "intercept" or "evacuate")
        threat:Remove()
        b:Dispatch()
        H.equal(pet._pal_defense, nil)
        if legal then count = count + 1 end
        pet:Remove()
    end
    H.equal(count, 26)
end)

H.test("Defense: real aggro suspends a production job, keeps its plan and restores the original preset", function()
    local p, b = camp()
    local pet, w = worker(p, b, "pigman", true)
    b.replant = false
    local tree = S.entity("evergreen")
    w.plan = { role = "chop" }
    assert(b:Reserve(tree, pet))
    assert(w:Assign({ kind = "chop", target = tree }))
    local stranger = enemy(nil)
    b:Dispatch()
    H.equal(defense.Snapshot(b).active, false)
    H.equal(w.job.target, tree)
    local hostile = enemy(p)
    b:Dispatch()
    H.equal(pet.components.combat.target, hostile)
    H.equal(skills.ActivePreset(pet), "adventure")
    H.equal(w.job, nil)
    H.equal(w:SetFollowOnly(false, b.inst), false)
    H.equal(b.reservations[tree], nil)
    H.equal(combat.CanTarget(pet, stranger), false)
    H.equal(require("palcraft/rules").CanFight(pet, hostile), true)
    hostile.x = b.radius + 1
    H.equal(require("palcraft/rules").CanFight(pet, hostile), false)
    b:Dispatch()
    H.equal(defense.Snapshot(b).active, false)
    H.equal(skills.ActivePreset(pet), "camp")
    H.equal(w.plan.role, "chop")
    H.equal(w:CanWork(), true)
    H.equal(pet.components.combat.target, nil)
    H.equal(p.events.pal_defense_alert.active, false)
end)

H.test("Defense: a fire already extinguished this dispatch cannot cancel the next carrier's order", function()
    local p, b = camp()
    local first = worker(p, b, "icehound", true)
    local second, w = worker(p, b, "icehound", true)
    second.x = 8
    local box = S.box(p, b)
    assert(second.components.inventory:GiveItem(S.item("log", 4)))
    assert(w:Assign({ kind = "deliver", target = box }))
    local job, lease = w.job, w._work_lease
    local flame = fire(1)
    b:Dispatch()
    H.equal(supply.Burning(flame), false)
    H.equal(first._pal_defense.kind, "fire")
    H.equal(second._pal_defense, nil)
    H.equal(w.job, job)
    H.equal(w._work_lease, lease)
    H.equal(w:CargoCount(), 4)
end)

H.test("Defense: at most three responders, ordinary butterfly and injured workers flee, giant never pulled", function()
    local p, b = camp()
    local butterfly = worker(p, b, "butterfly")
    H.equal(defense.Assign(b, p, butterfly, true), false)
    local hurt = worker(p, b, "hound", true)
    hurt.components.health:SetPercent(0.2)
    for _, id in ipairs({ "pigman", "mole", "beefalo", "rabbit", "rocky" }) do worker(p, b, id, true) end
    local threat = enemy(p)
    b:Dispatch()
    H.equal(defense.Snapshot(b).engaged, 3)
    H.equal(butterfly._pal_defense.kind, "evacuate")
    H.equal(hurt._pal_defense.kind, "evacuate")
    H.equal(butterfly.components.combat.target, nil)
    threat:AddTag("epic")
    b:Dispatch()
    H.equal(defense.Snapshot(b).engaged, 0)
    for pet in pairs(b.workers) do H.equal(pet.components.combat.target, nil) end
    threat:Remove()
    b:Dispatch()
    H.equal(hurt.components.pal_worker.rest_requested, true)
    H.equal(butterfly._pal_defense, nil)
end)

H.test("Defense: members cannot command another player's pet, move a post or use adjoining storage", function()
    local p, b = camp()
    local q = S.player("KU_guest")
    assert(b:SetMember(q.userid, true))
    local post = S.box(p, b, nil, 25, 0)
    local pet, w = worker(q, b, "spider_warrior", true, post)
    H.equal(defense.Assign(b, p, pet, false), false)
    H.equal(supply.Configure(b, q, post, "guard", "auto", 2), false)
    local e = enemy(p)
    b:Dispatch()
    H.equal(defense.Snapshot(b).engaged, 0)
    e.x = 24
    b:Dispatch()
    H.equal(defense.Snapshot(b).engaged, 1)
    local saved, refs = w:OnSave()
    H.equal(saved.guard, true)
    H.equal(saved.guard_anchor, post.GUID)
    H.equal(refs[1], post.GUID)
    assert(w:SetFollowOnly(true))
    H.equal(pet._pal_defense, nil)
    H.equal(w.guard, nil)
    H.equal(b.workers[pet], nil)
    H.equal(skills.ActivePreset(pet), "adventure")
    local recovered = S.pet("spider_warrior", q)
    local loaded = recovered.components.pal_worker
    loaded:OnLoad(saved)
    loaded:LoadPostPass({ [post.GUID] = { entity = post } })
    S.runTasks(recovered)
    H.equal(loaded.guard_anchor, post)
    H.equal(loaded.base, b.inst)
    assert(b:SetMember(q.userid, false))
    H.equal(loaded.base, nil)
    H.equal(loaded.guard, nil)
end)

H.test("Defense: one real target has one base and no offscreen encounter", function()
    local p, first = camp()
    local _, second = S.base(p, 5)
    local a = worker(p, first, "hound", true)
    local b = worker(p, second, "hound", true)
    local e = enemy(p)
    first:Dispatch()
    second:Dispatch()
    H.equal(a.components.combat.target, e)
    H.equal(b.components.combat.target, nil)
    local saved = first:OnSave()
    defense.Clear(first, true)
    e._pal_responder_base = nil
    defense.Load(first, saved.defense)
    defense.Rebind(first, { [e.GUID] = { entity = e } })
    second:Dispatch()
    H.equal(b.components.combat.target, nil)
    first:Dispatch()
    H.equal(a.components.combat.target, e)
    first.offscreen = {}
    first:Dispatch()
    H.equal(a._pal_defense, nil)
    H.equal(first.defense_active, nil)
    first.offscreen = nil
    e.asleep = true
    first:Dispatch()
    H.equal(a._pal_defense, nil)
    H.equal(e.components.health.currenthealth, 100)
end)

H.test("Supply: storage floors, outstanding orders and guard locks all precede new adventure use", function()
    local p, b = camp()
    local box = stock(p, b, "honey", 12)
    local storage = box.components.pal_storage_owner
    storage.reserve = 3
    b.withdrawals = { [storage.id] = { honey = 1 } }
    H.equal(supply.Snapshot(b, box).guard.mode, "off")
    assert(supply.Configure(b, p, box, "guard", "auto", 4))
    H.equal(logistics.Unreserved(b, box, "honey"), 8)
    H.equal(supply.Reserved(b, box, "honey"), 4)
    H.equal(logistics.Available(b, box, "honey"), 4)
    H.equal(logistics.UsableStock(b, "honey"), 4)
    H.equal(logistics.Spend(b, nil, { honey = 5 }), false)
    H.equal(logistics.Extract(logistics.OffscreenSources(b), { honey = 5 }), nil)
    H.equal(items.Count(box.components.container, "honey"), 12)
    H.equal(supply.Snapshot(b, box).adventure.mode, "off")
    H.equal(supply.Reserved(b, box, "redgem"), 0)
    H.equal(supply.Configure(b, p, box, "adventure", "auto", 21), false)
    H.equal(supply.Configure(b, p, box, "adventure", "auto", 0/0), false)
    assert(supply.Configure(b, p, box, "guard", "off", 4))
    H.equal(logistics.Available(b, box, "honey"), 8)
    assert(supply.Configure(b, p, box, "guard", "manual", 2))
    H.equal(supply.Reserved(b, box, "honey"), 2)
    S.advance(61)
    H.equal(supply.Reserved(b, box, "honey"), 0)
    storage.auto = false
    H.equal(supply.Configure(b, p, box, "guard", "auto", 4), false)
end)

H.test("Supply: manual replaces auto and stays off after timeout, reload or a single successful use", function()
    local p, b = camp()
    worker(p, b, "icehound", true)
    local box = stock(p, b, "ice", 5)
    local storage = box.components.pal_storage_owner
    local function once()
        assert(supply.Configure(b, p, box, "guard", "auto", 3))
        assert(supply.Configure(b, p, box, "guard", "manual", 3))
        H.equal(supply.Snapshot(b, box).guard.mode, "manual")
    end
    once()
    S.advance(60)
    H.equal(supply.Snapshot(b, box).guard.mode, "off")
    H.equal(supply.Reserved(b, box, "ice"), 0)
    once()
    storage:OnLoad(storage:OnSave())
    H.equal(supply.Snapshot(b, box).guard.mode, "off")
    once()
    fire(1) fire(2)
    b:Dispatch()
    H.equal(supply.Snapshot(b, box).guard.mode, "off")
    fire(1) fire(2)
    b:Dispatch()
    H.equal(items.Count(box.components.container, "ice"), 4)
    H.equal(supply.Snapshot(b, box).guard.left, 2)
end)

H.test("Supply: changing a hard floor or another order during extraction cannot breach it", function()
    local p, b = camp()
    worker(p, b, "icehound", true)
    for _, kind in ipairs({ "reserve", "withdrawals" }) do
        local box = stock(p, b, "ice", 2)
        local storage = box.components.pal_storage_owner
        assert(supply.Configure(b, p, box, "guard", "auto", 2))
        local stack = box.components.container.slots[1].components.stackable
        local get = stack.Get
        stack.Get = function(self, n)
            if kind == "reserve" then storage.reserve = 2
            else b.withdrawals = { [storage.id] = { ice = 2 } } end
            return get(self, n)
        end
        local primary, extra = fire(1), fire(2)
        b:Dispatch()
        H.equal(supply.Burning(primary), false)
        H.equal(supply.Burning(extra), true)
        H.equal(items.Count(box.components.container, "ice"), 2)
        H.equal(supply.Snapshot(b, box).guard.left, 2)
        H.equal(logistics.Unreserved(b, box, "ice"), 0)
        extra:Remove()
        box:Remove()
        b:Dispatch()
    end
end)

local function webImpact(pet, target)
    pet.components.pal_companion:RefreshOwner()
    local before = target.components.health.currenthealth
    local ok, dealt, deferred = skills.TriggerSkill(pet, "web_ambush", target)
    H.equal(ok, true) H.equal(dealt, 0) H.equal(deferred, true)
    H.equal(target.components.health.currenthealth, before)
    local shot = assert(pet.events.pal_projectile_launched)
    H.equal(shot.target, target) H.equal(shot.skill, "web_ambush")
    S.advance(shot.duration)
    S.runTasks(pet)
end

H.test("Supply: moving the second ingredient during withdrawal aborts without reclaiming it", function()
    local p, b = camp()
    local box, other = stock(p, b, "honey", 1), S.box(p, b)
    local holder = box.components.container
    assert(holder:GiveItem(S.item("honey", 1), 2))
    local moved
    box:ListenForEvent("itemlose", function(_, event)
        if moved then return end
        moved = holder:GetItemInSlot(3 - event.slot)
        assert(other.components.container:GiveItem(moved))
    end)
    H.equal(logistics.Spend(b, nil, {honey=2}), false)
    H.equal(items.Count(holder, "honey"), 1)
    H.equal(other.components.container:GetItemInSlot(1), moved)
    H.equal(moved.components.inventoryitem.owner, other)
end)

H.test("Supply: changing the same rule during withdrawal cannot consume the new authorization", function()
    local p, b = camp()
    local pet = S.pet("spider_warrior", p)
    local box = stock(p, b, "silk", 1)
    assert(supply.Configure(b, p, box, "adventure", "auto", 2))
    box:ListenForEvent("itemlose", function()
        assert(supply.Configure(b, p, box, "adventure", "manual", 1))
    end)
    local first, extra = enemy(p), enemy(p, 3)
    webImpact(pet, first)
    H.equal(first._pal_slow_until > GetTime(), true)
    H.equal(extra._pal_slow_until, nil)
    H.equal(items.Count(box.components.container, "silk"), 1)
    H.equal(supply.Snapshot(b, box).adventure.mode, "manual")
end)

H.test("Supply: cold breath cannot charge for a blocked primary when only a secondary took damage", function()
    local p, b = camp()
    local dog = S.pet("icehound", p, 12)
    local genes = dog.components.pal_genetics
    genes.growth.form = "frost_fang"
    assert(skills.SetMode(dog, "combat"))
    genes.skills = {"cold_breath"}
    local box = stock(p, b, "ice", 1)
    assert(supply.Configure(b, p, box, "adventure", "auto", 1))
    local first, side, behind = enemy(p, 2), enemy(p, 3), enemy(p, -1)
    first.components.combat.GetAttacked = function() return false end
    local ok, dealt = skills.TriggerSkill(dog, "cold_breath", first)
    assert(ok and dealt > 0 and side.components.health.currenthealth < 100)
    H.equal(behind._pal_slow_until, nil)
    H.equal(items.Count(box.components.container, "ice"), 1)
    H.equal(supply.Snapshot(b, box).adventure.left, 1)
end)

H.test("Supply: spa charges and awards cooperation only after effective healing", function()
    local p, b = camp()
    local bee = worker(p, b, "bee")
    local patient, w = worker(p, b, "rocky")
    local spa = facility(p, b, "pc_shadow_spa", "pal_rest", 2, 0)
    spa.components.pal_rest.spa, w.rest_target = true, spa
    local box = stock(p, b, "honey", 1)
    local health = patient.components.health
    local treat = require("palcraft/field_skills").Treat
    health:SetPercent(.3)
    local refill = function() health:SetPercent(1) end
    box:ListenForEvent("itemlose", refill)
    H.equal(treat(bee, patient, spa), false)
    H.equal(items.Count(box.components.container, "honey"), 1)
    H.equal(bee._pal_next_treat, nil)
    box:RemoveEventCallback("itemlose", refill)
    health:SetPercent(.3)
    local delta = health.DoDelta
    health.DoDelta = function() end
    H.equal(treat(bee, patient, spa), false)
    H.equal(items.Count(box.components.container, "honey"), 1)
    health.DoDelta = delta
    local ok, fraction = treat(bee, patient, spa)
    assert(ok and fraction > .3)
    H.near(fraction, health:GetPercent())
    H.equal(items.Count(box.components.container, "honey"), 0)
    H.equal(bee._pal_next_treat, GetTime()+10)
end)

H.test("Supply: a new guard reserve supersedes tentative adventure use, not a committed effect", function()
    local p, b = camp()
    local spider = S.pet("spider_warrior", p)
    local box = stock(p, b, "silk", 2)
    assert(supply.Configure(b, p, box, "adventure", "auto", 2))
    local stack = box.components.container.slots[1].components.stackable
    local get = stack.Get
    stack.Get = function(self, n)
        assert(supply.Configure(b, p, box, "guard", "auto", 2))
        return get(self, n)
    end
    local primary, extra = enemy(p), enemy(p, 3)
    webImpact(spider, primary)
    H.equal(primary._pal_slow_until > GetTime(), true)
    H.equal(extra._pal_slow_until, nil)
    H.equal(supply.Snapshot(b, box).adventure.left, 2)
    H.equal(items.Count(box.components.container, "silk"), 2)
    H.equal(logistics.Available(b, box, "silk"), 0)
end)

H.test("Supply: losing the post or switching to follower during a cast never transfers the charge", function()
    local p, b = camp()
    local post = facility(p, b, "pc_pal_bed", "pal_rest", 1)
    local dog, w = worker(p, b, "icehound", true, post)
    for _, kind in ipairs({ "lost_post", "follow" }) do
        local box = stock(p, b, "ice", 2)
        assert(supply.Configure(b, p, box, "guard", "auto", 1))
        assert(supply.Configure(b, p, box, "adventure", "auto", 1))
        local stack = box.components.container.slots[1].components.stackable
        local get = stack.Get
        stack.Get = function(self, n)
            if kind == "lost_post" then post:Remove() else assert(w:SetFollowOnly(true)) end
            return get(self, n)
        end
        local primary, extra = fire(1), fire(2)
        b:Dispatch()
        H.equal(supply.Burning(primary), false)
        H.equal(supply.Burning(extra), true)
        H.equal(supply.Snapshot(b, box).guard.left, 1)
        H.equal(supply.Snapshot(b, box).adventure.left, 1)
        H.equal(items.Count(box.components.container, "ice"), 2)
        extra:Remove()
        box:Remove()
        b:Dispatch()
        if kind == "lost_post" then assert(defense.Assign(b, p, dog, true)) end
    end
    H.equal(w.followonly, true)
    H.equal(dog._pal_defense, nil)
end)

H.test("Supply: immediate hit callbacks cannot reclassify a guard cast as adventure or vice versa", function()
    local p, b = camp()
    local pet, w = worker(p, b, "spider_warrior", true)
    -- Keep this enemy inside the four-unit impact area but outside the
    -- spider's independent four-unit passive tripwire while following.
    local box, first, extra = stock(p, b, "silk", 4), enemy(p), enemy(p, 5)
    assert(first:GetDistanceSqToInst(extra) <= 4^2 and pet:GetDistanceSqToInst(extra) > 4^2)
    b:Dispatch()
    assert(supply.Configure(b, p, box, "adventure", "auto", 2))
    pet:ListenForEvent("pal_skill_hit", function()
        if w.followonly then
            assert(w:SetFollowOnly(false, b.inst))
            assert(defense.Assign(b, p, pet, true))
            b:Dispatch()
        else
            assert(w:SetFollowOnly(true))
        end
    end)
    webImpact(pet, first)
    H.equal(w.followonly, true)
    H.equal(first._pal_slow_until > GetTime(), true)
    H.equal(extra._pal_slow_until, nil)
    H.equal(items.Count(box.components.container, "silk"), 4)
    H.equal(supply.Snapshot(b, box).adventure.left, 2)
    assert(supply.Configure(b, p, box, "guard", "auto", 2))
    S.advance(10)
    webImpact(pet, first)
    H.equal(w.followonly, false)
    H.equal(pet._pal_defense.kind, "intercept")
    H.equal(extra._pal_slow_until, nil)
    H.equal(items.Count(box.components.container, "silk"), 4)
    H.equal(supply.Snapshot(b, box).guard.left, 2)
end)

H.test("Supply: retreat during extraction cancels an adventure boost but not the successful basic hit", function()
    local p, b = camp()
    local spider = S.pet("spider_warrior", p)
    local box = stock(p, b, "silk", 1)
    assert(supply.Configure(b, p, box, "adventure", "manual", 1))
    local first, extra = enemy(p), enemy(p, 3)
    box:ListenForEvent("itemlose", function() assert(combat.ApplyOrder(p.userid, "retreat")) end)
    webImpact(spider, first)
    H.equal(spider.pal_combat_order.type, "retreat")
    H.equal(first._pal_slow_until > GetTime(), true)
    H.equal(extra._pal_slow_until, nil)
    H.equal(supply.Snapshot(b, box).adventure.mode, "manual")
    H.equal(items.Count(box.components.container, "silk"), 1)
end)

H.test("Supply: real adjacent fires cost one ice, single fire, controlled flames and repeated ticks are free", function()
    local p, b = camp()
    local dog = worker(p, b, "icehound", true)
    local box = stock(p, b, "ice", 5)
    assert(supply.Configure(b, p, box, "guard", "auto", 2))
    local hearth = fire(2)
    hearth:AddTag("campfire")
    b:Dispatch()
    H.equal(defense.Snapshot(b).active, false)
    local a = fire(1)
    b:Dispatch()
    H.equal(supply.Burning(a), false)
    H.equal(items.Count(box.components.container, "ice"), 5)
    local f1, f2, f3 = fire(1), fire(2), fire(3)
    b:Dispatch()
    H.equal(supply.Burning(f1) or supply.Burning(f2) or supply.Burning(f3), false)
    H.equal(items.Count(box.components.container, "ice"), 4)
    b:Dispatch()
    H.equal(dog._pal_defense, nil)
    H.equal(items.Count(box.components.container, "ice"), 4)
    H.equal(hearth:HasTag("fire"), true)
    H.equal(defense.Snapshot(b).summary:find("1", 1, true) ~= nil, true)
end)

local function healer(p, b, id)
    local bee = S.pet("bee", p, 12)
    bee.components.pal_genetics.growth.form = "holy_honey_healer"
    assert(bee.components.pal_worker:SetFollowOnly(false, b.inst))
    if id == "life_bloom" then
        H.equal(skills.Learn(bee, id), false)
        TheWorld.components.pal_society.boss_personal[p.userid] = { beequeen = { count = 1 } }
    end
    assert(skills.Learn(bee, id))
    assert(skills.SetPreset(bee, "adventure"))
    if not skills.IsEquipped(bee, id) then assert(skills.EquipSkill(bee, 1, id)) end
    assert(skills.SetPreset(bee, "camp"))
    assert(defense.Assign(b, p, bee, true))
    return bee
end

H.test("Supply: free first aid never touches private inventories, manual honey once, no overheal or replay", function()
    local p, b = camp()
    local bee = healer(p, b, "honey_aid")
    local box = stock(p, b, "honey", 4)
    p.components.inventory:GiveItem(S.item("honey", 8))
    local hp = p.components.health
    hp:SetPercent(0.1)
    enemy(p)
    b:Dispatch()
    H.equal(bee._pal_defense.kind, "aid")
    assert(skills.TriggerSkill(bee, "honey_aid"))
    local basic = hp.currenthealth
    H.equal(basic > 10, true)
    H.equal(items.Count(p.components.inventory, "honey"), 8)
    H.equal(items.Count(box.components.container, "honey"), 4)
    assert(supply.Configure(b, p, box, "guard", "manual", 2))
    S.advance(6)
    hp:SetPercent(0.97)
    assert(skills.TriggerSkill(bee, "honey_aid"))
    H.equal(items.Count(box.components.container, "honey"), 4)
    H.equal(supply.Snapshot(b, box).guard.mode, "manual")
    S.advance(6)
    hp:SetPercent(0.1)
    assert(skills.TriggerSkill(bee, "honey_aid"))
    H.equal(hp.currenthealth > basic, true)
    H.equal(supply.Snapshot(b, box).guard.mode, "off")
    H.equal(supply.Snapshot(b, box).guard.left, 1)
    H.equal(items.Count(box.components.container, "honey"), 3)
    H.equal(skills.TriggerSkill(bee, "honey_aid"), false)
    H.equal(supply.Enhance(bee, skills.Skills.honey_aid, nil, 0), false)
    S.advance(6)
    hp:SetPercent(0.1)
    assert(skills.TriggerSkill(bee, "honey_aid"))
    H.near(hp.currenthealth, basic)
    H.equal(items.Count(box.components.container, "honey"), 3)
end)

H.test("Supply: life bloom uses one full recipe for several injured allies or stays on basic healing", function()
    local p, b = camp()
    local q = S.player("KU_ally")
    b:SetMember(q.userid, true)
    local bee = healer(p, b, "life_bloom")
    local box = stock(p, b, "honey", 3)
    assert(supply.Configure(b, p, box, "guard", "auto", 4))
    p.components.health:SetPercent(0.1)
    q.components.health:SetPercent(0.15)
    enemy(p)
    b:Dispatch()
    assert(skills.TriggerSkill(bee, "life_bloom"))
    H.equal(items.Count(box.components.container, "honey"), 1)
    H.equal(p.components.health.currenthealth > 10 and q.components.health.currenthealth > 15, true)
    H.equal(supply.Snapshot(b, box).guard.left, 2)
    S.advance(16)
    S.runTasks(p)
    S.runTasks(q)
    p.components.health:SetPercent(0.1)
    assert(skills.TriggerSkill(bee, "life_bloom"))
    H.near(p.components.health.currenthealth, 10)
    S.advance(6)
    S.runTasks(p)
    H.equal(p.components.health.currenthealth > 10, true)
    H.equal(items.Count(box.components.container, "honey"), 1)
end)

local function bloomParty()
    local p, b = camp()
    local box = stock(p, b, "honey", 8)
    p.pal_boss_progress = { beequeen = true }
    local function trained()
        local bee = S.pet("bee", p, 5)
        bee.components.pal_genetics.career.aptitude_offset = 0
        assert(skills.SetMode(bee, "combat"))
        assert(skills.Learn(bee, "life_bloom"))
        assert(skills.EquipSkill(bee, 1, "life_bloom"))
        return bee
    end
    local first, second = trained(), trained()
    p.components.health:SetPercent(.1)
    return p, b, box, first, second
end

H.test("Supply: a running bloom blocks duplicate casts before cooldown and honey, then expires", function()
    local p, b, box, first, second = bloomParty()
    assert(supply.Configure(b, p, box, "adventure", "auto", 8))
    assert(skills.TriggerSkill(first, "life_bloom"))
    H.equal(items.Count(box.components.container, "honey"), 6)
    H.near(p.components.health:GetPercent(), .2)
    H.equal(skills.TriggerSkill(second, "life_bloom"), false)
    H.equal(second.components.pal_genetics.skill_cooldowns.life_bloom, nil)
    H.equal(items.Count(box.components.container, "honey"), 6)
    S.advance(6)
    S.runTasks(p)
    H.near(p.components.health:GetPercent(), .5)
    assert(skills.TriggerSkill(second, "life_bloom"))
    H.equal(items.Count(box.components.container, "honey"), 4)
    S.advance(6)
    S.runTasks(p)
    H.near(p.components.health:GetPercent(), .9)
end)

H.test("Supply: partial bloom overlap cannot boost another caster's injured patient", function()
    local p, b, box, first, second = bloomParty()
    assert(skills.TriggerSkill(first, "life_bloom"))
    local newcomer = S.pet("pigman", p)
    newcomer.components.health:SetPercent(.75)
    assert(supply.Configure(b, p, box, "adventure", "manual", 2))
    assert(skills.TriggerSkill(second, "life_bloom"))
    H.equal(items.Count(box.components.container, "honey"), 8)
    H.equal(supply.Snapshot(b, box).adventure.mode, "manual")
    H.near(p.components.health:GetPercent(), .1)
    S.advance(6)
    S.runTasks(p)
    S.runTasks(newcomer)
    H.near(p.components.health:GetPercent(), .4)
    H.near(newcomer.components.health:GetPercent(), 1)
end)

H.test("Defense: medic support prioritizes the three most injured allies and excludes outsiders", function()
    local p, b = camp()
    local outsider = S.player("KU_outsider")
    outsider.components.health:SetPercent(0.05)
    local bee = healer(p, b, "life_bloom")
    local patients = {}
    for i = 1, 5 do
        patients[i] = worker(p, b, "mole")
        patients[i].components.health:SetPercent(i / 10)
    end
    enemy(p)
    b:Dispatch()
    local group = combat.Allies(bee, 4)
    H.equal(#group, 3)
    for i = 1, 3 do H.equal(group[i], patients[i]) end
end)

H.test("Defense: three active blooms do not displace a fourth eligible patient", function()
    local p, b = camp()
    local bee = healer(p, b, "life_bloom")
    local patients = {}
    for i = 1, 4 do
        patients[i] = worker(p, b, "mole")
        patients[i].components.health:SetPercent(i / 10)
    end
    enemy(p)
    b:Dispatch()
    H.equal(bee._pal_defense.kind, "aid")
    local bloom = skills.Skills.life_bloom
    local first = S.pet("bee", p, 5)
    combat.Support(first, bloom, { patients[1], patients[2], patients[3] })
    local targets = assert(combat.SupportTargets(bee, bloom))
    H.equal(#targets, 1)
    H.equal(targets[1], patients[4])
    assert(skills.TriggerSkill(bee, bloom.id))
    H.equal(patients[4]._pal_hot_until[bloom.id], GetTime() + bloom.duration)
    H.equal(combat.SupportTargets(bee, bloom), nil)
end)

H.test("Supply: extra web requires a successful hit and a second legal controllable foe", function()
    local p, b = camp()
    local spider = worker(p, b, "spider_warrior", true)
    local box = stock(p, b, "silk", 4)
    assert(supply.Configure(b, p, box, "guard", "auto", 3))
    local target, bystander = enemy(p), enemy(nil)
    b:Dispatch()
    webImpact(spider, target)
    H.equal(items.Count(box.components.container, "silk"), 4)
    H.equal(bystander._pal_slow_until, nil)
    local second = enemy(p, 3)
    S.advance(10)
    b:Dispatch()
    local hit = target.components.combat.GetAttacked
    target.components.combat.GetAttacked = function() return true end
    webImpact(spider, target)
    H.equal(items.Count(box.components.container, "silk"), 4)
    H.equal(second._pal_slow_until, nil)
    target.components.combat.GetAttacked = hit
    S.advance(10)
    webImpact(spider, target)
    H.equal(items.Count(box.components.container, "silk"), 3)
    H.equal(second._pal_slow_until > GetTime(), true)
    H.equal(bystander._pal_slow_until, nil)
    H.equal(supply.Snapshot(b, box).guard.left, 2)
end)

H.test("Supply: guard and adventure permissions are independent and never withdraw across distance", function()
    local p, b = camp()
    local spider = S.pet("spider_warrior", p)
    local box = stock(p, b, "silk", 5)
    local target, second = enemy(p), enemy(p, 3)
    assert(supply.Configure(b, p, box, "guard", "auto", 2))
    webImpact(spider, target)
    H.equal(items.Count(box.components.container, "silk"), 5)
    assert(supply.Configure(b, p, box, "adventure", "auto", 3))
    box.x = 20
    S.advance(10)
    webImpact(spider, target)
    H.equal(items.Count(box.components.container, "silk"), 5)
    box.x = 0
    S.advance(10)
    webImpact(spider, target)
    H.equal(items.Count(box.components.container, "silk"), 4)
    H.equal(second._pal_slow_until > GetTime(), true)
    H.equal(supply.Snapshot(b, box).adventure.left, 2)
    H.equal(supply.Snapshot(b, box).guard.left, 2)
end)

H.test("Supply: enemy re-entry, policy toggles, storage reload and guard rotation never reset allowances", function()
    local p, b = camp()
    local spider = worker(p, b, "spider_warrior", true)
    local box = stock(p, b, "silk", 8)
    local storage = box.components.pal_storage_owner
    local target, second = enemy(p), enemy(p, 3)
    assert(supply.Configure(b, p, box, "guard", "auto", 1))
    b:Dispatch()
    webImpact(spider, target)
    assert(defense.Assign(b, p, spider, false))
    local reserve = worker(p, b, "spider_warrior", true)
    target.x, second.x = b.radius + 2, b.radius + 4
    b:Dispatch()
    assert(supply.Configure(b, p, box, "guard", "off", 1))
    assert(supply.Configure(b, p, box, "guard", "auto", 1))
    assert(supply.Configure(b, p, box, "adventure", "manual", 1))
    local rules, summary = storage:OnSave(), b:OnSave()
    storage:OnLoad(rules)
    defense.Load(b, summary.defense)
    target._pal_alert_id, second._pal_alert_id = nil, nil
    defense.Rebind(b, { [target.GUID] = { entity = target }, [second.GUID] = { entity = second } })
    H.equal(supply.Snapshot(b, box).adventure.mode, "off")
    H.equal(supply.Snapshot(b, box).guard.left, 0)
    S.advance(100)
    target.x, second.x = 2, 3
    b:Dispatch()
    webImpact(reserve, target)
    H.equal(items.Count(box.components.container, "silk"), 7)
    target:Remove()
    second:Remove()
    b:Dispatch()
    S.advance(100)
    local fresh, extra = enemy(p), enemy(p, 3)
    b:Dispatch()
    webImpact(reserve, fresh)
    H.equal(items.Count(box.components.container, "silk"), 6)
    fresh:Remove()
    extra:Remove()
    b:Dispatch()
    S.advance(100)
    local next_target = enemy(p)
    enemy(p, 3)
    b:Dispatch()
    H.equal(supply.Snapshot(b, box).guard.rolling_left, 0)
    webImpact(reserve, next_target)
    H.equal(items.Count(box.components.container, "silk"), 6)
end)

H.test("Supply: a new ignition after a quiet period is distinct; repeated scans without a fire are free", function()
    local p, b = camp()
    worker(p, b, "icehound", true)
    local box = stock(p, b, "ice", 4)
    assert(supply.Configure(b, p, box, "guard", "auto", 1))
    local a, extra = fire(1), fire(2)
    b:Dispatch()
    b:Dispatch()
    S.advance(100)
    b:Dispatch()
    H.equal(items.Count(box.components.container, "ice"), 3)
    a:AddTag("fire")
    extra:AddTag("fire")
    b:Dispatch()
    H.equal(items.Count(box.components.container, "ice"), 2)
    H.equal(supply.Snapshot(b, box).guard.rolling_left, 0)
end)

H.test("Supply: if a teammate resolves the extra fire during extraction, return the real item", function()
    local p, b = camp()
    worker(p, b, "icehound", true)
    local box, a, other = stock(p, b, "ice", 2), fire(1), fire(2)
    local stack = box.components.container.slots[1].components.stackable
    local get = stack.Get
    stack.Get = function(self, n)
        other.components.burnable:Extinguish()
        return get(self, n)
    end
    assert(supply.Configure(b, p, box, "guard", "auto", 1))
    b:Dispatch()
    H.equal(supply.Burning(a) or supply.Burning(other), false)
    H.equal(items.Count(box.components.container, "ice"), 2)
    H.equal(supply.Snapshot(b, box).guard.left, 1)
end)

H.test("Supply: dismantling a box mid-cast keeps the item in transit through save/load, never in a teammate's box", function()
    local p, b = camp()
    local owner = S.player("KU_quartermaster")
    b:SetMember(owner.userid, true)
    worker(p, b, "icehound", true)
    local box, other = stock(owner, b, "ice", 1), S.box(p, b)
    local a, extra = fire(1), fire(2)
    box:ListenForEvent("itemlose", function() box:Remove() end)
    assert(supply.Configure(b, owner, box, "guard", "auto", 2))
    b:Dispatch()
    H.equal(supply.Burning(a), false)
    H.equal(supply.Burning(extra), true)
    H.equal(items.Count(other.components.container, "ice"), 0)
    H.equal(#b.battle_returns, 1)
    H.equal(defense.Snapshot(b).summary:find("退回受阻", 1, true) ~= nil, true)
    local saved = b:OnSave()
    b.battle_returns = nil
    supply.LoadReturns(b, saved.battle_returns)
    supply.RetryReturns(b)
    H.equal(#b.battle_returns, 1)
    local replacement = S.box(owner, b)
    replacement.components.pal_storage_owner.filter = "wood"
    supply.RetryReturns(b)
    H.equal(#b.battle_returns, 1)
    replacement.components.pal_storage_owner.filter = "ore"
    replacement.components.container.full = true
    supply.RetryReturns(b)
    H.equal(#b.battle_returns, 1)
    replacement.components.container.full = nil
    supply.RetryReturns(b)
    supply.RetryReturns(b)
    H.equal(b.battle_returns, nil)
    H.equal(items.Count(replacement.components.container, "ice"), 1)
    H.equal(items.Count(other.components.container, "ice"), 0)
end)

H.test("Supply: leaving a camp revokes both uses, rejoining does not renew them or reset the ledger", function()
    local p, b = camp()
    local owner = S.player("KU_quartermaster")
    b:SetMember(owner.userid, true)
    worker(p, b, "icehound", true)
    local box = stock(owner, b, "ice", 4)
    assert(supply.Configure(b, owner, box, "guard", "auto", 2))
    assert(supply.Configure(b, owner, box, "adventure", "manual", 2))
    fire(1)
    fire(2)
    b:Dispatch()
    H.equal(items.Count(box.components.container, "ice"), 3)
    b:SetMember(owner.userid, false)
    b:SetMember(owner.userid, true)
    H.equal(supply.Snapshot(b, box).guard.mode, "off")
    H.equal(supply.Snapshot(b, box).adventure.mode, "off")
    assert(supply.Configure(b, owner, box, "guard", "auto", 2))
    H.equal(supply.Snapshot(b, box).guard.left, 1)
    local stack = box.components.container.slots[1].components.stackable
    local get = stack.Get
    stack.Get = function(self, n)
        assert(supply.Configure(b, owner, box, "guard", "off", 2))
        return get(self, n)
    end
    fire(1)
    local extra = fire(2)
    b:Dispatch()
    H.equal(supply.Burning(extra), true)
    H.equal(items.Count(box.components.container, "ice"), 3)
    H.equal(supply.Snapshot(b, box).guard.left, 1)
end)

H.test("Defense: activity RPC only addresses current members and emits one alarm and one clear", function()
    local p, b = camp()
    local guest, stranger = S.player("KU_guest"), S.player("KU_outside")
    b:SetMember(guest.userid, true)
    local activity = require("palcraft/activity_log")
    local old, send = CLIENT_MOD_RPC, SendModRPCToClient
    local messages = {}
    activity.Install({ modname = "palcraft", AddClientModRPCHandler = function() end })
    CLIENT_MOD_RPC = { palcraft = { PC_ACTIVITY = "activity" } }
    SendModRPCToClient = function(rpc, owner, id, name, kind, text, day, x, z, seq, count, guid)
        messages[#messages + 1] = { owner = owner, id = id, kind = kind, guid = guid }
    end
    local threat = enemy(p)
    b:Dispatch()
    b:Dispatch()
    b:SetMember(guest.userid, false)
    threat:Remove()
    b:Dispatch()
    b:Dispatch()
    local rejected = activity.Defense(b, stranger, "unrelated", true)
    CLIENT_MOD_RPC, SendModRPCToClient = old, send
    H.equal(rejected, false)
    H.equal(#messages, 3)
    H.equal(messages[1].owner, p.userid)
    H.equal(messages[1].id, b.id)
    H.equal(messages[1].guid, b.inst.GUID)
    H.equal(messages[1].kind, "camp_alarm")
    H.equal(messages[2].owner, guest.userid)
    H.equal(messages[3].owner, p.userid)
    H.equal(messages[3].kind, "camp_clear")
end)

H.test("Defense: camp alerts respect DND, have no follower controls and only clear their own toast", function()
    require("ui_support")()
    local log = require("widgets/pceventlog")()
    local alarm = { id = "base_a", text = "threat", kind = "camp_alarm" }
    local clear = { id = "base_a", text = "safe", kind = "camp_clear" }
    local function visible(node, label)
        if node.text == label then return true end
        for child in pairs(node.children or {}) do if visible(child, label) then return true end end
        return false
    end
    log.mode = "urgent"
    log:Push(alarm)
    H.equal(log.toast, alarm)
    H.equal(visible(log, "撤回"), false)
    log:Expand(true)
    H.equal(visible(log, "静"), false)
    H.equal(visible(log, "撤回"), false)
    log:Expand(false)
    log:Push({ id = "base_b", text = "different", kind = "camp_clear" })
    H.equal(log.toast, alarm)
    log:Push(clear)
    H.equal(log.toast, nil)
    log.mode = "silent"
    log:Push(alarm)
    H.equal(log.toast, nil)
    log.mode = "normal"
    local hit = { id = "owned", text = "attack", kind = "hit" }
    log:Push(hit)
    H.equal(visible(log, "撤回"), true)
    log:Push(clear)
    H.equal(log.toast, hit)
end)
