local M = {}
local tips = {
    sphere = "拿空球右键野生生物。目标越虚弱越容易捕捉，每次花 5 点理智。",
    capture = "右键背包里的装载球就能放出伙伴。",
    release = "空手右键伙伴下令。普通伙伴黄昏回营，给它安排一个窝吧。",
    base = "右键监工台进入工作分配。远处的林场可在工作区域绑定。",
    sign = "在监工台绑定木牌，再给伙伴选技能和工作范围。不同工种可以共用一块牌。",
    guard = "每份战备需要木头 2、石头 1、草 2。放进允许取用的补给箱。",
    hungry = "可以拿着合适的食物右键伙伴，或在食槽里放些饲料。",
    storage = "监工台可管理木箱和龙鳞箱。野外木牌旁放箱后，选「运送方式」交给搬运伙伴。",
}
function M.First(society, userid, event)
    if not tips[event] or type(userid) ~= "string" or #userid > 128 then return false end
    local seen = society.guide_seen
    if not seen[userid] then
        if #society.guide_order >= 256 then seen[table.remove(society.guide_order, 1)] = nil end
        society.guide_order[#society.guide_order+1] = userid
        seen[userid] = {}
    end
    if seen[userid][event] then return false end
    seen[userid][event] = true
    return true
end
function M.Show(player, event)
    local society = TheWorld.components.pal_society
    if M.disabled or not society or not society.guide_seen or not player or not player:IsValid()
        or not player.components.talker or not M.First(society, player.userid, event) then return end
    local delay = math.max(2, (player._pc_tip_next or 0) - GetTime())
    player._pc_tip_next = GetTime() + delay + 5
    player:DoTaskInTime(delay, function(p)
        if not p:HasTag("playerghost") and p.components.talker and not p.components.combat.target then
            p.components.talker:Say(tips[event])
        end
    end)
end
function M.Install(env)
    M.disabled = env.GetModConfigData("first_tips") == false
    if M.disabled or not env.AddPlayerPostInit then return end
    env.AddPlayerPostInit(function(player)
        if not TheWorld.ismastersim then return end
        local function built(p, event)
            local product = event and (event.item or event.inst)
            if not product then return end
            local hint = ({pc_pal_sphere = "sphere", pc_bait_sphere = "sphere", pc_night_sphere = "sphere", pc_heavy_sphere = "sphere", pc_void_sphere = "sphere", pc_lunar_sphere = "sphere", pc_dark_terminal = "base",
                pc_pal_workpost = "sign", pc_pal_supply_crate = "storage", treasurechest = "storage", dragonflychest = "storage"})[product.prefab]
            if hint then M.Show(p, hint) end
        end
        player:ListenForEvent("builditem", built)
        player:ListenForEvent("buildstructure", built)
    end)
end
return M
