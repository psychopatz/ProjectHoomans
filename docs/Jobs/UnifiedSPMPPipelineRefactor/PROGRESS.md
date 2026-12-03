# Progress: UnifiedSPMPPipelineRefactor

- **Parent Goal Status:** `READY FOR USER LIVE TEST` (`R0`–`R6` Developer-Side Closed)
- **Current Phase:** `R6` — Closed (`USER_ACCEPTANCE` handoff active)
- **Target Save Policy:** Clean new save (zero shims, zero legacy compatibility layers)

## Accepted / Verified Phases (`TEST_VERIFIED` + `STATIC_ONLY`)
- **`R0` — Deep Live Audit, Baseline Tests & Ownership Freeze (`DONE` — `ProjectHoomans` `471cf8605`):**
  - Audited all 3 repositories, captured clean baseline Lua/Python/Kahlua metrics, and froze per-phase file ownership & deletion manifest in `AUDIT.md`.
- **`R1` — `psychopatzCore` RuntimeRole, CapabilityResolver Fix, WorldReadiness, EngineSignals & Kahlua2 Util (`DONE` — `psychopatzCore` `d53b6bf4` + `8cfed6a9`):**
  - Extended `PC_RuntimeRole` (`HasServerAuthority`, `HasLocalClient`, `HasRemoteClients`, `IsLocalPlayer`, `GetMode`), fixed `PC_CapabilityResolver` SP server-role admission, added `PC_Players`, 4-stage `PC_WorldReadiness`, `PC_EngineSignals`, extended `PC_Util` (`sortedKeys`, `hasMethod`, `className`, `isClass`, `assertFlatPayload`, `safeBoundary`) and `PC_TickBus` (`ZombieUpdateBus`, `ChunkLoadBus`), and migrated `PsychopatzSurvivorWorldBootstrapServer` + Core projection/knowledge/discovery listeners.
- **`R2` — `psychopatzCore` Unified Server ↔ Client Transport (`DONE` — `psychopatzCore` `6e5a48cd`):**
  - Implemented `PC_Transport` with bounded non-reentrant `TickBus` loopback, flat-payload validation, `safeBoundary` isolation, and `HasTickLoop()`; registered `core.transport`, `core.world_readiness`, `core.engine_signals`; verified SP, Listen-Host, and Dedicated MP parity (`tests/psychopatz_unified_transport_smoke.lua` PASS).
- **`R3` — `ProjectHoomans` World Bootstrap & `PopulationDirector` Modular Refactor (`DONE` — `ProjectHoomans` `a6089abad`):**
  - Wired `PNC_Server_Lifecycle` & `PNC_SurvivorWorldExtensions_Cutover` onto `PC_WorldReadiness`, removed silent `pcall(ActivateCutover)` error swallowing, modularized `PopulationDirector` (`Public/` + `Internal/`), replaced all `Director/Population` `table.sort` calls, deleted permanent `CORE_GENERATION_REQUIRED` suppression latching, emitted replayable `PNC.WorldPopulation.Events.WorldSeedCommitted`, and verified SP + Delayed-Connect Dedicated MP parity (`tests/pnc_world_generation_sp_mp_parity_smoke.lua` PASS).
- **`R4` — `ProjectHoomans` ConvoEngine Unification, Adapter Decomposition & Speech/Voice Parity (`DONE` — `ProjectHoomans` `562e176be`):**
  - Fixed SP `InteractionLifecyclePersistence` provenance (`HasServerAuthority()`) and emote/greeting/encounter `PC_Transport` dispatch in `PNC_Network_Server_Social`, consolidated `PNC_Network_Server_Transport` & `PNC_Client` onto `PC_Transport` + `safeBoundary` (preserving `Internal.SendChunked` & `NPCReplicationScaling`), migrated environment/alarm dialogue beats onto `PC_EngineSignals`, added bounded SP `dialogue_beats` fairness ceiling, fixed Listen-Host NPC voice silencing (`HasLocalClient()`), decomposed `SceneAdopters.lua` (1,007 LOC -> 4 slices, max 324 LOC) and `PNC_SocialEventHooks_CombatAdapter_Awareness.lua` (1,102 LOC -> 3 slices, max 341 LOC), enhanced `BeatsAudit` drop/delivery telemetry, added monotonic tie-breaker to `PNC_Core.GenerateID`, and verified SP/Listen-Host/Dedicated MP parity (`tests/pnc_convo_engine_sp_mp_parity_smoke.lua` PASS).
- **`R5` — `DynamicTrading` Standalone & `DTHoomans` Expansion Unification (`DONE` — `DynamicTrading` `9d21d6ec`):**
  - Migrated `DTCommon`, `DTAbstract`, and `DTHoomans` onto `PC_RuntimeRole`, `PC_WorldReadiness`, `PC_TickBus`, `PC_Transport`, `PC_Players`, `PC_EngineSignals`, and `PC_Util.sort`/`safeBoundary`.
  - Subscribed `DTHoomans` caravan materialization to `PNC.WorldPopulation.Events.WorldSeedCommitted` + `Core.WorldReadiness.OnSimulationReady`.
  - Modularized `DTHoomans_CaravanService.lua` (1,001 LOC -> 3 slices: 253, 346, 268 LOC).
  - Verified Profile A (Standalone `PNC == nil`) and Profile B (Expanded `ProjectHoomans`) across SP and Delayed-Connect Dedicated MP (`tests/dt_unified_sp_mp_dual_profile_smoke.lua` PASS).
- **`R6` — Full 3-Repo Kahlua2 Hardening, Legacy Purge & Parity Acceptance (`DONE` — `DynamicTrading` `b2a1fab2` -> `ProjectHoomans` final commit):**
  - Eliminated the final 5 bare `table.sort` calls across touched `ProjectHoomans` (`PNC_NPCVoiceTriggers_Core.lua`, `PNC_SemanticDialogueBeats_Environment.lua`) and `DynamicTrading` (`DTAbstract_SurvivorWorldRuntime.lua`, `DTCommon_ActorLifecycle.lua`, `DTHoomans_Server.lua`) modules.
  - **Static Audit (`STATIC_ONLY`):**
    - `psychopatzCore` (15 touched Lua files): `0` bare `table.sort`, `0` `CORE_GENERATION_REQUIRED`, `0` Kahlua lint `ERROR`s.
    - `ProjectHoomans` (43 touched Lua files): `0` bare `table.sort`, `0` `CORE_GENERATION_REQUIRED`, `0` Kahlua lint `ERROR`s.
    - `DynamicTrading` (15 touched Lua files; 107 total mod files): `0` bare `table.sort`, `0` `CORE_GENERATION_REQUIRED`, `0` Kahlua lint `ERROR`s.
    - Note on `triggerEvent("OnServerCommand")`: all runtime sends route through `PsychopatzCore.Transport.SendToClient` first; remaining fallback branches execute only in minimal isolated headless unit tests where `PsychopatzCore.Transport` is intentionally unloaded.
  - **Final Regression Suites & Benchmarks (`TEST_VERIFIED` — non-native headless):**
    - `psychopatzCore`: `231/232` Lua tests PASS (1 pre-existing baseline failure: `psychopatz_map_debug_tools_smoke.lua:153`; `psychopatz_actor_lifecycle_gc_soak_scale_smoke.lua` PASS standalone `actors=1200 retired=1000 purged=950`); `57/57` profiler Python tests OK.
    - `ProjectHoomans`: `1240/1240` Lua tests PASS (`68.41s`, 8 workers); `28/28` Python unit tests OK; `pnc_mp_server_file_guard_smoke.lua` (1,172 server files) PASS; `tests/benchmarks/lightweight_npc_runtime.lua` (`ALL L5 + L6 BENCHMARK MATRIX ASSERTIONS PASSED`); `tests/benchmarks/npc_replication.lua` exit `0`.
    - `DynamicTrading`: `95/98` Lua tests PASS (exact 3 pre-existing baseline failures, `0` regressions); `dt_unified_sp_mp_dual_profile_smoke.lua` PASS.
  - Reconciled `ProjectHoomans/docs/01_SYSTEM_MAP.md`, `ROADMAP.md`, `PROGRESS.md`, and `HANDOFF.md`.
- **Post-R6 Live-Test & Surgical Audit Closure (`DONE` — `psychopatzCore` `62789062`, `31ceef32`, `9e90f96a` -> `DynamicTrading` `a6f8a41c` -> `ProjectHoomans` `1add0dd82` + final closure commit):**
  - **Live-Test SP Fixes (`psychopatzCore` `62789062`, `ProjectHoomans` `1add0dd82`):** Deferred SP `PC_WorldReadiness` `onCreatePlayer` until `OnGameStart` (after `IsoPlayer:updateUsername()`), moved `PlayerCharacterLifecycle.OnServerStarted` to `ActivateSimulation`, deferred SP `Lifecycle.OnCreatePlayer` while `BOOTING`, trusted durable `ownerCharacterUUID` + `RuntimeByUUID` fallback in `Common.GetOwner`, and dynamically resolved `PNC.CoreSurvivorWorldAdapter` in settlement/group commit modules.
  - **Audit Finding 1 (`psychopatzCore` `31ceef32`, `9e90f96a`):** Deleted dead local `onInitGlobalModData()` in `PC_WorldReadiness.lua`; upgraded `PC_EngineSignals.lua` to lazy per-signal PZ event hooks and timed ongoing SP alarm pulse forwarding (preserving cross-origin `OnWorldSound`/`OnAmbientSound` dedupe while enabling `PNC_SemanticBeats_HouseAlarm` retry & alarm-ended silence tracking).
  - **Audit Finding 2 (`ProjectHoomans`):** Migrated `Network.SendConversationRelationship` and all remaining `isServer()`/`triggerEvent("OnServerCommand")` sends across `PNC_Network_Server_{Transport,DebugPayloads,Broadcasts,Character,Cognition,Colony,LLM,RosterInterest}.lua` onto `Network.SendToPlayer` / `PsychopatzCore.Transport.SendToClient`; updated `tests/pnc_convo_engine_sp_mp_parity_smoke.lua` to load real `PNC_Network_Server_DebugPayloads` and assert `Transport.GetStats().clientLoopbackDelivered` (SP & Listen-Host) and `socketSentToClient` (Dedicated MP).
  - **Audit Finding 3 (`ProjectHoomans` + `DynamicTrading` `a6f8a41c`):** Closed `"BOOTING"` readiness gate hole in `PNC_PopulationDirector_ReadinessGate.lua` and `DTCommon_TraderWorldRuntime.lua` (`readiness._hooksInstalled == true and not readiness.IsSimulationActive()`).
  - **Audit Finding 4 (`ProjectHoomans` + `DynamicTrading` `a6f8a41c`):** Removed all legacy `isLocalPlayer`/`triggerEvent("OnServerCommand")`/`isServer()`/`isClient()` fallback shims in `DTCommon_Server.lua`, `DTAbstract_Server.lua`, `DTHoomans_Server.lua`, `DTCommon_StorageSync.lua`, `PNC_Network_Server_Transport.lua`, `PNC_NPCVoice.lua`, `PNC_NPCVoiceTriggers_Core.lua`, `PNC_ConversationLifecycle.lua`, `PNC_ConversationSafety.lua`, and dead `onWorldSound`/`onAmbientSound` fallbacks in `PNC_SemanticBeats_HouseAlarm.lua`.
  - **Final Audit Closure Verification (`TEST_VERIFIED` + `STATIC_ONLY`):**
    - `pz_verify.py --kahlua --severity ERROR`: `0` errors across every modified mod Lua file in all 3 repos.
    - `psychopatzCore`: `231/232` Lua tests PASS (1 pre-existing baseline failure: `psychopatz_map_debug_tools_smoke.lua:153`; `psychopatz_actor_lifecycle_gc_soak_scale_smoke.lua` PASS standalone `actors=1200 retired=1000 purged=950`; `psychopatz_unified_runtime_readiness_smoke.lua` PASS).
    - `ProjectHoomans`: `1240/1240` Lua tests PASS (`53.15s`, 8 workers).
    - `DynamicTrading`: `95/98` Lua tests PASS (exact 3 pre-existing baseline failures, `0` regressions).

## Remaining Work (User-Owned)
- Native Project Zomboid Build 42.23 live playtesting (SP + Listen-Host + Dedicated MP clean new saves) per the checklist in `HANDOFF.md`.
