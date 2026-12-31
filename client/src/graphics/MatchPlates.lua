local DateFormat = require("client.src.DateFormat")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local HandicapStyle = require("client.src.graphics.HandicapStyle")
local StackLayout = require("client.src.graphics.StackLayout")
local Theme = require("client.src.mods.Theme")

local MEASURING_FONT_SIZE = 100
local FRAME_EDGE = 3.3
local HEART_HEIGHT_SHARE = 0.5
local HEALTH_GAP = 2.5
local HEART_WEIGHT = 0.3
local HANDICAP_ICON_SHARE = 0.85
local HANDICAP_ICON_OPACITY = 0.8
local HANDICAP_TEXT_COLOR = {0.84, 0.87, 0.96}

local PLATE_COLOR = {0.06, 0.07, 0.2}
local PLATE_BORDER_COLOR = {0.12, 0.29, 0.79}
local OUT_COLOR = {0.72, 0.74, 0.84}

---@class HealthColors
---@field remaining number[] of the part of the health a stack still has
---@field lost number[]

---@type HealthColors
local HIGH_HEALTH_COLORS = {remaining = {0.07, 0.48, 0.21}, lost = {0.04, 0.14, 0.09}}
---@type HealthColors
local HALF_HEALTH_COLORS = {remaining = {0.7, 0.36, 0}, lost = {0.18, 0.1, 0.02}}
---@type HealthColors
local LOW_HEALTH_COLORS = {remaining = {0.81, 0.07, 0.13}, lost = {0.21, 0.02, 0.06}}

-- Draws the parts that the plates of a match share: the plates themselves, health and its colors.
---@class MatchPlates
---@field HEALTH_SHARE_BESIDE_NAME number of the width of a plate that its health has beside a name
local MatchPlates = {}

MatchPlates.HEALTH_SHARE_BESIDE_NAME = 0.5

local framePartQuad = love.graphics.newQuad(0, 0, 1, 1, 1, 1)

-- Draws a plate with rounded corners and a border inside its area
---@param x number
---@param y number
---@param width number
---@param height number
---@param radius number
---@param border number
function MatchPlates.drawRoundedPlate(x, y, width, height, radius, border)
  local edge, fill = PLATE_BORDER_COLOR, PLATE_COLOR
  GraphicsUtil.drawRectangle("fill", x, y, width, height, edge[1], edge[2], edge[3], 1, radius, radius)
  GraphicsUtil.drawRectangle("fill", x + border, y + border, width - 2 * border, height - 2 * border, fill[1], fill[2], fill[3], 1,
                             radius - border, radius - border)
end

-- Returns how much of its health a stack has left, from 0 to 1.
---@param stack ClientStack
---@return number
local function getHealthShare(stack)
  return math.min(1, math.max(0, stack.engine.health) / stack:getMaxHealth())
end

-- Returns the colors that show how close a stack is to running out of health
---@param share number of the health that is left, from 0 to 1
---@return HealthColors
local function getHealthColors(share)
  if share > 0.5 then
    return HIGH_HEALTH_COLORS
  elseif share > 0.25 then
    return HALF_HEALTH_COLORS
  end
  return LOW_HEALTH_COLORS
end

-- Returns the color that shows whether the stack is out
---@param stack ClientStack
---@return number[]? color of the stack's name, nil for white
function MatchPlates.getNameColor(stack)
  if stack:game_ended() then
    return OUT_COLOR
  end
end

-- Draws the upper end of the stack's frame around an area, turned around for its lower edge and stretched in the middle.
---@param stack ClientStack
---@param x number
---@param y number
---@param width number at least that of the stack
---@param height number
local function drawFrameAround(stack, x, y, width, height)
  local frame = stack.assets.frame
  local imageWidth, imageHeight = frame:getDimensions()
  local halfWidth = StackLayout.BOARD_WIDTH * stack.gfxScale / 2
  local scale = 2 * halfWidth / imageWidth
  local quadHeight = height / 2 / scale
  for _, edge in ipairs({{y = y, yScale = scale}, {y = y + height, yScale = -scale}}) do
    framePartQuad:setViewport(0, 0, imageWidth / 2, quadHeight, imageWidth, imageHeight)
    GraphicsUtil.drawQuad(frame, framePartQuad, x, edge.y, 0, scale, edge.yScale)
    framePartQuad:setViewport(imageWidth / 2, 0, imageWidth / 2, quadHeight, imageWidth, imageHeight)
    GraphicsUtil.drawQuad(frame, framePartQuad, x + width - halfWidth, edge.y, 0, scale, edge.yScale)
    local middleWidth = width - 2 * halfWidth
    if middleWidth > 0 then
      framePartQuad:setViewport(imageWidth / 2 - 1, 0, 2, quadHeight, imageWidth, imageHeight)
      GraphicsUtil.drawQuad(frame, framePartQuad, x + halfWidth, edge.y, 0, middleWidth / 2, edge.yScale)
    end
  end
end

-- Draws a plate with the stack's own frame around it
---@param stack ClientStack whose frame is drawn around it
---@param x number
---@param y number
---@param width number at least that of the stack
---@param height number
function MatchPlates.drawFramedPlate(stack, x, y, width, height)
  local scale = stack.gfxScale
  GraphicsUtil.drawRectangle("fill", x + scale, y + scale, width - 2 * scale, height - 2 * scale, unpack(PLATE_COLOR))
  drawFrameAround(stack, x, y, width, height)
end

-- Draws a framed plate that empties with the stack's health, towards the side of the screen the stack is on.
---@param stack ClientStack
---@param x number
---@param y number
---@param width number
---@param height number
function MatchPlates.drawHealthPlate(stack, x, y, width, height)
  local share = getHealthShare(stack)
  local colors = getHealthColors(share)
  local inset = 2 * stack.gfxScale
  local innerWidth, innerHeight = width - 2 * inset, height - 2 * inset
  local leftX = x + inset
  if stack.mirror_x == -1 then
    leftX = leftX + innerWidth * (1 - share)
  end
  GraphicsUtil.drawRectangle("fill", x + inset, y + inset, innerWidth, innerHeight, unpack(colors.lost))
  GraphicsUtil.drawRectangle("fill", leftX, y + inset, innerWidth * share, innerHeight, unpack(colors.remaining))
  drawFrameAround(stack, x, y, width, height)
end

-- Returns the room to leave free at the ends of a framed plate
---@param stack ClientStack
---@return number padding between the end of a framed plate and what is written on it
function MatchPlates.getTextPadding(stack)
  return (FRAME_EDGE + HEALTH_GAP) * stack.gfxScale
end

---@class HealthNumberSizes
---@field fontSize number
---@field heartHeight number

-- Returns the largest sizes that a number of three digits and its heart fit an area of a plate with.
---@param scale number the gfxScale of the stack
---@param width number
---@param plateHeight number
---@return HealthNumberSizes
local function getFittingHealthSizes(scale, width, plateHeight)
  local heart = GAME.theme.images.IMG_heart
  local innerHeight = plateHeight - 2 * FRAME_EDGE * scale
  local heartHeight = innerHeight * HEART_HEIGHT_SHARE
  local heartWidth = heart:getWidth() * heartHeight / heart:getHeight()
  local digitsWidth = width - 2 * (FRAME_EDGE + HEALTH_GAP) * scale - HEALTH_GAP * scale - heartWidth

  local measuringFont = GAME.theme:getFont(Theme.FONT_NAMES.HEADING, MEASURING_FONT_SIZE)
  local _, _, digitTop, digitBottom = GraphicsUtil.getGlyphInk(measuringFont, "0")
  local fittingHeight = (innerHeight - 2 * scale) / (digitBottom - digitTop)
  local fittingWidth = digitsWidth / measuringFont:getWidth("000")
  return {fontSize = math.floor(MEASURING_FONT_SIZE * math.min(fittingHeight, fittingWidth)), heartHeight = heartHeight}
end

-- Returns the sizes of a stack's health in an area of its plate, never larger than that of a stack of the usual size.
---@param stack ClientStack
---@param width number
---@param plateHeight number
---@return HealthNumberSizes
local function getHealthSizes(stack, width, plateHeight)
  local sizes = getFittingHealthSizes(stack.gfxScale, width, plateHeight)
  local usualWidth, usualHeight = StackLayout.getHealthAreaSize(StackLayout.USUAL_SCALE)
  local usualSizes = getFittingHealthSizes(StackLayout.USUAL_SCALE, usualWidth * MatchPlates.HEALTH_SHARE_BESIDE_NAME, usualHeight)
  return {fontSize = math.min(sizes.fontSize, usualSizes.fontSize), heartHeight = math.min(sizes.heartHeight, usualSizes.heartHeight)}
end

-- Draws a stack's health in an area of its plate: a number as large as it may be and a small heart beside it.
---@param stack ClientStack
---@param x number
---@param centerY number
---@param width number has room for a number of three digits
---@param plateHeight number
---@param alignment "left"|"center"|"right" the end of the area that the heart is at, or center for the weight of number and heart in its middle
---@return number innerEnd of the room for a number of as many digits, the same whichever digits they are
function MatchPlates.drawHealthNumber(stack, x, centerY, width, plateHeight, alignment)
  local sizes = getHealthSizes(stack, width, plateHeight)
  local font = GAME.theme:getFont(Theme.FONT_NAMES.HEADING, sizes.fontSize)
  local heart = GAME.theme.images.IMG_heart
  local heartScale = sizes.heartHeight / heart:getHeight()
  local heartWidth = heart:getWidth() * heartScale
  local heartY = centerY - sizes.heartHeight / 2
  local gap = HEALTH_GAP * stack.gfxScale
  local padding = MatchPlates.getTextPadding(stack)
  local text = tostring(math.ceil(stack.engine.health))
  local textWidth = font:getWidth(text)
  local numberRoom = #text * font:getWidth("0")

  if alignment == "left" then
    local numberLeft = x + padding + heartWidth + gap
    local inkLeft = GraphicsUtil.getGlyphInk(font, text:sub(1, 1))
    GraphicsUtil.draw(heart, x + padding, heartY, 0, heartScale, heartScale)
    GraphicsUtil.printWithinWidth(text, font, numberLeft - inkLeft, centerY, textWidth, 0)
    return numberLeft + numberRoom
  end

  local numberRight = x + width - padding - heartWidth - gap
  if alignment == "center" then
    local numberWidth = #text * font:getWidth("0123456789") / 10
    local heartWeight = heartWidth * HEART_WEIGHT
    local weightCenter = (heartWeight * (gap + heartWidth / 2) - numberWidth * numberWidth / 2) / (numberWidth + heartWeight)
    numberRight = math.min(numberRight, x + width / 2 - weightCenter)
  end
  local lastDigit = text:sub(-1)
  local _, inkRight = GraphicsUtil.getGlyphInk(font, lastDigit)
  local emptyWidthRightOfInk = font:getWidth(lastDigit) - inkRight
  GraphicsUtil.draw(heart, numberRight + gap, heartY, 0, heartScale, heartScale)
  GraphicsUtil.printWithinWidth(text, font, numberRight + emptyWidthRightOfInk, centerY, textWidth, 1)
  return numberRight - numberRoom
end

-- Returns the place a stack's team finished in, if there is one to show in place of the stack's health: a winner keeps their health.
---@param stack ClientStack
---@param place integer?
---@return integer?
function MatchPlates.getPlaceReplacingHealth(stack, place)
  if stack:game_ended() or not stack:hasHealthToSpare() then
    return place
  end
end

-- Returns the name of the stack's player, after the place if one is given
---@param stack ClientStack
---@param placeBeforeName integer?
---@return string
function MatchPlates.getNameText(stack, placeBeforeName)
  if placeBeforeName then
    return DateFormat.formatOrdinal(placeBeforeName) .. "  " .. stack.player.name
  end
  return stack.player.name
end

-- Draws a handicap in small: a heart with the percentage of the usual health, garbage with that of the usual attacks
---@param handicap Handicap
---@param centerX number
---@param centerY number
---@param maxWidth number it is drawn smaller to fit
---@param fontSize integer
function MatchPlates.drawHandicap(handicap, centerX, centerY, maxWidth, fontSize)
  local images = GAME.theme.images
  local font = GAME.theme:getFont(Theme.FONT_NAMES.STRONG, fontSize)
  local parts = {
    {icon = images.IMG_heart, multiplier = handicap.healthMultiplier},
    {icon = images.IMG_gpm, multiplier = handicap.attackMultiplier},
  }
  local iconSize = fontSize * HANDICAP_ICON_SHARE
  local gap = fontSize * 0.25
  local partGap = fontSize * 0.7
  local width = partGap
  for _, part in ipairs(parts) do
    part.text = HandicapStyle.getPercent(part.multiplier) .. "%"
    part.textWidth = font:getWidth(part.text)
    width = width + iconSize + gap + part.textWidth
  end

  love.graphics.push("transform")
  love.graphics.translate(centerX, centerY)
  love.graphics.scale(math.min(1, maxWidth / width))
  local x = -width / 2
  for _, part in ipairs(parts) do
    local iconWidth, iconHeight = part.icon:getDimensions()
    GraphicsUtil.setColor(1, 1, 1, HANDICAP_ICON_OPACITY)
    GraphicsUtil.draw(part.icon, x, -iconSize / 2, 0, iconSize / iconWidth, iconSize / iconHeight)
    x = x + iconSize + gap
    GraphicsUtil.printWithinWidth(part.text, font, x, 0, part.textWidth, 0, HANDICAP_TEXT_COLOR)
    x = x + part.textWidth + partGap
  end
  love.graphics.pop()
end

-- Draws the place a stack's team finished in where its health was, in an area of a framed plate.
---@param stack ClientStack
---@param place integer
---@param x number
---@param centerY number
---@param width number
---@param plateHeight number
---@param alignment "left"|"center"|"right"
---@return number innerEnd of the text, for left and right
function MatchPlates.drawPlace(stack, place, x, centerY, width, plateHeight, alignment)
  local font = GAME.theme:getFont(Theme.FONT_NAMES.HEADING, getHealthSizes(stack, width, plateHeight).fontSize)
  local text = DateFormat.formatOrdinal(place)
  local padding = MatchPlates.getTextPadding(stack)
  local maxWidth = width - 2 * padding
  local textWidth = math.min(maxWidth, font:getWidth(text))
  if alignment == "left" then
    GraphicsUtil.printWithinWidth(text, font, x + padding, centerY, maxWidth, 0)
    return x + padding + textWidth
  elseif alignment == "center" then
    GraphicsUtil.printWithinWidth(text, font, x + width / 2, centerY, maxWidth, 0.5)
    return x + (width + textWidth) / 2
  end
  GraphicsUtil.printWithinWidth(text, font, x + width - padding, centerY, maxWidth, 1)
  return x + width - padding - textWidth
end

return MatchPlates
