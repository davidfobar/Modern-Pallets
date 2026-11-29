-- Pyanodons profile: how pallets work when Pyanodons is installed.
--
-- Any setting left out falls back to the vanilla default in lib/profile.lua.
-- Item and machine names that don't exist in the game are skipped.

return {
  -- Use this profile when at least one of these mods is active.
  only_with_mods = { "pycoalprocessing" },

  -- What one empty pallet is made from: { item name, amount }.
  pallet_ingredients = {
    { "treated-wood", 5 },
  },

  -- Which machine packs and unpacks.
  --   type = "assembler":      an existing assembling machine, with a recipe
  --                            set per item. Needs `machine = "<name>"`.
  --   type = "pallet_machine": the dedicated pallet machine. It needs no
  --                            recipe set, burns empty pallets as fuel while
  --                            packing, and needs electricity.
  packing = {
    type = "pallet_machine",
    -- Furnace the pallet machine borrows its icon, sounds, health and
    -- remnants from (first that exists). Its size and graphics are the
    -- pallet machine's own.
    graphics_from = { "barrel-machine-mk01", "electric-furnace" },
    -- What the pallet machine is built from: { item name, amount }.
    recipe = {
      { "steel-plate", 10 },
      { "iron-gear-wheel", 10 },
      { "electronic-circuit", 4 },
      { "treated-wood", 20 },
    },
  },

  -- The "Pallets" technology: right after Logistic science, costed like the
  -- other technologies there (Toolbelt, Research speed 1).
  research = {
    prerequisites = { "logistic-science-pack" },
    count = 160,
    time = 60,
    ingredients = {
      { "logistic-science-pack", 1 },
      { "py-science-pack-1", 2 },
      { "automation-science-pack", 3 },
    },
  },

  -- What comes back on top of the goods when a pallet is unpacked:
  -- { name, amount, roll = { from, to } }. Each unpack makes one random roll
  -- between 0 and 1; an entry is given when the roll lands in its range.
  -- Entries without a roll always come back.
  unpack_returns = {
    { name = "pallet", amount = 1, roll = { 0, 0.5 } },
    { name = "wood", amount = 2, roll = { 0.5, 1 } },
  },
}
