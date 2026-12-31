local PATH = (...):gsub('%.[^%.]+$', '')
local UiElement = require(PATH .. ".UIElement")
local Layout = require(PATH .. ".Layout")
local class = require("common.lib.class")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local MatchPlates = require("client.src.graphics.MatchPlates")
local StackLayout = require("client.src.graphics.StackLayout")
local Theme = require("client.src.mods.Theme")

local NAME_FONT_SIZE = 26
local HANDICAP_FONT_SIZE = 14
local NAME_RISE_OVER_HANDICAP = 7
local HANDICAP_DROP = 15

---@class NameAndHealthPlateOptions : UiElementOptions
---@field stack PlayerStack|ChallengeModePlayerStack
---@field match ClientMatch? to show the place of the stack once it has one

-- One plate below a stack of the usual size and its multibar, with its name over its handicap and, if it has more than 1, its health
-- at the outer end. The place of a stack that is out replaces its health, and that of a winner is before the name.
-- It floats there in a parent that covers the canvas, so it is created once the stack has its place.
---@class NameAndHealthPlate : UiElement
---@field stack PlayerStack|ChallengeModePlayerStack
---@field match ClientMatch?
---@overload fun(options: NameAndHealthPlateOptions): NameAndHealthPlate
local NameAndHealthPlate = class(
---@param self NameAndHealthPlate
---@param options NameAndHealthPlateOptions
function(self, options)
  self.stack = options.stack
  self.match = options.match
  self:placeBelowStack()
end, UiElement)

NameAndHealthPlate.TYPE = "NameAndHealthPlate"

-- Follows the stack to the place and size it has now
function NameAndHealthPlate:placeBelowStack()
  local area = StackLayout.getHealthArea(self.stack)
  self:setFixedSize(area.width, area.height)
  self:setLayoutRule("floating", Layout.floatAt("leftTop", area.x, area.y))
end

-- Draws the plate below the stack, with the place it finished in where its health was once it is out
function NameAndHealthPlate:drawSelf()
  local stack = self.stack
  -- the layout only has even places, while a stack's frame can be at an odd one
  local area = StackLayout.getHealthArea(stack)
  local screenX, screenY = self:getScreenPos()
  local left, top, width, height = area.x - screenX, area.y - screenY, area.width, area.height
  local centerY = top + height / 2
  local padding = MatchPlates.getTextPadding(stack)
  local nameLeft, nameRight = left + padding, left + width - padding
  local healthWidth = width * MatchPlates.HEALTH_SHARE_BESIDE_NAME
  local match = self.match
  local place = match and match.engine:getPlaceOfStack(stack.engine.which)
  local placeReplacingHealth = MatchPlates.getPlaceReplacingHealth(stack, place)
  if placeReplacingHealth then
    place = nil
    MatchPlates.drawFramedPlate(stack, left, top, width, height)
    if stack.mirror_x == 1 then
      nameLeft = MatchPlates.drawPlace(stack, placeReplacingHealth, left, centerY, healthWidth, height, "left")
    else
      nameRight = MatchPlates.drawPlace(stack, placeReplacingHealth, left + width - healthWidth, centerY, healthWidth, height, "right")
    end
  elseif stack:hasHealthToSpare() then
    MatchPlates.drawHealthPlate(stack, left, top, width, height)
    if stack.mirror_x == 1 then
      nameLeft = MatchPlates.drawHealthNumber(stack, left, centerY, healthWidth, height, "left")
    else
      nameRight = MatchPlates.drawHealthNumber(stack, left + width - healthWidth, centerY, healthWidth, height, "right")
    end
  else
    MatchPlates.drawFramedPlate(stack, left, top, width, height)
  end
  local font = GAME.theme:getFont(Theme.FONT_NAMES.STRONG, NAME_FONT_SIZE)
  local nameCenterX, nameWidth, nameCenterY = (nameLeft + nameRight) / 2, nameRight - nameLeft, centerY
  local handicap = stack.player.handicap
  if handicap then
    nameCenterY = centerY - NAME_RISE_OVER_HANDICAP
    MatchPlates.drawHandicap(handicap, nameCenterX, centerY + HANDICAP_DROP, nameWidth, HANDICAP_FONT_SIZE)
  end
  GraphicsUtil.printWithinWidth(MatchPlates.getNameText(stack, place), font, nameCenterX, nameCenterY, nameWidth, 0.5,
                                MatchPlates.getNameColor(stack))
end

return NameAndHealthPlate
