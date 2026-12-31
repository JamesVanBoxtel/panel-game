local class = require("common.lib.class")
local LevelPresets = require("common.data.LevelPresets")

-- Has everyone in a room play the level they chose.
---@class ChosenLevels : RoomLevels
---@overload fun(): ChosenLevels
local ChosenLevels = class(function(self) end)

-- Returns the level data the player plays with
---@param player ServerPlayer
---@return LevelData
function ChosenLevels:createLevelData(player)
  return player.levelData or LevelPresets.getModern(player.level)
end

-- Returns the number shown as the player's level or difficulty
---@param player ServerPlayer
---@return integer
function ChosenLevels:getShownLevel(player)
  return player.level
end

-- Returns nil, as nobody has a handicap
---@return nil
function ChosenLevels:getHandicap()
  return nil
end

-- Does nothing, as a match changes no player's choice
function ChosenLevels:onMatchEnded()
end

return ChosenLevels
