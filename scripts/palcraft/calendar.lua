local M = {}
function M.SecondsPerDay() return TUNING ~= nil and TUNING.TOTAL_DAY_TIME or 480 end
function M.ToDays(seconds) return seconds / M.SecondsPerDay() end
function M.ToSeconds(days) return days * M.SecondsPerDay() end
function M.Round(days) return math.floor(days * 100 + 0.5) / 100 end
function M.FormatDays(days) return string.format("%.2f 天", days) end
function M.FormatSeconds(seconds) return M.FormatDays(M.ToDays(seconds)) end
function M.BreakDuration(policy) return M.ToSeconds(({ 0.125, 0.25, 0.375 })[policy] or 0.25) end
return M
