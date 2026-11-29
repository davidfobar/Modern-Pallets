-- Picks the profile for this mod set: the vanilla defaults below, overridden
-- by the first profile in mod_compat/_index.lua whose only_with_mods matches.

local M = {}

-- Vanilla behaviour. A profile overrides any of these top-level settings.
M.DEFAULTS = {
  name = "vanilla",
  pallet_ingredients = { { "wood", 5 } },
  packing = {
    type = "pallet_machine",
    graphics_from = { "electric-furnace" },
    recipe = {
      { "iron-plate", 10 },
      { "iron-gear-wheel", 5 },
      { "electronic-circuit", 3 },
      { "wood", 10 },
    },
  },
  -- The "Pallets" technology, which unlocks the empty pallet, the pallet
  -- machine and every pack/unpack recipe. Prerequisites and science packs
  -- that don't exist are skipped; with no science packs left, everything is
  -- enabled from the start instead.
  research = {
    prerequisites = { "production-science-pack" },
    count = 250,
    time = 30,
    ingredients = {
      { "automation-science-pack", 1 },
      { "logistic-science-pack", 1 },
      { "chemical-science-pack", 1 },
      { "production-science-pack", 1 },
    },
  },
  unpack_returns = { { name = "pallet", amount = 1 } },
}

local KNOWN = { only_with_mods = true, pallet_ingredients = true, packing = true, research = true, unpack_returns = true }

local function applies(profile)
  for _, mod_name in pairs(profile.only_with_mods or {}) do
    if mods[mod_name] then return true end
  end
  return false
end

--- Returns the active profile (defaults merged with the chosen profile file).
function M.load()
  local chosen, chosen_file
  for _, file in pairs(require("mod_compat._index").profiles or {}) do
    local profile = require("mod_compat." .. file)
    if type(profile) ~= "table" then
      error("[pallets] mod_compat/" .. file .. ".lua must return a table")
    end
    for key in pairs(profile) do
      if not KNOWN[key] then
        log("[pallets] mod_compat/" .. file .. ".lua: unknown setting '" .. tostring(key) .. "' ignored")
      end
    end
    if applies(profile) then
      if chosen then
        log("[pallets] profile " .. file .. " also matches; using " .. chosen_file .. " (first in mod_compat/_index.lua)")
      else
        chosen, chosen_file = profile, file
      end
    end
  end

  local result = table.deepcopy(M.DEFAULTS)
  if chosen then
    for key in pairs(KNOWN) do
      -- only_with_mods only picks the profile; it isn't a setting.
      if key ~= "only_with_mods" and chosen[key] ~= nil then
        result[key] = table.deepcopy(chosen[key])
      end
    end
    result.name = chosen_file
  end
  return result
end

--- Turns { { name, amount }, ... } into item ingredients, skipping items
--- that don't exist.
function M.item_list(entries, what)
  local out = {}
  for _, entry in pairs(entries or {}) do
    local name, amount = entry[1], entry[2]
    if data.raw.item[name] then
      out[#out + 1] = { type = "item", name = name, amount = amount }
    else
      log("[pallets] " .. what .. ": item '" .. tostring(name) .. "' doesn't exist, skipped")
    end
  end
  return out
end

--- Turns the profile's unpack_returns into recipe results, skipping items
--- that don't exist. A roll range becomes a shared probability.
function M.unpack_results(entries)
  local out = {}
  for _, entry in pairs(entries or {}) do
    if data.raw.item[entry.name] then
      local result = { type = "item", name = entry.name, amount = entry.amount or 1 }
      if entry.roll then
        result.shared_probability = { min = entry.roll[1], max = entry.roll[2] }
      end
      out[#out + 1] = result
    else
      log("[pallets] unpack_returns: item '" .. tostring(entry.name) .. "' doesn't exist, skipped")
    end
  end
  return out
end

return M
