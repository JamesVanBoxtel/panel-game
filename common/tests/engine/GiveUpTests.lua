local GameModes = require("common.data.GameModes")
local MatchRules = require("common.data.MatchRules")
local LevelPresets = require("common.data.LevelPresets")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local ReplayV3 = require("common.data.ReplayV3")
local Match = require("common.engine.Match")
local GeneratorSource = require("common.engine.GeneratorSource")
local TeamMatchTestingUtils = require("common.tests.engine.TeamMatchTestingUtils")

---@param stackCount integer
---@param inputMethod InputMethod
---@return Match match its stacks have no inputs yet
---@return Stack[] stacks
local function createMatch(stackCount, inputMethod)
  local rules = deepcpy(GameModes.getPreset(GameModes.IDs.TWO_PLAYER_VS).matchRules)
  rules.matchEndConditions = {[MatchRules.MatchEndConditions.TEAMS_ACTIVE] = 1}
  rules.teams = TeamMatchTestingUtils.createTeamsOfOne(stackCount)
  local match = Match(GeneratorSource(1, true), rules)
  local stacks = {}
  for i = 1, stackCount do
    stacks[i] = match:createStackWithSettings(LevelPresets.getModern(10), false, inputMethod)
    stacks[i]:setMaxRunsPerFrame(1)
  end
  match:addVersusTargets()
  match:start()
  return match, stacks
end

---@param match Match
---@param frameCount integer
local function runFrames(match, frameCount)
  for _ = 1, frameCount do
    match:run()
  end
end

---@param stack Stack
---@param frameCount integer
---@return string
local function createIdleInputs(stack, frameCount)
  return string.rep(stack:idleInput(), frameCount)
end

---@param inputMethod InputMethod
---@param giveUpFrame integer
local function testGivingUpPutsTheStackOutAndTheMatchGoesOn(inputMethod, giveUpFrame)
  local match, stacks = createMatch(3, inputMethod)
  local quitter = stacks[2]
  quitter:receiveConfirmedInput(createIdleInputs(quitter, giveUpFrame - 1) .. KeyDataEncoding.giveUp)
  stacks[1]:receiveConfirmedInput(createIdleInputs(quitter, 400))
  stacks[3]:receiveConfirmedInput(createIdleInputs(quitter, 400))
  runFrames(match, 400)
  assert(quitter:game_ended() and quitter.clock == giveUpFrame, "gave up on frame " .. giveUpFrame .. ", ran " .. quitter.clock)
  assert(stacks[1].clock == 400 and not match:hasEnded(), "the match didn't go on without them")
end

testGivingUpPutsTheStackOutAndTheMatchGoesOn("controller", 1)
testGivingUpPutsTheStackOutAndTheMatchGoesOn("controller", 300)
testGivingUpPutsTheStackOutAndTheMatchGoesOn("touch", 1)
testGivingUpPutsTheStackOutAndTheMatchGoesOn("touch", 300)

---@param match Match
---@return string
local function describeResult(match)
  assert(match:hasEnded(), "the match didn't end")
  local parts = {"ended on " .. match.gameOverClock}
  for i, stack in ipairs(match.stacks) do
    parts[#parts + 1] = "stack " .. i .. " ran " .. stack.clock .. " and is out on " .. stack.game_over_clock
  end
  return table.concat(parts, "\n")
end

-- The others were behind, on or past the frame the player gave up on when the news of it arrived.
---@param othersFrame integer
---@return Match
local function playUntilTheLastOneIsLeft(othersFrame)
  local match, stacks = createMatch(3, "controller")
  stacks[2]:receiveConfirmedInput(createIdleInputs(stacks[2], 299))
  stacks[1]:receiveConfirmedInput(createIdleInputs(stacks[1], othersFrame))
  stacks[3]:receiveConfirmedInput(createIdleInputs(stacks[3], othersFrame))
  runFrames(match, 500)
  assert(stacks[1].clock == othersFrame, "the others are on frame " .. stacks[1].clock)

  stacks[2]:receiveConfirmedInput(KeyDataEncoding.giveUp)
  stacks[1]:receiveConfirmedInput(createIdleInputs(stacks[1], 600 - othersFrame))
  stacks[3]:receiveConfirmedInput(createIdleInputs(stacks[3], 499 - othersFrame) .. KeyDataEncoding.giveUp)
  runFrames(match, 600)
  assert(match:hasEnded(), "the match didn't end with one player left")
  local winners = match:getWinners()
  assert(#winners == 1 and winners[1] == stacks[1], "the player who stayed didn't win")
  return match
end

local function testLateNewsOfGivingUpEndsInTheSameMatch()
  local expected = describeResult(playUntilTheLastOneIsLeft(299))
  for _, othersFrame in ipairs({200, 300, 450}) do
    local actual = describeResult(playUntilTheLastOneIsLeft(othersFrame))
    assert(actual == expected, "others on frame " .. othersFrame .. " expected\n" .. expected .. "\ngot\n" .. actual)
  end
end

testLateNewsOfGivingUpEndsInTheSameMatch()

local function testAReplayKeepsWhoGaveUp()
  local match = playUntilTheLastOneIsLeft(300)
  local replay = ReplayV3.createFromTable(json.decode(json.encode(match:createNewReplay())), true)
  local replayedMatch = Match.createFromReplay(replay)
  replayedMatch:start()
  runFrames(replayedMatch, 700)
  local expected = describeResult(match)
  local actual = describeResult(replayedMatch)
  assert(actual == expected, "the replay expected\n" .. expected .. "\ngot\n" .. actual)
end

testAReplayKeepsWhoGaveUp()
