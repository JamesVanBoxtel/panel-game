local class = require("common.lib.class")
local AttackTurns = require("common.engine.AttackTurns")

---@class GarbageLanding a piece of garbage on its way to a stack, or that already landed on it
---@field frame integer the stopWatch of the recipient it lands on
---@field source integer
---@field target integer
---@field historyIndex integer where it is in the source's GarbageQueue.history
---@field garbage Garbage
---@field isTakenBack boolean? its source is being run again and may not send it this time

---@class GarbageRouter
---@field match Match
---@field attackTurns AttackTurns[] by stack index
---@field landings GarbageLanding[][] by the index of the stack they land on, in the order they land
---@field takenBack GarbageLanding[]
---@field outFrames number[] by stack index, the first frame the stack no longer plays, math.huge while it isn't out
---@field sortedOutFrames integer[]
---@field changedFrames number[] by stack index, the first frame different garbage lands on the stack than when it ran
---@overload fun(match: Match): GarbageRouter
-- Hands out the garbage of a match with teams, by AttackTurns, and rolls back the stacks it landed on wrongly
-- because inputs arrived late. docs/AttackTurns.md explains why every client ends up with the same match.
local GarbageRouter = class(
---@param self GarbageRouter
---@param match Match
function(self, match)
  self.match = match
  self.attackTurns = {}
  self.landings = {}
  self.takenBack = {}
  self.outFrames = {}
  self.sortedOutFrames = {}
  self.changedFrames = {}
  for i, stack in ipairs(match.stacks) do
    assert(stack.TYPE == "Stack", "only stacks with panels can take turns attacking")
    self.attackTurns[i] = AttackTurns(self, i, self:getOpponentsInTurn(i))
    self.landings[i] = {}
    self.outFrames[i] = math.huge
    self.changedFrames[i] = math.huge
  end
end)

-- Returns the stacks a stack sends garbage to by index, beginning with those after it.
---@param stackIndex integer
---@return integer[]
function GarbageRouter:getOpponentsInTurn(stackIndex)
  local opponents = {}
  for _, target in ipairs(self.match.garbageTargets[stackIndex]) do
    opponents[#opponents + 1] = target.which
  end
  local stackCount = #self.match.stacks
  table.sort(opponents, function(a, b)
    return (a - stackIndex) % stackCount < (b - stackIndex) % stackCount
  end)
  return opponents
end

---@param stackIndex integer
---@param frame integer
---@return boolean
function GarbageRouter:isOut(stackIndex, frame)
  return self.outFrames[stackIndex] <= frame
end

-- Returns the first frame after frame, and no later than lastFrame, that a stack was out from.
---@param frame integer
---@param lastFrame integer
---@return integer?
function GarbageRouter:getNextOutFrame(frame, lastFrame)
  local nextOutFrame
  for i = #self.sortedOutFrames, 1, -1 do
    local outFrame = self.sortedOutFrames[i]
    if outFrame <= frame then
      break
    end
    if outFrame <= lastFrame then
      nextOutFrame = outFrame
    end
  end
  return nextOutFrame
end

-- Returns the garbage that lands on stack on the frame it runs next.
---@param stack BaseStack
---@return Garbage[]? # nil if none lands
function GarbageRouter:getGarbageFor(stack)
  local landings = self.landings[stack.which]
  local i = #landings
  while i > 0 and landings[i].frame >= stack.stopWatch do
    i = i - 1
  end

  local garbage
  i = i + 1
  while landings[i] and landings[i].frame == stack.stopWatch do
    garbage = garbage or {}
    garbage[#garbage + 1] = landings[i].garbage
    i = i + 1
  end
  return garbage
end

-- Takes note of what stack sent on the frame it just ran.
---@param stack BaseStack
function GarbageRouter:readAttacksOf(stack)
  self.attackTurns[stack.which]:readEvents(stack.outgoingGarbage)
end

-- Forgets what stack sent from the frame it was rolled back to on.
---@param stack BaseStack
function GarbageRouter:forgetAttacksAfterRollback(stack)
  self.attackTurns[stack.which]:forgetEventsFrom(stack.stopWatch, #stack.outgoingGarbage.history)
end

-- Aims the attacks read since the last call and rolls back the stacks that ran with other garbage than they should have.
function GarbageRouter:route()
  local changedFrame = self:updateOutFrames()
  for i, stack in ipairs(self.match.stacks) do
    local attackTurns = self.attackTurns[i]
    if changedFrame then
      attackTurns:undoDecisionsFrom(changedFrame)
    end
    attackTurns:decideUntil(stack.stopWatch - 1)
  end
  self:removeLandingsNotRepeated()

  for i, stack in ipairs(self.match.stacks) do
    local frame = self.changedFrames[i]
    self.changedFrames[i] = math.huge
    if frame < stack.stopWatch then
      assert(self.match:rollbackToStopWatch(stack, frame), "stack " .. i .. " can't roll back from frame " .. stack.stopWatch .. " to " .. frame)
    end
  end
end

-- Returns the first frame a stack went out on, or turned out not to have, since the last call.
-- A stack that was rolled back still counts as out until it ran past the frame without going out.
---@return integer?
function GarbageRouter:updateOutFrames()
  local changedFrame
  for i, stack in ipairs(self.match.stacks) do
    local outFrame = self.outFrames[i]
    if stack:game_ended() then
      outFrame = stack.stopWatch
    elseif stack.stopWatch >= outFrame then
      outFrame = math.huge
    end
    if outFrame ~= self.outFrames[i] then
      changedFrame = math.min(changedFrame or math.huge, outFrame, self.outFrames[i])
      self.outFrames[i] = outFrame
    end
  end

  if changedFrame then
    self.sortedOutFrames = {}
    for _, outFrame in ipairs(self.outFrames) do
      if outFrame < math.huge then
        self.sortedOutFrames[#self.sortedOutFrames + 1] = outFrame
      end
    end
    table.sort(self.sortedOutFrames)
  end
  return changedFrame
end

---@param a GarbageLanding
---@param b GarbageLanding
local function isLandingBefore(a, b)
  if a.frame ~= b.frame then
    return a.frame < b.frame
  elseif a.source ~= b.source then
    return a.source < b.source
  end
  return a.historyIndex < b.historyIndex
end

---@param a Garbage
---@param b Garbage
---@return boolean
local function isSameGarbage(a, b)
  return a.width == b.width and a.height == b.height and a.isChain == b.isChain and a.isMetal == b.isMetal
    and a.frameEarned == b.frameEarned
end

-- Returns whether landing is takenBackLanding sent once more.
---@param takenBackLanding GarbageLanding
---@param landing GarbageLanding
---@return boolean
local function isRepeatOf(takenBackLanding, landing)
  if not takenBackLanding.isTakenBack or isLandingBefore(landing, takenBackLanding) then
    return false
  end
  return isSameGarbage(takenBackLanding.garbage, landing.garbage)
end

-- Makes the garbage of an attack that left the telegraph land on target.
---@param source integer
---@param target integer
---@param event AttackEvent
---@return GarbageLanding
function GarbageRouter:land(source, target, event)
  event.garbage.senderIndex = source
  local landing = {
    frame = event.frame + GARBAGE_DELAY_LAND_TIME,
    source = source,
    target = target,
    historyIndex = event.historyIndex,
    garbage = event.garbage
  }

  local landings = self.landings[target]
  local position = #landings + 1
  while position > 1 and not isLandingBefore(landings[position - 1], landing) do
    position = position - 1
    local other = landings[position]
    if isRepeatOf(other, landing) then
      other.isTakenBack = nil
      other.garbage = landing.garbage
      return other
    end
  end
  table.insert(landings, position, landing)
  self:recordChange(target, landing.frame)
  return landing
end

---@param stackIndex integer
---@param frame integer
function GarbageRouter:recordChange(stackIndex, frame)
  self.changedFrames[stackIndex] = math.min(self.changedFrames[stackIndex], frame)
end

-- Marks landing as one its source has to repeat. It stays until the source ran past the frame it sent it on.
---@param landing GarbageLanding
function GarbageRouter:takeBack(landing)
  landing.isTakenBack = true
  self.takenBack[#self.takenBack + 1] = landing
end

function GarbageRouter:removeLandingsNotRepeated()
  if #self.takenBack == 0 then
    return
  end
  local stillOpen = {}
  for _, landing in ipairs(self.takenBack) do
    if landing.isTakenBack then
      local source = self.match.stacks[landing.source]
      local sentAt = landing.frame - GARBAGE_DELAY_LAND_TIME
      if source.stopWatch > sentAt or source:game_ended() then
        landing.isTakenBack = nil
        self:removeLanding(landing)
      else
        stillOpen[#stillOpen + 1] = landing
      end
    end
  end
  self.takenBack = stillOpen
end

---@param landing GarbageLanding
function GarbageRouter:removeLanding(landing)
  local landings = self.landings[landing.target]
  for i = #landings, 1, -1 do
    if landings[i] == landing then
      table.remove(landings, i)
      self:recordChange(landing.target, landing.frame)
      return
    end
  end
  error("the landing isn't there")
end

return GarbageRouter
