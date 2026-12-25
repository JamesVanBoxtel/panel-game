local MatchInputs = require("server.MatchInputs")
local consts = require("common.engine.consts")
local InputBundle = require("common.network.InputBundle")
local KeyDataEncoding = require("common.data.KeyDataEncoding")

local LEFT = KeyDataEncoding.left
local IDLE = KeyDataEncoding.idle
local GIVE_UP = KeyDataEncoding.giveUp

---@param frame integer
---@return number seconds just past the moment the frame is due
local function secondsAtFrame(frame)
  return (frame - 1) / 60 + 0.001
end

---@param matchInputs MatchInputs
---@param playerNumber integer
---@param count integer
local function receiveIdle(matchInputs, playerNumber, count)
  for _ = 1, count do
    matchInputs:receive(playerNumber, IDLE)
  end
end

local function testBundleHoldsEveryPlayersNewInputs()
  local matchInputs = MatchInputs({"controller", "controller", "controller"})
  matchInputs:receive(1, LEFT)
  matchInputs:receive(1, IDLE)
  matchInputs:receive(3, IDLE)

  local body = matchInputs:takeDueBundle(secondsAtFrame(2))
  assert(body)
  local inputs = InputBundle.decode(body)
  assert(#inputs == 3)
  assert(inputs[1] == LEFT .. IDLE and inputs[2] == "" and inputs[3] == IDLE)

  matchInputs:receive(2, LEFT)
  assert(matchInputs:takeDueBundle(secondsAtFrame(2)) == nil, "one bundle is due every frame")
  body = matchInputs:takeDueBundle(secondsAtFrame(3))
  assert(body)
  inputs = InputBundle.decode(body)
  assert(inputs[1] == "" and inputs[2] == LEFT and inputs[3] == "", "inputs are only sent once")
end

local function testAnInputIsPassedOnNoSoonerThanItsFrame()
  local matchInputs = MatchInputs({"controller", "controller"})
  matchInputs:receive(1, LEFT)
  matchInputs:receive(1, IDLE)
  matchInputs:receive(1, LEFT)

  assert(InputBundle.decode(assert(matchInputs:takeDueBundle(secondsAtFrame(1))))[1] == LEFT)
  assert(table.concat(matchInputs:getInputs()[1]) == LEFT, "a replay only holds inputs that were passed on")
  assert(matchInputs:takeBundle() == nil)
  assert(InputBundle.decode(assert(matchInputs:takeDueBundle(secondsAtFrame(3))))[1] == IDLE .. LEFT)
end

local function testNoBundleWithoutNewInputs()
  local matchInputs = MatchInputs({"controller", "controller"})
  assert(matchInputs:takeDueBundle(secondsAtFrame(4)) == nil)
end

local function testGivingUpEndsTheInputs()
  local matchInputs = MatchInputs({"controller", "controller"})
  matchInputs:receive(1, LEFT)
  matchInputs:giveUp(1)
  matchInputs:receive(1, LEFT)
  matchInputs:giveUp(1)
  matchInputs:receive(2, GIVE_UP)
  matchInputs:receive(2, LEFT)
  matchInputs:takeDueBundle(secondsAtFrame(10))
  assert(table.concat(matchInputs:getInputs()[1]) == LEFT .. GIVE_UP)
  assert(table.concat(matchInputs:getInputs()[2]) == GIVE_UP)
  assert(matchInputs:getOpenCount() == 0)
end

local function testGivingUpBeforeTheMatchBeginsIsPassedOnAtOnce()
  local matchInputs = MatchInputs({"controller", "controller"})
  matchInputs:giveUp(2)
  assert(InputBundle.decode(assert(matchInputs:takeBundle()))[2] == GIVE_UP)
end

local function testAPlayerTooFarBehindGivesUpAsTheirNextInput()
  local matchInputs = MatchInputs({"controller", "controller"})
  receiveIdle(matchInputs, 2, 5)
  receiveIdle(matchInputs, 1, 5 + consts.MAX_LAG)
  matchInputs:takeDueBundle(secondsAtFrame(5 + consts.MAX_LAG))
  assert(matchInputs:getOpenCount() == 2, consts.MAX_LAG .. " frames behind is allowed")

  receiveIdle(matchInputs, 1, 1)
  matchInputs:takeDueBundle(secondsAtFrame(6 + consts.MAX_LAG))
  assert(matchInputs:isPlayerIn(1) and not matchInputs:isPlayerIn(2))
  assert(table.concat(matchInputs:getInputs()[2]) == IDLE:rep(5) .. GIVE_UP)
end

local function testAPlayerTooFarAheadOfTheClockGivesUp()
  local matchInputs = MatchInputs({"controller", "controller"})
  receiveIdle(matchInputs, 1, 1 + consts.MAX_LAG)
  matchInputs:takeDueBundle(secondsAtFrame(1))
  assert(matchInputs:isPlayerIn(1), consts.MAX_LAG .. " frames ahead is allowed")

  receiveIdle(matchInputs, 1, 5000)
  matchInputs:takeDueBundle(secondsAtFrame(2))
  assert(not matchInputs:isPlayerIn(1))
  matchInputs:takeDueBundle(secondsAtFrame(3))
  assert(table.concat(matchInputs:getInputs()[1]) == IDLE:rep(2) .. GIVE_UP)
end

local function testUnknownInputGivesUp()
  local matchInputs = MatchInputs({"controller", "touch", "controller", "touch"})
  matchInputs:receive(1, "ÿ")
  matchInputs:receive(2, LEFT)
  matchInputs:receive(3, ",")
  matchInputs:receive(4, "\255")
  matchInputs:takeDueBundle(secondsAtFrame(1))
  for i = 1, 4 do
    assert(table.concat(matchInputs:getInputs()[i]) == GIVE_UP)
  end
end

local function testLatenessIsMeasuredOfOpenInputs()
  local matchInputs = MatchInputs({"controller", "controller"})
  for frame = 1, 40 do
    if frame > 4 then
      matchInputs:receive(1, IDLE)
    end
    if frame > 12 then
      matchInputs:receive(2, IDLE)
    end
    matchInputs:takeDueBundle(secondsAtFrame(frame))
  end
  local median, most = matchInputs:getFramesLateOf(2)
  assert(median == 12 and most == 12, median .. "/" .. most)
  assert(matchInputs:getFramesLateOf(1) == 4)
end

testBundleHoldsEveryPlayersNewInputs()
testNoBundleWithoutNewInputs()
testAnInputIsPassedOnNoSoonerThanItsFrame()
testGivingUpEndsTheInputs()
testGivingUpBeforeTheMatchBeginsIsPassedOnAtOnce()
testAPlayerTooFarBehindGivesUpAsTheirNextInput()
testAPlayerTooFarAheadOfTheClockGivesUp()
testUnknownInputGivesUp()
testLatenessIsMeasuredOfOpenInputs()
