local class = require("common.lib.class")
local LevelPresets = require("common.data.LevelPresets")
local tableUtils = require("common.lib.tableUtils")

local STARTING_HEALTH_OF_LOWEST_LEAGUE = 500
local STARTING_HEALTH_OF_HIGHEST_LEAGUE = 100
local STARTING_HEALTH_WITHOUT_LEAGUE = 300

local LEVEL = 10

-- Has everyone in a room play the same level, whatever they chose, with health that lasts the whole match and is set by their league.
---@class LeagueHealthLevels : RoomLevels
---@field package leaderboard Leaderboard?
---@overload fun(leaderboard: Leaderboard?): LeagueHealthLevels
local LeagueHealthLevels = class(
---@param self LeagueHealthLevels
---@param leaderboard Leaderboard? the one with the players' leagues, nil if nobody has one
function(self, leaderboard)
  self.leaderboard = leaderboard
end)

-- Returns the health the player starts a match with, which falls by the same amount from each league to the next higher one
---@param player ServerPlayer
---@return integer
function LeagueHealthLevels:getStartingHealth(player)
  local leaderboard = self.leaderboard
  if not leaderboard or leaderboard:getPlacementProgress(player) then
    return STARTING_HEALTH_WITHOUT_LEAGUE
  end
  local ladder = leaderboard.leagueLadder
  local league = ladder:getLeagueForRating(leaderboard:getRating(player))
  local shareOfLadder = (tableUtils.indexOf(ladder.leagues, league) - 1) / (#ladder.leagues - 1)
  local healthLostToHighest = STARTING_HEALTH_OF_LOWEST_LEAGUE - STARTING_HEALTH_OF_HIGHEST_LEAGUE
  return math.floor(STARTING_HEALTH_OF_LOWEST_LEAGUE - shareOfLadder * healthLostToHighest + 0.5)
end

-- Creates the level data the player plays with, with the health they start with
---@param player ServerPlayer
---@return LevelData
function LeagueHealthLevels:createLevelData(player)
  local levelData = LevelPresets.getModern(LEVEL)
  levelData:setMaxHealth(self:getStartingHealth(player))
  levelData.healthLastsWholeMatch = true
  levelData.garbageDamage = {combo = {1}, chain = {1}, metal = 1}
  return levelData
end

-- Returns the number shown as everyone's level
---@return integer
function LeagueHealthLevels:getShownLevel()
  return LEVEL
end

return LeagueHealthLevels
