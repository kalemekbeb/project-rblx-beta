# Dungeon Sprint — Playtest Report
Generated: 2026-05-15 19:50:18  |  Iterations run: 10 / 10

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
| 1 | 4–8 | 4 | 8s | 34.7s [!!]| 55.3% [!!]| 29 | 12.9 | **FAIL** |
| 2 | 3–7 | 4 | 8s | 36.6s [!!]| 56.7% [!!]| 22 | 13.9 | **FAIL** |
| 3 | 3–6 | 4 | 8s | 30.6s [!!]| 54.7% [!!]| 35 | 10.9 | **FAIL** |
| 4 | 3–5 | 4 | 8s | 23.9s [!!]| 23.3% [OK]| 42 | 8.6 | **FAIL** |
| 5 | 3–4 | 4 | 8s | 24.2s [!!]| 24.0% [OK]| 42 | 8.9 | **FAIL** |
| 6 | 3–4 | 4 | 8s | 24.8s [!!]| 18.7% [!!]| 42 | 9.0 | **FAIL** |
| 7 | 3–4 | 4 | 8s | 24.2s [!!]| 20.0% [OK]| 42 | 8.9 | **FAIL** |
| 8 | 3–4 | 4 | 8s | 24.4s [!!]| 27.3% [OK]| 42 | 8.4 | **FAIL** |
| 9 | 3–4 | 4 | 8s | 31.8s [!!]| 54.7% [!!]| 35 | 11.8 | **FAIL** |
| 10 | 3–4 | 4 | 8s | 25.6s [!!]| 18.7% [!!]| 42 | 9.3 | **FAIL** |

## Per-Iteration Details

### Iteration 1
**Room count sampled:** 5  
**Config:** `SHRINK_RATE=4  START_DELAY=8  ROOMS=4-8`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 44.3s | 0.0% | 23.0 | 29 |
| speedrunner | 8.6s | 0.0% | 2.0 | 29 |
| idler | 35.2s | 76.7% | 3.5 | 29 |
| combat_focused | 45.6s | 100.0% | 8.0 | 29 |
| economy_focused | 39.6s | 100.0% | 28.2 | 29 |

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
 	TILE_SIZE = 30,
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
 	TILE_SIZE = 30,
 	CORRIDOR_WIDTH = 6,
 }
```

### Iteration 2
**Room count sampled:** 6  
**Config:** `SHRINK_RATE=4  START_DELAY=8  ROOMS=3-7`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 53.6s | 0.0% | 27.0 | 22 |
| speedrunner | 10.5s | 0.0% | 3.0 | 22 |
| idler | 34.1s | 83.3% | 3.1 | 22 |
| combat_focused | 45.6s | 100.0% | 8.0 | 22 |
| economy_focused | 39.4s | 100.0% | 28.2 | 22 |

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
 	TILE_SIZE = 30,
 	CORRIDOR_WIDTH = 6,
 }
```

### Iteration 3
**Room count sampled:** 4  
**Config:** `SHRINK_RATE=4  START_DELAY=8  ROOMS=3-6`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 35.1s | 0.0% | 18.0 | 35 |
| speedrunner | 6.8s | 0.0% | 2.0 | 35 |
| idler | 31.4s | 73.3% | 2.9 | 35 |
| combat_focused | 45.6s | 100.0% | 8.0 | 35 |
| economy_focused | 34.2s | 100.0% | 23.7 | 35 |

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
 	TILE_SIZE = 30,
 	CORRIDOR_WIDTH = 6,
 }
```

### Iteration 4
**Room count sampled:** 3  
**Config:** `SHRINK_RATE=4  START_DELAY=8  ROOMS=3-5`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 26.6s | 0.0% | 13.0 | 42 |
| speedrunner | 5.0s | 0.0% | 1.0 | 42 |
| idler | 23.6s | 60.0% | 1.9 | 42 |
| combat_focused | 34.0s | 0.0% | 6.0 | 42 |
| economy_focused | 30.4s | 56.7% | 21.0 | 42 |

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
 	TILE_SIZE = 30,
 	CORRIDOR_WIDTH = 6,
 }
```

### Iteration 5
**Room count sampled:** 3  
**Config:** `SHRINK_RATE=4  START_DELAY=8  ROOMS=3-4`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 25.4s | 0.0% | 13.0 | 42 |
| speedrunner | 5.0s | 0.0% | 1.0 | 42 |
| idler | 25.0s | 66.7% | 2.1 | 42 |
| combat_focused | 34.0s | 0.0% | 6.0 | 42 |
| economy_focused | 31.8s | 53.3% | 22.2 | 42 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

### Iteration 6
**Room count sampled:** 3  
**Config:** `SHRINK_RATE=4  START_DELAY=8  ROOMS=3-4`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 26.2s | 0.0% | 13.0 | 42 |
| speedrunner | 5.0s | 0.0% | 1.0 | 42 |
| idler | 27.6s | 60.0% | 2.3 | 42 |
| combat_focused | 34.0s | 0.0% | 6.0 | 42 |
| economy_focused | 31.0s | 33.3% | 22.5 | 42 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

### Iteration 7
**Room count sampled:** 3  
**Config:** `SHRINK_RATE=4  START_DELAY=8  ROOMS=3-4`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 25.3s | 0.0% | 13.0 | 42 |
| speedrunner | 5.0s | 0.0% | 1.0 | 42 |
| idler | 25.0s | 53.3% | 2.1 | 42 |
| combat_focused | 34.0s | 0.0% | 6.0 | 42 |
| economy_focused | 31.8s | 46.7% | 22.5 | 42 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

### Iteration 8
**Room count sampled:** 3  
**Config:** `SHRINK_RATE=4  START_DELAY=8  ROOMS=3-4`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 27.4s | 3.3% | 13.0 | 42 |
| speedrunner | 5.0s | 0.0% | 1.0 | 42 |
| idler | 25.8s | 63.3% | 2.1 | 42 |
| combat_focused | 34.0s | 0.0% | 6.0 | 42 |
| economy_focused | 29.6s | 70.0% | 19.8 | 42 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

### Iteration 9
**Room count sampled:** 4  
**Config:** `SHRINK_RATE=4  START_DELAY=8  ROOMS=3-4`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 35.4s | 0.0% | 18.0 | 35 |
| speedrunner | 6.8s | 0.0% | 2.0 | 35 |
| idler | 32.1s | 73.3% | 3.1 | 35 |
| combat_focused | 45.6s | 100.0% | 8.0 | 35 |
| economy_focused | 39.2s | 100.0% | 27.9 | 35 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

### Iteration 10
**Room count sampled:** 3  
**Config:** `SHRINK_RATE=4  START_DELAY=8  ROOMS=3-4`

| Archetype | Avg Time | Death Rate | Currency | FPS |
|-----------|----------|------------|----------|-----|
| explorer | 26.5s | 0.0% | 13.0 | 42 |
| speedrunner | 5.0s | 0.0% | 1.0 | 42 |
| idler | 29.2s | 63.3% | 2.3 | 42 |
| combat_focused | 34.0s | 0.0% | 6.0 | 42 |
| economy_focused | 33.2s | 30.0% | 24.3 | 42 |

**Adjustments:** `{'ROOM_COUNT_MIN': 3, 'ROOM_COUNT_MAX': 4}`

## Final Config.luau State
```lua
SHRINK_RATE    = 4
START_DELAY    = 8
INITIAL_OFFSET = -15
ROOM_COUNT_MIN = 3
ROOM_COUNT_MAX = 4
```