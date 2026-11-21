# Pallets mod: implementation plan

This mod adds wooden pallets that pack 2× an item's stack size into a single slot. It targets Factorio 2.1 and supports Pyanodons.

## Requirements

- **Empty pallet:** made from 5 treated wood (Pyanodons) or 5 wood (without Pyanodons, which has no treated wood); stacks to 10. Can be hand-crafted.
- **Filled pallet:** holds 2× the item's stack size. Stacks to 1 in inventories and carries 1 per belt slot.
- **Craft times:** packing takes 10s and unpacking takes 5s in the packing machine.
- **No modules:** no module can be inserted into the machine while a packing or unpacking recipe is selected. Beacons are out of scope.
- **Packing machine:** only the first-tier machine can pack or unpack.
  - With Pyanodons: `automated-factory-mk01` only.
  - Without Pyanodons: `assembling-machine-1` only.
  - Packing and unpacking can't be done by hand.
- **Unpacking returns:**
  - With Pyanodons: each unpack returns exactly one of the following, from a single shared roll: the empty pallet (50%) or 2 wood (50%).
  - Without Pyanodons: the empty pallet always comes back, never wood.
- **Look:** a filled pallet shows the pallet icon with the packed item sitting on top, on belts and in inventories.
- **Crafting tab:** all pallet recipes go in their own "Pallets" tab, the way cargo_crates does it.
- **Excluded items:** science packs and items that spoil can't be palletized.
- **Which items:** pallets are generated automatically for every eligible item (rules in section 3).

## Background checks

- Installed game: Factorio 2.1.24 with Pyanodons 3.1.x. The Space Age, Quality and Recycler mods are turned off. `enable-all-feature-flags` is on, so the quality, spoiling and space-travel feature flags are active.
- `automated-factory-mk01` is defined in `pycoalprocessing/prototypes/buildings/automated-factory.lua`. It has crafting speed 1 and 1 module slot. Its crafting categories are `crafting`, `crafting-with-fluid` and `advanced-crafting`. pyrawores moves its unlock to the fast-inserter tech.
- Vanilla `assembling-machine-1` has crafting speed 0.5 and no module slots. Pyanodons makes it burn fuel and sets its crafting speed to 1.
- `cargo_crates` 0.12.0 serves as the reference implementation. It shows that:
  - Factorio 2.1 recipes use `categories = {...}`.
  - A machine can output a recipe result larger than one stack.
- **Recipe result probabilities in 2.1:** the old `probability` field is gone. Results now use either:
  - `independent_probability`: each result rolls on its own.
  - `shared_probability = {min, max}`: one roll in `[0, 1)` per craft, shared by every result; a result is given when `min <= roll < max`. Results without it default to `{0, 1}`, so they're always given. pyalternativeenergy uses this for its uranium isotope split.
- **Unlock effects in 2.1:** `unlock-recipe` effects accept `hidden = true`, which keeps them out of the tech's effect list.

## 1. File layout

```
pallets/
  info.json            name "pallets", factorio_version "2.1"
  data.lua             empty pallet item and recipe, crafting category, Pallets tab
  data-final-fixes.lua generate the per-item pallets and recipes, assign machines, add unlocks
  lib/eligibility.lua  rules for which items get a pallet
  lib/icons.lua        builds the pallet-with-item icon
  locale/en/locale.cfg
  graphics/icons/pallet.png   placeholder, 64px with 4 mipmaps
  thumbnail.png
```

`info.json` dependencies:
- `base >= 2.1`
- `? pycoalprocessing`
- `? pypostprocessing`
- `? cargo_crates`
- `? enable-all-feature-flags`

The optional ones only control load order:
- **After pypostprocessing:** its tech-tree rebuild has finished before we add our unlocks.
- **After cargo_crates:** its crates already exist when we scan items, so we can skip them.
- **After enable-all-feature-flags:** the feature flags it turns on are in place before we read spoil data.

## 2. Base content (`data.lua`)

- **Crafting category `pallet-packing`.** The player character doesn't have this category, so nobody can pack or unpack by hand.
- **Item `pallet` (empty pallet):** stack size 10.
- **Recipe `pallet`:** 5 wood → 1 pallet. In data-final-fixes the ingredient is switched to 5 `treated-wood` if that item exists (Pyanodons), after Pyanodons has finished changing recipes. Unpacking still returns plain `wood`. Takes 0.5s, category `crafting`, so it can be hand-crafted or made in any assembler. Starts disabled and unlocks with the tech in section 6.
- **"Pallets" tab:** item group `pallets`, using `pallet.png` as its icon, with three rows (subgroups):
  - `pallets-empty`: the empty pallet and its recipe
  - `pallets-packing`: filled pallets and packing recipes
  - `pallets-unpacking`: unpacking recipes

Because the empty pallet exists before cargo_crates runs its data-final-fixes, cargo_crates will also generate a `cargo-crate-pallet`. That's harmless and accepted.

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
- It's the empty pallet, a filled pallet (`pallet-of-*`), or a cargo_crates crate (`cargo-crate-*`).
- `2 × stack_size` is more than 65,535, the most a recipe can ask for.

## 4. What gets generated per item (`data-final-fixes.lua`)

| Prototype | Details |
|---|---|
| Item `pallet-of-<item>` | Stack size 1. Name reads "Pallet of N× <item>". Subgroup `pallets-packing`; menu order follows the source item (with a fallback when the source has no `order`). |
| Recipe `pallet-pack-<item>` | 1 empty pallet + `2 × stack_size` of the item → 1 filled pallet. Takes 10s in the packing machine. |
| Recipe `pallet-unpack-<item>` | 1 filled pallet → `2 × stack_size` of the item, plus the extra returns below. Takes 5s in the packing machine. Subgroup `pallets-unpacking`. |

Extra returns from unpacking:
- **With Pyanodons:** one shared roll picks exactly one of these:
  ```lua
  {type = "item", name = "pallet", amount = 1, shared_probability = {min = 0,   max = 0.5}},
  {type = "item", name = "wood",   amount = 2, shared_probability = {min = 0.5, max = 1}},
  ```
  The packed items have no `shared_probability`, so they always come back.
- **Without Pyanodons:** `pallet` ×1 every time, no wood, no probability fields.

**Craft times.** `energy_required` is set so the real time comes out right on the packing machine, whatever its speed:
`energy_required = target_seconds × machine.crafting_speed`, with `machine.crafting_speed` read in data-final-fixes.
- With Pyanodons (mk01, speed 1): 10 for packing, 5 for unpacking.
- Without Pyanodons (vanilla Assembler 1, speed 0.5): 5 for packing, 2.5 for unpacking.

The machine's own crafting speed is never changed, so its other recipes aren't affected.

**Production statistics.** Packing and unpacking shouldn't count as consuming or producing the packed item:
- Pack recipe: the item ingredient gets `ignored_by_stats = 2 × stack_size`.
- Unpack recipe: the item result gets `ignored_by_stats = 2 × stack_size`.

The empty pallet and wood returns are still counted.

Settings on every pack and unpack recipe:
- `categories = {"pallet-packing"}`.
- `allowed_module_categories = {}`, so no module can be inserted while the recipe is selected.
- `allow_speed`, `allow_productivity`, `allow_consumption`, `allow_pollution` and `allow_quality` are all `false`.
- `allow_decomposition = false`, so "Total raw" in tooltips doesn't route through pallets.
- `auto_recycle = false`.
- `enabled = false` until the tech unlock in section 6.

Because filled pallets have stack size 1, belts carry 1 pallet per slot. Belt stacking only exists in Space Age, which is turned off.

## 5. Which machine packs

Pyanodons is detected by checking that `data.raw["assembling-machine"]["automated-factory-mk01"]` exists.

- **With Pyanodons:** add `pallet-packing` to `automated-factory-mk01` only. Assembler 1 and the mk02–mk04 factories don't get it.
- **Without Pyanodons:** add `pallet-packing` to `assembling-machine-1` only. Assembler 2 and 3 don't get it.

The upgrade planner turns Assembler 1 into Assembler 2 and mk01 into mk02. That clears a pallet recipe, so the mod description should mention it.

## 6. Unlocks

In `data-final-fixes.lua`, find the tech that unlocks the machine:
- With Pyanodons: the tech with an `unlock-recipe` effect for `automated-factory-mk01`.
- Without Pyanodons: the tech with an `unlock-recipe` effect for `assembling-machine-1`.

Add these to that tech:
- The empty pallet recipe, visible in the tech's effect list.
- Every pack and unpack recipe, with `hidden = true` on each `unlock-recipe` effect so the tooltip doesn't list about 3,000 entries.

If no such tech is found, enable the recipes from the start.

## 7. Visuals (`lib/icons.lua`)

- **Pallet with item:** build `icons` with `pallet.png` as the base layer. On top, put the source item's icon scaled to about 50% (adjusted for `icon_size`) and shifted up so it sits on the pallet.
  - If the source item uses a multi-layer `icons` table, copy each layer and adjust its scale and offset the same way.
  - A layer with no `scale` defaults to `32 / icon_size`. Fill that in before multiplying, and scale each layer's `shift` by the same factor before adding the offset.
- **Belts:** belts draw items from their icon, so no separate `pictures` sprite is needed.
- **Unpack recipe icon:** pallet, item and a small down-right arrow, like cargo_crates.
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
   - Only `automated-factory-mk01` has the pack and unpack recipes; Assembler 1 and mk02–mk04 don't.
   - The empty pallet can be hand-crafted; packing and unpacking can't.
   - Real times are exactly 10s to pack and 5s to unpack.
   - Every unpack returns either the pallet or 2 wood, never both and never neither. Over about 200 unpacks, each happens about half the time.
3. **Modules:** modules can't be inserted while a pallet recipe is selected.
4. **Excluded items:** no science pack (vanilla or Pyanodons) and no spoilable item appears in the Pallets tab.
5. **Stack sizes:** filled pallets stack to 1 in inventories and carry 1 per belt slot. Empty pallets stack to 10.
6. **Looks and stats:**
   - Icons look right on belts and in the tab.
   - Helmod shows the 50/50 pallet-or-wood split.
   - Packing and unpacking don't change the production statistics for the packed item.
7. **Tech:** the unlocking tech lists the empty pallet recipe but not the pack and unpack recipes, and researching it still enables them.
8. **Startup:** `factorio-current.log` has no warnings, and startup time is acceptable with cargo_crates also enabled.

## Risks to check while building

- **Hidden unlocks:** confirm in game that `hidden = true` keeps the effects out of the tech tooltip and still unlocks the recipes.
- **Icon layering:** a few Pyanodons item icons use unusual layer setups and may need a scale or offset fix.
