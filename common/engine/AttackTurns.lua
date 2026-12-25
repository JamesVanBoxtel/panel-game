local class = require("common.lib.class")

---@alias AttackKind "chain" | "combo" | "metal"

---@class AttackEvent an attack starting, or leaving the telegraph
---@field frame integer
---@field historyIndex integer where the garbage is in the sender's GarbageQueue.history
---@field garbage Garbage
---@field isSent boolean

---@class TelegraphedAttack
---@field historyIndex integer
---@field kind AttackKind
---@field startedAt integer the frame its garbage was earned on, a chain's first link
---@field target integer? the index of the stack it is aimed at, nil if nobody is left

---@class AttackDecision whom a stack's attacks are aimed at after one event; never changed once made
---@field frame integer
---@field eventCount integer how many of the events were decided
---@field lastPicks table<AttackKind, {startedAt: integer, target: integer}> where the turns of each kind are
---@field telegraphed TelegraphedAttack[] oldest first
---@field landing GarbageLanding?

---@class AttackTurns
---@field stackIndex integer
---@field opponents integer[] stack indexes in the order they take turns
---@field router GarbageRouter
---@field events AttackEvent[]
---@field decisions AttackDecision[]
---@field decidedFrame integer the last frame everything is decided for
---@field readCount integer how much of the sender's GarbageQueue.history was read
---@overload fun(router: GarbageRouter, stackIndex: integer, opponents: integer[]): AttackTurns
-- Aims the attacks of one stack at its opponents in turn. Decisions can be undone from any frame and made again.
-- docs/AttackTurns.md has the rules.
local AttackTurns = class(
---@param self AttackTurns
function(self, router, stackIndex, opponents)
  self.router = router
  self.stackIndex = stackIndex
  self.opponents = opponents
  self.events = {}
  self.decisions = {{frame = -1, eventCount = 0, lastPicks = {}, telegraphed = {}}}
  self.decidedFrame = -1
  self.readCount = 0
end)

---@param garbage Garbage
---@return AttackKind
local function getKind(garbage)
  if garbage.isChain then
    return "chain"
  elseif garbage.isMetal then
    return "metal"
  end
  return "combo"
end

---@param a AttackEvent
---@param b AttackEvent
local function isEventBefore(a, b)
  if a.frame ~= b.frame then
    return a.frame < b.frame
  elseif a.isSent ~= b.isSent then
    return b.isSent
  end
  return a.historyIndex < b.historyIndex
end

-- Of one frame, attacks that start come first, then knockouts, then attacks that leave the telegraph.
---@param outFrame integer
---@param event AttackEvent?
---@return boolean
local function isKnockoutBefore(outFrame, event)
  if not event or outFrame < event.frame then
    return true
  end
  return outFrame == event.frame and event.isSent
end

---@param garbageQueue GarbageQueue
---@param garbage Garbage
---@return integer
local function findHistoryIndex(garbageQueue, garbage)
  for i = #garbageQueue.history, 1, -1 do
    if garbageQueue.history[i] == garbage then
      return i
    end
  end
  error("the garbage was never in the queue")
end

-- Takes note of the attacks that started and those that left the telegraph since the last call.
---@param garbageQueue GarbageQueue the sender's outgoing garbage
function AttackTurns:readEvents(garbageQueue)
  local dueTime = garbageQueue:getOldestFinishedTransitTime()
  if #garbageQueue.history == self.readCount and not dueTime then
    return
  end

  local newEvents = {}
  for i = self.readCount + 1, #garbageQueue.history do
    local garbage = garbageQueue.history[i]
    local startedAt = garbage.frameEarned
    local linkTimes = garbage.linkTimes
    if linkTimes then
      startedAt = linkTimes[1]
    end
    newEvents[#newEvents + 1] = {frame = startedAt, historyIndex = i, garbage = garbage, isSent = false}
  end
  self.readCount = #garbageQueue.history

  while dueTime do
    for _, garbage in ipairs(garbageQueue:popFinishedTransitsAt(dueTime)) do
      newEvents[#newEvents + 1] = {
        frame = dueTime - GARBAGE_DELAY_LAND_TIME,
        historyIndex = findHistoryIndex(garbageQueue, garbage),
        garbage = garbage,
        isSent = true
      }
    end
    dueTime = garbageQueue:getOldestFinishedTransitTime()
  end

  table.sort(newEvents, isEventBefore)
  for _, event in ipairs(newEvents) do
    self.events[#self.events + 1] = event
  end
end

---@return AttackDecision
function AttackTurns:getLatestDecision()
  return self.decisions[#self.decisions]
end

-- Forgets what the sender did from frame on, for when its stack was rolled back to it.
---@param frame integer
---@param historyLength integer how long the sender's GarbageQueue.history is after the rollback
function AttackTurns:forgetEventsFrom(frame, historyLength)
  self:undoDecisionsFrom(frame)
  for i = #self.events, 1, -1 do
    if self.events[i].frame < frame then
      break
    end
    self.events[i] = nil
  end
  self.readCount = math.min(self.readCount, historyLength)
end

---@param frame integer
function AttackTurns:undoDecisionsFrom(frame)
  for i = #self.decisions, 1, -1 do
    local decision = self.decisions[i]
    if decision.frame < frame then
      break
    end
    if decision.landing then
      self.router:takeBack(decision.landing)
    end
    self.decisions[i] = nil
  end
  self.decidedFrame = math.min(self.decidedFrame, frame - 1)
end

-- Decides everything that happened up to lastFrame, in the order it happened.
---@param lastFrame integer
function AttackTurns:decideUntil(lastFrame)
  local event = self.events[self:getLatestDecision().eventCount + 1]
  local outFrame = self.router:getNextOutFrame(self.decidedFrame, lastFrame)
  while event or outFrame do
    if outFrame and isKnockoutBefore(outFrame, event) then
      self:moveAttacksOn(outFrame)
      outFrame = self.router:getNextOutFrame(outFrame, lastFrame)
    else
      if event.isSent then
        self:send(event)
      else
        self:start(event)
      end
      event = self.events[self:getLatestDecision().eventCount + 1]
    end
  end
  self.decidedFrame = math.max(self.decidedFrame, lastFrame)
end

-- Adds a decision that starts out like the latest one.
---@param frame integer
---@return AttackDecision
function AttackTurns:addDecision(frame)
  local latest = self:getLatestDecision()
  local decision = {
    frame = frame,
    eventCount = latest.eventCount,
    lastPicks = shallowcpy(latest.lastPicks),
    telegraphed = shallowcpy(latest.telegraphed)
  }
  self.decisions[#self.decisions + 1] = decision
  return decision
end

---@param event AttackEvent
function AttackTurns:start(event)
  local decision = self:addDecision(event.frame)
  decision.eventCount = decision.eventCount + 1
  local kind = getKind(event.garbage)
  decision.telegraphed[#decision.telegraphed + 1] = {
    historyIndex = event.historyIndex,
    kind = kind,
    startedAt = event.frame,
    target = self:pickTarget(decision, kind, event.frame)
  }
end

---@param event AttackEvent
function AttackTurns:send(event)
  local decision = self:addDecision(event.frame)
  decision.eventCount = decision.eventCount + 1
  for i, attack in ipairs(decision.telegraphed) do
    if attack.historyIndex == event.historyIndex then
      table.remove(decision.telegraphed, i)
      if attack.target then
        decision.landing = self.router:land(self.stackIndex, attack.target, event)
      end
      return
    end
  end
  error("garbage left the telegraph without starting an attack")
end

-- Aims the attacks at stacks that are out by frame at the next opponents.
---@param frame integer
function AttackTurns:moveAttacksOn(frame)
  if self.router:isOut(self.stackIndex, frame) then
    return
  end
  local decision
  for i, attack in ipairs(self:getLatestDecision().telegraphed) do
    if attack.target and self.router:isOut(attack.target, frame) then
      decision = decision or self:addDecision(frame)
      decision.telegraphed[i] = {
        historyIndex = attack.historyIndex,
        kind = attack.kind,
        startedAt = attack.startedAt,
        target = self:pickTarget(decision, attack.kind, attack.startedAt)
      }
    end
  end
end

-- Returns the next opponent in turn for an attack of kind, or the one its other pieces go to.
---@param decision AttackDecision takes note of the pick
---@param kind AttackKind
---@param startedAt integer
---@return integer?
function AttackTurns:pickTarget(decision, kind, startedAt)
  local lastPick = decision.lastPicks[kind]
  local isPieceOfLastPick = lastPick and lastPick.startedAt == startedAt
  if isPieceOfLastPick and not self.router:isOut(lastPick.target, decision.frame) then
    return lastPick.target
  end

  local lastTurn = 0
  if lastPick then
    lastTurn = self:getTurnOf(lastPick.target)
  end
  for i = 1, #self.opponents do
    local target = self.opponents[(lastTurn + i - 1) % #self.opponents + 1]
    if not self.router:isOut(target, decision.frame) then
      decision.lastPicks[kind] = {startedAt = startedAt, target = target}
      return target
    end
  end
end

---@param opponent integer
---@return integer
function AttackTurns:getTurnOf(opponent)
  for turn, stackIndex in ipairs(self.opponents) do
    if stackIndex == opponent then
      return turn
    end
  end
  error("stack " .. opponent .. " is not an opponent of stack " .. self.stackIndex)
end

return AttackTurns
