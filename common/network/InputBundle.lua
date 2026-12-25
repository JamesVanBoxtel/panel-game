-- Encodes the new inputs of every player of a match as the body of one inputBundle message.
-- Each player's inputs are one part, in the order of their player numbers, with a separator that no input uses between the parts.
local InputBundle = {}

local SEPARATOR = ","

---@param inputsByPlayer string[] each player's new inputs, "" for a player without any
---@return string body
function InputBundle.encode(inputsByPlayer)
  return table.concat(inputsByPlayer, SEPARATOR)
end

---@param body string
---@return string[] inputsByPlayer
function InputBundle.decode(body)
  local inputsByPlayer = {}
  for inputs in (body .. SEPARATOR):gmatch("([^" .. SEPARATOR .. "]*)" .. SEPARATOR) do
    inputsByPlayer[#inputsByPlayer + 1] = inputs
  end
  return inputsByPlayer
end

return InputBundle
