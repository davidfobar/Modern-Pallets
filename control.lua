-- Mode switch and pack-mode electricity for the dedicated pallet machine
-- (only present when the active profile uses it; otherwise this does nothing
-- and registers no events).
--
-- The machine is two furnace prototypes (pack / unpack) that look identical.
-- A switch anchored to the furnace window swaps one for the other in place.
-- Contents can't carry over (the modes accept different items), so everything
-- in the machine, plus the ingredients of an unfinished craft, goes to the
-- player like mining would. Fuel that is already burning is lost, as when
-- mining any burner machine.

local constants = require("lib.constants")

local PACKER = constants.PACKER
local UNPACKER = constants.UNPACKER
local OTHER = { [PACKER] = UNPACKER, [UNPACKER] = PACKER }

local FRAME = "pallets_mode_frame"
local SWITCH = "pallets_mode_switch"

-- Without the pallet machine (the active profile packs in an assembler),
-- there is nothing for this script to do.
if not prototypes.entity[PACKER] then return end

---------------------------------------------------------------------------
-- Pack-mode electricity
--
-- The packer burns empty pallets as fuel, and an entity has only one energy
-- source, so its electricity need comes from a hidden electric consumer on
-- the same spot. Every CHECK_TICKS the consumer's buffer is checked: without
-- power the packer is switched off and shows "No power".
--
-- The draw is flat: 100kW whenever the packer is switched on, working or not,
-- and nothing while it's off. It's only written when the packer switches on or
-- off, so a check costs a few reads per packer and no writes.
--
-- Output buffer: the packer has one output slot per filled pallet in a cargo
-- wagon, so it can pack between trains and then fill a wagon. But a crafting
-- machine only puts a product into its first output slot and stops once that
-- holds a full stack, which for a filled pallet (stack size 1) is one pallet.
-- So the same check moves a finished pallet out of the first slot into an
-- empty one, and the packer carries on until every slot is full. Inserters
-- take from all the slots.
---------------------------------------------------------------------------

local POWER = constants.POWER
local CHECK_TICKS = 10
local WORK_J = constants.ENERGY_WATTS / 60 -- joules per tick while switched on
local BUFFER_J = WORK_J * CHECK_TICKS * 2
local POWERED_J = WORK_J * CHECK_TICKS -- at least half full counts as powered

local NO_POWER_STATUS = {
  diode = defines.entity_status_diode.red,
  label = { "pallets-gui.no-power" },
}

local function tracked()
  storage.machines = storage.machines or {}
  return storage.machines
end

-- The consumer has the machine's footprint, so it must face the same way.
local function create_power(machine)
  local power = machine.surface.find_entity(POWER, machine.position)
  if not (power and power.valid) then
    power = machine.surface.create_entity({
      name = POWER,
      position = machine.position,
      direction = machine.direction,
      force = machine.force,
      create_build_effect_smoke = false,
    })
  elseif power.direction ~= machine.direction then
    power.direction = machine.direction
  end
  power.destructible = false
  power.electric_buffer_size = BUFFER_J
  power.power_usage = machine.disabled_by_script and 0 or WORK_J
  return power
end

-- Starts tracking a pack-mode machine (safe to call twice).
local function attach_power(machine)
  if not (machine and machine.valid and machine.name == PACKER) then return end
  local registration = script.register_on_object_destroyed(machine)
  local machines = tracked()
  if machines[registration] and machines[registration].power.valid then return end
  -- Off (and drawing nothing) until the first check sees power.
  machine.disabled_by_script = true
  machine.custom_status = NO_POWER_STATUS
  machines[registration] = { machine = machine, power = create_power(machine) }
end

local function update_power(machine, power)
  if power.energy >= POWERED_J then
    if machine.disabled_by_script then
      machine.disabled_by_script = false
      machine.custom_status = nil
      power.power_usage = WORK_J
    end
  elseif not machine.disabled_by_script then
    machine.disabled_by_script = true
    machine.custom_status = NO_POWER_STATUS
    power.power_usage = 0
  end
end

-- Frees the first output slot by moving its pallet to an empty slot, if any.
local function shift_output(machine)
  local output = machine.get_inventory(defines.inventory.crafter_output)
  local first = output[1]
  if not first.valid_for_read then return end
  local empty = output.find_empty_stack()
  if empty then empty.swap_stack(first) end
end

script.on_nth_tick(CHECK_TICKS, function()
  local machines = tracked()
  for registration, record in pairs(machines) do
    if not record.machine.valid then
      if record.power.valid then record.power.destroy() end
      machines[registration] = nil
    else
      if not record.power.valid then record.power = create_power(record.machine) end
      update_power(record.machine, record.power)
      shift_output(record.machine)
    end
  end
end)

script.on_event(defines.events.on_object_destroyed, function(event)
  local machines = tracked()
  local record = machines[event.registration_number]
  if record then
    if record.power.valid then record.power.destroy() end
    machines[event.registration_number] = nil
  end
end)

local function on_built(event)
  attach_power(event.entity or event.destination)
end

-- Rotating or flipping a packer turns its footprint; turn the consumer with it.
local function on_turned(event)
  local machine = event.entity
  if not (machine and machine.valid and machine.name == PACKER) then return end
  local record = tracked()[script.register_on_object_destroyed(machine)]
  if record and record.power.valid then
    record.power.direction = machine.direction
  else
    attach_power(machine)
  end
end
script.on_event(defines.events.on_player_rotated_entity, on_turned)
script.on_event(defines.events.on_player_flipped_entity, on_turned)

local BUILT_FILTER = { { filter = "name", name = PACKER } }
for _, id in pairs({
  defines.events.on_built_entity,
  defines.events.on_robot_built_entity,
  defines.events.on_space_platform_built_entity,
  defines.events.script_raised_built,
  defines.events.script_raised_revive,
  defines.events.on_entity_cloned,
}) do
  script.on_event(id, on_built, BUILT_FILTER)
end

-- Rebuilds tracking from the map: attaches power to every packer and removes
-- hidden consumers that no longer have a packer on their spot.
local function rescan()
  storage.machines = {}
  for _, surface in pairs(game.surfaces) do
    for _, power in pairs(surface.find_entities_filtered({ name = POWER })) do
      if not surface.find_entity(PACKER, power.position) then power.destroy() end
    end
    for _, machine in pairs(surface.find_entities_filtered({ name = PACKER })) do
      attach_power(machine)
    end
  end
end

script.on_init(rescan)
script.on_configuration_changed(rescan)

local function is_pallet_machine(object)
  return object ~= nil
    and object.object_name == "LuaEntity"
    and object.valid
    and OTHER[object.name] ~= nil
end

-- Gives items to the player; whatever doesn't fit is spilled at the machine.
local function hand_back(items, player, surface, position, force)
  for _, item in pairs(items) do
    local inserted = 0
    if player and player.valid then
      inserted = player.insert(item)
    end
    if inserted < item.count then
      surface.spill_item_stack({
        position = position,
        stack = { name = item.name, count = item.count - inserted, quality = item.quality },
        enable_looted = true,
        force = force,
        allow_belts = false,
      })
    end
  end
end

--- Replaces a pallet machine with its other mode. Returns the new entity, or
--- nil if the swap isn't possible (the old machine is left untouched).
local function swap(entity, player)
  local target = OTHER[entity.name]
  local surface, position, force = entity.surface, entity.position, entity.force
  local direction = entity.direction

  if not surface.can_fast_replace({ name = target, position = position, direction = direction, force = force }) then
    return nil
  end

  local items = {}

  -- Refund an unfinished craft, as mining the machine would.
  if entity.is_crafting() then
    local recipe, quality = entity.get_recipe()
    if recipe then
      for _, ingredient in pairs(recipe.ingredients) do
        if ingredient.type == "item" then
          items[#items + 1] = {
            name = ingredient.name,
            count = ingredient.amount,
            quality = quality and quality.name or "normal",
          }
        end
      end
    end
  end

  for _, inventory_id in pairs({ defines.inventory.crafter_input, defines.inventory.crafter_output, defines.inventory.fuel }) do
    local inventory = entity.get_inventory(inventory_id)
    if inventory then
      for i = 1, #inventory do
        local stack = inventory[i]
        if stack.valid_for_read then
          items[#items + 1] = { name = stack.name, count = stack.count, quality = stack.quality.name }
        end
      end
      inventory.clear()
    end
  end

  script.raise_script_destroy({ entity = entity })

  -- With no player and spill = false, the engine deletes the old machine's
  -- item instead of handing out a free one; everything else was emptied above.
  local new_entity = surface.create_entity({
    name = target,
    position = position,
    direction = direction,
    mirror = entity.mirroring,
    quality = entity.quality,
    force = force,
    fast_replace = true,
    spill = false,
    raise_built = true,
  })

  hand_back(items, player, surface, position, force)
  return new_entity
end

---------------------------------------------------------------------------
-- GUI
---------------------------------------------------------------------------

-- One frame per player, anchored to the furnace window and shown only for
-- pallet machines. Created on first use.
local function get_frame(player)
  local frame = player.gui.relative[FRAME]
  if frame then return frame end

  frame = player.gui.relative.add({
    type = "frame",
    name = FRAME,
    caption = { "pallets-gui.title" },
    direction = "vertical",
    anchor = {
      gui = defines.relative_gui_type.furnace_gui,
      position = defines.relative_gui_position.right,
      names = { PACKER, UNPACKER },
    },
  })
  local inner = frame.add({ type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" })
  inner.add({
    type = "switch",
    name = SWITCH,
    left_label_caption = { "pallets-gui.pack" },
    left_label_tooltip = { "pallets-gui.pack-tooltip" },
    right_label_caption = { "pallets-gui.unpack" },
    right_label_tooltip = { "pallets-gui.unpack-tooltip" },
  })
  return frame
end

local function find_switch(frame)
  for _, child in pairs(frame.children) do
    if child.name == SWITCH then return child end
    local found = find_switch(child)
    if found then return found end
  end
end

local function sync_switch(player, entity)
  local switch = find_switch(get_frame(player))
  switch.switch_state = entity.name == PACKER and "left" or "right"
end

script.on_event(defines.events.on_gui_opened, function(event)
  if is_pallet_machine(event.entity) then
    -- Safety net for packers placed by a mod without raising a built event.
    attach_power(event.entity)
    sync_switch(game.get_player(event.player_index), event.entity)
  end
end)

script.on_event(defines.events.on_gui_switch_state_changed, function(event)
  local element = event.element
  if not (element and element.valid and element.name == SWITCH) then return end

  local player = game.get_player(event.player_index)
  local entity = player.opened
  if not is_pallet_machine(entity) then return end

  local wanted = element.switch_state == "left" and PACKER or UNPACKER
  if entity.name == wanted then return end

  local new_entity = swap(entity, player)
  if new_entity then
    player.opened = new_entity
    sync_switch(player, new_entity)
  else
    sync_switch(player, entity)
    player.create_local_flying_text({ text = { "pallets-gui.swap-failed" }, create_at_cursor = true })
  end
end)

---------------------------------------------------------------------------
-- Remote interface (used by tests; other mods may use it too)
---------------------------------------------------------------------------

remote.add_interface("pallets", {
  --- mode: "pack" or "unpack". Returns the machine in that mode (possibly the
  --- same entity), or nil if the swap failed.
  set_mode = function(entity, mode, player_index)
    if not is_pallet_machine(entity) then return nil end
    local wanted = mode == "pack" and PACKER or UNPACKER
    if entity.name == wanted then return entity end
    local player = player_index and game.get_player(player_index) or nil
    return swap(entity, player)
  end,
})
