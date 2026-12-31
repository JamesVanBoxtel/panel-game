local HandicapCard = require("client.src.ui.HandicapCard")
local Notification = require("client.src.ui.Notification")
local NotificationCenter = require("client.src.ui.NotificationCenter")
local TestScreen = require("client.tests.TestScreen")

local FRAME = 1 / 60

---@param center NotificationCenter
---@param seconds number
local function runFor(center, seconds)
  for _ = 1, math.ceil(seconds / FRAME) do
    center:update(FRAME)
    center:getRoot():layOut()
  end
end

---@param previousHandicap Handicap?
---@param handicap Handicap
---@return NotificationCenter
---@return HandicapCard
local function showCard(previousHandicap, handicap)
  local center = NotificationCenter({})
  TestScreen.put(center)
  local card = HandicapCard({previousHandicap = previousHandicap, handicap = handicap})
  center:add(card)
  center:getRoot():layOut()
  return center, card
end

local function testTheMetersMoveFromThePreviousToTheCurrentHandicap()
  local center, card = showCard({healthMultiplier = 1.21, attackMultiplier = 1}, {healthMultiplier = 1.1, attackMultiplier = 1.1})
  local health, attacks = card.meters[1], card.meters[2]
  runFor(center, Notification.ENTER_SECONDS)
  assert(health.shown == 1.21 and attacks.shown == 1, "the meters wait until the card is in its place")
  assert(health.changeScale == 0 and attacks.changeScale == 0)

  runFor(center, 0.75)
  assert(health.shown < 1.21 and health.shown > 1.1, "the health should be on its way, but is at " .. health.shown)
  runFor(center, 2)
  assert(math.abs(health.shown - 1.1) < 0.0001 and math.abs(attacks.shown - 1.1) < 0.0001)
  assert(health.changeScale == 1 and attacks.changeScale == 1, "both changes should be written")
  card:draw()

  runFor(center, 4)
  assert(#center.notifications == 0, "the card should leave on its own")
end

local function testAHandicapWithoutAnEarlierOneStandsStill()
  local center, card = showCard(nil, {healthMultiplier = 3, attackMultiplier = 2})
  runFor(center, 3)
  assert(card.meters[1].shown == 3 and card.meters[2].shown == 2)
  assert(card.meters[1].changeScale == 0 and card.meters[2].changeScale == 0, "there is no change to write")
  card:draw()
end

testTheMetersMoveFromThePreviousToTheCurrentHandicap()
testAHandicapWithoutAnEarlierOneStandsStill()
