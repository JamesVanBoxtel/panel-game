local Handicaps = require("server.Handicaps")
local MockPersistence = require("server.tests.MockPersistence")

---@param framesSurvived integer
---@param garbagePanelsSent integer
---@param shareOfHealthLeft number? none if nil
---@return PlayerPerformance
local function perform(framesSurvived, garbagePanelsSent, shareOfHealthLeft)
  return {framesSurvived = framesSurvived, garbagePanelsSent = garbagePanelsSent, shareOfHealthLeft = shareOfHealthLeft or 0}
end

---@param handicaps Handicaps
---@param userId privateUserId
---@param healthMultiplier number
---@param attackMultiplier number
local function assertHandicap(handicaps, userId, healthMultiplier, attackMultiplier)
  local handicap = handicaps:getHandicap(userId)
  local description = string.format("%s has %.3f times the health and %.3f times the attacks", userId, handicap.healthMultiplier, handicap.attackMultiplier)
  assert(math.abs(handicap.healthMultiplier - healthMultiplier) < 0.001, description)
  assert(math.abs(handicap.attackMultiplier - attackMultiplier) < 0.001, description)
end

local function testNobodyStartsWithAHandicap()
  assertHandicap(Handicaps(MockPersistence), "1", 1, 1)
end

local function testHealthFollowsHowLongPlayersSurvive()
  local handicaps = Handicaps(MockPersistence)
  handicaps:adjustToMatch({["1"] = perform(3000, 300), ["2"] = perform(6000, 600), ["3"] = perform(9000, 900)})
  assertHandicap(handicaps, "1", 1.348, 1)
  assertHandicap(handicaps, "2", 1, 1)
  assertHandicap(handicaps, "3", 0.778, 1)
end

local function testCloseMatchesChangeNothing()
  local handicaps = Handicaps(MockPersistence)
  handicaps:adjustToMatch({["1"] = perform(5000, 400), ["2"] = perform(6000, 600), ["3"] = perform(6000, 700, 0.1)})
  for _, userId in ipairs({"1", "2", "3"}) do
    assertHandicap(handicaps, userId, 1, 1)
  end
end

local function testAWinnerWithMuchHealthLeftSurvivedMuchLonger()
  local handicaps = Handicaps(MockPersistence)
  handicaps:adjustToMatch({["1"] = perform(6000, 600), ["2"] = perform(6000, 600, 0.3)})
  assertHandicap(handicaps, "2", 1, 1)
  handicaps:adjustToMatch({["1"] = perform(6000, 600), ["2"] = perform(6000, 600, 1)})
  assertHandicap(handicaps, "1", 1.4, 1)
  assertHandicap(handicaps, "2", 1 / 1.4, 1)
end

local function testASmallerGapChangesLess()
  local handicaps = Handicaps(MockPersistence)
  handicaps:adjustToMatch({["1"] = perform(6000, 600), ["2"] = perform(6000, 600, 0.5)})
  assertHandicap(handicaps, "1", 1.189, 1)
  assertHandicap(handicaps, "2", 1 / 1.189, 1)
end

local function testAttacksFollowWhatPlayersSendWhileTheyAreIn()
  local handicaps = Handicaps(MockPersistence)
  handicaps:adjustToMatch({["1"] = perform(6000, 200), ["2"] = perform(6000, 1000, 0.1), ["3"] = perform(5000, 500)})
  assertHandicap(handicaps, "1", 1, 1.4)
  assertHandicap(handicaps, "2", 1, 1)
  assertHandicap(handicaps, "3", 1, 1)

  handicaps:adjustToMatch({["1"] = perform(6000, 1000), ["2"] = perform(6000, 200, 0.1)})
  assertHandicap(handicaps, "1", 1, 1)
  assertHandicap(handicaps, "2", 1, 1.4)
end

local function testHandicapsStayWithinTheirLimits()
  local handicaps = Handicaps(MockPersistence)
  for _ = 1, 50 do
    handicaps:adjustToMatch({["1"] = perform(1000, 0), ["2"] = perform(9000, 9000)})
  end
  assertHandicap(handicaps, "1", 10, 3)
  assertHandicap(handicaps, "2", 0.1, 1)
end

local function testNobodyIsComparedWithNobody()
  local handicaps = Handicaps(MockPersistence)
  handicaps:adjustToMatch({["1"] = perform(1000, 0, 1)})
  handicaps:adjustToMatch({})
  assertHandicap(handicaps, "1", 1, 1)
  handicaps:adjustToMatch({["1"] = perform(1000, 0), ["2"] = perform(1000, 0)})
  assertHandicap(handicaps, "1", 1, 1)
end

local function testHandicapsAreSaved()
  local saved = {}
  local persistence = setmetatable({
    persistHandicap = function(userId, handicap) saved[userId] = {healthMultiplier = handicap.healthMultiplier, attackMultiplier = handicap.attackMultiplier} end,
    getHandicap = function(userId) return saved[userId] end,
  }, {__index = MockPersistence})
  Handicaps(persistence):adjustToMatch({["1"] = perform(1000, 0), ["2"] = perform(9000, 9000)})
  assertHandicap(Handicaps(persistence), "1", 1.4, 1.4)
end

testNobodyStartsWithAHandicap()
testHealthFollowsHowLongPlayersSurvive()
testCloseMatchesChangeNothing()
testAWinnerWithMuchHealthLeftSurvivedMuchLonger()
testASmallerGapChangesLess()
testAttacksFollowWhatPlayersSendWhileTheyAreIn()
testHandicapsStayWithinTheirLimits()
testNobodyIsComparedWithNobody()
testHandicapsAreSaved()
