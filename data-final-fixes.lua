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

---------------------------------------------------------------------------
-- Packing machine
--
-- "pallet_machine": the dedicated pallet machine (lib/machine.lua), a furnace
--                   that needs no recipe set and burns empty pallets as fuel.
-- "assembler":      an existing assembling machine gets the "pallet-packing"
--                   category, and a recipe is set per item.
---------------------------------------------------------------------------

local uses_pallet_machine = profile.packing.type == "pallet_machine"
local speed, pack_category, unpack_category, machine_name

if uses_pallet_machine then
  -- Create the dedicated pallet machine. The packer gets one output slot per
  -- filled pallet in a wagon. The unpacker needs one output slot per stack of
  -- goods plus one per kind of extra return.
  if not pallet_machine.create(profile.packing, PACK_SECONDS, WAGON_SLOTS, STACKS + #unpack_extras) then return end
  speed = pallet_machine.CRAFTING_SPEED
  pack_category = pallet_machine.PACK_CATEGORY
  unpack_category = pallet_machine.UNPACK_CATEGORY
  machine_name = pallet_machine.PACKER
else
  machine_name = profile.packing.machine
  local machine = data.raw["assembling-machine"][machine_name]
  if not machine then
    log("[pallets] packing machine '" .. tostring(machine_name) .. "' not found; no pallets generated")
    return
  end
  -- Only this machine gets the category; the character never does, so
  -- packing and unpacking can't be done by hand.
  data:extend({ { type = "recipe-category", name = "pallet-packing" } })
  machine.crafting_categories = machine.crafting_categories or {}
  local has_category = false
  for _, category in pairs(machine.crafting_categories) do
    if category == "pallet-packing" then has_category = true end
  end
  if not has_category then
    table.insert(machine.crafting_categories, "pallet-packing")
  end
  speed = machine.crafting_speed or 1
  pack_category = "pallet-packing"
  unpack_category = "pallet-packing"
end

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

-- Scale recipe times so the real time on the packing machine is exactly
-- 10s / 5s, without touching the machine's own speed.
local pack_energy = PACK_SECONDS * speed
local unpack_energy = UNPACK_SECONDS * speed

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
  local pack_ingredients = {
    { type = "item", name = name, amount = count, ignored_by_stats = count },
  }
  if not uses_pallet_machine then
    table.insert(pack_ingredients, 1, { type = "item", name = "pallet", amount = 1 })
  end

  new_prototypes[#new_prototypes + 1] = apply_common({
    type = "recipe",
    name = "pallet-pack-" .. name,
    localised_name = { "recipe-name.pallet-pack", count_str, item_ln },
    localised_description = uses_pallet_machine and { "recipe-description.pallet-pack-machine" } or nil,
    subgroup = "pallets-packing",
    order = order,
    energy_required = pack_energy,
    ingredients = pack_ingredients,
    results = {
      { type = "item", name = filled_name, amount = 1 },
    },
  }, pack_category)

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
    energy_required = unpack_energy,
    overload_multiplier = unpack_overload,
    ingredients = {
      { type = "item", name = filled_name, amount = 1 },
    },
    results = unpack_results,
  }, unpack_category)

  new_recipe_names[#new_recipe_names + 1] = "pallet-pack-" .. name
  new_recipe_names[#new_recipe_names + 1] = "pallet-unpack-" .. name
end

if #new_prototypes > 0 then
  data:extend(new_prototypes)
end

log("[pallets] packing machine: " .. machine_name .. " (speed " .. speed .. "), "
  .. (#new_recipe_names / 2) .. " items palletized")

---------------------------------------------------------------------------
-- Unlocks: with the tech that unlocks the profile's unlock_with machine
-- (default: the packing assembler itself).
---------------------------------------------------------------------------

local unlock_anchor = profile.unlock_with or machine_name

-- Recipes that build the anchor machine: same name, or producing an item that places it.
local function machine_recipes()
  local placing_items = { [unlock_anchor] = true }
  for item_type in pairs(defines.prototypes.item) do
    for name, item in pairs(data.raw[item_type] or {}) do
      if item.place_result == unlock_anchor then placing_items[name] = true end
    end
  end

  local names = { [unlock_anchor] = true }
  for recipe_name, recipe in pairs(data.raw.recipe) do
    for _, result in pairs(recipe.results or {}) do
      if result.type == "item" and placing_items[result.name] then
        names[recipe_name] = true
      end
    end
  end
  return names
end

local function find_unlock_tech()
  local recipes = machine_recipes()
  local tech_names = {}
  for tech_name in pairs(data.raw.technology) do tech_names[#tech_names + 1] = tech_name end
  table.sort(tech_names)

  for _, tech_name in pairs(tech_names) do
    local tech = data.raw.technology[tech_name]
    if not tech.hidden then
      for _, effect in pairs(tech.effects or {}) do
        if effect.type == "unlock-recipe" and recipes[effect.recipe] then
          return tech
        end
      end
    end
  end
end

local tech = find_unlock_tech()

-- Visible unlocks: the empty pallet, plus the pallet machine when used.
local visible_unlocks = { "pallet" }
if uses_pallet_machine then visible_unlocks[#visible_unlocks + 1] = pallet_machine.PACKER end

if tech then
  tech.effects = tech.effects or {}
  for _, recipe_name in pairs(visible_unlocks) do
    table.insert(tech.effects, { type = "unlock-recipe", recipe = recipe_name })
  end
  for _, recipe_name in pairs(new_recipe_names) do
    table.insert(tech.effects, { type = "unlock-recipe", recipe = recipe_name, hidden = true })
  end
  log("[pallets] recipes unlocked by technology '" .. tech.name .. "'")
else
  for _, recipe_name in pairs(visible_unlocks) do
    data.raw.recipe[recipe_name].enabled = true
  end
  for _, recipe_name in pairs(new_recipe_names) do
    data.raw.recipe[recipe_name].enabled = true
  end
  log("[pallets] no unlocking technology found; recipes enabled from the start")
end
