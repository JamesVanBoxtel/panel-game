local PATH = (...):gsub('%.[^%.]+$', '')
local UiElement = require(PATH .. ".UIElement")
local NameBelowHealthPlate = require(PATH .. ".NameBelowHealthPlate")
local class = require("common.lib.class")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local Layout = require(PATH .. ".Layout")

local EDGE_WITHOUT_EFFECTS = 1

---@class StackCellOptions : UiElementOptions
---@field stack ClientStack
---@field match ClientMatch
---@field sizes StackGridSizes

-- A small stack in the grid of a match with more than two, between the room for its telegraph and its health and name.
-- Drawing its tree leaves it out: it stays on a canvas between its turns to be drawn there with redraw.
---@class StackCell : UiElement
---@field stack ClientStack
---@field match ClientMatch
---@field sideMargin number of the cell's half of the gap to the next one, which it also empties
---@field stackArea UiElement where the stack is
---@overload fun(options: StackCellOptions): StackCell
local StackCell = class(
---@param self StackCell
---@param options StackCellOptions
function(self, options)
  local sizes = options.sizes
  self.stack = options.stack
  self.match = options.match
  self.sideMargin = sizes.stackGap / 2
  self:setLayoutRule("layoutDirection", "topToBottom")
  self:setLayoutRule("padding", {top = sizes.telegraphHeight, bottom = sizes.rowGap})

  self.stackArea = UiElement({layoutRules = {sizing = Layout.fixedSize(sizes.stackWidth, sizes.stackHeight)}})
  self:addChild(self.stackArea)
  self:addChild(NameBelowHealthPlate({
    stack = self.stack,
    match = self.match,
    width = sizes.stackWidth,
    healthHeight = sizes.healthHeight,
    nameHeight = sizes.nameHeight,
    handicapHeight = sizes.handicapHeight
  }))
end, UiElement)

StackCell.TYPE = "StackCell"

-- Returns where on screen the room for the stack begins
---@return number x
---@return number y
function StackCell:getScreenPosOfStack()
  return self.stackArea:getScreenPos()
end

-- Draws nothing, see redraw
function StackCell:draw()
end

-- Empties the cell on the current canvas and draws the stack and its plates there again.
-- A clear would empty the whole canvas, whatever the scissor.
function StackCell:redraw()
  local x, y = self:getScreenPos()
  local left, width, height = x - self.sideMargin, self.layoutRect.width + 2 * self.sideMargin, self.layoutRect.height
  love.graphics.setBlendMode("replace", "premultiplied")
  GraphicsUtil.drawRectangle("fill", left, y, width, height, 0, 0, 0, 0)
  love.graphics.setBlendMode("alpha", "alphamultiply")

  local stack = self.stack
  stack:render(self.match.engine.ended)
  love.graphics.setScissor(left + EDGE_WITHOUT_EFFECTS, y, width - 2 * EDGE_WITHOUT_EFFECTS, height)
  stack:renderEffects()
  love.graphics.push("transform")
  love.graphics.translate(x, y)
  self:drawChildren()
  love.graphics.pop()
  love.graphics.setScissor()
end

return StackCell
