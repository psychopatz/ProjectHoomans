# Job: Unified SP/MP Pipeline & Modularity Refactor

## Objective
Unify Singleplayer, Listen-Host, and Dedicated Multiplayer execution across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading` (both standalone and ProjectHoomans-expanded) into one Kahlua2-native-safe, modular, single-authority pipeline—eliminating SP/MP behavioral drift in ConvoEngine dialogue/voice delivery, AI faction/settlement/actor world generation, and DynamicTrading caravan/market materialization.

## Participating Repositories (Strict Dependency Order)
1. **Participant — Reusable Runtime Infrastructure:** `/home/psychopatz/Zomboid/Workshop/psychopatzCore` (`Contents/mods/PsychopatzCore/{common,42.23}`)
2. **Primary — NPC / World / ConvoEngine Policy & Job Coordination:** `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` (`Contents/mods/ProjectHoomans/{common,42.23}`)
3. **Participant — Standalone Trading & Optional Hoomans Expansion:** `/home/psychopatz/Zomboid/Workshop/DynamicTrading` (`Contents/mods/{DTCommon,DTAbstract,DTHoomans}/{common,42.23}`)

## Standing Policies for This Job
- **Clean New Save / Zero Shims:** Target is a fresh new save. Do **not** build backward save-migration bridges, legacy fallback registries, or compatibility wrappers for superseded SP/MP branches. Delete replaced split paths in the same phase their callers migrate.
- **Zero Split Systems:** SP, Listen-Host, and Dedicated MP must execute the exact same authoritative server logic, readiness barriers, and client presentation handlers.
- **Reuse & Extend Core First:** Extend existing `psychopatzCore` foundations (`PC_RuntimeRole`, `PC_Util`, `PC_TickBus`, `PsychopatzStoreManager`, `PsychopatzWorldAnchor`) rather than creating parallel utility/bus layers.
- **Dual-Mode `DynamicTrading` Parity:** `DynamicTrading` must pass full SP and Dedicated MP verification both **standalone** (`psychopatzCore` + `DTCommon` + `DTAbstract`, with `ProjectHoomans` absent) and **expanded** (`psychopatzCore` + `ProjectHoomans` + `DTCommon` + `DTHoomans`).
- **Kahlua2-Native Safety:** Enforce non-recursive `PC_Util.sort` (zero bare `table.sort`), zero hot-path closures/table allocations, explicit numeric loops in deterministic paths, safe Java interop (`HasMethod` / `typeof` / `getClassSimpleName` over fragile `instanceof`), flat network/ModData schemas, `WorldAgeHours` simulation clocks, and boundary fault containment.
- **Git & Native Runtime Safety:** Stay on existing `main` in all 3 repositories (never create branches, push, force-push, rebase, or launch native Project Zomboid unless explicitly authorized).

## Document Map
- `AUDIT.md` — Verified save-file comparison, `coop-console.txt` root-cause traces, exact `file:line` bugs, and 3-repo static metrics.
- `ARCHITECTURE.md` — Durable target contracts: topology capabilities, 4-stage world readiness FSM, unified Server↔Client transport/loopback, consolidated engine buses & signal normalization, domain boundaries, and Kahlua2 safety rules.
- `ROADMAP.md` — Complete `R0–R6` phased plan, file ownership, deletion targets, and binary acceptance gates.
- `PROGRESS.md` — Current accepted phase status, verified baseline evidence, and immediate Next Chunk.
- `HANDOFF.md` — Resumable 3-repo state vector and cold-start checklist.
- `AGENT_RUNBOOK.md` — Execution protocol, verification commands, effort routing, and closure rules.
