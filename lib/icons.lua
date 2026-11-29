-- Builds the composite icons for filled pallets, unpack recipes and the
-- pallet deconstruction recipe.
--
-- Icon layers in 2.x live in a 64px "expected icon size" space: a layer with
-- scale s and icon_size n is drawn n*s px wide, where 32/n fills the icon.

local M = {}

M.PALLET_ICON = "__modern-pallets__/graphics/icons/pallet.png"
-- The pallet machine's icon, rendered by blender/render_icon.py.
M.MACHINE_ICON = "__modern-pallets__/graphics/icons/pallet-machine.png"
local ARROW_ICON = "__base__/graphics/icons/arrows/down-right-arrow.png"

-- How big the packed item is drawn relative to a full icon, and where.
local ITEM_FACTOR = 0.5
local ITEM_SHIFT = { 0, -2 }

local function default_scale(icon_size)
  return 32 / (icon_size or 64)
end

-- Returns the item's icon as a list of layers, with every layer's scale filled in.
local function source_layers(item)
  local layers = {}
  if item.icons then
    for _, layer in pairs(item.icons) do
      local copy = table.deepcopy(layer)
      copy.icon_size = copy.icon_size or 64
      copy.scale = copy.scale or default_scale(copy.icon_size)
      layers[#layers + 1] = copy
    end
  else
    local size = item.icon_size or 64
    layers[1] = { icon = item.icon, icon_size = size, scale = default_scale(size) }
  end
  return layers
end

-- Scales the item's layers by `factor` and moves them by `offset`.
local function transformed_layers(item, factor, offset)
  local out = {}
  for i, layer in pairs(source_layers(item)) do
    local shift = layer.shift or { 0, 0 }
    local sx = shift.x or shift[1] or 0
    local sy = shift.y or shift[2] or 0
    layer.scale = layer.scale * factor
    layer.shift = { sx * factor + offset[1], sy * factor + offset[2] }
    -- Outline the item itself so it reads well on top of the pallet.
    if i == 1 and layer.draw_background == nil then
      layer.draw_background = true
    end
    out[#out + 1] = layer
  end
  return out
end

--- Icons for a filled pallet: the pallet with the item sitting on top.
function M.filled_pallet(item)
  local icons = { { icon = M.PALLET_ICON, icon_size = 64 } }
  for _, layer in pairs(transformed_layers(item, ITEM_FACTOR, ITEM_SHIFT)) do
    icons[#icons + 1] = layer
  end
  return icons
end

local function arrow()
  return {
    icon = ARROW_ICON,
    icon_size = 64,
    scale = 0.2,
    shift = { -10, -10 },
  }
end

--- Icons for an unpack recipe: the filled pallet plus a small down-right arrow.
function M.unpack_recipe(item)
  local icons = M.filled_pallet(item)
  icons[#icons + 1] = arrow()
  return icons
end

--- Icons for the pallet deconstruction recipe: the empty pallet, the arrow,
--- and what it breaks down into (`material`, an item prototype) small in the
--- lower-right corner.
function M.deconstruct_recipe(material)
  local icons = { { icon = M.PALLET_ICON, icon_size = 64 }, arrow() }
  for _, layer in pairs(transformed_layers(material, 0.4, { 8, 8 })) do
    icons[#icons + 1] = layer
  end
  return icons
end

return M
