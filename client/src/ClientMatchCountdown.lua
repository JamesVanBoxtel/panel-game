local class = require("common.lib.class")
local tableUtils = require("common.lib.tableUtils")
local FreeForAllRoomScene = require("client.src.scenes.FreeForAllRoomScene")
local Player = require("client.src.Player")
local HandicapCard = require("client.src.ui.HandicapCard")
local MatchResults = require("client.src.MatchResults")

local SECONDS_ENDED_MATCH_IS_SHOWN = 3

-- Shows who is in a room between matches the server starts by itself, one after the other. Who joined since the last one started
-- watches until the next.
---@class ClientMatchCountdown : ClientIntermission
---@field scene FreeForAllRoomScene shown between the matches
---@field isMatchRunning boolean if the server runs a match
---@field nextMatchTime number? the love.timer time the next match starts at, nil while none is set
---@field package handicap Handicap? the local player's, nil until the server first told it
---@field package isHandicapDue boolean if the server's next word on the local player's handicap is shown, as they joined or played
---@field package room BattleRoom
---@field package shownMatch ClientMatch? the match whose scene is above the room's, which may have ended already
---@overload fun(room: BattleRoom): ClientMatchCountdown
local ClientMatchCountdown = class(
---@param self ClientMatchCountdown
---@param room BattleRoom
function(self, room)
  self.room = room
  self.isMatchRunning = false
  self.isHandicapDue = true
  self.scene = FreeForAllRoomScene({battleRoom = room, countdown = self})
  room.sceneParameters = {maxDisplayTime = SECONDS_ENDED_MATCH_IS_SHOWN}
end)

---@class FreeForAllRoomUpdate
---@field players {name: string, publicId: PublicPlayerID, winCount: integer, characterId: string, handicap: Handicap?}[]
---@field secondsUntilMatch number?
---@field isMatchRunning boolean

-- Takes over who is in the room, starting to load the characters they play so the next match starts quickly
---@param update FreeForAllRoomUpdate
function ClientMatchCountdown:receiveUpdate(update)
  local players = {}
  for i, playerInfo in ipairs(update.players) do
    local player = tableUtils.first(self.room.players, function(p) return p.publicId == playerInfo.publicId end)
    if not player then
      player = Player(playerInfo.name, playerInfo.publicId, false)
      player:setCharacter(playerInfo.characterId)
    elseif characters[playerInfo.characterId] then
      player:setCharacter(playerInfo.characterId)
    end
    player:setWinCount(playerInfo.winCount)
    players[i] = player
    if playerInfo.handicap and player.publicId == GAME.localPlayer.publicId then
      self:receiveHandicap(playerInfo.handicap, update.isMatchRunning)
    end
  end
  self.room.players = players
  self.isMatchRunning = update.isMatchRunning
  self.nextMatchTime = nil
  if update.secondsUntilMatch then
    self.nextMatchTime = love.timer.getTime() + update.secondsUntilMatch
  end
  self.scene:showRoom()
end

-- Shows the local player's handicap when they join, and what a match changed about it when one they played ended
---@param handicap Handicap
---@param isMatchRunning boolean
function ClientMatchCountdown:receiveHandicap(handicap, isMatchRunning)
  local previous = self.handicap
  local isChangeStillToCome = previous ~= nil and isMatchRunning
  self.handicap = handicap
  if self.isHandicapDue and not isChangeStillToCome then
    self.isHandicapDue = false
    GAME.notificationCenter:add(HandicapCard({handicap = handicap, previousHandicap = previous}))
  end
end

-- Does nothing, as the server counts down and the room loads the mods
function ClientMatchCountdown:update()
end

-- Takes the last match's scene off, which may still show its end, or go on where this client is far behind
function ClientMatchCountdown:closeMatch()
  local match = self.shownMatch
  self.shownMatch = nil
  self.room.match = nil
  if match and not GAME.navigationStack:isTopScene(FreeForAllRoomScene) then
    match:disconnectSignal("matchEnded", self.room)
    match:disconnectSignal("matchEnded", self)
    GAME.navigationStack:popTo(self.scene, nil, function() match:deinit() end)
  end
end

-- Returns the players of the match, who are only some of the room's. The local player plays with any device, unless the match
-- runs already or they gave it up.
---@param replay ReplayV3
---@param hasBegun boolean
---@return Player[]
function ClientMatchCountdown:prepareMatchPlayers(replay, hasBegun)
  local players = {}
  for i, metadata in ipairs(replay.metadata.stacks) do
    players[i] = Player.createFromReplayMetadata(metadata)
    players[i]:setInputMethod(replay.stacks[i].inputMethod)
    local hasGivenUp = replay.stacks[i].inputs ~= ""
    if not hasBegun and not hasGivenUp and players[i].publicId == GAME.localPlayer.publicId then
      self:giveControlsToPlayer(players[i])
    end
  end
  if not hasBegun then
    love.window.requestAttention()
  end
  return players
end

-- Makes the player the one who plays on this client, with any of its devices
---@param player Player
function ClientMatchCountdown:giveControlsToPlayer(player)
  player.isLocal = true
  self.isHandicapDue = true
  if player.settings.inputMethod == "touch" then
    player.inputConfiguration = GAME.input.getTouchInputConfiguration()
  else
    player.inputConfiguration = GAME.input.everyDevice
  end
end

---@param match ClientMatch
function ClientMatchCountdown:onMatchCreated(match)
  for _, stack in ipairs(match.stacks) do
    stack.hasTaunts = false
  end
  match:connectSignal("matchEnded", self, self.onMatchEnded)
  self.shownMatch = match
end

-- Keeps the results for the room's scene, and gives a local player who picked a random character or stage another one for the
-- next match
---@param match ClientMatch
function ClientMatchCountdown:onMatchEnded(match)
  if match.engine.aborted then
    return
  end
  self.scene:setResults(MatchResults.getRankedByGarbageSent(match))
  if match:hasLocalPlayer() then
    GAME.localPlayer:onMatchEnded(match)
    GAME.netClient:sendFreeForAllSettings()
  end
end

return ClientMatchCountdown
