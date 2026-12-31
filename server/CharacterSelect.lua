local class = require("common.lib.class")
local logger = require("common.lib.logger")
local ServerProtocol = require("common.network.ServerProtocol")
local tableUtils = require("common.lib.tableUtils")
local ServerPlayer = require("server.Player")

-- Has the players of a room pick their settings between matches and starts a match once everyone is ready.
---@class CharacterSelect : Intermission
---@overload fun(): CharacterSelect
local CharacterSelect = class(function(self) end)

CharacterSelect.roomState = "character select"

-- Brings the players to character select and tells them about the room
---@param room Room
function CharacterSelect:onPlayersChanged(room)
  self:preparePlayers(room)
  room:broadcastJson(ServerProtocol.createRoom(room))
end

-- Brings every player to character select, not ready yet
---@param room Room
function CharacterSelect:preparePlayers(room)
  for _, player in ipairs(room.players) do
    player:setState("character select")
    player.cursor = "__Ready"
    player.ready = false
  end
end

-- Starts the match if the player was the last to get ready, tells the others about their settings otherwise
---@param room Room
---@param player ServerPlayer
function CharacterSelect:onPlayerSettingsUpdate(room, player)
  if room.game then
    return
  end
  if room.leaderboard then
    logger.debug("about to check for rating_adjustment_approval for " .. player.name)
    room.ranked, room.rankedReasons = room:rating_adjustment_approved()
    room:broadcastJson(ServerProtocol.updateRankedStatus(room.roomNumber, room.ranked, room.rankedReasons))
  end

  if tableUtils.trueForAll(room.players, ServerPlayer.isReady) then
    room:start_match()
  else
    room:broadcastJson(ServerProtocol.settingsUpdate(player, player:getSettings()), player)
  end
end

-- Returns that no match starts by itself
---@return number
function CharacterSelect:getNextMatchTime()
  return math.huge
end

-- Returns everyone in the room, who have to get ready again for the match after this one
---@param room Room
---@return ServerPlayer[]
function CharacterSelect:takeMatchPlayers(room)
  for _, player in ipairs(room.players) do
    player.wantsReady = false
  end
  return room.players
end

-- Goes back to character select and tells everyone the result
---@param room Room
---@param game ServerGame
function CharacterSelect:onMatchEnded(room, game)
  self:preparePlayers(room)
  room:broadcastJson(ServerProtocol.gameResult(game, room))
end

-- Goes back to character select from a match without a result and tells everyone but the sender why
---@param room Room
---@param abortMessage table
---@param sender ServerPlayer?
function CharacterSelect:onMatchDropped(room, abortMessage, sender)
  self:preparePlayers(room)
  room:broadcastJson(abortMessage, sender)
end

return CharacterSelect
