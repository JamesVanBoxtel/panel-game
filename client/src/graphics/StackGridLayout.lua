local LayoutSolver = require("client.src.ui.LayoutSolver")
local StackLayout = require("client.src.graphics.StackLayout")
local Telegraph = require("client.src.graphics.Telegraph")

-- Works out how large a match with more than two stacks draws them and in which rows: the followed stack at its usual size at
-- the left, the others in a grid beside it. The stacks of a team are a group.
---@class StackGridLayout
---@field WIN_COUNT_HEIGHT integer of the room for a win count above a row of stacks, in canvas units
---@field MARGINS LayoutPadding around the grid, in canvas units
---@field MIN_CANVAS_WIDTH integer that the grid fits beside the followed stack on
local StackGridLayout = {}

---@class StackPlace
---@field x number of the stack's frame, in canvas units
---@field y number of the stack's frame, in canvas units
---@field scale number the stack's gfxScale

-- The sizes of what a grid of stacks is made of, in canvas units and even, so the layout never rounds them.
---@class StackGridSizes
---@field scale number the stacks' gfxScale
---@field stackWidth integer
---@field stackHeight integer of the part of a stack above its health
---@field telegraphHeight integer of the room above a stack
---@field healthHeight integer of the health or place below a stack, 0 if none is shown there
---@field nameHeight integer of the name below the health, 0 where names would be too small to read
---@field handicapHeight integer of the handicap below the name, 0 if none is shown there
---@field rowGap integer below the plates
---@field stackGap integer between the stacks of a group
---@field groupGap integer added to the gaps between groups, beside and above each other
---@field winCountHeight integer of the room above each row, 0 if no win counts are shown

---@class StackGrid
---@field sizes StackGridSizes
---@field rows StackGridRow[]

local STACK_GAP = 5
local ROW_GAP = 4
local GROUP_GAP = 30
local NAME_HEIGHT = 20
local HANDICAP_HEIGHT = 14

StackGridLayout.WIN_COUNT_HEIGHT = 22
StackGridLayout.MARGINS = {left = 548, right = 6, top = 52, bottom = 6}
StackGridLayout.MIN_CANVAS_WIDTH = 800
local MIN_STACK_GAP = 2

local FOLLOWED_X = 228
local STACK_WIDTH_PER_STEP = 2
local SCALE_PER_STEP = STACK_WIDTH_PER_STEP / StackLayout.BOARD_WIDTH
local MAX_SCALE_STEP = math.round(StackLayout.USUAL_SCALE * 0.8 / SCALE_PER_STEP)
local MIN_SCALE_STEP_WITH_NAMES = 0.5 / SCALE_PER_STEP

-- Returns the size and distance from the left the stack also has in a match of two.
---@return StackPlace
function StackGridLayout.getFollowedPlace()
  return {x = FOLLOWED_X, y = StackLayout.USUAL_Y, scale = StackLayout.USUAL_SCALE}
end

---@class StackGridRow
---@field stackCounts integer[] of each group in the row
---@field startsGroup boolean whether its first group isn't the rest of one from the row above

-- Splits the groups into rows. A group that doesn't fit beside others starts a row, one longer than a row has about equal rows
-- of its own.
---@param groupSizes integer[]
---@param maxStacksPerRow integer
---@return StackGridRow[]
local function splitGroupsIntoRows(groupSizes, maxStacksPerRow)
  local rows = {}
  local freeCount = 0
  for _, groupSize in ipairs(groupSizes) do
    if groupSize <= freeCount then
      local stackCounts = rows[#rows].stackCounts
      stackCounts[#stackCounts + 1] = groupSize
      freeCount = freeCount - groupSize
    else
      local stacksPerRow = math.ceil(groupSize / math.ceil(groupSize / maxStacksPerRow))
      for first = 1, groupSize, stacksPerRow do
        local stackCount = math.min(stacksPerRow, groupSize - first + 1)
        rows[#rows + 1] = {stackCounts = {stackCount}, startsGroup = first == 1}
      end
      freeCount = math.max(0, maxStacksPerRow - groupSize)
    end
  end
  return rows
end

---@class UnscaledStackGridSizes
---@field healthHeight number at a gfxScale of 1
---@field nameHeight number at a gfxScale of 1
---@field handicapHeight number at a gfxScale of 1
---@field groupGap number at a gfxScale of 1, 0 if no group has several stacks
---@field winCountHeight integer in canvas units

-- Returns the size of everything in the grid at a scale, rounded so that the layout has whole pixels
---@param unscaledSizes UnscaledStackGridSizes
---@param scaleStep integer
---@return StackGridSizes
local function getSizesAtScale(unscaledSizes, scaleStep)
  local scale = scaleStep * SCALE_PER_STEP
  local toEvenPoints = LayoutSolver.toEvenPoints
  return {
    scale = scale,
    stackWidth = STACK_WIDTH_PER_STEP * scaleStep,
    stackHeight = toEvenPoints(StackLayout.HEALTH_Y * scale),
    telegraphHeight = toEvenPoints(Telegraph.HEIGHT_ABOVE_STACK * scale),
    healthHeight = toEvenPoints(math.min(unscaledSizes.healthHeight * scale, StackLayout.HEALTH_AREA_HEIGHT * StackLayout.USUAL_SCALE)),
    nameHeight = toEvenPoints(unscaledSizes.nameHeight * scale),
    handicapHeight = toEvenPoints(unscaledSizes.handicapHeight * scale),
    stackGap = math.max(MIN_STACK_GAP, toEvenPoints(STACK_GAP * scale)),
    rowGap = toEvenPoints(ROW_GAP * scale),
    groupGap = toEvenPoints(unscaledSizes.groupGap * scale),
    winCountHeight = unscaledSizes.winCountHeight
  }
end

-- Returns if the rows fit in an area of the given width and height
---@param rows StackGridRow[]
---@param sizes StackGridSizes
---@param width number
---@param height number
---@return boolean
local function areRowsFitting(rows, sizes, width, height)
  local rowsHeight = 0
  for i, row in ipairs(rows) do
    local rowWidth = -sizes.stackGap - sizes.groupGap
    for _, stackCount in ipairs(row.stackCounts) do
      rowWidth = rowWidth + sizes.groupGap + stackCount * (sizes.stackWidth + sizes.stackGap)
    end
    if rowWidth > width then
      return false
    end
    rowsHeight = rowsHeight + sizes.winCountHeight + sizes.telegraphHeight + sizes.stackHeight + sizes.healthHeight + sizes.nameHeight
                   + sizes.handicapHeight + sizes.rowGap
    if i > 1 and row.startsGroup then
      rowsHeight = rowsHeight + sizes.groupGap
    end
  end
  return rowsHeight <= height
end

-- Returns the largest scale that the groups fit in the area with, and the rows they are in then.
---@param width number
---@param height number
---@param groupSizes integer[]
---@param unscaledSizes UnscaledStackGridSizes
---@return integer scaleStep
---@return StackGridRow[] rows
local function getLargestFittingRows(width, height, groupSizes, unscaledSizes)
  local largestStep = 0
  local largestRows = {}
  local stackCount = 0
  for _, groupSize in ipairs(groupSizes) do
    stackCount = stackCount + groupSize
  end
  for maxStacksPerRow = 1, stackCount do
    local rows = splitGroupsIntoRows(groupSizes, maxStacksPerRow)
    while largestStep < MAX_SCALE_STEP and areRowsFitting(rows, getSizesAtScale(unscaledSizes, largestStep + 1), width, height) do
      largestStep = largestStep + 1
      largestRows = rows
    end
  end
  return largestStep, largestRows
end

-- Returns the rows and sizes with which the groups are as large as they fit beside the followed stack, with gaps between them
-- if one has several stacks. The more stacks there are, the more of a stack's room goes to its health. Without room for names
-- there always is room for health, which places are shown in too.
---@param canvasWidth number at least MIN_CANVAS_WIDTH
---@param canvasHeight number
---@param groupSizes integer[] how many stacks each group has
---@param showsWinCounts boolean whether to leave room above the stacks for win counts
---@param showsHealth boolean whether to leave room below the stacks for their health
---@param showsHandicaps boolean whether to leave room below the names for handicaps
---@return StackGrid
function StackGridLayout.getGrid(canvasWidth, canvasHeight, groupSizes, showsWinCounts, showsHealth, showsHandicaps)
  local margins = StackGridLayout.MARGINS
  local width = canvasWidth - margins.left - margins.right
  local height = canvasHeight - margins.top - margins.bottom
  local unscaledSizes = {healthHeight = 0, nameHeight = NAME_HEIGHT, handicapHeight = 0, groupGap = 0, winCountHeight = 0}
  if showsHandicaps then
    unscaledSizes.handicapHeight = HANDICAP_HEIGHT
  end
  if showsWinCounts then
    unscaledSizes.winCountHeight = StackGridLayout.WIN_COUNT_HEIGHT
  end
  local stackCount = 0
  for _, groupSize in ipairs(groupSizes) do
    stackCount = stackCount + groupSize
    if groupSize > 1 then
      unscaledSizes.groupGap = GROUP_GAP
    end
  end
  local healthHeight = 31 + stackCount / 5
  if showsHealth then
    unscaledSizes.healthHeight = healthHeight
  end

  local scaleStep, rows = getLargestFittingRows(width, height, groupSizes, unscaledSizes)
  if scaleStep < MIN_SCALE_STEP_WITH_NAMES then
    unscaledSizes.nameHeight = 0
    unscaledSizes.handicapHeight = 0
    unscaledSizes.healthHeight = healthHeight
    scaleStep, rows = getLargestFittingRows(width, height, groupSizes, unscaledSizes)
  end
  return {sizes = getSizesAtScale(unscaledSizes, scaleStep), rows = rows}
end

return StackGridLayout
