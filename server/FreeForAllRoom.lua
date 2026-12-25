local class = require("common.lib.class")
local logger = require("common.lib.logger")
local GameModes = require("common.data.GameModes")
local LevelPresets = require("common.data.LevelPresets")
local NetworkProtocol = require("common.network.NetworkProtocol")
local ServerProtocol = require("common.network.ServerProtocol")
local Signal = require("common.lib.signal")
local tableUtils = require("common.lib.tableUtils")
local FreeForAllGame = require("server.FreeForAllGame")

local STARTING_HEALTH_OF_LOWEST_LEAGUE = 500
local STARTING_HEALTH_OF_HIGHEST_LEAGUE = 100
local STARTING_HEALTH_WITHOUT_LEAGUE = 300

local LEVEL = 10

-- The room of the server that is always open: whoever joins watches the running match and plays from the next one on.
-- A match starts by itself some time after the last one ended, as long as there are at least two players.
-- With more players than a match takes, everyone takes turns at watching.
---@class FreeForAllRoom : Signal
---@field roomNumber roomNumber
---@field name string
---@field players ServerPlayer[] everyone in the room, in the order they joined
---@field spectators ServerPlayer[] always empty as everyone in the room is one of its players
---@field win_counts integer[] by index in players
---@field package lastTurns integer[] by index in players, counts up with everyone who gets to play, 0 for who hasn't yet
---@field package turnCount integer
---@field gameMode table only the data portion of the game mode
---@field game FreeForAllGame?
---@field package leaderboard Leaderboard?
---@field package playersPerMatch integer how many play at once at most, the others in the room watch
---@field package matchCount integer
---@field package nextMatchTime number? when the next match starts, nil during a match and without enough players
---@field package nextUpdateTime number
---@field package clock fun(): number
---@overload fun(roomNumber: roomNumber, leaderboard: Leaderboard?, clock: (fun(): number), playersPerMatch: integer?): FreeForAllRoom
local FreeForAllRoom = class(
---@param self FreeForAllRoom
---@param roomNumber roomNumber
---@param leaderboard Leaderboard?
---@param clock fun(): number the current time in seconds
---@param playersPerMatch integer?
function(self, roomNumber, leaderboard, clock, playersPerMatch)
  self.roomNumber = roomNumber
  self.name = "Free for all"
  self.leaderboard = leaderboard
  self.clock = clock
  self.playersPerMatch = playersPerMatch or self.PLAYERS_PER_MATCH
  self.players = {}
  self.spectators = {}
  self.win_counts = {}
  self.lastTurns = {}
  self.turnCount = 0
  self.matchCount = 0
  self.nextUpdateTime = 0
  self.gameMode = GameModes.getJSONData(GameModes.createFreeForAll(self.playersPerMatch))

  Signal.turnIntoEmitter(self)
  self:createSignal("matchStart")
  self:createSignal("matchEnd")
end)

FreeForAllRoom.PLAYERS_PER_MATCH = 20
FreeForAllRoom.SECONDS_BETWEEN_MATCHES = 15
FreeForAllRoom.SECONDS_BETWEEN_UPDATES = 1 / 60

---@return "waiting" | "playing"
function FreeForAllRoom:getState()
  if self.game then
    return "playing"
  end
  return "waiting"
end

-- Adds the player, who gets a running match's inputs until now with its replay, so everyone else gets them first
---@param player ServerPlayer
function FreeForAllRoom:addPlayer(player)
  local game = self.game
  if game then
    self:sendBundle(game:takeBundle())
  end

  self.players[#self.players + 1] = player
  self.win_counts[#self.win_counts + 1] = 0
  self.lastTurns[#self.lastTurns + 1] = 0
  player:addToRoom(self)
  player:setState("free for all")
  logger.info(player.name .. " joined the free for all room, which has " .. #self.players .. " players now")

  self:scheduleMatch()
  self:sendUpdate()
  if game then
    player:sendJson(self:createLoadMatchMessage(game))
  end
end

-- The player gives up if they play, which the match goes on after
---@param player ServerPlayer
---@param reason string?
function FreeForAllRoom:removePlayer(player, reason)
  local index = tableUtils.indexOf(self.players, player)
  assert(index, player.name .. " isn't in the free for all room")
  local game = self.game
  if game then
    game:removePlayer(player)
  end
  table.remove(self.players, index)
  table.remove(self.win_counts, index)
  table.remove(self.lastTurns, index)
  player:removeFromRoom(self, reason)
  logger.info(player.name .. " left the free for all room, which has " .. #self.players .. " players now")

  self:scheduleMatch()
  self:sendUpdate()
end

-- Sets when the next match starts if one can start and none is set, takes the time back if none can start
function FreeForAllRoom:scheduleMatch()
  if self.game or #self.players < 2 then
    self.nextMatchTime = nil
  elseif not self.nextMatchTime then
    self.nextMatchTime = self.clock() + self.SECONDS_BETWEEN_MATCHES
  end
end

-- Starts, begins and ends the matches when it is time to and sends the inputs in between
function FreeForAllRoom:update()
  local now = self.clock()
  if now < self.nextUpdateTime then
    return
  end
  self.nextUpdateTime = now + self.SECONDS_BETWEEN_UPDATES

  local game = self.game
  local nextMatchTime = self.nextMatchTime
  if game then
    self:updateGame(game, now)
  elseif nextMatchTime and now >= nextMatchTime then
    self:startMatch(now)
  end
end

---@param game FreeForAllGame
---@param now number
function FreeForAllRoom:updateGame(game, now)
  if game:hasBegun() then
    self:sendBundle(game:takeDueBundle(now))
  elseif game:canBegin(now) then
    game:begin(now)
    self:broadcastJson(ServerProtocol.beginMatch(self.roomNumber, game.matchNumber))
  end

  if game:isOver(now) then
    self:endMatch(game)
  end
end

-- Chooses who plays the next match: those whose last turn is the longest ago, in the order they joined if they had none
---@return integer[] indices in players
function FreeForAllRoom:choosePlayers()
  local indices = {}
  for i = 1, #self.players do
    indices[i] = i
  end
  table.sort(indices, function(a, b)
    if self.lastTurns[a] ~= self.lastTurns[b] then
      return self.lastTurns[a] < self.lastTurns[b]
    end
    return a < b
  end)
  for i = #indices, self.playersPerMatch + 1, -1 do
    indices[i] = nil
  end
  return indices
end

---@param now number
function FreeForAllRoom:startMatch(now)
  self.nextMatchTime = nil
  self.matchCount = self.matchCount + 1
  local chosen = self:choosePlayers()
  local matchPlayers = {}
  for i, index in ipairs(chosen) do
    matchPlayers[i] = self.players[index]
    self.turnCount = self.turnCount + 1
    self.lastTurns[index] = self.turnCount
  end
  logger.info("Starting free for all match " .. self.matchCount .. " with " .. #matchPlayers .. " players")

  local gameMode = GameModes.getJSONData(GameModes.createFreeForAll(#matchPlayers))
  local stageId = tableUtils.getRandomElement(matchPlayers).stage
  local game = FreeForAllGame(matchPlayers, self.matchCount, gameMode, stageId, now)
  for i, player in ipairs(matchPlayers) do
    game:addStackToReplay(i, self:createLevelData(player), LEVEL, self.win_counts[chosen[i]])
  end
  self.game = game

  self:broadcastJson(self:createLoadMatchMessage(game))
  self:emitSignal("matchStart")
end

-- Returns the health the player starts a match with, which falls by the same amount from each league to the next higher one
---@param player ServerPlayer
---@return integer
function FreeForAllRoom:getStartingHealth(player)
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

---@param player ServerPlayer
---@return LevelData
function FreeForAllRoom:createLevelData(player)
  local levelData = LevelPresets.getModern(LEVEL)
  levelData:setMaxHealth(self:getStartingHealth(player))
  levelData:setHealthLastsWholeMatch(true)
  levelData:setGarbageTakesHealth(true)
  return levelData
end

---@param game FreeForAllGame
function FreeForAllRoom:endMatch(game)
  game:finish()
  local winners = game:getWinners()
  for _, winner in ipairs(winners) do
    local index = tableUtils.indexOf(self.players, winner)
    if index then
      self.win_counts[index] = self.win_counts[index] + 1
    end
  end
  if #winners > 0 then
    local names = tableUtils.map(winners, function(winner) return winner.name end)
    logger.info(table.concat(names, " & ") .. " won free for all match " .. game.matchNumber)
  end

  self.game = nil
  self:emitSignal("matchEnd", game)
  self:scheduleMatch()
  self:sendUpdate()
end

-- Gives up on the running match after an error in it, without a result. The next one starts as after any other.
function FreeForAllRoom:dropMatch()
  self.game = nil
  self:scheduleMatch()
  self:sendUpdate()
end

-- Handles the messages that only make sense in this room
---@param message table
---@param sender ServerPlayer
---@return boolean wasHandled
function FreeForAllRoom:processMessage(message, sender)
  local game = self.game
  if message.loadedMatchNumber then
    if game then
      game:receiveLoaded(sender, message.loadedMatchNumber)
    end
  elseif message.checksum then
    if game then
      game:receiveChecksum(sender, message.checksum)
    end
  elseif message.freeForAllResult then
    if game then
      game:receiveResult(sender, message.freeForAllResult.matchNumber, message.freeForAllResult)
    end
  else
    return false
  end
  return true
end

---@param input string
---@param sender ServerPlayer
function FreeForAllRoom:broadcastInput(input, sender)
  local game = self.game
  if game then
    game:receiveInput(sender, input)
  end
end

---@param body string? the body of an input bundle, nil sends nothing
function FreeForAllRoom:sendBundle(body)
  if body then
    local message = NetworkProtocol.markedMessageForTypeAndBody(NetworkProtocol.serverMessageTypes.inputBundle.prefix, body)
    for _, player in ipairs(self.players) do
      player:send(message)
    end
  end
end

---@param message table
function FreeForAllRoom:broadcastJson(message)
  for _, player in ipairs(self.players) do
    player:sendJson(message)
  end
end

-- Tells everyone in the room who is in it and when the next match starts
function FreeForAllRoom:sendUpdate()
  local secondsUntilMatch = self.nextMatchTime and self.nextMatchTime - self.clock()
  self:broadcastJson(ServerProtocol.updateFreeForAllRoom(self, secondsUntilMatch))
end

---@param game FreeForAllGame
---@return table message
function FreeForAllRoom:createLoadMatchMessage(game)
  local replay = game:getPartialReplay(COMPRESS_REPLAYS_ENABLED)
  return ServerProtocol.loadMatch(self.roomNumber, game.matchNumber, game:hasBegun(), replay)
end

---@return string
function FreeForAllRoom:toString()
  local names = tableUtils.map(self.players, function(player) return player.name end)
  return self.name .. "\nRoom number:" .. self.roomNumber .. "\nMatch:" .. self.matchCount .. "\nPlayers:" .. table.concat(names, ", ")
end

return FreeForAllRoom
