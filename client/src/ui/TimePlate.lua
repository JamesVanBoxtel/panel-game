local PATH = (...):gsub('%.[^%.]+$', '')
local UiElement = require(PATH .. ".UIElement")
local class = require("common.lib.class")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local MatchPlates = require("client.src.graphics.MatchPlates")

local CHARACTER_SPACING = 0
local PADDING = 12

---@class TimePlateOptions : UiElementOptions
---@field match ClientMatch

-- The time of a match in the theme's time numbers, smaller if they wouldn't fit the plate.
---@class TimePlate : UiElement
---@field match ClientMatch
---@overload fun(options: TimePlateOptions): TimePlate
local TimePlate = class(
---@param self TimePlate
---@param options TimePlateOptions
function(self, options)
  self.match = options.match
end, UiElement)

TimePlate.TYPE = "TimePlate"
TimePlate.WIDTH = 170
TimePlate.HEIGHT = 40

-- Draws the match's time on the plate, smaller than the theme sets it if it wouldn't fit
function TimePlate:drawSelf()
  local width, height = self.layoutRect.width, self.layoutRect.height
  MatchPlates.drawRoundedPlate(0, 0, width, height, height / 4, height / 20)
  local time = self.match:getTimeText()
  local theme = themes[config.theme]
  local fontMap = theme.fontMaps.time
  local scale = math.min(theme.time_Scale, (width - PADDING) / (#time * fontMap.charWidth), height / fontMap.charHeight)
  GraphicsUtil.drawPixelFont(time, fontMap, width / 2, (height - fontMap.charHeight * scale) / 2, scale, scale, "center",
                             CHARACTER_SPACING)
end

return TimePlate
