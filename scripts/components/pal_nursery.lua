local record = require("palcraft/record")
local species = require("palcraft/species")
local traits = require("palcraft/traits")
local tuning = require("palcraft/tuning")
local items = require("palcraft/items")
local access = require("palcraft/access")
local calendar = require("palcraft/calendar")
local PalNursery = Class(function(self, inst)
    self.inst = inst
    self.owner = nil
    self.mutation_misses = 0
    self.selection = {}
    inst:ListenForEvent("onbuilt", function(_, data)
        self.owner = data ~= nil and data.builder ~= nil and data.builder.userid or nil
    end)
    inst:ListenForEvent("itemget", function() self:Refresh() end)
    inst:ListenForEvent("itemlose", function() self:Refresh() end)
    self.stack_changed = function() self:Refresh() end
    inst:ListenForEvent("onopen", self.stack_changed)
end)

local function frostpair(a, b)
    return (a.species == "firehound" and b.species == "icehound")
        or (a.species == "icehound" and b.species == "firehound")
end

local function selectedTraits(parent, choice)
    -- Only reorder the copy passed to Breed; both parent records stay untouched.
    local result = {}
    for i, id in ipairs(parent.traits) do
        result[i] = id
        if choice and parent.career and choice.id == parent.career.id and id == choice.trait then
            result[i], result[1] = result[1], id
        end
    end
    return result
end

function PalNursery:CycleParent(doer, slot)
    if (slot ~= 1 and slot ~= 2) or self.offspring ~= nil or not require("palcraft/rules").AlivePlayer(doer)
        or self.inst:GetDistanceSqToInst(doer) > 6 ^ 2 then return false, "请靠近空闲的孵化巢再选择词条。" end
    local container = self.inst.components.container
    if not container:IsOpenedBy(doer) or container.readonlycontainer then return false, "请打开可操作的孵化巢。" end
    local a, b, _, advanced, _, reason = self:Parents()
    if a == nil then return false, reason end
    if a.owner ~= doer.userid then return false, "只有双亲的主人能挑选词条。" end
    if slot == 2 and not advanced then return false, "使用蜂王浆才能指定亲代二的词条。" end
    local parent = slot == 1 and a or b
    if #parent.traits < 2 or not parent.career then return false, "这只伙伴没有其他词条可选。" end
    local current = selectedTraits(parent, self.selection[slot])[1]
    for i, trait in ipairs(parent.traits) do
        if trait == current then
            self.selection[slot] = { id = parent.career.id, trait = parent.traits[i % #parent.traits + 1] }
            self:Refresh()
            return true
        end
    end
    return false
end

function PalNursery:Misses(owner)
    local society = TheWorld.components.pal_society
    return society and owner and society:MutationMisses(owner) or self.mutation_misses
end

local function blocked(reason) return nil, nil, nil, nil, nil, reason end

function PalNursery:Parents()
    local container = self.inst.components.container
    if self.offspring ~= nil then return blocked("正在孵化，请等后代球出现。") end
    if container:GetItemInSlot(5) ~= nil then return blocked("孵化完成，请先领取后代球。") end
    local first, second = container:GetItemInSlot(1), container:GetItemInSlot(2)
    if not first and not second then return blocked("先放两只同科伙伴球，再放蜂蜜 ×3 或蜂王浆 ×1。") end
    if not first or not first.components.pal_capture then return blocked("第 1 格缺少亲代一的装载球。") end
    if not second or not second.components.pal_capture then return blocked("第 2 格缺少亲代二的装载球。") end
    local a, b = record.Validate(first.components.pal_capture.record), record.Validate(second.components.pal_capture.record)
    if not a or not b then return blocked("第 " .. (not a and "1" or "2") .. " 格伙伴球为空或档案不兼容。") end
    if a.owner ~= b.owner then return blocked("请换成同一位玩家捕捉的两只伙伴。") end
    local base = access.BaseFor(self.inst, a.owner)
    if a.owner ~= self.owner and (base == nil or not access.CanUse(base, self.owner)) then
        return blocked("双亲主人没有使用此巢的权限，请在监工台申请授权。")
    end
    if species.Get(a.species).family ~= species.Get(b.species).family then return blocked("双亲不同科，请更换其中一只。") end
    local ingredient = container:GetItemInSlot(3)
    if ingredient == nil or (ingredient.prefab ~= "honey" and ingredient.prefab ~= "royal_jelly") then
        return blocked("第 3 格缺蜂蜜 ×3 或蜂王浆 ×1。")
    end
    local advanced = ingredient.prefab == "royal_jelly"
    local count = ingredient.components.stackable ~= nil and ingredient.components.stackable:StackSize() or 1
    if count < (advanced and 1 or 3) then
        return blocked(advanced and "第 3 格缺蜂王浆 ×1。" or ("蜂蜜 " .. count .. "/3，还缺 " .. (3 - count) .. " 份，或改用蜂王浆 ×1。"))
    end
    local family = species.Get(a.species).family
    local catalyst = container:GetItemInSlot(4)
    if family == "bird" and (catalyst == nil or catalyst.prefab ~= "tallbirdegg") then return blocked("鸟类需要第 4 格放高脚鸟蛋 ×1。") end
    if family == "lavae" and (catalyst == nil or catalyst.prefab ~= "lavae_egg") then return blocked("火龙蝇需要第 4 格放龙蝇蛋 ×1。") end
    local guaranteed = catalyst ~= nil and catalyst.prefab == "opalpreciousgem"
    if guaranteed and (not advanced or not frostpair(a, b)) then return blocked("取回宝石，或放入火猎犬、冰猎犬和蜂王浆。") end
    if guaranteed and self:Misses(a.owner) >= tuning.MUTATION_PITY - 1 then return blocked("本次已保底，请取回宝石后再开始。") end
    if catalyst ~= nil and family ~= "bird" and family ~= "lavae" and not guaranteed then return blocked("这对亲代不需要蛋，请清空第 4 格。") end
    return a, b, family, advanced, guaranteed
end

function PalNursery:Refresh()
    local ingredient = self.inst.components.container:GetItemInSlot(3)
    -- Adding to a stack may not change its slot or emit itemget.
    if ingredient ~= self.ingredient then
        if self.ingredient and self.ingredient:IsValid() then
            self.inst:RemoveEventCallback("stacksizechange", self.stack_changed, self.ingredient)
        end
        self.ingredient = ingredient
        if ingredient then self.inst:ListenForEvent("stacksizechange", self.stack_changed, ingredient) end
    end
    local a, b, _, advanced, _, reason = self:Parents()
    if self.inst._pal_nursery_hint then
        self.inst._pal_nursery_hint:set(reason or "")
        self.inst._pal_parent_owner:set(a and a.owner or "")
        self.inst._pal_trait_mask:set((a and a.career and #a.traits > 1 and 1 or 0)
            + (b and b.career and #b.traits > 1 and 2 or 0))
    end
    self.inst._pal_ready:set(self.offspring == nil and a ~= nil)
    if self.inst._pal_inheritance ~= nil then
        local second = advanced and selectedTraits(b, self.selection[2])[1] or nil
        local first = a ~= nil and (selectedTraits(a, self.selection[1])[1] or second or b.traits[1]) or nil
        local names = {}
        if first ~= nil then names[#names + 1] = traits.Pool[first].name end
        if second ~= nil and second ~= first then names[#names + 1] = traits.Pool[second].name end
        self.inst._pal_inheritance:set(table.concat(names, " / "))
        local ball = self.inst.components.container:GetItemInSlot(1)
        local recordA = ball and ball.components.pal_capture and ball.components.pal_capture.record
        self.inst._pal_misses:set(self:Misses(type(recordA) == "table" and recordA.owner or nil))
    end
end

function PalNursery:Begin(doer)
    if not require("palcraft/rules").AlivePlayer(doer) or self.offspring ~= nil then return false end
    local first, second, family, advanced, guaranteed, reason = self:Parents()
    if first == nil or first.owner ~= doer.userid then
        if doer.components.talker then
            doer.components.talker:Say(first and "只有双亲的主人能开始孵化。" or reason)
        end
        return false
    end
    local kind = math.random() < 0.5 and first.species or second.species
    local mutation = advanced and frostpair(first, second)
    local society = TheWorld.components.pal_society
    if mutation then
        if guaranteed or self:Misses(doer.userid) >= tuning.MUTATION_PITY - 1 or math.random() < 0.1 then kind = "frostfirehound" end
    end
    local offspring = record.Validate({ version = 3, species = kind, health = 1, tail = true,
        career = require("palcraft/career_data").New(kind, "born"),
        owner = doer.userid, hunger = 100, sanity = 100, traits = traits.Breed(
            selectedTraits(first, self.selection[1]), advanced and selectedTraits(second, self.selection[2]) or second.traits, advanced) })
    if offspring == nil then return false end
    local container = self.inst.components.container
    container:Close()
    self.offspring = offspring
    if mutation then
        local success = kind == "frostfirehound"
        if society ~= nil then society:RecordMutation(doer.userid, success) end
        self.mutation_misses = success and 0 or math.min((tuning.MUTATION_PITY or 10) - 1, self.mutation_misses + 1)
    end
    container.canbeopened = false
    items.Consume(container, advanced and "royal_jelly" or "honey", advanced and 1 or 3)
    if guaranteed then items.Consume(container, "opalpreciousgem", 1) end
    if family == "bird" then items.Consume(container, "tallbirdegg", 1) end
    if family == "lavae" then items.Consume(container, "lavae_egg", 1) end
    local duration = advanced and (tuning.INCUBATION_ADVANCED_TIME or tuning.INCUBATION_TIME)
        or (tuning.INCUBATION_BASIC_TIME or calendar.ToSeconds(1))
    self:Schedule(duration, duration)
    self:Refresh()
    return true
end

function PalNursery:Schedule(remaining, duration)
    if self.task ~= nil then self.task:Cancel() end
    if self.progress_task ~= nil then self.progress_task:Cancel() end
    self.duration = duration or self.duration or tuning.INCUBATION_TIME
    self.endtime = GetTime() + remaining
    local function update()
        local percent = 100 * (1 - (self.endtime - GetTime()) / self.duration)
        self.inst._pal_progress:set(math.min(99, math.max(1, math.floor(percent))))
    end
    update()
    self.progress_task = self.inst:DoPeriodicTask(math.max(1, self.duration / 100), update)
    self.task = self.inst:DoTaskInTime(remaining, function() self:Finish() end)
end

function PalNursery:Finish()
    if self.offspring == nil then return end
    local data = record.Validate(self.offspring)
    if data == nil then return end
    local sphere = SpawnPrefab(species.Get(data.species).tier > 1 and "pc_ancient_sphere" or "pc_pal_sphere")
    if sphere == nil then self:Schedule(10) return end
    sphere.components.pal_capture:SetRecord(data)
    if self.progress_task ~= nil then self.progress_task:Cancel() self.progress_task = nil end
    self.offspring, self.endtime, self.task = nil, nil, nil
    local container = self.inst.components.container
    container.canbeopened = true
    self.inst._pal_progress:set(100)
    self.inst._pal_insertoutput = true
    local stored = container:GiveItem(sphere, 5)
    self.inst._pal_insertoutput = nil
    if not stored then items.Drop(sphere, self.inst) end
    self:Refresh()
end

function PalNursery:OnSave()
    return { owner = self.owner, offspring = self.offspring, duration = self.duration, selection = self.selection,
        mutation_misses = self.mutation_misses,
        remaining = self.endtime ~= nil and math.max(0, self.endtime - GetTime()) or nil }
end
function PalNursery:OnLoad(data)
    if data ~= nil then
        self.owner, self.offspring = data.owner, data.offspring
        for slot = 1, 2 do
            local choice = type(data.selection) == "table" and data.selection[slot]
            if type(choice) == "table" and require("palcraft/career_data").ValidID(choice.id) and traits.Pool[choice.trait] then
                self.selection[slot] = { id = choice.id, trait = choice.trait }
            end
        end
        self.mutation_misses = type(data.mutation_misses) == "number" and math.max(0, math.min(999, math.floor(data.mutation_misses))) or 0
        if self.offspring ~= nil then
            self.inst:DoTaskInTime(0, function()
                self.inst.components.container.canbeopened = false
                self:Schedule(math.max(0, tonumber(data.remaining) or tuning.INCUBATION_TIME),
                    math.max(1, tonumber(data.duration) or tuning.INCUBATION_TIME))
            end)
        end
        self.inst:DoTaskInTime(0, function() self:Refresh() end)
    end
end
function PalNursery:OnRemoveFromEntity()
    if self.task ~= nil then self.task:Cancel() end
    if self.progress_task ~= nil then self.progress_task:Cancel() end
end
return PalNursery
