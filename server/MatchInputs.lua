local class = require("common.lib.class")
local consts = require("common.engine.consts")
local InputBundle = require("common.network.InputBundle")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local TouchDataEncoding = require("common.data.TouchDataEncoding")

local FRAMES_PER_SECOND = 60
local STACK_WIDTH = 6
local STACK_HEIGHT = 12

---@return table<InputMethod, table<string, boolean>>
local function createValidInputs()
  local controller = {[KeyDataEncoding.giveUp] = true}
  for _, input in ipairs(KeyDataEncoding.base64encode) do
    controller[input] = true
  end

  local touch = {[KeyDataEncoding.giveUp] = true}
  for _, raise in ipairs({true, false}) do
    touch[TouchDataEncoding.touchDataToLatinString(raise, 0, 0, STACK_WIDTH)] = true
    for row = 1, STACK_HEIGHT do
      for column = 1, STACK_WIDTH do
        touch[TouchDataEncoding.touchDataToLatinString(raise, row, column, STACK_WIDTH)] = true
      end
    end
  end

  return {controller = controller, touch = touch}
end

local VALID_INPUTS = createValidInputs()

-- The inputs of every player of a running match, which the server passes on in bundles, none sooner than its frame.
-- A player's inputs end with giving up: their own, or one the server adds once they left or are too far behind or ahead.
---@class MatchInputs
---@field package inputMethods InputMethod[]
---@field package received string[][] by player number, one per frame
---@field package inputs string[][] by player number, those of received that went out in bundles
---@field package isOpen boolean[] by player number, false once the player gave up
---@field package framesLateCounts table<integer, integer>[] by player number, how often their inputs were that many frames late
---@field package dueFrame integer the frame the match's clock was on when a bundle was last due, 0 before the first one
---@overload fun(inputMethods: InputMethod[]): MatchInputs
local MatchInputs = class(
---@param self MatchInputs
---@param inputMethods InputMethod[]
function(self, inputMethods)
  self.inputMethods = inputMethods
  self.received = {}
  self.inputs = {}
  self.isOpen = {}
  self.framesLateCounts = {}
  for i = 1, #inputMethods do
    self.received[i] = {}
    self.inputs[i] = {}
    self.isOpen[i] = true
    self.framesLateCounts[i] = {}
  end
  self.dueFrame = 0
end)

---@param playerNumber integer
---@param input string the input of the player's next frame
---@return boolean isValid false if the input isn't one of the player's input method, which gives up
function MatchInputs:receive(playerNumber, input)
  local isValid = VALID_INPUTS[self.inputMethods[playerNumber]][input] == true
  if input == KeyDataEncoding.giveUp or not isValid then
    self:giveUp(playerNumber)
  elseif self.isOpen[playerNumber] then
    self:append(playerNumber, input)
  end
  return isValid
end

---@param playerNumber integer
---@param input string
function MatchInputs:append(playerNumber, input)
  local received = self.received[playerNumber]
  received[#received + 1] = input
end

-- Gives up as the player's next input, unless they already gave up
---@param playerNumber integer
function MatchInputs:giveUp(playerNumber)
  if self.isOpen[playerNumber] then
    self:append(playerNumber, KeyDataEncoding.giveUp)
    self.isOpen[playerNumber] = false
  end
end

-- Returns the bundle with everyone's inputs that became due since the last one, nil if there are none or no new frame is due.
-- Players who are too far behind or ahead give up first.
---@param secondsSinceStart number
---@return string? body
function MatchInputs:takeDueBundle(secondsSinceStart)
  local dueFrame = math.floor(secondsSinceStart * FRAMES_PER_SECOND) + 1
  if dueFrame <= self.dueFrame then
    return nil
  end

  self.dueFrame = dueFrame
  self:recordFramesLate()
  self:giveUpForPlayersOutOfStep()
  return self:takeBundle()
end

-- Returns the bundle with everyone's inputs since the last one up to the frame that is due, nil if there are none.
-- The first frame is due before the match begins, so who gives up while it loads is out at once.
---@return string? body
function MatchInputs:takeBundle()
  local lastFrame = math.max(1, self.dueFrame)
  local newInputs = {}
  local hasNewInputs = false
  for i, received in ipairs(self.received) do
    local inputs = self.inputs[i]
    local firstNew = #inputs + 1
    for frame = firstNew, math.min(#received, lastFrame) do
      inputs[frame] = received[frame]
    end
    newInputs[i] = table.concat(inputs, "", firstNew)
    hasNewInputs = hasNewInputs or newInputs[i] ~= ""
  end
  if hasNewInputs then
    return InputBundle.encode(newInputs)
  end
end

function MatchInputs:recordFramesLate()
  for i, received in ipairs(self.received) do
    if self.isOpen[i] then
      local framesLate = math.max(0, self.dueFrame - #received)
      local counts = self.framesLateCounts[i]
      counts[framesLate] = (counts[framesLate] or 0) + 1
    end
  end
end

-- Who is more than MAX_LAG frames behind the match's clock or ahead of it gives up right after their last input that went out
-- or can go out now
function MatchInputs:giveUpForPlayersOutOfStep()
  for i, received in ipairs(self.received) do
    if self.isOpen[i] and math.abs(self.dueFrame - #received) > consts.MAX_LAG then
      for frame = #received, self.dueFrame + 1, -1 do
        received[frame] = nil
      end
      self:giveUp(i)
    end
  end
end

---@return string[][] inputs by player number, one per frame, only those that went out in bundles
function MatchInputs:getInputs()
  return self.inputs
end

---@param playerNumber integer
---@return boolean # false once the player gave up
function MatchInputs:isPlayerIn(playerNumber)
  return self.isOpen[playerNumber]
end

---@return integer # how many players haven't given up
function MatchInputs:getOpenCount()
  local count = 0
  for _, isOpen in ipairs(self.isOpen) do
    if isOpen then
      count = count + 1
    end
  end
  return count
end

-- Returns how many frames the player's newest input was behind the match's clock while they were in
---@param playerNumber integer
---@return integer median
---@return integer most
function MatchInputs:getFramesLateOf(playerNumber)
  local counts = self.framesLateCounts[playerNumber]
  local total = 0
  local most = 0
  for framesLate, count in pairs(counts) do
    total = total + count
    most = math.max(most, framesLate)
  end

  local median = 0
  local countSoFar = counts[0] or 0
  while countSoFar * 2 < total do
    median = median + 1
    countSoFar = countSoFar + (counts[median] or 0)
  end
  return median, most
end

return MatchInputs
