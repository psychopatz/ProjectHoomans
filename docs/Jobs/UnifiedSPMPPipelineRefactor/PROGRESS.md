# Progress: UnifiedSPMPPipelineRefactor

- **Parent Goal Status:** `IN PROGRESS` (`R0`–`R4` Closed -> Executing `R5`)
- **Current Phase:** `R5` — `DynamicTrading` Standalone & `DTHoomans` Expansion Unification
- **Target Save Policy:** Clean new save (zero shims, zero legacy compatibility layers)

## Accepted / Verified Phases
- **`R0`** (`DONE` — `ProjectHoomans` `471cf8605`)
- **`R1`** (`DONE` — `TEST_VERIFIED`, `psychopatzCore` `d53b6bf4` + refinement `8cfed6a9`)
- **`R2`** (`DONE` — `TEST_VERIFIED`, `psychopatzCore` `6e5a48cd`)
- **`R3`** (`DONE` — `TEST_VERIFIED`, `ProjectHoomans` `a6089abad`)
- **`R4` — `ProjectHoomans` ConvoEngine Unification, Adapter Decomposition & Speech/Voice Parity (`DONE` — `TEST_VERIFIED`, `ProjectHoomans`):**
  - Fixed `PNC_Network_Server_Social.lua`: replaced `isServer()` gate in `ensureNPCSpeechInteraction` with `RuntimeRole.HasServerAuthority()` (restoring SP `InteractionLifecyclePersistence` provenance, `offerIDs`, and `factRefs`) and routed emote/greeting/encounter-intent sends through `PsychopatzCore.Transport`.
  - Consolidated `PNC_Network_Server_Transport.lua` onto `PsychopatzCore.Transport` (preserving `Internal.SendChunked` & `NPCReplicationScaling`) and guarded `PNC_Client.lua` `onServerCommand` with `PC_Util.safeBoundary`.
  - Migrated `PNC_SemanticDialogueBeats_Environment.lua` and `PNC_SemanticBeats_HouseAlarm.lua` onto `PsychopatzCore.EngineSignals` (removing fragile `instanceof(source, "Alarm")`).
  - Added bounded SP fairness ceiling for `server_finish.dialogue_beats` in `PNC_Server_SubsystemPumps.lua` and normalized `PNC_Server_RecordProcessing.lua`, `PNC_ConversationLifecycle.lua`, `PNC_ConversationSafety.lua`, `PNC_ConversationComposer_Runtime.lua`, `PNC_NPCVoice.lua`, and `PNC_NPCVoiceTriggers_Core.lua` (fixing Listen-Host voice silencing via `HasLocalClient()`).
  - Decomposed `SceneAdopters.lua` (1,007 LOC -> 4 slices, max 324 LOC) and `PNC_SocialEventHooks_CombatAdapter_Awareness.lua` (1,102 LOC -> 3 slices, max 341 LOC).
  - Enhanced `BeatsAudit` with structured `dropCode=CAN_HEAR_{RANGE,Z,LOS}`, `COOLDOWN`, `BUDGET_DEFERRED`, and `delivery={LOOPBACK_QUEUED,SOCKET_SENT}` telemetry (zero allocations when OFF).
  - Added monotonic sequence tie-breaker in `PNC_Core.GenerateID` to prevent same-millisecond ID collisions.
  - Verification: `tests/pnc_convo_engine_sp_mp_parity_smoke.lua` PASS; full `ProjectHoomans` Lua suite `1240/1240` PASS (`1239/1240` + `pnc_beats_audit_and_alarm_smoke.lua` re-verified PASS); `pnc_mp_server_file_guard_smoke.lua` (1172 server files) PASS; `pz-verify --kahlua --severity ERROR` 0 errors on all 20 R4 touched files.

## Immediate Next Chunk (`R5` — `DynamicTrading`)
1. Migrate `DTCommon` (`DTCommon_Server`, `DTCommon_Storage`, `DTCommon_StorageSync`, `DTCommon_ActorLifecycle`, `DTCommon_TraderRepresentationRuntime`, `DTCommon_TraderWorldRuntime`) onto `PsychopatzCore.RuntimeRole`, `WorldReadiness`, `TickBus`, `Transport`, and `Util.sort`.
2. Migrate `DTAbstract` (`DTAbstract_Server`, `DTAbstract_SurvivorWorldRuntime`) onto `WorldReadiness`, `Players`, and `Transport` (deleting duplicated `firstOnlinePlayer` / loopback helpers).
3. Refactor `DTHoomans` (`DTHoomans_Server`, `DTHoomans_CaravanService`, `DTHoomans_ProviderRuntime`, `DTHoomans_WorldEventProjection`, `DTHoomans_TraderWorldProvider`), modularize `DTHoomans_CaravanService.lua` (1,001 LOC -> <= 350 LOC slices), subscribe caravan materialization to `PNC.WorldPopulation.Events.WorldSeedCommitted` + `Core.WorldReadiness.OnSimulationReady`, and wrap optional `ProjectHoomans` integration behind `PC_Util.safeBoundary`.
4. Add and pass dual-profile SP + Delayed-Connect Dedicated MP verification (Profile A Standalone `PNC == nil` + Profile B Expanded `ProjectHoomans`), Kahlua lint, and `DynamicTrading` test suite; commit locally in `DynamicTrading`.
