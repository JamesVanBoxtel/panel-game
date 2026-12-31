local class = require("common.lib.class")
local LevelData = require("common.data.LevelData")
local tableUtils = require("common.lib.tableUtils")

-- Has the players of a room pick their settings between matches. A local room starts its match once everyone is ready.
---@class ClientCharacterSelect : ClientIntermission
---@field package room BattleRoom
---@overload fun(room: BattleRoom): ClientCharacterSelect
local ClientCharacterSelect = class(
---@param self ClientCharacterSelect
---@param room BattleRoom
function(self, room)
  self.room = room
end)

-- Loads the mods the players chose and starts a local room's match once everyone is ready; the server starts an
-- online room's
function ClientCharacterSelect:update()
  self.room:updateLoadingState()
  self:refreshReadyStates()
  if self:isEveryoneReady() and not self.room.online then
    self.room:startMatch()
  end
end

-- Marks the local players who are ready to start; the others tell theirs over the network
function ClientCharacterSelect:refreshReadyStates()
  local isEveryoneRemoteReady = tableUtils.trueForAll(self.room.players, function(p)
    if p.isLocal then
      return true
    end
    return p.hasLoaded and p.settings.wantsReady
  end)

  local canPlayersStart = isEveryoneRemoteReady and self.room.allAssetsLoaded
  for _, player in ipairs(self.room.players) do
    if player.isLocal then
      local hasInput = player.inputConfiguration or player.settings.inputMethod == "touch"
      local wantsToStart = canPlayersStart and player.settings.wantsReady
      player:setReady(wantsToStart and (hasInput or not player.human))
    end
  end
end

-- Returns if every player is ready
---@return boolean
function ClientCharacterSelect:isEveryoneReady()
  return tableUtils.trueForAll(self.room.players, function(player) return player.ready end)
end

-- Gives the room's players their settings in the match the server started, which may have changed since this client last heard.
-- Mods aren't matched to the server's: they can only differ when a chosen mod is missing on this client.
---@param replay ReplayV3
function ClientCharacterSelect:applyReplaySettings(replay)
  for _, player in ipairs(self.room.players) do
    if player.human then
      local stack = replay.stacks[player.playerNumber]
      local metadata = tableUtils.first(replay.metadata.stacks, function(s) return s.stackIndex == player.playerNumber end)
      if metadata and metadata.level and metadata.level ~= player.settings.level then
        player:setLevel(metadata.level)
      end
      if LevelData.validate(stack.levelData) and not LevelData.__eq(stack.levelData, player.settings.levelData) then
        setmetatable(stack.levelData, LevelData)
        player:setLevelData(stack.levelData)
      end
      if stack.inputMethod ~= player.settings.inputMethod then
        -- Touch is unclaimed on every return to character select, so a player who readies up with it last, or takes that back,
        -- can have a setting here that differs from what the server started the match with.
        player:setInputMethod(stack.inputMethod)
      end
      if player.isLocal and not player.inputConfiguration then
        self:restoreInputConfigurationForMatch(player)
      end
    end
  end
end

-- Gives a player who lost their input configuration while the server started the match one that fits their input method
---@param player Player
function ClientCharacterSelect:restoreInputConfigurationForMatch(player)
  local lastUsedInputConfiguration = player.lastUsedInputConfiguration
  if player.settings.inputMethod == "touch" then
    player:restrictInputs(GAME.input.getTouchInputConfiguration())
  elseif lastUsedInputConfiguration then
    -- the other clients already play the match with the server's input method, so a touch configuration can't be used
    assert(lastUsedInputConfiguration.deviceType ~= "touch",
           "Player's input configuration does not match input method " .. player.settings.inputMethod .. " sent by server.")
    player:restrictInputs(lastUsedInputConfiguration)
  end
end

-- Drops a match a spectator is behind on or still catching up with, so that its end doesn't end the next one
function ClientCharacterSelect:closeMatch()
  local match = self.room.match
  if match then
    match:disconnectSignal("matchEnded", self.room)
    match:deinit()
    self.room.match = nil
  end
end

-- Returns the players of the room, with the settings they have in the match the server started
---@param replay ReplayV3
---@return Player[]
function ClientCharacterSelect:prepareMatchPlayers(replay)
  self:applyReplaySettings(replay)
  return self.room.players
end

-- Has the players get ready again once the match ended
---@param match ClientMatch
function ClientCharacterSelect:onMatchCreated(match)
  for _, player in ipairs(self.room.players) do
    match:connectSignal("matchEnded", player, player.onMatchEnded)
  end
end

return ClientCharacterSelect
