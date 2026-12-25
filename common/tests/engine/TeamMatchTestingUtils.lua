local GameModes = require("common.data.GameModes")
local MatchRules = require("common.data.MatchRules")
local ReplayV3 = require("common.data.ReplayV3")
local InputCompression = require("common.data.InputCompression")
local GeneratorSource = require("common.engine.GeneratorSource")
local LegacyPanelSource = require("common.compatibility.LegacyPanelSource")
local Match = require("common.engine.Match")
local fileUtils = require("client.src.FileUtils")

-- Creates matches of more than two stacks, such as one of the players of recorded versus matches
local TeamMatchTestingUtils = {}

local REPLAY_FOLDER = "common/tests/engine/replays/"
TeamMatchTestingUtils.VERSUS_REPLAYS = {
  "v046-2023-01-28-02-39-32-JamBox-L10-vs-Galadic97-L10-Casual-P1wins.txt",
  "v046-2023-02-11-23-29-43-Newsy-L8-vs-ilikebeingsmart-L8-Casual-P2wins.txt",
  "v046-2023-02-26-02-44-49-Endaris-L10-vs-z26PingMeDiscord-L10-Casual-P1wins.json",
}

---@param teams integer[][]?
---@return MatchRules
function TeamMatchTestingUtils.createTeamRules(teams)
  local rules = deepcpy(GameModes.getPreset(GameModes.IDs.TWO_PLAYER_VS).matchRules)
  rules.matchEndConditions = {[MatchRules.MatchEndConditions.TEAMS_ACTIVE] = 1}
  rules.teams = teams
  rules.doCountdown = false
  return rules
end

---@param stackCount integer
---@return integer[][]
function TeamMatchTestingUtils.createTeamsOfOne(stackCount)
  local teams = {}
  for i = 1, stackCount do
    teams[i] = {i}
  end
  return teams
end

---@param fileName string
---@return ReplayV3
function TeamMatchTestingUtils.loadReplay(fileName)
  return ReplayV3.createFromTable(fileUtils.readJsonFile(REPLAY_FOLDER .. fileName), true)
end

---@return Match match its stacks have no inputs yet
---@return string[] inputs of the players of recorded versus matches, by stack
---@return Stack[] stacks
function TeamMatchTestingUtils.createMatchOfRecordedPlayers()
  local inputs = {}
  local stacks = {}
  local stackCount = 0
  local teams = TeamMatchTestingUtils.createTeamsOfOne(2 * #TeamMatchTestingUtils.VERSUS_REPLAYS)
  local match = Match(GeneratorSource(1, true), TeamMatchTestingUtils.createTeamRules(teams))
  match:setCountdown(true)
  for _, fileName in ipairs(TeamMatchTestingUtils.VERSUS_REPLAYS) do
    local replay = TeamMatchTestingUtils.loadReplay(fileName)
    for _, replayStack in ipairs(replay.stacks) do
      local panelSource = LegacyPanelSource(replay.panelSource.seed, replay.panelSource.shockEnabled)
      panelSource:setAllowAdjacentColorsOnStartingBoard(replay.panelSource.allowAdjacentColorsOnStartingBoard)
      match.panelSource = panelSource
      stackCount = stackCount + 1
      inputs[stackCount] = InputCompression.decompressInputString2(replayStack.inputs)
      stacks[stackCount] = match:createStackWithSettings(replayStack.levelData, false, replayStack.inputMethod)
      stacks[stackCount]:setMaxRunsPerFrame(1)
    end
  end
  match:addVersusTargets()
  match:start()
  return match, inputs, stacks
end

return TeamMatchTestingUtils
