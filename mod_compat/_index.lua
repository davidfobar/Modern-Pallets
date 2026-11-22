-- Files in this folder, by kind. Factorio's Lua can't list the files in a
-- folder by itself, so every file has to be named here (without ".lua").
--
-- blacklists: every one that applies is used. Anything any of them blocks
--             never gets a pallet. Copy py_blacklist.lua to start a new one.
-- profiles:   change how pallets work for a mod set (packing machine, pallet
--             recipe, unpack returns, unlock). Only one profile is used: the
--             first one here whose only_with_mods matches. With none, the
--             vanilla defaults in lib/profile.lua apply. Copy py_profile.lua
--             to start a new one.

return {
  blacklists = {
    "py_blacklist",
  },
  profiles = {
    "py_profile",
  },
}
