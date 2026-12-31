local class = require("common.lib.class")
local Scene = require("client.src.scenes.Scene")
local ui = require("client.src.ui")
local InputSource = require("client.src.input.InputSource")

local RESULTS_MOST_WIDTH = 1080

-- The always open room between its matches: the results of the last one the client saw, or else who is in the room with the
-- matches they won, under what the room waits for
---@class FreeForAllRoomScene : Scene
---@field battleRoom BattleRoom
---@field countdown ClientMatchCountdown
---@field menuRows MenuRows
---@field page MenuPage the one shown of the two pages
---@field playersPage MenuPage
---@field resultsPage MenuPage? nil until a match ended
---@field resultsTable MatchResultsTable? on the results page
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
  self.playersPage = ui.MenuPage({content = self.menuRows, onBack = function() self.battleRoom:leave() end})
  self:showPage(self.playersPage)
  self.uiRoot:focusChild(self.playersPage, InputSource.anyPlayer)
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

-- Takes over the results of a match to show until the next one ends
---@param results PlayerResult[]
function FreeForAllRoomScene:setResults(results)
  self.resultsTable = ui.MatchResultsTable({results = results, title = self.shownStatus})
  self.resultsPage = ui.MenuPage({
    content = self.resultsTable,
    mostWidth = RESULTS_MOST_WIDTH,
    onBack = function() self.battleRoom:leave() end,
  })
  self:showRoom()
end

-- Returns the results if there are any, unless the room waits for more players: then who is in it matters
---@return MenuPage
function FreeForAllRoomScene:getPageToShow()
  local isWaitingForPlayers = not self.countdown.nextMatchTime and not self.countdown.isMatchRunning
  if self.resultsPage and not isWaitingForPlayers then
    return self.resultsPage
  end
  return self.playersPage
end

-- Shows the results or who is in the room, and what the room waits for right now
function FreeForAllRoomScene:showRoom()
  self.shownStatus = self:getStatus()
  self.menuRows:refresh()
  local resultsTable = self.resultsTable
  if resultsTable then
    resultsTable:setTitle(self.shownStatus)
  end
  local page = self:getPageToShow()
  if page ~= self.page then
    self.page:detach()
    self:showPage(page)
    self.uiRoot:focusChild(page, InputSource.anyPlayer)
    self:showPath(GAME.navigationStack:getPath(self))
  end
end

-- Shows the room again when what it waits for changed
---@param dt number
function FreeForAllRoomScene:update(dt)
  if self:getStatus() ~= self.shownStatus then
    self:showRoom()
  end
end

return FreeForAllRoomScene
