# Dungeon Sprint — Claude Code Project Brief

## What This Game Is
A 2-player co-op Roblox dungeon crawler built in Luau using a Rojo project structure.
Players race through a procedurally-arranged dungeon to reach the exit before a darkness
mechanic closes in. Combat uses a precision segment-based sword hitbox system.
Each run resets. No saves. Compete against your own best time.

## Tech Stack
- **Environment:** Rojo 7+ with a src/ directory structure
- **Runtime:** Roblox Luau (NOT regular Lua — use task.* APIs, not coroutine/wait())
- **Style:** Old-school Roblox aesthetic. R6 rigs. No complex lighting. Union-based parts.
- **Target:** 2 players, co-op only

## Architecture Rules (Never Break These)
- ALL game logic lives in ServerScriptService — never trust the client with damage or state
- Shared constants and configs go in ReplicatedStorage/Shared/Config.lua
- Client scripts handle VFX and UI only — never game state
- Each system is its own ModuleScript — no monolithic scripts
- Use CollectionService tags for hitbox parts, not string name checks

## Rojo File Structure
src/
  ServerScriptService/
    GameManager.server.lua
    SwordHitbox.server.lua
    DungeonGenerator.server.lua
    DarknessManager.server.lua
  ReplicatedStorage/
    Shared/
      Config.lua
      Types.lua
  StarterPlayerScripts/
    DarknessEffect.client.lua
    HUD.client.lua
  StarterGui/ (empty — HUD handled via client script)

## Coding Conventions
- Use task.wait() not wait()
- Use task.spawn() not spawn()
- Type annotate function parameters and returns in Luau style
- Prefix server-only variables with _ when passed via RemoteEvents
- Always validate on server before applying damage or state changes
- Comment every function with: what it does, params, return value

## What To Build (In This Order)
Phase 1: Config + Types (foundation)
Phase 2: SwordHitbox system (core mechanic)
Phase 3: GameManager (run loop, spawn, timer)
Phase 4: DungeonGenerator (tile-based room layout)
Phase 5: DarknessManager (shrinking kill zone)
Phase 6: HUD client script (timer display, darkness warning)

## How Claude Should Behave
- Always write production-quality Luau, not tutorial-level code
- If a request is architecturally wrong, say so and suggest the correct approach
- Never put game logic in a LocalScript
- Ask clarifying questions before writing a system if requirements are ambiguous
- When writing a new module, always check if Config.lua should be updated too

## Roblox Studio Development
- Primary environment is Roblox Studio via Rojo connection
- Follow Roblox Luau conventions (PascalCase for services/instances, camelCase for locals)
