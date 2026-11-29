-- Prototype fingerprint: every prototype whose name starts with "pallet",
-- flattened to one "[FP] type/name.path = value" line per leaf, plus the
-- character's crafting categories (pallets must never be handcrafted).
-- Runs after pallets' data-final-fixes (this mod depends on it).
-- run_tests.sh sorts the lines and diffs them against tests/reference/.

local out = {}

local function value_str(v)
  if type(v) == "string" then return string.format("%q", v) end
  return tostring(v)
end

local function sorted_keys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    if type(a) == type(b) then return a < b end
    return type(a) == "number"
  end)
  return keys
end

local function flatten(prefix, v)
  if type(v) ~= "table" then
    out[#out + 1] = "[FP] " .. prefix .. " = " .. value_str(v)
    return
  end
  local keys = sorted_keys(v)
  if #keys == 0 then
    out[#out + 1] = "[FP] " .. prefix .. " = {}"
    return
  end
  for _, k in pairs(keys) do
    local part = type(k) == "number" and ("[" .. k .. "]") or ("." .. k)
    flatten(prefix .. part, v[k])
  end
end

for type_name, group in pairs(data.raw) do
  for name, proto in pairs(group) do
    if name:find("^pallet") then flatten(type_name .. "/" .. name, proto) end
  end
end
flatten("character/character.crafting_categories", data.raw.character.character.crafting_categories)

-- One log call per chunk keeps the log manageable.
for i = 1, #out, 2000 do
  log("\n" .. table.concat(out, "\n", i, math.min(i + 1999, #out)))
end
log("[FP-DONE] " .. #out .. " lines")
