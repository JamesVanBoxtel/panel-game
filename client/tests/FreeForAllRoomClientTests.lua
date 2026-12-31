---@diagnostic disable: invisible, inject-field
local BattleRoom = require("client.src.BattleRoom")
local ClientProtocol = require("common.network.ClientProtocol")
local FreeForAllRoomScene = require("client.src.scenes.FreeForAllRoomScene")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local LeagueHealthLevels = require("server.LeagueHealthLevels")
local logger = require("common.lib.logger")
local MainMenuScene = require("client.src.scenes.MainMenuScene")
local MockPersistence = require("server.tests.MockPersistence")
local NotificationCenter = require("client.src.ui.NotificationCenter")
local NetworkProtocol = require("common.network.NetworkProtocol")
local SceneRecorder = require("client.tests.SceneRecorder")
local ServerMessages = require("client.src.network.ServerMessages")
local ServerTesting = require("server.tests.ServerTesting")
local Signal = require("common.lib.signal")
local SoundController = require("client.src.music.SoundController")
local TestUtils = require("common.tests.TestUtils")

local assertEqual = TestUtils.assertEqual

-- A server with a free for all room Alice waits in, and Bob's client that hears from it without a connection between them
---@class RoomTest
---@field server Server
---@field serverRoom Room
---@field levels LeagueHealthLevels the server room's
---@field alice ServerPlayer
---@field bob ServerPlayer the player on this client
---@field room BattleRoom
---@field countdown ClientMatchCountdown
---@field navigationStack NavigationStack
---@field handicapCards HandicapCard[] the cards the room showed, oldest first
---@field leaveCount integer how often the client told the server that it leaves

---@param test RoomTest
local function deliverToServer(test, message)
  ServerTesting.receiveMessage(test.bob, message.messageText)
end

---@param test RoomTest
---@return table netClient
local function createNetClient(test)
  local netClient = {}
  Signal.turnIntoEmitter(netClient)
  netClient:createSignal("clientDisconnected")
  function netClient:sendInput(input)
    assert(test.serverRoom.game):receiveInput(test.bob, input)
  end
  function netClient:sendMatchResult(matchNumber, places, performances, gameOverClock)
    deliverToServer(test, ClientProtocol.sendMatchResult(test.room.roomNumber, matchNumber, places, performances, gameOverClock))
  end
  function netClient:sendFreeForAllSettings()
    deliverToServer(test, ClientProtocol.sendPlayerSettings(ServerMessages.toServerMenuState(GAME.localPlayer)))
  end
  function netClient:leaveRoom()
    test.leaveCount = test.leaveCount + 1
  end
  function netClient:isConnected()
    return true
  end
  function netClient:unregisterPlayerUpdates() end
  return netClient
end

-- Hands the client what the server sent Bob
---@param test RoomTest
local function deliverToClient(test)
  repeat
    local messages, inputs = ServerTesting.takeSentMessages(test.bob)
    for _, messageText in ipairs(messages) do
      local message = ServerMessages.sanitizeMessage(messageText)
      if message.freeForAllRoomUpdate then
        test.countdown:receiveUpdate(message.freeForAllRoomUpdate)
      elseif message.matchLoad then
        test.room:loadMatch(message.matchLoad.matchNumber, message.matchLoad.replay, message.matchLoad.hasBegun)
        deliverToServer(test, ClientProtocol.sendMatchLoaded(test.room.roomNumber, message.matchLoad.matchNumber))
      elseif message.matchBegin then
        assert(assert(test.room.match).serverConnection):begin()
      end
    end
    for _, input in ipairs(inputs) do
      local _, body = NetworkProtocol.getMessageFromString(input, true)
      local match = test.room.match
      if match then
        assert(match.serverConnection):receiveInputBundle(assert(body))
      end
    end
  until #messages == 0
end

---@param test RoomTest
---@param seconds number
local function advance(test, seconds)
  test.server.now = test.server.now + seconds
  test.server:update()
  deliverToClient(test)
  SceneRecorder.settle()
end

---@param testFunction fun(test: RoomTest)
local function runInRoom(testFunction)
  SceneRecorder.runOnStack(MainMenuScene(), function(_, stack)
    local test = {leaveCount = 0, navigationStack = stack}
    local server = ServerTesting.getTestServer()
    server.now = 1000
    server.clock = function() return server.now end
    local serverRoom = server:openFreeForAllRoom()
    test.server = server
    test.serverRoom = serverRoom
    test.levels = LeagueHealthLevels(nil, MockPersistence)
    serverRoom.levels = test.levels
    test.bob = ServerTesting.login(server, ServerTesting.players[1])
    test.alice = ServerTesting.login(server, ServerTesting.players[2])
    ServerTesting.clearOutgoingMessages({test.bob, test.alice})
    local publicId = GAME.localPlayer.publicId
    GAME.localPlayer.publicId = test.bob.publicPlayerID
    local netClient = GAME.netClient
    GAME.netClient = createNetClient(test)
    local notificationCenter = GAME.notificationCenter
    test.handicapCards = {}
    GAME.notificationCenter = NotificationCenter({})
    ---@param card HandicapCard
    GAME.notificationCenter.add = function(_, card)
      test.handicapCards[#test.handicapCards + 1] = card
    end
    test.room, test.countdown = BattleRoom.createFreeForAll(serverRoom.roomNumber)
    GAME.netClient.room = test.room
    stack:push(test.countdown.scene)
    SceneRecorder.settle()

    testFunction(test)

    test.room:shutdown()
    GAME.netClient = netClient
    GAME.notificationCenter = notificationCenter
    GAME.localPlayer.publicId = publicId
  end)
end

---@param test RoomTest
---@param player ServerPlayer
local function join(test, player)
  ServerTesting.receiveMessage(player, ClientProtocol.requestSpectate(player.name, test.room.roomNumber).messageText)
  advance(test, 0.1)
end

---@param test RoomTest
---@param player ServerPlayer
local function leave(test, player)
  test.server:removePlayerFromRoom(player, test.serverRoom)
end

---@param test RoomTest
local function sendAlicesLoaded(test)
  local message = ClientProtocol.sendMatchLoaded(test.room.roomNumber, test.serverRoom.matchCount)
  ServerTesting.receiveMessage(test.alice, message.messageText)
  advance(test, 0.1)
end

local function testTheRoomShowsWhoIsInItAndWhatItWaitsFor()
  runInRoom(function(test)
    join(test, test.bob)
    local menuRows = test.countdown.scene.menuRows
    assertEqual(#menuRows.shownRows, 1, "Players shown when alone")
    assertEqual(test.countdown.scene:getStatus(), loc("ffa_waiting_for_players"), "Status when alone")
    join(test, test.alice)
    assertEqual(#menuRows.shownRows, 2, "Players shown after Alice joined")
    assertEqual(menuRows.shownRows[2].title, "Alice", "The second player shown")
    assert(assert(menuRows.shownRows[2].badgeCaption):sub(1, 1) ~= "#", "the win count's caption isn't a localized text")
    assert(test.countdown.nextMatchTime, "the next match has no time although two players are in the room")
  end)
  logger.trace("passed test testTheRoomShowsWhoIsInItAndWhatItWaitsFor")
end

-- The match loads with Bob's stack local, begins once everyone loaded it, and is over when Alice gives up, after which the
-- next one takes its place
local function testMatchesFollowEachOther()
  runInRoom(function(test)
    join(test, test.bob)
    join(test, test.alice)
    advance(test, 15.1)
    local match = assert(test.room.match, "the first match didn't load")
    assert(match:isWaitingToBegin(), "the first match began before Alice loaded it")
    assert(match.stacks[1].is_local and not match.stacks[2].is_local, "Bob's stack isn't the only local one")
    assert(not match:isOnlyWatched(), "Bob plays in the match")
    sendAlicesLoaded(test)
    assert(not match:isWaitingToBegin(), "the match didn't begin although everyone loaded it")

    for _ = 1, 30 do
      match:run()
      assert(test.serverRoom.game):receiveInput(test.alice, KeyDataEncoding.idle)
      advance(test, 1 / 60)
    end
    assertEqual(match.stacks[1].engine.clock, 30, "Frames Bob played")

    leave(test, test.alice)
    for _ = 1, 30 do
      match:run()
      advance(test, 1 / 60)
    end
    assert(match.ended, "the match isn't over although Alice gave up")
    assertEqual(assert(match:getWinningTeam())[1], match.stacks[1].player, "The winner")
    advance(test, 0.1)
    assertEqual(test.room.players[1]:getWinCountForDisplay(), 1, "Bob's wins")

    join(test, test.alice)
    advance(test, 15.1)
    assert(test.room.match and test.room.match ~= match, "the second match didn't load")
    assertEqual(#test.navigationStack.scenes, 3, "Scenes on the stack with the second match shown")
  end)
  logger.trace("passed test testMatchesFollowEachOther")
end

-- Returns what the newest handicap card shows of a multiplier, and checks how many cards there have been
---@param test RoomTest
---@param cardCount integer
---@param meterNumber integer 1 for health, 2 for attacks
---@return HandicapMeter
local function getMeterOfNewestCard(test, cardCount, meterNumber)
  assertEqual(#test.handicapCards, cardCount, "Handicap cards shown")
  return test.handicapCards[cardCount].meters[meterNumber]
end

local function testTheHandicapIsShownOnJoiningAndAfterAMatch()
  runInRoom(function(test)
    join(test, test.bob)
    assertEqual(getMeterOfNewestCard(test, 1, 1).current, 1, "Health on joining")
    assertEqual(getMeterOfNewestCard(test, 1, 1).previous, nil, "Earlier health on joining")
    join(test, test.alice)
    advance(test, 15.1)
    sendAlicesLoaded(test)
    assertEqual(#test.handicapCards, 1, "Handicap cards while a match runs")

    local handicap = test.levels.handicaps:getHandicap(test.bob.userId)
    handicap.healthMultiplier, handicap.attackMultiplier = 1.1, 1.21
    test.serverRoom:endMatch(assert(test.serverRoom.game))
    deliverToClient(test)
    local health, attacks = getMeterOfNewestCard(test, 2, 1), getMeterOfNewestCard(test, 2, 2)
    assertEqual(health.previous, 1, "Health before the match")
    assertEqual(health.shown, 1, "Health the animation starts at")
    assertEqual(health.current, 1.1, "Health after the match")
    assertEqual(attacks.current, 1.21, "Attacks after the match")

    test.serverRoom.intermission:onPlayersChanged(test.serverRoom)
    deliverToClient(test)
    assertEqual(#test.handicapCards, 2, "Handicap cards after an update without a match")
    handicap.healthMultiplier, handicap.attackMultiplier = 1, 1
  end)
  logger.trace("passed test testTheHandicapIsShownOnJoiningAndAfterAMatch")
end

local function testTheMatchKnowsEveryonesHandicap()
  runInRoom(function(test)
    join(test, test.bob)
    join(test, test.alice)
    local handicap = test.levels.handicaps:getHandicap(test.alice.userId)
    handicap.healthMultiplier, handicap.attackMultiplier = 1.5, 1.21
    advance(test, 15.1)
    handicap.healthMultiplier, handicap.attackMultiplier = 1, 1
    local match = assert(test.room.match)
    local bobs, alices = assert(match.players[1].handicap), assert(match.players[2].handicap)
    assertEqual(bobs.healthMultiplier, 1, "Bob's health")
    assertEqual(alices.healthMultiplier, 1.5, "Alice's health")
    assertEqual(alices.attackMultiplier, 1.21, "Alice's attacks")
    local handicapInReplay = assert(match.stacks[2]:toReplayMetadata(2).handicap)
    assertEqual(handicapInReplay.healthMultiplier, 1.5, "Alice's health in the client's replay")
  end)
  logger.trace("passed test testTheMatchKnowsEveryonesHandicap")
end

-- Alice gives up and joins again, so another match follows 15 seconds later. Until then the room shows the results.
local function testTheResultsAreShownBetweenMatches()
  runInRoom(function(test)
    join(test, test.bob)
    join(test, test.alice)
    advance(test, 15.1)
    sendAlicesLoaded(test)
    local match = assert(test.room.match)
    local scene = test.countdown.scene
    assertEqual(scene.page, scene.playersPage, "The page shown before any match ended")
    leave(test, test.alice)
    join(test, test.alice)
    for _ = 1, 30 do
      match:run()
      advance(test, 1 / 60)
    end
    assert(match.ended, "the match isn't over although Alice gave up")
    advance(test, 0.1)

    assertEqual(scene.page, scene.resultsPage, "The page shown between the matches")
    local resultsTable = assert(scene.resultsTable)
    assertEqual(resultsTable.title, scene:getStatus(), "The title of the results")
    local results = resultsTable.results
    assertEqual(#results, 2, "Players in the results")
    assertEqual(results[1].name, "Bob", "The first, as both sent nothing and Bob won")
    assertEqual(results[1].isOwn, true, "Bob's result is this client's")
    assertEqual(results[1].place, 1, "Bob's place")
    assertEqual(results[2].place, 2, "Alice's place")

    advance(test, 14)
    assertEqual(test.room.match, nil, "The match after 14 seconds")
    advance(test, 1.1)
    assert(test.room.match, "the next match didn't load after 15 seconds")
  end)
  logger.trace("passed test testTheResultsAreShownBetweenMatches")
end

-- Bob's inputs reach the server last, so his match is decided by a bundle and not by a frame it runs
local function testAMatchDecidedByTheLastBundleIsReported()
  runInRoom(function(test)
    join(test, test.bob)
    join(test, test.alice)
    advance(test, 15.1)
    sendAlicesLoaded(test)
    local lateInputs = {}
    local netClient = GAME.netClient
    local sendInput = netClient.sendInput
    netClient.sendInput = function(_, input)
      lateInputs[#lateInputs + 1] = input
    end
    leave(test, test.alice)
    local match = assert(test.room.match)
    for _ = 1, 30 do
      match:run()
      advance(test, 1 / 60)
    end
    assert(not match.ended, "the match is over although Bob's inputs aren't final")

    netClient.sendInput = sendInput
    for _, input in ipairs(lateInputs) do
      netClient:sendInput(input)
    end
    advance(test, 1 / 60)
    match:run()
    assert(match.ended, "the end of the match wasn't handled")
    advance(test, 0.1)
    assertEqual(test.room.players[1]:getWinCountForDisplay(), 1, "Bob's wins")
  end)
  logger.trace("passed test testAMatchDecidedByTheLastBundleIsReported")
end

-- Bob gave up by leaving, so after joining again he only watches the match he was in, to its end
local function testAPlayerWhoLeftWatchesTheirMatchAfterJoiningAgain()
  runInRoom(function(test)
    join(test, test.bob)
    join(test, test.alice)
    advance(test, 15.1)
    sendAlicesLoaded(test)
    leave(test, test.bob)
    join(test, test.bob)

    local match = assert(test.room.match)
    assert(match:isOnlyWatched(), "Bob plays again although he gave up")
    for _ = 1, 30 do
      assert(test.serverRoom.game):receiveInput(test.alice, KeyDataEncoding.idle)
      advance(test, 1 / 60)
      match:run()
    end
    assert(match.ended, "the match isn't over although Bob gave up")
    assertEqual(assert(match:getWinningTeam())[1], match.stacks[2].player, "The winner")
  end)
  logger.trace("passed test testAPlayerWhoLeftWatchesTheirMatchAfterJoiningAgain")
end

-- Alice still loads the match when Bob leaves and comes back, which gives him no controls as he gave up already
local function testAPlayerWhoLeftWhileLoadingOnlyWatches()
  runInRoom(function(test)
    join(test, test.bob)
    join(test, test.alice)
    advance(test, 15.1)
    advance(test, 0.1)
    leave(test, test.bob)
    join(test, test.bob)
    local match = assert(test.room.match)
    assert(match:isWaitingToBegin() and match:isOnlyWatched(), "Bob plays although he gave up")

    sendAlicesLoaded(test)
    for _ = 1, 30 do
      assert(test.serverRoom.game):receiveInput(test.alice, KeyDataEncoding.idle)
      advance(test, 1 / 60)
      match:run()
    end
    assert(match.ended, "the match isn't over although Bob gave up")
  end)
  logger.trace("passed test testAPlayerWhoLeftWhileLoadingOnlyWatches")
end

-- Returns the ids of two characters that are no bundles
---@return string
---@return string
local function findTwoCharacterIds()
  local ids = {}
  for id, character in pairs(characters) do
    if not character:isBundle() then
      ids[#ids + 1] = id
    end
  end
  return assert(ids[1]), assert(ids[2])
end

local function testCharactersArePickedAgainAfterAMatch()
  local settings = GAME.localPlayer.settings
  local selectedId, currentId = settings.selectedCharacterId, settings.characterId
  runInRoom(function(test)
    join(test, test.bob)
    join(test, test.alice)
    advance(test, 15.1)
    sendAlicesLoaded(test)
    local match = assert(test.room.match)
    settings.characterId, settings.selectedCharacterId = findTwoCharacterIds()
    settings.lockCharacterAndStage = nil
    leave(test, test.alice)
    for _ = 1, 30 do
      match:run()
      advance(test, 1 / 60)
    end
    assert(match.ended, "the match isn't over although Alice gave up")
    join(test, test.alice)

    assertEqual(test.bob.character, settings.selectedCharacterId, "Bob's character on the server")
    assertEqual(test.room.players[1].settings.characterId, settings.selectedCharacterId, "Bob's character in the room")
  end)
  settings.selectedCharacterId, settings.characterId = selectedId, currentId
  logger.trace("passed test testCharactersArePickedAgainAfterAMatch")
end

-- Closing the scene that catches up with a match, which is silent, turns the sound on again
local function testTheSoundComesBackWhenCatchingUpIsCutShort()
  local masterVolume = config.master_volume
  config.master_volume = 1
  runInRoom(function(test)
    join(test, test.bob)
    join(test, test.alice)
    advance(test, 15.1)
    sendAlicesLoaded(test)
    leave(test, test.bob)
    join(test, test.bob)
    test.navigationStack:getActiveScene():update(0)
    assert(GAME.muteSound, "catching up is silent")
    test.room:leave()
    SceneRecorder.settle()
    assert(not GAME.muteSound, "the sound is still off after leaving")
  end)
  SoundController:setMasterVolume(masterVolume)
  logger.trace("passed test testTheSoundComesBackWhenCatchingUpIsCutShort")
end

local function testLeavingClosesTheMatchAndTheRoom()
  runInRoom(function(test)
    join(test, test.bob)
    join(test, test.alice)
    advance(test, 15.1)
    test.room:leave()
    SceneRecorder.settle()
    assertEqual(test.leaveCount, 1, "Times the server was told")
    assert(not test.navigationStack:isTopScene(FreeForAllRoomScene), "the room is still shown")
    assertEqual(#test.navigationStack.scenes, 1, "Scenes left on the stack")
  end)
  logger.trace("passed test testLeavingClosesTheMatchAndTheRoom")
end

testTheRoomShowsWhoIsInItAndWhatItWaitsFor()
testMatchesFollowEachOther()
testTheHandicapIsShownOnJoiningAndAfterAMatch()
testTheMatchKnowsEveryonesHandicap()
testTheResultsAreShownBetweenMatches()
testAMatchDecidedByTheLastBundleIsReported()
testAPlayerWhoLeftWatchesTheirMatchAfterJoiningAgain()
testAPlayerWhoLeftWhileLoadingOnlyWatches()
testCharactersArePickedAgainAfterAMatch()
testTheSoundComesBackWhenCatchingUpIsCutShort()
testLeavingClosesTheMatchAndTheRoom()
