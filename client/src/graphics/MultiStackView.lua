local class = require("common.lib.class")
local tableUtils = require("common.lib.tableUtils")
local DebugSettings = require("client.src.debug.DebugSettings")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local StackGridLayout = require("client.src.graphics.StackGridLayout")
local Telegraph = require("client.src.graphics.Telegraph")
local ui = require("client.src.ui")
local Layout = require("client.src.ui.Layout")
local consts = require("common.engine.consts")

local MAX_GRID_STACKS_DRAWN_PER_FRAME = 25
local FRAMES_SHOWN_AFTER_GOING_OUT = 70
local MIN_GRID_GROWTH_TO_MOVE_STACKS = 1.18
local TELEGRAPH_PLACES = 4
local MAX_OPPONENTS_WITH_WIN_COUNTS = 20
local TOP_BAR_PADDING = {left = 22, right = 4}
local TOP_BAR_Y = 4
local GROWING = {horizontal = Layout.GROW, vertical = Layout.GROW}

---@class DrawnAttack
---@field sender ClientStack
---@field garbage Garbage

-- The stacks of a team that are in one row of the grid
---@class StackGroup
---@field team ClientStack[] all of the team
---@field stacks ClientStack[] of the team in the row
---@field winCountPlate WinCountPlate? above them, none for the followed stack's teammates

-- Draws the stacks of a match with more than two. The others than the followed one take turns once they are too many to draw all
-- of them every frame.
---@class MultiStackView
---@field match ClientMatch
---@field followedStack PlayerStack|ChallengeModePlayerStack the local player's stack, or the first one when watching
---@field followedTeam ClientStack[] the followed stack and its teammates
---@field otherTeams ClientStack[][]
---@field gridStacks ClientStack[] the stacks beside the followed one that are shown, team by team, its teammates first
---@field neededStacks ClientStack[] those of them that are in or only just went out
---@field showsWinCounts boolean whether few enough opponents are shown for the win count of each team
---@field gridScale number the gfxScale of the stacks in the grid
---@field rootElement UiElement of everything but the attacks: the plates, and the cells the stacks have their places from
---@field stackCells table<ClientStack, StackCell> of the stacks the grid was last laid out for
---@field stackGroups StackGroup[] that the grid was last laid out for, from the top down
---@field winCountPlates WinCountPlate[]
---@field gridCanvas love.graphics.Texture? what the grid looked like when each of its stacks was last drawn
---@field framesDrawn integer
---@overload fun(match: ClientMatch): MultiStackView
local MultiStackView = class(
---@param self MultiStackView
---@param match ClientMatch
function(self, match)
  self.match = match
  self.followedStack = tableUtils.first(match.stacks, function(stack) return stack.is_local end) or match.stacks[1]
  self.followedTeam = {self.followedStack}
  self.otherTeams = {}
  for _, engineStacks in ipairs(match.engine:getStacksByTeam()) do
    local team = tableUtils.map(engineStacks, function(engineStack) return match.stacks[engineStack.which] end)
    if tableUtils.indexOf(team, self.followedStack) then
      self.followedTeam = team
    else
      self.otherTeams[#self.otherTeams + 1] = team
    end
  end
  self.gridStacks = {}
  self.neededStacks = {}
  self.showsWinCounts = false
  self.gridScale = 0
  self.framesDrawn = 0

  for _, stack in ipairs(match.stacks) do
    stack:setupForRenderIndex(1)
    stack.isAudible = stack == self.followedStack
  end
  self:updateLayout()
  for _, player in ipairs(match.players) do
    player:connectSignal("winsChanged", self, self.fitWinCounts)
  end
end)

-- Frees the grid's canvas, which the next draw makes again
function MultiStackView:deinit()
  local gridCanvas = self.gridCanvas
  if gridCanvas then
    gridCanvas:release()
    self.gridCanvas = nil
  end
end

-- Returns if the grid shows the stack: it isn't the followed one, and is still in or went out just now
---@param stack ClientStack
---@return boolean
function MultiStackView:isStackNeededInGrid(stack)
  if stack == self.followedStack then
    return false
  end
  return not stack:game_ended() or self.match.engine.clock < stack.engine.game_over_clock + FRAMES_SHOWN_AFTER_GOING_OUT
end

-- Returns the stacks of each team that the grid has to show, the followed stack's teammates first.
---@return ClientStack[][]
function MultiStackView:getNeededTeams()
  local teams = {}
  for _, team in ipairs({self.followedTeam, unpack(self.otherTeams)}) do
    local needed = tableUtils.filter(team, function(stack) return self:isStackNeededInGrid(stack) end)
    if #needed > 0 then
      teams[#teams + 1] = needed
    end
  end
  return teams
end

-- Lays the grid out again when a stack joined it or few enough opponents are left to show win counts. Stacks that are out stay
-- in it until the others would be clearly larger without them.
function MultiStackView:updateLayout()
  local needed = {}
  local groupSizes = {}
  for i, team in ipairs(self:getNeededTeams()) do
    groupSizes[i] = #team
    tableUtils.appendToList(needed, team)
  end
  local hasNewStack = tableUtils.trueForAny(needed, function(stack) return not tableUtils.indexOf(self.gridStacks, stack) end)
  local hasSameStacks = #needed == #self.neededStacks and not hasNewStack
  local width, height = GAME:getCanvasSize()
  local isCanvasCurrent = self:hasCurrentCanvas(width, height)
  if hasSameStacks and isCanvasCurrent then
    return
  end

  self.neededStacks = needed
  local opponentCount = tableUtils.count(needed, function(stack) return not tableUtils.indexOf(self.followedTeam, stack) end)
  local showsWinCounts = opponentCount <= MAX_OPPONENTS_WITH_WIN_COUNTS
  local isShowingOtherWinCounts = showsWinCounts ~= self.showsWinCounts
  local showsHealth = tableUtils.trueForAny(needed, function(stack) return stack:hasHealthToSpare() end)
  local showsHandicaps = tableUtils.trueForAny(needed, function(stack) return stack.player.handicap ~= nil end)
  local layoutWidth, layoutHeight = math.max(width, StackGridLayout.MIN_CANVAS_WIDTH), math.max(height, consts.CANVAS_HEIGHT)
  local grid = StackGridLayout.getGrid(layoutWidth, layoutHeight, groupSizes, showsWinCounts, showsHealth, showsHandicaps)
  local isClearlyLarger = grid.sizes.scale >= self.gridScale * MIN_GRID_GROWTH_TO_MOVE_STACKS
  if hasNewStack or isShowingOtherWinCounts or not isCanvasCurrent or isClearlyLarger then
    self.gridStacks = needed
    self.showsWinCounts = showsWinCounts
    self:layOutGrid(grid, layoutWidth, layoutHeight)
    self:showWinCountOfEachTeamOnce()
    self:createCanvas(width, height)
  end
end

-- Creates the elements around the followed stack and in the grid anew and moves the stacks to their places in it.
---@param grid StackGrid for the stacks in gridStacks
---@param width number
---@param height number
function MultiStackView:layOutGrid(grid, width, height)
  self.gridScale = grid.sizes.scale
  self.stackCells = {}
  self.stackGroups = {}
  self.winCountPlates = {}
  local followed = StackGridLayout.getFollowedPlace()
  self.followedStack.gfxScale = followed.scale
  self.followedStack:moveToPosition(followed.x, followed.y)

  local margins = StackGridLayout.MARGINS
  self.rootElement = ui.UiElement({
    layoutRules = {
      sizing = Layout.fixedSize(width, height),
      layoutDirection = "topToBottom",
      padding = {left = margins.left, right = margins.right, bottom = margins.bottom}
    }
  })
  self.rootElement:addChild(self:createTopBar(margins.top))
  self.rootElement:addChild(self:createGrid(grid))
  self.rootElement:addChild(ui.NameAndHealthPlate({stack = self.followedStack, match = self.match}))
  self:fitWinCounts()

  for stack, cell in pairs(self.stackCells) do
    stack.gfxScale = grid.sizes.scale
    stack:moveToPosition(cell:getScreenPosOfStack())
  end
end

-- Creates the time over the middle of the grid, and the win count of the followed stack's team between its telegraph and that.
---@param height number
---@return UiElement
function MultiStackView:createTopBar(height)
  local left = ui.UiElement({layoutRules = {sizing = GROWING, padding = TOP_BAR_PADDING}})
  if self.showsWinCounts then
    left:addChild(self:createWinCountPlate(self.followedTeam, 1, ui.TimePlate.HEIGHT))
  end
  local topBar = ui.UiElement({
    layoutRules = {sizing = {horizontal = Layout.GROW, vertical = Layout.fixed(height)}, padding = {top = TOP_BAR_Y}}
  })
  topBar:addChild(left)
  topBar:addChild(ui.TimePlate({
    match = self.match,
    layoutRules = {sizing = Layout.fixedSize(ui.TimePlate.WIDTH, ui.TimePlate.HEIGHT)}
  }))
  topBar:addChild(ui.UiElement({layoutRules = {sizing = GROWING}}))
  return topBar
end

-- Creates the plate with a team's win count and keeps it to be fitted to the count later
---@param team ClientStack[]
---@param teamNumber integer
---@param height number
---@return WinCountPlate
function MultiStackView:createWinCountPlate(team, teamNumber, height)
  local players = tableUtils.map(team, function(stack) return stack.player end)
  local plate = ui.WinCountPlate({players = players, teamNumber = teamNumber, height = height})
  self.winCountPlates[#self.winCountPlates + 1] = plate
  return plate
end

-- Creates the rows of the grid, with as much free room above each as below it.
---@param grid StackGrid
---@return UiElement
function MultiStackView:createGrid(grid)
  local sizes = grid.sizes
  local element = ui.UiElement({
    layoutRules = {sizing = GROWING, layoutDirection = "topToBottom", childAlignment = Layout.CENTER_HORIZONTALLY}
  })
  local nextIndex = 1
  for i, row in ipairs(grid.rows) do
    local rules = {childGap = sizes.stackGap + sizes.groupGap}
    if i > 1 and row.startsGroup then
      rules.padding = {top = sizes.groupGap}
    end
    local rowElement = ui.UiElement({layoutRules = rules})
    for _, stackCount in ipairs(row.stackCounts) do
      local stacks = {unpack(self.gridStacks, nextIndex, nextIndex + stackCount - 1)}
      rowElement:addChild(self:createStackGroup(stacks, sizes))
      nextIndex = nextIndex + stackCount
    end
    element:addChild(ui.UiElement({layoutRules = {sizing = GROWING}}))
    element:addChild(rowElement)
    element:addChild(ui.UiElement({layoutRules = {sizing = GROWING}}))
  end
  return element
end

-- Creates the cells of the stacks of one team in a row, with room for its win count above them.
---@param stacks ClientStack[]
---@param sizes StackGridSizes
---@return UiElement
function MultiStackView:createStackGroup(stacks, sizes)
  local winCountRoom = ui.UiElement({
    layoutRules = {
      sizing = {horizontal = Layout.GROW, vertical = Layout.fixed(sizes.winCountHeight)},
      childAlignment = Layout.CENTER_HORIZONTALLY
    }
  })
  local cells = ui.UiElement({layoutRules = {childGap = sizes.stackGap}})
  for _, stack in ipairs(stacks) do
    local cell = ui.StackCell({stack = stack, match = self.match, sizes = sizes})
    self.stackCells[stack] = cell
    cells:addChild(cell)
  end

  local group = {team = self.followedTeam, stacks = stacks}
  for i, team in ipairs(self.otherTeams) do
    if tableUtils.indexOf(team, stacks[1]) then
      group.team = team
      if self.showsWinCounts then
        group.winCountPlate = self:createWinCountPlate(team, i + 1, sizes.winCountHeight)
        winCountRoom:addChild(group.winCountPlate)
      end
    end
  end
  self.stackGroups[#self.stackGroups + 1] = group
  local groupElement = ui.UiElement({layoutRules = {layoutDirection = "topToBottom"}})
  groupElement:addChild(winCountRoom)
  groupElement:addChild(cells)
  return groupElement
end

-- Makes each win count as wide as it needs, or as wide as there is room for if that is less, and lays everything out.
function MultiStackView:fitWinCounts()
  for _, plate in ipairs(self.winCountPlates) do
    plate:setLayoutRule("sizing", {horizontal = Layout.grow(0, plate:getFittingWidth()), vertical = Layout.fixed(plate.height)})
  end
  self.rootElement:layOut()
end

-- Shows the win count of each team over the highest of its groups that still has a stack in the grid.
function MultiStackView:showWinCountOfEachTeamOnce()
  local shownTeams = {}
  for _, group in ipairs(self.stackGroups) do
    local hasStack = tableUtils.trueForAny(group.stacks, function(stack) return tableUtils.indexOf(self.gridStacks, stack) ~= nil end)
    local winCountPlate = group.winCountPlate
    if winCountPlate then
      winCountPlate:setVisibility(hasStack and not shownTeams[group.team])
    end
    if hasStack then
      shownTeams[group.team] = true
    end
  end
end

-- Returns if the grid's canvas still has the size and pixel scale to draw with
---@param width number
---@param height number
---@return boolean
function MultiStackView:hasCurrentCanvas(width, height)
  local canvas = self.gridCanvas
  if not canvas or canvas:getDPIScale() ~= GAME:newCanvasSnappedScale() then
    return false
  end
  return canvas:getWidth() == width and canvas:getHeight() == height
end

-- Makes the grid's canvas empty, for every stack to be drawn on it again.
---@param width number
---@param height number
function MultiStackView:createCanvas(width, height)
  if not self:hasCurrentCanvas(width, height) then
    self:deinit()
    self.gridCanvas = love.graphics.newCanvas(width, height, {dpiscale = GAME:newCanvasSnappedScale()})
  end
  self.framesDrawn = 0
end

-- Draws the grid, the followed stack with its HUD, and the attacks on their way between the stacks
function MultiStackView:render()
  self:redrawGrid()
  love.graphics.setBlendMode("alpha", "premultiplied")
  GraphicsUtil.setColor(1, 1, 1, 1)
  love.graphics.draw(self.gridCanvas)
  love.graphics.setBlendMode("alpha", "alphamultiply")

  self.followedStack:render(self.match.engine.ended)
  self:drawFollowedHUD()
  self:drawAttacks()
  self.followedStack:renderEffects()
  self.rootElement:draw()
  self.framesDrawn = self.framesDrawn + 1
end

-- Draws the stacks of the grid whose turn it is on its canvas again, or all of them right after the canvas was emptied.
function MultiStackView:redrawGrid()
  GraphicsUtil.setColor(1, 1, 1, 1)
  love.graphics.push("all")
  love.graphics.origin()
  love.graphics.setScissor()
  love.graphics.setCanvas(self.gridCanvas)
  if self.framesDrawn == 0 then
    love.graphics.clear(0, 0, 0, 0)
  end
  local framesPerTurn = math.ceil(#self.gridStacks / MAX_GRID_STACKS_DRAWN_PER_FRAME)
  for i, stack in ipairs(self.gridStacks) do
    if self.framesDrawn == 0 or (i + self.framesDrawn) % framesPerTurn == 0 then
      self.stackCells[stack]:redraw()
    end
  end
  love.graphics.pop()
end

-- Draws the multibar and the statistics beside the followed stack as in a match of two.
function MultiStackView:drawFollowedHUD()
  local stack = self.followedStack
  if config.show_ingame_infos then
    stack:drawMultibar()
  end
  if stack.analytic and not DebugSettings.showStackDebugInfo() then
    stack:drawAnalyticData()
  end
end

-- Returns if the stack is on screen, as the followed one or in the grid
---@param stack ClientStack
---@return boolean
function MultiStackView:isStackShown(stack)
  return stack == self.followedStack or tableUtils.indexOf(self.gridStacks, stack) ~= nil
end

-- Returns the attacks still on the telegraph by the stack they are aimed at, the oldest first.
---@return table<ClientStack, DrawnAttack[]>
function MultiStackView:getAttacksByReceiver()
  local attacksByReceiver = {}
  local attackTurnsByStack = self.match.engine.garbageRouter.attackTurnsByStack
  for i, sender in ipairs(self.match.stacks) do
    if not sender:game_ended() then
      for _, attack in ipairs(attackTurnsByStack[i]:getLatestDecision().telegraphedAttacks) do
        local receiver = self.match.stacks[attack.targetIndex]
        if receiver and self:isStackShown(receiver) then
          local attacks = attacksByReceiver[receiver] or {}
          attacks[#attacks + 1] = {sender = sender, garbage = sender.engine.outgoingGarbage.history[attack.historyIndex]}
          attacksByReceiver[receiver] = attacks
        end
      end
    end
  end
  for _, attacks in pairs(attacksByReceiver) do
    table.sort(attacks, function(a, b)
      if a.garbage.frameEarned ~= b.garbage.frameEarned then
        return a.garbage.frameEarned < b.garbage.frameEarned
      elseif a.sender ~= b.sender then
        return a.sender.engine.which < b.sender.engine.which
      end
      return a.garbage.width > b.garbage.width
    end)
  end
  return attacksByReceiver
end

-- Draws each stack's telegraph, then the attacks flying to it over all stacks.
function MultiStackView:drawAttacks()
  local attacksByReceiver = self:getAttacksByReceiver()
  if config.renderTelegraph then
    for receiver, attacks in pairs(attacksByReceiver) do
      for i = 1, math.min(#attacks, TELEGRAPH_PLACES) do
        Telegraph:renderStageGarbageIcon(attacks[i].sender, receiver, attacks[i].garbage, i - 1)
      end
      if #attacks > TELEGRAPH_PLACES then
        local scale = receiver.gfxScale
        local y = (receiver.frameOriginY - Telegraph.HEIGHT_ABOVE_STACK / 2) * scale
        local x = Telegraph:telegraphRenderXPosition(receiver, TELEGRAPH_PLACES - 1) + 6
        GraphicsUtil.printCentered("+" .. #attacks - TELEGRAPH_PLACES, x * scale, y, math.floor(11 * scale))
      end
    end
  end
  if config.renderAttacks then
    for receiver, attacks in pairs(attacksByReceiver) do
      for i, attack in ipairs(attacks) do
        Telegraph:renderAttacksOfGarbage(attack.sender, receiver, attack.garbage, math.min(i, TELEGRAPH_PLACES) - 1)
      end
    end
  end
end

return MultiStackView
