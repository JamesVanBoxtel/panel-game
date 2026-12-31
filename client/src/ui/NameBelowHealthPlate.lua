local PATH = (...):gsub('%.[^%.]+$', '')
local UiElement = require(PATH .. ".UIElement")
local Layout = require(PATH .. ".Layout")
local class = require("common.lib.class")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local MatchPlates = require("client.src.graphics.MatchPlates")
local Theme = require("client.src.mods.Theme")

---@class NameBelowHealthPlateOptions : UiElementOptions
---@field stack ClientStack
---@field match ClientMatch
---@field width number
---@field healthHeight number 0 for no health
---@field nameHeight number 0 for no name
---@field handicapHeight number 0 for no handicap

-- The health below a small stack, large, and its name over its handicap on a plate reaching out from under that, or only those
-- if the stack has only 1 health. The place of a stack that is out replaces its health.
-- That of a winner, or of any stack without room for health, is before the name.
---@class NameBelowHealthPlate : UiElement
---@field stack ClientStack
---@field match ClientMatch
---@field healthHeight number 0 for no health
---@field nameHeight number 0 for no name
---@field handicapHeight number below the name, 0 for no handicap
---@overload fun(options: NameBelowHealthPlateOptions): NameBelowHealthPlate
local NameBelowHealthPlate = class(
---@param self NameBelowHealthPlate
---@param options NameBelowHealthPlateOptions
function(self, options)
  self.stack = options.stack
  self.match = options.match
  self.healthHeight = options.healthHeight
  self.nameHeight = options.nameHeight
  self.handicapHeight = options.handicapHeight
  local height = options.healthHeight + options.nameHeight + options.handicapHeight
  self:setLayoutRule("sizing", Layout.fixedSize(options.width, height))
end, UiElement)

NameBelowHealthPlate.TYPE = "NameBelowHealthPlate"

-- Draws the health and the name and handicap below it, or the place the stack finished in where its health was
function NameBelowHealthPlate:drawSelf()
  local stack = self.stack
  local scale = stack.gfxScale
  local width, height = self.layoutRect.width, self.layoutRect.height
  local place = self.match.engine:getPlaceOfStack(stack.engine.which)
  local placeReplacingHealth
  local isUsingHealthRoom = false
  if self.healthHeight > 0 then
    placeReplacingHealth = MatchPlates.getPlaceReplacingHealth(stack, place)
    isUsingHealthRoom = placeReplacingHealth ~= nil or stack:hasHealthToSpare()
  end
  if self.nameHeight > 0 then
    local nameBottom = height - self.handicapHeight
    local top, centerY = 0, nameBottom / 2
    if isUsingHealthRoom then
      top, centerY = self.healthHeight / 2, nameBottom - (self.nameHeight + scale) / 2
    end
    MatchPlates.drawRoundedPlate(0, top, width, height - top, 4 * scale, scale)
    local font = GAME.theme:getFont(Theme.FONT_NAMES.STRONG, math.floor(self.nameHeight * 0.8))
    local text = MatchPlates.getNameText(stack)
    if not placeReplacingHealth then
      text = MatchPlates.getNameText(stack, place)
    end
    GraphicsUtil.printWithinWidth(text, font, width / 2, centerY, width - 6 * scale, 0.5, MatchPlates.getNameColor(stack))
    local handicap = stack.player.handicap
    if handicap and self.handicapHeight > 0 then
      MatchPlates.drawHandicap(handicap, width / 2, nameBottom + self.handicapHeight / 2 - 2 * scale, width - 6 * scale,
                               math.floor(self.handicapHeight * 0.85))
    end
  end
  if placeReplacingHealth then
    MatchPlates.drawFramedPlate(stack, 0, 0, width, self.healthHeight)
    MatchPlates.drawPlace(stack, placeReplacingHealth, 0, self.healthHeight / 2, width, self.healthHeight, "center")
  elseif isUsingHealthRoom then
    MatchPlates.drawHealthPlate(stack, 0, 0, width, self.healthHeight)
    MatchPlates.drawHealthNumber(stack, 0, self.healthHeight / 2, width, self.healthHeight, "center")
  end
end

return NameBelowHealthPlate
