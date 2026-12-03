# Handoff: UnifiedSPMPPipelineRefactor

- **State:** `CLEAN_CHECKPOINT` (`R4` closed; advancing to `R5`)
- **Mode:** `committed_handoff` (`phase_commit: self`)
- **Parent Goal:** `IN PROGRESS` (`R5–R6` remaining)
- **Updated At:** `2026-12-03T10:06:30Z`

## Verified 3-Repository State Vector (R4 Closure)

| Repository | Path | Branch | Verified `HEAD` | Active Runtime Tree | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `psychopatzCore` | `/home/psychopatz/Zomboid/Workshop/psychopatzCore` | `main` | `8cfed6a94077d9786f9b50eef99185deb7d905d9` | `Contents/mods/PsychopatzCore/{common,42.23}` | R1 + R2 + readiness/className fix |
| `ProjectHoomans` | `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` | `main` | `phase_commit: self` | `Contents/mods/ProjectHoomans/{common,42.23}` | R3 + R4 committed & verified (`1240/1240`) |
| `DynamicTrading` | `/home/psychopatz/Zomboid/Workshop/DynamicTrading` | `main` | `8c09235e363110bd549228c400ede2f87d5f6811` | `Contents/mods/{DTCommon,DTAbstract,DTHoomans}/{common,42.23}` | Clean worktree (starting R5) |

## What Became True in R4
- Singleplayer now records full `InteractionLifecyclePersistence` provenance, delivers emote/greeting/relationship envelopes via non-reentrant `PC_Transport` loopback, receives normalized `EngineSignals` house-alarm/ambient stimuli identically to MP, and protects `dialogue_beats` with a bounded SP fairness ceiling.
- Listen-Host NPC voices are no longer silenced by raw `isServer()` checks (`HasLocalClient()`).
- Monolithic `SceneAdopters.lua` (1,007 LOC) and `PNC_SocialEventHooks_CombatAdapter_Awareness.lua` (1,102 LOC) are decomposed into compact <= 350 LOC slices.

## Exact Resume Action
- Execute Phase `R5` in `DynamicTrading`: unify `DTCommon`, `DTAbstract` (Standalone), and `DTHoomans` (Expanded) onto `PC_RuntimeRole`, `PC_WorldReadiness`, `PC_TickBus`, `PC_Transport`, `PC_Util.sort`, and `PNC.WorldPopulation.Events.WorldSeedCommitted`; modularize `DTHoomans_CaravanService.lua`; prove both Profile A (Standalone `PNC == nil`) and Profile B (Expanded `ProjectHoomans`) in SP and Dedicated MP.

## Blockers
- None.
