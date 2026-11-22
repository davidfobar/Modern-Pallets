# Pallets mod: implementation plan

This mod adds wooden pallets that pack 2× an item's stack size into a single slot. It targets Factorio 2.1 and supports Pyanodons.

## Requirements

- **Empty pallet:** made from 5 treated wood (Pyanodons) or 5 wood (without Pyanodons, which has no treated wood); stacks to 10. Can be hand-crafted.
- **Filled pallet:** holds 2× the item's stack size. Stacks to 1 in inventories and carries 1 per belt slot.
- **Craft times:** packing takes 10s and unpacking takes 5s in the packing machine by default. Both are startup settings in the game's mod settings menu.
- **No modules:** no module can be inserted into the machine while a packing or unpacking recipe is selected. Beacons are out of scope.
- **Packing machine:** only one machine type can pack or unpack.
  - With Pyanodons: the dedicated **pallet machine** (section 10). It needs no recipe set: it packs whatever goods it's given and unpacks whatever filled pallets it's given. A Pack/Unpack switch in its window picks the mode.
  - Without Pyanodons: `assembling-machine-1` only, with a recipe set per item.
  - Packing and unpacking can't be done by hand.
- **Unpacking returns:**
  - With Pyanodons: each unpack returns exactly one of the following, from a single shared roll: the empty pallet (50%) or 2 wood (50%).
  - Without Pyanodons: the empty pallet always comes back, never wood.
- **Look:** a filled pallet shows the pallet icon with the packed item sitting on top, on belts and in inventories.
- **Crafting tab:** all pallet recipes go in their own "Pallets" tab.
- **Excluded items:** science packs and items that spoil can't be palletized.
- **Which items:** pallets are generated automatically for every eligible item (rules in section 3).

## Background checks

- Installed game: Factorio 2.1.24 with Pyanodons 3.1.x. The Space Age, Quality and Recycler mods are turned off. `enable-all-feature-flags` is on, so the quality, spoiling and space-travel feature flags are active.
- `automated-factory-mk01` is defined in `pycoalprocessing/prototypes/buildings/automated-factory.lua`. It has crafting speed 1 and 1 module slot. Its crafting categories are `crafting`, `crafting-with-fluid` and `advanced-crafting`. pyrawores moves its unlock to the fast-inserter tech.
- Vanilla `assembling-machine-1` has crafting speed 0.5 and no module slots. Pyanodons makes it burn fuel and sets its crafting speed to 1.
- Factorio 2.1 recipes use `categories = {...}`.
- A machine can output a recipe result larger than one stack: in testing, one unpack returned 200 iron plates (stack size 100).
- **Recipe result probabilities in 2.1:** the old `probability` field is gone. Results now use either:
  - `independent_probability`: each result rolls on its own.
  - `shared_probability = {min, max}`: one roll in `[0, 1)` per craft, shared by every result; a result is given when `min <= roll < max`. Results without it default to `{0, 1}`, so they're always given. pyalternativeenergy uses this for its uranium isotope split.
- **Unlock effects in 2.1:** `unlock-recipe` effects accept `hidden = true`, which keeps them out of the tech's effect list.

## 1. File layout

```
pallets/
  info.json            name "pallets", factorio_version "2.1"
  settings.lua         startup settings: packing and unpacking time
  data.lua             empty pallet item and recipe, crafting category, Pallets tab
  data-final-fixes.lua generate the per-item pallets and recipes, assign machines, add unlocks
  lib/eligibility.lua  rules for which items get a pallet
  lib/blacklist.lua    loads and applies the mod_compat blacklists
  lib/profile.lua      vanilla defaults; picks and applies the mod_compat profile (section 11)
  mod_compat/_index.lua        names every blacklist and profile file to load
  mod_compat/py_blacklist.lua  Pyanodons creatures (section 3)
  mod_compat/py_profile.lua    Pyanodons settings (section 11)
  lib/icons.lua        builds the pallet-with-item icon
  lib/machine.lua      dedicated pallet machine prototypes (section 10)
  control.lua          pallet machine mode switch (section 10)
  locale/en/locale.cfg
  graphics/icons/pallet.png   placeholder, 64px with 4 mipmaps
  thumbnail.png
```

`info.json` dependencies:
- `base >= 2.1`
- `? pycoalprocessing`
- `? pypostprocessing`
- `? enable-all-feature-flags`

The optional ones only control load order:
- **After pypostprocessing:** its tech-tree rebuild has finished before we add our unlocks.
- **After enable-all-feature-flags:** the feature flags it turns on are in place before we read spoil data.

## 2. Base content (`data.lua`)

- **Crafting category `pallet-packing`.** The player character doesn't have this category, so nobody can pack or unpack by hand.
- **Item `pallet` (empty pallet):** stack size 10.
- **Recipe `pallet`:** 5 wood → 1 pallet. In data-final-fixes the ingredient is switched to 5 `treated-wood` if that item exists (Pyanodons), after Pyanodons has finished changing recipes. Unpacking still returns plain `wood`. Takes 0.5s, category `crafting`, so it can be hand-crafted or made in any assembler. Starts disabled and unlocks with the tech in section 6.
- **"Pallets" tab:** item group `pallets`, using `pallet.png` as its icon, with three rows (subgroups):
  - `pallets-empty`: the empty pallet and its recipe, then the pallet machine when it's used
  - `pallets-packing`: filled pallets and packing recipes
  - `pallets-unpacking`: unpacking recipes

data-final-fixes sets the empty pallet recipe's subgroup and order (`pallets-empty`, `a[pallet]`) again, because some mods move every existing recipe into other rows in their own data-final-fixes. Pyanodons' "extended recipe signals" setting does this, which had put the empty pallet recipe in a separate row at the bottom of the tab. The pallet machine recipe is `pallets-empty`, `b[pallet-machine]`, so it sits right after it.

## 3. Which items get a pallet (`lib/eligibility.lua`)

Scan these item types in `data.raw`:
- `item`
- `ammo`
- `capsule`
- `module`
- `repair-tool`

The `tool` type (science packs) is not scanned.

Skip an item if any of these apply:
- **Science packs:** it's accepted by any lab, found by collecting `inputs` from every `data.raw.lab`. This also catches Pyanodons science items stored as other item types.
- It's hidden, or its subgroup belongs to the `other` item group. Items only have a `subgroup`, so look up `data.raw["item-subgroup"][item.subgroup].group`; an item with no subgroup counts as `other`. The `parameters` and `spawnables` subgroups are both in `other`, so this one check covers them.
- It has the `not-stackable` flag, or its stack size is 1 or less.
- It places a building (`place_result`) or equipment (`place_as_equipment_result`).
- **It spoils:** `spoil_ticks` is greater than 0, or it has a `spoil_result` or `spoil_to_trigger_result`. With the spoiling flag on, this skips about 100 Pyanodons items.
- It has no `icon` or `icons`.
- It's the empty pallet or a filled pallet (`pallet-of-*`).
- `2 × stack_size` is more than 65,535, the most a recipe can ask for.
- A blacklist file in `mod_compat/` blocks it (below).

**Blacklists (`mod_compat/`).** Each file returns a table with any of these sections, and every file is treated the same way: an item blocked by any of them gets no pallet.
- `only_with_mods`: apply the file only when at least one of these mods is active (left out or empty = always).
- `items`: exact item names.
- `name_contains`: plain text (not Lua patterns) matched anywhere in the item name.
- `subgroups`: every item in these item subgroups.
- `module_categories`: every `module` item in these module categories.

Factorio's Lua can't list a folder's files, so `mod_compat/_index.lua` names each file to load under `blacklists`; adding a list means adding a file and one line there. Unknown section names are logged and ignored; names that don't exist in the game are ignored. Startup logs which lists applied and how many items they blocked.

`py_blacklist.lua` (only with pyalienlife) blocks creatures, live and caged:
- 26 animal module categories (auog, vrauks, xeno, fish, sponge, digosaurus and so on): the live farm creatures and their mk02–mk04 versions.
- Names containing `caged`, `-pup`, `-cub`, `-egg` or `cocoon`: caged creatures and their parts, and young creatures.
- Plant and fungus module categories are listed but commented out, so plants, seeds, spores and the sawblade modules stay palletizable.

In testing it blocked 269 items (107 live creatures, 105 caged, 57 young), leaving 1,809 palletized items, with no non-creature items removed.

## 4. What gets generated per item (`data-final-fixes.lua`)

| Prototype | Details |
|---|---|
| Item `pallet-of-<item>` | Stack size 1. Name reads "Pallet of N× <item>". Subgroup `pallets-packing`; menu order follows the source item (with a fallback when the source has no `order`). |
| Recipe `pallet-pack-<item>` | Without Pyanodons: 1 empty pallet + `2 × stack_size` of the item → 1 filled pallet. With Pyanodons: `2 × stack_size` of the item only, because the pallet machine burns the empty pallet as fuel (section 10). Takes 10s in the packing machine. |
| Recipe `pallet-unpack-<item>` | 1 filled pallet → `2 × stack_size` of the item, plus the extra returns below. Takes 5s in the packing machine. Subgroup `pallets-unpacking`. |

Extra returns from unpacking:
- **With Pyanodons:** one shared roll picks exactly one of these:
  ```lua
  {type = "item", name = "pallet", amount = 1, shared_probability = {min = 0,   max = 0.5}},
  {type = "item", name = "wood",   amount = 2, shared_probability = {min = 0.5, max = 1}},
  ```
  The packed items have no `shared_probability`, so they always come back.
- **Without Pyanodons:** `pallet` ×1 every time, no wood, no probability fields.

**Craft times.** The target times come from two startup settings (`settings.lua`), found in the game under Settings > Mod settings > Startup:
- `pallets-pack-seconds`: default 10, range 0.5–600.
- `pallets-unpack-seconds`: default 5, range 0.5–600.

`energy_required` is set so the real time comes out right on the packing machine, whatever its speed:
`energy_required = target_seconds × machine.crafting_speed`, with `machine.crafting_speed` read in data-final-fixes. With the defaults:
- With Pyanodons (pallet machine, speed 1): 10 for packing, 5 for unpacking.
- Without Pyanodons (vanilla Assembler 1, speed 0.5): 5 for packing, 2.5 for unpacking.

Tested at 20s/8s as well: packs took 1,200 ticks and unpacks 480 in both setups, and the pallet machine still burned one pallet per pack.

The machine's own crafting speed is never changed, so its other recipes aren't affected.

**Production statistics.** Packing and unpacking shouldn't count as consuming or producing the packed item:
- Pack recipe: the item ingredient gets `ignored_by_stats = 2 × stack_size`.
- Unpack recipe: the item result gets `ignored_by_stats = 2 × stack_size`.

The empty pallet and wood returns are still counted.

Settings on every pack and unpack recipe:
- Category: `pallet-packing` without Pyanodons; `pallet-pack` or `pallet-unpack` with Pyanodons.
- `allowed_module_categories = {}`, so no module can be inserted while the recipe is selected.
- `allow_speed`, `allow_productivity`, `allow_consumption`, `allow_pollution` and `allow_quality` are all `false`.
- `allow_decomposition = false`, so "Total raw" in tooltips doesn't route through pallets.
- `auto_recycle = false`.
- `enabled = false` until the tech unlock in section 6.

Because filled pallets have stack size 1, belts carry 1 pallet per slot. Belt stacking only exists in Space Age, which is turned off.

## 5. Which machine packs

Set by the active profile's `packing` setting (section 11).

- **With Pyanodons** (`py_profile`, `type = "pallet_machine"`): the pallet machine (section 10). No assembler or automated factory gets a pallet category.
- **Without Pyanodons** (vanilla default, `type = "assembler"`): add `pallet-packing` to `assembling-machine-1` only. Assembler 2 and 3 don't get it.

The upgrade planner turns Assembler 1 into Assembler 2. That clears a pallet recipe, so the mod description mentions it.

## 6. Unlocks

In `data-final-fixes.lua`, find the tech that unlocks the profile's `unlock_with` machine (default: the packing assembler):
- With Pyanodons: the tech with an `unlock-recipe` effect for `automated-factory-mk01`.
- Without Pyanodons: the tech with an `unlock-recipe` effect for `assembling-machine-1`.

Add these to that tech:
- The empty pallet recipe, and the pallet machine recipe when it's used, visible in the tech's effect list.
- Every pack and unpack recipe, with `hidden = true` on each `unlock-recipe` effect so the tooltip doesn't list about 3,000 entries.

If no such tech is found, enable the recipes from the start.

## 7. Visuals (`lib/icons.lua`)

- **Pallet with item:** build `icons` with `pallet.png` as the base layer. On top, put the source item's icon scaled to about 50% (adjusted for `icon_size`) and shifted up so it sits on the pallet.
  - If the source item uses a multi-layer `icons` table, copy each layer and adjust its scale and offset the same way.
  - A layer with no `scale` defaults to `32 / icon_size`. Fill that in before multiplying, and scale each layer's `shift` by the same factor before adding the offset.
- **Belts:** belts draw items from their icon, so no separate `pictures` sprite is needed.
- **Unpack recipe icon:** pallet, item and a small down-right arrow.
- **Placeholder art:** generate `graphics/icons/pallet.png` with Python/PIL or ImageMagick: a 64px wooden pallet with 4 mipmaps (120×64 image).

## 8. Locale

- `item-name.pallet`: "Pallet"
- `item-name.pallet-of`: "Pallet of __1__× __2__"
- `recipe-name.pallet-pack`: "Palletize __1__× __2__"
- `recipe-name.pallet-unpack`: "Unpack pallet of __1__× __2__"
- `item-group-name.pallets`: "Pallets"

The item name parameter comes from the source item's `localised_name`, or `{"item-name.<name>"}` if it has none.

## 9. Testing

1. **Without Pyanodons:**
   - Only Assembler 1 can pack and unpack; Assembler 2 and 3 can't.
   - The empty pallet can be hand-crafted; packing and unpacking can't.
   - Real times in Assembler 1 are exactly 10s to pack and 5s to unpack.
   - Unpacking always returns the pallet and never wood.
2. **With Pyanodons:**
   - Only the pallet machine packs (pack mode) and unpacks (unpack mode); no assembler or automated factory can.
   - The empty pallet can be hand-crafted; packing and unpacking can't.
   - Real times are exactly 10s to pack and 5s to unpack.
   - Fed only by inserters, the packer burns exactly one empty pallet per pallet packed.
   - A packer with fuel and goods but no electricity does nothing and shows "No power"; once powered it packs. Each packer has exactly one hidden power entity, drawing 100kW while working.
   - Every unpack returns either the pallet or 2 wood, never both and never neither. Over about 200 unpacks, each happens about half the time.
   - Switching mode replaces the machine in place: circuit wires are kept, contents and any unfinished craft's ingredients go to the player, and no extra machine item is created.
3. **Modules:** modules can't be inserted while a pallet recipe is selected.
4. **Excluded items:** no science pack (vanilla or Pyanodons), no spoilable item and nothing blocked by a `mod_compat` blacklist appears in the Pallets tab.
5. **Stack sizes:** filled pallets stack to 1 in inventories and carry 1 per belt slot. Empty pallets stack to 10.
6. **Looks and stats:**
   - Icons look right on belts and in the tab.
   - Helmod shows the 50/50 pallet-or-wood split.
   - Packing and unpacking don't change the production statistics for the packed item.
7. **Tech:** the unlocking tech lists the empty pallet recipe but not the pack and unpack recipes, and researching it still enables them.
8. **Startup:** `factorio-current.log` has no warnings, and startup time is acceptable.

## 10. Pyanodons pallet machine (`lib/machine.lua`, `control.lua`)

**Why two prototypes.** A `furnace` picks its recipe from what is inserted, so no recipe has to be set. That's how the Pyanodons barrel machine works. But a furnace can only pick recipes with a single item ingredient (or one fluid plus one item). Packing needs two items, the empty pallet and the goods, so the empty pallet is supplied as fuel instead.

| Prototype | Details |
|---|---|
| Entity `pallet-machine` (pack mode) | Furnace. Burner energy source whose only fuel category is `pallet-fuel`; 1 fuel slot. 100kW, crafting speed 1, 1 input slot, 1 output slot, no module slots. Category `pallet-pack`. `custom_input_slot_tooltip_key = "pallets-gui.packer-input"`, so hovering the empty input slot shows "Goods to palletize" instead of a list of every packable item. |
| Entity `pallet-machine-unpacker` (unpack mode) | Furnace. Electric, 100kW, crafting speed 1, 1 input slot, 4 output slots, no module slots. Category `pallet-unpack`. `placeable_by` and `minable` both use the `pallet-machine` item, so blueprints, bots and mining all work with the one item. Hidden in Factoriopedia. `custom_input_slot_tooltip_key = "pallets-gui.unpacker-input"`, so hovering the empty input slot shows "Filled pallets" instead of a list of every filled pallet. |
| Item and recipe `pallet-machine` | 10 steel plate, 10 iron gear wheel, 4 electronic circuit, 20 treated wood (any that don't exist are skipped). Category `crafting`, 2s. In the Pallets tab. |
| Empty pallet fuel | `fuel_categories = {"pallet-fuel"}`, `fuel_value = 100kW × packing time` (1MJ at the default 10s), so one pallet burns for exactly one packing craft whatever the setting. No other machine accepts this fuel category. |
| Entity `pallet-machine-power` (hidden) | `electric-energy-interface` with the machine's collision box but an empty collision mask, so any pole that reaches the machine powers it. Not selectable, blueprintable, deconstructable or on the map. Shows as "Pallet machine" in the electric network. Gives pack mode its electricity need (below). |

**Pack mode needs electricity too.** An entity has only one energy source, and pack mode's is the pallet burner, so `control.lua` pairs every pack-mode machine with a hidden `pallet-machine-power` consumer on the same spot. Every 10 ticks it checks the consumer's buffer (40 ticks' worth at 100kW):
- At least half full: the packer runs, and the consumer draws 100kW while the packer is working and 3.3kW when idle.
- Less: the packer is switched off (`disabled_by_script`) with a red "No power" status, and the consumer draws nothing until its buffer refills.

The pair is created on every build event (player, robot, platform, `script_raised_built`/`revive`, clone), when a packer's window is opened (a safety net for mods that place machines silently), and by a rescan in `on_init`/`on_configuration_changed`, which also removes orphaned consumers. `register_on_object_destroyed` removes the consumer however the packer goes away, including a mode switch. Unpack mode is a plain electric furnace and needs none of this.

Both modes reuse the Pyanodons barrel machine's graphics (falling back to the electric furnace), with its fluid boxes removed, and look identical. The entity names tell them apart in tooltips: "Pallet machine" and "Pallet machine (unpacking)".

**Mode switch (`control.lua`).** A frame anchored to the right of the furnace window, shown only for the two pallet machine prototypes, holds a Pack/Unpack switch. Flipping it:
1. Checks `can_fast_replace` for the other mode; if it fails, the switch flips back and a flying text says so.
2. Refunds an unfinished craft's ingredients (as mining would), and empties the input, output and fuel slots. All of it goes to the player; anything that doesn't fit is spilled at the machine. Fuel that is already burning is lost, as when mining any burner machine.
3. Raises `script_raised_destroy` for the old machine, then creates the other mode with `fast_replace = true`, `spill = false`, no player and `raise_built = true`. The engine keeps circuit wires, and because there's no player and `spill = false`, it deletes the old machine's item instead of handing out a free one.
4. Reopens the new machine's window for the player.

A remote interface `pallets.set_mode(entity, "pack" | "unpack", player_index?)` does the same swap; the tests use it.

**Feeding the packer.** Empty pallets should have their own inserter. In testing, a bulk inserter feeding both goods and pallets from one chest deadlocked: it picked up more pallets than the full fuel slot (one stack of 10) could take, held them, and so couldn't bring goods, so the packer never crafted again to free fuel space. A fast inserter with a hand of 3 didn't deadlock in the test but is too slow to keep up. With goods and pallets on separate inserters, the packer ran at exactly 600 ticks per craft. The entity description tells players this.

## 11. Profiles (`lib/profile.lua`, `mod_compat/*_profile.lua`)

Everything mod-specific about how pallets work lives in a profile file in `mod_compat/`, listed under `profiles` in `mod_compat/_index.lua`. The core code (`data.lua`, `data-final-fixes.lua`, `lib/`, `control.lua`) contains no Pyanodons names.

- **Choosing:** the first profile in the index whose `only_with_mods` has an active mod is used. If a later one also matches, it's ignored and startup logs that. With no match, the vanilla defaults apply. Startup logs the profile in use.
- **Merging:** a profile overrides only the settings it lists; the rest come from the vanilla defaults in `lib/profile.lua`.
- **Missing names:** items that don't exist are skipped and logged. If none of `pallet_ingredients` exist, the vanilla default (5 wood) is used.

| Setting | Vanilla default | `py_profile` |
|---|---|---|
| `only_with_mods` | — | `pycoalprocessing` |
| `pallet_ingredients` | 5 wood | 5 treated wood |
| `packing` | `type = "assembler"`, `machine = "assembling-machine-1"` | `type = "pallet_machine"`, graphics from `barrel-machine-mk01` (else `electric-furnace`), built from 10 steel plate, 10 iron gear wheel, 4 electronic circuit, 20 treated wood |
| `unlock_with` | the packing assembler | `automated-factory-mk01` |
| `unpack_returns` | pallet ×1, always | pallet ×1 with roll 0–0.5, wood ×2 with roll 0.5–1 |

`unpack_returns` entries are `{ name, amount, roll = { from, to } }`. Each unpack makes one roll between 0 and 1, and an entry is given when the roll lands in its range (it becomes `shared_probability`). Entries without `roll` always come back.

`info.json` still names `pycoalprocessing` and `pypostprocessing` as optional dependencies, because load order can only be declared there.

After the move, both test setups gave identical results: the same 75 and 1,809 palletized items, the same recipes, and the same runtime test results.

## Risks to check while building

- **Hidden unlocks:** confirm in game that `hidden = true` keeps the effects out of the tech tooltip and still unlocks the recipes.
- **Icon layering:** a few Pyanodons item icons use unusual layer setups and may need a scale or offset fix.
- **Mode switch GUI:** the swap itself is tested headless through the remote interface, but the switch, its placement next to the furnace window, and the window reopening need checking in game.
- **Power edge cases not yet tested:** brownouts (the packer switches fully off rather than slowing down, so it may flicker on and off), and loading an older save that already has packers (the 0.2.0 version bump triggers the rescan that should attach their power).
