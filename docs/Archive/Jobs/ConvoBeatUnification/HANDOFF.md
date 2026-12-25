# Handoff: Convo & Beat Unification (`ConvoBeatUnification`)

## Session Baton
- **updated_at:** `2026-12-07T08:04:00Z`
- **State:** `USER_ACCEPTANCE` (`committed_handoff`, `phase_commit: self`)
- **Evidence:** `TEST_VERIFIED` across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`
- **Participant Commit Vector:**
  - `psychopatzCore @ 80f86c2c`: `PASS 22/22 lua | py=3/3 | tier0=13/13` (33.44s) — preserved unrelated dirty `IdentityFacets.lua`, `PsychopatzSemanticIntentClassifier.lua`
  - `ProjectHoomans`: `PASS 84/84 lua | py=1/1 | tier0=13/13` (67.66s) — preserved unrelated dirty `PNC_SemanticTelemetryPrompt_Window.lua`, `IntentDataset_EN.lua`
  - `DynamicTrading @ ff9abeee`: `PASS 11/11 lua | tier0=13/13` (2.26s) — clean

## What Became True in Phase D (`D0`–`D4`)
- **D0 (`AUDIT_PHASE_D.md`):** Mapped every `ProjectHoomans.ChatterDensity` reader/non-reader, audited all 153 real `.convo` packs (0 errors, 770 pools), pinpointed why nearby roamers stayed silent (1-member group isolation + unscaled stacked cooldowns), traced the blank NPC bubble before `"I'm with Copper Exchange."` to missing empty-text guards in payload/session/chat UI, and traced `faction=neutral` console logs to `PNC_PathService_Logging.lua` printing `tacticalClass` as `faction=`.
- **D1 (Zero-Cost-When-OFF Director X-Ray Observatory):** Upgraded `PNC_SemanticBeats_Audit`, `PNC_BeatDebugModel`, `PNC_BeatDebugWindow`, `SpeechTransport`, `SemanticSpeechPresentation`, and `PsychopatzSocialFlavorClient` with pipeline funnel counters, ranked drop codes, `.convo` resolution trace ring, 16-tile local-bubble NPC inspector (`LOCAL X-RAY` tab), delivery origin/bypass monitor (`DialogueBeats`/`SceneAdopters`/`StreetInteraction`/`InteractiveConvo`/`Combat`/`BYPASS_DIRECT` + empty/duplicate flags), and an on-demand `PROBE LOCAL BEAT` button. Verified 0 allocations when `BeatsAuditEnabled == false`.
- **D2 (End-to-End Sandbox Wiring & `.convo` Fixes):** Added authoritative `ConversationDirector.GetSandboxTuning()` + `SyncClientCadence()` scaling `envCheckIntervalMs`, `floorGapMs`, `cooldownScale`, `thresholdScale`, and `PsychopatzSocialFlavorClient` ambient cadence (`Off`/`Quiet`/`Cinematic`/`Lively`) across `DialogueBeats`, `DialogueBeats_Environment`, `GroupBanter`, `WeatherAndExposure`, `CoPresenceService`, and `SocialFlavorClient`. Added missing ambient event mappings to `Reaction_Pools.lua` and fixed `affiliation.factionID` group key lookup.
- **D3 (Blank Bubble Fix & Roamer/Neighbor Banter):** Eliminated empty bubbles across `Input_Presentation_Responses_Payloads`, `Input_Presentation`, `PNC_ConversationDefinition_Lifecycle_Disclosure`, `PNC_SemanticSpeechPresentation_Delivery`, `PsychopatzConversationSession`, and `PsychopatzConversationChat_Layout`. Reconciled `PNC_PathService_Logging` (`faction=` vs `tacticalClass=`). Added bounded nearby roamer/neighbor 2-turn passing exchanges (within 8 tiles) inside `PNC_SemanticBeats_GroupBanter`.
- **D4 (Real-Runtime Verification):** Added `tests/domains/conversation_director/director_xray_sandbox_and_neighbor_banter_test.lua` (`5/5` cases passing against real `.convo` packs, zero mocked `ResolveLine`), rebuilt manifest, and passed `--suite all` + `git diff --check` sequentially across all 3 repos.

## User In-Game SP / Dedicated MP Live Test Checklist
1. **Sandbox ChatterDensity Responsiveness:** Toggle `ProjectHoomans.ChatterDensity` between `Quiet`, `Cinematic`, and `Lively` and inspect the Beat Debug Window (`OVERVIEW` tab) to verify live `Env Check / Floor Gap`, `Cooldown / Threshold Scale`, and `Client Ambient Cadence` scale immediately.
2. **Nearby Roamer / Neighbor Banter:** Stand near two calm roaming/independent NPCs within 6–8 tiles (or click `PROBE LOCAL BEAT` in Beat Debug Window) and verify they hold a brief 2-turn passing exchange overhead.
3. **Zero Blank Conversation Log Bubble:** Ask an NPC `"what faction are you with"` in the Conversation UI and verify **0** empty NPC bubbles appear before `"I'm with Copper Exchange."`.
4. **Director X-Ray Observatory:** Enable `ProjectHoomans.BeatsAudit` in Debug Hub, open `ConvoEngine Beat Lab`, and inspect `OVERVIEW` (Funnel, Top Drops, Origin/Bypass Monitor) and `LOCAL X-RAY` (16-tile NPC blockers + `.convo` resolution trace). Disable `BeatsAudit` and confirm zero overhead.
