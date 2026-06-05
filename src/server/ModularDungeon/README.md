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
| `Generator` | Orchestrates: seed → grid → per-cell (imported or built) → doors → monsters' tags → interactables. |
| `init.server.luau` | Builds on server start in `"standalone"` MODE. |
| `MonsterFactory` / `Spawner` | Tag-driven monster spawning (skeleton placeholders, per-type stats). |
| **Interactables** | `LootTables` `ChestTypes` `ShrineTypes` `TrapTypes` `SpawnRules` (data) · `SpawnMath` `LootRoller` `SpawnPlanner` (pure rolls/decisions) · `Chest` `Shrine` `Trap` `GroundLoot` `Rewards` `BuffManager` (server behaviour) · `InteractableSpawner` (orchestrates, seeded). |

## Connectivity

With `DungeonConfig.FULL_CONNECTIVITY = true` (default) every room opens onto all of its
in-grid neighbours: interior cells get 4 doors, edge cells 3, corner cells 2. The boss in
the centre is therefore always reachable. Each shared doorway gets one interactable door.

## Themes & encounters

Normal rooms get a random theme from `NORMAL_THEMES` (Dining, Library, Prison, Armory,
Crypt, Barracks, Storage). Boss / Entrance / Treasure rooms use their own layouts. Room
height varies per theme (`WALL_HEIGHT_MIN..MAX`).

No monsters spawn yet, but every placed room is **tagged** for a future spawner via
attributes: `RoomType`, `Theme`, `EncounterTag` (`Safe`/`Pack`/`Elite`/`Boss`),
`MonsterPool` (comma list from the project roster), `GridRow`, `GridCol`. Treasure chests
carry a `PotentialMimic` attribute as a hook.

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
3. On each marker, add a **string attribute `SpawnType`** = `Chest`, `Shrine`, `Trap`, or
   `Loot` (`Enemy` is reserved for the monster spawner).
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
  full loop: spawn at the entrance, monsters from the room tags (`Spawner`), the escape hatch
  win sequence, and darkness shrinking toward the hatch. Cleanup destroys it and resets
  lighting. The legacy `Server/Modules/DungeonGenerator` and `SkeletonSpawner` stand down.
- **`"standalone"`** — `init.server.luau` auto-builds one dungeon on server start and lets you
  free-roam it (no run loop, no darkness) for look-and-feel testing.
- **`"off"`** — the modular dungeon is ignored; the legacy 3×3 generator runs.

GameManager talks to the dungeon through `Generator.build()` / `.destroy()` /
`.applyLighting()` / `.resetLighting()`, and `Spawner.spawnForDungeon(folder, rng)`.
`build()` returns `{ seed, dungeonFolder, spawnCFrame, entrance, boss, exitPart, exitPosition }`.

### Monsters

`Spawner` reads each room's `EncounterTag` + `MonsterPool` attributes: Safe rooms stay empty,
Pack rooms get a small group, Treasure rooms an elite + adds, the Boss lair a boss + guards
(capped by `DungeonConfig.MAX_MONSTERS`). Every monster is currently the code-built skeleton
(`MonsterFactory`) tinted/named per type with per-instance stats (`MONSTER_STATS`); they're
tagged `Skeleton` so the existing `SkeletonAI` drives them. Swap in real models/AI per type later.
