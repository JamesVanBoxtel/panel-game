local class = require("common.lib.class")
local Scene = require("client.src.scenes.Scene")
local ui = require("client.src.ui")
local InputSource = require("client.src.input.InputSource")

-- The always open room between its matches: who is in it with the matches they won, under what the room waits for
---@class FreeForAllRoomScene : Scene
---@field battleRoom BattleRoom
---@field countdown ClientMatchCountdown
---@field menuRows MenuRows
---@field page MenuPage
---@field shownStatus string what the page says the room waits for
---@overload fun(sceneParams: {battleRoom: BattleRoom, countdown: ClientMatchCountdown}): FreeForAllRoomScene
local FreeForAllRoomScene = class(
---@param self FreeForAllRoomScene
---@param sceneParams {battleRoom: BattleRoom, countdown: ClientMatchCountdown}
function(self, sceneParams)
  self.battleRoom = sceneParams.battleRoom
  self.countdown = sceneParams.countdown
  self.music = {"select_screen", "main"}
  self:setMenuBackground()
  self.shownStatus = self:getStatus()
  self.menuRows = ui.MenuRows({
    rows = function() return self:createRows() end,
    heading = function() return self.shownStatus end,
    hasOneLineRows = true,
  })
  self.page = ui.MenuPage({content = self.menuRows, onBack = function() self.battleRoom:leave() end})
  self:showPage(self.page)
  self.uiRoot:focusChild(self.page, InputSource.anyPlayer)
end, Scene)

FreeForAllRoomScene.name = "FreeForAllRoomScene"

-- Returns the title of the screen
---@return string
function FreeForAllRoomScene:getTitle()
  return loc("rp_mode_free_for_all")
end

-- Creates a row for every player in the room, with their win count
---@return MenuRow[]
function FreeForAllRoomScene:createRows()
  local rows = {}
  for i, player in ipairs(self.battleRoom.players) do
    rows[i] = {
      title = player.name,
      translate = false,
      key = player.publicId,
      badge = tostring(player:getWinCountForDisplay()),
      badgeCaption = loc("ss_win_count"),
      isOwn = player.publicId == GAME.localPlayer.publicId,
    }
  end
  return rows
end

-- Returns what the room waits for: the running match, the start of the next one, or more players
---@return string
function FreeForAllRoomScene:getStatus()
  if self.countdown.isMatchRunning then
    return loc("ffa_match_running")
  elseif self.countdown.nextMatchTime then
    local seconds = math.max(0, math.ceil(self.countdown.nextMatchTime - love.timer.getTime()))
    return loc("ffa_next_match", seconds)
  end
  return loc("ffa_waiting_for_players")
end

-- Shows who is in the room and what it waits for right now
function FreeForAllRoomScene:showRoom()
  self.shownStatus = self:getStatus()
  self.menuRows:refresh()
end

-- Shows the room again when what it waits for changed
---@param dt number
function FreeForAllRoomScene:update(dt)
  if self:getStatus() ~= self.shownStatus then
    self:showRoom()
  end
end

return FreeForAllRoomScene
