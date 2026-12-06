# Progress: Convo & Beat Unification (`ConvoBeatUnification`)

- **Parent Goal:** `IN_PROGRESS` (Phase B3 complete; advancing to final Phase B4)
- **Current Phase:** `Phase B4 — Debug Observatory, Full Multi-Repo Acceptance & Performance Gate`
- **Active Next Chunk:** Implement B4 in `ProjectHoomans`:
  1. Upgrade `PNC_BeatDebugModel.lua` & `PNC_BeatDebugWindow.lua` (zero cost when Debug/Audit OFF; replace bare `table.sort`) to show live decision traces (`signal → pool → score/threshold → acousticListeners → floorWaitMs → turnState → dropReason`).
  2. Add `tests/domains/conversation_director/convo_beat_performance_test.lua` (24 live NPCs across 3 bubbles) proving `< 0.5 ms` average and `< 2.0 ms` peak tick cost.
  3. Run full `python3 tests/run_tests.py --suite all` across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`, reconcile `docs/01_SYSTEM_MAP.md` and job docs to `READY FOR USER LIVE TEST`, commit locally, and present SP/MP live test checklist.

## Verified Repo State
| Repository | Branch | HEAD | Unrelated Dirty Files (MUST PRESERVE) |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `5a5b4435` | `M IdentityFacets.lua`, `M PsychopatzSemanticIntentClassifier.lua` |
| `ProjectHoomans` | `main` | `520660731` (B3 commit pending) | `M PNC_SemanticTelemetryPrompt_Window.lua`, `M IntentDataset_EN.lua` |
| `DynamicTrading` | `main` | `ff9abeee` | Clean (`ahead 19`) |

## Phase Status Ledger
- `[x]` **B0 — Live Forensic Audit & Plan Freeze:** Complete.
- `[x]` **B1 — Kill Silent Drops, Acoustic `CanHear` & Native Build 42 Signals:** Complete (`psychopatzCore @ 5a5b4435`, `ProjectHoomans @ 9018d0ed8`).
- `[x]` **B2 — Turn-by-Turn Paced Runner, Bubble Floor, Non-Repetition & Director Consolidation:** Complete (`ProjectHoomans @ 520660731`).
- `[x]` **B3 — Retire Polling Watchers, Eliminate O(N)/O(L²) Scans & Unify Direct Emitters:** Complete (`ProjectHoomans`: `PASS 81/81 lua | py=1/1 | tier0=13/13`, 45.13s; zero `Registry.ForEach` and zero bare `table.sort` across `server/PNC/Semantics/Beats/`).
- `[ ]` **B4 — Debug Observatory, Full Multi-Repo Acceptance & Performance Gate:** In progress.
