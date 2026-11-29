-- The dedicated pallet machine: one building with two modes. Used when the
-- active profile sets packing.type = "pallet_machine" (the vanilla default in
-- lib/profile.lua, and the Pyanodons profile in mod_compat/); the profile
-- also picks which furnace it borrows its icon, sounds, health and
-- remnants from, and its build recipe.
--
-- The machine is 3x6 tiles facing north (6x3 facing east/west) and can be
-- rotated. Its graphics (an outdoor loading dock) are in
-- graphics/entity/pallet-machine/, rendered from blender/pallet-dock.blend.
--
-- Furnaces pick their recipe from what is inserted, but only for recipes with
-- a single item ingredient. So each mode is its own furnace prototype:
--   * pallet-machine (pack mode): burner-powered, and the only fuel it accepts
--     is the empty pallet. One pallet holds exactly one craft's energy, so the
--     goods are the recipe's single ingredient.
--   * pallet-machine-unpacker (unpack mode): electric; the filled pallet is the
--     single ingredient.
-- control.lua swaps one for the other in place when the player flips the mode
-- switch in the machine's window.
--
-- An entity has only one energy source, so pack mode's electricity need comes
-- from a hidden electric consumer (pallet-machine-power) on the same spot, the
-- same size as the machine and facing the same way. control.lua switches the
-- packer off whenever that consumer isn't getting power.

local constants = require("lib.constants")
local icons = require("lib.icons")
local profile_lib = require("lib.profile")
local util = require("util")

local M = {}

M.PACKER = constants.PACKER
M.UNPACKER = constants.UNPACKER
M.POWER = constants.POWER
M.PACK_CATEGORY = "pallet-pack"
M.UNPACK_CATEGORY = "pallet-unpack"
M.CRAFTING_SPEED = 1

local FUEL_CATEGORY = "pallet-fuel"
local ENERGY_WATTS = constants.ENERGY_WATTS

-- Footprint facing north: 3 wide, 6 long. The game turns it for east/west.
local COLLISION_BOX = { { -1.35, -2.85 }, { 1.35, 2.85 } }
local SELECTION_BOX = { { -1.5, -3 }, { 1.5, 3 } }

local GRAPHICS = "__pallets__/graphics/entity/pallet-machine/"

-- Fields of the source furnace that don't apply to the pallet machine: its
-- own size, graphics and the things positioned on them, fluid boxes, modules.
local STRIP = {
  "fluid_boxes", "fluid_boxes_off_when_no_fluid_recipe", "next_upgrade", "placeable_by",
  "effect_receiver", "allowed_effects", "allowed_module_categories", "factoriopedia_simulation",
  "localised_name", "localised_description", "icon", "icon_size", "icons",
  "collision_box", "selection_box", "drawing_box_vertical_extension", "tile_width", "tile_height",
  "graphics_set", "graphics_set_flipped", "use_mirroring", "water_reflection", "integration_patch",
  "circuit_connector", "circuit_connector_flipped", "icon_draw_specification", "icons_positioning",
  "alert_icon_shift", "vector_to_place_result",
}

-- Sprites rendered from blender/pallet-dock.blend and cropped by
-- blender/export_sprites.py, which prints these sizes and shifts. 64 px per
-- tile, drawn at half scale. The dock looks the same turned 180 degrees, so
-- south reuses north and west reuses east.
local SPRITES = {
  north = {
    main = { width = 194, height = 476, shift = { 0.015625, -0.734375 } },
    shadow = { width = 320, height = 408, shift = { 0.890625, 0.21875 } },
  },
  east = {
    main = { width = 382, height = 296, shift = { 0, -0.8125 } },
    shadow = { width = 494, height = 262, shift = { 0.890625, -0.015625 } },
  },
}

local function layer(view, kind)
  local s = SPRITES[view][kind]
  return {
    filename = GRAPHICS .. view .. (kind == "shadow" and "-shadow" or "") .. ".png",
    width = s.width,
    height = s.height,
    shift = s.shift,
    scale = 0.5,
    frame_count = 1,
    draw_as_shadow = kind == "shadow" or nil,
  }
end

local function direction(view)
  return { layers = { layer(view, "main"), layer(view, "shadow") } }
end

local function graphics_set()
  return {
    animation = {
      north = direction("north"),
      east = direction("east"),
      south = direction("north"),
      west = direction("east"),
    },
  }
end

-- Red and green wires attach to the top of the light pole in the sprite's
-- lower-left corner; no connector box is drawn. Worked out from
-- blender/pallet-dock.blend, where a point (x, y, z) shows at
-- (x, -(y + z)) tiles from the machine's centre, and the sun casts a point's
-- shadow onto the ground 1.12 tiles east and 0.41 tiles south per tile of
-- height.
--   north view: pole lp_WS at (-1.13, -2.5), cap top z = 1.87
--   east view:  the model is turned 90 degrees, so the lower-left pole is
--               lp_WN, at (-2.5, -1.13)
-- South and west reuse the north and east sprites, so they reuse the points.
-- Red and green sit a little apart so the two wires don't overlap.
local WIRE_SPREAD = 0.05
local WIRE_POINTS = {
  north = { wire = { -1.13, 0.63 }, shadow = { 0.96, 3.26 } },
  east = { wire = { -2.5, -0.74 }, shadow = { -0.41, 1.89 } },
}

local function wire_point(view)
  local p = WIRE_POINTS[view]
  local function pair(at)
    return {
      red = { at[1] - WIRE_SPREAD, at[2] },
      green = { at[1] + WIRE_SPREAD, at[2] },
    }
  end
  return { points = { wire = pair(p.wire), shadow = pair(p.shadow) } }
end

-- One circuit connector per direction: north, east, south, west.
local function circuit_connector()
  return { wire_point("north"), wire_point("east"), wire_point("north"), wire_point("east") }
end

-- First furnace in the list that exists; the electric furnace as a last resort.
local function base_furnace(graphics_from)
  for _, name in pairs(graphics_from or {}) do
    if data.raw.furnace[name] then return data.raw.furnace[name] end
  end
  return data.raw.furnace["electric-furnace"]
end

local function machine_icons(base)
  local layers
  if base.icons then
    layers = table.deepcopy(base.icons)
  else
    layers = { { icon = base.icon, icon_size = base.icon_size or 64 } }
  end
  layers[#layers + 1] = { icon = icons.PALLET_ICON, icon_size = 64, scale = 0.25, shift = { 8, 8 } }
  return layers
end

local function make_entity(base, name, categories, result_slots)
  local e = table.deepcopy(base)
  for _, key in pairs(STRIP) do e[key] = nil end
  e.name = name
  e.icons = machine_icons(base)
  e.minable = { mining_time = 0.5, result = M.PACKER }
  e.fast_replaceable_group = "pallet-machine"
  e.collision_box = COLLISION_BOX
  e.selection_box = SELECTION_BOX
  e.graphics_set = graphics_set()
  e.circuit_connector = circuit_connector()
  e.circuit_wire_max_distance = e.circuit_wire_max_distance or 9
  e.crafting_categories = categories
  e.crafting_speed = M.CRAFTING_SPEED
  e.source_inventory_size = 1
  e.result_inventory_size = result_slots
  e.module_slots = 0
  e.energy_usage = (ENERGY_WATTS / 1000) .. "kW"
  return e
end

--- Defines the categories, fuel, entities, item and recipe from the profile's
--- `packing` settings (graphics_from, recipe). pack_seconds is the packing
--- time; one empty pallet holds exactly that much energy. pack_slots and
--- unpack_slots are the packer's and unpacker's numbers of output slots.
--- Returns false if there is no furnace to borrow graphics from.
function M.create(options, pack_seconds, pack_slots, unpack_slots)
  local base = base_furnace(options.graphics_from)
  if not base then
    log("[pallets] no furnace to base the pallet machine on")
    return false
  end

  data:extend({
    { type = "recipe-category", name = M.PACK_CATEGORY },
    { type = "recipe-category", name = M.UNPACK_CATEGORY },
    { type = "fuel-category", name = FUEL_CATEGORY },
  })

  -- One empty pallet = the energy for exactly one packing craft.
  local pallet = data.raw.item["pallet"]
  pallet.fuel_categories = { FUEL_CATEGORY }
  pallet.fuel_value = (ENERGY_WATTS * pack_seconds / 1000) .. "kJ"

  -- One output slot per filled pallet (they stack to 1), so the packer keeps
  -- packing between trains until it holds a full wagon load.
  local packer = make_entity(base, M.PACKER, { M.PACK_CATEGORY }, pack_slots)
  packer.energy_source = {
    type = "burner",
    fuel_categories = { FUEL_CATEGORY },
    effectivity = 1,
    fuel_inventory_size = 1,
    emissions_per_minute = { pollution = 1 },
  }

  -- Show a short hint on the empty input slot instead of the list of every
  -- item that can be packed.
  packer.custom_input_slot_tooltip_key = "pallets-gui.packer-input"

  local unpacker = make_entity(base, M.UNPACKER, { M.UNPACK_CATEGORY }, unpack_slots)
  unpacker.energy_source = {
    type = "electric",
    usage_priority = "secondary-input",
    emissions_per_minute = { pollution = 1 },
  }
  -- Built, mined and pipetted as the one pallet machine item.
  unpacker.placeable_by = { item = M.PACKER, count = 1 }
  unpacker.hidden_in_factoriopedia = true
  -- Show a short hint on the empty input slot instead of the list of every
  -- filled pallet that fits there.
  unpacker.custom_input_slot_tooltip_key = "pallets-gui.unpacker-input"

  -- Hidden electric consumer that gives pack mode its electricity need.
  -- Same box as the machine (so a pole that reaches the machine powers it);
  -- control.lua creates it facing the machine's way and turns it when the
  -- machine is rotated. No collision, not selectable, not blueprintable.
  -- control.lua sets its power draw and buffer size at runtime.
  local power = {
    type = "electric-energy-interface",
    name = M.POWER,
    localised_name = { "entity-name." .. M.PACKER },
    icons = machine_icons(base),
    flags = {
      "not-on-map", "placeable-off-grid", "not-blueprintable", "not-deconstructable",
      "not-upgradable", "no-copy-paste", "not-in-kill-statistics",
    },
    hidden = true,
    hidden_in_factoriopedia = true,
    selectable_in_game = false,
    collision_box = COLLISION_BOX,
    collision_mask = { layers = {} },
    energy_source = {
      type = "electric",
      usage_priority = "secondary-input",
      input_flow_limit = (ENERGY_WATTS * 3 / 1000) .. "kW",
    },
    energy_usage = "0kW",
    energy_production = "0kW",
    picture = util.empty_sprite(),
  }

  local ingredients = profile_lib.item_list(options.recipe or { { "iron-plate", 10 } }, "pallet machine recipe")

  data:extend({
    packer,
    unpacker,
    power,
    {
      type = "item",
      name = M.PACKER,
      icons = machine_icons(base),
      subgroup = "pallets-empty",
      order = "b[pallet-machine]",
      place_result = M.PACKER,
      stack_size = 10,
    },
    {
      type = "recipe",
      name = M.PACKER,
      subgroup = "pallets-empty",
      order = "b[pallet-machine]",
      categories = { "crafting" },
      energy_required = 2,
      enabled = false,
      ingredients = ingredients,
      results = { { type = "item", name = M.PACKER, amount = 1 } },
    },
  })
  return true
end

return M
