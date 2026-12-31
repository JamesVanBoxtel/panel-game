local PATH = (...):gsub('%.[^%.]+$', '')
local UiElement = require(PATH .. ".UIElement")
local Layout = require(PATH .. ".Layout")
local class = require("common.lib.class")
local DateFormat = require("client.src.DateFormat")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local MatchPlates = require("client.src.graphics.MatchPlates")
local Theme = require("client.src.mods.Theme")

local PADDING = 20
local TITLE_HEIGHT = 34
local COLUMN_NAMES_HEIGHT = 26
local ROWS_TOP = PADDING / 2 + TITLE_HEIGHT + COLUMN_NAMES_HEIGHT
local MOST_ROW_HEIGHT = 40
local BAR_HEIGHT_SHARE = 0.5
local BAR_RADIUS = 3
local LEAST_PART_WIDTH = 1
local GROW_SECONDS = 0.8

local COLUMN_GAP = 14
local PLACE_WIDTH = 50
local NAME_WIDTH_SHARE = 0.17
local GARBAGE_NUMBER_WIDTH = 50
local HEALTH_NUMBER_WIDTH = 104
local LEGEND_SQUARE_SIZE = 12
local LEGEND_GAP = 20

local GARBAGE_COLOR = {0.85, 0.54, 0.06}
local HEALTH_COLOR = {0.89, 0.23, 0.39}
local HANDICAP_COLOR = {0.49, 0.42, 0.94}
local LOST_OPACITY = 0.38
local OWN_ROW_COLOR = {0.16, 0.22, 0.46}
local DIMMED_TEXT_COLOR = {0.72, 0.74, 0.84}
local WINNER_COLOR = {1, 0.84, 0.35}

---@class MatchResultsTableOptions : UiElementOptions
---@field results PlayerResult[] in the order of the rows
---@field title string already translated

-- Everyone's results in a match, one row each: a bar of the garbage they sent and one of the health they started with, which is
-- dimmed where they lost it. The part of a bar that comes from the handicap has its own color, and is only outlined where the
-- handicap took something away.
---@class MatchResultsTable : UiElement
---@field results PlayerResult[]
---@field title string
---@field secondsShown number
---@overload fun(options: MatchResultsTableOptions): MatchResultsTable
local MatchResultsTable = class(
---@param self MatchResultsTable
---@param options MatchResultsTableOptions
function(self, options)
  self.results = options.results
  self.title = options.title
  self.secondsShown = 0
  self:setLayoutRule("sizing", {horizontal = Layout.GROW, vertical = Layout.GROW})
end, UiElement)

MatchResultsTable.TYPE = "MatchResultsTable"

---@param title string already translated
function MatchResultsTable:setTitle(title)
  self.title = title
end

-- Lets the bars grow once the table is on screen
---@param dt number
function MatchResultsTable:updateSelf(dt)
  self.secondsShown = self.secondsShown + dt
end

---@class ResultsColumns
---@field nameX number
---@field nameWidth number
---@field garbageX number
---@field healthX number
---@field barWidth number of the longest bar in either column
---@field right number

-- Returns where the columns are on a plate, whose room beside the texts the two bars share
---@param width number of the plate
---@return ResultsColumns
local function getColumns(width)
  local nameX = PADDING + PLACE_WIDTH
  local nameWidth = width * NAME_WIDTH_SHARE
  local garbageX = nameX + nameWidth + COLUMN_GAP
  local right = width - PADDING
  local barWidth = (right - garbageX - GARBAGE_NUMBER_WIDTH - HEALTH_NUMBER_WIDTH - COLUMN_GAP) / 2
  return {nameX = nameX, nameWidth = nameWidth, garbageX = garbageX, barWidth = barWidth, right = right,
          healthX = garbageX + barWidth + GARBAGE_NUMBER_WIDTH + COLUMN_GAP}
end

---@param from number
---@param to number
---@param y number
---@param height number
---@param color number[]
---@param alpha number
local function drawBarPart(from, to, y, height, color, alpha)
  if to - from >= LEAST_PART_WIDTH then
    local radius = math.min(BAR_RADIUS, (to - from) / 2)
    GraphicsUtil.drawRectangle("fill", from, y, to - from, height, color[1], color[2], color[3], alpha, radius, radius)
  end
end

---@class ResultBar
---@field usual number the length without the handicap
---@field total number
---@field left number how much of the total isn't dimmed
---@field color number[] of the part without the handicap

-- Draws one bar of the table
---@param bar ResultBar
---@param x number
---@param centerY number
---@param height number
---@param scale number width of one unit of the bar
local function drawBar(bar, x, centerY, height, scale)
  local y = centerY - height / 2
  local parts = {
    {from = 0, to = math.min(bar.usual, bar.total), color = bar.color},
    {from = bar.usual, to = bar.total, color = HANDICAP_COLOR},
  }
  for _, part in ipairs(parts) do
    local brightEnd = math.min(math.max(bar.left, part.from), part.to)
    drawBarPart(x + part.from * scale, x + brightEnd * scale, y, height, part.color, 1)
    drawBarPart(x + brightEnd * scale, x + part.to * scale, y, height, part.color, LOST_OPACITY)
  end
  local missingWidth = (bar.usual - bar.total) * scale
  if missingWidth >= 2 * LEAST_PART_WIDTH then
    local r, g, b = unpack(HANDICAP_COLOR)
    GraphicsUtil.drawRectangle("line", x + bar.total * scale + 0.5, y + 0.5, missingWidth - 1, height - 1, r, g, b, 1)
  end
end

-- Returns the longest garbage and health bars, which fill their columns
---@return number garbage
---@return number health
function MatchResultsTable:getLongestBars()
  local garbage, health = 1, 1
  for _, result in ipairs(self.results) do
    garbage = math.max(garbage, result.garbagePanelsSent)
    health = math.max(health, result.startingHealth, result.usualStartingHealth)
  end
  return garbage, health
end

-- Draws an entry of the legend: a square as the bars have it before what it means
---@param text string
---@param mode "fill"|"line" of the square
---@param right number where the entry ends
---@param centerY number
---@param mostTextWidth number
---@return number left where the entry starts
local function drawLegendEntry(text, mode, right, centerY, mostTextWidth)
  local font = GAME.theme:getFont(Theme.FONT_NAMES.STRONG, 15)
  local textWidth = math.min(font:getWidth(text), mostTextWidth)
  GraphicsUtil.printWithinWidth(text, font, right, centerY, textWidth, 1, DIMMED_TEXT_COLOR)
  local left = right - textWidth - LEGEND_SQUARE_SIZE - 8
  local r, g, b = unpack(HANDICAP_COLOR)
  GraphicsUtil.drawRectangle(mode, left, centerY - LEGEND_SQUARE_SIZE / 2, LEGEND_SQUARE_SIZE, LEGEND_SQUARE_SIZE, r, g, b, 1)
  return left
end

-- Writes what the marks of the handicap mean, and the names of the columns below
---@param columns ResultsColumns
local function drawLegendAndColumnNames(columns)
  local legendCenterY = PADDING / 2 + TITLE_HEIGHT / 2
  local mostTextWidth = (columns.right - columns.healthX) / 2 - LEGEND_SQUARE_SIZE - 8 - LEGEND_GAP / 2
  local left = drawLegendEntry(loc("results_taken_by_handicap"), "line", columns.right, legendCenterY, mostTextWidth)
  drawLegendEntry(loc("results_from_handicap"), "fill", left - LEGEND_GAP, legendCenterY, mostTextWidth)

  local font = GAME.theme:getFont(Theme.FONT_NAMES.STRONG, 15)
  local namesCenterY = PADDING / 2 + TITLE_HEIGHT + COLUMN_NAMES_HEIGHT / 2
  GraphicsUtil.printWithinWidth(loc("results_garbage_sent"), font, columns.garbageX, namesCenterY, columns.barWidth, 0, DIMMED_TEXT_COLOR)
  GraphicsUtil.printWithinWidth(loc("results_health"), font, columns.healthX, namesCenterY, columns.right - columns.healthX, 0,
                                DIMMED_TEXT_COLOR)
end

-- Draws the row of one player
---@param result PlayerResult
---@param columns ResultsColumns
---@param top number
---@param height number
---@param garbageScale number width of the bar for one panel
---@param healthScale number width of the bar for one health
local function drawRow(result, columns, top, height, garbageScale, healthScale)
  if result.isOwn then
    local r, g, b = unpack(OWN_ROW_COLOR)
    GraphicsUtil.drawRectangle("fill", PADDING / 2, top + 1, columns.right, height - 2, r, g, b, 1, 5, 5)
  end
  local centerY = top + height / 2
  local fontSize = math.floor(math.min(19, height * 0.62))
  local nameFont = GAME.theme:getFont(Theme.FONT_NAMES.STRONG, fontSize)
  local placeFont = GAME.theme:getFont(Theme.FONT_NAMES.HEADING, fontSize)
  local placeColor
  if result.place == 1 then
    placeColor = WINNER_COLOR
  end
  GraphicsUtil.printWithinWidth(DateFormat.formatOrdinal(result.place), placeFont, PADDING, centerY, PLACE_WIDTH - 6, 0, placeColor)
  GraphicsUtil.printWithinWidth(result.name, nameFont, columns.nameX, centerY, columns.nameWidth, 0)

  local barHeight = height * BAR_HEIGHT_SHARE
  drawBar({usual = result.usualGarbagePanelsSent, total = result.garbagePanelsSent, left = result.garbagePanelsSent, color = GARBAGE_COLOR},
          columns.garbageX, centerY, barHeight, garbageScale)
  GraphicsUtil.printWithinWidth(tostring(result.garbagePanelsSent), nameFont, columns.garbageX + columns.barWidth + GARBAGE_NUMBER_WIDTH,
                                centerY, GARBAGE_NUMBER_WIDTH - 8, 1)
  drawBar({usual = result.usualStartingHealth, total = result.startingHealth, left = result.healthLeft, color = HEALTH_COLOR},
          columns.healthX, centerY, barHeight, healthScale)
  GraphicsUtil.printWithinWidth(result.healthLeft .. " / " .. result.startingHealth, nameFont, columns.right, centerY,
                                HEALTH_NUMBER_WIDTH - 8, 1)
end

-- Returns the height of a row, lower the more players there are
---@return number
function MatchResultsTable:getRowHeight()
  return math.min(MOST_ROW_HEIGHT, (self.layoutRect.height - ROWS_TOP - PADDING / 2) / math.max(1, #self.results))
end

-- Returns the height of the plate behind the table, only as high as the rows need
---@return number
function MatchResultsTable:getPlateHeight()
  return ROWS_TOP + self:getRowHeight() * #self.results + PADDING / 2
end

function MatchResultsTable:drawSelf()
  local width = self.layoutRect.width
  local columns = getColumns(width)
  local rowHeight = self:getRowHeight()
  MatchPlates.drawRoundedPlate(0, 0, width, self:getPlateHeight(), 10, 2)
  GraphicsUtil.printWithinWidth(self.title, GAME.theme:getFont(Theme.FONT_NAMES.HEADING, 20), PADDING, PADDING / 2 + TITLE_HEIGHT / 2,
                                columns.healthX - PADDING, 0)
  drawLegendAndColumnNames(columns)

  local shareLeftToGrow = 1 - math.min(1, self.secondsShown / GROW_SECONDS)
  local shareGrown = 1 - shareLeftToGrow ^ 3
  local longestGarbageBar, longestHealthBar = self:getLongestBars()
  for i, result in ipairs(self.results) do
    drawRow(result, columns, ROWS_TOP + (i - 1) * rowHeight, rowHeight, shareGrown * columns.barWidth / longestGarbageBar,
            shareGrown * columns.barWidth / longestHealthBar)
  end
end

return MatchResultsTable
