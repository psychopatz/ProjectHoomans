# Progress: Convo & Beat Unification (`ConvoBeatUnification`)

- **Parent Goal:** `READY FOR USER LIVE TEST` (All developer-side phases `B0`–`B4R2`, `C0`–`C5R2`, and `D0`–`D4` complete and proven with non-vacuous test execution across all 3 participating repositories)
- **Current Phase:** `COMPLETE — READY FOR USER LIVE TEST`
- **Active Next Chunk:** User live SP & Dedicated MP playtest verification using the checklist in `HANDOFF.md`.

## Verified Final Repo State
| Repository | Branch | HEAD | Sequential `--suite all` Verification | Unrelated Dirty Files (Preserved Untouched) |
| :--- | :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `80f86c2c` | `PASS 22/22 lua \| py=3/3 \| tier0=13/13` (33.44s) | `M IdentityFacets.lua`, `M PsychopatzSemanticIntentClassifier.lua` |
| `ProjectHoomans` | `main` | `396b92e61` (+ Phase D closure commit) | `PASS 84/84 lua \| py=1/1 \| tier0=13/13` (67.66s) | `M PNC_SemanticTelemetryPrompt_Window.lua`, `M IntentDataset_EN.lua` |
| `DynamicTrading` | `main` | `ff9abeee` | `PASS 11/11 lua \| tier0=13/13` (2.26s) | Clean (`ahead 19`) |

## Phase Status Ledger
- `[x]` **B0–B4R2:** Complete (`psychopatzCore @ 30ca1229`, `ProjectHoomans @ bce236686`).
- `[x]` **C0–C5R2:** Complete (`psychopatzCore @ 94bbe0d4`, `ProjectHoomans @ 396b92e61`).
- `[x]` **D0 — Live Forensic Audit:** Complete (`AUDIT_PHASE_D.md`). Audited `ChatterDensity` readers, real `.convo` packs (153 files, 0 errors, 770 pools), roamer/neighbor silence causes, blank Conversation Log bubble path, `faction=neutral` logging bug, and split-system bypasses.
- `[x]` **D1 — Director X-Ray Debug Observatory (Zero Cost When OFF):** Complete (`psychopatzCore @ 80f86c2c`, `ProjectHoomans` Phase D commit). Added funnel stats, ranked drop reasons, `.convo` resolution trace ring, 16-tile local-bubble NPC inspector, delivery origin/bypass monitor, and `PROBE LOCAL BEAT` button in `PNC_BeatDebugWindow` / `PNC_BeatDebugModel` / `PNC_SemanticBeats_Audit`.
- `[x]` **D2 — End-to-End Sandbox Wiring & `.convo` Gap Fixes:** Complete. Added authoritative `ConversationDirector.GetSandboxTuning()` + `SyncClientCadence()` wired across `DialogueBeats`, `DialogueBeats_Environment`, `GroupBanter`, `WeatherAndExposure`, `CoPresenceService`, and `PsychopatzSocialFlavorClient`; added missing ambient event mappings in `Reaction_Pools.lua` and fixed `affiliation.factionID` grouping.
- `[x]` **D3 — Blank Bubble Fix, Faction Log Reconciliation & Roamer/Neighbor Banter:** Complete. Added non-empty text guards in `Input_Presentation_Responses_Payloads`, `Input_Presentation`, `PNC_ConversationDefinition_Lifecycle_Disclosure`, `PNC_SemanticSpeechPresentation_Delivery`, `PsychopatzConversationSession`, and `PsychopatzConversationChat_Layout`; fixed `PNC_PathService_Logging` to log `faction=<affiliation.factionID>` + `tacticalClass=<tacticalClass>`; added bounded 1–2 turn nearby roamer/neighbor passing exchanges in `PNC_SemanticBeats_GroupBanter`.
- `[x]` **D4 — Real-Runtime Verification & Local Commit Closure:** Complete (`5/5` new cases passing in `director_xray_sandbox_and_neighbor_banter_test.lua` with real `.convo` packs, zero mocked `ResolveLine`, and sequential `--suite all` green across all 3 repos).
