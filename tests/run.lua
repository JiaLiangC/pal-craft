package.path = "./scripts/?.lua;./tests/?.lua;" .. package.path
local H = require("harness")
local S = require("support")
for i = 1, 12 do require(string.format("t%02d", i)) end
require("audit_v4")
require("confirmation")
require("alife")
require("aptitude")
require("loadouts")
require("talents")
require("defense")
require("utility_ai")
require("camp_jobs")
require("work_navigation")
require("gardening")
require("worker_restore")
require("motion_runtime")
require("motion_sig")
require("tree_response")
require("skill_fx")
require("skill_cast")
require("combat_effects")
require("quick_motion")
require("fx_runtime")
require("presentation")
require("assets")
for _, test in ipairs(H.tests) do
    local original = test.fn
    test.fn = function() S.reset() original() end
end
H.run()
