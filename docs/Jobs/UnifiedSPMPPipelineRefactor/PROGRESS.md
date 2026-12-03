# Progress: UnifiedSPMPPipelineRefactor

- **Parent Goal Status:** `IN PROGRESS` (`R0`, `R1`, `R2` Closed -> Executing `R3`)
- **Current Phase:** `R3` — `ProjectHoomans` World Bootstrap & `PopulationDirector` Modular Refactor
- **Target Save Policy:** Clean new save (zero shims, zero legacy compatibility layers)

## Accepted / Verified Phases
- **`R0`** (`DONE` — `ProjectHoomans` `471cf8605`)
- **`R1`** (`DONE` — `TEST_VERIFIED`, `psychopatzCore` `d53b6bf4`)
- **`R2` — `psychopatzCore` Unified Server ↔ Client Transport (`DONE` — `TEST_VERIFIED`, `psychopatzCore` `6e5a48cd`):**
  - Added `PsychopatzCore/Runtime/PC_Transport.lua` (`RegisterServerHandler`, `RegisterClientHandler`, `SendToAuthority`, `SendToClient`, `BroadcastToPlayers`, `FlushLoopback`, `GetStats`) with bounded non-reentrant `TickBus` loopback drain, flat-payload validation, and `safeBoundary` fault isolation.
  - Registered `core.transport`, `core.world_readiness`, and `core.engine_signals` in `PC_CapabilityCatalog.lua` & `PC_SharedComposition.lua`.
  - Migrated `PsychopatzActorProjectionServer`, `PsychopatzActorKnowledgeServer`, and `PsychopatzSurvivorWorldDiscoveryServer` onto `PC_Transport`.
  - Verification: `tests/psychopatz_unified_transport_smoke.lua` PASS (SP, Listen-Host, Dedicated MP, flat-payload rejection, handler fault containment); full `psychopatzCore` Lua suite `231/232` PASS; `pz-verify --kahlua --severity ERROR` 0 errors on all 6 touched files.

## Immediate Next Chunk (`R3` — `ProjectHoomans`)
1. Wire `PNC_Server_Lifecycle.lua` onto `PsychopatzCore.WorldReadiness` (`OnPersistenceLoaded` + `OnWorldAnchored` + `OnSimulationReady`).
2. Fix `PNC_CoreSurvivorWorldAdapter.lua` (remove silent `pcall(extensions.ActivateCutover)` swallowing, return explicit `(ok, reason)` diagnostics, eagerly ensure Core actor registry at `WORLD_ANCHORED`).
3. Modularize `PopulationDirector` with `ReadinessGate`, Diagnostics, and reversible `WAITING_WORLD_ANCHOR` hold (deleting permanent `CORE_GENERATION_REQUIRED` suppression latching).
4. Emit replayable `PNC.WorldPopulation.Events.WorldSeedCommitted` and verify with a dual-topology SP + Delayed-Connect Dedicated MP generation parity smoke test.
