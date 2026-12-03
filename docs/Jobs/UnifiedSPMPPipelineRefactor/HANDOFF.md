# Handoff: UnifiedSPMPPipelineRefactor

- **State:** `CLEAN_CHECKPOINT` (`R3` closed; advancing to `R4`)
- **Mode:** `committed_handoff` (`phase_commit: self`)
- **Parent Goal:** `IN PROGRESS` (`R4–R6` remaining)
- **Updated At:** `2026-12-03T09:50:30Z`

## Verified 3-Repository State Vector (R3 Closure)

| Repository | Path | Branch | Verified `HEAD` | Active Runtime Tree | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `psychopatzCore` | `/home/psychopatz/Zomboid/Workshop/psychopatzCore` | `main` | `6e5a48cd46bea25f758b503ff8292e4171ab7122` | `Contents/mods/PsychopatzCore/{common,42.23}` | R1 + R2 committed |
| `ProjectHoomans` | `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` | `main` | `phase_commit: self` | `Contents/mods/ProjectHoomans/{common,42.23}` | R3 committed & verified |
| `DynamicTrading` | `/home/psychopatz/Zomboid/Workshop/DynamicTrading` | `main` | `8c09235e363110bd549228c400ede2f87d5f6811` | `Contents/mods/{DTCommon,DTAbstract,DTHoomans}/{common,42.23}` | Clean worktree |

## What Became True in R3
- `PNC_Server_Lifecycle` and `PopulationDirector` now strictly respect `PsychopatzCore.WorldReadiness` (`PERSISTENCE_LOADED` -> `WORLD_ANCHORED` -> `SIMULATION_ACTIVE`).
- Permanent `CORE_GENERATION_REQUIRED` suppression latching is eliminated and replaced with reversible `WAITING_WORLD_ANCHOR` holds.
- Both Singleplayer and Delayed-Connect Dedicated MP simulations produce identical starter AI settlements, groups, factions, and Core actors, publishing replayable `PNC.WorldPopulation.Events.WorldSeedCommitted` once.

## Exact Resume Action
- Execute Phase `R4` in `ProjectHoomans`: unify ConvoEngine SP/MP social provenance, transport, `EngineSignals`, `dialogue_beats` SP fairness, decompose `SceneAdopters.lua` & `CombatAdapter_Awareness.lua`, migrate Conversation/Voice/Presentation runtime-role guards, enhance `BeatsAudit`, verify with dual-topology ConvoEngine smoke tests, and commit locally.

## Blockers
- None.
