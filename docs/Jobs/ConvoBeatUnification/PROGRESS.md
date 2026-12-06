# Progress: Convo & Beat Unification (`ConvoBeatUnification`)

- **Parent Goal:** `READY FOR USER LIVE TEST` (All developer-side phases `B0`–`B4R2`, `C0`–`C5`, and `C5R1` post-audit closure complete and verified across all 3 participating repositories)
- **Current Phase:** `COMPLETE — READY FOR USER LIVE TEST`
- **Active Next Chunk:** User live SP & Dedicated MP playtest verification using the checklist in `HANDOFF.md`.

## Verified Final Repo State
| Repository | Branch | HEAD | Sequential `--suite all` Verification | Unrelated Dirty Files (Preserved Untouched) |
| :--- | :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `30ca1229` | `PASS 22/22 lua \| py=3/3 \| tier0=13/13` (22.23s) | `M IdentityFacets.lua`, `M PsychopatzSemanticIntentClassifier.lua` |
| `ProjectHoomans` | `main` | `2c5caee8e` (+ C5R1 closure commit) | `PASS 83/83 lua \| py=1/1 \| tier0=13/13` (45.80s) | `M PNC_SemanticTelemetryPrompt_Window.lua`, `M IntentDataset_EN.lua` |
| `DynamicTrading` | `main` | `ff9abeee` | `PASS 11/11 lua \| tier0=13/13` (1.57s) | Clean (`ahead 19`) |

## Phase Status Ledger
- `[x]` **B0–B4R2:** Complete (`psychopatzCore @ 30ca1229`, `ProjectHoomans @ bce236686`).
- `[x]` **C0 — Phase C Split-System Audit:** Complete (`AUDIT_PHASE_C.md`).
- `[x]` **C1 — Single Paced-Turn Queue & Unified Speech Transport:** Complete (`ProjectHoomans @ 785cf4a80`).
- `[x]` **C2 — Move Street Acts Into `.convo` & Slim `DialogueMicroBeatDirector`:** Complete (`ProjectHoomans @ 105e5fc16`).
- `[x]` **C3 — Unify `CombatBanterArbiter` Into `ConversationDirector`:** Complete (`ProjectHoomans @ a84ec9934`).
- `[x]` **C4 — True Event-Driven Needs & Room-Transition World Objects:** Complete (`ProjectHoomans @ cfe89aa84`).
- `[x]` **C5 — Dynamic Turn-2 Selection, Unified Speech Performance & Multi-Repo Closure:** Complete (`ProjectHoomans @ 2c5caee8e`).
- `[x]` **C5R1 — Post-Audit 5-Item Repair Closure:** Complete (compiled street `.convo` context keys, local-bubble player-moodle care & Knox FX restored via `CheckLeaderMoodlesAndKnoxFX`, production `GroupBanter`/`WeatherAndExposure`/`HouseAlarm`/chopper `dynamicResponder` + real blueprint `offerIDs`, `HandleShockingEvent` coverage for standalone `SchedulePacedStep` entries, and unified combat speaker recency via `Director.TouchRecentSpeaker`).
