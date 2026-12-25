local GameModes = require("common.data.GameModes")
local LevelData = require("common.data.LevelData")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local GeneratorSource = require("common.engine.GeneratorSource")

---@param maxHealth integer
---@return LevelData
local function createLevelData(maxHealth)
  return LevelPresets.getModern(5):setMaxHealth(maxHealth)
end

---@param levelData LevelData of the first stack, the second one always has the usual health
---@return Match match
---@return Stack firstStack
local function createMatch(levelData)
  local rules = deepcpy(GameModes.getPreset(GameModes.IDs.TWO_PLAYER_VS).matchRules)
  rules.doCountdown = false
  local match = Match(GeneratorSource(1, true), rules)
  local firstStack = match:createStackWithSettings(levelData, false, "controller")
  match:createStackWithSettings(LevelPresets.getModern(5), false, "controller")
  for _, stack in ipairs(match.stacks) do
    stack.behaviours.passiveRaise = false
    stack:setMaxRunsPerFrame(1)
    stack:receiveConfirmedInput(string.rep("A", 1000))
  end
  match:addVersusTargets()
  match:start()
  match:setAlwaysSaveRollbacks(true)
  return match, firstStack
end

---@param match Match
---@param sizes integer[][] the width and height of each block
local function sendGarbage(match, sizes)
  local sender = match.stacks[2]
  for _, size in ipairs(sizes) do
    sender.outgoingGarbage:push({
      width = size[1],
      height = size[2],
      isMetal = false,
      isChain = size[2] > 1,
      finalized = true,
      frameEarned = sender.stopWatch,
      rowEarned = 1,
      colEarned = 1
    })
  end
end

---@param match Match
---@param stack Stack
local function runUntilGarbageArrives(match, stack)
  while #stack.incomingGarbage.history == 0 do
    match:run()
  end
end

---@param match Match
---@param frameCount integer
local function runFrames(match, frameCount)
  for _ = 1, frameCount do
    match:run()
  end
end

local function testEveryBlockTakesOneHealthWhateverItsSize()
  local match, stack = createMatch(createLevelData(20):setHealthLastsWholeMatch(true):setGarbageTakesHealth(true))
  sendGarbage(match, {{6, 12}})
  runFrames(match, 300)
  assert(stack.health == 19, "a tall chain took " .. 20 - stack.health)
  sendGarbage(match, {{3, 1}, {4, 1}})
  runFrames(match, 200)
  assert(stack.health == 17, "two blocks took " .. 19 - stack.health)
end

testEveryBlockTakesOneHealthWhateverItsSize()

local function testHealthThatLastsTheWholeMatchDoesNotComeBack()
  local match, stack = createMatch(createLevelData(20):setHealthLastsWholeMatch(true))
  stack.health = 5
  runFrames(match, 100)
  assert(stack.health == 5, "health went from 5 to " .. stack.health)
end

testHealthThatLastsTheWholeMatchDoesNotComeBack()

local function testGarbageTakesNoHealthFromHealthThatOnlyLastsTheWholeMatch()
  local match, stack = createMatch(createLevelData(20):setHealthLastsWholeMatch(true))
  sendGarbage(match, {{3, 1}, {4, 1}})
  runUntilGarbageArrives(match, stack)
  assert(stack.health == 20, "garbage took " .. 20 - stack.health)
end

testGarbageTakesNoHealthFromHealthThatOnlyLastsTheWholeMatch()

local function testHealthTakenByGarbageComesBack()
  local match, stack = createMatch(createLevelData(20):setGarbageTakesHealth(true))
  sendGarbage(match, {{3, 1}, {4, 1}})
  while stack.health == 20 and stack.clock < 300 do
    match:run()
  end
  stack.health = 5
  runFrames(match, 200)
  assert(stack.health == 20, "health only came back to " .. stack.health)
end

testHealthTakenByGarbageComesBack()

---@param levelData LevelData with 2 health
local function assertGarbageTakingTheLastHealthPutsTheStackOut(levelData)
  local match, stack = createMatch(levelData)
  sendGarbage(match, {{3, 1}, {4, 1}, {5, 1}})
  runUntilGarbageArrives(match, stack)
  assert(stack.health == 0, "health went to " .. stack.health)
  assert(stack.game_over_clock == stack.clock - 1, "the stack isn't out on the frame the garbage arrived")
end

local function testTheStackIsOutOnTheFrameGarbageTakesItsLastHealth()
  assertGarbageTakingTheLastHealthPutsTheStackOut(createLevelData(2):setGarbageTakesHealth(true):setHealthLastsWholeMatch(true))
  assertGarbageTakingTheLastHealthPutsTheStackOut(createLevelData(2):setGarbageTakesHealth(true))
end

testTheStackIsOutOnTheFrameGarbageTakesItsLastHealth()

---@param levelData LevelData
---@return boolean
local function isOutWithoutHealthDuringShakeTime(levelData)
  local match, stack = createMatch(levelData)
  runFrames(match, 10)
  stack.shake_time = 50
  stack.health = 0
  match:run()
  return stack:game_ended()
end

local function testShakeTimeOnlyFailsToProtectWhenGarbageTakesHealth()
  assert(isOutWithoutHealthDuringShakeTime(createLevelData(20):setGarbageTakesHealth(true)))
  assert(not isOutWithoutHealthDuringShakeTime(createLevelData(20):setHealthLastsWholeMatch(true)))
  assert(not isOutWithoutHealthDuringShakeTime(createLevelData(20)))
end

testShakeTimeOnlyFailsToProtectWhenGarbageTakesHealth()

local function testARollbackGivesTheHealthBack()
  local match, stack = createMatch(createLevelData(20):setHealthLastsWholeMatch(true):setGarbageTakesHealth(true))
  sendGarbage(match, {{4, 1}})
  while stack.health == 20 do
    match:run()
  end
  assert(match:rollbackToFrame(stack, stack.clock - 1))
  assert(stack.health == 20, "health is still " .. stack.health .. " before the garbage arrived")
end

testARollbackGivesTheHealthBack()

local function testUsualHealthIsNotTakenByGarbageAndComesBack()
  local match, stack = createMatch(createLevelData(20))
  sendGarbage(match, {{3, 1}, {4, 1}})
  runUntilGarbageArrives(match, stack)
  assert(stack.health == 20, "garbage took " .. 20 - stack.health)

  stack.health = 5
  runFrames(match, 200)
  assert(stack.health == 20, "health only came back to " .. stack.health)
end

testUsualHealthIsNotTakenByGarbageAndComesBack()

---@param settingName "healthLastsWholeMatch" | "garbageTakesHealth"
---@param levelData LevelData with only that setting on
local function assertLevelDataKeepsSetting(settingName, levelData)
  local sentLevelData = setmetatable(json.decode(json.encode(levelData)), LevelData)
  assert(LevelData.validate(sentLevelData) and sentLevelData[settingName], settingName .. " got lost")
  assert(sentLevelData == levelData and sentLevelData ~= LevelPresets.getModern(10), settingName .. " isn't compared")
  sentLevelData[settingName] = "yes"
  assert(not LevelData.validate(sentLevelData), settingName .. " can only be on or off")
end

local function testLevelDataKeepsTheHealthSettings()
  assertLevelDataKeepsSetting("healthLastsWholeMatch", LevelPresets.getModern(10):setHealthLastsWholeMatch(true))
  assertLevelDataKeepsSetting("garbageTakesHealth", LevelPresets.getModern(10):setGarbageTakesHealth(true))
end

testLevelDataKeepsTheHealthSettings()
