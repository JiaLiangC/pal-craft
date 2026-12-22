-- One network ground proxy and one client-only, paused native drawing.
-- Lua samples a distance frame, never spawns particles or network vertices.
local area = require("palcraft/skill_area")
local M = {}
local swatches = {
    ice = { .56, .89, 1 }, lunar = { .97, .91, .65 }, heal = { .62, 1, .72 },
    fire = { 1, .60, .30 }, thunder = { 1, .83, .42 }, shadow = { .88, .68, 1 },
    aim = { .95, .85, .58 },
}

function M.Declare(proxy)
    if not net_entity then return end
    local id = proxy.GUID
    proxy._pc_area_source = net_entity(id, "pc_area.source", "_pc_render_dirty")
    proxy._pc_area_target = net_entity(id, "pc_area.target", "_pc_render_dirty")
    proxy._pc_area_skill = net_byte(id, "pc_area.skill", "_pc_render_dirty")
end

function M.Bind(proxy, opts)
    if not proxy._pc_area_source or not opts or not opts.area_skill or not opts.owner then return end
    for i,id in ipairs(require("palcraft/pal_skills").Ordered) do
        if id == opts.area_skill then
            proxy._pc_area_source:set(opts.owner)
            if opts.area_target then proxy._pc_area_target:set(opts.area_target) end
            proxy._pc_area_skill:set(i)
            return
        end
    end
end

local function alive(inst)
    return inst and inst:IsValid() and inst.Transform and not inst:IsInLimbo()
        and not inst:HasTag("outofworld") and not inst:HasTag("dead")
end

function M.Clear(proxy)
    local outline = proxy._pc_area_visual
    proxy._pc_area_visual = nil
    if outline and outline:IsValid() then outline:Remove() end
end

function M.Render(proxy)
    if not proxy._pc_area_skill or not proxy._pc_preview:value() then
        M.Clear(proxy)
        return false
    end
    local skills = require("palcraft/pal_skills")
    local def = skills.Skills[skills.Ordered[proxy._pc_area_skill:value()]]
    if not def or not def.radius then return false end
    if proxy._pc_area_visual then return true end
    local outline = CreateEntity()
    outline.entity:AddTransform()
    outline.entity:AddAnimState()
    outline.entity:SetCanSleep(false)
    outline:AddTag("FX")
    outline:AddTag("NOCLICK")
    outline.persists = false
    outline:Hide()
    local anim = outline.AnimState
    anim:SetOrientation(ANIM_ORIENTATION.OnGround)
    anim:SetLayer(LAYER_WORLD_BACKGROUND or LAYER_BACKGROUND)
    anim:SetSortOrder(3)
    anim:SetBuild("pc_fx_spark")
    anim:SetLightOverride(.48)
    local tint = swatches[def.heal and "heal" or def.element or def.faction] or swatches.aim
    local clip, sample, start
    proxy._pc_area_visual = outline
    local function redraw()
        if not proxy:IsValid() then M.Clear(proxy) return end
        local source, target = proxy._pc_area_source:value(), proxy._pc_area_target:value()
        if def.friendly then target = source end
        if not alive(source) or not alive(target) then outline:Hide() return end
        local x, _, z = source.Transform:GetWorldPosition()
        local tx, _, tz = target.Transform:GetWorldPosition()
        if not TheWorld.Map:IsPassableAtPoint(tx,0,tz) then outline:Hide() return end
        local ux, uz, distance = area.Direction(def,x,z,tx,tz)
        local track, frame, scale = area.Track(def,distance)
        if clip ~= track then
            anim:SetBankAndPlayAnimation("pc_fx_scatter",track,true)
            anim:Pause()
            outline.Transform:SetScale(scale,scale,scale)
            clip, sample = track, nil
        end
        if sample ~= frame then anim:SetFrame(frame) sample = frame end
        outline.Transform:SetPosition(tx,0,tz)
        outline.Transform:SetRotation(ux and math.deg(math.atan2(-uz,ux)) or 0)
        start = start or GetTime()
        local rise = math.min(1, (GetTime()-start)/.13)
        anim:SetMultColour(tint[1], tint[2], tint[3], (def.heal and .48 or 1)*(.35+.65*rise))
        outline:Show()
    end
    outline:DoPeriodicTask(FRAMES, redraw, 0)
    return true
end

return M
