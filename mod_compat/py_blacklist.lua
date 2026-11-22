-- Pyanodons blacklist: creatures can't be palletized.
--
-- Every section is optional. Remove a line to allow those items again, or add
-- lines to block more. Names that don't exist in the game are simply ignored.

return {
  -- Only apply this list when at least one of these mods is active.
  -- Leave it out (or empty) to apply the list always.
  only_with_mods = { "pyalienlife" },

  -- Exact item names.
  items = {
  },

  -- Any item whose name contains one of these pieces of text. Plain text,
  -- not patterns: "-pup" matches "auog-pup" and "auog-pup-mk02".
  name_contains = {
    "caged",   -- caged creatures and their parts: caged-auog, blood-caged-auog, ...
    "-pup",    -- young creatures
    "-cub",
    "-egg",    -- eggs and egg nests
    "cocoon",
  },

  -- Every item in these item subgroups.
  subgroups = {
  },

  -- Every module item in these module categories. Pyanodons farm animals are
  -- modules whose category is the animal's name, so this blocks the live
  -- creatures and their mk02-mk04 versions.
  module_categories = {
    "antelope",
    "arqad",
    "arthurian",
    "auog",
    "cottongut",
    "dhilmos",
    "digosaurus", -- digosaurus, thikat and work-o-dile, plus their turd versions
    "dingrits",
    "fish",
    "kmauts",
    "korlex",
    "mukmoux",
    "numal",
    "phadai",
    "phagnot",
    "scrondrix",
    "simik",
    "sponge",
    "trits",
    "ulric",
    "vonix",
    "vrauks",
    "xeno",
    "xyhiphoe",
    "zipir",
    "zungror",

    -- Plants and fungi also go in farm module slots. They're not creatures,
    -- so they stay palletizable; uncomment any you want blocked too.
    -- "arum", "bhoddos", "cridren", "fawogae", "grod", "guar", "kicalk",
    -- "moondrop", "moss", "navens", "ralesia", "rennea", "sap-mk01",
    -- "sap-mk02", "sap-mk03", "sap-mk04", "seaweed", "tree", "tuuphra",
    -- "yaedols", "yotoi",
  },
}
