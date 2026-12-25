local class = require("common.lib.class")
local logger = require("common.lib.logger")
local ReplayV3 = require("common.data.ReplayV3")
local tableUtils = require("common.lib.tableUtils")
local Game = require("server.Game")
local MatchInputs = require("server.MatchInputs")

---@class FreeForAllResult
---@field places integer[] by player number
---@field gameOverClock integer the frame the match was decided on

-- A match of the free for all room: passes on the inputs and collects what every client reports.
-- Each client plays the whole match out by itself, so nothing the server receives here decides anything in it.
---@class FreeForAllGame : ServerGame
---@field matchNumber integer
---@field replay ReplayV3
---@field package playerNumbers table<ServerPlayer, integer>
---@field package matchInputs MatchInputs
---@field package loadingEndTime number when the match begins even if someone still loads
---@field package beginTime number? nil while players load
---@field package hasLoaded table<ServerPlayer, boolean>
---@field package hasLeft table<ServerPlayer, boolean> stays true for who comes back, as they only watch
---@field package results table<ServerPlayer, FreeForAllResult>
---@field package decidedTime number? when the server first knew that the match is decided
---@field package checksums table<integer, table<ServerPlayer, string>> by the frame they are of
---@overload fun(players: ServerPlayer[], matchNumber: integer, gameMode: table, stageId: string, now: number): FreeForAllGame
local FreeForAllGame = class(
---@param self FreeForAllGame
---@param players ServerPlayer[]
---@param matchNumber integer
---@param gameMode table only the data portion of the game mode
---@param stageId string
---@param now number
function(self, players, matchNumber, gameMode, stageId, now)
  self.matchNumber = matchNumber
  self.ranked = false
  self.playerNumbers = {}
  local inputMethods = {}
  for i, player in ipairs(players) do
    self.playerNumbers[player] = i
    inputMethods[i] = player.inputMethod
  end
  self.matchInputs = MatchInputs(inputMethods)
  self.inputs = self.matchInputs:getInputs()
  self.loadingEndTime = now + self.LOADING_SECONDS
  self.hasLoaded = {}
  self.hasLeft = {}
  self.results = {}
  self.checksums = {}
  self:createReplay(gameMode, stageId)
end, Game)

FreeForAllGame.LOADING_SECONDS = 10
FreeForAllGame.MAX_SECONDS_TO_WAIT_FOR_RESULTS = 5

---@param player ServerPlayer
---@param matchNumber integer the match the player's client loaded
function FreeForAllGame:receiveLoaded(player, matchNumber)
  if matchNumber == self.matchNumber then
    self.hasLoaded[player] = true
  end
end

-- Returns if everyone still in has loaded or time is up
---@param now number
---@return boolean
function FreeForAllGame:canBegin(now)
  if now >= self.loadingEndTime then
    return true
  end
  for player, playerNumber in pairs(self.playerNumbers) do
    if not self.hasLoaded[player] and self.matchInputs:isPlayerIn(playerNumber) then
      return false
    end
  end
  return true
end

-- Starts the clock of the match. Whoever hasn't loaded gives up.
---@param now number
function FreeForAllGame:begin(now)
  self.beginTime = now
  for i, player in ipairs(self.players) do
    if not self.hasLoaded[player] then
      logger.info(player.name .. " didn't load in time and gives up")
      self.matchInputs:giveUp(i)
    end
  end
end

---@return boolean
function FreeForAllGame:hasBegun()
  return self.beginTime ~= nil
end

-- Inputs from before the player loaded this match are from their last one
---@param player ServerPlayer
---@param input string
function FreeForAllGame:receiveInput(player, input)
  local playerNumber = self.playerNumbers[player]
  if playerNumber and self.hasLoaded[player] and self:hasBegun() then
    if not self.matchInputs:receive(playerNumber, input) then
      logger.warn("Unknown input of " .. #input .. " bytes from " .. player.name .. ", who gives up")
    end
  end
end

-- The player gives up, if they are in this match and haven't yet, and isn't waited for at its end
---@param player ServerPlayer
function FreeForAllGame:removePlayer(player)
  local playerNumber = self.playerNumbers[player]
  if playerNumber then
    self.hasLeft[player] = true
    self.matchInputs:giveUp(playerNumber)
  end
end

---@param now number
---@return string? body the bundle that is due, nil if none is
function FreeForAllGame:takeDueBundle(now)
  if self:hasBegun() then
    return self.matchInputs:takeDueBundle(now - self.beginTime)
  end
end

---@return string? body the bundle of the inputs that nobody was sent yet, nil if there are none
function FreeForAllGame:takeBundle()
  return self.matchInputs:takeBundle()
end

---@param player ServerPlayer
---@param checksum {matchNumber: integer, frame: integer, value: string}
function FreeForAllGame:receiveChecksum(player, checksum)
  if checksum.matchNumber == self.matchNumber then
    self.checksums[checksum.frame] = self.checksums[checksum.frame] or {}
    self.checksums[checksum.frame][player] = checksum.value
  end
end

---@param player ServerPlayer
---@param matchNumber integer
---@param result FreeForAllResult
function FreeForAllGame:receiveResult(player, matchNumber, result)
  if matchNumber == self.matchNumber and self.playerNumbers[player] and #result.places == #self.players then
    self.results[player] = result
  end
end

-- Returns if the match is over: everyone who didn't leave reported their result or the others took too long to
---@param now number
---@return boolean
function FreeForAllGame:isOver(now)
  if not self:hasBegun() then
    return false
  end

  local remainingCount, resultCount = 0, 0
  for _, player in ipairs(self.players) do
    if not self.hasLeft[player] then
      remainingCount = remainingCount + 1
      if self.results[player] then
        resultCount = resultCount + 1
      end
    end
  end

  if resultCount == remainingCount then
    return true
  end

  if not self.decidedTime and (resultCount * 2 > remainingCount or self.matchInputs:getOpenCount() <= 1) then
    self.decidedTime = now
  end
  return self.decidedTime ~= nil and now - self.decidedTime >= FreeForAllGame.MAX_SECONDS_TO_WAIT_FOR_RESULTS
end

-- Ends the match with the result most clients reported and logs what they disagree on
function FreeForAllGame:finish()
  local result = self:findMostReportedResult()
  local winningTeam = result and self:findWinningTeam(result.places)
  local outcome
  if winningTeam then
    outcome = winningTeam[1]
    self.winnerIndex = outcome
    self.winnerId = self.players[outcome].publicPlayerID
  elseif result then
    outcome = 0
  end

  self.aborted = result == nil
  self.complete = true
  self:finalizeReplay(outcome)
  self:logDifferences()
  self:logFramesLate()
end

---@param places integer[] by player number
---@return integer[]? # the player numbers of the only team that finished first, nil if several did
function FreeForAllGame:findWinningTeam(places)
  local firstTeams = tableUtils.filter(self.replay.rules.teams, function(team) return places[team[1]] == 1 end)
  if #firstTeams == 1 then
    return firstTeams[1]
  end
end

---@return ServerPlayer[] # every player of the team that won, none if nobody did
function FreeForAllGame:getWinners()
  return tableUtils.filter(self.players, function(player) return ReplayV3.isWinner(self.replay, self.playerNumbers[player]) end)
end

---@param result FreeForAllResult
---@return string
local function describeResult(result)
  return "places " .. table.concat(result.places, " ") .. " decided on frame " .. result.gameOverClock
end

---@return FreeForAllResult?
function FreeForAllGame:findMostReportedResult()
  local counts = {}
  local mostReported
  for _, player in ipairs(self.players) do
    local result = self.results[player]
    if result then
      local description = describeResult(result)
      counts[description] = (counts[description] or 0) + 1
      if not mostReported or counts[description] > counts[describeResult(mostReported)] then
        mostReported = result
      end
    end
  end
  return mostReported
end

-- Lists which players reported which value
---@param values table<ServerPlayer, string>
---@return string
---@return integer distinctCount
function FreeForAllGame:describeReportsByValue(values)
  local namesByValue = {}
  local distinctValues = {}
  for _, player in ipairs(self.players) do
    local value = values[player]
    if value then
      if not namesByValue[value] then
        namesByValue[value] = {}
        distinctValues[#distinctValues + 1] = value
      end
      table.insert(namesByValue[value], player.name .. " on " .. tostring(player.releaseVersion))
    end
  end
  local descriptions = tableUtils.map(distinctValues, function(value)
    return value .. " from " .. table.concat(namesByValue[value], ", ")
  end)
  return table.concat(descriptions, "; "), #distinctValues
end

-- Warns about the first frame clients simulated differently and about different results, which both mean a desync
function FreeForAllGame:logDifferences()
  local frames = tableUtils.getKeys(self.checksums)
  table.sort(frames)
  for _, frame in ipairs(frames) do
    local description, distinctCount = self:describeReportsByValue(self.checksums[frame])
    if distinctCount > 1 then
      logger.warn("Desync in match " .. self.matchNumber .. " with seed " .. self.seed .. ": checksums of frame " .. frame
                  .. " differ: " .. description)
      break
    end
  end

  local results = {}
  for player, result in pairs(self.results) do
    results[player] = describeResult(result)
  end
  local description, distinctCount = self:describeReportsByValue(results)
  if distinctCount > 1 then
    logger.warn("Desync in match " .. self.matchNumber .. " with seed " .. self.seed .. ": results differ: " .. description)
  end
end

-- Logs how late everyone's inputs were, to choose the limits by
function FreeForAllGame:logFramesLate()
  local descriptions = {}
  for i, player in ipairs(self.players) do
    local median, most = self.matchInputs:getFramesLateOf(i)
    descriptions[i] = player.name .. " " .. median .. "/" .. most
  end
  logger.info("Match " .. self.matchNumber .. ", median/most frames inputs were late: " .. table.concat(descriptions, ", "))
end

return FreeForAllGame
