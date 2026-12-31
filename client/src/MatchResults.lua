local MatchServerConnection = require("client.src.network.MatchServerConnection")

-- What a player did in a match that ended, and what of it came from their handicap
---@class PlayerResult
---@field name string
---@field isOwn boolean if it is the player of this client
---@field place integer
---@field garbagePanelsSent integer
---@field usualGarbagePanelsSent number about how many the same attacks send without the handicap
---@field startingHealth integer
---@field usualStartingHealth number without the handicap
---@field healthLeft integer

local NO_HANDICAP = {healthMultiplier = 1, attackMultiplier = 1}

local MatchResults = {}

-- Returns the results of everyone in a match that ended, most garbage sent first
---@param match ClientMatch
---@return PlayerResult[]
function MatchResults.getRankedByGarbageSent(match)
  local results = {}
  for i, stack in ipairs(match.stacks) do
    local player = stack.player
    local handicap = player.handicap or NO_HANDICAP
    local engineStack = stack.engine
    ---@cast engineStack -SimulatedStack
    local performance = MatchServerConnection.getPerformance(match.engine, engineStack)
    results[i] = {
      name = player.name,
      isOwn = player.publicId == GAME.localPlayer.publicId,
      place = match.engine:getPlaceOfStack(engineStack.which),
      garbagePanelsSent = performance.garbagePanelsSent,
      usualGarbagePanelsSent = performance.garbagePanelsSent / handicap.attackMultiplier,
      startingHealth = stack:getMaxHealth(),
      usualStartingHealth = stack:getMaxHealth() / handicap.healthMultiplier,
      healthLeft = math.max(0, math.ceil(performance.healthLeft)),
    }
  end
  table.sort(results, function(a, b)
    if a.garbagePanelsSent ~= b.garbagePanelsSent then
      return a.garbagePanelsSent > b.garbagePanelsSent
    elseif a.place ~= b.place then
      return a.place < b.place
    end
    return a.name < b.name
  end)
  return results
end

return MatchResults
