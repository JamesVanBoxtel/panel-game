local class = require("common.lib.class")
local LevelData = require("common.data.LevelData")
local LevelPresets = require("common.data.LevelPresets")
local tableUtils = require("common.lib.tableUtils")
local Handicaps = require("server.Handicaps")

local STARTING_HEALTH_OF_LOWEST_LEAGUE = 500
local STARTING_HEALTH_OF_HIGHEST_LEAGUE = 100
local STARTING_HEALTH_WITHOUT_LEAGUE = 300

local LEVEL = 10

-- Has everyone in a room play the same level, whatever they chose, with health that lasts the whole match and is set by their
-- league and their handicap.
---@class LeagueHealthLevels : RoomLevels
---@field package leaderboard Leaderboard?
---@field package handicaps Handicaps
---@overload fun(leaderboard: Leaderboard?, persistence: Persistence): LeagueHealthLevels
local LeagueHealthLevels = class(
---@param self LeagueHealthLevels
---@param leaderboard Leaderboard? the one with the players' leagues, nil if nobody has one
---@param persistence Persistence
function(self, leaderboard, persistence)
  self.leaderboard = leaderboard
  self.handicaps = Handicaps(persistence)
end)

-- Returns the health the player's league gives them at the start of a match, before their handicap. It falls by the same
-- amount from each league to the next higher one.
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

-- Creates the level data the player plays with, with the health and attacks their handicap gives them
---@param player ServerPlayer
---@return LevelData
function LeagueHealthLevels:createLevelData(player)
  local levelData = LevelPresets.getModern(LEVEL)
  local handicap = self.handicaps:getHandicap(player.userId)
  levelData:setMaxHealth(math.round(self:getStartingHealth(player) * handicap.healthMultiplier))
  if handicap.attackMultiplier > 1 then
    levelData.garbageSent = LevelData.createMultipliedGarbageSent(handicap.attackMultiplier)
  end
  levelData.healthLastsWholeMatch = true
  levelData.garbageDamage = {combo = {1}, chain = {1}, metal = 1}
  return levelData
end

-- Returns the number shown as everyone's level
---@return integer
function LeagueHealthLevels:getShownLevel()
  return LEVEL
end

-- Returns the player's handicap as it is now, to be sent to clients
---@param player ServerPlayer
---@return Handicap
function LeagueHealthLevels:getHandicap(player)
  return self.handicaps:createHandicapToSend(player.userId)
end

-- Adjusts the handicaps to how everyone did in the match
---@param game ServerGame
function LeagueHealthLevels:onMatchEnded(game)
  self.handicaps:adjustToMatch(game:getPerformances())
end

return LeagueHealthLevels
