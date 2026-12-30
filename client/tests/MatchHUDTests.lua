local GameBaseScene = require("client.src.scenes.GameBaseScene")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local IdleMatchTestingUtils = require("client.tests.IdleMatchTestingUtils")
local MatchDrawingTestingUtils = require("client.tests.MatchDrawingTestingUtils")
local MatchHUD = require("client.src.scenes.components.MatchHUD")
local ui = require("client.src.ui")

local createIdleMatch, runFrames = IdleMatchTestingUtils.createIdleMatch, IdleMatchTestingUtils.runFrames
local countWrittenTexts = MatchDrawingTestingUtils.countWrittenTexts

---@param match ClientMatch
---@return GameBaseScene scene with only what drawing its HUD takes
local function createSceneToDrawHUD(match)
  local scene = setmetatable({match = match}, {__index = GameBaseScene})
  scene:createMatchHUD()
  return scene
end

local function testTwoPlayersHaveNameAndHealthBelowAndWinCountsBesideTheTime()
  local match = createIdleMatch(2)
  runFrames(match, 1)
  for i, player in ipairs(match.players) do
    player:setWinCount(500 + i)
    local engine = match.stacks[i].engine
    engine.levelData:setMaxHealth(100)
    engine.health = 40 + i
  end
  MatchDrawingTestingUtils.skipDrawingOfCharacters(match)
  local scene = createSceneToDrawHUD(match)
  local draw = function() scene:drawHUD() end
  local counts = countWrittenTexts(draw)
  local colors = MatchDrawingTestingUtils.getColorsOfWrittenTexts(draw)
  match:deinit()

  for i = 1, 2 do
    assert(counts["Player " .. i] == 1 and counts[tostring(40 + i)] == 1, "player " .. i .. "'s name or health isn't there once")
    assert(colors[tostring(500 + i)] == GAME.theme:getTeamColor(i), "player " .. i .. "'s win count isn't in its color")
  end
end

testTwoPlayersHaveNameAndHealthBelowAndWinCountsBesideTheTime()

local function testNameStaysInPlaceWhileHealthKeepsItsNumberOfDigits()
  local match = createIdleMatch(2)
  runFrames(match, 1)
  local stack = match.stacks[1]
  stack.engine.levelData:setMaxHealth(100)

  local plate = ui.NameAndHealthPlate({stack = stack})
  plate:layOut()
  local places = {}
  local original = GraphicsUtil.printWithinWidth
  GraphicsUtil.printWithinWidth = function(text, _, x, _, maxWidth)
    if text == "Player 1" then
      places[#places + 1] = x .. " " .. maxWidth
    end
  end
  for _, health in ipairs({80, 71, 9}) do
    stack.engine.health = health
    plate:draw()
  end
  GraphicsUtil.printWithinWidth = original
  match:deinit()

  assert(places[1] == places[2], "the name moves as health goes from 80 to 71")
  assert(places[2] ~= places[3], "the name doesn't use the room of a digit that health no longer has")
end

testNameStaysInPlaceWhileHealthKeepsItsNumberOfDigits()

local function testHealthIsAtTheOuterEndOfBothPlayersPlates()
  local match = createIdleMatch(2)
  runFrames(match, 1)
  for i, stack in ipairs(match.stacks) do
    stack.engine.levelData:setMaxHealth(100)
    stack.engine.health = 40 + i
  end
  MatchDrawingTestingUtils.skipDrawingOfCharacters(match)
  local scene = createSceneToDrawHUD(match)
  local places = MatchDrawingTestingUtils.getPlacesOfWrittenTexts(function() scene:drawHUD() end)
  match:deinit()
  assert(places["41"].x < places["Player 1"].x, "the left player's health is right of their name")
  assert(places["42"].x > places["Player 2"].x, "the right player's health is left of their name")
end

testHealthIsAtTheOuterEndOfBothPlayersPlates()

local function testOneHealthIsNotShown()
  local match = createIdleMatch(2)
  for i, player in ipairs(match.players) do
    player:setWinCount(500 + i)
    local engine = match.stacks[i].engine
    engine.levelData:setMaxHealth(1)
    engine.health = 1
  end
  MatchDrawingTestingUtils.skipDrawingOfCharacters(match)
  local scene = createSceneToDrawHUD(match)
  local texts = countWrittenTexts(function() scene:drawHUD() end)
  match:deinit()

  assert(not texts["1"], "the health of a stack that has only 1 is shown")
  assert(texts["Player 1"] == 1 and texts["Player 2"] == 1)
end

testOneHealthIsNotShown()

local function testTheWinCountsOverlapNeitherTheTimeNorTheTelegraphs()
  local match = createIdleMatch(2)
  MatchDrawingTestingUtils.checkWinCountsBesideTheTime(match, MatchHUD({match = match, showsTime = true}))
  match:deinit()
end

testTheWinCountsOverlapNeitherTheTimeNorTheTelegraphs()

local function testChangingTheWinCountForDisplayAlsoResizesItsPlate()
  local match = createIdleMatch(2)
  local hud = MatchHUD({match = match, showsTime = true})
  local plate = MatchDrawingTestingUtils.findElements(hud, "WinCountPlate")[1]
  local width = plate.layoutRect.width
  match.players[1]:setModifiedWins(12345678)
  local newWidth = plate.layoutRect.width
  match:deinit()
  assert(newWidth > width)
end

testChangingTheWinCountForDisplayAlsoResizesItsPlate()
