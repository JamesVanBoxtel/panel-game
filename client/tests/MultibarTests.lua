local consts = require("common.engine.consts")
local Multibar = require("client.src.graphics.Multibar")

local FRAME_COUNT = 300

local function testStopTimeShowsAtItsLength()
  local heights = Multibar.getHeights(FRAME_COUNT, 60, 90, 45)
  assert(heights.stop == 60 / FRAME_COUNT and heights.preStop == 45 / FRAME_COUNT, "stop time doesn't show at its length")
  assert(heights.shake == 0, "shake time shows although stop time lasts longer")
  assert(heights.leftoverSeconds == 0, "stop time that fits is left over")
end

testStopTimeShowsAtItsLength()

local function testOnlyShakeTimeShowsWhenItLastsLonger()
  local heights = Multibar.getHeights(FRAME_COUNT, 30, 90, 45)
  assert(heights.shake == 90 / FRAME_COUNT and heights.stop == 0 and heights.preStop == 0)
end

testOnlyShakeTimeShowsWhenItLastsLonger()

local function testStopTimeThatDoesNotFitIsLeftOver()
  local heights = Multibar.getHeights(FRAME_COUNT, 250, 0, 200)
  assert(math.abs(heights.stop + heights.preStop - 1) < 1e-9, "the bars don't end at the top")
  assert(math.abs(heights.leftoverSeconds - (450 - FRAME_COUNT) / consts.FRAMES_PER_SECOND) < 1e-9, "left over " .. heights.leftoverSeconds)
end

testStopTimeThatDoesNotFitIsLeftOver()
