local PALLET_ICON = "__pallets__/graphics/icons/pallet.png"

data:extend({
  -- Only the packing machine gets this category (see data-final-fixes.lua).
  -- The character never has it, so packing/unpacking can't be done by hand.
  {
    type = "recipe-category",
    name = "pallet-packing",
  },

  -- "Pallets" crafting tab
  {
    type = "item-group",
    name = "pallets",
    order = "zz",
    icon = PALLET_ICON,
    icon_size = 64,
  },
  {
    type = "item-subgroup",
    name = "pallets-empty",
    group = "pallets",
    order = "a",
  },
  {
    type = "item-subgroup",
    name = "pallets-packing",
    group = "pallets",
    order = "b",
  },
  {
    type = "item-subgroup",
    name = "pallets-unpacking",
    group = "pallets",
    order = "c",
  },

  -- Empty pallet
  {
    type = "item",
    name = "pallet",
    icon = PALLET_ICON,
    icon_size = 64,
    subgroup = "pallets-empty",
    order = "a[pallet]",
    stack_size = 10,
  },
  {
    type = "recipe",
    name = "pallet",
    categories = { "crafting" },
    energy_required = 0.5,
    enabled = false, -- unlocked with the packing machine (data-final-fixes.lua)
    ingredients = {
      -- Swapped to treated-wood in data-final-fixes.lua when it exists.
      { type = "item", name = "wood", amount = 5 },
    },
    results = {
      { type = "item", name = "pallet", amount = 1 },
    },
  },
})
