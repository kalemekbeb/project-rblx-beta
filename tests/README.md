# Headless tests

Fast, Studio-free checks for the **ModularDungeon** generation *logic* (door-mask
rotation, full-grid connectivity, room matching, determinism). They run in
[lune](https://lune-org.github.io/docs) — a standalone Luau runtime — so they need
no Roblox Studio and finish in milliseconds.

## Run

From the project root:

```sh
lune run tests/run.luau      # logic tests   (exits non-zero on failure)
selene src/server/ModularDungeon   # static lint
```

Both `lune` and `selene` are pinned in `aftman.toml`; run `aftman install` once to
fetch them.

## How it works

Roblox modules can't be `require`d directly by lune (they use `require(script.Parent.X)`
and the `Random` global). `harness.luau` loads each module's source with `@lune/luau`
under a shimmed environment that provides a fake `script`/`require` and a deterministic
`Random`. Only Roblox-API-free modules are loaded this way — DoorMask, DungeonConfig,
Grid, and RoomLibrary's pure functions. The Instance-building modules (RoomBuilder,
Placer, Doors, Generator) are verified in Studio, not here.

## What is NOT covered

These tests don't build any parts, so room visuals/props, door swing, lighting, and the
overall in-world layout still need a Studio playtest (Standalone View mode — set
`Config.MODULAR_DUNGEON.STANDALONE_VIEW = true`).
