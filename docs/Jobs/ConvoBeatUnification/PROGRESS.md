# Progress: Convo & Beat Unification (`ConvoBeatUnification`)

- **Parent Goal:** `IN_PROGRESS` (Phase C1 complete; advancing to Phase C2)
- **Current Phase:** `Phase C2 — Move Street Acts Into .convo & Slim DialogueMicroBeatDirector`
- **Active Next Chunk:** Author `common/media/translation/EN/ConvoBlocks/social/street_interactions.convo` (`dialogue semantic.social.street`), map `"street.*"` in `Reaction_Pools.lua`, remove hardcoded English `STREET_ACT_FALLBACKS` prose and redundant legacy selector from `PNC_DialogueMicroBeatDirector.lua`, and verify SP/MP `.convo` parsing + varied realizations.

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
- `[ ]` **C2 — Move Street Acts Into `.convo` & Slim `DialogueMicroBeatDirector`:** Next.
- `[ ]` **C3 — Unify `CombatBanterArbiter` Into `ConversationDirector`:** Pending.
- `[ ]` **C4 — True Event-Driven Needs & Room-Transition World Objects:** Pending.
- `[ ]` **C5 — Dynamic Turn-2 Selection, Unified Speech Performance & Multi-Repo Closure:** Pending.
