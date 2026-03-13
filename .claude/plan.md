# Inventory / Crafting / Character Sheet Plan

## Root Cause of Broken Crafting

GameData stores recipes with **`"inputs"`** and **`"outputs"`** as flat dicts `{item_id: count}`.
CraftingSystem and InventoryUI both use the wrong key names (`"input"`, `"output"` as Arrays).
Also InventoryUI `_get_manual_recipes` checks `"crafting_building"` but the key is `"building"`.

---

## Files Changed

### 1. `autoloads/GameData.gd` — Add equip slots to tool items
- `basic_drill`: add `"equip_slot": "tool"`, change `"mining_speed"` to `2.0` (2× bonus)
- `advanced_drill`: add `"equip_slot": "tool"`, change `"mining_speed"` to `5.0` (5× bonus)

### 2. `scripts/entities/Player.gd` — Equipment system
- Add `var equipped: Dictionary = {}` (slot → item_id)
- Add `func equip_item(item_id: String) -> bool`
- Add `func unequip_item(slot: String) -> bool`
- Add `func get_equipped(slot: String) -> String`
- Add `func _recalculate_stats() -> void` — resets to BASE values, re-applies all
  research upgrades from `applied_upgrades`, then applies equipment stats
- Change `apply_upgrade()` to call `_recalculate_stats()` (keeps cleaner)
- Add `equipped` to `to_save_data()` / `from_save_data()`

### 3. `scripts/systems/CraftingSystem.gd` — Fix field names
- `recipe.get("input", [])` → `recipe.get("inputs", {})` (flat dict)
- `recipe.get("output", [])` → `recipe.get("outputs", {})` (flat dict)
- Remove array-to-dict conversion code (GameData already uses dicts)

### 4. `scripts/ui/InventoryUI.gd` — Full rewrite
Complete redesign. Two tabs via a TabBar.

**INVENTORY TAB layout:**
```
┌─────────────────────────────────────────────────────────────────┐
│  [INVENTORY]  [CHARACTER]                               [✕]     │
├──────────────────┬──────────────────────────────────────────────┤
│  CRAFTING        │  PLAYER INVENTORY (10 cols × N rows)        │
│                  │  [▪][▪][▪][▪][▪][▪][▪][▪][▪][▪]           │
│  🔍 [search]     │  [▪][▪][▪]...                              │
│                  │                                              │
│  ▶ Wood Plank   │  ─────── CHEST (if open) ─────────         │
│  ▶ Power Pole   │  [▪][▪][▪][▪][▪]                           │
│  (dim) Smelt... │                                              │
│                  │                                              │
│  ─────────────  │                                              │
│  PRODUCES:       │                                              │
│  [icon]×4 Wood  │                                              │
│  Plank           │                                              │
│                  │                                              │
│  REQUIRES:       │                                              │
│  ✓ ×2 Wood Log  │                                              │
│    (have 5)      │                                              │
│                  │                                              │
│  [CRAFT×1][×5]  │                                              │
│  [CRAFT MAX]     │                                              │
└──────────────────┴──────────────────────────────────────────────┘
```

**CHARACTER TAB layout:**
```
┌──────────────────┬──────────────────────────────────────────────┐
│  EQUIPMENT       │  PLAYER STATS                               │
│                  │                                              │
│  ┌──┐            │  Power:   80 kJ / 100 kJ  ████░░            │
│  │ ● │ Bot       │  Solar:   50 W/s                            │
│  └──┘            │  Speed:   150 px/s                          │
│                  │  Mining:  1.0×                              │
│  [Tool ][Solar ] │  Reach:   6 tiles                           │
│  [Batt ][Exo   ] │  Slots:   12 / 30                           │
│  [Legs ][      ] │                                              │
│                  │  ── EQUIPPED ──                              │
│  Click slot to   │  Tool:   basic_drill                        │
│  equip selected  │  Solar:  (empty)                            │
│  inventory item  │  Battery:(empty)                            │
│                  │  Exosuit:(empty)                            │
│                  │  Legs:   (empty)                            │
└──────────────────┴──────────────────────────────────────────────┘
```

**Key improvements:**
- Fixed all field name bugs ("inputs"/"outputs" dict format)
- 10-column inventory grid (Factorio default)
- Each slot: 60px, colored item swatch, count bottom-right, name below swatch
- Crafting panel: searchable recipe list, colored input/output swatches, CRAFT ×1/×5/MAX
- Recipe list: green if craftable, dimmed if missing items
- Character tab: 6 equipment slots, live stats panel, lists currently equipped items
- Equip by: select item in inventory → click matching equipment slot
- Unequip by: click occupied equipment slot → returns item to inventory
