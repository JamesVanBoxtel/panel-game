local PATH = (...):gsub('%.[^%.]+$', '')
local UiElement = require(PATH .. ".UIElement")
local class = require("common.lib.class")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local MatchPlates = require("client.src.graphics.MatchPlates")
local Theme = require("client.src.mods.Theme")

local PADDING = 10
local MAX_WIDTH = 48

---@class WinCountPlateOptions : UiElementOptions
---@field players MatchParticipant[]
---@field teamNumber integer
---@field height number

-- How often a team won, in its color. Whoever lays it out sizes its width by getFittingWidth.
---@class WinCountPlate : UiElement
---@field players MatchParticipant[] of the team
---@field teamNumber integer see Theme:getTeamColor
---@field height number
---@overload fun(options: WinCountPlateOptions): WinCountPlate
local WinCountPlate = class(
---@param self WinCountPlate
---@param options WinCountPlateOptions
function(self, options)
  self.players = options.players
  self.teamNumber = options.teamNumber
  self.height = options.height
end, UiElement)

WinCountPlate.TYPE = "WinCountPlate"

-- Returns the highest win count of the team's players, who may have joined at different times
---@return string
function WinCountPlate:getText()
  local winCount = 0
  for _, player in ipairs(self.players) do
    winCount = math.max(winCount, player:getWinCountForDisplay())
  end
  return tostring(winCount)
end

-- Returns the font that fits the plate's height
---@return love.Font
function WinCountPlate:getFont()
  return GAME.theme:getFont(Theme.FONT_NAMES.HEADING, math.floor(self.height * 0.66))
end

-- Returns how wide the plate has to be
---@return number width for the win count, in which a long one is written smaller
function WinCountPlate:getFittingWidth()
  local fittingWidth = self:getFont():getWidth(self:getText()) + 2 * PADDING
  return math.min(math.max(self.height, fittingWidth), MAX_WIDTH)
end

-- Draws the win count on the plate, in the team's color
function WinCountPlate:drawSelf()
  local width, height = self.layoutRect.width, self.layoutRect.height
  MatchPlates.drawRoundedPlate(0, 0, width, height, height / 4, height / 20)
  GraphicsUtil.printWithinWidth(self:getText(), self:getFont(), width / 2, height / 2, width - PADDING, 0.5,
                           GAME.theme:getTeamColor(self.teamNumber))
end

return WinCountPlate
