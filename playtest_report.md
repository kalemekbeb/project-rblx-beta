# Dungeon Sprint — Playtest Report
Generated: 2026-05-14 22:49:53  |  Iterations run: 10 / 10

## Balance Targets
| Metric | Target |
|--------|--------|
| Completion time | 1m 0s – 2m 0s |
| Death rate | 20% – 40% |
| FPS floor | >= 45 |
| Currency | 8 – 40 |

## Iteration Summary

| # | Rooms | Shrink Rate | Start Delay | Avg Time | Death Rate | FPS | Currency | Status |
|---|-------|-------------|-------------|----------|------------|-----|----------|--------|
| 1 | 4–8 | 1 | 10s | 30.5s [!!]| 0.0% [!!]| 35 | 13.8 | **FAIL** |
| 2 | 3–7 | 1 | 10s | 29.4s [!!]| 0.0% [!!]| 35 | 13.8 | **FAIL** |
| 3 | 3–6 | 1 | 10s | 39.5s [!!]| 0.0% [!!]| 29 | 17.2 | **FAIL** |
| 4 | 3–5 | 1 | 10s | 22.2s [!!]| 0.0% [!!]| 42 | 10.0 | **FAIL** |
| 5 | 3–4 | 1 | 10s | 30.6s [!!]| 0.0% [!!]| 35 | 13.8 | **FAIL** |
| 6 | 3–4 | 1 | 10s | 29.7s [!!]| 0.0% [!!]| 35 | 13.8 | **FAIL** |
| 7 | 3–4 | 1 | 10s | 30.2s [!!]| 0.0% [!!]| 35 | 13.8 | **FAIL** |
| 8 | 3–4 | 1 | 10s | 22.8s [!!]| 0.0% [!!]| 42 | 10.0 | **FAIL** |
| 9 | 3–4 | 1 | 10s | 31.1s [!!]| 0.0% [!!]| 35 | 13.8 | **FAIL** |
| 10 | 3–4 | 1 | 10s | 23.2s [!!]| 0.0% [!!]| 42 | 10.0 | **FAIL** |

## Per-Iteration Details

### Iteration 1
**Room count sampled:** 4  
**Config:** `SHRINK_RATE=1  START_DELAY=10  ROOMS=4-8`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 25.4s | 0.0% | 18.0 | 35 |
| speedrunner | 5.0s | 0.0% | 2.0 | 35 |
| idler | 41.5s | 0.0% | 5.0 | 35 |
| combat_focused | 40.4s | 0.0% | 8.0 | 35 |
| economy_focused | 40.0s | 0.0% | 36.0 | 35 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 7}`

**Config.luau diff:**

```diff
--- Config.luau (before)
+++ Config.luau (after ROOM_COUNT_MIN=3)
@@ -18,7 +18,7 @@
 }
 
 Config.DUNGEON = {
-	ROOM_COUNT_MIN = 4,
+	ROOM_COUNT_MIN = 3,
 	ROOM_COUNT_MAX = 8,
 	TILE_SIZE = 20,
 	CORRIDOR_WIDTH = 6,
```
```diff
--- Config.luau (before)
+++ Config.luau (after ROOM_COUNT_MAX=7)
@@ -19,7 +19,7 @@
 
 Config.DUNGEON = {
 	ROOM_COUNT_MIN = 3,
-	ROOM_COUNT_MAX = 8,
+	ROOM_COUNT_MAX = 7,
 	TILE_SIZE = 20,
 	CORRIDOR_WIDTH = 6,
 }
```

### Iteration 2
**Room count sampled:** 4  
**Config:** `SHRINK_RATE=1  START_DELAY=10  ROOMS=3-7`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 25.8s | 0.0% | 18.0 | 35 |
| speedrunner | 5.0s | 0.0% | 2.0 | 35 |
| idler | 36.0s | 0.0% | 5.0 | 35 |
| combat_focused | 40.4s | 0.0% | 8.0 | 35 |
| economy_focused | 40.0s | 0.0% | 36.0 | 35 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 6}`

**Config.luau diff:**

```diff
--- Config.luau (before)
+++ Config.luau (after ROOM_COUNT_MAX=6)
@@ -19,7 +19,7 @@
 
 Config.DUNGEON = {
 	ROOM_COUNT_MIN = 3,
-	ROOM_COUNT_MAX = 7,
+	ROOM_COUNT_MAX = 6,
 	TILE_SIZE = 20,
 	CORRIDOR_WIDTH = 6,
 }
```

### Iteration 3
**Room count sampled:** 5  
**Config:** `SHRINK_RATE=1  START_DELAY=10  ROOMS=3-6`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 33.1s | 0.0% | 23.0 | 29 |
| speedrunner | 6.4s | 0.0% | 2.0 | 29 |
| idler | 57.4s | 0.0% | 6.0 | 29 |
| combat_focused | 50.7s | 0.0% | 10.0 | 29 |
| economy_focused | 50.0s | 0.0% | 45.0 | 29 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 5}`

**Config.luau diff:**

```diff
--- Config.luau (before)
+++ Config.luau (after ROOM_COUNT_MAX=5)
@@ -19,7 +19,7 @@
 
 Config.DUNGEON = {
 	ROOM_COUNT_MIN = 3,
-	ROOM_COUNT_MAX = 6,
+	ROOM_COUNT_MAX = 5,
 	TILE_SIZE = 20,
 	CORRIDOR_WIDTH = 6,
 }
```

### Iteration 4
**Room count sampled:** 3  
**Config:** `SHRINK_RATE=1  START_DELAY=10  ROOMS=3-5`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 19.8s | 0.0% | 13.0 | 42 |
| speedrunner | 3.6s | 0.0% | 1.0 | 42 |
| idler | 28.9s | 0.0% | 3.0 | 42 |
| combat_focused | 30.1s | 0.0% | 6.0 | 42 |
| economy_focused | 28.4s | 0.0% | 27.0 | 42 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

**Config.luau diff:**

```diff
--- Config.luau (before)
+++ Config.luau (after ROOM_COUNT_MAX=4)
@@ -19,7 +19,7 @@
 
 Config.DUNGEON = {
 	ROOM_COUNT_MIN = 3,
-	ROOM_COUNT_MAX = 5,
+	ROOM_COUNT_MAX = 4,
 	TILE_SIZE = 20,
 	CORRIDOR_WIDTH = 6,
 }
```

### Iteration 5
**Room count sampled:** 4  
**Config:** `SHRINK_RATE=1  START_DELAY=10  ROOMS=3-4`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 27.2s | 0.0% | 18.0 | 35 |
| speedrunner | 5.0s | 0.0% | 2.0 | 35 |
| idler | 40.8s | 0.0% | 5.0 | 35 |
| combat_focused | 40.4s | 0.0% | 8.0 | 35 |
| economy_focused | 39.6s | 0.0% | 36.0 | 35 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

### Iteration 6
**Room count sampled:** 4  
**Config:** `SHRINK_RATE=1  START_DELAY=10  ROOMS=3-4`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 25.4s | 0.0% | 18.0 | 35 |
| speedrunner | 5.0s | 0.0% | 2.0 | 35 |
| idler | 38.4s | 0.0% | 5.0 | 35 |
| combat_focused | 40.4s | 0.0% | 8.0 | 35 |
| economy_focused | 39.4s | 0.0% | 36.0 | 35 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

### Iteration 7
**Room count sampled:** 4  
**Config:** `SHRINK_RATE=1  START_DELAY=10  ROOMS=3-4`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 26.1s | 0.0% | 18.0 | 35 |
| speedrunner | 5.0s | 0.0% | 2.0 | 35 |
| idler | 40.4s | 0.0% | 5.0 | 35 |
| combat_focused | 40.4s | 0.0% | 8.0 | 35 |
| economy_focused | 39.2s | 0.0% | 36.0 | 35 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

### Iteration 8
**Room count sampled:** 3  
**Config:** `SHRINK_RATE=1  START_DELAY=10  ROOMS=3-4`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 19.2s | 0.0% | 13.0 | 42 |
| speedrunner | 3.6s | 0.0% | 1.0 | 42 |
| idler | 32.1s | 0.0% | 3.0 | 42 |
| combat_focused | 30.1s | 0.0% | 6.0 | 42 |
| economy_focused | 29.0s | 0.0% | 27.0 | 42 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

### Iteration 9
**Room count sampled:** 4  
**Config:** `SHRINK_RATE=1  START_DELAY=10  ROOMS=3-4`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 26.1s | 0.0% | 18.0 | 35 |
| speedrunner | 5.0s | 0.0% | 2.0 | 35 |
| idler | 44.0s | 0.0% | 5.0 | 35 |
| combat_focused | 40.4s | 0.0% | 8.0 | 35 |
| economy_focused | 39.8s | 0.0% | 36.0 | 35 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

### Iteration 10
**Room count sampled:** 3  
**Config:** `SHRINK_RATE=1  START_DELAY=10  ROOMS=3-4`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 19.2s | 0.0% | 13.0 | 42 |
| speedrunner | 3.6s | 0.0% | 1.0 | 42 |
| idler | 33.4s | 0.0% | 3.0 | 42 |
| combat_focused | 30.1s | 0.0% | 6.0 | 42 |
| economy_focused | 29.8s | 0.0% | 27.0 | 42 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

## Final Config.luau State
```lua
SHRINK_RATE    = 1
START_DELAY    = 10
INITIAL_OFFSET = -40
ROOM_COUNT_MIN = 3
ROOM_COUNT_MAX = 4
```