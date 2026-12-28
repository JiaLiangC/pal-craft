local standalone = ... == nil
package.path = "./scripts/?.lua;./tests/?.lua;" .. package.path
local H, S = require("harness"), require("support")
local timeline = require("palcraft/motion_timeline")
local expressions = require("palcraft/motion_expressions")
local catalog = require("palcraft/motion_catalog")
local appearance = require("palcraft/appearance")
local species = require("palcraft/species")
local FRAME = 1 / 30

local function noop() end
local graph = setfenv(assert(loadfile("scripts/stategraphs/SGpc_grassgekko.lua")), {
    require = function(name) if name ~= "stategraphs/commonstates" then return require(name) end end,
    CommonStates = setmetatable({}, { __index=function() return noop end }),
    CommonHandlers = setmetatable({}, { __index=function() return noop end }),
    State = function(v) return v end,
    EventHandler = function(name, fn) return { name=name, fn=fn } end,
    StateGraph = function(_, states)
        local result = {}
        for _, state in ipairs(states) do result[state.name] = state end
        return result
    end,
    FRAMES=FRAME, GetTime=function() return S.time end,
    math=math, ipairs=ipairs, type=type,
})()

local function actor(kind, state)
    local def = species.Get(kind or "pigman")
    state = state or {stage="stage1",form="base"}
    local build, _, tint, painted = appearance.Resolve(def,state)
    local style = {stage=state.stage,form=state.form,shiny=state.shiny,everstone=state.everstone,
        build=build,painted=painted,skin=tint}
    local inst = { pal_species=def, listeners={}, tasks={}, cues={}, _pc_appearance=style, valid=true }
    local anim = { rate=1, at=0, visible={}, colour={.02,.03,.04,0}, scale={1,1} }
    local sg = { statemem={}, currentstate={name="idle"} }
    inst.AnimState, inst.sg = anim, sg
    inst.Transform = S.entity("signature-transform").Transform
    inst.components = { health={IsDead=function() return false end}, locomotor={StopMoving=noop} }
    function inst:IsValid() return self.valid end
    function inst:IsAsleep() return self.asleep end
    function inst:IsInLimbo() return false end
    function inst:ForceFacePoint() end
    function inst:ListenForEvent(name, fn)
        self.listeners[name] = self.listeners[name] or {}
        table.insert(self.listeners[name], fn)
    end
    function inst:PushEvent(name, data)
        if name == "pal_motion_cue" then
            self.cues[#self.cues+1] = { id=data.id, time=S.time, frame=data.frame, logical_frame=data.logical_frame }
        end
        for _, fn in ipairs(self.listeners[name] or {}) do fn(self, data) end
    end
    function inst:DoTaskInTime(delay, fn)
        local task = { at=S.time+delay, fn=fn, Cancel=function(t) t.cancelled=true end }
        self.tasks[#self.tasks+1] = task
        return task
    end
    function inst:Advance(seconds)
        local finish = S.time+seconds
        while true do
            local nexttask
            for _, task in ipairs(self.tasks) do
                if not task.cancelled and task.at <= finish and (not nexttask or task.at < nexttask.at) then nexttask=task end
            end
            if not nexttask then break end
            S.time, nexttask.cancelled = nexttask.at, true
            nexttask.fn()
        end
        S.time=finish
    end
    function anim:PlayAnimation(name)
        self.clip, self.at = name, 0
        self.fps = catalog[inst.pal_species.id][name] and catalog[inst.pal_species.id][name].fps or 30
    end
    function anim:PushAnimation(name) self.queued=name end
    function anim:GetBuild() return self.build or inst._pc_appearance.build end
    function anim:SetBuild(build) self.build=build end
    function anim:SetBank(bank) self.bank=bank end
    function anim:SetBankAndPlayAnimation(bank, clip) self.bank=bank self:PlayAnimation(clip) end
    function anim:ClearOverrideBuild() end
    function anim:AddOverrideBuild() end
    function anim:OverrideSymbol() end
    function anim:ClearOverrideSymbol() end
    function anim:SetMultColour() end
    function anim:SetSymbolMultColour() end
    function anim:GetDeltaTimeMultiplier() return self.rate end
    function anim:SetDeltaTimeMultiplier(rate) self.rate=rate end
    function anim:IsCurrentAnimation(name) return self.clip == name end
    function anim:GetCurrentAnimationFrame() return math.floor(self.at+.000001) end
    function anim:SetFrame(frame) self.at=frame end
    function anim:Show(name) self.visible[name]=true end
    function anim:Hide(name) self.visible[name]=false end
    function anim:GetAddColour() return unpack(self.colour) end
    function anim:SetAddColour(...) self.colour={...} end
    function anim:GetScale() return unpack(self.scale) end
    function anim:SetScale(x,y) self.scale={x,y} end
    function sg:SetTimeout(seconds) self.wait=math.floor(seconds/FRAME)+1 end
    function sg:GoToState(name)
        if self.currentstate.onexit then self.currentstate.onexit(inst) end
        self.currentstate, self.statemem = graph[name] or {name=name}, {}
        self.currentstate.onenter(inst)
    end
    return inst
end

local function tick(inst)
    local anim, sg = inst.AnimState, inst.sg
    local ticks = assert(sg.wait)
    sg.wait=nil
    inst:Advance(ticks*FRAME)
    anim.at = anim.at+ticks*anim.fps*anim.rate/30
    return timeline.Advance(inst)
end

H.test("Signatures: logical 40 FPS clocks finish at 21/24 ticks, impact once, without drift", function()
    for _, kind in ipairs({"rook","lightninggoat","beefalo"}) do
        local inst, hits = actor(kind), 0
        local spec = catalog[kind].signature
        local clip = catalog[kind][spec.clip]
        local start = S.time
        H.equal(timeline.Play(inst,spec.clip,function() hits=hits+1 return true end), true)
        H.equal(inst.sg.statemem.ticks, clip.frames == 28 and 21 or 24)
        H.near(inst.AnimState.rate, kind == "beefalo" and 15/12 or 1)
        while tick(inst) ~= true do end
        H.near(S.time-start,clip.frames/40)
        H.equal(hits,1)
        H.equal(#inst.cues,3)
        H.equal(inst.cues[2].id,"impact")
        H.equal(inst.cues[2].logical_frame, clip.impact)
        -- The event reports the whole sequence, not the local frame in atk.
        H.equal(inst.cues[2].frame, kind == "beefalo" and 15 or clip.impact)
        H.near(inst.cues[2].time-start,math.floor(clip.impact*30/40+.5)*FRAME)
        timeline.Exit(inst)
        H.near(inst.AnimState.rate,1)
    end
end)

H.test("Signatures: duration/rate retiming restores playback speed and preserves 30 FPS behavior", function()
    for _, row in ipairs({{"sig_charge",nil,2,12},{"sig_charge",1.6,1,48},{"cast",nil,1,24},{"attack",nil,1,24},{"chop",2,1,60}}) do
        local inst, hits = actor("rook"), 0
        inst.AnimState.rate=.8
        local start=S.time
        H.equal(timeline.Play(inst,row[1],function() hits=hits+1 return true end,row[2],row[3]),true)
        H.equal(inst.sg.statemem.ticks,row[4])
        while tick(inst) ~= true do end
        H.near(S.time-start,row[4]/30)
        H.equal(hits,1)
        timeline.Exit(inst)
        H.near(inst.AnimState.rate,.8)
    end
end)

H.test("Signatures: misses, interruptions, skipped ticks and state changes never release twice", function()
    local inst,hits=actor("rook"),0
    timeline.Play(inst,"sig_charge",function() hits=hits+1 return false end)
    while tick(inst) ~= true do end
    H.equal(hits,1)
    H.equal(#inst.cues,1)
    inst=actor("rook")
    timeline.Play(inst,"sig_charge",function() hits=hits+1 return true end)
    inst.asleep=true
    H.equal(tick(inst),false)
    H.equal(hits,1)
    inst=actor("rook")
    timeline.Play(inst,"sig_charge",function() hits=hits+1 return true end)
    S.time=S.time+1
    H.equal(timeline.Advance(inst),false)
    H.equal(hits,1)
    inst=actor("rook")
    timeline.Play(inst,"sig_charge",function(pet) hits=hits+1 pet.sg.statemem={} return true end)
    tick(inst)
    H.equal(tick(inst),nil)
    H.equal(hits,2)
    H.equal(#inst.cues,1)
end)

H.test("Signatures: invalid clocks are rejected and external playback changes survive exit", function()
    local clip=catalog.rook.sig_charge
    for _, fps in ipairs({0,-1,math.huge,0/0,"40"}) do
        local old=clip.fps
        clip.fps=fps
        local result=timeline.Play(actor("rook"),"sig_charge",function() return true end)
        clip.fps=old
        H.equal(result,false)
    end
    for _, rate in ipairs({0,-1,math.huge,0/0,"fast"}) do
        H.equal(timeline.Play(actor("rook"),"sig_charge",function() return true end,nil,rate),false)
    end
    for _, duration in ipairs({0,-1,math.huge,0/0,"slow"}) do
        H.equal(timeline.Play(actor("rook"),"sig_charge",function() return true end,duration),false)
    end
    local inst=actor("rook")
    timeline.Play(inst,"sig_charge",function() return true end,nil,2)
    inst.AnimState.rate=1.7
    timeline.Exit(inst)
    H.near(inst.AnimState.rate,1.7)
    H.equal(inst.sg.statemem.schedule,nil)
end)

H.test("Signatures: declared visible builds select performances without probing HasAnimation", function()
    local cases = {
        {"pigman","combo_slam","idle_angry","native"},
        {"pigman","combo_slam","idle_angry","native",{stage="cub"}},
        {"pigman","combo_slam","idle_angry","native",{stage="evolved",form="forest_foreman"}},
        {"pigman","combo_slam","howl","native",{stage="evolved",form="moon_pig"}},
        {"pigman","combo_slam","idle_angry","native",{stage="stage1",shiny=true}},
        {"pigman","combo_slam","idle_angry","native",{stage="evolved",form="moon_pig",everstone=true}},
        {"pigman","cold_breath","idle_angry","native"},
        {"pigman","rock_shell","idle_angry","native",nil,"guard"},
        {"pigman","combo_slam","idle_angry","native",nil,"sig_cleave"},
        {"bee","combo_slam","atk","native"},
        {"bee","rock_shell","evade","native",nil,"guard"},
        {"beefalo","horn_intercept","atk_pre","native"},
        {"beefalo","horn_intercept","atk_pre","native",{stage="stage1",shiny=true}},
        {"beefalo","horn_intercept","atk_pre","native",{stage="evolved",form="caravan_leader"}},
        {"beefalo","horn_intercept","bellow","native",{stage="evolved",form="iron_horn_guard"}},
        {"hound","pack_pounce","jump","native"},
        {"firehound","flame_combo","atk_pre","native"},
        {"icehound","ice_shatter","atk_pre","native"},
        {"frostfirehound","shadow_fang","atk_pre","native"},
        {"hound","cold_breath","howl","native"},
        {"hound","rock_shell","taunt","native",nil,"guard"},
        {"rabbit","combo_slam","cast","painted",nil,"sig_cleave"},
    }
    for _, row in ipairs(cases) do
        local inst=actor(row[1],row[5])
        expressions.Bind(inst)
        local data={skill=row[2],clip=row[6] or "cast",release=function() return true end}
        inst.sg.currentstate=graph.pal_cast
        graph.pal_cast.onenter(inst,data)
        local route=inst.sg.statemem.route
        H.equal(inst.AnimState.clip,row[3])
        H.equal(route.source,row[4])
        H.equal(route.level,row[4]=="performance" and "L3" or "L1")
        local mounted = require("palcraft/companion_outfit").Base(row[1],inst._pc_appearance.build)
        H.equal(inst.AnimState:GetBuild(),row[4]=="native" and mounted or inst._pc_appearance.painted)
        H.equal(inst.sg.statemem.skill,data.skill)
        H.equal(inst._pc_expression.mood,"focus")
        graph.pal_cast.onexit(inst)
        H.equal(inst._pc_expression,nil)
        H.equal(inst.AnimState:GetBuild(),mounted)
    end
end)

H.test("Expressions: state and cue transitions are idempotent and presentation only", function()
    local inst=actor("penguin")
    inst._pc_painted, inst._pc_rig_build = true, "pc_buddy_penguin_shiny"
    expressions.Bind(inst)
    expressions.Bind(inst)
    H.equal(#inst.listeners.newstate,1)
    inst:PushEvent("newstate",{statename="pal_cast"})
    H.equal(inst._pc_expression.mood,"focus")
    H.equal(inst.AnimState.visible.lid_half,true)
    H.equal(inst.AnimState.visible.lid,false)
    inst:PushEvent("attacked")
    H.equal(inst._pc_expression.mood,"wince")
    H.equal(inst.AnimState.visible.lid,true)
    inst:Advance(.11)
    H.near(inst.AnimState.colour[1],.02)
    inst:PushEvent("newstate",{statename="sleeping"})
    inst:Advance(1)
    H.equal(inst._pc_expression.mood,"sleep")
    inst:PushEvent("newstate",{statename="wake"})
    H.equal(inst._pc_expression,nil)
    H.equal(inst.AnimState.visible.lid_half,true)
    inst:PushEvent("pal_motion_cue",{id="windup"})
    H.equal(inst._pc_expression.mood,"focus")
    inst:PushEvent("pal_motion_cue",{id="recover"})
    H.equal(inst._pc_expression,nil)
    H.equal(next(inst.sg.statemem),nil)
    H.equal(#inst.cues,2)
end)

H.test("Expressions: cheerful blink owns only its colour and never reverts a new scale", function()
    local inst=actor()
    inst._pc_painted, inst._pc_rig_build = true, "pc_buddy_pigman_moon_pig"
    local colours = { hit = true }
    inst.components.colouradder = {
        PushColour = function(_, name, ...) colours[name] = {...} end,
        PopColour = function(_, name) colours[name] = nil end,
    }
    expressions.Bind(inst)
    inst:PushEvent("feed")
    H.equal(inst._pc_expression.mood,"happy")
    H.near(colours.pc_expression[1],.045)
    inst.AnimState:SetScale(1.2, 1.2)
    inst:Advance(.13)
    H.near(inst.AnimState.scale[2],1.2)
    H.equal(colours.pc_expression,nil)
    H.equal(inst.AnimState.visible.lids,false)
    inst:Advance(.12)
    H.equal(inst.AnimState.visible.lids,true)
    inst:PushEvent("newstate",{statename="attack"})
    inst:Advance(.2)
    H.equal(inst._pc_expression.mood,"focus")
    inst:PushEvent("onremove")
    H.equal(inst._pc_expression,nil)
    H.near(inst.AnimState.colour[1],.02)
    H.near(inst.AnimState.scale[1],1.2)
    H.equal(colours.hit,true)
    H.equal(colours.pc_expression,nil)
    for _, task in ipairs(inst.tasks) do H.equal(task.cancelled,true) end
end)

H.test("Expressions: all eyelid conventions and absent AnimState APIs are safe", function()
    for kind, names in pairs({pigman={"lids"},rabbit={"lid"},lightninggoat={"eyelids"},
            penguin={"lid","lid_half"},lavae={"lid0","lid1"}}) do
        local inst=actor(kind)
        expressions.Apply(inst,"sleep")
        H.equal(next(inst.AnimState.visible),nil)
        inst._pc_painted, inst._pc_rig_build = true, "pc_buddy_"..kind.."_shiny"
        expressions.Apply(inst,"sleep")
        for _, symbol in ipairs(names) do
            H.equal(inst.AnimState.visible[symbol],symbol~="lid_half")
        end
        expressions.Reset(inst)
    end
    local foreman=actor("pigman")
    foreman._pc_painted, foreman._pc_rig_build = true, "pc_buddy_pigman_forest_foreman"
    expressions.Apply(foreman,"happy")
    H.equal(next(foreman.AnimState.visible),nil)
    local inst={}
    expressions.Bind(inst)
    for _, mood in ipairs({"neutral","focus","wince","sleep","happy"}) do H.equal(expressions.Apply(inst,mood),true) end
    H.equal(expressions.Apply(inst,"unknown"),false)
    expressions.Reset(inst)
    H.equal(inst._pc_expression,nil)
end)

if standalone then
    for _, test in ipairs(H.tests) do
        local fn=test.fn
        test.fn=function() S.reset() fn() end
    end
    H.run()
end
