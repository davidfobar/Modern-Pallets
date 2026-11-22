-- Loads the blacklist files listed under `blacklists` in mod_compat/_index.lua
-- and merges them.
-- All files are treated the same: an item blacklisted by any of them never
-- gets a pallet.

local M = {}

local SECTIONS = { "items", "name_contains", "subgroups", "module_categories" }

local function applies(list)
  local wanted = list.only_with_mods
  if not wanted or #wanted == 0 then return true end
  for _, mod_name in pairs(wanted) do
    if mods[mod_name] then return true end
  end
  return false
end

--- Returns the merged blacklist: sets for items, subgroups and module
--- categories, and a list of name fragments.
function M.load()
  local merged = { items = {}, name_contains = {}, subgroups = {}, module_categories = {}, files = {} }

  for _, file in pairs(require("mod_compat._index").blacklists or {}) do
    local list = require("mod_compat." .. file)
    if type(list) ~= "table" then
      error("[pallets] mod_compat/" .. file .. ".lua must return a table")
    end
    for key in pairs(list) do
      local known = key == "only_with_mods"
      for _, section in pairs(SECTIONS) do
        if key == section then known = true end
      end
      if not known then
        log("[pallets] mod_compat/" .. file .. ".lua: unknown section '" .. tostring(key) .. "' ignored")
      end
    end

    if applies(list) then
      merged.files[#merged.files + 1] = file
      for _, name in pairs(list.items or {}) do merged.items[name] = true end
      for _, text in pairs(list.name_contains or {}) do
        merged.name_contains[#merged.name_contains + 1] = text
      end
      for _, name in pairs(list.subgroups or {}) do merged.subgroups[name] = true end
      for _, name in pairs(list.module_categories or {}) do merged.module_categories[name] = true end
    end
  end

  return merged
end

--- True if the blacklist blocks this item.
function M.blocks(blacklist, item, item_type)
  if blacklist.items[item.name] then return true end
  if item.subgroup and blacklist.subgroups[item.subgroup] then return true end
  if item_type == "module" and item.category and blacklist.module_categories[item.category] then
    return true
  end
  for _, text in pairs(blacklist.name_contains) do
    if item.name:find(text, 1, true) then return true end
  end
  return false
end

return M
