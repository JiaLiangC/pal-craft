local H, S = require("harness"), require("support")
local jobs = require("palcraft/camp_jobs")
local resources = require("palcraft/camp_resources")
local planning = require("palcraft/production_plan")
local orders = require("palcraft/production_ledger")

local function line(report, prefab)
    for _, row in ipairs(report.rows) do if row.id == prefab then return row end end
    error("missing quote for " .. prefab)
end

H.test("Planning: a batch in transit replaces its promise without releasing speculative work", function()
    local recipes = { boards = { cost = { log = 4 } } }
    local goods = { log = { stock = 30, transit = 10, pending = 15 } }
    local function quote() return planning.Resolve({boards=20}, goods, recipes) end
    H.equal(line(quote(), "boards").ready, 7)
    H.equal(line(quote(), "log").need, 25)
    goods.boards, goods.log.stock = { stock=7 }, 2
    H.equal(line(quote(), "log").need, 25)
    goods.log.pending, goods.log.transit = 0, 22
    H.equal(line(quote(), "log").need, 28)
    goods.log.stock, goods.log.transit = 7, 17
    H.equal(line(quote(), "log").need, 28)
end)

H.test("Planning: two recipes cannot spend one berry stack; round each batch only once", function()
    local goods = { berries={stock=6}, seeds={stock=6}, smallmeat={stock=1} }
    local quote = planning.Resolve({meatballs=1,pc_pal_ration=5}, goods)
    H.equal(line(quote,"meatballs").ready, 1)
    H.equal(line(quote,"pc_pal_ration").batches, 2)
    H.equal(line(quote,"pc_pal_ration").ready, 1)
    H.equal(line(quote,"berries").target, 9)
    H.equal(line(quote,"berries").need, 3)
    H.equal(goods.berries.stock, 6)
    local nested = planning.Resolve({left=1,right=1}, {}, {
        left={cost={sheet=1}}, right={cost={sheet=2}}, sheet={batch=3,cost={grass=4}},
    })
    H.equal(line(nested,"grass").need, 4)
    H.equal(line(nested,"sheet").batches, 1)
end)

H.test("Planning: cycles and locks block only their branch; physical stock breaks a cycle", function()
    local recipes = { a={cost={b=1}}, b={cost={a=1}}, c={cost={wood=1}}, d={locked=true} }
    local quote = planning.Resolve({a=1,c=1,d=1}, {wood={stock=1}}, recipes)
    assert(line(quote,"a").block and line(quote,"b").block and line(quote,"d").block)
    H.equal(line(quote,"c").ready, 1)
    H.equal(line(planning.Resolve({a=1},{b={stock=1}},recipes),"a").ready, 1)
end)

local function member(p, base, species)
    local pet = S.pet(species, p)
    local w = pet.components.pal_worker
    w.followonly, w.base = false, base.inst
    base.workers[pet] = true
    return pet, w
end

H.test("Forestry: a locked cone cannot starve ground pickup or block the next round after unlock", function()
    local p = S.player()
    local _, base = S.base(p)
    local pig, worker = member(p,base,"pigman")
    local box, cone = S.box(p,base), S.item("pinecone")
    cone.components.deployable = {}
    assert(box.components.container:GiveItem(cone))
    cone.components.inventoryitem.islockedinslot = true
    local tree, log = S.entity("evergreen",3), S.item("log")
    tree:AddTag("tree")
    tree:AddComponent("workable")
    tree.components.growable = {stage=3}
    tree.components.workable:SetWorkAction(ACTIONS.CHOP)
    tree.components.workable:SetWorkLeft(10)
    worker.plan, base.replant = {role="chop"}, true
    base.candidates = {tree,log,box}
    H.equal(base:JobFor(pig).target,log)
    log:Remove()
    H.equal(base:JobFor(pig),nil)
    cone.components.inventoryitem.islockedinslot = false
    H.equal(base:JobFor(pig).target,tree)
    H.equal(cone.components.inventoryitem.owner,box)
end)

H.test("Restock: only the issuer can edit a standing target, stale callbacks and revoked memberships cannot resume it", function()
    local p, other = S.player(), S.player("KU_other")
    local _, base = S.base(p)
    assert(base:SetMember(other.userid,true))
    local version = orders.Snapshot(base,p).revision
    local ok, _, id = orders.Set(base,other,"log",12,version)
    assert(ok and id)
    H.equal(base:ProductRoom("log"),12)
    H.equal(orders.Set(base,other,"log",30,version,id),false)
    local snap = orders.Snapshot(base,p)
    H.equal(snap.orders[1].can_edit,false)
    H.equal(orders.Set(base,p,"log",30,snap.revision,id),false)
    H.equal(orders.Set(base,other,"log",0,snap.revision),false)
    local old = orders.Token(base,"log")
    assert(orders.Set(base,other,"log",30,snap.revision,id))
    H.equal(orders.Snapshot(base,other).orders[1].id,id)
    H.equal(orders.Valid(base,"log",old),false)
    local live = orders.Token(base,"log")
    assert(orders.Set(base,p,"silk",5,orders.Snapshot(base,p).revision))
    assert(orders.Valid(base,"log",live))
    assert(base:SetMember(other.userid,false))
    H.equal(orders.Valid(base,"log",live),false)
    H.equal(orders.Snapshot(base,other),nil)
    H.equal(orders.Snapshot(base,p).orders[1].state,"待手动")
    H.equal(base:ProductRoom("log"),80)
end)

H.test("Restock: a pre-order ticket cannot borrow the first mandate, and a no-op does not revoke it", function()
    local p = S.player()
    local _, base = S.base(p)
    local _, w = member(p,base,"pigman")
    local old = {kind="chop",production_base=base.id,production_goal="log",target=S.entity("evergreen")}
    w.job = old
    assert(orders.CurrentJob(base,old))
    local ok, _, id = orders.Set(base,p,"log",12,1)
    assert(ok and id)
    H.equal(w.job,nil)
    H.equal(orders.CurrentJob(base,old),false)
    local ticket = {kind="chop",production_base=base.id,production_goal="log",
                    production_token=orders.Token(base,"log"),target=old.target}
    w.job = ticket
    assert(orders.Set(base,p,"log",12,2,id))
    H.equal(base.production_ledger.revision,2)
    H.equal(w.job,ticket)
    assert(orders.CurrentJob(base,ticket))
    assert(orders.Set(base,p,"log",0,2,id))
    H.equal(w.job,nil)
    H.equal(orders.CurrentJob(base,ticket),false)
end)

H.test("Restock: receipt from the same building is re-read after loading or ownership change", function()
    local p = S.player()
    local _, base = S.base(p)
    local box = S.box(p,base)
    local honey = S.item("honey",8)
    assert(box.components.container:GiveItem(honey))
    base.candidates = {box}
    local policy = box.components.pal_storage_owner
    policy.reserve = 2
    assert(require("palcraft/battle_supply").Configure(base,p,box,"guard","auto",2))
    local ok, _, id = orders.Set(base,p,"honey",5,1)
    assert(ok and id)
    H.equal(base:ProductRoom("honey"),1)
    local saved = base:OnSave()
    saved.production_ledger.orders.honey.pending = 100
    orders.Load(base,saved.production_ledger)
    local entry = orders.Snapshot(base,p).orders[1]
    H.equal(entry.id,id)
    H.equal(entry.stock,4)
    H.equal(entry.pending,0)
    H.equal(entry.need,1)
    policy.owner = "other"
    H.equal(orders.Snapshot(base,p).orders[1].need,5)
    policy.owner = p.userid
    assert(require("palcraft/battle_supply").Configure(base,p,box,"guard","off",2))
    H.equal(orders.Snapshot(base,p).orders[1].need,0)
    H.equal(require("palcraft/logistics").Quantity(honey),8)
    assert(orders.Set(base,p,"honey",0,2,id))
    H.equal(#orders.Snapshot(base,p).orders,0)
    H.equal(orders.Set(base,p,"honey",1,3,id),false)
end)

H.test("Planting: locked seeds cannot borrow a different stack's withdrawal permission", function()
    local p = S.player()
    local _, base = S.base(p)
    local box = S.box(p,base)
    base.candidates = {box}
    local locked, free = S.item("seeds"), S.item("seeds")
    locked.components.farmplantable, free.components.farmplantable = {}, {}
    locked.components.inventoryitem.islockedinslot = true
    assert(box.components.container:GiveItem(locked,1))
    H.equal(base:SeedSource(),nil)
    assert(box.components.container:GiveItem(S.item("seeds"),2))
    assert(box.components.container:GiveItem(free,3))
    H.equal(base:TakeSeed(box),free)
    H.equal(box.components.container:GetItemInSlot(1),locked)
    H.equal(base:TakeSeed(box),nil)
end)

H.test("Restock: the active seed reserve and a ration batch share one net material balance", function()
    local p = S.player()
    local _, base = S.base(p)
    local box = S.box(p,base)
    base.candidates = {box}
    assert(box.components.container:GiveItem(S.item("berries",3)))
    base.production_targets.seeds = 3
    assert(orders.Set(base,p,"pc_pal_ration",4,1))
    H.equal(line(planning.Snapshot(base),"seeds").need,6)
    H.equal(line(planning.Orders(base),"seeds").need,6)
    H.equal(base.production_active.seeds,nil)
    H.equal(base:ProductRoom("seeds"),6)
    assert(box.components.container:GiveItem(S.item("seeds",2)))
    H.equal(base:ProductRoom("seeds"),4)
    H.equal(line(planning.Orders(base),"pc_pal_ration").ready,0)
    base.production_targets.seeds=0
    H.equal(base:ProductRoom("seeds"),0)
end)

H.test("Restock: expiring meals do not hide the fresh batch from its ingredient orders", function()
    local p = S.player()
    local _, base = S.base(p)
    local box, lot = S.box(p,base), S.item("meatballs",10)
    lot.components.perishable = { GetPercent=function() return .15 end }
    assert(box.components.container:GiveItem(lot))
    base.candidates = {box}
    assert(orders.Set(base,p,"meatballs",10,1))
    H.equal(orders.Snapshot(base,p).orders[1].need,3)
    H.equal(base:ProductRoom("berries"),9)
    H.equal(base:ProductRoom("meatballs"),3)
    H.equal(base.production_active.meatballs,nil)
end)

H.test("Restock: active ingredient claims change with partial deliveries and new recipe totals", function()
    local p = S.player()
    local _, base = S.base(p)
    local box, fruit = S.box(p,base), S.item("berries",3)
    assert(box.components.container:GiveItem(fruit))
    base.candidates = {box}
    local ok, _, id = orders.Set(base,p,"meatballs",1,1)
    assert(ok and id)
    local old = orders.Token(base,"berries")
    assert(orders.Set(base,p,"pc_pal_ration",5,2))
    H.equal(orders.Valid(base,"berries",old),false)
    H.equal(base:ProductRoom("berries"),6)
    H.equal(base:ProductRoom("seeds"),6)
    local pet, worker = member(p,base,"rabbit")
    local pid = pet.components.pal_genetics.id
    local lot = S.item("berries",2)
    assert(pet.components.inventory:GiveItem(lot))
    lot._alife_route = pid
    worker.job = {kind="gather",production_goal="berries",production_base=base.id,target=S.entity("berrybush"),
        production_token=orders.Token(base,"berries")}
    H.equal(jobs.Room(jobs.Open(base),base,"berries"),4)
    base.alife_agents[pid] = {escrow={item_id="berries",count=2}}
    H.equal(base:ProductRoom("berries"),4)
    worker.virtual = true
    H.equal(base:ProductRoom("berries"),4)
    worker.virtual,base.alife_agents[pid] = nil,nil
    assert(orders.Set(base,p,"meatballs",0,3,id))
    H.equal(worker.job,nil)
    H.equal(base:ProductRoom("berries"),1)
    H.equal(pet.components.inventory:GetItemSlot(lot) ~= nil,true)
    H.equal(fruit.components.stackable:StackSize(),3)
end)

H.test("Restock: prepared fish cannot fill the live-fish quota in transit or escrow", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p,base,"otter")
    local fish = S.item("fish")
    local id = pet.components.pal_genetics.id
    assert(pet.components.inventory:GiveItem(fish))
    fish._alife_route = id
    H.equal(base:ProductRoom("fish"),8)
    w.virtual = true
    base.alife_agents[id] = {escrow={item_id="fish",count=1}}
    H.equal(base:ProductRoom("fish"),8)
    base.alife_agents[id].escrow.item_id = "pondfish"
    H.equal(base:ProductRoom("fish"),7)
end)

H.test("Restock: field and offscreen fishing keep the selected bin even when a closer one is open", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p,base,"otter")
    local near, selected = S.box(p,base,"fish_box",1), S.box(p,base,"fish_box",5)
    local pond = S.entity("pond",3)
    pond.components.fishable = {fishleft=2,HookFish=function() return "pondfish" end}
    base.candidates = {near,selected,pond}
    local id = require("palcraft/logistics").ID(selected)
    w.plan, w.route_open = {role="fish",destination=id},true
    local rod = S.item("fishingrod",false)
    rod.components.fishingrod = {}
    rod.components.finiteuses = {GetUses=function() return 2 end}
    assert(pet.components.inventory:GiveItem(rod))
    w.work_tool = rod
    local live = S.item("pondfish")
    H.equal(base:StorageFor(live,pet),selected)
    H.equal(base:FishStorage("pondfish",nil,pet),selected)
    H.equal(base:BuildOffscreenRoutes()[1].destination,id)
    selected.components.pal_storage_owner.auto = false
    H.equal(base:StorageFor(live,pet),nil)
    H.equal(base:FishStorage("pondfish",nil,pet),nil)
    H.equal(#base:BuildOffscreenRoutes(),0)
    w.plan.destination = ""
    H.equal(base:StorageFor(live,pet),near)
end)

H.test("Restock: valid honey work prevents a second booking, cancellation leaves real stock intact", function()
    local p = S.player()
    local _, base = S.base(p)
    local hives = { S.entity("beebox",2), S.entity("beebox",4) }
    for _, hive in ipairs(hives) do
        hive:AddTag("beebox")
        hive.components.harvestable = { product="honey", produce=1, CanBeHarvested=function() return true end }
    end
    base.candidates = {hives[1],hives[2],S.box(p,base)}
    local a, wa = member(p,base,"bee")
    local b, wb = member(p,base,"bee")
    local ok, _, id = orders.Set(base,p,"honey",1,1)
    assert(ok and id)
    jobs.Dispatch(base,{[a]=wa,[b]=wb})
    H.equal((wa.job and 1 or 0)+(wb.job and 1 or 0),1)
    H.equal(orders.Snapshot(base,p).orders[1].pending,1)
    local hive = (wa.job or wb.job).target
    hive.components.harvestable.CanBeHarvested = function() return false end
    H.equal(orders.Snapshot(base,p).orders[1].pending,0)
    H.equal(orders.Snapshot(base,p).orders[1].need,1)
    assert(orders.Set(base,p,"honey",0,2,id))
    assert(not wa.job and not wb.job)
    H.equal(require("palcraft/logistics").Stock(base,"honey"),0)
end)

local function bush(x)
    local plant = S.entity("sapling", x)
    plant.components.pickable = { CanBePicked = function() return true end }
    return plant
end

H.test("Dispatch: an empty seed search is shared across plots, not across rounds", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet = member(p,base,"grassgekko")
    for i=1,8 do base.candidates[i]=S.entity("farm_soil",i) end
    local queries = 0
    function base:SeedSource() queries=queries+1 end
    H.equal(base:JobFor(pet),nil)
    H.equal(queries,1)
    H.equal(base:JobFor(pet),nil)
    H.equal(queries,2)
end)

H.test("Planning: two kitchens share only real unreserved ingredients and release on cancellation", function()
    local p = S.player()
    local _, base = S.base(p)
    local box = S.box(p, base)
    assert(box.components.container:GiveItem(S.item("berries", 4)))
    assert(box.components.container:GiveItem(S.item("smallmeat", 2)))
    box.components.pal_storage_owner.reserve = 1
    local pot = S.entity("cookpot")
    pot:AddComponent("container")
    pot.components.stewer = { IsCooking = function(self) return self.busy end }
    base.candidates = { box, pot }
    local pet, w = member(p, base, "firehound")
    local before = planning.Snapshot(base, {meatballs=3})
    H.equal(line(before, "meatballs").ready, 1)
    H.equal(line(before, "berries").need, 6)
    H.equal(base.production_active.meatballs, nil)
    H.equal(jobs.Room(jobs.Open(base), base, "meatballs"), 1)
    w.job = {kind="kindle", production_base=base.id, production_goal="meatballs", target=pot}
    H.equal(jobs.Room(jobs.Open(base), base, "meatballs"), 0)
    local booked = planning.Snapshot(base, {meatballs=3})
    H.equal(line(booked, "meatballs").pending, 1)
    H.equal(line(booked, "berries").need, 6)
    box.components.pal_storage_owner.auto = false
    H.equal(line(planning.Snapshot(base, {meatballs=3}), "meatballs").pending, 0)
    box.components.pal_storage_owner.auto, w.job = true, nil
    H.equal(jobs.Room(jobs.Open(base), base, "meatballs"), 1)
    pet.components.pal_genetics.career.work_preferences = { kindle="blocked" }
    H.equal(base:CanUseFacility(pet,pot,"kindle"), false)
    H.equal(base:CanUseFacility(pet,box,"deliver"), true)
end)

H.test("Camp: shared index follows item visibility, target removal and replacement scans", function()
    local p = S.player()
    local _, base = S.base(p)
    local _, worker = member(p, base, "rabbit")
    local plant, wood = bush(1), S.item("log")
    base.candidates = { plant, wood }
    local function candidates(role) return resources.Candidates(base, nil, worker, role) end
    H.equal(candidates("gather")[plant], true)
    H.equal(candidates("gather")[wood], nil)
    H.equal(candidates("haul")[wood], true)
    wood:PushEvent("enterlimbo")
    H.equal(candidates("haul")[wood], nil)
    wood:PushEvent("exitlimbo")
    H.equal(candidates("haul")[wood], true)
    plant:Remove()
    H.equal(candidates("auto")[plant], nil)
    base.candidates = { bush(2) }
    H.equal(candidates("auto")[wood], nil)
    wood:PushEvent("exitlimbo")
    H.equal(candidates("auto")[wood], nil)
    resources.Clear(base)
    H.equal(base.resource_index, nil)
end)

H.test("Camp: a hammerable hive remains an apiary, but a revoked hive cannot be harvested", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p, base, "bee")
    local hive = S.entity("beebox", 1)
    hive:AddTag("beebox")
    hive:AddComponent("workable")
    hive.components.workable:SetWorkAction(ACTIONS.HAMMER or {})
    hive.components.workable:SetWorkLeft(4)
    hive:AddComponent("pal_storage_owner")
    hive.components.pal_storage_owner.owner = p.userid
    local harvests = 0
    hive.components.harvestable = {
        CanBeHarvested = function() return true end,
        Harvest = function() harvests = harvests + 1 end,
    }
    base.candidates = { hive }
    jobs.Dispatch(base, { [pet] = w })
    H.equal(w.job.kind, "apiary")
    hive.components.pal_storage_owner.owner = "outsider"
    H.equal(w:Complete(), false)
    H.equal(base.reservations[hive], nil)
    H.equal(base:JobFor(pet), nil)
    H.equal(harvests, 0)
    hive.components.pal_storage_owner.owner = p.userid
    jobs.Dispatch(base, { [pet] = w })
    assert(w:Complete())
    H.equal(harvests, 1)
    H.equal(hive.components.workable:GetWorkLeft(), 4)
end)

H.test("Camp: no contribution for zero work; a synchronous replacement cannot be completed by the old hit", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p, base, "rocky")
    local function mine()
        local target = S.entity("rock1", 1)
        target:AddComponent("workable")
        target.components.workable:SetWorkAction(ACTIONS.MINE)
        target.components.workable:SetWorkLeft(10)
        return { kind = "mine", target = target, field = true }
    end
    local blocked, first, nextJob = mine(), mine(), mine()
    blocked.target.components.workable.WorkedBy = function() end
    assert(w:Assign(blocked))
    H.equal(w:Complete(), false)
    H.equal(pet.events and pet.events.pal_work_completed, nil)
    local nested
    first.target.components.workable:SetOnWorkCallback(function()
        assert(w:Assign(nextJob))
        nested = w:Complete()
    end)
    assert(w:Assign(first))
    assert(w:Complete())
    H.equal(nested, false)
    H.equal(w.job, nextJob)
    H.equal(nextJob.target.components.workable:GetWorkLeft(), 10)
    assert(w:Complete())
    H.equal(nextJob.target.components.workable:GetWorkLeft(), 10 - w:Level("mine"))
end)

local function reassignDuringWithdrawal(event)
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p, base, "otter")
    local box, rod = S.box(p, base), S.item("fishingrod", false)
    rod.components.fishingrod = {}
    rod.components.finiteuses = { GetUses = function() return 10 end }
    assert(box.components.container:GiveItem(rod))
    local pond = S.entity("pond", 5)
    assert(base:Reserve(pond, pet))
    assert(w:Assign({ kind = "fish", target = pond }))
    H.equal(w.job.seed_source, box)
    local replacement = { kind = "haul", target = S.item("log"), field = true }
    local emitter = event == "itemlose" and box or pet
    emitter:ListenForEvent(event, function() assert(w:Assign(replacement)) end)
    H.equal(w:Step(.5), false)
    H.equal(w.job, replacement)
    H.equal(w.work_tool, nil)
    H.equal(rod.components.inventoryitem.owner, box)
    H.equal(base.reservations[pond], nil)
end

H.test("Camp: reassignment during rod withdrawal or receipt returns the tool and preserves the new order", function()
    reassignDuringWithdrawal("itemlose")
    S.reset()
    reassignDuringWithdrawal("itemget")
end)

H.test("Camp: nested payment callbacks cannot purchase a second copy of the same upgrade", function()
    local p = S.player()
    local _, base = S.base(p)
    local inventory = p.components.inventory
    local cost = base:UpgradeQuote(p.userid, "boss").materials
    for id, amount in pairs(cost) do
        assert(inventory:GiveItem(S.item(id, amount)))
        assert(inventory:GiveItem(S.item(id, amount)))
    end
    local nested
    p:ListenForEvent("itemlose", function()
        if nested == nil then
            nested = true
            nested = base:Upgrade(p, "boss", 2)
        end
    end)
    assert(base:Upgrade(p, "boss", 2))
    H.equal(nested, false)
    H.equal(base.level, 2)
    for id, amount in pairs(cost) do H.equal(require("palcraft/items").Count(inventory, id), amount) end
end)

H.test("Camp: shortlist caps route estimates, penalizes detours and preserves hard tiers", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet = member(p, base, "rabbit")
    local probes = 0
    TheWorld.Pathfinder = { IsClear = function(_, x, y, z, tx)
        probes = probes + 1
        return tx ~= 1
    end }
    for i = 9, 1, -1 do base.candidates[i] = bush(i) end
    H.equal(base:JobFor(pet).target, base.candidates[2])
    H.equal(probes, 5)
    H.equal(next(base.reservations), nil)
    local shortlist = {}
    for i, target in ipairs(base.candidates) do jobs.Offer(shortlist, target, "gather", 1, i) end
    jobs.Offer(shortlist, bush(35), "gather", 2, -1000)
    H.equal(#shortlist, 5)
    H.equal(jobs.Rank(base, pet, shortlist).target.x, 35)
end)

H.test("Camp: competing workers preserve the only usable option for a constrained peer", function()
    local p = S.player()
    local _, base = S.base(p)
    local a, wa = member(p, base, "rabbit")
    local b, wb = member(p, base, "rabbit")
    local first, second = bush(1), bush(2)
    base.candidates = { first, second }
    require("palcraft/utility_ai").Failed(wb, second)
    jobs.Dispatch(base, { [a] = wa, [b] = wb })
    H.equal(wa.job.target, second)
    H.equal(wb.job.target, first)
    H.equal(base.reservations[first].pet, b)
    H.equal(base.reservations[second].pet, a)
end)

H.test("Camp: periodic budget rotates past an earlier pet unable to accept a job", function()
    local p = S.player()
    local _, base = S.base(p)
    local a, wa = member(p, base, "rabbit")
    local b, wb = member(p, base, "rabbit")
    local awake = { [a] = wa, [b] = wb }
    base.candidates = { bush(3) }
    require("palcraft/utility_ai").Failed(wa, base.candidates[1])
    jobs.Dispatch(base, awake, 1)
    H.equal(wa.job, nil)
    H.equal(wb.job, nil)
    jobs.Dispatch(base, awake, 1)
    H.equal(wb.job.target, base.candidates[1])
end)

H.test("Camp: cancelling inside Assign does not consume the next worker's last demand slot", function()
    local p = S.player()
    local _, base = S.base(p)
    local a, first = member(p,base,"rocky")
    local b, second = member(p,base,"rocky")
    local rock = S.entity("pc_pal_vein",3)
    rock:AddComponent("workable")
    rock.components.workable:SetWorkAction(ACTIONS.MINE)
    rock.components.workable:SetWorkLeft(3)
    base.production_targets.rocks = 1
    base.candidates = {rock}
    local assign = first.Assign
    function first:Assign(job)
        assert(assign(self,job))
        self:CancelJob()
        return true
    end
    jobs.Dispatch(base,{[a]=first,[b]=second})
    H.equal(first.job,nil)
    H.equal(second.job.target,rock)
    H.equal(base.reservations[rock].pet,b)
    H.equal(jobs.Open(base).pending.rocks,1)
end)

H.test("Camp: rejecting an old bid cannot free a new reservation for the same worker and target", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, worker = member(p,base,"rabbit")
    local plant, replacement = bush(3)
    base.candidates = {plant}
    function worker:Assign(job)
        base:ReleaseTarget(job.target,pet)
        assert(base:Reserve(job.target,pet))
        replacement = base.reservations[job.target]
        return false
    end
    jobs.Dispatch(base,{[pet]=worker})
    assert(replacement)
    H.equal(base.reservations[plant],replacement)
end)

H.test("Camp: one unit of remaining demand only issues one ticket, never credits stock", function()
    local p = S.player()
    local _, base = S.base(p)
    base.production_targets.rocks = 1
    local awake = {}
    for i = 1, 2 do
        local pet, worker = member(p, base, "rocky")
        awake[pet] = worker
        local rock = S.entity("pc_pal_vein", i * 4)
        rock:AddComponent("workable")
        rock.components.workable:SetWorkAction(ACTIONS.MINE)
        rock.components.workable:SetWorkLeft(3)
        base.candidates[i] = rock
    end
    jobs.Dispatch(base, awake)
    jobs.Dispatch(base, awake)
    local count = 0
    for _, w in pairs(awake) do if w.job then count = count + 1 end end
    H.equal(count, 1)
    H.equal(base:ProductRoom("rocks"), 1)
    H.equal(jobs.Room(jobs.Open(base), base, "rocks"), 0)
end)

H.test("Camp: tagged pack stock replaces its ticket without counting private items or expired claims", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p, base, "beefalo")
    if not pet.components.container then pet:AddComponent("container") end
    local pack = pet.components.container
    local parcel, personal = S.item("rocks", 3), S.item("rocks", 5)
    assert(pack:GiveItem(parcel) and pack:GiveItem(personal))
    personal._alife_route = "other"
    local rock = S.entity("rock1")
    rock:AddComponent("workable")
    rock.components.workable:SetWorkAction(ACTIONS.MINE)
    rock.components.workable:SetWorkLeft(3)
    w.job = { kind="mine", production_base=base.id, production_goal="rocks", target=rock }
    H.equal(jobs.Room(jobs.Open(base), base, "rocks"), 49)
    parcel._alife_route = pet.components.pal_genetics.id
    H.equal(jobs.Room(jobs.Open(base), base, "rocks"), 47)
    H.equal(require("palcraft/logistics").Stock(base, "rocks"), 0)
    parcel._alife_route, w.job.leased = nil, true
    H.equal(jobs.Room(jobs.Open(base), base, "rocks"), 50)
end)

H.test("Camp: an older delivery waits ahead of a lower-GUID hauler returning to a freed bay", function()
    local p = S.player()
    local _, base = S.base(p)
    local box = S.box(p, base, nil, 6)
    local awake, workers = {}, {}
    for i = 1, 3 do
        local pet, w = member(p, base, "beefalo")
        assert(pet.components.inventory:GiveItem(S.item("log")))
        awake[pet], workers[i] = w, w
    end
    jobs.Dispatch(base, awake, 1)
    H.equal(workers[1].job.target, box)
    H.equal(workers[2].job.target, box)
    H.equal(workers[3].job, nil)
    H.equal(workers[3].status_text:find("排队") ~= nil, true)
    H.equal(workers[3].fix_action, nil)
    workers[3].plan = { destination = require("palcraft/logistics").ID(box) }
    local _, reason = base:StorageFor(workers[3]:Cargo(), workers[3].inst)
    H.equal(reason, workers[3].status_text)
    H.equal(base.reservations[box], nil)
    workers[1]:CancelJob()
    jobs.Dispatch(base, awake, 1)
    H.equal(workers[3].job.target, box)
    H.equal(workers[1].job, nil)
    H.equal(workers[1]:CargoCount(), 1)
end)
