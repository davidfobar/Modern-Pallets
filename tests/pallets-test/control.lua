-- Behaviour tests for the pallet machine. Logs "[PT] PASS <name>" or
-- "[PT] FAIL <name>: <details>", then "[PT] DONE pass=N fail=M".
--
-- run_tests.sh creates the map with this mod disabled, then enables it and
-- runs --benchmark, so on_init runs in the benchmark process.
--
-- Not covered (need a real player): the mode switch GUI, rotating by hand.

local PACKER = "pallet-machine"
local UNPACKER = "pallet-machine-unpacker"
local POWER = "pallet-machine-power"
local ITEM = "iron-plate"
local FILLED = "pallet-of-" .. ITEM

local START = 130 -- after Py's tick-60 recipe reset (see on_nth_tick below)
local DONE_AT = 2700

local function log2(s) log("[PT] " .. s) end

local function check(name, ok, details)
  storage.results = storage.results or { pass = 0, fail = 0 }
  if ok then
    storage.results.pass = storage.results.pass + 1
    log2("PASS " .. name .. (details ~= nil and (" (" .. tostring(details) .. ")") or ""))
  else
    storage.results.fail = storage.results.fail + 1
    log2("FAIL " .. name .. ": " .. tostring(details))
  end
end

local function surface() return game.surfaces[1] end

local function pack_amount()
  return prototypes.recipe["pallet-pack-" .. ITEM].ingredients[1].amount
end

local function ground_items(area)
  local counts = {}
  for _, e in pairs(surface().find_entities_filtered({ area = area, type = "item-entity" })) do
    counts[e.stack.name] = (counts[e.stack.name] or 0) + e.stack.count
  end
  return counts
end

local function make(name, position, direction)
  local e = surface().create_entity({
    name = name, position = position, direction = direction, force = "player", raise_built = true,
  })
  assert(e, "could not create " .. name .. " at " .. serpent.line(position))
  return e
end

-- Substation plus an unlimited power source, west of a machine at x = cx.
local function power_at(cx)
  make("substation", { cx - 3, 0 })
  local eei = make("electric-energy-interface", { cx - 3, 3 })
  eei.power_production = 1e9
  eei.electric_buffer_size = 1e10
end

local function prepare_area()
  local s = surface()
  local area = { { -20, -20 }, { 170, 20 } }
  for _, e in pairs(s.find_entities_filtered({ area = area })) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end
  local tiles = {}
  for x = -20, 169 do
    for y = -20, 19 do tiles[#tiles + 1] = { name = "lab-white", position = { x, y } } end
  end
  s.set_tiles(tiles)
  s.destroy_decoratives({ area = area })
end

---------------------------------------------------------------------------
-- Research (on_init, before Py's tick-60 reset)
---------------------------------------------------------------------------

local function test_research()
  local force = game.forces.player
  local tech = force.technologies["pallets"]
  check("tech exists", tech ~= nil)
  if not tech then return end
  check("pallet recipe locked before research", not force.recipes["pallet"].enabled)
  tech.researched = true
  local visible = { "pallet", "pallet-deconstruction", PACKER }
  local missing = {}
  for _, r in pairs(visible) do
    if not force.recipes[r].enabled then missing[#missing + 1] = r end
  end
  check("research unlocks visible recipes", #missing == 0, table.concat(missing, ","))

  local total, enabled = 0, 0
  for name, recipe in pairs(force.recipes) do
    if name:find("^pallet%-pack%-") or name:find("^pallet%-unpack%-") then
      total = total + 1
      if recipe.enabled then enabled = enabled + 1 end
    end
  end
  check("research unlocks every pack/unpack recipe", total > 0 and total == enabled, enabled .. "/" .. total)

  local cats = prototypes.entity["character"].crafting_categories
  check("character can't pack or unpack", not cats["pallet-pack"] and not cats["pallet-unpack"])
end

---------------------------------------------------------------------------
-- Scenes
---------------------------------------------------------------------------

-- A: packing fills several output slots (the wagon buffer).
local A = 0
local function setup_pack()
  power_at(A)
  local m = make(PACKER, { A + 0.5, 0 })
  m.get_inventory(defines.inventory.fuel).insert({ name = "pallet", count = 10 })
  storage.pack = m
end
local function feed_pack()
  local m = storage.pack
  if m and m.valid then
    local input = m.get_inventory(defines.inventory.crafter_input)
    local missing = pack_amount() - input.get_item_count(ITEM)
    if missing > 0 then input.insert({ name = ITEM, count = missing }) end
  end
end
local function check_pack()
  local m = storage.pack
  local output = m.get_inventory(defines.inventory.crafter_output)
  local filled, slots = output.get_item_count(FILLED), 0
  for i = 1, #output do
    if output[i].valid_for_read then slots = slots + 1 end
  end
  check("packer is powered", not m.disabled_by_script and m.custom_status == nil)
  check("packer output slots = filled pallets per wagon", #output == prototypes.entity["cargo-wagon"].get_inventory_size(defines.inventory.cargo_wagon), #output)
  check("packer packs several pallets (output shifting)", filled >= 3 and slots == filled,
    "filled=" .. filled .. " slots=" .. slots)
  check("packer burns one pallet per pallet packed",
    m.get_inventory(defines.inventory.fuel).get_item_count("pallet") + filled + (m.burner.currently_burning and 1 or 0) == 10,
    "fuel left=" .. m.get_inventory(defines.inventory.fuel).get_item_count("pallet"))
end

-- B: without power the packer is switched off and says so.
local B = 150
local function setup_nopower()
  local m = make(PACKER, { B + 0.5, 0 })
  m.get_inventory(defines.inventory.fuel).insert({ name = "pallet", count = 5 })
  m.get_inventory(defines.inventory.crafter_input).insert({ name = ITEM, count = pack_amount() })
  storage.nopower = m
end
local function check_nopower()
  local m = storage.nopower
  check("unpowered packer is disabled", m.disabled_by_script)
  check("unpowered packer shows No power",
    m.custom_status and m.custom_status.label and m.custom_status.label[1] == "pallets-gui.no-power",
    serpent.line(m.custom_status))
  check("unpowered packer makes nothing", m.get_inventory(defines.inventory.crafter_output).is_empty())
  check("packer has its power entity", surface().find_entity(POWER, m.position) ~= nil)
end

-- C: unpacking, fed by an inserter that can overload the input slot.
local C = 30
local function setup_unpack()
  power_at(C)
  local m = make(UNPACKER, { C + 0.5, 0 })
  local chest = make("infinity-chest", { C + 3.5, 0.5 })
  chest.set_infinity_container_filter(1, { index = 1, name = FILLED, count = 10, mode = "exactly" })
  local inserter
  for _, dir in pairs({ defines.direction.east, defines.direction.west, defines.direction.north, defines.direction.south }) do
    inserter = make("fast-inserter", { C + 2.5, 0.5 }, dir)
    if inserter.drop_position.x < inserter.position.x then break end
    inserter.destroy()
    inserter = nil
  end
  check("found inserter direction", inserter ~= nil)
  storage.unpack = { machine = m, max_input = 0, items = {} }
end
local function drain_unpack()
  local u = storage.unpack
  if not (u and u.machine.valid) then return end
  local input = u.machine.get_inventory(defines.inventory.crafter_input).get_item_count(FILLED)
  if input > u.max_input then u.max_input = input end
  local output = u.machine.get_inventory(defines.inventory.crafter_output)
  for _, item in pairs(output.get_contents()) do
    u.items[item.name] = (u.items[item.name] or 0) + item.count
  end
  output.clear()
end
local function check_unpack()
  local u = storage.unpack
  local count = pack_amount()
  local goods = u.items[ITEM] or 0
  local unpacks = goods / count
  check("unpacker unpacks", unpacks >= 3 and unpacks == math.floor(unpacks), "goods=" .. goods)
  check("unpacker input takes a wagon load (overload)", u.max_input >= 5, "max input=" .. u.max_input)
  -- Extras: each unpack gives exactly one of the extra results.
  local extras = 0
  for _, r in pairs(prototypes.recipe["pallet-unpack-" .. ITEM].products) do
    if r.name ~= ITEM then extras = extras + (u.items[r.name] or 0) / r.amount end
  end
  check("unpacker returns one extra per unpack", extras == unpacks, serpent.line(u.items))
end

-- D: mode swap through the remote interface hands contents back.
local D = 60
local function setup_swap()
  power_at(D)
  local m = make(PACKER, { D + 0.5, 0 })
  m.get_inventory(defines.inventory.fuel).insert({ name = "pallet", count = 5 })
  m.get_inventory(defines.inventory.crafter_input).insert({ name = ITEM, count = 10 })
  local position = m.position
  local same = remote.call("modern-pallets", "set_mode", m, "pack")
  check("set_mode to the current mode keeps the entity", same == m)
  local u = remote.call("modern-pallets", "set_mode", m, "unpack")
  check("swap to unpack", u and u.valid and u.name == UNPACKER and not m.valid)
  local items = ground_items({ { D - 3, -5 }, { D + 4, 5 } })
  check("swap spills contents without a player", items[ITEM] == 10 and items["pallet"] == 5, serpent.line(items))
  storage.swap = { machine = u, position = position }
end
local function check_swap_unpacker()
  local s = storage.swap
  check("power entity removed after swap to unpack", surface().find_entity(POWER, s.position) == nil)
  local p = remote.call("modern-pallets", "set_mode", s.machine, "pack")
  check("swap back to pack", p and p.valid and p.name == PACKER)
  s.machine = p
end
local function check_swap_packer()
  local s = storage.swap
  check("power entity back after swap to pack", surface().find_entity(POWER, s.position) ~= nil)
  check("swapped packer gets powered", not s.machine.disabled_by_script)
end

-- E: the power entity faces the machine's way and goes when it does.
local E = 90
local function setup_direction()
  power_at(E - 3) -- facing east the machine spans E-3 .. E+3
  storage.dir = make(PACKER, { E, 0.5 }, defines.direction.east)
end
local function check_direction()
  local m = storage.dir
  local power = surface().find_entity(POWER, m.position)
  check("power entity faces the machine's way", power and power.direction == defines.direction.east,
    power and power.direction)
  storage.dir_position = m.position
  m.destroy({ raise_destroy = true })
end
local function check_destroyed()
  check("power entity removed with the machine", surface().find_entity(POWER, storage.dir_position) == nil)
end

-- F: pallet deconstruction runs in an ordinary assembler.
local F = 120
local function setup_decon()
  power_at(F)
  local names = {}
  for name, p in pairs(prototypes.get_entity_filtered({ { filter = "type", type = "assembling-machine" } })) do
    if p.crafting_categories["crafting"] and not p.hidden and p.electric_energy_source_prototype then
      names[#names + 1] = name
    end
  end
  table.sort(names)
  check("found an assembler", #names > 0)
  local a = make(names[1], { F + 0.5, 0.5 })
  a.set_recipe("pallet-deconstruction")
  a.get_inventory(defines.inventory.crafter_input).insert({ name = "pallet", count = 3 })
  storage.decon = a
end
local function check_decon()
  local output = storage.decon.get_inventory(defines.inventory.crafter_output)
  local ok = true
  for _, ingredient in pairs(prototypes.recipe["pallet"].ingredients) do
    if output.get_item_count(ingredient.name) ~= ingredient.amount * 3 then ok = false end
  end
  check("deconstruction returns the pallet's ingredients", ok, serpent.line(output.get_contents()))
end

---------------------------------------------------------------------------
-- Schedule
---------------------------------------------------------------------------

local SCHEDULE = {
  [START] = { setup_pack, setup_nopower, setup_unpack, setup_swap, setup_direction, setup_decon },
  [START + 2] = check_direction,
  [START + 5] = check_swap_unpacker,
  [START + 10] = check_destroyed,
  [START + 120] = check_swap_packer,
  [START + 600] = check_nopower,
  [START + 1200] = check_decon,
  [START + 1800] = check_unpack,
  [START + 2400] = check_pack,
  [DONE_AT] = function()
    log2("DONE pass=" .. storage.results.pass .. " fail=" .. storage.results.fail)
  end,
}

script.on_init(function()
  storage.start = game.tick
  log2("start tick " .. game.tick)
  test_research()
  prepare_area()
end)

-- Py disables recipes again around tick 60; furnaces only accept the
-- ingredients of enabled recipes.
script.on_nth_tick(60, function()
  game.forces.player.enable_all_recipes()
end)

script.on_event(defines.events.on_tick, function(event)
  if not storage.start then return end
  local t = event.tick - storage.start
  feed_pack()
  drain_unpack()
  local steps = SCHEDULE[t]
  if type(steps) == "function" then steps = { steps } end
  for _, step in pairs(steps or {}) do
    local ok, err = pcall(step)
    if not ok then check("tick " .. t, false, err) end
  end
end)
