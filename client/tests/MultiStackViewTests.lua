local DateFormat = require("client.src.DateFormat")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local IdleMatchTestingUtils = require("client.tests.IdleMatchTestingUtils")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local MatchDrawingTestingUtils = require("client.tests.MatchDrawingTestingUtils")
local StackGridLayout = require("client.src.graphics.StackGridLayout")
local tableUtils = require("common.lib.tableUtils")
local TeamMatchTestingUtils = require("common.tests.engine.TeamMatchTestingUtils")
local Telegraph = require("client.src.graphics.Telegraph")

local createIdleMatch, runFrames = IdleMatchTestingUtils.createIdleMatch, IdleMatchTestingUtils.runFrames
local countWrittenTexts = MatchDrawingTestingUtils.countWrittenTexts
local skipDrawingOfCharacters = MatchDrawingTestingUtils.skipDrawingOfCharacters

local function testTheLocalPlayersStackIsFollowed()
  local match = createIdleMatch(4, 3)
  local view = assert(match.multiStackView)
  assert(view.followedStack == match.stacks[3])
  assert(#view.gridStacks == 3 and not tableUtils.indexOf(view.gridStacks, match.stacks[3]))
  for i, stack in ipairs(match.stacks) do
    assert(stack:canPlaySfx() == (i == 3), "only the followed stack plays sounds")
    if i ~= 3 then
      assert(stack.gfxScale < match.stacks[3].gfxScale)
    end
  end
  match:deinit()
end

testTheLocalPlayersStackIsFollowed()

local function testTheFirstStackIsFollowedWhenWatching()
  local match = createIdleMatch(3)
  local view = assert(match.multiStackView)
  assert(view.followedStack == match.stacks[1])
  match:deinit()
end

testTheFirstStackIsFollowedWhenWatching()

local function testAStackThatIsOutStaysWhileTheOthersWouldntGrowWithoutIt()
  local match = createIdleMatch(4)
  local view = assert(match.multiStackView)
  runFrames(match, 100, 2)
  view:updateLayout()
  assert(#view.gridStacks == 3 and tableUtils.indexOf(view.gridStacks, match.stacks[2]))
  match:deinit()
end

testAStackThatIsOutStaysWhileTheOthersWouldntGrowWithoutIt()

local function testStacksThatAreOutLeaveSomeTimeLaterOnceTheOthersGrowWithoutThem()
  local match = createIdleMatch(20)
  local view = assert(match.multiStackView)
  for i = 2, 15 do
    runFrames(match, 1, i)
  end
  view:updateLayout()
  assert(#view.gridStacks == 19, "stacks are gone right after they went out")
  local crowdedScale = view.gridScale
  runFrames(match, 100)
  view:updateLayout()
  assert(#view.gridStacks == 5 and not tableUtils.indexOf(view.gridStacks, match.stacks[2]))
  assert(view.gridScale > crowdedScale)
  match:deinit()
end

testStacksThatAreOutLeaveSomeTimeLaterOnceTheOthersGrowWithoutThem()

local function testTheEffectsOfAStackThatIsOutEndWhileOthersPlayOn()
  local match = createIdleMatch(3)
  local stack = match.stacks[1]
  ---@diagnostic disable-next-line: missing-fields
  stack.character = {popfx_style = "burst", images = {}}
  runFrames(match, 1, 1)
  assert(stack:game_ended() and stack.pop_q:len() > 0, "going out has no effects")
  for i = 2, 3 do
    match.stacks[i].engine:receiveConfirmedInput(string.rep(KeyDataEncoding.idle, 100))
  end
  for _ = 1, 100 do
    match:run()
  end
  assert(not match.ended and stack.pop_q:len() == 0, stack.pop_q:len() .. " effects are left")
  match:deinit()
end

testTheEffectsOfAStackThatIsOutEndWhileOthersPlayOn()

local function testAttacksAreDrawnAtTheirTarget()
  local match = createIdleMatch(4)
  TeamMatchTestingUtils.sendCombo(match.stacks[3].engine, 4)
  runFrames(match, 5)
  TeamMatchTestingUtils.sendCombo(match.stacks[3].engine, 5)
  runFrames(match, 5)

  local view = assert(match.multiStackView)
  local attacks = view:getAttacksByReceiver()
  assert(#attacks[match.stacks[4]] == 1 and attacks[match.stacks[4]][1].garbage.width == 4)
  assert(#attacks[match.stacks[1]] == 1 and attacks[match.stacks[1]][1].garbage.width == 5)
  assert(attacks[match.stacks[1]][1].sender == match.stacks[3])
  assert(not attacks[match.stacks[2]])
  match:deinit()
end

testAttacksAreDrawnAtTheirTarget()

---@param stack PlayerStack
---@return table<integer, ClientStack> sources whose art each garbage block on the board is drawn with, by width
local function getArtSourcesByWidth(stack)
  local sources = {}
  for row = 1, #stack.engine.panels do
    for col = 1, stack.engine.width do
      local panel = stack.engine.panels[row][col]
      if panel.isGarbage then
        sources[panel.width] = stack:getGarbageArtSource(panel)
      end
    end
  end
  return sources
end

local function testGarbageIsDrawnWithItsSendersArt()
  local match, players = createIdleMatch(3)
  TeamMatchTestingUtils.sendCombo(match.stacks[3].engine, 4)
  TeamMatchTestingUtils.sendCombo(match.stacks[2].engine, 3)
  runFrames(match, 5)
  TeamMatchTestingUtils.sendCombo(match.stacks[2].engine, 5)
  runFrames(match, 400)

  local receiver = match:getStackOfPlayer(players[1])
  local sources = getArtSourcesByWidth(receiver)
  assert(sources[4] == match.stacks[3])
  assert(sources[5] == match.stacks[2])

  assert(match.engine:rollbackToFrame(receiver.engine, receiver.engine.clock - 200))
  runFrames(match, 1)
  sources = getArtSourcesByWidth(receiver)
  assert(sources[4] == match.stacks[3])
  assert(sources[5] == match.stacks[2])
  match:deinit()
end

testGarbageIsDrawnWithItsSendersArt()

-- Returns where the attack is drawn on the frame of its flight.
---@param sender ClientStack
---@param receiver ClientStack
---@param attackFrame integer
---@return number x
---@return number y
---@return number scale
local function getDrawnAttack(sender, receiver, attackFrame)
  ---@diagnostic disable-next-line: missing-fields
  sender.character = {telegraph_garbage_images = {attack = {getDimensions = function() return 48, 48 end}}}
  local originalDraw = GraphicsUtil.draw
  local drawn
  ---@diagnostic disable-next-line: duplicate-set-field
  GraphicsUtil.draw = function(_, x, y, _, scale)
    drawn = {x, y, scale}
  end
  Telegraph:renderAttack(sender, receiver, sender.engine.stopWatch - attackFrame, 0, 3, 2)
  GraphicsUtil.draw = originalDraw
  return drawn[1], drawn[2], drawn[3]
end

local function testAnAttackFliesFromTheSizeOfItsSenderToThatOfItsTarget()
  local match = createIdleMatch(8, 1)
  runFrames(match, 100)
  local large, small = match.stacks[1], match.stacks[5]
  local x, y, startScale = getDrawnAttack(small, large, Telegraph:attackAnimationStartFrame())
  assert(math.floatsEqualWithPrecision(x, (small.panelOriginX + 16) * small.gfxScale, 6))
  assert(math.floatsEqualWithPrecision(y, (small.panelOriginY + 8 * 16) * small.gfxScale, 6))

  local endX, endY, endScale = getDrawnAttack(small, large, Telegraph:attackAnimationEndFrame() - 1)
  assert(endScale > startScale, startScale .. " " .. endScale)
  local largeRight = (large.frameOriginX + large.baseWidth) * large.gfxScale
  assert(endX < largeRight + 0.1 * (x - largeRight), "a frame before it arrives it is almost there")
  assert(endY < large.frameOriginY * large.gfxScale)
  match:deinit()
end

testAnAttackFliesFromTheSizeOfItsSenderToThatOfItsTarget()

local function testPlacesCountTheTeamsThatLastedLonger()
  local match = createIdleMatch(4)
  runFrames(match, 10, 2)
  runFrames(match, 10, 4)
  assert(match.engine:getPlaceOfStack(2) == 4)
  assert(match.engine:getPlaceOfStack(4) == 3)
  assert(match.engine:getPlaceOfStack(1) == nil)
  runFrames(match, 10, 1)
  assert(match.engine:hasEnded())
  assert(match.engine:getPlaceOfStack(1) == 2)
  assert(match.engine:getPlaceOfStack(3) == 1)
  match:deinit()
end

testPlacesCountTheTeamsThatLastedLonger()

-- The drawing itself needs a window, which the runs without one stub
local function testEveryStackIsDrawnEachFrame()
  local match = createIdleMatch(9)
  runFrames(match, 1)
  local draws = skipDrawingOfCharacters(match)
  local view = assert(match.multiStackView)
  for _ = 1, 9 do
    view:render()
  end
  for i = 1, 9 do
    assert(draws[i] == 9, "stack " .. i .. " was drawn " .. draws[i] .. " times in 9 frames")
  end
  match:deinit()
end

testEveryStackIsDrawnEachFrame()

local function testStacksTakeTurnsBeingDrawnInALargeMatch()
  local match = createIdleMatch(99)
  runFrames(match, 1)
  local draws = skipDrawingOfCharacters(match)
  local view = assert(match.multiStackView)
  for _ = 1, 5 do
    view:render()
  end
  assert(draws[1] == 5, "the followed stack is drawn every frame")
  for i = 2, 99 do
    assert(draws[i] == 2, "stack " .. i .. " was drawn " .. draws[i] .. " times in the first and the 4 frames after it")
  end
  match:deinit()
end

testStacksTakeTurnsBeingDrawnInALargeMatch()

local function testHealthIsBelowEveryStackOnce()
  local match = createIdleMatch(3)
  runFrames(match, 1)
  for i, stack in ipairs(match.stacks) do
    stack.engine.levelData:setMaxHealth(100)
    stack.engine.health = 40 + i
  end
  skipDrawingOfCharacters(match)
  local showsIngameInfos = config.show_ingame_infos
  config.show_ingame_infos = true
  local view = assert(match.multiStackView)
  local render = function() view:render() end
  local below = countWrittenTexts(render)
  config.show_ingame_infos = showsIngameInfos
  match:deinit()

  assert(below["41"] == 1 and below["42"] == 1 and below["43"] == 1)
end

testHealthIsBelowEveryStackOnce()

local function testThePlaceOfAStackThatIsOutReplacesItsHealth()
  local match = createIdleMatch(4)
  runFrames(match, 10, 2)
  runFrames(match, 10, 1)
  for i, stack in ipairs(match.stacks) do
    stack.engine.levelData:setMaxHealth(100)
    stack.engine.health = 40 + i
  end
  skipDrawingOfCharacters(match)
  local view = assert(match.multiStackView)
  local texts = countWrittenTexts(function() view:render() end)
  match:deinit()
  assert(texts["4th"] == 1 and texts["3rd"] == 1, "a place in the grid or the followed stack's isn't there once")
  assert(not texts["1st"] and not texts["2nd"], "a stack that is still in has a place")
  assert(texts["43"] == 1 and texts["44"] == 1, "a stack that is still in has no health")
  assert(not texts["41"] and not texts["42"], "a stack that is out still has its health")
end

testThePlaceOfAStackThatIsOutReplacesItsHealth()

local function testTheWinnerStillShowsTheirHealth()
  for winner = 1, 2 do
    local match = createIdleMatch(3)
    runFrames(match, 10, 3)
    runFrames(match, 10, 3 - winner)
    assert(match.engine:hasEnded())
    for i, stack in ipairs(match.stacks) do
      stack.engine.levelData:setMaxHealth(100)
      stack.engine.health = 40 + i
    end
    skipDrawingOfCharacters(match)
    local view = assert(match.multiStackView)
    local texts = countWrittenTexts(function() view:render() end)
    match:deinit()
    assert(texts[tostring(40 + winner)] == 1, "the health of winner " .. winner .. " is gone")
    assert(texts["1st  Player " .. winner] == 1, "the place of winner " .. winner .. " isn't before their name")
    assert(texts["2nd"] == 1 and texts["3rd"] == 1)
  end
end

testTheWinnerStillShowsTheirHealth()

local function testEveryPlayersHandicapIsShown()
  local match = createIdleMatch(3)
  for i, player in ipairs(match.players) do
    player.handicap = {healthMultiplier = i / 2, attackMultiplier = 1 + i / 10}
  end
  skipDrawingOfCharacters(match)
  local view = assert(match.multiStackView)
  view.gridStacks = {}
  view:updateLayout()
  local texts = countWrittenTexts(function() view:render() end)
  match:deinit()
  for _, percent in ipairs({"50%", "100%", "150%", "110%", "120%", "130%"}) do
    assert(texts[percent] == 1, percent .. " is written " .. (texts[percent] or 0) .. " times")
  end
end

testEveryPlayersHandicapIsShown()

local function testPlacesAreShownWithoutHealthToo()
  for _, playerCount in ipairs({4, 80}) do
    local match = createIdleMatch(playerCount)
    for _, stack in ipairs(match.stacks) do
      stack.engine.levelData:setMaxHealth(1)
    end
    local view = assert(match.multiStackView)
    view.gridStacks = {}
    view:updateLayout()
    runFrames(match, 10, 2)
    runFrames(match, 10, 1)
    skipDrawingOfCharacters(match)
    local texts = countWrittenTexts(function()
      for _ = 1, 4 do
        view:render()
      end
    end)
    match:deinit()
    local lastPlace = playerCount .. "th"
    assert(texts[lastPlace] or texts[lastPlace .. "  Player 2"], "the place isn't in the grid with " .. playerCount .. " players")
    assert(texts[DateFormat.formatOrdinal(playerCount - 1)], "the followed stack's place is missing")
  end
end

testPlacesAreShownWithoutHealthToo()

local function testTeamsWinCountsAreWrittenInTheirColors()
  local match = createIdleMatch(6)
  for i, player in ipairs(match.players) do
    player:setWinCount(500 + i)
  end
  skipDrawingOfCharacters(match)
  local view = assert(match.multiStackView)
  local colors = MatchDrawingTestingUtils.getColorsOfWrittenTexts(function() view:render() end)
  match:deinit()

  for i = 1, 6 do
    assert(colors[tostring(500 + i)] == GAME.theme:getTeamColor(i), "the win count of team " .. i .. " isn't in its color")
  end
end

testTeamsWinCountsAreWrittenInTheirColors()

local function testNoHealthIsLargerThanThatOfTheFollowedStack()
  for _, playerCount in ipairs({3, 4, 6, 10, 30}) do
    local match = createIdleMatch(playerCount)
    runFrames(match, 1)
    for i, stack in ipairs(match.stacks) do
      stack.engine.levelData:setMaxHealth(999)
      stack.engine.health = 500 + i
    end
    skipDrawingOfCharacters(match)
    local view = assert(match.multiStackView)
    local places = MatchDrawingTestingUtils.getPlacesOfWrittenTexts(function() view:render() end)
    match:deinit()
    local ownHeight = places["501"].font:getHeight()
    for i = 2, playerCount do
      assert(places[tostring(500 + i)].font:getHeight() <= ownHeight, "health is larger than one's own with " .. playerCount .. " players")
    end
  end
end

testNoHealthIsLargerThanThatOfTheFollowedStack()

local function testTeammatesAreFirstInTheGridAndTeamsStayTogether()
  local match = createIdleMatch(6, 3, {{1, 4}, {2, 6}, {3, 5}})
  local view = assert(match.multiStackView)
  local order = tableUtils.map(view.gridStacks, function(stack) return stack.engine.which end)
  assert(table.concat(order, " ") == "5 1 4 2 6", table.concat(order, " "))
  match:deinit()
end

testTeammatesAreFirstInTheGridAndTeamsStayTogether()

---@param match ClientMatch whose players won 500 times and their number, unlike any other number drawn
---@return table<string, integer> counts of the texts written while drawing it
local function countTextsWithWins(match)
  for i, player in ipairs(match.players) do
    player:setWinCount(500 + i)
  end
  skipDrawingOfCharacters(match)
  local view = assert(match.multiStackView)
  return countWrittenTexts(function() view:render() end)
end

local function testOneHealthIsNotShown()
  local match = createIdleMatch(4)
  for _, stack in ipairs(match.stacks) do
    stack.engine.levelData:setMaxHealth(1)
    stack.engine.health = 1
  end
  local texts = countTextsWithWins(match)
  match:deinit()

  assert(not texts["1"], "the health of a stack that has only 1 is shown")
  assert(texts["Player 1"] == 1 and texts["Player 2"] == 1)
end

testOneHealthIsNotShown()

local function testEachTeamHasOneWinCount()
  local match = createIdleMatch(5, 1, {{1, 2}, {3, 4}, {5}})
  local texts = countTextsWithWins(match)
  match:deinit()
  assert(texts["502"] == 1 and texts["504"] == 1 and texts["505"] == 1)
  assert(not texts["501"] and not texts["503"], "a teammate has a win count of their own")
end

testEachTeamHasOneWinCount()

local function testWinCountsAppearWhenTwentyOpponentsAreLeft()
  local match = createIdleMatch(22, 1)
  runFrames(match, 1)
  local texts = countTextsWithWins(match)
  assert(not texts["501"] and not texts["522"], "win counts of 21 opponents are shown")
  runFrames(match, 100, 5)
  assert(match.multiStackView):updateLayout()
  texts = countTextsWithWins(match)
  assert(texts["501"] == 1 and texts["522"] == 1)
  match:deinit()
end

testWinCountsAppearWhenTwentyOpponentsAreLeft()

local function testNothingInTheGridOverlapsOrLeavesTheCanvas()
  local match = createIdleMatch(99, 1)
  local view = assert(match.multiStackView)
  local canvasSizes = {{1280, 720}, {1680, 720}, {960, 720}, {StackGridLayout.MIN_CANVAS_WIDTH, 720}}
  local groupings = {{1, 2}, {3}, {2, 3}, {4, 5}, {1, 2, 2, 2}, {9, 10}, {3, 4, 4, 4, 4, 4}, {7, 1, 5, 2}, {48, 50}, {32, 33, 33}}
  for _, stackCount in ipairs({1, 2, 3, 5, 7, 8, 11, 14, 17, 20, 21, 35, 50, 77, 98}) do
    groupings[#groupings + 1] = IdleMatchTestingUtils.createGroupsOfOne(stackCount)
  end
  for _, groupSizes in ipairs(groupings) do
    local stackCount = 0
    for _, groupSize in ipairs(groupSizes) do
      stackCount = stackCount + groupSize
    end
    view.gridStacks = {unpack(match.stacks, 2, stackCount + 1)}
    view.showsWinCounts = stackCount <= 20
    for _, size in ipairs(canvasSizes) do
      for _, showsHealth in ipairs({true, false}) do
        local width, height = size[1], size[2]
        view:layOutGrid(StackGridLayout.getGrid(width, height, groupSizes, view.showsWinCounts, showsHealth, showsHealth), width, height)
        local elements = MatchDrawingTestingUtils.findElements(view.rootElement, "StackCell")
        assert(#elements == stackCount)
        for _, elementType in ipairs({"WinCountPlate", "TimePlate", "NameAndHealthPlate"}) do
          tableUtils.appendToList(elements, MatchDrawingTestingUtils.findElements(view.rootElement, elementType))
        end
        local areas = tableUtils.map(elements, MatchDrawingTestingUtils.getScreenArea)
        areas[#areas + 1] = MatchDrawingTestingUtils.getTelegraphArea(match)
        MatchDrawingTestingUtils.checkNoneOverlapOrLeaveTheCanvas(areas, width, height, table.concat(groupSizes, " ") .. " stacks on a width of " .. width)
      end
    end
  end
  match:deinit()
end

testNothingInTheGridOverlapsOrLeavesTheCanvas()

local function testTheWinCountsOverlapNeitherTheTimeNorTheTelegraphs()
  local match = createIdleMatch(4, 1, {{1, 2}, {3, 4}})
  MatchDrawingTestingUtils.checkWinCountsBesideTheTime(match, assert(match.multiStackView).rootElement)
  match:deinit()
end

testTheWinCountsOverlapNeitherTheTimeNorTheTelegraphs()
