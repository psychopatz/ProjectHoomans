# Progress: Convo & Beat Unification (`ConvoBeatUnification`)

- **Parent Goal:** `IN_PROGRESS` (Phase C3 complete; advancing to Phase C4)
- **Current Phase:** `Phase C4 — True Event-Driven Needs & Room-Transition World Objects`
- **Active Next Chunk:** Add O(1) `activeAlarmCount == 0` fast-path in `HouseAlarm`, fix bare `table.sort` in `PNC_NeedsScheduler.lua:54` + emit `Beats.OnCompanionNeedUpdated(record, now)` on need threshold crossings (retiring blind 10s polling in `CheckEnvironment`), and gate `CheckNearbyWorldObjects` on room/building or `>= 4`-tile movement delta.

## Verified Repo State
| Repository | Branch | HEAD | Test Suite Verification | Unrelated Dirty Files (Preserved Untouched) |
| :--- | :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `30ca1229` | `PASS 22/22 lua \| py=3/3 \| tier0=13/13` | `M IdentityFacets.lua`, `M PsychopatzSemanticIntentClassifier.lua` |
| `ProjectHoomans` | `main` | `bce236686` (+ C1 commit) | `PASS 83/83 lua \| py=1/1 \| tier0=13/13` (53.73s) | `M PNC_SemanticTelemetryPrompt_Window.lua`, `M IntentDataset_EN.lua` |
| `DynamicTrading` | `main` | `ff9abeee` | `PASS 11/11 lua \| tier0=13/13` | Clean (`ahead 19`) |

## Phase Status Ledger
- `[x]` **B0–B4R2:** Complete (`psychopatzCore @ 30ca1229`, `ProjectHoomans @ bce236686`).
- `[x]` **C0 — Phase C Split-System Audit:** Complete (`AUDIT_PHASE_C.md`).
- `[x]` **C1 — Single Paced-Turn Queue & Unified Speech Transport:** Complete (`ProjectHoomans`: `PASS 83/83 lua | py=1/1 | tier0=13/13`, 53.73s).
- `[x]` **C2 — Move Street Acts Into `.convo` & Slim `DialogueMicroBeatDirector`:** Complete (`ProjectHoomans`: `PASS 83/83 lua | py=1/1 | tier0=13/13`, 53.00s; `street_interactions.convo` loads with 0 schema/parse errors).
- `[x]` **C3 — Unify `CombatBanterArbiter` Into `ConversationDirector`:** Complete (`ProjectHoomans`: `PASS 83/83 lua | py=1/1 | tier0=13/13`, 53.50s).
- `[ ]` **C4 — True Event-Driven Needs & Room-Transition World Objects:** Next.
- `[ ]` **C5 — Dynamic Turn-2 Selection, Unified Speech Performance & Multi-Repo Closure:** Pending.
