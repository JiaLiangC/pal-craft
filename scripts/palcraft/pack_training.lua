-- Appearance-only mastery. Branch, skill eligibility and rift identity stay intact.
local M = { LEVEL=20, BOND=90, HUNTS=12, TEETH=6, LEADER_SCALE=1.18, TUSK_SCALE=1.35 }

function M.IsLeader(species, growth, career)
    return species == "hound" and (growth.stage == "evolved" and growth.form == "pack_leader"
        or growth.stage == "ascended" and career and career.ascended_from == "pack_leader")
end

function M.Scale(species, growth, career)
    if species ~= "hound" or growth.everstone then return end
    if (growth.stage == "evolved" or growth.stage == "ascended")
        and (growth.tusk or career and career.tusk) then return M.TUSK_SCALE end
    if growth.stage == "evolved" and growth.form == "pack_leader" then return M.LEADER_SCALE end
end

function M.OnKill(pet, event)
    local victim = event and event.victim
    local g = pet.components.pal_genetics
    if not TheWorld.ismastersim or not g or g.species ~= "hound" or not g.career
        or (g.career.hunts or 0) >= M.HUNTS or not pet.components.pal_companion.owner
        or pet.components.pal_worker.virtual or pet.components.health:IsDead()
        or not victim or victim == pet or event.attacker ~= pet or not victim:IsValid()
        or victim._pc_hunt_counted or victim:HasTag("player") or victim:HasTag("pal_companion")
        or not victim.components.health or not victim.components.health:IsDead()
        or not victim.components.combat or not (victim:HasTag("hostile") or victim:HasTag("monster")
            or victim:HasTag("epic")) then return end
    local follower = victim.components.follower
    local leader = follower and follower.leader
    if leader and (leader:HasTag("player") or leader:HasTag("pal_companion")) then return end
    victim._pc_hunt_counted = true
    g.career.hunts = (g.career.hunts or 0) + 1
end

local function blocked(pet, player)
    local c = pet.components
    local g = c.pal_genetics
    if not M.IsLeader(g.species,g.growth,g.career) then return "仅群猎头犬可突破" end
    if g.career.tusk then return "已突破为巨獠兽王" end
    if not c.pal_bond:CanManage(player,nil) or not require("palcraft/rules").OnlinePlayer(player) then
        return "请主人靠近伙伴"
    end
    if g.growth.level < M.LEVEL then return "需要满级" end
    if c.pal_bond.value < M.BOND then return "亲密度不足" end
    if (g.career.hunts or 0) < M.HUNTS then return "猎胜次数不足" end
    local worker = c.pal_worker
    if worker.virtual or worker.pending_release or worker.job or pet._pal_defense or pet._pc_evolution
        or pet:IsAsleep() or pet:IsInLimbo() or c.combat.target or pet:HasTag("frozen")
        or c.pal_sanity.sleeping or pet.sg and pet.sg:HasStateTag("busy") then
        return "请等伙伴空闲后再突破"
    end
end

local function bags(player)
    local inv = player.components.inventory
    local sources = {{inst=player,component=inv}}
    local pack = inv:GetOverflowContainer()
    if pack and not pack.readonlycontainer then sources[2] = {inst=pack.inst,component=pack} end
    return sources
end

function M.Preview(pet,player)
    local g = pet.components.pal_genetics
    if not M.IsLeader(g.species,g.growth,g.career) then return end
    local available, reason = 0, blocked(pet,player)
    if g.career.tusk then return end
    if player.userid == pet.components.pal_companion.owner and player.components.inventory then
        local logistics = require("palcraft/logistics")
        for _,source in ipairs(bags(player)) do
            require("palcraft/items").Visit(source.component,function(item)
                if item.prefab=="houndstooth" and logistics.CanWithdrawItem(source.inst,item) then
                    available = available + logistics.Quantity(item)
                end
            end,false)
        end
    end
    return {actor=pet.GUID,hunts=g.career.hunts or 0,teeth=available,
        reason=reason or (available<M.TEETH and "随身犬牙不足" or nil)}
end

local function commit(pet,player)
    local logistics = require("palcraft/logistics")
    local g, inventory = pet.components.pal_genetics,player.components.inventory
    local id, career, state = g.id,g.career,g.growth
    local form, stage = state.form,state.stage
    local payment = logistics.Extract(bags(player),{houndstooth=M.TEETH})
    if not payment then return false,"随身犬牙不足或已移走" end
    -- itemlose may transfer the bag, the companion, or start another ceremony.
    local valid = pet:IsValid() and player:IsValid() and player.components.inventory == inventory
        and pet.components.pal_genetics == g and g.id == id and g.career == career
        and g.growth == state and form == state.form and stage == state.stage and not blocked(pet,player)
    for _,lot in ipairs(payment) do
        if valid and lot.source.inst ~= player and lot.source.component ~= inventory:GetOverflowContainer() then
            valid = false
        end
    end
    if not valid then
        logistics.Rollback(payment)
        return false,"伙伴或背包已变化，请重新查看"
    end
    local scene = require("palcraft/evolution_scene")
    career.tusk = true
    logistics.ConsumeEscrow(payment)
    if pet:IsValid() and pet.components.pal_genetics == g and g.career == career and g.growth == state then
        scene.Prepare(pet)
        g:RefreshAppearance()
        scene.Play(pet,state,state.form,{})
    end
    return true
end

function M.Apply(pet,player,actor)
    if not TheWorld.ismastersim or pet.GUID ~= actor or pet._pc_training or player._pc_training then
        return false,"伙伴已变化或正在突破"
    end
    local reason = blocked(pet,player)
    if reason then return false,reason end
    pet._pc_training, player._pc_training = true,true
    local ok, accepted, why = pcall(commit,pet,player)
    pet._pc_training, player._pc_training = nil,nil
    if not ok then error(accepted,0) end
    return accepted,why
end

return M
