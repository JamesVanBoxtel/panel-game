---@diagnostic disable: invisible, inject-field
local ClientProtocol = require("common.network.ClientProtocol")
local FreeForAllRoom = require("server.FreeForAllRoom")
local GameModes = require("common.data.GameModes")
local InputBundle = require("common.network.InputBundle")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local Leaderboard = require("server.Leaderboard")
local MockPersistence = require("server.tests.MockPersistence")
local ReplayV3 = require("common.data.ReplayV3")
local ServerTesting = require("server.tests.ServerTesting")
local tableUtils = require("common.lib.tableUtils")

COMPRESS_REPLAYS_ENABLED = true

local LEFT = KeyDataEncoding.left
local GIVE_UP = KeyDataEncoding.giveUp

-- A server with a free for all room whose clock only moves when a test says so
---@return Server server
---@return FreeForAllRoom room
local function createServer()
  local server = ServerTesting.getTestServer()
  server.now = 1000
  server.clock = function() return server.now end
  server:openFreeForAllRoom(3)
  return server, assert(server.freeForAllRoom)
end

---@param server Server
---@param seconds number
local function advance(server, seconds)
  server.now = server.now + seconds
  server:update()
end

---@param server Server
---@param room FreeForAllRoom
---@param playerCount integer
---@return ServerPlayer[]
local function joinPlayers(server, room, playerCount)
  local players = {}
  for i = 1, playerCount do
    players[i] = ServerTesting.login(server, ServerTesting.players[i])
    ServerTesting.receiveMessage(players[i], ClientProtocol.requestSpectate(players[i].name, room.roomNumber).messageText)
    server:update()
  end
  return players
end

---@param messages table[]
---@param type string
---@return table? content of the last message of the type
local function findContent(messages, type)
  local content
  for _, message in ipairs(messages) do
    if message.type == type then
      content = message.content
    end
  end
  return content
end

---@param room FreeForAllRoom
---@param players ServerPlayer[]
---@param matchNumber integer
local function sendLoaded(room, players, matchNumber)
  for _, player in ipairs(players) do
    ServerTesting.receiveMessage(player, ClientProtocol.sendMatchLoaded(room.roomNumber, matchNumber).messageText)
  end
end

---@param server Server
---@param room FreeForAllRoom
---@param players ServerPlayer[]
local function startMatch(server, room, players)
  advance(server, 15.1)
  sendLoaded(room, players, room.matchCount)
  advance(server, 0.1)
  ServerTesting.clearOutgoingMessages(players)
end

---@param player ServerPlayer
---@param playerNumber integer
---@return string inputs of the player number that the server sent player
local function takeInputsOf(player, playerNumber)
  local _, bundles = ServerTesting.takeSentMessages(player)
  local inputs = ""
  for _, message in ipairs(bundles) do
    local body = message:match("^B(.*)←J←$")
    inputs = inputs .. InputBundle.decode(body)[playerNumber]
  end
  return inputs
end

---@param room FreeForAllRoom
---@param player ServerPlayer
---@param places integer[]
local function sendResult(room, player, places)
  ServerTesting.receiveMessage(player, ClientProtocol.sendMatchResult(room.roomNumber, room.matchCount, places, 500).messageText)
end

local function testMatchStartsWithTwoPlayers()
  local server, room = createServer()
  local players = joinPlayers(server, room, 1)
  advance(server, 60)
  assert(room.game == nil, "one player waits for another")

  players[2] = ServerTesting.login(server, ServerTesting.players[2])
  ServerTesting.receiveMessage(players[2], ClientProtocol.requestSpectate(players[2].name, room.roomNumber).messageText)
  server:update()
  local update = findContent(ServerTesting.takeSentMessages(players[1]), "freeForAllRoomUpdate")
  assert(update and #update.players == 2 and update.secondsUntilMatch == 15 and not update.isMatchRunning)

  advance(server, 14)
  assert(room.game == nil)
  advance(server, 1.1)
  local load = findContent(ServerTesting.takeSentMessages(players[1]), "matchLoad")
  assert(load and load.matchNumber == 1 and not load.hasBegun)
  assert(#load.replay.stacks == 2 and #load.replay.rules.teams == 2)
  assert(load.replay.stacks[1].levelData.healthLastsWholeMatch and load.replay.stacks[1].levelData.garbageTakesHealth)
  assert(load.replay.stacks[1].levelData.maxHealth == 300, "players without a league start with 300 health")

  sendLoaded(room, {players[1]}, 1)
  advance(server, 1)
  assert(not findContent(ServerTesting.takeSentMessages(players[1]), "matchBegin"))
  sendLoaded(room, {players[2]}, 1)
  advance(server, 1)
  local begin = assert(findContent(ServerTesting.takeSentMessages(players[1]), "matchBegin"))
  assert(begin.matchNumber == 1)
end

local function testStartingHealthFallsEvenlyFromTheLowestToTheHighestLeague()
  local server, room = createServer()
  local players = joinPlayers(server, room, 1)
  local leaderboard = Leaderboard(GameModes.getPreset(GameModes.IDs.TWO_PLAYER_VS), MockPersistence)
  local leagueRoom = FreeForAllRoom(1, leaderboard, server.clock)
  local healthByRating = {[900] = 500, [1125] = 443, [1275] = 386, [1425] = 329, [1575] = 271, [1725] = 214, [1875] = 157, [2025] = 100}
  for rating, health in pairs(healthByRating) do
    leaderboard.players[players[1].userId] = {user_name = players[1].name, rating = rating, placement_done = true}
    local levelData = leagueRoom:createLevelData(players[1])
    assert(levelData.maxHealth == health, "a rating of " .. rating .. " starts with " .. levelData.maxHealth .. " health")
  end
end

local function testPlayerWhoDoesNotLoadGivesUp()
  local server, room = createServer()
  local players = joinPlayers(server, room, 3)
  advance(server, 15.1)
  ServerTesting.clearOutgoingMessages(players)
  sendLoaded(room, {players[1], players[2]}, 1)
  advance(server, 9.8)
  local game = assert(room.game)
  assert(not game:hasBegun())
  advance(server, 0.3)
  assert(game:hasBegun())
  sendLoaded(room, {players[3]}, 1)
  ServerTesting.receiveInput(players[3], LEFT)
  advance(server, 0.1)
  assert(takeInputsOf(players[1], 3) == GIVE_UP)
end

local function testInputsReachEveryoneAndLeavingGivesUp()
  local server, room = createServer()
  local players = joinPlayers(server, room, 3)
  startMatch(server, room, players)
  ServerTesting.receiveInput(players[2], LEFT)
  ServerTesting.receiveInput(players[3], LEFT)
  advance(server, 0.1)
  ServerTesting.receiveMessage(players[2], ClientProtocol.leaveRoom().messageText)
  advance(server, 0.1)

  assert(players[2].state == "lobby" and players[2].room == nil)
  assert(room.game, "the match goes on without the player who left")
  assert(takeInputsOf(players[1], 2) == LEFT .. GIVE_UP)
  assert(takeInputsOf(players[3], 3) == LEFT, "players get their own inputs back")

  server:closeConnection(players[3].connection, "disconnect")
  advance(server, 0.1)
  assert(takeInputsOf(players[1], 3) == GIVE_UP)
end

local function testPlayerWhoJoinsDuringAMatchGetsEveryInputOnce()
  local server, room = createServer()
  local players = joinPlayers(server, room, 2)
  startMatch(server, room, players)
  for _ = 1, 3 do
    ServerTesting.receiveInput(players[1], LEFT)
  end
  advance(server, 0.1)
  ServerTesting.receiveInput(players[1], LEFT)
  server:processMessages()
  players[3] = ServerTesting.login(server, ServerTesting.players[3])
  ServerTesting.receiveMessage(players[3], ClientProtocol.requestSpectate(players[3].name, room.roomNumber).messageText)
  server:update()

  local load = assert(findContent(ServerTesting.takeSentMessages(players[3]), "matchLoad"))
  assert(load.hasBegun and load.replay.stacks[1].inputs == LEFT .. "4")
  assert(takeInputsOf(players[1], 1) == LEFT:rep(4))

  ServerTesting.receiveInput(players[1], LEFT)
  advance(server, 0.1)
  assert(takeInputsOf(players[3], 1) == LEFT)
  assert(takeInputsOf(players[1], 1) == LEFT)
end

local function testInputsFromTheLastMatchAreIgnored()
  local server, room = createServer()
  local players = joinPlayers(server, room, 2)
  startMatch(server, room, players)
  sendResult(room, players[1], {1, 2})
  sendResult(room, players[2], {1, 2})
  advance(server, 0.1)
  advance(server, 15.1)
  sendLoaded(room, {players[2]}, 2)
  advance(server, 10.1)
  ServerTesting.receiveInput(players[1], LEFT)
  sendLoaded(room, {players[1]}, 1)
  ServerTesting.receiveInput(players[1], LEFT)
  advance(server, 0.1)
  assert(takeInputsOf(players[2], 1) == GIVE_UP)
end

local function testMatchEndsWithTheMostReportedResult()
  local persistedGame
  local originalPersistReplay = MockPersistence.persistReplay
  MockPersistence.persistReplay = function(game) persistedGame = game end

  local server, room = createServer()
  local players = joinPlayers(server, room, 3)
  startMatch(server, room, players)
  ServerTesting.receiveInput(players[1], LEFT)
  local warnings = ServerTesting.collectLogs(function()
    sendResult(room, players[1], {1, 2, 3})
    advance(server, 1)
    assert(room.game)
    sendResult(room, players[2], {2, 1, 3})
    sendResult(room, players[3], {1, 2, 3})
    advance(server, 1)
  end)
  MockPersistence.persistReplay = originalPersistReplay

  assert(room.game == nil)
  assert(persistedGame.winnerIndex == 1 and persistedGame.replay.metadata.winnerIndex == 1)
  assert(persistedGame.replay.stacks[1].inputs == LEFT .. "1")
  assert(ServerTesting.countMatching(warnings, "results differ") == 1)
  local update = assert(findContent(ServerTesting.takeSentMessages(players[1]), "freeForAllRoomUpdate"))
  assert(update.secondsUntilMatch == 15 and update.players[1].winCount == 1)

  startMatch(server, room, players)
  local game = assert(room.game)
  assert(game.matchNumber == 2 and game:hasBegun())
end

-- Everyone in the room plays for themselves until it can make teams, so the match is given its teams here.
local function testEveryPlayerOfTheWinningTeamWins()
  local persistedReplay
  local originalPersistReplay = MockPersistence.persistReplay
  MockPersistence.persistReplay = function(game) persistedReplay = game.replay end

  local server, room = createServer()
  local players = joinPlayers(server, room, 3)
  startMatch(server, room, players)
  local game = assert(room.game)
  game.replay.rules.teams = {{1}, {2, 3}}
  for _, player in ipairs(players) do
    sendResult(room, player, {2, 1, 1})
  end
  advance(server, 1)
  MockPersistence.persistReplay = originalPersistReplay

  local replay = ReplayV3.createFromTable(json.decode(json.encode(persistedReplay)), true)
  local teams = assert(replay.rules.teams)
  assert(#teams == 2 and #teams[2] == 2)
  assert(replay.metadata.winnerIndex == 2 and replay.metadata.winnerId == players[2].publicPlayerID)
  assert(not ReplayV3.isWinner(replay, 1) and ReplayV3.isWinner(replay, 2) and ReplayV3.isWinner(replay, 3))
  assert(table.concat(room.win_counts, " ") == "0 1 1", table.concat(room.win_counts, " "))
end

local function testNobodyWinsWhenTheLastTeamsGoOutTogether()
  local server, room = createServer()
  local players = joinPlayers(server, room, 3)
  startMatch(server, room, players)
  local game = assert(room.game)
  game.replay.rules.teams = {{1}, {2, 3}}
  for _, player in ipairs(players) do
    sendResult(room, player, {1, 1, 1})
  end
  advance(server, 1)
  assert(game.winnerIndex == nil and game.replay.metadata.winnerIndex == nil and not game.replay.metadata.incomplete)
  assert(table.concat(room.win_counts, " ") == "0 0 0")
end

local function testMatchEndsWithoutTheResultOfAClientThatHangs()
  local server, room = createServer()
  local players = joinPlayers(server, room, 2)
  startMatch(server, room, players)
  ServerTesting.receiveInput(players[2], GIVE_UP)
  advance(server, 0.1)
  sendResult(room, players[1], {1, 2})
  advance(server, 4.8)
  assert(room.game)
  advance(server, 0.3)
  assert(room.game == nil and room.win_counts[1] == 1)
end

local function testMatchEndsWhenEveryoneLeft()
  local server, room = createServer()
  local players = joinPlayers(server, room, 2)
  startMatch(server, room, players)
  ServerTesting.receiveMessage(players[1], ClientProtocol.leaveRoom().messageText)
  ServerTesting.receiveMessage(players[2], ClientProtocol.leaveRoom().messageText)
  advance(server, 0.1)
  assert(room.game == nil and room.nextMatchTime == nil)
  assert(server:lobbyStateV2().rooms[room.roomNumber], "the room stays open")
end

local function testDifferentChecksumsAreLogged()
  local server, room = createServer()
  local players = joinPlayers(server, room, 3)
  local roomNumber = room.roomNumber
  startMatch(server, room, players)
  for i, player in ipairs(players) do
    ServerTesting.receiveMessage(player, ClientProtocol.sendMatchChecksum(roomNumber, 1, 600, "same").messageText)
    ServerTesting.receiveMessage(player, ClientProtocol.sendMatchChecksum(roomNumber, 1, 1200, "odd" .. i % 2).messageText)
    sendResult(room, player, {1, 2, 3})
  end
  local warnings = ServerTesting.collectLogs(function()
    advance(server, 1)
  end)
  assert(ServerTesting.countMatching(warnings, "checksums of frame 1200 differ: odd1 from Bob on") == 1)
  assert(ServerTesting.countMatching(warnings, "Desync") == 1)
end

local function testAnUnknownInputMethodIsPlayedAsAController()
  local server, room = createServer()
  local players = joinPlayers(server, room, 2)
  ServerTesting.receiveMessage(players[1], {menu_state = {inputMethod = "mouse"}})
  startMatch(server, room, players)
  ServerTesting.receiveInput(players[1], LEFT)
  advance(server, 0.1)
  assert(takeInputsOf(players[2], 1) == LEFT)
end

local function testAResultWithAMissingPlaceIsRefused()
  local server, room = createServer()
  local players = joinPlayers(server, room, 2)
  startMatch(server, room, players)
  local message = json.encode(ClientProtocol.sendMatchResult(room.roomNumber, 1, {7, 1}, 5).messageText)
  local messageWithoutFirstPlace = message:gsub("%[7,1%]", "[null,1]")
  ServerTesting.receiveEncodedMessage(players[1], messageWithoutFirstPlace)
  sendResult(room, players[2], {2, 1})
  advance(server, 0.1)
  assert(#room.players == 1, "the server closes the connection of who sends it")
  assert(room.game == nil and room.win_counts[1] == 1)
end

local function testAnErrorDropsOnlyTheMatch()
  local server, room = createServer()
  local players = joinPlayers(server, room, 2)
  startMatch(server, room, players)
  local fail = function() error("broken match") end
  local game = assert(room.game)
  game.receiveInput = fail
  game.takeDueBundle = fail
  local errors = ServerTesting.collectLogs(function()
    ServerTesting.receiveInput(players[1], LEFT)
    advance(server, 0.1)
  end)
  assert(ServerTesting.countMatching(errors, "broken match") > 0)
  assert(room.game == nil and #room.players == 2)

  startMatch(server, room, players)
  local nextGame = assert(room.game)
  assert(nextGame:hasBegun(), "the next match should start as usual")
end

local function testAPlayerWhoLeftAndCameBackIsNotWaitedFor()
  local server, room = createServer()
  local players = joinPlayers(server, room, 3)
  startMatch(server, room, players)
  ServerTesting.receiveMessage(players[3], ClientProtocol.leaveRoom().messageText)
  server:update()
  ServerTesting.receiveMessage(players[3], ClientProtocol.requestSpectate(players[3].name, room.roomNumber).messageText)
  server:update()
  assert(#room.players == 3)
  sendResult(room, players[1], {1, 2, 3})
  sendResult(room, players[2], {1, 2, 3})
  advance(server, 0.1)
  assert(room.game == nil)
end

local function testEveryoneTakesTurnsAtWatchingWhenThereAreTooMany()
  local server, room = createServer()
  local players = joinPlayers(server, room, 5)
  local timesPlayed = {}
  for matchNumber = 1, 5 do
    startMatch(server, room, players)
    local game = assert(room.game)
    assert(game.matchNumber == matchNumber and #game.players == 3)
    for _, player in ipairs(game.players) do
      timesPlayed[player] = (timesPlayed[player] or 0) + 1
      sendResult(room, player, {1, 2, 3})
    end
    advance(server, 0.1)
    if matchNumber == 2 then
      assert(timesPlayed[players[4]] and timesPlayed[players[5]], "who watched the first match plays in the second")
    end
  end
  for i, player in ipairs(players) do
    assert(timesPlayed[player] == 3, player.name .. " played " .. tostring(timesPlayed[player]) .. " of 5 matches")
    assert(room.players[i] == player, "the room keeps the order players joined in")
  end
end

local function testMorePlayersThanAMatchHasWatch()
  local server, room = createServer()
  local players = joinPlayers(server, room, 4)
  advance(server, 15.1)
  local load = assert(findContent(ServerTesting.takeSentMessages(players[4]), "matchLoad"))
  assert(#load.replay.stacks == 3)
  sendLoaded(room, players, 1)
  advance(server, 0.1)
  assert(assert(room.game):hasBegun())
  ServerTesting.receiveInput(players[4], LEFT)
  ServerTesting.receiveMessage(players[4], ClientProtocol.leaveRoom().messageText)
  advance(server, 0.1)
  assert(room.game)
end

local function testLobbyShowsTheRoom()
  local server, room = createServer()
  local players = joinPlayers(server, room, 2)
  local lobbyRoom = server:lobbyStateV2().rooms[room.roomNumber]
  assert(lobbyRoom.gameModeId == GameModes.IDs.FREE_FOR_ALL)
  assert(tableUtils.deep_content_equal(lobbyRoom.players, {players[1].publicPlayerID, players[2].publicPlayerID}))
end

testMatchStartsWithTwoPlayers()
testStartingHealthFallsEvenlyFromTheLowestToTheHighestLeague()
testPlayerWhoDoesNotLoadGivesUp()
testInputsReachEveryoneAndLeavingGivesUp()
testPlayerWhoJoinsDuringAMatchGetsEveryInputOnce()
testInputsFromTheLastMatchAreIgnored()
testMatchEndsWithTheMostReportedResult()
testEveryPlayerOfTheWinningTeamWins()
testNobodyWinsWhenTheLastTeamsGoOutTogether()
testMatchEndsWithoutTheResultOfAClientThatHangs()
testMatchEndsWhenEveryoneLeft()
testDifferentChecksumsAreLogged()
testAnUnknownInputMethodIsPlayedAsAController()
testAResultWithAMissingPlaceIsRefused()
testAnErrorDropsOnlyTheMatch()
testAPlayerWhoLeftAndCameBackIsNotWaitedFor()
testEveryoneTakesTurnsAtWatchingWhenThereAreTooMany()
testMorePlayersThanAMatchHasWatch()
testLobbyShowsTheRoom()
