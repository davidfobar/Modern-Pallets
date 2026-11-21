local eligibility = require("lib.eligibility")
local icons = require("lib.icons")

local PACK_SECONDS = 10
local UNPACK_SECONDS = 5

---------------------------------------------------------------------------
-- Packing machine
---------------------------------------------------------------------------

local machines = data.raw["assembling-machine"]
local is_py = machines["automated-factory-mk01"] ~= nil
local machine_name = is_py and "automated-factory-mk01" or "assembling-machine-1"
local machine = machines[machine_name]

if not machine then
  log("[pallets] packing machine '" .. machine_name .. "' not found; no pallets generated")
  return
end

-- Only this machine gets the category; the character never does.
machine.crafting_categories = machine.crafting_categories or {}
local has_category = false
for _, category in pairs(machine.crafting_categories) do
  if category == "pallet-packing" then has_category = true end
end
if not has_category then
  table.insert(machine.crafting_categories, "pallet-packing")
end

-- Empty pallets are made from treated wood when it exists (Pyanodons),
-- otherwise from plain wood. Unpacking still returns plain wood.
local pallet_input = data.raw.item["treated-wood"] and "treated-wood" or "wood"
data.raw.recipe["pallet"].ingredients = {
  { type = "item", name = pallet_input, amount = 5 },
}

-- Scale recipe times so the real time on this machine is exactly 10s / 5s,
-- without touching the machine's own speed.
local speed = machine.crafting_speed or 1
local pack_energy = PACK_SECONDS * speed
local unpack_energy = UNPACK_SECONDS * speed

---------------------------------------------------------------------------
-- Unpack extras
---------------------------------------------------------------------------

local function unpack_extras()
  if is_py and data.raw.item["wood"] then
    -- One shared roll: exactly one of these is given per unpack.
    return {
      { type = "item", name = "pallet", amount = 1, shared_probability = { min = 0, max = 0.5 } },
      { type = "item", name = "wood", amount = 2, shared_probability = { min = 0.5, max = 1 } },
    }
  end
  return {
    { type = "item", name = "pallet", amount = 1 },
  }
end

-- Settings shared by every pack and unpack recipe.
local function apply_common(recipe)
  recipe.categories = { "pallet-packing" }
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

for _, item in pairs(eligibility.eligible_items()) do
  local name = item.name
  local count = 2 * item.stack_size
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

  new_prototypes[#new_prototypes + 1] = apply_common({
    type = "recipe",
    name = "pallet-pack-" .. name,
    localised_name = { "recipe-name.pallet-pack", count_str, item_ln },
    subgroup = "pallets-packing",
    order = order,
    energy_required = pack_energy,
    ingredients = {
      { type = "item", name = "pallet", amount = 1 },
      { type = "item", name = name, amount = count, ignored_by_stats = count },
    },
    results = {
      { type = "item", name = filled_name, amount = 1 },
    },
  })

  local unpack_results = {
    { type = "item", name = name, amount = count, ignored_by_stats = count },
  }
  for _, extra in pairs(unpack_extras()) do
    unpack_results[#unpack_results + 1] = extra
  end

  new_prototypes[#new_prototypes + 1] = apply_common({
    type = "recipe",
    name = "pallet-unpack-" .. name,
    localised_name = { "recipe-name.pallet-unpack", count_str, item_ln },
    icons = icons.unpack_recipe(item),
    subgroup = "pallets-unpacking",
    order = order,
    energy_required = unpack_energy,
    ingredients = {
      { type = "item", name = filled_name, amount = 1 },
    },
    results = unpack_results,
  })

  new_recipe_names[#new_recipe_names + 1] = "pallet-pack-" .. name
  new_recipe_names[#new_recipe_names + 1] = "pallet-unpack-" .. name
end

if #new_prototypes > 0 then
  data:extend(new_prototypes)
end

log("[pallets] packing machine: " .. machine_name .. " (speed " .. speed .. "), "
  .. (#new_recipe_names / 2) .. " items palletized")

---------------------------------------------------------------------------
-- Unlocks
---------------------------------------------------------------------------

-- Recipes that build the machine: same name, or producing an item that places it.
local function machine_recipes()
  local placing_items = { [machine_name] = true }
  for _, item_type in pairs(eligibility.item_types) do
    for name, item in pairs(data.raw[item_type] or {}) do
      if item.place_result == machine_name then placing_items[name] = true end
    end
  end

  local names = { [machine_name] = true }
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

if tech then
  tech.effects = tech.effects or {}
  table.insert(tech.effects, { type = "unlock-recipe", recipe = "pallet" })
  for _, recipe_name in pairs(new_recipe_names) do
    table.insert(tech.effects, { type = "unlock-recipe", recipe = recipe_name, hidden = true })
  end
  log("[pallets] recipes unlocked by technology '" .. tech.name .. "'")
else
  data.raw.recipe["pallet"].enabled = true
  for _, recipe_name in pairs(new_recipe_names) do
    data.raw.recipe[recipe_name].enabled = true
  end
  log("[pallets] no unlocking technology found; recipes enabled from the start")
end
