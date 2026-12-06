# Progress: Convo & Beat Unification (`ConvoBeatUnification`)

- **Parent Goal:** `IN_PROGRESS` (Phase B2 complete; advancing to Phase B3)
- **Current Phase:** `Phase B3 — Retire Polling Watchers, Eliminate O(N)/O(L²) Scans & Unify Direct Emitters`
- **Active Next Chunk:** Implement B3 in `ProjectHoomans`:
  1. Dismantle the `1ms × 10s` 9-task `CheckEnvironment` carousel and `Beats.LastWeather ~= nil` startup deadlock in `PNC_SemanticDialogueBeats_Environment.lua`.
  2. Subscribe `Utilities` and `WeatherAndExposure` directly to `PC_EngineSignals` (`ELECTRICITY_CHANGED`, `WEATHER_PERIOD`, `WEATHER_THUNDER`); move water shutoff, exposure dwell/relief, and helicopter check onto one lightweight `Events.EveryTenMinutes` handler.
  3. Eliminate all `Registry.ForEach` scans in `CompanionNeeds`, `GroupItemShare`, and `WorldObjects` in favor of bounded local player-bubble `SpatialIndex` queries; remove bare `table.sort` calls and hot-path closures across touched files.
  4. Audit direct `SendConversationRelationshipForNPC` emitters so they notify the bubble speech floor or route through `SpeechTransport`.

## Verified Repo State
| Repository | Branch | HEAD | Unrelated Dirty Files (MUST PRESERVE) |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `5a5b4435` | `M IdentityFacets.lua`, `M PsychopatzSemanticIntentClassifier.lua` |
| `ProjectHoomans` | `main` | `9018d0ed8` (B2 commit pending) | `M PNC_SemanticTelemetryPrompt_Window.lua`, `M IntentDataset_EN.lua` |
| `DynamicTrading` | `main` | `ff9abeee` | Clean (`ahead 19`) |

## Phase Status Ledger
- `[x]` **B0 — Live Forensic Audit & Plan Freeze:** Complete.
- `[x]` **B1 — Kill Silent Drops, Acoustic `CanHear` & Native Build 42 Signals:** Complete (`psychopatzCore @ 5a5b4435`, `ProjectHoomans @ 9018d0ed8`).
- `[x]` **B2 — Turn-by-Turn Paced Runner, Bubble Floor, Non-Repetition & Director Consolidation:** Complete (`ProjectHoomans`: `PASS 80/80 lua | py=1/1 | tier0=13/13`, 44.39s).
- `[ ]` **B3 — Retire Polling Watchers, Eliminate O(N)/O(L²) Scans & Unify Direct Emitters:** In progress.
- `[ ]` **B4 — Debug Observatory, Full Multi-Repo Acceptance & Performance Gate:** Pending.
