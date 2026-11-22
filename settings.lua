-- Startup settings (Settings > Mod settings > Startup). Changing them needs a
-- game restart, because they change recipes and the pallet's fuel value.

data:extend({
  {
    type = "double-setting",
    name = "pallets-pack-seconds",
    setting_type = "startup",
    default_value = 10,
    minimum_value = 0.5,
    maximum_value = 600,
    order = "a",
  },
  {
    type = "double-setting",
    name = "pallets-unpack-seconds",
    setting_type = "startup",
    default_value = 5,
    minimum_value = 0.5,
    maximum_value = 600,
    order = "b",
  },
})
