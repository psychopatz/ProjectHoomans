# Progress: UnifiedSPMPPipelineRefactor

- **Parent Goal Status:** `IN PROGRESS` (`R0`, `R1`, `R2`, `R3` Closed -> Executing `R4`)
- **Current Phase:** `R4` — `ProjectHoomans` ConvoEngine Unification, Adapter Decomposition & Speech/Voice Parity
- **Target Save Policy:** Clean new save (zero shims, zero legacy compatibility layers)

## Accepted / Verified Phases
- **`R0`** (`DONE` — `ProjectHoomans` `471cf8605`)
- **`R1`** (`DONE` — `TEST_VERIFIED`, `psychopatzCore` `d53b6bf4`)
- **`R2`** (`DONE` — `TEST_VERIFIED`, `psychopatzCore` `6e5a48cd`)
- **`R3` — `ProjectHoomans` World Bootstrap & `PopulationDirector` Modular Refactor (`DONE` — `TEST_VERIFIED`, `ProjectHoomans`):**
  - Wired `PNC_Server_Lifecycle.lua` onto `PsychopatzCore.WorldReadiness` (`OnPersistenceLoaded` -> `OnWorldAnchored` -> `OnSimulationReady`) and `PNC_SurvivorWorldExtensions_Cutover.lua` onto `OnWorldAnchored`.
  - Removed silent `pcall(extensions.ActivateCutover)` in `PNC_CoreSurvivorWorldAdapter.lua`, returning explicit `(ok, reason)` diagnostics and eagerly mounting `PsychopatzCore.Actors.DefaultRegistry`.
  - Modularized `PopulationDirector` with `PNC_PopulationDirector_ReadinessGate.lua`, `PNC_PopulationDirector_Diagnostics.lua`, `PNC_WorldPopulationEvents.lua` (replayable `PNC.WorldPopulation.Events.WorldSeedCommitted`), and `PNC_PopulationSort.lua` (eliminating all 9 `table.sort` calls in `Director/Population/`).
  - Replaced permanent `CORE_GENERATION_REQUIRED` suppression latching in `PNC_SettlementGenerator_Commit.lua`, `PNC_GroupGenerator_Commit.lua`, and `PNC_PopulationDirector_QueueProcessing.lua` with reversible `WAITING_WORLD_ANCHOR` holds drained on `OnSimulationReady`.
  - Delegated `PNC.Core.ForEachPlayer` to `PsychopatzCore.Players.ForEachAuthorityPlayer` and added `PNC.Core.Sort`.
  - Verification: `tests/pnc_world_generation_sp_mp_parity_smoke.lua` PASS (SP + Delayed-Connect Dedicated MP 0-player -> 50 idle ticks -> remote player join parity, 0 `CORE_GENERATION_REQUIRED`, `WorldSeedCommitted` exact-once + late replay); all `*population*`, `*survivor_world*`, `*server_lifecycle*`, and `pnc_mp_server_file_guard_smoke.lua` (1167 server files) PASS; `pz-verify --kahlua --severity ERROR` 0 errors on all 22 touched files.

## Immediate Next Chunk (`R4` — `ProjectHoomans`)
1. Fix `PNC_Network_Server_Social.lua` (SP provenance `HasServerAuthority()` + `PC_Transport` emote/greeting/relationship/encounter dispatch) and consolidate `PNC_Network_Server_Transport.lua` + `PNC_Client.lua` onto `PC_Transport`.
2. Migrate `PNC_SemanticDialogueBeats_Environment.lua` and `PNC_SemanticBeats_HouseAlarm.lua` onto `PsychopatzCore.EngineSignals`.
3. Fix `PNC_Server_SubsystemPumps.lua` SP fairness ceiling for `dialogue_beats` and normalize `PNC_Server_RecordProcessing.lua`.
4. Decompose `SceneAdopters.lua` (1,007 LOC) and `PNC_SocialEventHooks_CombatAdapter_Awareness.lua` (1,102 LOC) into <= 350 LOC slices.
5. Migrate `PNC_ConversationLifecycle`, `PNC_ConversationSafety`, `PNC_ConversationComposer_Runtime`, `PNC_NPCVoice*`, `PNC_SemanticSpeechPresentation_*`, and wire `BeatsAudit` telemetry; add dual-topology SP/Listen-Host/Dedicated-MP ConvoEngine parity smoke test.
