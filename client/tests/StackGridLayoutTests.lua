local IdleMatchTestingUtils = require("client.tests.IdleMatchTestingUtils")
local StackGridLayout = require("client.src.graphics.StackGridLayout")
local StackLayout = require("client.src.graphics.StackLayout")

local function test(func)
  func()
end

---@return {x: number, y: number, width: number, height: number}
local function getFollowedHealthArea()
  local place = StackGridLayout.getFollowedPlace()
  ---@diagnostic disable-next-line: missing-fields
  return StackLayout.getHealthArea({
    gfxScale = place.scale,
    frameOriginX = place.x / place.scale,
    frameOriginY = place.y / place.scale,
    mirror_x = 1,
  })
end

local function testTheFollowedStackIsTheLargest()
  local followed = StackGridLayout.getFollowedPlace()
  for stackCount = 2, 98 do
    assert(StackGridLayout.getGrid(1280, 720, IdleMatchTestingUtils.createGroupsOfOne(stackCount), false, true, false).sizes.scale < followed.scale)
  end
end

test(testTheFollowedStackIsTheLargest)

local function testFewerStacksAreDrawnLarger()
  local previous = StackGridLayout.getGrid(1280, 720, IdleMatchTestingUtils.createGroupsOfOne(98), false, true, false).sizes
  for stackCount = 97, 1, -1 do
    local sizes = StackGridLayout.getGrid(1280, 720, IdleMatchTestingUtils.createGroupsOfOne(stackCount), false, true, false).sizes
    local isMakingRoomForNames = sizes.nameHeight > previous.nameHeight
    assert(sizes.scale >= previous.scale or isMakingRoomForNames, stackCount .. " stacks are smaller than " .. stackCount + 1)
    previous = sizes
  end
end

test(testFewerStacksAreDrawnLarger)

local function testHealthStaysLargeEnoughToReadInSmallStacks()
  for stackCount = 1, 98 do
    local sizes = StackGridLayout.getGrid(1280, 720, IdleMatchTestingUtils.createGroupsOfOne(stackCount), false, true, false).sizes
    assert(sizes.healthHeight >= 18, "the health of " .. stackCount .. " stacks is " .. sizes.healthHeight .. " high")
  end
end

test(testHealthStaysLargeEnoughToReadInSmallStacks)

local function testStacksWithoutHealthToShowAreLarger()
  local groups = IdleMatchTestingUtils.createGroupsOfOne(8)
  assert(StackGridLayout.getGrid(1280, 720, groups, true, false, false).sizes.scale > StackGridLayout.getGrid(1280, 720, groups, true, true, false).sizes.scale)
end

test(testStacksWithoutHealthToShowAreLarger)

local function testHandicapsOnlyTakeRoomWhereTheyAreShown()
  local groups = IdleMatchTestingUtils.createGroupsOfOne(19)
  local sizes = StackGridLayout.getGrid(1280, 720, groups, true, true, false).sizes
  local sizesWithHandicaps = StackGridLayout.getGrid(1280, 720, groups, true, true, true).sizes
  assert(sizes.handicapHeight == 0 and sizesWithHandicaps.handicapHeight > 0)
  assert(sizesWithHandicaps.scale > sizes.scale * 0.9, "the stacks are much smaller with handicaps")
end

test(testHandicapsOnlyTakeRoomWhereTheyAreShown)

local function testNamesAreLeftOutOnlyWhereTheyWouldBeTooSmallToRead()
  assert(StackGridLayout.getGrid(1280, 720, IdleMatchTestingUtils.createGroupsOfOne(19), false, true, false).sizes.nameHeight > 0)
  assert(StackGridLayout.getGrid(1280, 720, IdleMatchTestingUtils.createGroupsOfOne(98), false, true, false).sizes.nameHeight == 0)
end

test(testNamesAreLeftOutOnlyWhereTheyWouldBeTooSmallToRead)

local function testTheFollowedStacksHealthLeavesItsPanelsUncovered()
  local place = StackGridLayout.getFollowedPlace()
  local health = getFollowedHealthArea()
  local panelsBottom = place.y + 196 * place.scale
  assert(health.y >= panelsBottom)
  assert(health.x + health.width == place.x + StackLayout.BOARD_WIDTH * place.scale, "it ends with the stack's frame")
end

test(testTheFollowedStacksHealthLeavesItsPanelsUncovered)

local function testGroupsAreKeptTogetherWithGapsBetweenThem()
  local grid = StackGridLayout.getGrid(1280, 720, {1, 2}, true, true, false)
  assert(#grid.rows == 1 and table.concat(grid.rows[1].stackCounts, " ") == "1 2")
  assert(grid.sizes.groupGap > 10)

  grid = StackGridLayout.getGrid(1280, 720, {4, 5}, true, true, false)
  assert(#grid.rows == 2, "a group that fits in a row of its own is split")
  assert(grid.rows[1].stackCounts[1] == 4 and grid.rows[2].stackCounts[1] == 5)
end

test(testGroupsAreKeptTogetherWithGapsBetweenThem)

local function testStacksWithoutTeammatesHaveNoGapsBetweenGroups()
  assert(StackGridLayout.getGrid(1280, 720, IdleMatchTestingUtils.createGroupsOfOne(3), true, true, false).sizes.groupGap == 0)
end

test(testStacksWithoutTeammatesHaveNoGapsBetweenGroups)
