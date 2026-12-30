local GameBaseScene = require("client.src.scenes.GameBaseScene")
local class = require("common.lib.class")
local consts = require("common.engine.consts")
local GraphicsUtil = require("client.src.graphics.graphics_util")
local Multibar = require("client.src.graphics.Multibar")
local StackLayout = require("client.src.graphics.StackLayout")
local ui = require("client.src.ui")
local system = require("client.src.system")
local DebugSettings = require("client.src.debug.DebugSettings")
local Layout = require("client.src.ui.Layout")

local TOUCHED_STACK_SCALE_AT_720_WIDE = 5
local ROOM_FOR_OPPONENT_AT_720_WIDE = 20
local BOTTOM_MARGIN = 2
local MAX_RAISE_BUTTON_WIDTH = 70

local PortraitGameScene = class(function(self, sceneParams)
  self.hintCorner = "leftTop"
end,
GameBaseScene)

PortraitGameScene.name = "PortraitGameScene"

function PortraitGameScene:customLoad()
  local communityMessage = ui.Label.createBody({
    text = "join_community",
    replacements = {"\ndiscord." .. consts.SERVER_LOCATION},
    translate = true,
    layoutRules = {floating = Layout.floatAt("centerTop", 0, 10)},
  })
  self.uiRoot.communityMessage = communityMessage
  self.uiRoot:addChild(self.uiRoot.communityMessage)

  local timerScale = themes[config.theme].time_Scale
  self.uiRoot.timer = ui.PixelFontLabel({
    text = self.match:getTimeText(),
    fontMap = themes[config.theme].fontMaps.time,
    layoutRules = {floating = Layout.floatAt("centerTop", 0, 46)},
    xScale = timerScale,
    yScale = timerScale,
  })
  self.uiRoot:addChild(self.uiRoot.timer)

  self:flipToPortrait()
  self.match:connectSignal("pauseChanged", self, PortraitGameScene.onPauseChanged)
end

-- Hides the name and health with the match, which isn't drawn while paused.
---@param match ClientMatch
function PortraitGameScene:onPauseChanged(match)
  local nameAndHealthPlate = self.uiRoot.nameAndHealthPlate
  if nameAndHealthPlate then
    nameAndHealthPlate:setVisibility(not match.isPaused)
  end
end

-- Leaves it out: this scene has its own in its ui root
function PortraitGameScene:createMatchHUD()
end

-- when using the stack function, the multibar ends up somewhere
-- so just force absolute multibar with a somewhat fixed draw
---@param stack PlayerStack
function PortraitGameScene:drawMultibar(stack)
  local theme = themes[config.theme]
  local frameScale = theme.healthbar_frame_Scale * (stack.gfxScale / 3)
  local originX = stack.frameOriginX + stack.panelOriginXOffset
  local frameX = math.floor((originX + theme.healthbar_frame_Pos[1] / 3) * stack.gfxScale)
  GraphicsUtil.draw(stack.assets.multibar.frameAbsolute, frameX, stack.frameOriginY * stack.gfxScale, 0, frameScale, frameScale)

  local engine = stack.engine
  local barX = (originX + theme.multibar_Pos[1] / 3) * stack.gfxScale
  local barY = (stack.panelOriginY + theme.multibar_Pos[2] / 3) * stack.gfxScale
  local scale = theme.multibar_Scale
  local leftoverSeconds = Multibar.drawForStack(stack, barX, barY, scale * stack.gfxScale / 3, scale, 1,
    engine.stop_time, engine.shake_time, engine.pre_stop_time)
  if leftoverSeconds > 0 then
    local text = string.format("%." .. theme.multibar_LeftoverTime_Decimals .. "f", leftoverSeconds)
    local right = math.floor((originX + theme.multibar_LeftoverTime_Pos[1] / 3) * stack.gfxScale)
    local limit = right - GraphicsUtil.getGlobalFont():getWidth(text) / 2
    GraphicsUtil.printf(text, 0, stack.panelOriginY * stack.gfxScale, limit, "right", nil, nil, 20 - GraphicsUtil.fontSize)
  end
end

function PortraitGameScene:draw()
  self:drawStageBackground()
  if not self.match.isPaused or self.match.renderDuringPause then
    for _, stack in ipairs(self.match.stacks) do
      if stack.player then
        -- don't render stacks that only have an attack engine
        stack:render()
        if stack.engine.is_local and stack.player.human and stack.inputMethod == "touch" then
          self:drawMultibar(stack)
        end
      end
    end

    self.match:renderAttacksAndEffects()
  end

  if self.match.ended then
    local winners = self.match:getWinners()
    local pos = themes[config.theme].gameover_text_Pos
    local message
    if #winners == 1 then
      message = loc("ss_p_wins", winners[1].name)
    else
      message = loc("ss_draw")
    end
    GraphicsUtil.printf(message, 0, pos[2], (GAME:getCanvasSize()), "center")
  end

  self.uiRoot:draw()
end

-- Gives the match an upright canvas and lays it out on it. A canvas that follows the window keeps its size, as the phone is
-- turned by the player instead.
function PortraitGameScene:flipToPortrait()
  if not DebugSettings.doesCanvasMatchWindow() then
    GAME:setCanvasSize(consts.CANVAS_HEIGHT, consts.CANVAS_WIDTH)

    local width, height, _ = love.window.getMode()
    if system.isMobileOS() or DebugSettings.simulateMobileOS() then
      love.window.updateMode(height, width, {})
      love.window.setFullscreen(true)
    end
  end

  for _, player in ipairs(self.match.players) do
    if player:isLocalTouchPlayer() then
      local stack = self.match:getStackOfPlayer(player)
      self.uiRoot.nameAndHealthPlate = ui.NameAndHealthPlate({stack = stack})
      self.uiRoot:addChild(self.uiRoot.nameAndHealthPlate)
      self:addRaiseButton(stack)
    end
  end
  self:layOutStacks()
end

---@param stack PlayerStack
function PortraitGameScene:addRaiseButton(stack)
  local raiseButton = ui.TextButton({
    label = ui.Label.createBody({text = "raise", fontSize = 20}),
    -- the stack raises while the button is touched, so a tap is nothing more
    onClick = function() end,
    layoutRules = {floating = Layout.floatAt("rightBottom")}
  })
  raiseButton.onTouch = function(button, x, y)
    stack.touchInputDetector.touchingRaise = true
  end
  raiseButton.onDrag = function(button, x, y)
    stack.touchInputDetector.touchingRaise = button:inBounds(x, y)
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  raiseButton.onRelease = function(button, x, y, timeHeld)
    stack.touchInputDetector.touchingRaise = false
  end
  self.uiRoot.raiseButton = raiseButton
  self.uiRoot:addChild(raiseButton)
end

-- Fits the touched stack to the canvas's width, at the bottom above its name and health, with the raise button right of it and
-- other stacks small at the top right
function PortraitGameScene:layOutStacks()
  local canvasWidth, canvasHeight = GAME:getCanvasSize()
  self.laidOutWidth, self.laidOutHeight = canvasWidth, canvasHeight
  local canvasScale = math.min(canvasWidth / consts.CANVAS_HEIGHT, canvasHeight / consts.CANVAS_WIDTH)

  for _, player in ipairs(self.match.players) do
    local stack = self.match:getStackOfPlayer(player)
    if player:isLocalTouchPlayer() then
      stack.gfxScale = TOUCHED_STACK_SCALE_AT_720_WIDE * canvasScale
      local frameX = (canvasWidth - stack:canvasWidth()) / 2 - ROOM_FOR_OPPONENT_AT_720_WIDE * canvasScale
      local heightWithHealth = (StackLayout.HEALTH_Y + StackLayout.HEALTH_AREA_HEIGHT) * stack.gfxScale
      stack:moveToPosition(frameX, canvasHeight - BOTTOM_MARGIN - heightWithHealth)
      self.uiRoot.nameAndHealthPlate:placeBelowStack()
      local raiseButtonWidth = math.min(canvasWidth - frameX - stack:canvasWidth(), MAX_RAISE_BUTTON_WIDTH)
      self.uiRoot.raiseButton:setLayoutRule("sizing", Layout.fixedSize(raiseButtonWidth, stack:canvasHeight() / 2))
    else
      stack.gfxScale = 1
      stack.canvas = true
      stack:moveToPosition(canvasWidth - stack:canvasWidth() - 12, 10)
    end
  end
end

function PortraitGameScene:update(dt)
  local canvasWidth, canvasHeight = GAME:getCanvasSize()
  if canvasWidth ~= self.laidOutWidth or canvasHeight ~= self.laidOutHeight then
    self:layOutStacks()
  end
  GameBaseScene.update(self, dt)
end

function PortraitGameScene:returnToLandscape()
  if not DebugSettings.doesCanvasMatchWindow() then
    GAME:setCanvasSize(consts.CANVAS_WIDTH, consts.CANVAS_HEIGHT)
    local width, height, _ = love.window.getMode()
    if system.isMobileOS() or DebugSettings.simulateMobileOS() then
      love.window.updateMode(height, width, {})
      love.window.setFullscreen(false)
    end
  end
  for _, player in ipairs(self.match.players) do
    if player:isLocalTouchPlayer() then
      self.match:getStackOfPlayer(player).gfxScale = StackLayout.USUAL_SCALE
    end
  end
end

function PortraitGameScene:customRun()
  self.uiRoot.timer:setText(self.match:getTimeText())
end

function PortraitGameScene:startNextScene()
  self:returnToLandscape()
  GAME.navigationStack:pop()
end

return PortraitGameScene