local consts = require("common.engine.consts")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local StackLayout = require("client.src.graphics.StackLayout")
local tableUtils = require("common.lib.tableUtils")
local Telegraph = require("client.src.graphics.Telegraph")

-- Watches what is drawn of a match, and where its elements are
local MatchDrawingTestingUtils = {}

-- Leaves out the drawing that needs a character's pictures, which these matches don't load.
---@param match ClientMatch
---@return integer[] draws how often each stack was drawn since
function MatchDrawingTestingUtils.skipDrawingOfCharacters(match)
  local draws = {}
  for i, stack in ipairs(match.stacks) do
    draws[i] = 0
    stack.render = function()
      draws[i] = draws[i] + 1
    end
    stack.drawAnalyticData = function() end
  end
  return draws
end

-- Counts the texts written while drawing
---@param draw fun()
---@return table<string, integer> counts how often draw wrote each text with GraphicsUtil.printWithinWidth
function MatchDrawingTestingUtils.countWrittenTexts(draw)
  local counts = {}
  local original = GraphicsUtil.printWithinWidth
  GraphicsUtil.printWithinWidth = function(text, ...)
    counts[text] = (counts[text] or 0) + 1
    return original(text, ...)
  end
  draw()
  GraphicsUtil.printWithinWidth = original
  return counts
end

-- Returns the color each text was written in while drawing
---@param draw fun()
---@return table<string, number[]?>
function MatchDrawingTestingUtils.getColorsOfWrittenTexts(draw)
  local colors = {}
  local original = GraphicsUtil.printWithinWidth
  GraphicsUtil.printWithinWidth = function(text, font, x, y, maxWidth, alignment, color)
    colors[text] = color
    return original(text, font, x, y, maxWidth, alignment, color)
  end
  draw()
  GraphicsUtil.printWithinWidth = original
  return colors
end

-- Returns where each text was written while drawing, and in which font
---@param draw fun()
---@return table<string, {x: number, font: love.Font}>
function MatchDrawingTestingUtils.getPlacesOfWrittenTexts(draw)
  local places = {}
  local original = GraphicsUtil.printWithinWidth
  GraphicsUtil.printWithinWidth = function(text, font, x, ...)
    places[text] = {x = x, font = font}
    return original(text, font, x, ...)
  end
  draw()
  GraphicsUtil.printWithinWidth = original
  return places
end

-- Returns the elements of a type in the tree of the element
---@param element UiElement
---@param elementType string
---@return UiElement[]
function MatchDrawingTestingUtils.findElements(element, elementType)
  local found = {}
  if element.TYPE == elementType then
    found[1] = element
  end
  for _, child in ipairs(element.children) do
    tableUtils.appendToList(found, MatchDrawingTestingUtils.findElements(child, elementType))
  end
  return found
end

---@class ScreenArea
---@field name string
---@field left number
---@field right number
---@field top number
---@field bottom number

-- Returns where on screen an element is, named by its type
---@param element UiElement
---@return ScreenArea
function MatchDrawingTestingUtils.getScreenArea(element)
  local x, y = element:getScreenPos()
  local rect = element.layoutRect
  return {name = element.TYPE, left = x, right = x + rect.width, top = y, bottom = y + rect.height}
end

-- Returns the area on screen of the telegraph above the match's first stack
---@param match ClientMatch
---@return ScreenArea
function MatchDrawingTestingUtils.getTelegraphArea(match)
  local stack = match.stacks[1]
  local right = (Telegraph:telegraphRenderXPosition(stack, 0) + 26) * stack.gfxScale
  return {name = "telegraph", left = 0, right = right, top = 0, bottom = StackLayout.USUAL_Y}
end

-- Fails if two of the areas overlap or one is partly outside of the canvas
---@param areas ScreenArea[]
---@param width number of the canvas
---@param height number of the canvas
---@param situation string
function MatchDrawingTestingUtils.checkNoneOverlapOrLeaveTheCanvas(areas, width, height, situation)
  for i, area in ipairs(areas) do
    assert(area.left >= 0 and area.right <= width and area.top >= 0 and area.bottom <= height,
           "a " .. area.name .. " leaves the canvas with " .. situation)
    for j = i + 1, #areas do
      local other = areas[j]
      local isOverlappingAcross = area.left < other.right and other.left < area.right
      local isOverlappingDown = area.top < other.bottom and other.top < area.bottom
      assert(not (isOverlappingAcross and isOverlappingDown), "a " .. area.name .. " and a " .. other.name .. " overlap with " .. situation)
    end
  end
end

-- Fails if the win counts of two teams cover the time or the telegraph, or don't grow with the first player's wins
---@param match ClientMatch
---@param root UiElement of the match's plates
function MatchDrawingTestingUtils.checkWinCountsBesideTheTime(match, root)
  local narrowWidth
  for _, winCount in ipairs({0, 12345678}) do
    match.players[1]:setWinCount(winCount)
    local plates = MatchDrawingTestingUtils.findElements(root, "WinCountPlate")
    assert(#plates == 2)
    local areas = tableUtils.map(plates, MatchDrawingTestingUtils.getScreenArea)
    local width = areas[1].right - areas[1].left
    areas[3] = MatchDrawingTestingUtils.getScreenArea(MatchDrawingTestingUtils.findElements(root, "TimePlate")[1])
    areas[4] = MatchDrawingTestingUtils.getTelegraphArea(match)
    MatchDrawingTestingUtils.checkNoneOverlapOrLeaveTheCanvas(areas, consts.CANVAS_WIDTH, consts.CANVAS_HEIGHT, winCount .. " wins")
    assert(narrowWidth == nil or width > narrowWidth, "the plate doesn't grow with the win count")
    narrowWidth = width
  end
end

return MatchDrawingTestingUtils
