# Progress: Convo & Beat Unification (`ConvoBeatUnification`)

- **Parent Goal:** `IN_PROGRESS` (Phase B1 complete; advancing to Phase B2)
- **Current Phase:** `Phase B2 — Turn-by-Turn Paced Runner, Bubble Floor, Non-Repetition & Director Consolidation`
- **Active Next Chunk:** Implement B2 in `ProjectHoomans`:
  1. Bubble-scoped speech floors (`floorByBubble`) + turn-by-turn paced runner in `PNC_SemanticDialogueBeats.lua` & `..._Environment.lua` (speech-length hold + breath gap, live combat/proximity re-check, non-fatal `ShockingEventBus` pause/resume via `SecondaryChannel`, fatal abort → `ConversationDirector.RecordInterruption`).
  2. Bounded per-speaker recent-realization LRU in `PNC_ConversationDirector.lua` / `PNC_SemanticSpeechTransport_Resolve.lua`.
  3. Pace `SceneAdopters.lua` (`SocialConversation`) turn-by-turn instead of synchronous 3-step dump.
  4. Wire `PNC_StreetInteractionService.lua` (`GREET`/`ANTAGONIZE`/`DEFUSE`, etc.) to real `.convo` realization + `SpeechTransport.Deliver` using real actor disposition/relationship, retiring the stubbed `canonicalText = tostring(act)` path in `PNC_DialogueMicroBeatDirector.lua`.

## Verified Repo State
| Repository | Branch | HEAD | Unrelated Dirty Files (MUST PRESERVE) |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `5a5b4435` | `M IdentityFacets.lua`, `M PsychopatzSemanticIntentClassifier.lua` |
| `ProjectHoomans` | `main` | `b9b162b22` (B1 commit pending) | `M PNC_SemanticTelemetryPrompt_Window.lua`, `M IntentDataset_EN.lua` |
| `DynamicTrading` | `main` | `ff9abeee` | Clean (`ahead 19`) |

## Phase Status Ledger
- `[x]` **B0 — Live Forensic Audit & Plan Freeze:** Complete (`README.md`, `AUDIT.md`, `ARCHITECTURE.md`, `ROADMAP.md`, `PROGRESS.md`, `HANDOFF.md`, `AGENT_RUNBOOK.md`).
- `[x]` **B1 — Kill Silent Drops, Acoustic `CanHear` & Native Build 42 Signals:** Complete (`psychopatzCore @ 5a5b4435`; all 3 repos green: Core 22/22 Lua + 3/3 Py + 13/13 Tier 0, Hoomans 79/79 Lua + 1/1 Py + 13/13 Tier 0, DynamicTrading 11/11 Lua + 13/13 Tier 0).
- `[ ]` **B2 — Turn-by-Turn Paced Runner, Bubble Floor, Non-Repetition & Director Consolidation:** In progress.
- `[ ]` **B3 — Retire Polling Watchers, Eliminate O(N)/O(L²) Scans & Unify Direct Emitters:** Pending.
- `[ ]` **B4 — Debug Observatory, Full Multi-Repo Acceptance & Performance Gate:** Pending.
