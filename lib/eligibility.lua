-- Rules for which items get a pallet. Mod-specific exclusions live in the
-- blacklist files in mod_compat/ (see lib/blacklist.lua).

local blacklist = require("lib.blacklist")

local M = {}

-- Item types that are scanned. "tool" (science packs) is deliberately absent.
local ITEM_TYPES = { "item", "ammo", "capsule", "module", "repair-tool" }

-- stacks x stack_size must fit in a recipe amount (uint16).
local MAX_RECIPE_AMOUNT = 65535

local function has_flag(flags, flag)
  for _, f in pairs(flags or {}) do
    if f == flag then
      return true
    end
  end
  return false
end

-- Items only carry a subgroup; the group comes from the subgroup.
-- An item without a subgroup lands in the "other" subgroup/group.
local function group_of(item)
  local subgroup = data.raw["item-subgroup"][item.subgroup or "other"]
  return subgroup and subgroup.group or "other"
end

-- Everything any lab accepts counts as a science pack.
local function collect_lab_inputs()
  local inputs = {}
  for _, lab in pairs(data.raw.lab or {}) do
    for _, name in pairs(lab.inputs or {}) do
      inputs[name] = true
    end
  end
  return inputs
end

-- place_result and friends default to "" in the prototype API.
local function is_set(value)
  return value ~= nil and value ~= ""
end

local function spoils(item)
  return (item.spoil_ticks or 0) > 0
    or item.spoil_result ~= nil
    or item.spoil_to_trigger_result ~= nil
end

local function excluded_name(name)
  return name == "pallet"
    or name:find("^pallet%-of%-") ~= nil
end

--- Returns a sorted list of item prototypes that should get a pallet holding
--- `stacks` full stacks.
function M.eligible_items(stacks)
  local lab_inputs = collect_lab_inputs()
  local blocked = blacklist.load()
  local blocked_count = 0
  local result = {}

  for _, item_type in pairs(ITEM_TYPES) do
    for name, item in pairs(data.raw[item_type] or {}) do
      local stack_size = item.stack_size or 1
      local eligible = not lab_inputs[name]
        and not item.hidden
        and not item.parameter
        and group_of(item) ~= "other"
        and not has_flag(item.flags, "not-stackable")
        and stack_size > 1
        and not is_set(item.place_result)
        and not is_set(item.place_as_equipment_result)
        and not spoils(item)
        and (item.icon ~= nil or item.icons ~= nil)
        and not excluded_name(name)
        and stacks * stack_size <= MAX_RECIPE_AMOUNT

      if eligible and blacklist.blocks(blocked, item, item_type) then
        eligible = false
        blocked_count = blocked_count + 1
      end

      if eligible then
        result[#result + 1] = item
      end
    end
  end

  log("[pallets] blacklists applied: " .. (#blocked.files > 0 and table.concat(blocked.files, ", ") or "none")
    .. "; " .. blocked_count .. " otherwise-eligible items blocked")

  table.sort(result, function(a, b) return a.name < b.name end)
  return result
end

return M
