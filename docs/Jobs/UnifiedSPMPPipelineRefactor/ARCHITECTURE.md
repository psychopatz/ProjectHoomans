# Architecture: Unified SP/MP Pipeline & Kahlua2-Safe Modularization

## 1. Architectural Invariants
1. **Single Authority, Zero Split Systems:** Every gameplay-mutating and presentation-driving workflow executes one authoritative path (`Request -> Authority Validate -> Authority Mutate -> Unified Transport -> Client Receive`) across Singleplayer, Listen-Host, and Dedicated Multiplayer.
2. **Mechanisms in `psychopatzCore`, Policy in Adopters:** `psychopatzCore` owns reusable PZ runtime mechanisms and never imports gameplay policy or symbols from `ProjectHoomans` or `DynamicTrading`.
3. **Reuse First:** Extend existing Core modules (`PC_RuntimeRole`, `PC_Util`, `PC_TickBus`, `PsychopatzStoreManager`) rather than creating parallel buses, utilities, or networking frameworks.
4. **Dual-Mode `DynamicTrading` Independence:** `DynamicTrading` (`DTCommon` + `DTAbstract`) must operate cleanly with `psychopatzCore` alone (zero hard dependency on `ProjectHoomans`), while `DTHoomans` attaches cleanly as a bounded optional expansion when `ProjectHoomans` is loaded.
5. **Coarse Public APIs, Fine Internal Slices:** Refactored domains expose compact `Public` entry points (`Commands`, `Queries`, `Events`, `Diagnostics`) and organize internal mechanics into small, single-responsibility modules (aiming for <= 350 LOC per refactored slice) so any behavior can be audited or modified by inspecting 2–4 files.
6. **Clean-Slate Cutover (No Shims):** Target is a clean new save. When a subsystem migrates onto the unified pipeline, delete its old `isServer()`/`isClient()` guesses, duplicate transport helpers, and pre-anchor suppression latches in the same phase.
7. **Boundary Fault Containment:** Do not use `pcall` for control flow or input validation. Guard true integration boundaries (bus dispatch, transport receive, persistence flush, optional cross-mod callbacks) with `PC_Util.safeBoundary` so a fault in one subsystem degrades cleanly with one diagnostic record while keeping the rest of the world alive.

---

## 2. Layer 1 — `psychopatzCore` Unified Runtime Mechanisms

### 2.1 `PC_RuntimeRole` & `PC_CapabilityResolver` (Topology Contract)
Extend `common/media/lua/shared/PsychopatzCore/Runtime/PC_RuntimeRole.lua` into the single source of truth for topology capabilities:

| Function | SP (`isClient=F, isServer=F`) | Listen-Host (`isClient=T, isServer=T`) | Dedicated Server (`isClient=F, isServer=T`) | Remote MP Client (`isClient=T, isServer=F`) |
| :--- | :---: | :---: | :---: | :---: |
| `HasServerAuthority()` (alias `AllowsServerCode()`) | `true` | `true` | `true` | `false` |
| `HasLocalClient()` (alias `AllowsClientCode()`) | `true` | `true` | `false` | `true` |
| `HasRemoteClients()` | `false` | `true` | `true` | `false` |
| `IsLocalPlayer(player)` | `true` for local `IsoPlayer` | `true` for host's local `IsoPlayer` | `false` | `true` for local `IsoPlayer` |
| `GetMode()` (diagnostics only) | `"SINGLEPLAYER"` | `"LISTEN_HOST"` | `"DEDICATED_SERVER"` | `"REMOTE_CLIENT"` |

**Mandatory Core Fix (`PC_CapabilityResolver.lua:12-18`):**
- Set `roles.server = true` whenever `RuntimeRole.HasServerAuthority()` (`AllowsServerCode()`) is `true` — fixing the bug where server-role capabilities are rejected in Singleplayer.

**Canonical Player Iteration (`PsychopatzCore/Runtime/PC_Players.lua`):**
- Provides `ForEachAuthorityPlayer(fn)`, `GetFirstAuthorityPlayer()`, `GetLocalClientPlayer()`, and `GetPlayerAnchor(player)` using one Kahlua2-safe implementation across SP, Listen-Host, and Dedicated MP (eliminating scattered `getSpecificPlayer(0)` calls in `server/`).

### 2.2 `PC_WorldReadiness` (4-Stage Deterministic Readiness FSM)
New Core module: `common/media/lua/shared/PsychopatzCore/Runtime/PC_WorldReadiness.lua` (exposed as `PsychopatzCore.WorldReadiness`).

Replaces ad-hoc `OnServerStarted` / `OnGameStart` / `OnCreatePlayer` races across all 3 repositories:

```text
BOOTING
  │  (OnInitGlobalModData / OnServerStarted / OnGameStart)
  ▼
PERSISTENCE_LOADED
  │  Mounts PsychopatzStoreManager worldUuid, loads persisted registries,
  │  binds command handlers. NEVER runs anchor-dependent generation here.
  │
  │  (First valid player anchor detected via:
  │   - immediate local player in SP / Listen-Host,
  │   - OnCreatePlayer(playerIndex, player) in SP / Listen-Host,
  │   - OnClientCommand or bounded TickBus probe of getOnlinePlayers() on Dedicated MP)
  ▼
WORLD_ANCHORED
  │  Runs registered WorldAnchor initializers in deterministic priority order:
  │    1. PsychopatzCore.Actors.RuntimeStore.Load()
  │    2. PsychopatzCore.SurvivorWorldBootstrapServer.EnsureRuntime({ anchor })
  │    3. Registered adopter reconcilers (e.g., ProjectHoomans SurvivorWorldExtensions cutover)
  ▼
SIMULATION_ACTIVE
     Emits OnSimulationReady(context) and replays immediately to late subscribers.
     PopulationDirector, DynamicTrading (standalone + expanded), and ConvoEngine
     directors activate strictly at or after SIMULATION_ACTIVE.
```

**Invariants:**
- Dedicated MP with 0 connected players stays cleanly in `PERSISTENCE_LOADED` until the first player connects — zero failed bootstrap attempts and zero permanent suppression latches.
- `OnCreatePlayer` handlers always accept `(playerIndex, player)` (2nd argument is the `IsoPlayer`), never `(player)`.
- Full `Reset()` hook on `OnResetLua` / world unmount so relogs and save switches start clean.

### 2.3 `PC_Transport` (Unified Server ↔ Client Envelope)
New Core module: `common/media/lua/shared/PsychopatzCore/Runtime/PC_Transport.lua` (exposed as `PsychopatzCore.Transport`).

Replaces the 52+ scattered `triggerEvent("OnServerCommand", ...)` / `sendServerCommand` / `isLocalPlayer` copies across `ProjectHoomans` and `DynamicTrading`.

**Public API:**
- `Transport.RegisterServerHandler(moduleId, command, handlerFn)`
- `Transport.RegisterClientHandler(moduleId, command, handlerFn)`
- `Transport.SendToAuthority(moduleId, command, payload, player)`
  - Remote MP Client: sends via `sendClientCommand(player, moduleId, command, payload)`.
  - SP / Listen-Host (`HasServerAuthority() and HasLocalClient()`): enqueues onto a bounded in-process authority loopback queue drained into the exact same server handler at tick boundary.
- `Transport.SendToClient(player, moduleId, command, payload, opts)`
  - If `RuntimeRole.IsLocalPlayer(player)` (or SP local delivery): enqueues onto the bounded client loopback queue drained at the end of the current step into the exact same client handler (**eliminating mid-tick re-entrancy** and ensuring SP never skips handlers gated on `isClient()`).
  - If remote MP player (`HasRemoteClients()`): sends via `sendServerCommand` (honoring chunk/payload-budget guards and `NPCReplicationScaling` revision/incarnation contracts when `opts.chunked` or custom sender is supplied).
- `Transport.BroadcastToPlayers(playersOrFilter, moduleId, command, payload, opts)`
  - Iterates authoritative players via `PC_Players` and dispatches each recipient through `SendToClient`.
- `Transport.FlushLoopback(budget)` — Drains bounded loopback queues at end-of-step (automatically attached to `TickBus` plus explicit synchronous flush helper for headless tests).

**Invariants:**
- Every registered handler executes inside `PC_Util.safeBoundary` so a broken presentation or trade command handler logs once, increments degradation telemetry, and never aborts sibling packets.
- In debug/test mode, `PC_Util.assertFlatPayload(payload)` rejects userdata, functions, cyclic references, or mixed sparse keys before transmission.

### 2.4 `PC_TickBus` & `PC_EngineSignals` (Consolidated Buses & SP/MP Signal Normalizer)
Extend `common/media/lua/shared/PsychopatzCore/Events/PC_TickBus.lua` and add `PC_EngineSignals.lua`:

- **Consolidated Buses (`PC_TickBus.lua`):**
  - Existing: `TickBus` (`OnTick`), `RenderBus` (`OnPreUIDraw`).
  - Add: `ZombieUpdateBus` (`OnZombieUpdate`), `ChunkLoadBus` (`LoadGridsquare`).
  - Every subscriber supports `isActive` predicates and priority ordering via `PC_Util.sort`; empty buses auto-detach from PZ `Events`.
- **SP/MP Engine Signal Normalizer (`PC_EngineSignals.lua`):**
  - Registers once for both SP and MP engine sound/environment events (`OnAmbientSound`, `OnWorldSound`, `OnDeviceText`, `OnThunderEvent`, utility transitions) and normalizes them into typed, deduplicated signals (`WORLD_SOUND`, `AMBIENT_META`, `HOUSE_ALARM`, `DEVICE_TEXT`, `WEATHER_THUNDER`).
  - Resolves Build 42 SP vs. MP Java class differences in one place (e.g., `typeof(src)` / `getClassSimpleName(src)` for `zombie.iso.Alarm` in SP vs. `"burglar2"` in MP `OnAmbientSound`).
  - Provides `PC_EngineSignals.GetWorldAgeHours()` as the canonical simulation clock.

### 2.5 `PC_Util` Kahlua2-Native Safety Extensions
Extend `common/media/lua/shared/PsychopatzCore/Collections/PC_Util.lua`:
- Keep `Util.sort` (iterative heapsort), `Util.clearArray`, `Util.clearTable`, `Util.acquireBuffer`, `Util.releaseBuffer`.
- Add:
  - `Util.sortedKeys(tbl, outList, comp)` — populates a caller-supplied array and sorts with `Util.sort` (zero bare `table.sort`).
  - `Util.hasMethod(obj, name)` — safe Java/table method probe without `pcall`.
  - `Util.className(obj)` — Kahlua2-safe class name lookup using `typeof` / `getClassSimpleName` before falling back to `type(obj)`.
  - `Util.assertFlatPayload(tbl, maxDepth)` — iterative (non-recursive) payload flatness checker for test/debug validation.
  - `Util.safeBoundary(boundaryId, fn, ...)` — structured boundary fault containment with one-shot/rate-limited error logging and `DEGRADED` status tracking.

---

## 3. Layer 2 — `ProjectHoomans` Modular Domain Architecture

### 3.1 World Bootstrap & `PopulationDirector`
- **Single Readiness Entry Point:** `PNC_Server_Lifecycle` registers its load phase on `Core.WorldReadiness.OnPersistenceLoaded` and its world-anchor reconciliation (`PNC.SurvivorWorldExtensions.ActivateCutover`, `CoreSurvivorWorldAdapter.ReconcileExistingWorld`, `PNC.WorldDirector.Initialize`) on `Core.WorldReadiness.OnWorldAnchored` / `OnSimulationReady`.
- **Clean `PopulationDirector` Split:**
  - `Public`: `PNC_PopulationDirector_API.lua`, `PNC_PopulationDirector_Diagnostics.lua`
  - `Internal`: `ReadinessGate.lua`, `SiteDiscovery.lua`, `QueueProcessing.lua`, `SettlementCommit.lua`, `GroupCommit.lua`
- **No Permanent `CORE_GENERATION_REQUIRED` Latch:**
  - `CoreSurvivorWorldAdapter.CanCommitGeneratedPlans()` never silently swallows `ActivateCutover()` errors via bare `pcall`; it returns explicit `(ok, reason)` diagnostics and activates cleanly at `WORLD_ANCHORED`.
  - If a generation request arrives before `SIMULATION_ACTIVE`, `ReadinessGate` holds it in `WAITING_WORLD_ANCHOR` (not failed/suppressed) and automatically drains it when `OnSimulationReady` fires.
- **Public Expansion Event:** Emit `PNC.WorldPopulation.Events.WorldSeedCommitted` (replayable to late subscribers) once initial AI factions, settlements, and groups are committed so `DTHoomans` can materialize faction caravans deterministically in both SP and MP.

### 3.2 `ConvoEngine` Unified Pipeline (Stimulus → Director → SpeechTransport → Presentation/Voice)
- **Preserve Two Strict Runtime Lanes:**
  - **Interactive Scenes (`sceneID`):** Durable multi-turn player/NPC exchanges.
  - **Transient Beats (`threadID`):** Bounded situational barks with zero durable bloat.
- **Fix Every Verified SP/MP ConvoEngine Break:**
  1. `ensureNPCSpeechInteraction` (`PNC_Network_Server_Social.lua`) gates on `RuntimeRole.HasServerAuthority()` instead of `isServer()` — restoring full interaction provenance, `offerIDs`, and `factRefs` in SP.
  2. `Network.SendPlayerEmoteInteractionResult` and `Network.SendConversationRelationship` / `SendSocialGreeting` / `SendCombatEncounterIntentState` all dispatch through `PsychopatzCore.Transport.SendToClient`, guaranteeing identical delivery in SP, Listen-Host, and Dedicated MP.
  3. `PNC_SemanticDialogueBeats_Environment` and `PNC_SemanticBeats_HouseAlarm` subscribe to `PsychopatzCore.EngineSignals` instead of raw `Events.OnAmbientSound` / `Events.OnWorldSound` splits.
  4. `PNC_Server_SubsystemPumps` gives `dialogue_beats` a dedicated bounded cadence guard (fairness ceiling so shared SP client+server frames cannot starve beats behind 8ms background deferrals).
  5. `PNC_ConversationLifecycle`, `PNC_ConversationSafety`, `PNC_ConversationComposer_Runtime`, and `PNC_NPCVoice*` replace ad-hoc `isClient()` / `isServer()` checks with `RuntimeRole.HasLocalClient()` / `RuntimeRole.HasServerAuthority()`.
- **Decompose Monolithic Adapters:**
  - Split `SceneAdopters.lua` (1,007 LOC) and `PNC_SocialEventHooks_CombatAdapter_Awareness.lua` (1,102 LOC) into focused, small signal adapters (Combat, Medical, WorldEnvironment, CoPresence, Trade) that emit typed `SemanticEngineEvents` without owning transport or policy tables.
- **Unified `BeatsAudit` Telemetry:**
  - Zero allocations when OFF; when ON, logs structured drop/delivery reasons (`WAITING_ANCHOR`, `BUDGET_DEFERRED`, `CAN_HEAR_RANGE`, `CAN_HEAR_Z`, `CAN_HEAR_LOS`, `COOLDOWN`, `LOOPBACK_QUEUED`, `SOCKET_SENT`, `CLIENT_ACCEPTED`, `VOICE_PLAYED`).

---

## 4. Layer 3 — `DynamicTrading` Standalone & `DTHoomans` Expansion Architecture

### 4.1 Standalone Mode (`psychopatzCore` + `DTCommon` + `DTAbstract`)
- **Zero `ProjectHoomans` Dependency:** Must load and pass full SP + Dedicated MP suites with `PNC == nil`.
- **Unified Bootstrap:** `DTCommon` and `DTAbstract_SurvivorWorldRuntime` subscribe to `PsychopatzCore.WorldReadiness.OnPersistenceLoaded` (load trader/market/event stores) and `OnSimulationReady` (bootstrap standalone Core SurvivorWorld traders/caravans using the canonical player anchor — deleting duplicated `firstOnlinePlayer()` polling).
- **Unified Transport & Projection:**
  - Replace duplicated `send()` / `isLocalPlayer()` helpers in `DTCommon_Server.lua` and `DTAbstract_Server.lua` with `PsychopatzCore.Transport`.
  - Migrate `DTCommon_StorageSync.lua` onto `PsychopatzCore.RuntimeRole`, `PsychopatzCore.TickBus`, and `PsychopatzCore.Transport`.
  - Keep merchant stock/budgets strictly owned by `DynamicTrading` (never merged into Core `ActorInventory`).

### 4.2 Expansion Mode (`psychopatzCore` + `ProjectHoomans` + `DTCommon` + `DTHoomans`)
- **Bounded Optional Adapter:** `DTHoomans` activates cleanly only when `ProjectHoomans` public contracts exist, wrapped behind `PC_Util.safeBoundary`.
- **Anchored Caravan & Settlement Materialization:** Subscribes to `PNC.WorldPopulation.Events.WorldSeedCommitted` (and `Core.WorldReadiness.OnSimulationReady`) so faction caravans (`caravan_faction_*`, `dt.trader.caravan`) and settlement traders materialize and persist into `trading/traders_*` identically in SP and Dedicated MP.
- **Directional World-Event Projection:** `ProjectHoomans` scoped world events -> `DTHoomans` bounded adapter -> `DTCommon.MarketEvents` (no recursive feedback loops).
- **Unified Trader Transport & Dialogue:** Replace duplicated `send()` / `isLocalPlayer()` in `DTHoomans_Server.lua` with `PsychopatzCore.Transport`, and route trader speech/gossip through `ProjectHoomans` unified `SpeechTransport`.

---

## 5. Kahlua2-Native Engineering Rules (Mandatory Across All 3 Repos)
1. **Zero bare `table.sort`:** Always use `PsychopatzCore.Util.sort(list, STATIC_COMPARATOR)`.
2. **Zero hot-path allocations/closures:** Reuse module-level scratch tables (`Util.clearTable` / `Util.clearArray`) and static callbacks inside `TickBus` / `ZombieUpdateBus` / `RenderBus` subscribers.
3. **Iterative algorithms only:** Replace recursive traversals with explicit `while top > 0` stacks with hard iteration caps.
4. **Deterministic iteration:** Never rely on `pairs()` order when generating faction/settlement/group/trader IDs or committing persistence shards; use dense numeric loops or `Util.sortedKeys`.
5. **Safe Java interop:** Use `Util.hasMethod` / `Util.className` instead of fragile `instanceof` on unexposed Java classes; never call `IsoDeadBody:getItem()`.
6. **Flat transport & persistence payloads:** Primitive keys/values and plain flat subtables only; prune terminal entries promptly.
7. **Canonical clocks & bounded budgets:** Use `WorldAgeHours` for simulation schedules/cooldowns and hard per-tick work caps everywhere.
