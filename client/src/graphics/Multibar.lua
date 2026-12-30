local consts = require("common.engine.consts")
local GraphicsUtil = require("client.src.graphics.graphics_util")

-- Draws the bars of the absolute multibar: how much protection a stack has left while topped out.
---@class Multibar
---@field HEIGHT integer in pixels of a stack at the default scale of 3
local Multibar = {}

Multibar.HEIGHT = 589

---@class MultibarHeights
---@field shake number
---@field stop number
---@field preStop number
---@field leftoverSeconds number the stop time that doesn't fit

-- Returns how high the bars are, as fractions of the multibar's height.
---@param frameCount integer how many frames the whole height of the multibar stands for
---@param stopTime integer
---@param shakeTime integer
---@param preStopTime integer
---@return MultibarHeights
function Multibar.getHeights(frameCount, stopTime, shakeTime, preStopTime)
  local heights = {shake = 0, stop = 0, preStop = 0, leftoverSeconds = 0}
  if shakeTime > stopTime + preStopTime then
    heights.shake = math.min(shakeTime / frameCount, 1)
  else
    heights.stop = math.min(stopTime / frameCount, 1)
    heights.preStop = math.min(preStopTime / frameCount, 1 - heights.stop)
    heights.leftoverSeconds = math.max(0, stopTime + preStopTime - frameCount) / consts.FRAMES_PER_SECOND
  end
  return heights
end

-- Draws the lower part of the image as high as given, stretching the image if it is too short
---@param image love.Texture
---@param quad love.Quad
---@param x number
---@param y number of the lower end
---@param height number
---@param xScale number
---@param yScale number
---@param mirror integer 1 draws to the left of x, anything else to the right
local function drawBar(image, quad, x, y, height, xScale, yScale, mirror)
  if height <= 0 then
    return
  end
  local imageWidth, imageHeight = image:getDimensions()
  local stretch = math.max(1, height / imageHeight)
  local quadY = math.max(0, imageHeight - height)
  quad:setViewport(0, quadY, imageWidth, imageHeight - quadY)
  GraphicsUtil.drawQuad(image, quad, x, y - height, 0, xScale, yScale * stretch, 0, 0, mirror)
end

-- Draws the bars from their lower end up.
---@param stack ClientStack
---@param x number
---@param y number of the lower end
---@param xScale number
---@param yScale number
---@param mirror integer 1 draws to the left of x, anything else to the right
---@param stopTime integer
---@param shakeTime integer
---@param preStopTime integer
---@return number leftoverSeconds the stop time that doesn't fit
function Multibar.drawForStack(stack, x, y, xScale, yScale, mirror, stopTime, shakeTime, preStopTime)
  local images = stack.assets.multibar
  local stackScale = stack.gfxScale / 3
  local fullHeight = Multibar.HEIGHT * stackScale * yScale
  local heights = Multibar.getHeights(stack.multiBarFrameCount, stopTime, shakeTime, preStopTime)

  drawBar(images.shake, stack.multi_shakeQuad, x, y, heights.shake * fullHeight, xScale, yScale, mirror)
  drawBar(images.stop, stack.multi_stopQuad, x, y, heights.stop * fullHeight, xScale, yScale, mirror)
  drawBar(images.preStop, stack.multi_prestopQuad, x, y - heights.stop * fullHeight, heights.preStop * fullHeight, xScale, yScale, mirror)
  return heights.leftoverSeconds
end

return Multibar
