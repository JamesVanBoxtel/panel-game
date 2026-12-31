local class = require("common.lib.class")
local JsonSafePrecision = require("common.data.JsonSafePrecision")
local ServerProtocol = require("common.network.ServerProtocol")
local tableUtils = require("common.lib.tableUtils")

-- Starts a room's matches by itself some time after the last one ended, as long as there are at least two players.
-- With more players than a match takes, everyone takes turns at watching.
---@class MatchCountdown : Intermission
---@field package playersPerMatch integer how many play at once at most, the others in the room watch
---@field package lastTurnNumbers table<ServerPlayer, integer> counts up with everyone who gets to play, 0 for who hasn't yet
---@field package turnCount integer
---@field package nextMatchTime number? nil during a match and without enough players
---@field package clock fun(): number
---@overload fun(playersPerMatch: integer, clock: (fun(): number)): MatchCountdown
local MatchCountdown = class(
---@param self MatchCountdown
---@param playersPerMatch integer
---@param clock fun(): number the current time in seconds
function(self, playersPerMatch, clock)
  self.playersPerMatch = playersPerMatch
  self.clock = clock
  self.lastTurnNumbers = {}
  self.turnCount = 0
end)

MatchCountdown.roomState = "waiting"
MatchCountdown.SECONDS_BEFORE_FIRST_MATCH = 15
MatchCountdown.SECONDS_BETWEEN_MATCHES = 15

-- Starts or stops the countdown if there are enough or too few players now, and tells everyone who is in the room
---@param room Room
function MatchCountdown:onPlayersChanged(room)
  local lastTurnNumbers = {}
  for _, player in ipairs(room.players) do
    lastTurnNumbers[player] = self.lastTurnNumbers[player] or 0
  end
  self.lastTurnNumbers = lastTurnNumbers
  self:waitForMatch(room, self.SECONDS_BEFORE_FIRST_MATCH)
end

-- Sets when the next match starts if one can start and none is set, takes the time back if none can start, and tells everyone
---@param room Room
---@param secondsUntilMatch number
function MatchCountdown:waitForMatch(room, secondsUntilMatch)
  if room.game or #room.players < 2 then
    self.nextMatchTime = nil
  elseif not self.nextMatchTime then
    self.nextMatchTime = self.clock() + secondsUntilMatch
  end
  for _, player in ipairs(room.players) do
    if not room.game or player.state ~= "playing" then
      player:setState("waiting")
    end
  end
  self:broadcastRoomUpdate(room)
end

-- Tells everyone in the room who is in it and when the next match starts
---@param room Room
function MatchCountdown:broadcastRoomUpdate(room)
  local secondsUntilMatch
  if self.nextMatchTime then
    secondsUntilMatch = JsonSafePrecision.toSafePrecision(self.nextMatchTime - self.clock())
  end
  room:broadcastJson(ServerProtocol.updateFreeForAllRoom(room, secondsUntilMatch))
end

-- Does nothing, as a player's settings count when the next match starts
function MatchCountdown:onPlayerSettingsUpdate()
end

-- Returns when the next match starts
---@return number # math.huge while none is set
function MatchCountdown:getNextMatchTime()
  return self.nextMatchTime or math.huge
end

-- Returns the players whose last turn is the longest ago, in the order they joined if they had none, whose turn it is now
---@param room Room
---@return ServerPlayer[]
function MatchCountdown:takeMatchPlayers(room)
  self.nextMatchTime = nil
  local matchPlayers = shallowcpy(room.players)
  table.sort(matchPlayers, function(a, b)
    if self.lastTurnNumbers[a] ~= self.lastTurnNumbers[b] then
      return self.lastTurnNumbers[a] < self.lastTurnNumbers[b]
    end
    return tableUtils.indexOf(room.players, a) < tableUtils.indexOf(room.players, b)
  end)
  for i = #matchPlayers, self.playersPerMatch + 1, -1 do
    matchPlayers[i] = nil
  end
  for _, player in ipairs(matchPlayers) do
    self.turnCount = self.turnCount + 1
    self.lastTurnNumbers[player] = self.turnCount
  end
  return matchPlayers
end

-- Starts the countdown to the next match
---@param room Room
function MatchCountdown:onMatchEnded(room)
  self:waitForMatch(room, self.SECONDS_BETWEEN_MATCHES)
end

-- Starts the countdown to the next match, as after any other
---@param room Room
function MatchCountdown:onMatchDropped(room)
  self:waitForMatch(room, self.SECONDS_BETWEEN_MATCHES)
end

return MatchCountdown
