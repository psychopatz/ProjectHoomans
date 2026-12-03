# Handoff: UnifiedSPMPPipelineRefactor

- **State:** `USER_ACCEPTANCE` (`R0`–`R6` + Audit Closure + Residual Bypass Sweep & Structural Creed Standardization complete; `READY FOR USER LIVE TEST`)
- **Mode:** `committed_handoff` (`phase_commit: self`)
- **Parent Goal:** `READY FOR USER LIVE TEST`
- **Updated At:** `2026-12-03T14:00:00Z`

## Verified 4-Repository State Vector (Final Closure)

| Repository | Path | Branch | Verified `HEAD` | Active Runtime Tree | Evidence Tier |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `psychopatzCore` | `/home/psychopatz/Zomboid/Workshop/psychopatzCore` | `main` | `6da931a53c2db29c74e5fc6c01d07f54d44ce2eedf1` | `Contents/mods/PsychopatzCore/{common,42.23}` | `TEST_VERIFIED` + `STATIC_ONLY` |
| `DynamicTrading` | `/home/psychopatz/Zomboid/Workshop/DynamicTrading` | `main` | `3cf36c9287c9c3f88d71634dfe1ddac1e138006d` | `Contents/mods/{DTCommon,DTAbstract,DTHoomans}/{common,42.23}` | `TEST_VERIFIED` + `STATIC_ONLY` |
| `Zomboid-devSkills` | `/home/psychopatz/Desktop/Projects/Zomboid-devSkills` | `main` | `bff4f9b83c53cdb87d0d029f454f9718fe7273cd` | `skills/pz-sp-mp-architecture/` + `.agents/skills/` | `STATIC_ONLY` |
| `ProjectHoomans` | `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` | `main` | `phase_commit: self` | `Contents/mods/ProjectHoomans/{common,42.23}` | `TEST_VERIFIED` + `STATIC_ONLY` |

### Key Post-R6 Commits Included
- `psychopatzCore`: `62789062` (SP `OnCreatePlayer` defer until `OnGameStart`), `31ceef32` (delete dead `onInitGlobalModData()`), `9e90f96a` (lazy per-signal hooks & timed ongoing SP alarm pulse forwarding in `PC_EngineSignals.lua`), `6da931a5` (sweep residual Debug/WorldAnchor/Teleport/Profiler sends onto `PC_Transport` + concise structural creed in `AGENTS.md`).
- `DynamicTrading`: `b2a1fab2` (R6 Kahlua2 hardening), `a6f8a41c` (close `"BOOTING"` readiness gate hole in `DTCommon_TraderWorldRuntime.lua` + delete legacy transport/role fallback shims), `3cf36c92` (concise structural creed in `AGENTS.md`).
- `Zomboid-devSkills`: `bff4f9b` (add concise `pz-sp-mp-architecture` skill + `.agents/skills/` symlink, dual-topology test guidance in `pz-test-harness`, and `README.md` catalog entry).
- `ProjectHoomans`: `1add0dd82` (SP `FollowOwner` + `CoreSurvivorWorldAdapter` live-test fix), `543ba8ac9` (migrate `PNC_Network_Server_*` including `SendConversationRelationship` onto `PC_Transport`, close `"BOOTING"` readiness gate hole, purge legacy shims), `phase_commit: self` (sweep residual 12 semantic/gameplay/choreography/environment bypasses onto `PC_Transport`/`PC_EngineSignals`, update `AGENTS.md` + `docs/01_SYSTEM_MAP.md`, verify `1240/1240` Lua tests and `codebase-memory-mcp` zero bypasses).

*(No branches created; no remotes pushed; all worktrees clean on `main`. Headless tests are `TEST_VERIFIED`, not `SP_VERIFIED` or `MP_VERIFIED`.)*

## Summary of Delivered Changes (`R0–R6`)
1. **`psychopatzCore` (`R1–R2`):** Unified `PC_RuntimeRole` capabilities (`HasServerAuthority`, `HasLocalClient`, `HasRemoteClients`, `IsLocalPlayer`, `GetMode`), fixed SP `PC_CapabilityResolver` server-role admission, added `PC_Players`, 4-stage `PC_WorldReadiness`, `PC_EngineSignals`, `PC_Transport` (bounded non-reentrant `TickBus` loopback + flat-payload validation + `safeBoundary`), Kahlua2-safe `PC_Util` extensions, and `PC_TickBus` buses; migrated Core bootstrap and projection servers.
2. **`ProjectHoomans` (`R3–R4`, `R6`):** Wired `PNC_Server_Lifecycle` & `SurvivorWorldExtensions` onto `PC_WorldReadiness`, modularized `PopulationDirector`, removed permanent `CORE_GENERATION_REQUIRED` suppression latching, emitted replayable `PNC.WorldPopulation.Events.WorldSeedCommitted`, restored SP `InteractionLifecyclePersistence` provenance & emote/greeting/encounter `PC_Transport` loopback, migrated environmental/alarm dialogue beats onto `PC_EngineSignals`, protected SP `dialogue_beats` with a bounded fairness ceiling, fixed Listen-Host NPC voice silencing (`HasLocalClient()`), decomposed `SceneAdopters.lua` (4 slices) and `PNC_SocialEventHooks_CombatAdapter_Awareness.lua` (3 slices), and enhanced `BeatsAudit` drop/delivery telemetry.
3. **`DynamicTrading` (`R5–R6`):** Migrated `DTCommon`, `DTAbstract`, and `DTHoomans` onto `PC_RuntimeRole`, `PC_WorldReadiness`, `PC_TickBus`, `PC_Transport`, `PC_Players`, `PC_EngineSignals`, and `PC_Util.sort`/`safeBoundary`; subscribed `DTHoomans` caravan materialization to `PNC.WorldPopulation.Events.WorldSeedCommitted`; decomposed `DTHoomans_CaravanService.lua` (3 slices); verified both Profile A (Standalone `PNC == nil`) and Profile B (Expanded `ProjectHoomans`) across SP and Delayed-Connect Dedicated MP.

---

## User-Owned Native SP vs. Dedicated MP New-Save Verification Checklist

Use **fresh clean saves** (zero legacy save migration bridges exist by design) on Project Zomboid Build `42.23`:

### 1. Dedicated MP — Clean New Save (0-Player Startup -> Delayed Join)
- [ ] Start a fresh Dedicated Server with `PsychopatzCore` + `ProjectHoomans` + `DynamicTrading` (`DTCommon`, `DTAbstract`, `DTHoomans`) enabled and let it idle for ~30–60 seconds with **0 players connected**.
  - **Expect:** No `CORE_GENERATION_REQUIRED` failures or `SurvivorWorld` bootstrap stack traces in server `console.txt`; `PopulationDirector` holds cleanly in `WAITING_WORLD_ANCHOR`.
- [ ] Connect the first player and play ~1–2 in-game hours.
  - **Expect:** `PC_WorldReadiness` transitions cleanly `PERSISTENCE_LOADED -> WORLD_ANCHORED -> SIMULATION_ACTIVE`; starter AI factions (`POP_FACTION_*`), settlements (`POP_COMMUNITY_*`), mobile groups (`POP_GROUP_*`), and `DTHoomans` caravans (`caravan_faction_*` / `dt.trader.caravan.*`) generate and persist cleanly into `trading/traders_*` and `PsychopatzCore` actor buckets.
- [ ] Trigger a house alarm or gunshots/ambient sounds near calm NPCs and initiate player emotes/greetings/trader referral.
  - **Expect:** Clients receive exactly-once speech bubbles, overhead flavor, and NPC voice triggers with no `sendServerCommand` serialization errors.

### 2. Singleplayer — Clean New Save (`PsychopatzCore` + `ProjectHoomans` + `DynamicTrading`)
- [ ] Start a fresh SP save and advance ~1–2 in-game hours.
  - **Expect:** Starter AI factions, settlements, mobile groups, and caravans match Dedicated MP generation parity with zero Lua errors.
- [ ] Enable `BeatsAudit` temporarily in debug settings, walk near calm NPCs, trigger weather/alarm/combat beats, and perform player emotes + dialogue interactions.
  - **Expect:** ConvoEngine ambient beats, greetings, emote responses, and NPC voices fire reliably (no chronic `dialogue_beats` starvation, no duplicate lines); `InteractionLifecyclePersistence` records full provenance (`offerIDs`/`factRefs`); any culled beat logs an explicit `dropCode=` (`CAN_HEAR_RANGE`/`CAN_HEAR_Z`/`CAN_HEAR_LOS`/`COOLDOWN`/`BUDGET_DEFERRED`).

### 3. Listen-Host (Host Co-op) — Clean New Save
- [ ] Host a co-op save with 1 remote player joined.
  - **Expect:** Host local player hears NPC voices and receives speech/trade UI updates **once** via loopback (no voice silencing and no double delivery); remote player receives updates once via `sendServerCommand`.

### 4. Standalone `DynamicTrading` (`ProjectHoomans` Disabled) — SP & Dedicated MP
- [ ] Launch a fresh SP save and a fresh Dedicated MP save with `PsychopatzCore` + `DTCommon` + `DTAbstract` only (`ProjectHoomans` and `DTHoomans` OFF).
  - **Expect:** Bootstrap completes cleanly with zero missing-`PNC` errors; radio/abstract trading, `DTCommon.MarketEvents`, and storage sync work identically in SP and MP.

## Blockers
- None.
