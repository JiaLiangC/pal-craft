-- Disposable live capture only; gameplay cooldowns and pause state stay native.
assert(TheNet:GetServerName() == "PalCraftScreenshotQA")
local q = assert(PCShots)

function q.ShowcaseCamp()
    q.Clear()
    q.base=q.Spawn("pc_dark_terminal",0,4,true)
    q.base.components.pal_base_terminal.level=5 q.base.components.pal_base_terminal:Sync()
    q.furnace=q.Spawn("pc_pal_furnace",-4,0,true)
    q.nursery=q.Spawn("pc_flesh_nursery",4,0,true)
    q.spa=q.Spawn("pc_shadow_spa",0,-3,true)
    q.vein=q.Spawn("pc_pal_vein",8,5,true)
    q.feeder=q.Spawn("pc_pal_feeder",-7,4,true)
    q.Fill(q.feeder,"pc_pal_ration",40)
    q.Spawn("pc_pal_bed_improved",7,4,true)
    q.Spawn("pc_pal_workpost",-7,-3,true)
    q.Spawn("pc_pal_archive",7,-3,true)
    local pet=q.Pet("hound",5,false,0,-3)
    assert(pet.components.pal_worker:SetFollowOnly(false,q.base))
    pet.components.health:SetPercent(.6)
    assert(q.spa.components.pal_rest:Claim(pet))
    pet.sg:GoToState("pal_resting")
    q.Fill(q.furnace,"rocks",3) q.Fill(q.furnace,"charcoal",1)
    local furnace = q.furnace.components.pal_furnace
    assert(furnace:Work(1))
    q.Incubate()
    for i, name in ipairs({"moonflower","ghost_pipe","starflower","moonflower"}) do
        q.Spawn("pc_flower_"..name,-5+i*2,-5)
    end
    -- Show one real batch. A completed furnace has no recipe left to work on.
    local smelting
    smelting=q.player:DoPeriodicTask(1,function()
        if not furnace:HasOutput() and furnace:Work(1) then return end
        smelting:Cancel()
        print("SHOT_FURNACE", furnace:HasOutput(), furnace.progress)
    end)
    q.tasks[#q.tasks+1] = smelting
    q.Park()
end

function q.ShowcaseCombat()
    for _, pet in ipairs(q.pets) do pet.components.follower:SetLeader(q.player) end
    q.tasks[#q.tasks+1]=q.player:DoPeriodicTask(.2,function()
        for _,pet in ipairs(q.pets) do if pet:IsValid() then pet.components.talker:ShutUp() end end
    end)
    local effects=require("palcraft/motion_effects")
    q.evidence.showcase_elements={}
    -- Extra presentation-only cues expose each authored trajectory alongside
    -- the three dogs' real attacks; they never settle extra damage or cooldown.
    for i,clip in ipairs({"fire","lightning","shadow","ice","heal","sig_cleave"}) do
        q.tasks[#q.tasks+1]=q.player:DoTaskInTime(.8+(i-1)*1.8,function()
            local actor=q.pets[(i-1)%3+1]
            if actor:IsValid() and q.enemy:IsValid() then
                effects.OnCue(actor,{id="impact",clip=clip,target=q.enemy,healing=clip=="heal"})
                q.evidence.showcase_elements[clip]=true
            end
        end)
    end
end

function q.CooldownAudit(label)
    local combat=require("palcraft/combat_replication")
    local pets={}
    for _,pet in ipairs(q.pets) do
        local slots={}
        for i=1,3 do
            local id,ready,ratio,serial=combat.ReadSlot(pet,i)
            slots[i]={id=id,ready=ready,ratio=ratio,serial=serial}
        end
        pets[#pets+1]={species=pet.pal_species.id,slots=slots,
            deadlines=pet.components.pal_genetics.skill_cooldowns}
    end
    print("SHOWCASE_SERVER "..json.encode({label=label,time=GetTime(),pets=pets,
        frontend_paused=IsPaused(),server_paused=TheNet:IsServerPaused(),replication_paused=combat.IsPaused()}))
end

function q.DamageHUD()
    local pet=q.pets[1]
    pet.components.health:SetInvincible(false)
    pet.components.health:DoDelta(-pet.components.health.maxhealth*.24,true,"qa_damage")
    pet.components.health:SetInvincible(true)
    pet._pal_mark=GetTime()+5
    require("palcraft/combat_replication").Update(pet)
end
