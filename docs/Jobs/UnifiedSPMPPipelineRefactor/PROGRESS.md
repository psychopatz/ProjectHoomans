# Progress: UnifiedSPMPPipelineRefactor

- **Parent Goal Status:** `IN PROGRESS` (`R0` Closed -> Executing `R1`)
- **Current Phase:** `R1` — `psychopatzCore` RuntimeRole, CapabilityResolver Fix, WorldReadiness, EngineSignals & Kahlua2 Util
- **Target Save Policy:** Clean new save (zero shims, zero legacy compatibility layers)

## Accepted / Verified Phases
- **`R0` — Deep Live Audit, Baseline Tests & Ownership Freeze (`DONE` — `STATIC_ONLY` + `TEST_VERIFIED` baseline):**
  - Verified live Git state on `main` across all 3 repos (`psychopatzCore` `f41f6c65`, `ProjectHoomans` `dd5dd579a`, `DynamicTrading` `8c09235e`).
  - Baseline Lua tests: `psychopatzCore` `228/230` parallel (`229/230` effective; soak passes standalone; 1 pre-existing `psychopatz_map_debug_tools_smoke.lua:153`), `ProjectHoomans` **`1238/1238 PASS`**, `DynamicTrading` `94/97 PASS` (3 pre-existing failures).
  - Baseline Python tests: `psychopatzCore/tools/profiler/tests` `57/57 OK`; `tools/semantic_harness/tests` has pre-existing `codebuilder` import failures.
  - Baseline `pz-verify --kahlua --severity ERROR`: `psychopatzCore` 1 pre-existing error, `ProjectHoomans` 1 pre-existing error, `DynamicTrading` 0 errors.
  - Inspected `SceneAdopters.lua` (1,007 LOC), `PNC_SocialEventHooks_CombatAdapter_Awareness.lua` (1,102 LOC), `DTHoomans_CaravanService.lua` (1,001 LOC), `DTCommon_StorageSync.lua` (204 LOC), `pnc_population_director_smoke.lua`, and all 8 `CanCommitGeneratedPlans`/`ActivateCutover` caller files; froze the per-phase edit/delete manifest in `AUDIT.md`.

## Immediate Next Chunk (`R1` — `psychopatzCore`)
1. Extend `PC_RuntimeRole.lua` and fix `PC_CapabilityResolver.lua:16` (`HasServerAuthority()`).
2. Add `PC_Players.lua`, `PC_WorldReadiness.lua`, `PC_EngineSignals.lua`, and extend `PC_Util.lua` + `PC_TickBus.lua`.
3. Fix `PsychopatzSurvivorWorldBootstrapServer.lua` onto `PC_WorldReadiness` and migrate Core internal server listeners (`PsychopatzActorProjectionServer`, `PsychopatzActorKnowledgeServer`, `PsychopatzSurvivorWorldDiscoveryServer`, `PsychopatzPZWorldEventAdapter`).
4. Add and pass R1 Lua smoke tests + Kahlua lint + Core suite, then commit `R1` locally in `psychopatzCore` and update job docs.
