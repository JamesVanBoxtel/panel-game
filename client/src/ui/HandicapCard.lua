local class = require("common.lib.class")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local HandicapLimits = require("common.data.HandicapLimits")
local Layout = require("client.src.ui.Layout")
local Notification = require("client.src.ui.Notification")
local Theme = require("client.src.mods.Theme")

local HOLD_SECONDS = 3.8
local SECONDS_BEFORE_CHANGES = 0.35
local SECONDS_BETWEEN_CHANGES = 0.45
local CHANGE_SECONDS = 0.8
local POP_SECONDS = 0.35
local GLOW_SECONDS = 0.9

local WIDTH = 330
local PADDING_X = 18
local PADDING_TOP = 10
local PADDING_BOTTOM = 16
local HEADING_HEIGHT = 28
local METER_HEIGHT = 48
local BAR_HEIGHT = 10
local BAR_RADIUS = 5
local TEXT_CENTER_Y = 18
local BAR_Y = 34
local NAME_WIDTH = 130
local PERCENT_WIDTH = 66
local CHANGE_WIDTH = 74
local ARROW_SIZE = 10

local TRACK_COLOR = {0.05, 0.07, 0.15}
local HEALTH_COLOR = {0.93, 0.27, 0.42}
local ATTACK_COLOR = {1, 0.74, 0.2}
local RAISED_COLOR = {0.4, 0.92, 0.5}
local LOWERED_COLOR = {1, 0.58, 0.32}
local UNCHANGED_COLOR = {0.65, 0.7, 0.82}

-- One multiplier of a handicap as the card shows it
---@class HandicapMeter
---@field name string localization key
---@field color number[]
---@field least number the multiplier at the left end of the bar
---@field most number the multiplier at its right end
---@field previous number? the multiplier before the last match, nil if there is no change to tell about
---@field current number
---@field shown number the multiplier the bar and the number are at, on its way from the previous to the current one
---@field changeScale number how large the change is written, growing from 0
---@field glow number how brightly the changed part of the bar shines, fading from 1

-- Returns a meter that is still at the previous multiplier, if there is one
---@param name string see HandicapMeter
---@param color number[]
---@param least number
---@param most number
---@param current number
---@param previous number?
---@return HandicapMeter
local function createMeter(name, color, least, most, current, previous)
  return {name = name, color = color, least = least, most = most, current = current, previous = previous,
          shown = previous or current, changeScale = 0, glow = 0}
end

---@class HandicapCardOptions
---@field handicap Handicap
---@field previousHandicap Handicap? the one before the last match, nil shows only the current one

-- A notification with the player's health and attack handicap, whose bars and numbers move from what they were before the last
-- match to what they are now. A bar fills from the mark of a player without a handicap.
---@class HandicapCard : Notification
---@field meters HandicapMeter[]
---@overload fun(options: HandicapCardOptions): HandicapCard
local HandicapCard = class(
---@param self HandicapCard
---@param options HandicapCardOptions
function(self, options)
  local handicap, previous = options.handicap, options.previousHandicap
  self.meters = {
    createMeter("handicap_health", HEALTH_COLOR, HandicapLimits.LEAST_HEALTH_MULTIPLIER, HandicapLimits.MOST_HEALTH_MULTIPLIER,
                handicap.healthMultiplier, previous and previous.healthMultiplier),
    createMeter("handicap_attacks", ATTACK_COLOR, HandicapLimits.LEAST_ATTACK_MULTIPLIER, HandicapLimits.MOST_ATTACK_MULTIPLIER,
                handicap.attackMultiplier, previous and previous.attackMultiplier),
  }
  self.holdSeconds = HOLD_SECONDS
  self.label:setText("handicap_heading", nil, true)
  self:setLayoutRule("sizing", {horizontal = Layout.fixed(WIDTH), vertical = Layout.fixed(self:getHeight())})
  self:setLayoutRule("padding", {left = PADDING_X, right = PADDING_X, top = PADDING_TOP, bottom = PADDING_BOTTOM})
  self:setLayoutRule("childAlignment", Layout.CENTER_HORIZONTALLY)
end, Notification)

-- Returns the height that fits the heading and the meters
---@return integer
function HandicapCard:getHeight()
  return PADDING_TOP + HEADING_HEIGHT + #self.meters * METER_HEIGHT + PADDING_BOTTOM
end

-- Moves one meter after the other from the previous multiplier to the current one
---@param animator Animator
---@param delay number seconds until the card is in its place
function HandicapCard:animateContent(animator, delay)
  local changeDelay = delay + SECONDS_BEFORE_CHANGES
  for _, meter in ipairs(self.meters) do
    if meter.previous then
      if meter.previous ~= meter.current then
        meter.glow = 1
        animator:to(meter, CHANGE_SECONDS, {shown = meter.current}):delay(changeDelay):ease("cubicinout")
        animator:to(meter, GLOW_SECONDS, {glow = 0}):delay(changeDelay + CHANGE_SECONDS + POP_SECONDS):ease("quadout")
      end
      animator:to(meter, POP_SECONDS, {changeScale = 1}):delay(changeDelay + CHANGE_SECONDS):ease("backout")
      changeDelay = changeDelay + SECONDS_BETWEEN_CHANGES
    end
  end
end

---@param multiplier number
---@return integer
local function getPercent(multiplier)
  return math.round(multiplier * 100)
end

-- Returns where a multiplier is on the meter's bar, on which every doubling is equally long
---@param meter HandicapMeter
---@param multiplier number
---@return number share of the bar's width
local function getShareOfBar(meter, multiplier)
  return math.log(multiplier / meter.least) / math.log(meter.most / meter.least)
end

-- Draws the part of a bar between two multipliers
---@param meter HandicapMeter
---@param from number
---@param to number
---@param width number of the whole bar
---@param color number[]
---@param alpha number
local function drawBarPart(meter, from, to, width, color, alpha)
  local left = getShareOfBar(meter, math.min(from, to)) * width
  local right = getShareOfBar(meter, math.max(from, to)) * width
  local radius = math.min(BAR_RADIUS, (right - left) / 2)
  GraphicsUtil.drawRectangle("fill", left, BAR_Y, right - left, BAR_HEIGHT, color[1], color[2], color[3], alpha, radius, radius)
end

-- Draws how much the last match changed the multiplier, with an arrow up or down
---@param meter HandicapMeter
---@param right number where it ends
local function drawChange(meter, right)
  local change = getPercent(meter.current) - getPercent(meter.previous)
  local text, color, tipY = "±0%", UNCHANGED_COLOR, 0
  if change > 0 then
    text, color, tipY = "+" .. change .. "%", RAISED_COLOR, -ARROW_SIZE / 2
  elseif change < 0 then
    text, color, tipY = change .. "%", LOWERED_COLOR, ARROW_SIZE / 2
  end
  local font = GAME.theme:getFont(Theme.FONT_NAMES.STRONG, 17)
  love.graphics.push("transform")
  love.graphics.translate(right - CHANGE_WIDTH / 2, TEXT_CENTER_Y)
  love.graphics.scale(meter.changeScale)
  GraphicsUtil.printWithinWidth(text, font, CHANGE_WIDTH / 2, 0, CHANGE_WIDTH - 2 * ARROW_SIZE, 1, color)
  if change ~= 0 then
    local textWidth = math.min(font:getWidth(text), CHANGE_WIDTH - 2 * ARROW_SIZE)
    local x = CHANGE_WIDTH / 2 - textWidth - ARROW_SIZE
    GraphicsUtil.setColor(color[1], color[2], color[3], 1)
    love.graphics.polygon("fill", x - ARROW_SIZE / 2, -tipY, x + ARROW_SIZE / 2, -tipY, x, tipY)
    GraphicsUtil.setColor(1, 1, 1, 1)
  end
  love.graphics.pop()
end

-- Draws the meter's name, change and number over its bar
---@param meter HandicapMeter
---@param width number
local function drawMeter(meter, width)
  GraphicsUtil.printWithinWidth(loc(meter.name), GAME.theme:getFont(Theme.FONT_NAMES.STRONG, 17), 0, TEXT_CENTER_Y, NAME_WIDTH, 0)
  GraphicsUtil.printWithinWidth(getPercent(meter.shown) .. "%", GAME.theme:getFont(Theme.FONT_NAMES.HEADING, 22), width, TEXT_CENTER_Y,
                                PERCENT_WIDTH, 1)
  if meter.changeScale > 0 then
    drawChange(meter, width - PERCENT_WIDTH - ARROW_SIZE)
  end

  GraphicsUtil.drawRectangle("fill", 0, BAR_Y, width, BAR_HEIGHT, TRACK_COLOR[1], TRACK_COLOR[2], TRACK_COLOR[3], 1, BAR_RADIUS, BAR_RADIUS)
  drawBarPart(meter, 1, meter.shown, width, meter.color, 1)
  if meter.glow > 0 then
    drawBarPart(meter, meter.previous, meter.shown, width, {1, 1, 1}, meter.glow * 0.85)
  end
  local markX = math.min(math.max(getShareOfBar(meter, 1) * width, 1), width - 1)
  GraphicsUtil.drawRectangle("fill", markX - 1, BAR_Y - 3, 2, BAR_HEIGHT + 6, 1, 1, 1, 0.9)
end

-- Draws the card and the meters under its heading
function HandicapCard:drawSelf()
  Notification.drawSelf(self)
  for i, meter in ipairs(self.meters) do
    love.graphics.push("transform")
    love.graphics.translate(PADDING_X, PADDING_TOP + HEADING_HEIGHT + (i - 1) * METER_HEIGHT)
    drawMeter(meter, self.layoutRect.width - 2 * PADDING_X)
    love.graphics.pop()
  end
end

return HandicapCard
