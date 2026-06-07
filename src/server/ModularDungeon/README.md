# Modular Dungeon Generator

A server-authoritative procedural generator that assembles a `GRID_SIZE × GRID_SIZE`
(default **5×5**) grid of rooms — boss room always in the centre, one random edge cell
as the entrance. Rooms are **fully connected** to their neighbours and joined by
**interactable doors**, so the centre is easy to reach from anywhere.

Rooms are built two ways:
- **Procedurally** by default — decorated, themed medieval interiors (slate floors with
  bones/dirt, cobblestone walls, ceilings, torches, and theme props).
- **From imported Models** if you drop them into `ServerStorage/RoomModules/<Type>` —
  these override the procedural rooms for that type, matched by door mask + 90° rotation.

## How it fits together

| Module | Job |
| --- | --- |
| `DungeonConfig` | All tunables: grid size, room size, seed, connectivity, themes, monster pools. |
| `DoorMask` | 4-bit door encoding (N=1, E=2, S=4, W=8) + 90° clockwise rotation maths. |
| `Grid` | Abstract layout only — per cell: type, theme, required door mask, encounter tag + monster pool. |
| `RoomBuilder` | Builds a decorated, themed room Model procedurally for a given type/theme/mask. |
| `Doors` | An interactable wooden door (press E to swing open/closed) placed in each shared doorway. |
| `RoomLibrary` | Indexes imported Models by type & base mask; `tryPick` finds one that fits under rotation (nil → fall back to procedural). |
| `Placer` | `place` imported Models (rotate + cap extras); `placeBuilt` procedural ones; both anchor + tag the room. |
| `Generator` | Orchestrates: seed → grid → per-cell (imported or built) → doors → interactables → bone piles. |
| `init.server.luau` | Builds on server start in `"standalone"` MODE. |
| **Enemies** | `SkeletonTypes` (data: per-variant stats) · `Spawner` (picks which `Enemy` markers become dormant bone piles, seeded) · `BonePile` (builds the dormant pile + assembles the live skeleton) · `MonsterFactory` (the R6 rig) · `BonePileManager` (runtime: proximity wake → chase → leash → reform, all server-side). |
| **Interactables** | `LootTables` `ChestTypes` `ShrineTypes` `TrapTypes` `SpawnRules` (data) · `SpawnMath` `LootRoller` `SpawnPlanner` (pure rolls/decisions) · `Chest` `Shrine` `Trap` `GroundLoot` `Rewards` `BuffManager` (server behaviour) · `InteractableSpawner` (orchestrates, seeded). |

## Connectivity

With `DungeonConfig.FULL_CONNECTIVITY = true` (default) every room opens onto all of its
in-grid neighbours: interior cells get 4 doors, edge cells 3, corner cells 2. The boss in
the centre is therefore always reachable. Each shared doorway gets one interactable door.

## Themes & encounters

Normal rooms get a random theme from `NORMAL_THEMES` (Dining, Library, Prison, Armory,
Crypt, Barracks, Storage). Boss / Entrance / Treasure rooms use their own layouts. Room
height varies per theme (`WALL_HEIGHT_MIN..MAX`).

Every placed room is **tagged** with attributes other systems read: `RoomType`, `Theme`,
`GridRow`, `GridCol` (plus legacy `EncounterTag` / `MonsterPool`, kept for the minimap and
roster reference). Treasure chests carry a `PotentialMimic` attribute as a hook.

## Reproducibility

`Generator.build()` prints the seed it used. Copy that number into `DungeonConfig.SEED`
(or pass `Generator.build(seed)`) to rebuild the identical map. Leave `SEED = nil` for a
fresh map each run.

---

## Optional: importing a Blender room (overrides the procedural one)

You don't need imported rooms — the procedural ones are the default. But if you want a
hand-built room for a type, drop a Model into `ServerStorage/RoomModules/<Type>/` with:

1. **Square footprint** ≤ `DungeonConfig.ROOM_SIZE` studs (default 34).
2. An **`Anchor` part** at the floor centre, on the floor surface — `Anchored = true`,
   `Transparency = 1`, `CanCollide = false`.
3. That Anchor set as the Model's **`PrimaryPart`** (else the room is skipped with a warning).
4. A string attribute **`Doors`** on the Model listing open edges, e.g. `N,E`, authored for
   the room's **un-rotated** orientation (North = −Z, East = +X, South = +Z, West = −X).
   Doorways should be centred and ≈ `DungeonConfig.DOOR_WIDTH` studs wide.
5. The folder name (`Normal`/`Entrance`/`Boss`/`Treasure`) is the room's type.

Adding a Model requires **zero code changes**. If no imported Model fits a cell, the
generator builds that room procedurally instead.

### Adding spawn markers (chests / shrines / traps / loot)

The interactable spawner reads a **`Spawns`** folder inside each room Model (procedural
rooms get one automatically). To make an imported Blender room spawn interactables:

1. Add a **Folder named `Spawns`** under the room Model.
2. Inside it, add small **Part** markers — `Anchored = true`, `CanCollide = false`,
   `Transparency = 1` — one per candidate slot, on the floor where the thing should appear.
3. On each marker, add a **string attribute `SpawnType`** = `Chest`, `Shrine`, `Trap`,
   `Loot`, or `Enemy` (see "Placing enemy bone piles" below).
4. Give markers **unique names** (e.g. `Chest_A`, `Trap_1`) — the spawner processes them in
   name order for deterministic results.

Markers are only *candidates*: `SpawnRules` (per room type) + the map seed decide which
actually fill, and with what. Keep markers a few studs clear of doorways and furniture.

### Tuning content

Everything is data-driven — edit only the data modules, no logic changes:
`LootTables` (items by rarity), `ChestTypes` (tiers → loot + locked), `ShrineTypes`
(buffs), `TrapTypes` (trap archetypes), `SpawnRules` (per-room-type chances/caps/weights).
All loot rolls, buffs, and trap damage are resolved on the **server**; interactions go
through `ProximityPrompt.Triggered` (server-validated) — the client is never trusted.

## Wiring into the game

Behaviour is controlled by `Config.MODULAR_DUNGEON.MODE` (in the shared Config):

- **`"runs"`** (default) — `GameManager` builds the modular dungeon each run and drives the
  full loop: spawn at the entrance, the escape hatch win sequence, and darkness shrinking
  toward the hatch. Enemies are already standing as dormant bone piles (laid down during
  `Generator.build`), so there's nothing to spawn at run start. Cleanup destroys it and resets
  lighting. The legacy `Server/Modules/DungeonGenerator` and `SkeletonSpawner` stand down.
- **`"standalone"`** — `init.server.luau` auto-builds one dungeon on server start and lets you
  free-roam it (no run loop, no darkness) for look-and-feel testing. Bone piles still wake.
- **`"off"`** — the modular dungeon is ignored; the legacy 3×3 generator runs.

GameManager talks to the dungeon through `Generator.build()` / `.destroy()` /
`.applyLighting()` / `.resetLighting()`. `build()` returns
`{ seed, dungeonFolder, spawnCFrame, entrance, boss, exitPart, exitPosition }` and lays down
the dormant bone piles internally (`Spawner.spawnBonePiles`, same seed).

### Enemies: dormant bone piles

Enemies don't spawn in waves. At generation, `Spawner.spawnBonePiles` turns a chosen subset
of each room's `Enemy` markers into **dormant bone piles** (tagged `BonePile`). At runtime the
`BonePileManager` (its own bootstrap, `Server/BonePileManager.server.luau`) watches them:

1. On a throttled `DungeonConfig.BONE_PILE_TICK` sweep it checks player proximity, but only for
   piles in rooms that currently hold a player (empty rooms cost nothing).
2. A player inside a pile's `DetectRadius` **wakes** it: the pile rattles for `WakeTime` (a
   window to back off), then a live skeleton assembles in its place.
3. The skeleton **pathfinds** to the nearest player, repaths on a timer, and attacks on
   cooldown — all damage is applied on the **server** via `PlayerLoadout.applyDamage`.
4. **Leash**: if every player gets beyond `LeashRadius` of the pile's origin, the skeleton
   walks home and reforms into a dormant pile.
5. **Death**: it reforms after `RespawnCooldown` if the variant's `Reform = true`, else the
   kill is permanent for that run.

Every number above lives in **`SkeletonTypes`** — adding a new enemy variant means editing
that one table and nothing else. How *many* piles a room gets is `DungeonConfig.ENEMY_PILES_BY_TYPE`
(clamped to `MAX_BONE_PILES`); concurrent woken skeletons are capped by `MAX_ACTIVE_SKELETONS`.

#### Placing `Enemy` markers in your rooms

1. Add a small Part marker to the room's **`Spawns`** folder (`Anchored`, `CanCollide = false`,
   `Transparency = 1`) on the floor where bones should heap.
2. Set its string attribute **`SpawnType` = `Enemy`**.
3. Give it a **unique name** (e.g. `Enemy_A`) — markers fill in name order, deterministically.
4. (Optional) Add a string attribute **`EnemyType`** = a variant name from `SkeletonTypes`
   (e.g. `BasicSkeleton`). Omit it to use the default.
5. Keep markers a few studs clear of doorways so a woken skeleton never blocks a passage, and
   leave space overhead — the skeleton stands up roughly where the pile sat.

Place as many `Enemy` markers as you like; `ENEMY_PILES_BY_TYPE` decides how many actually
fill, so extra markers just give the seeded picker more spots to choose from.
