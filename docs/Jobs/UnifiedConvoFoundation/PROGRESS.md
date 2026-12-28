# Progress: Unified N-Actor Conversation, Self-Registering Lexicon, World-Perspective & Beat Bridge Foundation

## Status
- **Current State:** `READY FOR USER LIVE TEST`
- **Active Next Chunk:** None — Phases `F1`–`F5` complete and verified locally. Ready for user SP/MP live playtest.

## Verified Live Baseline (Captured Before Execution)
| Repository | Branch | HEAD | Worktree Note |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `aa00833d` | Clean (`L1`–`L5` complete; `ProfanityLexicon_EN.lua` currently `458` entries / `894` aliases / `1,026 KB` RAM) |
| `ProjectHoomans` | `main` | `4ff1584c4` | Clean (`L3`–`L5` complete; `UnifiedConvoFoundation` docs staged under `docs/Jobs/UnifiedConvoFoundation/`) |
| `DynamicTrading` | `main` | `9eb0e262` | Clean (read-only non-regression participant; `dt_standalone` 26/26 & `dt_expanded` 26/26) |

## Verified Baseline Dataset Inventory (Pre-`F1`)
| Type | Path | Verified Counts |
| :--- | :--- | :--- |
| Upstream MIT Lexicon | `psychopatzCore/tools/nlp_datasets/lexicons/upstream/dsojevic_en.json` | `434` rows |
| Active Word Lexicon | `psychopatzCore/tools/nlp_datasets/lexicons/profanity_en.json` -> `ProfanityLexicon_EN.lua` | `458` entries, `894` aliases (`1,026 KB` RAM) |
| Companion Intent Dataset | `ProjectHoomans/tools/nlp_datasets/en/companion_intents.json` -> `IntentDataset_EN.lua` | `28` intents, `331` examples |
| Trader Intent Dataset | `DynamicTrading/tools/nlp_datasets/en/trader_intents.json` -> `IntentDataset_EN.lua` | `5` intents, `33` examples |
| Held-Out Eval Suites | `psychopatzCore/tools/convo_sandbox/eval_suites/*.json` (`5` suites) | `72/72` cases passing (`0/4` OOD false positives) |
| Regression Scenarios | `psychopatzCore/tools/convo_sandbox/scenarios/convo_audit_regressions.json` | `13` scenarios |

## Verified Pre-`F1` Architectural Gaps Being Closed
1. Hardcoded profanity enums in `LexiconRegistry.lua`, hardcoded `require(".../ProfanityPragmatics")` in `PsychopatzSemanticParser_Pipeline.lua`, and `418` empty `exceptions = {}` tables + post-1993 shock-site noise in `ProfanityLexicon_EN.lua`.
2. Fragmented multi-actor floor systems: orphaned `DialogueCircle.lua` (`0` callers), unwired `GroupFloor.PickInterjection` (`0` callers), and chorus-spamming `PNC_ConversationGroup_Fanout.lua` running full per-member context projections.
3. Missing live `WorkingMemory` & `groupFloor` injection in `ProjectHoomans` (`0` references to `workingMemory` across PH) and static `ConvoSession` tokens lacking per-turn `EpistemicReference` binding across 3-6 participants.
4. Unwired `PsychopatzConvoAtmosphere` patience (`NewPatience`/`TickTurn` have `0` live session callers) and `PsychopatzConvoHooks` landing nudges.
5. Disconnected overhead beats & spatial callouts: delivered barks (`SpeechTransport.Deliver` / `CombatTargetCallouts`) never stamp shared `WorkingMemory`, `BuildDynamicResponderResolver` picks Turn-2 by naive closest tile (`dSq`) instead of `ConversationFloor`, `resolveRelativeBearing` computes left/right from speaker facing instead of player facing when warning the player, `Beats.RegisterHook` is locked inside PH, and `PNC_SemanticBeats_MedicalRescue.lua` still holds 4 inline English fallback strings.

## Phase Tracker
- [x] **`F1`** (`psychopatzCore`): `LexiconRegistry.RegisterDomain`, `Parser.RegisterPragmaticAnnotator`, `LoadBuiltins.lua`, schema-driven compact/auto-sharded `compile_lexicon.py` (+ 1993 Knox curation: `458 -> 363` entries, `442.1 KB` pack RAM delta, `72/72` NLU eval, `29/29` social_conversation, `18/18` tier0), coreference-safe `ParseCacheKey`, synthetic 2nd-domain extensibility test + local commit.
- [x] **`F2`** (`psychopatzCore`): Unified Core `ConversationFloor` (`MAX_PARTICIPANTS = 6`, 1 primary + 0-1 bystander 1-hop cap, retired orphaned `DialogueCircle.lua`), `BindTurnTokens` over `EpistemicReference`, `social.patience.exhausted` + `Atmosphere.IsSmallTalkIntent` + `ConvoAtmosphere`/`ConvoHooks` live session wiring, `unified_convo_foundation_test.lua` (`30/30` social_conversation, `18/18` tier0) + local commit.
- [x] **`F3`** (`ProjectHoomans` + `DynamicTrading` verify): Folded PH `GroupFloor.lua` onto Core `ConversationFloor`, replaced chorus fanout + 1x shared player/world context snapshot per submit, wired live `WorkingMemory` + `groupFloor` + exhausted-patience small-talk cutoff into `Input_Lifecycle_Submission_Single_Interpretation.lua`, added `multi_actor_floor_and_patience_test.lua` (`animation_choreography` 7/7, `mp_server_file_guard` 1/1, `tier0` 18/18, DT `dt_standalone` 26/26 & `dt_expanded` 26/26) + local commit.
- [x] **`F4`** (`psychopatzCore` -> `ProjectHoomans`): Proof Pack #2 `survival_slang_en.json` -> `SurvivalSlangLexicon_EN.lua` (32 entries, 0 collisions, zero Core parser edits) + self-registering `SurvivalSlangAnnotator.lua`, `eval_suites/multi_actor_group.json` (`78/78` NLU eval, `0/4` OOD FP, `0` strict audit findings), read-only `LEGACY_AUDIT.md` (11 KEEP / 8 RETIRE) + local commits.
- [x] **`F5`** (All 3 Repos): Core `EventBeatRegistry` (`PC_Registry`), Beat -> `WorkingMemory` (`lastThreatBearing`, `lastThreatCount`, `lastBeatEventType`, `lastBeatSpeakerID`, `lastBeatAt` + `AnswerBeatFollowUp`), `BuildDynamicResponderResolver` -> `ConversationFloor`, player-relative directional bearing (`< 0.002 ms`), `MedicalRescue` pure-data `Dialogue` pools (`ph.medical_rescue.*`), `convo_sandbox --beat` probe, full cross-repo verification (`psychopatzCore` 31/31 + tier0 18/18, `ProjectHoomans` anim 7/7 + mp_guard 1/1 + tier0 18/18, `DynamicTrading` 26/26 standalone & 26/26 expanded, NLU eval 78/78, strict audit 0 findings) + local commits (`READY FOR USER LIVE TEST`).
