local UIAnim = require("widgets/uianim")

local Portrait = Class(UIAnim, function(self, data, width, height)
    UIAnim._ctor(self)
    self:SetClickable(false)
    self.width, self.height = width, height
    self:SetSpecies(data)
end)

function Portrait:SetSpecies(data)
    if self.data == data then return end
    self.data = data
    local anim = self:GetAnimState()
    anim:SetBank(data.bank)
    anim:SetBuild(data.build)
    anim:SetMultColour(unpack(data.tint or { 1, 1, 1, 1 }))
    self.facings = data.facings == 6 and
        { FACING_DOWNRIGHT, FACING_DOWNLEFT, FACING_LEFT, FACING_UPLEFT, FACING_UPRIGHT, FACING_RIGHT }
        or { FACING_RIGHT, FACING_DOWN, FACING_LEFT, FACING_UP }
    self.index = 1
    self:Play(data.idle)
end

function Portrait:Play(name)
    self.animation = name
    self:SetFacing(self.facings[self.index])
    local anim = self:GetAnimState()
    anim:PlayAnimation(name, true)
    -- The asset bounding box is in model space. Keep the pivot inside the viewport
    -- even when the animal faces the opposite direction or hovers above ground.
    local x1, y1, x2, y2 = anim:GetVisualBB()
    if x1 ~= nil and x2 > x1 and y2 > y1 then
        local scale = math.min(self.width / (x2 - x1), self.height / (y2 - y1))
        self:SetScale(scale)
        -- Model-space Y points down, while UI positions increase upwards.
        self:SetPosition(-(x1 + x2) * .5 * scale, (y1 + y2) * .5 * scale)
    else
        self:SetScale(self.height / 300)
        self:SetPosition(0, -self.height * .3)
    end
end

function Portrait:Rotate(steps)
    self.index = (self.index - 1 + steps) % #self.facings + 1
    self:Play(self.animation)
end

return Portrait
