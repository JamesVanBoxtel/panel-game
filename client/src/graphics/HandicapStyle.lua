-- How a handicap is written wherever the game shows it
local HandicapStyle = {}

-- Returns the multiplier as players read it, 100% being a player without a handicap
---@param multiplier number
---@return integer
function HandicapStyle.getPercent(multiplier)
  return math.round(multiplier * 100)
end

return HandicapStyle
