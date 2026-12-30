local class = require("common.lib.class")
local tableUtils = require("common.lib.tableUtils")
local Layout = require("client.src.ui.Layout")
local MatchParticipant = require("client.src.MatchParticipant")
local ui = require("client.src.ui")

local ROOM_BETWEEN_TELEGRAPHS = 200
local PLATE_GAP = 4

---@class MatchHUDOptions : UiElementOptions
---@field match ClientMatch
---@field showsTime boolean

-- What is over a match of up to two stacks: each player's name and health, the time where the theme places it, and between two
-- human players how often each won. It is the root of its own tree and lays itself out.
---@class MatchHUD : UiElement
---@field match ClientMatch
---@field showsTime boolean
---@field winCountPlates WinCountPlate[]
---@overload fun(options: MatchHUDOptions): MatchHUD
local MatchHUD = class(
---@param self MatchHUD
---@param options MatchHUDOptions
function(self, options)
  self.match = options.match
  self.showsTime = options.showsTime
  self.winCountPlates = {}
  self:setFixedSize(GAME:getCanvasSize())
  -- a theme or a small debug canvas can leave parts past the canvas, where they are cut off
  self:setLayoutRule("clip", {horizontal = true, vertical = true})

  for _, stack in ipairs(self.match.stacks) do
    if stack.player then
      self:addChild(ui.NameAndHealthPlate({stack = stack}))
    end
  end
  if self.showsTime then
    self:addChild(self:createTimeRow())
  end
  self:fitWinCounts()
  for _, player in ipairs(self.match.players) do
    player:connectSignal("winsChanged", self, self.fitWinCounts)
  end
end, ui.UiElement)

MatchHUD.TYPE = "MatchHUD"

-- Returns the time, with the win count of each of two human players on the side of it that their stack is on.
---@return UiElement
function MatchHUD:createTimeRow()
  local match = self.match
  local theme = themes[config.theme]
  local centerX = match:matchelementOriginX() + theme.time_Pos[1]
  local centerY = match:matchelementOriginY() + theme.time_Pos[2] + theme.fontMaps.time.charHeight * theme.time_Scale / 2
  local width = ui.TimePlate.WIDTH
  local growing = {horizontal = Layout.GROW, vertical = Layout.GROW}
  ---@type UiElement[]
  local children = {ui.TimePlate({match = match, layoutRules = {sizing = growing}})}
  if #match.players == 2 and tableUtils.trueForAll(match.players, MatchParticipant.isHuman) then
    width = ROOM_BETWEEN_TELEGRAPHS
    for i, player in ipairs(match.players) do
      local stack = match.stacks[i]
      local plate = ui.WinCountPlate({players = {player}, teamNumber = stack.renderIndex, height = ui.TimePlate.HEIGHT})
      self.winCountPlates[i] = plate
      if stack.mirror_x == 1 then
        table.insert(children, 1, plate)
      else
        children[#children + 1] = plate
      end
    end
  end

  local row = ui.UiElement({
    layoutRules = {
      sizing = Layout.fixedSize(width, ui.TimePlate.HEIGHT),
      childGap = PLATE_GAP,
      floating = Layout.floatAt("leftTop", centerX - width / 2, centerY - ui.TimePlate.HEIGHT / 2)
    }
  })
  for _, child in ipairs(children) do
    row:addChild(child)
  end
  return row
end

-- Makes both win counts as wide as the wider one needs, which keeps the time in the middle.
function MatchHUD:fitWinCounts()
  local width = 0
  for _, plate in ipairs(self.winCountPlates) do
    width = math.max(width, plate:getFittingWidth())
  end
  for _, plate in ipairs(self.winCountPlates) do
    plate:setFixedSize(width, plate.height)
  end
  self:layOut()
end

-- Draws the theme's label of the time.
function MatchHUD:drawSelf()
  if self.showsTime then
    local theme = themes[config.theme]
    self.match:drawMatchLabel(theme.images.IMG_time, theme.timeLabel_Pos, theme.timeLabel_Scale)
  end
end

return MatchHUD
