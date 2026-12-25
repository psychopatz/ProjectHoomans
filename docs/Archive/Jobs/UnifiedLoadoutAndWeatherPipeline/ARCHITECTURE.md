# Architecture — Unified Loadout, Decoupled Factions & Core Weather Dressing

## 1. Three-Way Decoupling (Zero Faction-ID Leakage)
- **`factionType`** (`SurvivorWorld.FactionProfiles`, self-registering under `PsychopatzCore/common/.../Definitions/FactionProfiles/*.lua`): `settler`, `looter`, `refugee`, `trader`. Owns diplomacy/policy defaults, positional `roster`, `roleArchetypes`, and faction `kitModifiers`.
- **`factionRole`** (on affiliation / community membership): `leader`, `trader`, `guard`, `medic`, `builder`, `farmer`, `mechanic`, `scavenger`, `raider`, `enforcer`, `civilian`.
- **`archetypeID`** (`Actors.Archetypes`, self-registering under `PsychopatzCore/common/.../Definitions/Archetypes/*.lua`): `general`, `medic`, `builder`, `mechanic`, `provisioner`, `scavenger`, `arms`, `drifter`, `outfitter`, `quartermaster`, `tech`, `guard.shotgun`, `guard.sidearm`. Strictly validated; faction IDs are never accepted as actor archetype IDs.

## 2. Core-Owned Sandbox Options (`PsychopatzCore`)
- `PsychopatzCore.NPCMeleeWeaponSpawnChance` (default `70`, 0–100)
- `PsychopatzCore.NPCRangedWeaponSpawnChance` (default `20`, 0–100)
- `PsychopatzCore.UseModdedNPCLoadouts` (boolean, default `true`)
- `PsychopatzCore.ModdedNPCLoadoutMixPercent` (default `35`, 0–100)

Relative chance modifiers (`{ base = "sandbox", mult = ..., add = ..., min = ..., max = ... }`) honor `0%` automatically (`respectZero = true` by default) unless `guaranteed = true`.

## 3. Single Self-Registering Loadout Pipeline (`PsychopatzCore.Actors`)
- **`PsychopatzLoadoutConfig.lua`**: Sandbox accessors, wild-only creation-time world-age buckets (`early`: 0–14d, `mid`: 15–60d, `late`: 60d+), and season helper.
- **`PsychopatzLoadoutPools.lua`**: Self-registering `RegisterPool`, `ExtendPool`, `RegisterOverride`, `BlacklistItem`, `BlacklistMod`, `ValidateAll`.
- **`PsychopatzLoadoutMarketSenseBridge.lua`**: Optional MarketSense sampler gated on `UseModdedNPCLoadouts`, `MarketSense.IsCatalogReady()`, `ScriptManager:FindItem`, `WeaponEvidence`/firearm safety filters (rejecting explosives, broken weapons, waste, ammo-less guns), automatic ammo & magazine derivation, rarity/price caps, and revision-keyed caching.
- **`PsychopatzLoadoutResolver.lua`**: Resolves `extends` chain -> faction `kitModifiers` -> priority-sorted `RegisterOverride` rules -> trait `effects.loadout` -> call-site overrides (`equipmentSpawnMode`, Unique/Authoring `startingItems`) -> bag `containerId` nesting -> canonical `equippedSlot` -> resolved `weaponMode` + opt-in `trace`.
- **Wild-Only World-Age Invariant**: World-age condition/scarcity scaling runs strictly at creation time and strictly for non-player-owned wild actors (`isPlayerOwned == true`, Starting Companions, Unique NPCs, or `skipWorldAge = true` bypass it).
- **`SEED_ONLY` Compact Persistence**: `PsychopatzActorInventory` preserves starter `cond`, `uses`, `ammoCount`, `containerId`, and `metadata` inside compact `SEED_ONLY` baseline definitions so living NPCs never re-roll on reload or modlist changes.

## 4. Core Weather Dressing & Real Thermal Protection
- **`PsychopatzWeatherDressing.lua`** (`PsychopatzCore.Actors.WeatherDressing`):
  - Single hysteretic weather band classifier (`NORMAL` | `RAIN` | `COLD` | `HOT`, with explicit `isBlizzard`/`isSnowing` -> `COLD`) reading `PsychopatzCore.Environment`.
  - Lazy `ScriptManager` `GetClothingProfile(fullType)` cache using `Factory.ResolveBodyLocation`.
  - `ComputeProtection(wornItems, weatherOverlay)` returning real `{ insulation, waterRes }` (0..1) consumed by `PNC_NPCWounds_PhysiologyEnv`.
  - Ephemeral zero-ModData `ResolveOverlay(actor, band)` backed by self-registering `weather.rain` / `weather.cold` pools in `LoadoutPools` (consumed by both `PNC_WeatherDressingService` for wild live NPCs and `PsychopatzActorPresentation.BuildPortrait` for non-owned portraits/DT traders).
  - Player-owned colonists in `ProjectHoomans` strictly dress from real owned inventory / `ColonyStorageService` and revert cleanly.
