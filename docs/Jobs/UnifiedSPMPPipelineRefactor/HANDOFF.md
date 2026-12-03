# Handoff: UnifiedSPMPPipelineRefactor

- **State:** `CLEAN_CHECKPOINT` (`R0` closed; advancing to `R1`)
- **Mode:** `committed_handoff` (`phase_commit: self`)
- **Parent Goal:** `IN PROGRESS` (`R1–R6` remaining)
- **Updated At:** `2026-12-03T09:30:00Z`

## Verified 3-Repository State Vector (R0 Closure)

| Repository | Path | Branch | Verified `HEAD` | Active Runtime Tree | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `psychopatzCore` | `/home/psychopatz/Zomboid/Workshop/psychopatzCore` | `main` | `f41f6c6565eee18d86e3743071ffe65742c78d28` | `Contents/mods/PsychopatzCore/{common,42.23}` | Clean worktree (untouched in R0) |
| `ProjectHoomans` | `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` | `main` | `phase_commit: self` | `Contents/mods/ProjectHoomans/{common,42.23}` | R0 job docs committed locally |
| `DynamicTrading` | `/home/psychopatz/Zomboid/Workshop/DynamicTrading` | `main` | `8c09235e363110bd549228c400ede2f87d5f6811` | `Contents/mods/{DTCommon,DTAbstract,DTHoomans}/{common,42.23}` | Clean worktree (untouched in R0) |

## What Became True in R0
- All 3 baseline Lua/Python suites and `pz-verify --kahlua --severity ERROR` scans completed and recorded in `AUDIT.md`.
- Confirmed `ProjectHoomans` passes `1238/1238` Lua tests at baseline; confirmed `pnc_population_director_smoke.lua` masks the live MP race because it mocks `CoreWorld` and pre-populates players.
- Line-level outlines for `SceneAdopters.lua`, `PNC_SocialEventHooks_CombatAdapter_Awareness.lua`, `DTHoomans_CaravanService.lua`, `DTCommon_StorageSync.lua`, and all `CanCommitGeneratedPlans`/`ActivateCutover` callers frozen into `AUDIT.md`.

## Exact Resume Action
- Execute Phase `R1` in `psychopatzCore`: extend `PC_RuntimeRole`, fix `PC_CapabilityResolver`, add `PC_Players`, `PC_WorldReadiness`, `PC_EngineSignals`, extend `PC_Util` & `PC_TickBus`, fix `PsychopatzSurvivorWorldBootstrapServer`, migrate Core internal server listeners, verify with new R1 smoke tests + `pz-verify`, and commit locally.

## Blockers
- None.
