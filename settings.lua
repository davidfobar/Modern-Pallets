-- Startup settings (Settings > Mod settings > Startup). Changing them needs a
-- game restart, because they change recipes and the pallet's fuel value.

data:extend({
  {
    -- How many full stacks of the item one pallet holds.
    type = "int-setting",
    name = "pallets-stacks-per-pallet",
    setting_type = "startup",
    default_value = 1,
    minimum_value = 1,
    maximum_value = 10,
    order = "a",
  },
  {
    type = "double-setting",
    name = "pallets-pack-seconds",
    setting_type = "startup",
    default_value = 10,
    minimum_value = 0.5,
    maximum_value = 600,
    order = "b",
  },
  {
    type = "double-setting",
    name = "pallets-unpack-seconds",
    setting_type = "startup",
    default_value = 5,
    minimum_value = 0.5,
    maximum_value = 600,
    order = "c",
  },
})
