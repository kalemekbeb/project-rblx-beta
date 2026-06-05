# 🗡️ Dungeon Sprint

**A co-op dungeon crawler where the dark is hunting you. Loot fast. Run faster. Escape before the light goes out.**

Dungeon Sprint drops you and a friend into a crumbling, ever-changing dungeon and gives you one job: **find the way out before the darkness swallows it.** Every run rebuilds the dungeon from scratch, so no two escapes are ever the same — and the clock is always your best run.

---

## ⚔️ The Run

You spawn at the entrance of a sprawling stone labyrinth — a **5×5 grid of hand-themed rooms** stitched together fresh every time: candle-lit dining halls, dusty libraries, barred prison blocks, armories, bone-strewn crypts, barracks, and cluttered storerooms. Push through interactable doors, fight what's lurking inside, and carve a path toward the center.

At the heart of it all sits the **Boss Lair** — a cavernous hall under a soaring ceiling, a blood pentagram burning on the floor, ringed with dim candles beneath a great iron chandelier. Whatever's waiting in there isn't friendly.

Somewhere in the maze is your way out: a hidden **escape hatch**. Pry it open, climb the chain down into the sewers, and hold the grate to vanish into the dark — **you made it.**

## 🌑 The Darkness

You're not alone, and you're not safe standing still. A **closing wall of darkness** creeps in from the edges of the dungeon and contracts toward the exit. Step outside the shrinking safe zone and it eats your health. It's slow enough to think, fast enough to punish dawdling — every second you waste looting is a second the dark gains. **Keep moving.**

## 🗡️ Combat

Fighting is built on a **precision segment-based sword system** — your blade is split into hit zones, and landing the **tip** of the swing lands a crit. It rewards spacing and timing over button-mashing. Cut down the dungeon's undead garrison: skeleton footmen, axemen, archers and mages, shambling zombies, mummies, and nastier things deeper in.

## 💰 Loot & Hazards

The rooms are full of risk and reward, placed procedurally every run:

- **Chests** — Wooden, Iron, and Gold tiers with better loot the higher you go. The good ones are **locked** — pick them under pressure while the dark closes in.
- **Shrines** — pray at them for a buff: instant **Heal**, a damage-boosting **Might**, a movement **Swift**, or healing **Regen**.
- **Traps** — spike floors, fire jets, dart walls, and falling blocks. They **telegraph** before they strike, so watch your step.
- **Ground loot** — glittering pickups scattered through the rooms for the quick-eyed.

## 🏰 Between Runs

Back in the **lobby**, gear up before you dive: browse the **shop** for weapons and armor, bank your haul in the **stash**, check the **leaderboard** for the fastest escapes and biggest kill counts, and pick your **class** to shape your playstyle. Then step into a party circle and queue up for the next descent.

## 🎯 The Goal

There are no saves and no checkpoints. Each run resets. Loot the dungeon, survive the dark, reach the sewers — and beat your **best time**. That number is the whole game. Go lower.

---

## 🛠️ For Developers

Dungeon Sprint is a Roblox experience written in **Luau**, synced with **[Rojo](https://rojo.space/)**. It's **server-authoritative** by design — all damage, loot rolls, buffs, and trap hits are resolved on the server; clients only handle visuals and input.

Highlights worth a look:
- A **modular, seed-deterministic dungeon generator** (door-mask + rotation room matching, full-grid connectivity, a multi-cell boss lair, and a tag-driven monster + loot/interactable spawn system). See [`src/server/ModularDungeon/README.md`](src/server/ModularDungeon/README.md).
- **Headless unit tests** for the generation logic via [Lune](https://lune-org.github.io/docs) and linting with [Selene](https://github.com/Kampfkarren/selene) — see [`tests/`](tests/).

### Build & run

```bash
# Install the toolchain (Rojo, Selene, Lune)
aftman install
# Pull dependencies (Promise, TestEZ)
wally install

# Build a place file
rojo build default.project.json -o DungeonSprint.rbxlx
# …or live-sync into Roblox Studio
rojo serve

# Run the headless generation tests / lint
lune run tests/run.luau
selene src/server/ModularDungeon
```

> Dungeon Sprint is an in-development personal project — expect rough edges and placeholder art while systems come together.
