local MatchResults = require("client.src.MatchResults")
local MatchResultsTable = require("client.src.ui.MatchResultsTable")
local TestScreen = require("client.tests.TestScreen")
local TestUtils = require("common.tests.TestUtils")

local assertEqual = TestUtils.assertEqual

-- Returns the stack of a player as the results read it
---@param index integer
---@param name string
---@param garbagePanelsSent integer
---@param health number left
---@param maxHealth integer
---@param handicap Handicap?
---@return table
local function createStack(index, name, garbagePanelsSent, health, maxHealth, handicap)
  return {
    player = {name = name, publicId = index, handicap = handicap},
    getMaxHealth = function() return maxHealth end,
    engine = {which = index, clock = 600, game_over_clock = 0, health = health,
              outgoingGarbage = {countPanelsPushed = function() return garbagePanelsSent end}},
  }
end

-- Returns a match that ended
---@param stacks table[]
---@param places integer[] of the stacks
---@return table
local function createMatch(stacks, places)
  return {stacks = stacks, engine = {gameOverClock = 600, getPlaceOfStack = function(_, index) return places[index] end}}
end

local function testResultsAreRankedByGarbageSentThenPlace()
  local match = createMatch({
    createStack(1, "Last", 10, 0, 100),
    createStack(2, "Most", 90, 0, 100),
    createStack(3, "Tied but better", 10, 50, 100),
  }, {3, 2, 1})
  local results = MatchResults.getRankedByGarbageSent(match)
  assertEqual(results[1].name, "Most", "First")
  assertEqual(results[1].place, 2, "Place of the first")
  assertEqual(results[2].name, "Tied but better", "Second")
  assertEqual(results[3].name, "Last", "Third")
end

local function testResultsTellWhatTheHandicapGave()
  local match = createMatch({
    createStack(1, "Helped", 150, 20.4, 300, {healthMultiplier = 1.5, attackMultiplier = 1.25}),
    createStack(2, "Usual", 40, -3, 200),
  }, {1, 2})
  local helped, usual = unpack(MatchResults.getRankedByGarbageSent(match))
  assertEqual(helped.usualGarbagePanelsSent, 120, "Garbage without the handicap")
  assertEqual(helped.usualStartingHealth, 200, "Health without the handicap")
  assertEqual(helped.startingHealth, 300, "Health with the handicap")
  assertEqual(helped.healthLeft, 21, "Health left")
  assertEqual(usual.usualGarbagePanelsSent, 40, "Garbage of a player without a handicap")
  assertEqual(usual.usualStartingHealth, 200, "Health of a player without a handicap")
  assertEqual(usual.healthLeft, 0, "Health left of a player who went out")
end

-- Twenty players fill a room, one of whom starts with less health than usual, and in some matches nobody sends anything
local function testTheTableFitsAFullRoom()
  local results = {}
  for i = 1, 20 do
    results[i] = {name = "Player " .. i, isOwn = i == 3, place = i, garbagePanelsSent = 0, usualGarbagePanelsSent = 0,
                  startingHealth = 100, usualStartingHealth = 50 + i * 10, healthLeft = 100 - i * 5}
  end
  local resultsTable = MatchResultsTable({results = results, title = "Next match in 9 s"})
  local screen = TestScreen.put(resultsTable, 1080, 580)
  screen:layOut()
  assert(resultsTable:getRowHeight() >= 24, "the rows are only " .. resultsTable:getRowHeight() .. " high")
  assert(resultsTable:getPlateHeight() <= 580, "the table is " .. resultsTable:getPlateHeight() .. " high")
  resultsTable:draw()
  resultsTable:update(1)
  resultsTable:draw()
end

testResultsAreRankedByGarbageSentThenPlace()
testResultsTellWhatTheHandicapGave()
testTheTableFitsAFullRoom()
