-- What makes up for how strong a player is
---@class Handicap
---@field healthMultiplier number how many times the usual health they start with
---@field attackMultiplier number how many times the usual garbage their attacks send

return {
  LEAST_HEALTH_MULTIPLIER = 0.1,
  MOST_HEALTH_MULTIPLIER = 10,
  LEAST_ATTACK_MULTIPLIER = 1,
  MOST_ATTACK_MULTIPLIER = 3,
}
