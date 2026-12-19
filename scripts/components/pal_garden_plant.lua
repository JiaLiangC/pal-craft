-- Attached only after successful garden placement, including vanilla planted_flower.
local Plant = Class(function(self, inst)
    self.inst = inst
    inst:AddTag("pc_garden_plant")
    local pickable = inst.components.pickable
    -- DST's held action key scans the pickable tag. The garden instead offers
    -- an explicit scene click; leave the bee's flower tag and real Pick intact.
    inst:RemoveTag("pickable")
    -- Wilson's client predicts PICK via this tag when pickable is absent.
    inst:AddTag("noquickpick")
    -- SpawnSaveRecord may run pickable after this component and omit the
    -- world-level post-pass. Reapply the policy after its native tag setter.
    local load = pickable.OnLoad
    if load then
        pickable.OnLoad = function(component, ...)
            load(component, ...)
            inst:RemoveTag("pickable")
        end
    end
    local pick = pickable.Pick
    pickable.Pick = function(component, picker)
        if not picker or not self.owner or picker.userid ~= self.owner then
            if picker and picker.components.talker then picker.components.talker:Say("这是别人种的花。") end
            return false
        end
        return pick(component, picker)
    end
    -- A garden plant returns a single petal, never vanilla picking sanity.
    pickable.onpickedfn = nil
    pickable.numtoharvest = 1
end)

function Plant:OnSave()
    return { add_component_if_missing = true, owner = self.owner }
end
function Plant:OnLoad(data)
    self.owner = data and data.owner
    self.inst:RemoveTag("pickable")
end
function Plant:LoadPostPass()
    -- The native pickable component can restore its tag after our OnLoad.
    self.inst:RemoveTag("pickable")
end
return Plant
