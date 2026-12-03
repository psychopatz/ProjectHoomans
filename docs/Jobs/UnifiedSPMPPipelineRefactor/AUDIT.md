# Audit: Singleplayer vs. Multiplayer Pipeline Consistency & Modularity

Verified directly against live persisted world shards (`~/Zomboid/mod_storage/psychopatzcore/worlds/`), live server logs (`~/Zomboid/coop-console.txt`), and current source across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`.

---

## 1. Save-File Parity Evidence (SP vs. Dedicated/Coop MP)

| Persisted World Artifact | SP Latest (`2026-12-02_21-34-37` / `w-4eb647b3`) | SP Prev (`2026-12-02_18-57-21` / `w-1bff24a4`) | MP Server (`NPCEngine` / `w-e5ba6407`) | MP Client (`NPCEngine_player` / `w-d7d80e71`) | Verified Parity Gap |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Total Shards (`worlds/index.json`)** | 54 shards | 56 shards | **13 shards** | 3 shards | MP server never created actor or trading buckets |
| **`core/survivor_world_static`** | `15,475 B` — 14 factions (`POP_FACTION_0000001..5`), 48 sites/communities (`POP_COMMUNITY_0000001..5`), 10 groups, 32 NPCs | `20,343 B` — populated AI factions, communities, groups, NPCs | `6,920 B` — **0 AI factions**, **0 AI settlements**, only building site stubs (`aloc_community_site_building_*`) | Absent | Site discovery ran in MP, but zero AI factions/settlements committed |
| **`core/survivor_world_dynamic`** | `4,921 B` (`POP_GROUP_0001001..4`, `agroup_*`, 18 dynamic entries) | `8,557 B` (13 factions, 12 communities, 10 groups, 24 NPCs) | **`97 B`** (empty: `{ entries = {}, revision, schemaVersion }`) | Absent | Zero dynamic AI groups exist in MP |
| **`core/actors_{hot,cold}_b00..b15`** | **32 bucket files** (AI + companion actors) | **32 bucket files** | **0 files** | Absent | Zero Core population actors persisted in MP |
| **`trading/traders_*`** | **5 files** (`caravan_faction_*`, `dt.trader.caravan`) | **5 files** | **0 files** | Absent | Zero DynamicTrading caravans persisted in MP (note: `DTCommon`/`DTHoomans` were also inactive on that specific MP save, but MP anchor/readiness gaps affect both standalone and expanded DT) |
| **`hoomans/interaction_lifecycle`** | `29,968 B` (active threads & beats) | `38,371 B` | `32,429 B` (active threads & beats) | Absent | Server-side ConvoEngine creates beats in both SP and MP; SP silence stems from stimulus, provenance, budget, and delivery divergence |

---

## 2. Verified Line-Level Root Causes

### Root Cause A — MP AI Faction / Settlement / Group / Actor Starvation (`CORE_GENERATION_REQUIRED`)
Captured verbatim in `~/Zomboid/coop-console.txt`:
- `f:0 st:33,877,636`: `[PopulationDirector] event=INITIALIZED players=0 starterPending=true startupGraceUntil=2.5`
- `f:18 st:34,030,970-975` (immediately after player joins, `players=1`):
  - `STARTER_SETTLEMENT_QUEUED discovered=2`
  - `SUPPRESSION_CHANGED kind=SETTLEMENT reason=CORE_GENERATION_REQUIRED`
  - `GENERATION_COMMIT_FAILED generationID=POP_COMMUNITY_0000001 kind=SETTLEMENT reason=CORE_GENERATION_REQUIRED`
  - `SUPPRESSION_CHANGED kind=GROUP reason=CORE_GENERATION_REQUIRED`
  - `GENERATION_COMMIT_FAILED generationID=POP_GROUP_0000002 kind=GROUP reason=CORE_GENERATION_REQUIRED`
- Repeats indefinitely across `f:2310`, `f:2918`, `f:4087`, `f:5899` (`worldHour=3.002` through `4.504`) for `POP_GROUP_0000003/5/9` and `POP_COMMUNITY_0000004/6/10`.

**Exact Code Chain:**
1. **`PsychopatzSurvivorWorldBootstrapServer.lua:66-135`:**
   - `OnServerStarted` invokes `Server.EnsureRuntime()` when 0 players are connected on dedicated/coop MP. `firstPlayer()` returns `nil, nil`, so `EnsureRuntime()` aborts with `survivor_world_bootstrap_anchor_unavailable`.
   - The retry hook `Server.OnCreatePlayer(player)` has **two compounding defects**:
     1. In PZ, `Events.OnCreatePlayer` passes `(playerIndex, player)` — `player` is the 2nd argument, not the 1st (`pointFromPlayer(0)` returns `nil`, accidentally working in SP only because `firstPlayer()` falls back to `getSpecificPlayer(0)`).
     2. On a dedicated/coop MP server JVM, `Events.OnCreatePlayer` **does not fire on the server** when remote players join — players appear in `getOnlinePlayers()` / `OnClientCommand`. Thus `SurvivorWorldBootstrapServer.EnsureRuntime()` **never runs again** in MP.
2. **`PNC_CoreSurvivorWorldAdapter.lua:305-318` (`Adapter.CanCommitGeneratedPlans()`):**
   - Attempts a silent `pcall(extensions.ActivateCutover)` whose failure reason is discarded without logging, then checks `World.Bootstrap.CommitCommunityPlan`, `CommitGroupPlan`, `extensions.Active == true`, and `PsychopatzCore.Actors.DefaultRegistry ~= nil`.
   - When `extensions.ActivateCutover()` fails or `SurvivorWorld` is unbootstrapped, `PNC_SettlementGenerator_Commit.lua:20` and `PNC_GroupGenerator_Commit.lua:20` return `CORE_GENERATION_REQUIRED`, and `PNC_PopulationDirector_QueueProcessing.lua:80-89` suppresses the sector and drops the request (never re-queuing once Core becomes ready).
3. **`PNC_Server_Lifecycle.lua:25-115`:**
   - Calls `bootstrapServer.EnsureRuntime()`, `CoreSurvivorWorldAdapter.ReconcileExistingWorld()`, and `PNC.WorldDirector.Initialize(true)` unconditionally at `OnServerStarted` with no player-anchor readiness barrier.

### Root Cause B — ConvoEngine SP Silence & SP/MP Behavioral Drift
Even though `hoomans/interaction_lifecycle` is populated in SP, five verified SP-vs-MP divergences suppress or break ConvoEngine consistency in SP:
1. **Server Speech Interaction Recording Explicitly Disabled in SP (`PNC_Network_Server_Social.lua:86-90`):**
   - `ensureNPCSpeechInteraction` gates on `if not (isServer and isServer()) and not injurySP then return nil end` instead of `RuntimeRole.AllowsServerCode()`.
   - In MP (`isServer() == true`), every NPC speech beat records a server `InteractionLifecyclePersistence` envelope and attaches `ambient.interaction`, `ambient.offerIDs`, and `ambient.factRefs`. In SP (`isServer() == false`), **all non-injury NPC speech beats drop server provenance and return `nil`**.
2. **Missing SP Loopback on Emote Results (`PNC_Network_Server_Social.lua:205-217`):**
   - `Network.SendPlayerEmoteInteractionResult` only sends when `isServer and isServer() and targetPlayer and sendServerCommand`; in SP it unconditionally returns `false`.
3. **SP Capability Eligibility Bug (`PC_CapabilityResolver.lua:12-18`):**
   - Checks `if RuntimeRole.IsServer and RuntimeRole.IsServer() then roles.server = true end` instead of `RuntimeRole.AllowsServerCode()`. In SP (`IsClient() == false`, `IsServer() == false`), `roles.server` stays `nil/false`, rejecting `roles = { server = true }` capabilities (such as `core.currency_server`) even though SP is server-authoritative.
4. **Synchronous Re-Entrant SP Loopback vs. Async MP Delivery (`PNC_Network_Server_Transport.lua:36-38`, plus 46 `triggerEvent("OnServerCommand", ...)` sites in ProjectHoomans & 6 in DynamicTrading):**
   - In SP, `triggerEvent("OnServerCommand", ...)` executes synchronously **inside** `Server.OnTick` (re-entering client presentation/UI/SocialFlavorClient mid-server-tick while `H.InTick == true`), whereas MP delivers asynchronously on the client frame.
   - Ad-hoc `isClient()` guards in `PNC_ConversationLifecycle.lua:14`, `PNC_ConversationSafety.lua:39`, `PNC_ConversationComposer_Runtime.lua:169`, `PNC_ClientWorldSoundMirror.lua:120`, and `PNC_NPCVoice*.lua` diverge whenever `isClient() == false` in SP.
5. **SP vs. MP Engine Event & Tick-Budget Divergence:**
   - `PNC_SemanticDialogueBeats_Environment.lua:960-963` hooks `Events.OnAmbientSound` only (`AmbientSoundManager` on MP server), missing SP `AmbientStreamManager` / `OnWorldSound` occurrences (unlike `PNC_SemanticBeats_HouseAlarm.lua`, which already had to patch around SP `zombie.iso.Alarm` not being exposed to `instanceof`).
   - `PNC_Server_SubsystemPumps.lua:311` gates `server_finish.dialogue_beats` behind `canRunBackgroundStage("server_finish.dialogue_beats")` (8ms shared budget). In SP, server ticks share the JVM/frame with client rendering and UI, causing frequent beat-pump deferrals that never occur on a dedicated MP server.
   - `PNC_SemanticSpeechTransport_Resolve.lua:80-89` drops beats silently on strict 12-tile / same-Z / `CanSeeWorldObject` LOS checks without unified SP/MP audit visibility unless `BeatsAudit` is manually enabled.

### Root Cause C — `DynamicTrading` Standalone & `DTHoomans` Expansion Fragmentation
- `DTCommon_Server.lua:38-53`, `DTAbstract_Server.lua:50-65`, and `DTHoomans_Server.lua:110-126` each copy-paste separate `isLocalPlayer` + `triggerEvent("OnServerCommand")` + `sendServerCommand` helpers.
- `DTCommon_StorageSync.lua:27-35, 117-155` hand-rolls `isDedicatedOrListenServer()` / `isPureClient()` and binds raw `Events.OnTick` and `Events.OnCreatePlayer` (with `(_, player)`).
- `DTAbstract_SurvivorWorldRuntime.lua:101-130` duplicates player-anchor resolution (`firstOnlinePlayer`) and `SurvivorWorld.Bootstrap.EnsureRuntime` calls directly instead of subscribing to a single Core readiness barrier.
- `DTHoomans` caravan/settlement materialization depends on `ProjectHoomans` factions/settlements existing; when MP `PopulationDirector` fails with `CORE_GENERATION_REQUIRED`, `DTHoomans` caravans cannot spawn in MP either.

---

## 3. Three-Repository Structural & Kahlua2 Metrics (Baseline)

Measured directly across `Contents/mods/` Lua trees on `2026-12-03`:

| Metric | `psychopatzCore` (545 files / 124,366 LOC) | `ProjectHoomans` (3,732 files / 667,346 LOC) | `DynamicTrading` (105 files / 28,151 LOC) | Architectural Action |
| :--- | :---: | :---: | :---: | :--- |
| **`isServer()` call sites** | 25 | 163 | 7 | Replace with `PsychopatzCore.RuntimeRole` capabilities |
| **`isClient()` call sites** | 15 | 49 | 3 | Replace with `PsychopatzCore.RuntimeRole` capabilities |
| **`server/` `getSpecificPlayer(0)`** | 5 (4 files) | 11 (8 files) | 5 (4 files) | Replace with `Core.Runtime` / `Core.Players` helpers |
| **Raw `Events.OnTick`** | 51 | 131 | 21 | Consolidate hot/background tickers onto `PsychopatzCore.TickBus` |
| **Raw `OnServerStarted` / `OnGameStart` / `OnCreatePlayer`** | 3 / 28 / 18 | 13 / 34 / 16 | 3 / 25 / 3 | Route world/authority startup through `Core.WorldReadiness` |
| **Scattered `triggerEvent("OnServerCommand")`** | 0 | 46 | 6 | Consolidate into `PsychopatzCore.Transport` |
| **`table.sort` call sites** | 180 (107 files) | 532 (367 files) | 42 | Migrate hot/persistence/refactored paths to `PsychopatzCore.Util.sort` |
| **`instanceof` call sites** | 8 (5 files) | 47 (32 files) | 0 | Replace unexposed-class checks with `PC_Util.isClass` / method probes |
| **`pcall` / `xpcall` call sites** | 523 (166 files) | 1,496 (560 files) | 157 | Remove control-flow `pcall` in refactored domains; keep boundary containment only |

**Monolithic Hotspots Targeted for Modular Decomposition:**
- `ProjectHoomans`: `PNC_Persistence_CoreProvider.lua` (2,534 LOC), `PNC_CommunityExcursionService.lua` (1,548 LOC), `PNC_SemanticBeats_CompanionNeeds.lua` (1,379 LOC), `PNC_SocialEventHooks_CombatAdapter_Awareness.lua` (1,102 LOC), `SceneAdopters.lua` (1,007 LOC), `PNC_SemanticDialogueBeats_Environment.lua` (970 LOC), `PNC_SemanticBeats_GroupItemShare.lua` (929 LOC), `PNC_SemanticBeats_StrangerEncounters.lua` (890 LOC).
- `DynamicTrading`: `DTHoomans_CaravanService.lua` (38.8 KB), `DTHoomans_Server.lua` (28.1 KB), `DTCommon_StorageSync.lua` + `DTCommon_Server.lua` transport duplication.

---

## 4. Existing `psychopatzCore` Foundations to Reuse (Do Not Duplicate)
- `PsychopatzCore/Runtime/PC_RuntimeRole.lua` — Already exists; extend with explicit capability queries (`HasServerAuthority`, `HasLocalClient`, `HasRemoteClients`, `GetMode`) and fix `PC_CapabilityResolver.lua:16`.
- `PsychopatzCore/Collections/PC_Util.lua` — Already provides iterative heapsort `Util.sort(list, comp)` and buffer pool helpers (`clearArray`, `clearTable`, `acquireBuffer`, `releaseBuffer`); extend with `hasMethod`, `className`, `assertFlatPayload`, and `safeBoundary`.
- `PsychopatzCore/Events/PC_TickBus.lua` — Already provides `TickBus`, `RenderBus`, and `CreateBus(eventName)` with `isActive` filtering and `Util.sort` priority ordering; extend with `ZombieUpdateBus`, `ChunkLoadBus`, and `EngineSignals` normalizer.
- `PsychopatzCore/Storage/PsychopatzStoreManager.lua` & `PsychopatzWorldAnchor.lua` — Already provide unified ModStorage world mounting and binary shard persistence.

---

## 5. R0 Baseline Verification & Frozen Per-Phase Edit/Delete Manifest (`2026-12-03`)

### 5.1 Clean Baseline Test & Lint Results
| Repository | `HEAD` | Lua Tests | Python Tests | `pz-verify --kahlua --severity ERROR` |
| :--- | :--- | :--- | :--- | :--- |
| `psychopatzCore` | `f41f6c65` | `228/230` parallel (`229/230` effective; soak passes standalone in 18.46s; 1 pre-existing fail: `psychopatz_map_debug_tools_smoke.lua:153`) | `tools/profiler/tests`: `57/57 OK`; `tools/semantic_harness/tests`: 73 pre-existing `codebuilder` import errors + 1 live-PZ assertion | 529 scanned, 1 pre-existing error (`ConvoDSL_PlanCompiler.lua:504`) |
| `ProjectHoomans` | `dd5dd579a` | **`1238/1238 PASS`** (66.88s, 8 workers; `pnc_population_director_smoke.lua` & `pnc_mp_server_file_guard_smoke.lua` pass) | N/A | 3708 scanned, 1 pre-existing error (`PNC_EnginePathPlanner_FloorAssist.lua:2`) |
| `DynamicTrading` | `8c09235e` | `94/97 PASS` (3 pre-existing fails: `dt_actor_lifecycle_gc_adoption_smoke.lua` `PNC_WorldClock` path, `dt_m9b_recovery_runtime_smoke.lua:147`, `dt_trader_roster_conversation_smoke.lua:109`) | N/A | 105 scanned, **0 errors** |

> **Why `pnc_population_director_smoke.lua` passed despite the live MP bug:** The existing smoke sets `isServer() = true` with pre-populated mock players and a mocked `CoreWorld` adapter—it never simulates Dedicated MP `OnServerStarted` with 0 players followed by a delayed remote player join through `PsychopatzSurvivorWorldBootstrapServer` + `PNC_CoreSurvivorWorldAdapter`. R3 adds an explicit dual-topology SP + Delayed-Connect Dedicated MP test covering that real chain.

### 5.2 Frozen Line-Level Inspection of Monolithic Targets
- `SceneAdopters.lua` (1,007 LOC): Spatial/audience utilities (L60–204), combat/knowledge/excursion context builders (L205–374), provider registration (L375–534), social submit/resume delivery (L535–660), event triggers `OnHordeTransition`/`OnWorldKnowledgeFact`/`OnTaskEvent`/`OnExcursionChanged` (L700–1007). **R4 split:** `SceneAdopters_Context.lua`, `SceneAdopters_Providers.lua`, `SceneAdopters_Triggers.lua`, thin `SceneAdopters.lua` coordinator.
- `PNC_SocialEventHooks_CombatAdapter_Awareness.lua` (1,102 LOC): Encounter intent & audit/relationship helpers (L58–282), horde banding & spatial fact builders (L283–484), emission pipeline (L503–865), public triggers `ObserveZombieHorde`/`RecordZombieStaminaRetreat` (L866–1102). **R4 split:** `PNC_SocialEventHooks_CombatAdapter_Awareness_Facts.lua`, `PNC_SocialEventHooks_CombatAdapter_Awareness_Emit.lua`, thin `PNC_SocialEventHooks_CombatAdapter_Awareness.lua` facade.
- `DTHoomans_CaravanService.lua` (1,001 LOC): Capacity/role/lookup helpers (L55–290), faction creation/cleanup & native spec construction (L291–540), member config & finalization (L541–888), public `FindPriorityShortageSettlement`/`GetPendingDebug`/`Spawn` (L889–1001). **R5 split:** `DTHoomans_CaravanService_Spec.lua`, `DTHoomans_CaravanService_Finalize.lua`, thin `DTHoomans_CaravanService.lua` coordinator.
- `CanCommitGeneratedPlans` / `ActivateCutover` callers (8 files): `PNC_CoreSurvivorWorldAdapter.lua`, `PNC_SurvivorWorldExtensions_Cutover.lua`, `PNC_GroupGenerator_Commit.lua`, `PNC_SettlementGenerator_Commit.lua`, `PNC_FactionService_WorldView.lua`, `PNC_CommunityService_WorldView.lua`, `PNC_ServerDebugCommandHandler_Core.lua`, `PNC_CoreWorldDiscoveryAdapter.lua`.

### 5.3 Frozen Per-Phase Edit & Deletion Manifest
- **R1 (`psychopatzCore`):**
  - Edit: `PC_RuntimeRole.lua`, `PC_CapabilityResolver.lua`, `PC_Util.lua`, `PC_TickBus.lua`, `PsychopatzSurvivorWorldBootstrapServer.lua`, `00_PsychopatzCore_Init.lua`, `PsychopatzActorProjectionServer.lua`, `PsychopatzActorKnowledgeServer.lua`, `PsychopatzSurvivorWorldDiscoveryServer.lua`, `PsychopatzPZWorldEventAdapter.lua`.
  - Add: `PC_Players.lua`, `PC_WorldReadiness.lua`, `PC_EngineSignals.lua`, R1 Lua smoke test(s).
  - Delete: Raw broken `OnServerStarted` / `OnCreatePlayer(player)` race in `PsychopatzSurvivorWorldBootstrapServer.lua`, ad-hoc `isServer()`/`getSpecificPlayer(0)` branches in touched Core servers.
- **R2 (`psychopatzCore`):**
  - Add: `PC_Transport.lua`, R2 dual-topology transport smoke test.
  - Edit: `PC_CapabilityCatalog.lua`, `PC_SharedComposition.lua`, `00_PsychopatzCore_Init.lua`, Core world-anchor/projection server/client emitters as appropriate.
- **R3 (`ProjectHoomans`):**
  - Edit/Modularize: `PNC_Server_Lifecycle.lua`, `PNC_CoreSurvivorWorldAdapter.lua`, `PNC_SurvivorWorldExtensions_Cutover.lua`, `PNC_PopulationDirector_*` (clean `Public`/`Internal` split + `ReadinessGate`), `PNC_SettlementGenerator_Commit.lua`, `PNC_GroupGenerator_Commit.lua`.
  - Add: `PNC.WorldPopulation.Events.WorldSeedCommitted` publisher, R3 dual-topology SP + Delayed-Connect Dedicated MP generation parity smoke test.
  - Delete: Silent `pcall(extensions.ActivateCutover)` swallowing and permanent `CORE_GENERATION_REQUIRED` suppression latching.
- **R4 (`ProjectHoomans`):**
  - Edit: `PNC_Network_Server_Social.lua`, `PNC_Network_Server_Transport.lua`, `PNC_Client.lua`, `PNC_SemanticDialogueBeats_Environment.lua`, `PNC_SemanticBeats_HouseAlarm.lua`, `PNC_Server_SubsystemPumps.lua`, `PNC_Server_RecordProcessing.lua`, `PNC_ConversationLifecycle.lua`, `PNC_ConversationSafety.lua`, `PNC_ConversationComposer_Runtime.lua`, `PNC_NPCVoice*.lua`, `PNC_SemanticSpeechPresentation*.lua`, `PNC_BeatsAudit*`.
  - Decompose: `SceneAdopters.lua`, `PNC_SocialEventHooks_CombatAdapter_Awareness.lua`.
  - Delete: SP-excluding `isServer()` gate in `ensureNPCSpeechInteraction`, missing SP loopback branches, scattered `triggerEvent("OnServerCommand")` transport helpers in migrated modules, raw `OnAmbientSound`/`OnWorldSound` split watchers.
- **R5 (`DynamicTrading`):**
  - Edit: `DTCommon_Server.lua`, `DTCommon_Storage.lua`, `DTCommon_StorageSync.lua`, `DTCommon_ActorLifecycle.lua`, `DTCommon_TraderRepresentationRuntime.lua`, `DTAbstract_Server.lua`, `DTAbstract_SurvivorWorldRuntime.lua`, `DTHoomans_Server.lua`, `DTHoomans_ProviderRuntime.lua`, `DTHoomans_WorldEventProjection.lua`.
  - Decompose: `DTHoomans_CaravanService.lua`.
  - Add: Dual-profile (Standalone `PNC == nil` + Expanded `ProjectHoomans`) SP + Delayed-Connect Dedicated MP smoke tests.
  - Delete: Duplicated `send()`/`isLocalPlayer()`/`triggerEvent("OnServerCommand")` helpers in `DTCommon_Server`, `DTAbstract_Server`, `DTHoomans_Server`, duplicated `firstOnlinePlayer()` polling in `DTAbstract_SurvivorWorldRuntime`, ad-hoc `isDedicatedOrListenServer()`/`isPureClient()` in `DTCommon_StorageSync`.
- **R6 (All 3 Repos):** Static audit, full 3-repo regression + benchmark non-regression checks, `docs/01_SYSTEM_MAP.md` & job doc closure.
