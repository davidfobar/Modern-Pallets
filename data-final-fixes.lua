local eligibility = require("lib.eligibility")
local icons = require("lib.icons")
local pallet_machine = require("lib.machine")
local profile_lib = require("lib.profile")

-- Real craft times on the packing machine (startup settings, settings.lua).
local PACK_SECONDS = settings.startup["pallets-pack-seconds"].value
local UNPACK_SECONDS = settings.startup["pallets-unpack-seconds"].value
-- How many full stacks of the item one pallet holds.
local STACKS = settings.startup["pallets-stacks-per-pallet"].value

-- Everything mod-specific comes from the active profile (mod_compat/).
local profile = profile_lib.load()
log("[pallets] profile: " .. profile.name)

-- What comes back on top of the goods when unpacking.
local unpack_extras = profile_lib.unpack_results(profile.unpack_returns)

-- Slots in the base cargo wagon (40 in vanilla, 20 with Pyanodons; bigger
-- modded wagons are ignored). Filled pallets stack to 1, so this is also how
-- many filled pallets fill one wagon. The pallet machine buffers a wagon's
-- worth on each side: the packer packs between trains and holds a full load,
-- the unpacker accepts a full load (see unpack_overload below).
local base_wagon = data.raw["cargo-wagon"]["cargo-wagon"]
local WAGON_SLOTS = base_wagon and base_wagon.inventory_size or 40

-- The pallet machine (lib/machine.lua). The packer gets one output slot per
-- filled pallet in a wagon. The unpacker needs one output slot per stack of
-- goods plus one per kind of extra return.
if not pallet_machine.create(profile.packing, PACK_SECONDS, WAGON_SLOTS, STACKS + #unpack_extras) then return end

-- What an empty pallet is made from. Falls back to the vanilla default if
-- none of the profile's ingredients exist.
local pallet_ingredients = profile_lib.item_list(profile.pallet_ingredients, "pallet_ingredients")
if #pallet_ingredients == 0 then
  pallet_ingredients = profile_lib.item_list(profile_lib.DEFAULTS.pallet_ingredients, "pallet_ingredients")
end
data.raw.recipe["pallet"].ingredients = pallet_ingredients

-- Keep the empty pallet recipe in the Pallets tab's first row, next to the
-- pallet machine. Some mods move every existing recipe into other rows in
-- their own data-final-fixes (Pyanodons' "extended recipe signals" setting
-- does), and this runs after them.
data.raw.recipe["pallet"].subgroup = "pallets-empty"
data.raw.recipe["pallet"].order = "a[pallet]"

-- Pallet deconstruction: breaks an empty pallet back into what it's made of.
-- Handcrafted or made in any assembler ("crafting"). Never used to get those
-- materials automatically while handcrafting something else.
local deconstruct_results = {}
for _, ingredient in pairs(pallet_ingredients) do
  deconstruct_results[#deconstruct_results + 1] = { type = "item", name = ingredient.name, amount = ingredient.amount }
end
data:extend({
  {
    type = "recipe",
    name = "pallet-deconstruction",
    icons = icons.deconstruct_recipe(data.raw.item[pallet_ingredients[1].name]),
    subgroup = "pallets-empty",
    order = "a[pallet]-b[deconstruction]",
    categories = { "crafting" },
    energy_required = data.raw.recipe["pallet"].energy_required,
    enabled = false,
    ingredients = { { type = "item", name = "pallet", amount = 1 } },
    results = deconstruct_results,
    allow_decomposition = false,
    allow_productivity = false,
    allow_quality = false,
    auto_recycle = false,
  },
})

-- Unpack recipes let inserters fill the machine's input with up to a cargo
-- wagon's worth of filled pallets plus a few spare, so a train can unload
-- straight into the machines. Filled pallets stack to 1, but a crafting
-- machine's input slot holds as many as the recipe's overload_multiplier
-- allows (plus the default inserter overload bonus).
local UNPACK_BUFFER_SPARE = 5
local unpack_overload = WAGON_SLOTS + UNPACK_BUFFER_SPARE

-- Settings shared by every pack and unpack recipe.
local function apply_common(recipe, category)
  recipe.categories = { category }
  recipe.enabled = false
  recipe.allowed_module_categories = {}
  recipe.allow_speed = false
  recipe.allow_productivity = false
  recipe.allow_consumption = false
  recipe.allow_pollution = false
  recipe.allow_quality = false
  recipe.allow_decomposition = false
  recipe.auto_recycle = false
  return recipe
end

---------------------------------------------------------------------------
-- Per-item generation
---------------------------------------------------------------------------

local function sort_order(item)
  local subgroup = data.raw["item-subgroup"][item.subgroup or "other"] or {}
  local group = data.raw["item-group"][subgroup.group or "other"] or {}
  return table.concat({
    group.order or "zz",
    subgroup.order or "zz",
    item.order or "zz",
    item.name,
  }, "-")
end

local new_prototypes = {}
local new_recipe_names = {}

for _, item in pairs(eligibility.eligible_items(STACKS)) do
  local name = item.name
  local count = STACKS * item.stack_size
  local count_str = tostring(count)
  local item_ln = item.localised_name or { "item-name." .. name }
  local filled_name = "pallet-of-" .. name
  local order = sort_order(item)

  new_prototypes[#new_prototypes + 1] = {
    type = "item",
    name = filled_name,
    localised_name = { "item-name.pallet-of", count_str, item_ln },
    localised_description = { "item-description.pallet-of", count_str, item_ln },
    icons = icons.filled_pallet(item),
    subgroup = "pallets-packing",
    order = order,
    stack_size = 1,
    auto_recycle = false,
  }

  -- The pallet machine burns the empty pallet as fuel, so the goods are the
  -- only ingredient (furnaces need a single item ingredient).
  new_prototypes[#new_prototypes + 1] = apply_common({
    type = "recipe",
    name = "pallet-pack-" .. name,
    localised_name = { "recipe-name.pallet-pack", count_str, item_ln },
    localised_description = { "recipe-description.pallet-pack-machine" },
    subgroup = "pallets-packing",
    order = order,
    energy_required = PACK_SECONDS,
    ingredients = {
      { type = "item", name = name, amount = count, ignored_by_stats = count },
    },
    results = {
      { type = "item", name = filled_name, amount = 1 },
    },
  }, pallet_machine.PACK_CATEGORY)

  local unpack_results = {
    { type = "item", name = name, amount = count, ignored_by_stats = count },
  }
  for _, extra in pairs(unpack_extras) do
    unpack_results[#unpack_results + 1] = table.deepcopy(extra)
  end

  new_prototypes[#new_prototypes + 1] = apply_common({
    type = "recipe",
    name = "pallet-unpack-" .. name,
    localised_name = { "recipe-name.pallet-unpack", count_str, item_ln },
    icons = icons.unpack_recipe(item),
    subgroup = "pallets-unpacking",
    order = order,
    energy_required = UNPACK_SECONDS,
    overload_multiplier = unpack_overload,
    ingredients = {
      { type = "item", name = filled_name, amount = 1 },
    },
    results = unpack_results,
  }, pallet_machine.UNPACK_CATEGORY)

  new_recipe_names[#new_recipe_names + 1] = "pallet-pack-" .. name
  new_recipe_names[#new_recipe_names + 1] = "pallet-unpack-" .. name
end

if #new_prototypes > 0 then
  data:extend(new_prototypes)
end

log("[pallets] " .. (#new_recipe_names / 2) .. " items palletized")

---------------------------------------------------------------------------
-- Unlocks: the "Pallets" technology (the profile's `research`) unlocks the
-- empty pallet, the pallet machine and, hidden, every pack/unpack recipe.
---------------------------------------------------------------------------

local research = profile.research or {}

local prerequisites = {}
for _, name in pairs(research.prerequisites or {}) do
  if data.raw.technology[name] then
    prerequisites[#prerequisites + 1] = name
  else
    log("[pallets] research: prerequisite '" .. tostring(name) .. "' doesn't exist, skipped")
  end
end

-- Science packs can be any item type (plain "item" in Factorio 2.1, "tool"
-- in older versions and some mods), so look in all of them.
local function item_exists(name)
  for item_type in pairs(defines.prototypes.item) do
    if data.raw[item_type] and data.raw[item_type][name] then return true end
  end
  return false
end

local unit_ingredients = {}
for _, entry in pairs(research.ingredients or {}) do
  if item_exists(entry[1]) then
    unit_ingredients[#unit_ingredients + 1] = { entry[1], entry[2] or 1 }
  else
    log("[pallets] research: science pack '" .. tostring(entry[1]) .. "' doesn't exist, skipped")
  end
end

local visible_unlocks = { "pallet", "pallet-deconstruction", pallet_machine.PACKER }

if #unit_ingredients > 0 then
  local effects = {}
  for _, recipe_name in pairs(visible_unlocks) do
    effects[#effects + 1] = { type = "unlock-recipe", recipe = recipe_name }
  end
  for _, recipe_name in pairs(new_recipe_names) do
    effects[#effects + 1] = { type = "unlock-recipe", recipe = recipe_name, hidden = true }
  end
  data:extend({
    {
      type = "technology",
      name = "pallets",
      icon = "__pallets__/graphics/technology/pallets.png",
      icon_size = 256,
      prerequisites = prerequisites,
      unit = {
        count = research.count or 100,
        time = research.time or 30,
        ingredients = unit_ingredients,
      },
      effects = effects,
    },
  })
  log("[pallets] recipes unlocked by technology 'pallets' (after " .. table.concat(prerequisites, ", ") .. ")")
else
  for _, recipe_name in pairs(visible_unlocks) do
    data.raw.recipe[recipe_name].enabled = true
  end
  for _, recipe_name in pairs(new_recipe_names) do
    data.raw.recipe[recipe_name].enabled = true
  end
  log("[pallets] no science packs for the Pallets technology; recipes enabled from the start")
end
