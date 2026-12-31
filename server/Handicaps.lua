local class = require("common.lib.class")
local HandicapLimits = require("common.data.HandicapLimits")
local JsonSafePrecision = require("common.data.JsonSafePrecision")
local logger = require("common.lib.logger")

local ADJUSTMENT_SPEED = 0.5
local MOST_ADJUSTMENT = 1.4
local MUCH_LESS_THAN_AVERAGE = 0.75
local MUCH_MORE_THAN_AVERAGE = 1.25
local MOST_TIMES_SURVIVED_LONGER = 4

-- What a player did in a match
---@class PlayerPerformance
---@field framesSurvived integer
---@field shareOfHealthLeft number of the health they started with, from 0 to 1
---@field garbagePanelsSent integer

-- The handicaps of everyone who played, which every match moves toward one the players would all do equally well in.
-- As they are part of a match, they settle once they make up for the difference in strength.
---@class Handicaps
---@field package persistence Persistence
---@field package handicapsByUserId table<privateUserId, Handicap>
---@overload fun(persistence: Persistence): Handicaps
local Handicaps = class(
---@param self Handicaps
---@param persistence Persistence
function(self, persistence)
  self.persistence = persistence
  self.handicapsByUserId = {}
end)

-- Returns the player's handicap, which changes nothing if they have never played
---@param userId privateUserId
---@return Handicap
function Handicaps:getHandicap(userId)
  local handicap = self.handicapsByUserId[userId]
  if not handicap then
    handicap = self.persistence.getHandicap(userId) or {healthMultiplier = 1, attackMultiplier = 1}
    self.handicapsByUserId[userId] = handicap
  end
  return handicap
end

-- Returns the player's handicap as it is now, to be sent to clients
---@param userId privateUserId
---@return Handicap
function Handicaps:createHandicapToSend(userId)
  local handicap = self:getHandicap(userId)
  return {
    healthMultiplier = JsonSafePrecision.toSafePrecision(handicap.healthMultiplier),
    attackMultiplier = JsonSafePrecision.toSafePrecision(handicap.attackMultiplier),
  }
end

-- Returns how long the player survived. One who was still in would have gone on until their health ran out as fast as before.
---@param performance PlayerPerformance
---@return number frames
local function estimateFramesSurvived(performance)
  local shareOfHealthLost = math.max(1 - performance.shareOfHealthLeft, 1 / MOST_TIMES_SURVIVED_LONGER)
  return performance.framesSurvived / shareOfHealthLost
end

-- Returns how much garbage the player sent for the time they were in
---@param performance PlayerPerformance
---@return number garbagePanelsPerFrame
local function getAttackRate(performance)
  return math.max(performance.garbagePanelsSent, 1) / math.max(performance.framesSurvived, 1)
end

-- Returns the average player's value. It is the geometric mean, which is as many times the lowest of two values as the highest is
-- times it, so that a match of two changes both players equally.
---@param performances table<privateUserId, PlayerPerformance>
---@param getValue fun(performance: PlayerPerformance): number
---@return number
local function getAverage(performances, getValue)
  local sumOfLogarithms, count = 0, 0
  for _, performance in pairs(performances) do
    sumOfLogarithms = sumOfLogarithms + math.log(math.max(getValue(performance), 1e-6))
    count = count + 1
  end
  return math.exp(sumOfLogarithms / math.max(count, 1))
end

-- Returns the multiplier raised for a value far below the average and lowered for one far above it, the more the further away
---@param multiplier number
---@param value number
---@param average number
---@param least number
---@param most number
---@return number
local function moveMultiplier(multiplier, value, average, least, most)
  local timesAverage = value / average
  if timesAverage < MUCH_LESS_THAN_AVERAGE or timesAverage > MUCH_MORE_THAN_AVERAGE then
    local adjustment = timesAverage ^ -ADJUSTMENT_SPEED
    multiplier = multiplier * math.min(math.max(adjustment, 1 / MOST_ADJUSTMENT), MOST_ADJUSTMENT)
  end
  return math.min(math.max(multiplier, least), most)
end

-- Compares everyone with the average player of the match: who went out much earlier gets more health and who survived much
-- longer less, who attacked much less sends more and who attacked much more loses what their attacks were given.
---@param performances table<privateUserId, PlayerPerformance>
function Handicaps:adjustToMatch(performances)
  local averageFrames = getAverage(performances, estimateFramesSurvived)
  local averageAttackRate = getAverage(performances, getAttackRate)
  for userId, performance in pairs(performances) do
    local handicap = self:getHandicap(userId)
    local health = moveMultiplier(handicap.healthMultiplier, estimateFramesSurvived(performance), averageFrames,
                                  HandicapLimits.LEAST_HEALTH_MULTIPLIER, HandicapLimits.MOST_HEALTH_MULTIPLIER)
    local attacks = moveMultiplier(handicap.attackMultiplier, getAttackRate(performance), averageAttackRate,
                                   HandicapLimits.LEAST_ATTACK_MULTIPLIER, HandicapLimits.MOST_ATTACK_MULTIPLIER)
    if health ~= handicap.healthMultiplier or attacks ~= handicap.attackMultiplier then
      handicap.healthMultiplier = health
      handicap.attackMultiplier = attacks
      self.persistence.persistHandicap(userId, handicap)
      logger.info(string.format("Handicap of user %s is now %.2f times the health and %.2f times the attacks", userId, health, attacks))
    end
  end
end

return Handicaps
