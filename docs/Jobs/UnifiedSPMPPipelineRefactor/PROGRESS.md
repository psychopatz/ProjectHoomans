# Progress: UnifiedSPMPPipelineRefactor

- **Parent Goal Status:** `IN PROGRESS` (`R0`, `R1` Closed -> Executing `R2`)
- **Current Phase:** `R2` — `psychopatzCore` Unified Server ↔ Client Transport (`PC_Transport`)
- **Target Save Policy:** Clean new save (zero shims, zero legacy compatibility layers)

## Accepted / Verified Phases
- **`R0` — Deep Live Audit, Baseline Tests & Ownership Freeze (`DONE` — `ProjectHoomans` `471cf8605`)**
- **`R1` — `psychopatzCore` RuntimeRole, CapabilityResolver Fix, WorldReadiness, EngineSignals & Kahlua2 Util (`DONE` — `TEST_VERIFIED`, `psychopatzCore` `d53b6bf4`):**
  - Extended `PC_RuntimeRole.lua` (`HasServerAuthority`, `HasLocalClient`, `HasRemoteClients`, `IsLocalPlayer`, `GetMode`) and fixed `PC_CapabilityResolver.lua:12-18` so SP admits `server`-role capabilities.
  - Added `PC_Players.lua`, 4-stage `PC_WorldReadiness.lua`, and `PC_EngineSignals.lua`; extended `PC_Util.lua` (`sortedKeys`, `hasMethod`, `className`, `isClass`, iterative `assertFlatPayload`, `safeBoundary`) and `PC_TickBus.lua` (`ZombieUpdateBus`, `ChunkLoadBus`).
  - Migrated `PsychopatzSurvivorWorldBootstrapServer.lua` onto `PC_WorldReadiness.OnWorldAnchored`, deleting its broken raw `OnServerStarted`/`OnCreatePlayer(player)` startup race; migrated `PsychopatzActorProjectionServer`, `PsychopatzActorKnowledgeServer`, `PsychopatzSurvivorWorldDiscoveryServer`, and `PsychopatzPZWorldEventAdapter`.
  - Verification: `tests/psychopatz_unified_runtime_readiness_smoke.lua` PASS; full `psychopatzCore` Lua suite `230/231` PASS (1 pre-existing `psychopatz_map_debug_tools_smoke.lua:153`); `tools/profiler/tests` `57/57 OK`; `pz-verify --kahlua --severity ERROR` 0 errors on all 13 touched files.

## Immediate Next Chunk (`R2` — `psychopatzCore`)
1. Implement `PsychopatzCore/Runtime/PC_Transport.lua` with bounded non-reentrant loopback draining on `PC_TickBus`, flat-payload validation, and `safeBoundary` handler isolation.
2. Register `core.transport`, `core.world_readiness`, and `core.engine_signals` in `PC_CapabilityCatalog.lua` and `PC_SharedComposition.lua`.
3. Migrate Core internal projection/knowledge/discovery emitters onto `PC_Transport`.
4. Add dual-topology transport smoke tests (`SP`, `Listen-Host`, `Dedicated MP`), run Kahlua lint + Core suite, commit locally in `psychopatzCore`, and update job docs.
