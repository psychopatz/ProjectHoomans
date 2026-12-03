# Roadmap: Unified SP/MP Pipeline & Modularity Refactor (`R0–R6`)

## Parent Objective
Deliver a single, Kahlua2-native-safe, modular SP/MP execution pipeline across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading` (both standalone and ProjectHoomans-expanded) for a clean new save with zero legacy shims—resolving MP AI faction/settlement/caravan non-spawning and SP ConvoEngine silence/inconsistency.

## Cross-Repo Dependency Serialization
Always implement, verify, and locally commit in strict dependency order:
`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`

---

## Phase R0 — Deep Live Audit, Baseline Tests & Ownership Freeze (Read-Only)
- **Status:** `DONE` (`TEST_VERIFIED` baseline + `STATIC_ONLY` ownership freeze recorded in `AUDIT.md`)
- **Scope (All 3 Repos — Read-Only):**
  1. Confirm live `git status`, `HEAD`, and clean baseline test runs in `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading` (including `pz-verify` / `pz-kahlua-lint` if present, Python unittests, and Lua smoke runners).
  2. Inspect exact remaining caller sites of `CanCommitGeneratedPlans`, `ActivateCutover`, `PNC_SemanticSpeechPresentation_*`, `SceneAdopters.lua`, `PNC_SocialEventHooks_CombatAdapter_Awareness.lua`, `DTHoomans_CaravanService.lua`, and `DTCommon_StorageSync.lua`.
  3. Confirm exact reason `pnc_population_director_smoke.lua` currently fails (if still failing) and whether it shares the `CORE_GENERATION_REQUIRED` root cause.
  4. Freeze the per-phase file ownership & deletion manifest in `AUDIT.md` and update `PROGRESS.md`.
- **Acceptance Gate (`STATIC_ONLY` + `TEST_VERIFIED` baseline):**
  - Baseline test results and `file:line` ownership tables recorded for all 3 repos. Zero production files modified.

---

## Phase R1 — `psychopatzCore` RuntimeRole, CapabilityResolver Fix, WorldReadiness, EngineSignals & Kahlua2 Util
- **Status:** `DONE` (`TEST_VERIFIED` — `psychopatzCore` commit `d53b6bf4`)
- **Repository:** `psychopatzCore`
- **Deliverables:**
  1. Extend `PC_RuntimeRole.lua` with `HasServerAuthority()`, `HasLocalClient()`, `HasRemoteClients()`, `IsLocalPlayer(player)`, `GetMode()`.
  2. Fix `PC_CapabilityResolver.lua:12-18` so `roles.server = true` whenever `RuntimeRole.HasServerAuthority()` is `true` (fixes SP server-capability rejection).
  3. Add `PsychopatzCore/Runtime/PC_Players.lua` (canonical SP/Listen-Host/Dedicated MP player enumeration and anchor extraction).
  4. Add `PsychopatzCore/Runtime/PC_WorldReadiness.lua` (4-stage `BOOTING -> PERSISTENCE_LOADED -> WORLD_ANCHORED -> SIMULATION_ACTIVE` FSM with replayable `OnPersistenceLoaded`, `OnWorldAnchored`, `OnSimulationReady` hooks and `OnResetLua` reset).
  5. Fix `PsychopatzSurvivorWorldBootstrapServer.lua` to hook `PC_WorldReadiness.OnWorldAnchored` (fixing the `OnCreatePlayer(playerIndex, player)` bug and dedicated-MP 0-player startup deadlock) and delete its broken raw `OnServerStarted`/`OnCreatePlayer` bootstrap race.
  6. Extend `PC_Util.lua` (`sortedKeys`, `hasMethod`, `className`, iterative `assertFlatPayload`, `safeBoundary`) and `PC_TickBus.lua` (`ZombieUpdateBus`, `ChunkLoadBus`) plus add `PsychopatzCore/Events/PC_EngineSignals.lua` (SP/MP sound & environment normalizer + `GetWorldAgeHours`).
  7. Migrate `psychopatzCore` internal server/world listeners (`PsychopatzActorProjectionServer`, `PsychopatzActorKnowledgeServer`, `PsychopatzSurvivorWorldDiscoveryServer`, `PsychopatzPZWorldEventAdapter`) onto `PC_RuntimeRole`, `PC_Players`, `PC_TickBus`, and `PC_Util.sort`; delete superseded ad-hoc checks.
- **Acceptance Gate (`TEST_VERIFIED`):**
  - New Core Lua smoke tests prove:
    - All 4 topologies (`SINGLEPLAYER`, `LISTEN_HOST`, `DEDICATED_SERVER`, `REMOTE_CLIENT`) return exact capability booleans and `PC_CapabilityResolver` admits `server`-role capabilities in SP.
    - Dedicated MP simulation (`OnServerStarted` with 0 players -> idle ticks -> delayed player join -> `WORLD_ANCHORED` -> `SIMULATION_ACTIVE`) bootstraps `SurvivorWorld` once with zero failed attempts.
    - `PC_EngineSignals` normalizes SP `OnWorldSound(Alarm)` and MP `OnAmbientSound("burglar2")` + meta sounds into identical typed signals.
    - `PC_Util.sort` sorts 2,500 sequential/duplicate keys with 0 stack overflow; `PC_Util.safeBoundary` contains injected errors and marks boundary `DEGRADED`.
  - Existing `psychopatzCore` Lua + Python suites pass; Kahlua lint 0 errors on all touched files. Local commit in `psychopatzCore`.

---

## Phase R2 — `psychopatzCore` Unified Server ↔ Client Transport (`PC_Transport`)
- **Status:** `DONE` (`TEST_VERIFIED` — `psychopatzCore` commit `6e5a48cd`)
- **Repository:** `psychopatzCore`
- **Deliverables:**
  1. Implement `PsychopatzCore/Runtime/PC_Transport.lua` (`RegisterServerHandler`, `RegisterClientHandler`, `SendToAuthority`, `SendToClient`, `BroadcastToPlayers`, `FlushLoopback`, diagnostics/degradation counters).
  2. Wire bounded loopback draining onto `PC_TickBus` (end-of-step drain so SP/Listen-Host local commands never re-enter mid-server-tick).
  3. Register `core.transport`, `core.world_readiness`, and `core.engine_signals` cleanly in `PC_CapabilityCatalog.lua` and `PC_SharedComposition.lua`.
  4. Migrate `psychopatzCore`'s own server/client world-anchor and projection commands onto `PC_Transport` where appropriate.
- **Acceptance Gate (`TEST_VERIFIED`):**
  - Dual-topology Core transport smoke tests prove:
    - SP (`HasServerAuthority=T, HasLocalClient=T, HasRemoteClients=F`): `SendToAuthority` and `SendToClient` invoke registered handlers **exactly once** at loopback drain boundary (zero mid-tick re-entrancy, zero duplicate calls).
    - Listen-Host (`HasRemoteClients=T, HasLocalClient=T`): host local player receives via loopback, remote MP players receive via `sendServerCommand` — zero double delivery.
    - Dedicated MP (`HasLocalClient=F, HasRemoteClients=T` + `RemoteClient`): full round-trip over `sendClientCommand`/`sendServerCommand` with flat-payload verification and `safeBoundary` fault isolation.
  - All `psychopatzCore` suites pass; Kahlua lint 0 errors. Local commit in `psychopatzCore`.

---

## Phase R3 — `ProjectHoomans` World Bootstrap & `PopulationDirector` Modular Refactor
- **Status:** `DONE` (`TEST_VERIFIED` — `ProjectHoomans` R3 local commit)
- **Repository:** `ProjectHoomans` (plus any tiny Core bootstrap hook adjustments if surfaced, committed in `psychopatzCore` first)
- **Deliverables:**
  1. Refactor `PNC_Server_Lifecycle.lua` onto `PsychopatzCore.WorldReadiness` (`OnPersistenceLoaded` for registry loads; `OnWorldAnchored` for `SurvivorWorldExtensions.ActivateCutover`, `CoreSurvivorWorldAdapter.ReconcileExistingWorld`, `PNC.WorldDirector.Initialize`).
  2. Remove silent `pcall(extensions.ActivateCutover)` error swallowing in `PNC_CoreSurvivorWorldAdapter.lua`; surface explicit `(ok, reason)` diagnostics and ensure `PsychopatzCore.Actors.DefaultRegistry` is eagerly bound at `WORLD_ANCHORED`.
  3. Modularize `PopulationDirector` into clean `Public` (`API`, `Diagnostics`) + `Internal` (`ReadinessGate`, `SiteDiscovery`, `QueueProcessing`, `SettlementCommit`, `GroupCommit`) slices.
  4. Delete permanent `CORE_GENERATION_REQUIRED` suppression latching; replace with reversible `WAITING_WORLD_ANCHOR` hold that drains automatically on `OnSimulationReady`.
  5. Emit replayable `PNC.WorldPopulation.Events.WorldSeedCommitted` once starter AI factions, settlements, and groups commit.
  6. Replace `table.sort` and `server/` `getSpecificPlayer(0)` in touched Director/Population/WorldDiscovery files with `PC_Util.sort` and `PC_Players`.
- **Acceptance Gate (`TEST_VERIFIED`):**
  - Dual-topology `PopulationDirector` smoke test proves:
    - **SP simulation** AND **Dedicated MP simulation** (`OnServerStarted` with 0 players -> 50 idle ticks -> remote player connects -> ticks advance) both commit identical starter AI factions (`POP_FACTION_*`), settlements (`POP_COMMUNITY_*`), mobile groups (`POP_GROUP_*`), and persisted Core actor buckets with **0 `CORE_GENERATION_REQUIRED` failures**.
    - `PNC.WorldPopulation.Events.WorldSeedCommitted` fires exactly once and replays to late subscribers.
  - Focused `ProjectHoomans` Population/Director/SurvivorWorld smokes (including `pnc_population_director_smoke.lua`) pass; Kahlua lint 0 errors. Local commit in `ProjectHoomans`.

---

## Phase R4 — `ProjectHoomans` ConvoEngine Unification, Adapter Decomposition & Speech/Voice Parity
- **Status:** `DONE` (`TEST_VERIFIED` — `ProjectHoomans` R4 local commit, `1240/1240` Lua tests passing)
- **Repository:** `ProjectHoomans`
- **Deliverables:**
  1. Fix `PNC_Network_Server_Social.lua`:
     - Replace `isServer()` gate in `ensureNPCSpeechInteraction` with `RuntimeRole.HasServerAuthority()` so SP records full `InteractionLifecyclePersistence` provenance, `offerIDs`, and `factRefs`.
     - Route `SendPlayerEmoteInteractionResult`, `SendSocialGreeting`, `SendCombatEncounterIntentState`, and `SendConversationRelationship` through `PsychopatzCore.Transport` (deleting ad-hoc `triggerEvent("OnServerCommand")` branches).
  2. Consolidate `PNC_Network_Server_Transport.lua` and `PNC_Client.lua` server/client dispatch onto `PsychopatzCore.Transport` while preserving `PNC_Network_Server_Budget` chunking and `NPCReplicationScaling` contracts.
  3. Migrate `PNC_SemanticDialogueBeats_Environment.lua`, `PNC_SemanticBeats_HouseAlarm.lua`, and world-object/sound beat watchers onto `PsychopatzCore.EngineSignals` so SP and MP fire identical environmental beats.
  4. Fix `PNC_Server_SubsystemPumps.lua` fairness guard so `server_finish.dialogue_beats` is never chronically starved by shared SP frame budgets, and normalize `PNC_Server_RecordProcessing.lua` SP/MP cadence checks onto `RuntimeRole`.
  5. Decompose `SceneAdopters.lua` (1,007 LOC) and `PNC_SocialEventHooks_CombatAdapter_Awareness.lua` (1,102 LOC) into focused, single-responsibility signal adapters emitting typed `SemanticEngineEvents` (each slice <= 350 LOC).
  6. Migrate `PNC_ConversationLifecycle.lua`, `PNC_ConversationSafety.lua`, `PNC_ConversationComposer_Runtime.lua`, `PNC_NPCVoice.lua`, `PNC_NPCVoiceTriggers_Core.lua`, and `PNC_SemanticSpeechPresentation_*` off raw `isServer()`/`isClient()` checks onto `RuntimeRole` + `PC_Util.sort` + `PC_Util.safeBoundary`.
  7. Enhance `BeatsAudit` with structured SP/MP delivery and drop telemetry (zero allocations when OFF).
- **Acceptance Gate (`TEST_VERIFIED`):**
  - Dual-topology ConvoEngine smoke tests prove SP (`isClient=F, isServer=F`), Listen-Host (`isClient=T, isServer=T`), and Dedicated MP (`Server` + `RemoteClient`) all:
    - Fire identical environmental (`OnWorldSound(Alarm)` / `OnAmbientSound`), social, and combat beats.
    - Record `InteractionLifecyclePersistence` envelopes and deliver `ambientFlavor` through `PNC_SemanticSpeechPresentation_Receive` -> `SocialFlavorClient` -> `NPCVoice` **exactly once** with zero mid-tick re-entrancy.
    - Log explicit `BeatsAudit` drop reasons (`CAN_HEAR_LOS`, `COOLDOWN`, `WAITING_ANCHOR`) when culled and isolate injected handler errors via `safeBoundary`.
  - All ConvoEngine/Semantics/Voice/Social smokes + Python ConvoEngine tests pass; Kahlua lint 0 errors. Local commit in `ProjectHoomans`.

---

## Phase R5 — `DynamicTrading` Standalone & `DTHoomans` Expansion Unification
- **Status:** `DONE` (`TEST_VERIFIED` — `DynamicTrading` commits `9d21d6ec` + `b2a1fab2`)
- **Repository:** `DynamicTrading`
- **Deliverables:**
  1. Migrate `DTCommon` (`DTCommon_Server.lua`, `DTCommon_Storage.lua`, `DTCommon_StorageSync.lua`, `DTCommon_ActorLifecycle.lua`, `DTCommon_TraderRepresentationRuntime.lua`) onto `PsychopatzCore.RuntimeRole`, `PsychopatzCore.WorldReadiness`, `PsychopatzCore.TickBus`, `PsychopatzCore.Transport`, and `PsychopatzCore.Util.sort` — deleting all duplicated `isLocalPlayer`/`triggerEvent("OnServerCommand")`/`isServer()`/`isClient()` code.
  2. Migrate `DTAbstract` (`DTAbstract_Server.lua`, `DTAbstract_SurvivorWorldRuntime.lua`) onto `PsychopatzCore.WorldReadiness` and `PsychopatzCore.Transport`, deleting duplicated `firstOnlinePlayer()` anchor polling and local loopback wrappers.
  3. Refactor `DTHoomans` (`DTHoomans_Server.lua`, `DTHoomans_CaravanService.lua`, `DTHoomans_ProviderRuntime.lua`, `DTHoomans_WorldEventProjection.lua`):
     - Cleanly isolate optional `ProjectHoomans` integration behind `PC_Util.safeBoundary`.
     - Subscribe caravan & settlement-trader materialization to `PNC.WorldPopulation.Events.WorldSeedCommitted` (and `Core.WorldReadiness.OnSimulationReady`) so `caravan_faction_*` and `dt.trader.caravan` spawn and persist into `trading/traders_*` identically in SP and Dedicated MP.
     - Route `DTHoomans_Server.lua` commands through `PsychopatzCore.Transport` and trader speech through unified `SpeechTransport`.
     - Modularize oversized `DTHoomans_CaravanService.lua` (38.8 KB) into focused planning/commit/runtime slices.
- **Acceptance Gate (`TEST_VERIFIED` — Dual Profile Mandatory):**
  - **Profile A (Standalone `DynamicTrading` — `PNC == nil`):** SP + Dedicated MP delayed-anchor tests pass bootstrap, radio/abstract trading, `DTCommon.MarketEvents`, storage sync, and trader persistence with 0 `ProjectHoomans` errors.
  - **Profile B (Expanded `DynamicTrading` + `ProjectHoomans`):** SP + Dedicated MP delayed-anchor tests prove `POP_FACTION_*`/`POP_COMMUNITY_*` -> `WorldSeedCommitted` -> `DTHoomans` caravan materialization -> persisted `trading/traders_*` shards, `MarketEvents` world-event projection, and trader ConvoEngine speech parity.
  - Full `DynamicTrading` suite passes; Kahlua lint 0 errors. Local commit in `DynamicTrading`.

---

## Phase R6 — Full 3-Repo Kahlua2 Hardening, Legacy Purge & Parity Acceptance
- **Status:** `DONE` (`TEST_VERIFIED` + `STATIC_ONLY` — `READY FOR USER LIVE TEST`)
- **Repositories:** `psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`
- **Deliverables:**
  1. Run automated static audit across all 3 repos verifying:
     - 0 stray ad-hoc `isServer()`/`isClient()` branches in refactored domains;
     - 0 leftover `triggerEvent("OnServerCommand")` transport copies in migrated modules;
     - 0 bare `table.sort` in all touched/hot-path/persistence files;
     - 0 legacy shims or compatibility wrappers introduced.
  2. Run full regression suites across all 3 repositories:
     - `psychopatzCore`: all Lua smokes + Python unittest suite + ConvoEngine integrity checks.
     - `ProjectHoomans`: full Lua test runner (`tests/run_tests.py`) + ConvoEngine Python suite + `LightweightNPCRuntime` profiler-OFF benchmark non-regression check + `pnc_mp_server_file_guard_smoke.lua`.
     - `DynamicTrading`: full Lua suite (Standalone + Expanded profiles).
  3. Reconcile architecture/system docs (`ProjectHoomans/docs/01_SYSTEM_MAP.md`, `ROADMAP.md`, `PROGRESS.md`, `HANDOFF.md`) to `READY FOR USER LIVE TEST`.
  4. Include a concise **User-Owned Native SP vs. Dedicated MP New-Save Verification Checklist** in `HANDOFF.md`.
- **Acceptance Gate (`TEST_VERIFIED` + `STATIC_ONLY` full closure):**
  - All 3 repositories pass automated suites, `git diff --check` is clean, local commits are cleanly ordered (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`), and `HANDOFF.md` is ready for user native SP/MP playtesting.
