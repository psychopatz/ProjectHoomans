# Progress: Conversation UI Audit, 1st-Person Perspective & Grounded NLP Polish

**Status:** COMPLETED — Phases 0, 1, 2, 3, 4 & Post-Phase-4 Adversarial Audit Closure COMPLETE; Ready for user-owned live Project Zomboid playtesting.
**Next Chunk:** None (roadmap + post-Phase-4 audit closure complete).

## Post-Phase-4 Adversarial Audit Closure — COMPLETED & VERIFIED
### Findings Closed (5/5)
1. **Tier-3 Dataset Commands & `HOLD_FIRE` Admission (`psychopatzCore` + `ProjectHoomans`):**
   * Raised deterministic `Classifier.EXACT_PHRASE_SCORE` from `0.82` -> `0.88` in `PsychopatzSemanticIntentClassifier.lua` so exact curated dataset hits pass `RiskPolicy.Assess` (`high = 0.85`) while cosine TF-IDF fuzzy matches remain capped at `<= 0.80`.
   * Added `HOLD_FIRE`, `GUARD`, `SIT`, `STAND`, `ATTACK`, `HEAL`, `SLEEP`, `SCAVENGE`, `HAUL_CORPSES`, and `OPEN_INVENTORY` to `COMMAND_ACTIONS` (`Policy_Core.lua`), mapped them to `semantic.command.ack` (`LocalResponse_Resolve.lua`), and authored 1st-person Knox Country ack variants (`ack_hold_fire`, `ack_sit`, `ack_stand`, `ack_attack`) in `orders.lua`. Non-companions remain gated via `actorAuthority.eligible == false` (`ACTION_UNAVAILABLE`).
2. **Elliptical Follow-Up Classification & Grounded Reply (`ProjectHoomans`):**
   * Classified read-only `QUESTION` follow-up actions (`EXPLAIN`, `LOCATE`, `IDENTIFY`, `ELABORATE`) as `"read_only"` before `"mutating"` in `RiskPolicy.lua`.
   * Added `Internal.ResolveFollowUpQuestion` (`LocalResponse_Questions.lua` + `LocalResponse_Questions_Conversation.lua`) backed by persona/state-colored `semantic.question.followup` pool in `qa.lua` (`"wait why?"` -> `QUESTION_RECEIVED`).
3. **Injured Health Check Grounding & Factual Q&A Affordances (`ProjectHoomans`):**
   * Updated `resolveHealthStateQuestion` (`LocalResponse_Questions_Facts.lua`) to honor authoritative `context.dialogueSituation.npc.healthState` and `context.injured == true` when no explicit cognition fact is attached, plus added `ns_qno_injured` in `survival_needs.lua` (`semantic.question.needs.offer`) so injured companions ask for bandages/medical supplies instead of hitting fallback.
   * Suppressed debate affordances (`ACCEPT`/`AGREE`/`DISAGREE`) after factual status Q&A (`NPC_HEALTH_STATE`, `NPC_BITE_STATUS`, `NEEDS`, `QUANTITY`, `WELLBEING`, `ACTIVITY`, `WEATHER`, `TIME`, `DATE`, `CURRENT_LOCATION`) in `GeneratedAffordanceProvider.lua`.
4. **Capitalized Root Choice Utterances (`ProjectHoomans`):**
   * Updated `RootChoices.lua` (`utterance = "Who are you?"`, `"Where are you from?"`).
5. **Hardened Harness Gates & Pure-ASCII Hygiene (`psychopatzCore`):**
   * Updated `nlu_eval.py` to fail any non-OOD case that lands on `ASK_CLARIFICATION` unless explicitly expected.
   * Added `expectBranch`/`forbidBranch` scenario checks in `convo_sandbox.py`, strengthened `convo_audit_regressions.json` (11/11 PASS), and added `factual_health_no_debate` + `factual_needs_no_debate` probes in `transcript_crawler.py` (6/6 PASS).
   * Replaced non-ASCII `» ` with `>> ` in `PsychopatzSemanticAutocomplete.lua` & `PsychopatzConversationMsgInput_Interaction.lua` and em-dash with `-` in `psychopatzCore/.../{EN,TL}/Conversation/UI.json`.
### Verification Evidence
* All 3 audit repro commands verified end-to-end (`COMMAND_ACCEPTED` on all 5 companion commands; `QUESTION_RECEIVED` on `"wait why?"`, `"you look kinda hurt"`, `"you running low on anything?"`; zero debate buttons on factual Q&A; zero fallback warnings).
* `convo_sandbox.py` strict gates: `--audit-all` **0 findings** (895 pools), `--audit-ui` **0 findings** (41 files), `--audit-affordances` **6/6 PASS**, `--eval-nlu` **34/34 PASS (100.0%, 0/3 OOD FPs)**, `--crawl-ui --out-dir /tmp/convo_post_audit` **102 turns, 0 errors, 0 warnings**, `--run-scenarios` **11/11 PASS**.
* `pz_verify.py --kahlua --severity ERROR`: 0 errors on all modified mod Lua files; `git diff --check` clean; `psychopatzCore` **42/42 Lua \| 19/19 Py \| 17/17 Tier 0**, `DynamicTrading` **21/21 Lua \| 17/17 Tier 0**, `ProjectHoomans` (`semantics_convo_engine` + `conversation_director`) **26/26 Lua \| 17/17 Tier 0**.

## Phase 4 — COMPLETED & VERIFIED
### Deliverables Shipped
1. **Promoted Permanent Tier-0 Gates (`psychopatzCore`):**
   * Added `Audit.ALLOWED_CHOICE_TAGS` (16 approved `[Tag]` cues), `Audit.THIRD_PERSON_CHOICE_PATTERNS`, and `Internal.CheckChoiceLabelPerspective` in `DialogueQualityAudit.lua`.
   * Enforced `unknown_when_key == 0` (against `Dialogue.KnownWhenKeys`) and 1st-person spoken-choice + `[Tag]` whitelist compliance inside `DialogueQualityAudit_Scoring.lua` (`ScorePool` + `ScoreStory` -> `Audit.VerifyGate`).
   * Updated `tools/test_kernel/lua/dialogue_quality_gate.lua` to allow adopter repos (`ResponseCatalog_Core`) to register domain-owned `KnownWhenKeys` before running `VerifyGate`. Verified `tier0=17/17` PASS across all 3 repos.
2. **Multi-Turn Regression Scenarios & Permanent Lua 5.1 Domain Tests (`psychopatzCore`, `ProjectHoomans`, `DynamicTrading`):**
   * Added 10-case multi-turn scenario suite `psychopatzCore/tools/convo_sandbox/scenarios/convo_audit_regressions.json` (`10/10 PASS`) covering Tiffany Leonard bond isolation + repeat escalation, `"dont shoot!"` vs `STAY`, `"wait why?"` follow-up, non-companion authority refusal, post-clarification & known-identity affordance hygiene, ASCII pause-dash de-escalation (`"Easy - I'm sorry, backing off."`), `nearbyLive` radio coherence, panicked/injured rich-state + command acks, and trader slang/destination routing.
   * Added `psychopatzCore/tests/domains/social_conversation/convo_perspective_and_nlu_regression_test.lua` and rebuilt `tests/test_manifest.json`.
   * Added `ProjectHoomans/tests/domains/semantics_convo_engine/convo_authority_and_affordances_test.lua` and rebuilt `tests/test_manifest.json`.
   * Added `DynamicTrading/tests/domains/conversation_radio_ui/trader_convo_perspective_and_nlu_test.lua` (covering `DT_STANDALONE` with `PNC == nil`, `nearbyLive` radio openings, 1st-person choices, and `VerifyGate`), updated `trader_roster_service_extended_test.lua` to assert `ui_utility` `"Back to topics"`, and rebuilt `tests/test_manifest.json`.
3. **Full Multi-Repo Verification:**
   * `convo_sandbox.py --audit-all --repo all --strict`: **0 findings** across 894 pools.
   * `convo_sandbox.py --audit-ui --repo all --strict`: **0 findings** across 41 files.
   * `convo_sandbox.py --audit-affordances --repo all --strict`: **4/4 PASS**.
   * `convo_sandbox.py --eval-nlu --repo all --strict`: **34/34 PASS (100.0%, 0/3 OOD FPs)**.
   * `convo_sandbox.py --crawl-ui --repo all --out-dir /tmp/convo_p4_final --strict`: **102 turns (29 stories), 0 errors, 0 warnings**.
   * `convo_sandbox.py --run-scenarios .../convo_audit_regressions.json`: **10/10 PASS**.
   * `pz_verify.py --kahlua --severity ERROR`: **0 errors** on all Phase 1–4 changed mod Lua files across all 3 repos (`psychopatzCore`, `ProjectHoomans` 27 files, `DynamicTrading` 16 files); all modified JSON files valid; `git diff --check` clean.
   * `psychopatzCore`: `tests/run_tests.py --suite all` -> **PASS 42/42 lua | py=19/19 | tier0=17/17**.
   * `DynamicTrading`: `tests/run_tests.py --suite all` -> **PASS 21/21 lua | tier0=17/17** (both `DT_STANDALONE` and `DT_EXPANDED`).
   * `ProjectHoomans`: `tests/run_tests.py --domain semantics_convo_engine --domain conversation_director` -> **PASS 26/26 lua | tier0=17/17**; `--suite all` -> `100/108 lua | py=1/1 | tier0=17/17` (all 8 failures are pre-existing unrelated defects from prior commit `cbb7b0214` in untouched `PNC_NPCAuthoringAttributes.lua`, `StartingCompanionBudgetMode`, and `UI_PNC_RPG_SelectedTraits`; 0 conversation/dialogue/NLU failures).

## Phase 3 — COMPLETED & VERIFIED
### Deliverables Shipped
1. **Rich-State Openings, `nearbyLive` Radio Coherence & NLU Dash Normalization (`psychopatzCore`):**
   * Added `"nearbyLive"` to `Dialogue.KnownWhenKeys` (`Dialogue.lua`) and `FIELD_GROUPS` (`sandbox_worker.lua`), plus `core_open_injured_radio`, `core_open_panicked_ip`, and `core_open_radio_nearby_live` in `PsychopatzCore/Dialogue/Social/opening.lua`.
   * Normalized standalone ASCII pause dashes (`" - "`) in `PsychopatzSemanticNormalizer.lua` (preserving hyphenated compounds) and added `DEESCALATE_TAIL` + `core.social.apologize_deescalate` in `PsychopatzSocialNLU.lua` so hostile de-escalation button clicks (`"Easy - I'm sorry, backing off."`) parse cleanly as `APOLOGIZE` (99%).
   * Updated `sandbox_worker.lua` to track per-session `askCounts` (`ctx.askCount`), handle `ui_utility` (`reopen`/`story_cancel`), and dispatch `semantic_group_click_frame` / `navigationExchange` hub clicks cleanly.
2. **Eliminated Generic Fallbacks, Enriched Repeat Escalation & Reactive Follow-Ups (`ProjectHoomans`):**
   * Forwarded `combatReactionRole`, `channel`, `nearbyLive`, `signal`, `injured`, `askCount`, `approval`, `hostile`, `isNightOrDusk`, `bondClass`, `isEstranged`, and `relationQuadrant` in `LocalResponse_SelectorContext.lua`.
   * Routed `COMMAND_ACCEPTED` through `semantic.command.ack` (`LocalResponse_Resolve.lua`) so companions reply in-character (`"On your tail."`, `"Understood. Holding position."`) instead of robotic `"Okay."`.
   * Enriched `semantic.question.whats_up` (`qa.lua`) across panicked/injured, hostile, annoyed, `askCount >= 2`, `channel="radio"` (`nearbyLive`, trader, companion), guard, high-bond, fog, snow, and night states, plus `askCount >= 2` escalation on `semantic.question.activity` and `semantic.question.wellbeing`.
   * Enriched `semantic.ask_clarification` (`conflict_and_reactions.lua`) with persona/surface-colored deflections (`ph_ac_panicked`, `ph_ac_radio_weak`, `ph_ac_radio_nearby`, `ph_ac_radio`, `ph_ac_guard`, `ph_ac_withdrawn`).
   * Suppressed debate affordances (`ACCEPT`/`AGREE`/`DISAGREE`) after `NPC_BACKSTORY` refusal in `GeneratedAffordanceProvider.lua` and suppressed casual `question.weather` in `whats_up` follow-ups when NPC is injured or panicked (`StaticProvider_Collect.lua`).
3. **Nearby-Live Trader & Guard Radio Openings (`DynamicTrading`):**
   * Added `dt_open_trader_radio_nearby` and `dt_open_guard_radio_nearby` (`channel = "radio", nearbyLive = true`) in `DTCommon/Dialogue/Social/trader_opening.lua`.
4. **Gate Verification:**
   * `--crawl-ui --repo all --out-dir /tmp/convo_p3_final --strict`: **102 turns (29 stories), 0 errors, 0 warnings** (`GENERIC_FALLBACK_ON_RICH_STATE=0`).
   * `--audit-all --repo all --strict`: **0 findings** (894 pools); `--audit-ui --repo all --strict`: **0 findings**; `--audit-affordances --repo all --strict`: **4/4 PASS**; `--eval-nlu --repo all --strict`: **34/34 PASS (100.0%, 0/3 OOD FPs)**.
   * `pz_verify --kahlua --severity ERROR`: 0 errors on all modified mod Lua files; `git diff --check` clean; domain tests 100% green (`psychopatzCore` 13/13, `ProjectHoomans` 25/25, `DynamicTrading` 3/3).

## Phase 2 — COMPLETED & VERIFIED
### Deliverables Shipped
1. **Single-Authority `Dialogue.KnownWhenKeys` (`psychopatzCore` + `ProjectHoomans`):**
   * Added `Dialogue.KnownWhenKeys` and `Dialogue.RegisterKnownWhenKeys(keys)` in `Dialogue.lua`; `ResponseCatalog_Core.lua` registers its canonical `CONDITION_FIELDS` at load time, eliminating all 17 `unknown_when_key` findings across 894 pools (`--audit-all --repo all --strict`: 0 findings).
2. **NLU Edge Cases, Minimal Pairs & Datasets (`psychopatzCore` + `ProjectHoomans` + `DynamicTrading`):**
   * Separated `"sh"` from `"s"` in `PsychopatzSemanticEnglishNLP.PhoneticKey` (preventing `"shoot"` -> `"stay"` phonetic collision) and added explicit `pnc.command.hold_fire_*` patterns (`"dont shoot!"` -> `REQUEST:HOLD_FIRE`).
   * Stripped interrogative-only discourse prefixes (`"wait why?"`, `"hold on what?"`) in `ClausePreParser_Matchers`, guarded `WAIT` verb-frame against interrogative tails, and wrapped `FollowUp.Resolve` in `IR.New` so elliptical follow-ups pass `IR.Validate` cleanly.
   * Fixed `IR.New` to preserve `spec.topic` for `IntentClassifier` -> `TopicRegistry` dispatch; normalized `"RECIPIENT"` vs `""` subject on `REPLY_ACTS` in `PNC_SemanticDiscourseResolver_Scoring` to prevent `core.social.apologize` vs `pnc.social.apologize` ambiguity ties.
   * Expanded `PsychopatzSocialNLU` (`THREATEN`, casual `FAREWELL`), synced and expanded `ProjectHoomans/tools/nlp_datasets/en/companion_intents.json` -> `common/.../IntentDataset_EN.lua` (28 intents, 329 phrases, 0/4 OOD FPs), and added compiled `DynamicTrading/tools/nlp_datasets/en/trader_intents.json` -> `DTCommon/.../IntentDataset_EN.lua` (5 intents, 33 phrases, 0/4 OOD FPs).
   * Reconciled `"don't follow me"` (`REQUEST:STOP`) and `"need any food or water?"` (`OFFER:ITEM` -> `OFFER_RECEIVED`) + added `ph_needs_check_question` (`"you running low on anything?"` -> `QUESTION_RECEIVED`).
3. **Authority & Post-Turn Affordance Sanity (`ProjectHoomans`):**
   * Enforced `actorAuthority.eligible == false` in `Policy_IntentBranch.lua` + `LocalResponse_Resolve.lua` so non-companions refuse companion orders instead of returning `COMMAND_ACCEPTED`.
   * Suppressed debate affordances (`ACCEPT`/`AGREE`/`DISAGREE`) after `ASK_CLARIFICATION` / `AMBIGUOUS_INPUT` and after identity disclosure in `GeneratedAffordanceProvider.lua`; blocked `question.identity` re-injection in `StaticProvider_Identity.lua` and `Suggestions_Build_Sources.lua` whenever `knowsName == true`.
4. **Gate Verification:**
   * `--audit-all --repo all --strict`: **0 findings** (894 pools).
   * `--audit-ui --repo all --strict`: **0 findings**.
   * `--audit-affordances --repo all --strict`: **4/4 PASS**.
   * `--eval-nlu --repo all --strict`: **34/34 PASS (100.0%)**, **0/3 OOD false positives**.
   * Affected Lua suites green: `psychopatzCore` `social_conversation` (13/13), `ProjectHoomans` `semantics_convo_engine` + `conversation_director` (25/25), `DynamicTrading` `conversation_radio_ui` + `dt_abstract_standalone` (3/3); `pz_verify --kahlua --severity ERROR`: 0 errors.

## Phase 1 — COMPLETED & VERIFIED
### Deliverables Shipped
1. **Rendering Priority Flip & `ui_utility` Separation (`psychopatzCore` + `ProjectHoomans`):**
   * `DialogueStories_Runners.lua`, `ConvoSession_Turns.lua`, `sandbox_worker.lua`, `Input_Lifecycle_Presentation_Interaction.lua`, and `Input_Lifecycle_Presentation_Choices.lua` now prioritize 1st-person spoken utterances (`utterance` / `say`) by default, preserve explicit whitelisted `[Tag] <1st-person>` cues, and explicitly mark navigation/tool controls (`Back`, `Back to topics`, `View Dossier`, `Show Debug Text`, `Start Conversation Again`) as `kind = "ui_utility"`, `log = false`.
2. **Single-Source 1st-Person Copy Unification (`EN` + `TL` Parity):**
   * Rewrote all 149 static 3rd-person/meta choice labels across `psychopatzCore` (`UI.json` EN/TL, `CoreCheckIn.lua`, `CoreIdentity.lua`, `social_core_stories*.lua`), `ProjectHoomans` (`UI.json` EN/TL, `UI_PNC_Conversation.json` EN/TL, `CompanionCheckIn.lua`, `ResponseCatalog_PoolOffers.lua`, `PNC_CoreSemanticPack.lua`, `CapabilityProvider.lua`, `SocialProvider.lua`, `RootChoices*.lua`, and all 5 story packs covering 29 stories), and `DynamicTrading` (`DTCommon_TraderConvoChoices.lua`, `DTCommon_TraderConvoPolicy.lua`, `trader_social.lua`).
3. **Gate Verification:**
   * `--audit-ui --repo all --strict`: **0 findings** (down from 149 across 41 files).
   * `--crawl-ui --repo all`: **0** `THIRD_PERSON_OR_META` (down from 94), **0** `THIRD_PERSON_DASH_SUMMARY` (down from 1), **0** `LABEL_UTTERANCE_MISMATCH` (down from 88).
   * `pz_verify.py --kahlua --severity ERROR`: 0 errors on all changed Lua files.
   * Affected Lua suites green: `psychopatzCore` `social_conversation` (13/13), `ProjectHoomans` `semantics_convo_engine` + `conversation_director` (25/25), `DynamicTrading` `conversation_radio_ui` (2/2).

## Verified Repo Baseline (Pre-Phase-1)
| Repository | Branch | HEAD | Working Tree State |
|---|---|---|---|
| `psychopatzCore` | `main` | `31900f48` | Phase 0 harness upgrades on disk (`tools/convo_sandbox/*`) |
| `ProjectHoomans` | `main` | `acb9248c2` | Phase 0 job docs on disk (`docs/Jobs/ConversationUIAuditAndPolish/*`) |
| `DynamicTrading` | `main` | `ca9b26c0` | Clean |

## Phase 0 — COMPLETED & VERIFIED
### Deliverables Shipped
1. **`psychopatzCore/tools/convo_sandbox/sandbox_worker.lua`** (`luac5.1 -p` PASS):
   * Fixed `primaryBond(npc)` NPC-to-NPC bond bleed: strictly matches `player:*` target keys and exposes `bondTargetKey` + `isolatedNpcBondCount`. Verified live on `Tiffany Leonard` (`n_ashwo_17jk1`): no longer greets the player as `"Hey Mom."` (`isolatedNpcBondCount=2`, `bond=player:sandbox`, reply=`"Keep it steady and keep your weapons holstered. What do you need?"`).
   * Added `ctx.actorAuthority`, `ctx.surface` (`full|inline|radio`), `ctx.nearbyLive`, and radio vs. in-person capability parity (`physicalTrade` stripped on radio, `remoteSummon` added).
   * Added `buildAuditContext()` returning grounded `situation`, `selection` (`tier`, `isFallback`, `matchedWhen`, top-3 `topRejected`), and `nextChoices` on `OPEN_SESSION`, `CLICK_CHOICE`, `SAY`, and `EVENT`.
   * Added `EVAL_NLU` RPC (with `setupTurns`) and `owner` filtering (`core|hoomans|dt`) on `AUDIT_POOL` and `LIST_STORIES`.
2. **`psychopatzCore/tools/convo_sandbox/ui_perspective_audit.py`** (`py_compile` PASS):
   * Static + live 1st-person perspective & `[Tag]` whitelist linter (`--audit-ui --repo core|hoomans|dt|all --strict`).
3. **`psychopatzCore/tools/convo_sandbox/nlu_eval.py`** + **`eval_suites/{core_social,hoomans_commands_and_chat,dt_trader}.json`** (`py_compile` PASS):
   * Held-out NLU evaluation suite + Confusion Matrix (`--eval-nlu --repo core|hoomans|dt|all --suite <cat>|all --strict`).
4. **`psychopatzCore/tools/convo_sandbox/transcript_crawler.py`** (`py_compile` PASS):
   * Persona x Surface UI crawler (`--crawl-ui --repo ... --surface ... --persona ... --out-dir <dir>`) emitting Context-Card Markdown + JSONL transcript packs, plus `--audit-affordances`.
5. **`psychopatzCore/tools/convo_sandbox/convo_sandbox.py`** (`py_compile` PASS):
   * Wired `--repo`, `--surface`, `--persona`, `--suite`, `--audit-context`, `--audit-ui`, `--audit-affordances`, `--eval-nlu`, `--crawl-ui`, `--out-dir`, and multi-turn `--run-scenarios` assertions.

## Quantified Phase 0 Baseline Defect Ledger (Targets for Phases 1–4)
### 1. Static UI Perspective Audit (`--audit-ui --repo all`)
* **149 findings across 41 files** (`PsychopatzCore`: **43**, `ProjectHoomans`: **93**, `DynamicTrading`: **13**; `third_person_or_meta`: 147, `third_person_dash_summary`: 2).
* Top offending files:
  * `ProjectHoomans/.../translation/EN/Conversation/UI.json` (26)
  * `ProjectHoomans/.../Dialogue/Stories/social_exchanges.lua` (15)
  * `psychopatzCore/.../translation/EN/Conversation/UI.json` (15)
  * `DynamicTrading/.../Dialogue/Stories/trader_social.lua` (11)
  * `ProjectHoomans/.../translation/EN/Conversation/Text/UI_PNC_Conversation.json` (9)
  * `psychopatzCore/.../Dialogue/Stories/social_core_stories.lua` (9) & `social_core_stories_extended.lua` (9)
  * `ProjectHoomans/.../Dialogue/Stories/encounters.lua` (8), `world_and_camp_extended.lua` (8), `gossip.lua` (6), `world_and_camp.lua` (6)
  * `psychopatzCore/.../ConvoEngine/UI/Dialogue/CoreCheckIn.lua` (6) & `CoreIdentity.lua`

### 2. Live UI Crawl Baseline (`--crawl-ui --repo all --out-dir /tmp/convo_baseline_audit`)
* **102 turns crawled (29 stories)**: **98 errors, 92 warnings** (`NPC_BOND_LEAK=0`, `EMPTY_OR_ELLIPSIS_REPLY=0`, `UNEXPANDED_TOKEN=0`):
  * `THIRD_PERSON_OR_META`: **94**
  * `THIRD_PERSON_DASH_SUMMARY`: **1**
  * `ABSURD_POST_CLARIFICATION_AFFORDANCE`: **3**
  * `GENERIC_FALLBACK_ON_RICH_STATE`: **4**
  * `LABEL_UTTERANCE_MISMATCH`: **88**

### 3. Post-Turn Affordance Audit (`--audit-affordances --repo all`)
* **1/4 passed, 3 failed**:
  * `clarification_gibberish`: FAIL (`generated.accept`, `generated.agree`, `generated.disagree` visible after `ASK_CLARIFICATION`)
  * `known_identity_repeat`: FAIL (`question.identity`, `generated.accept`, `generated.agree` visible after repeating name)
  * `non_companion_order_gate`: FAIL (`COMMAND_ACCEPTED` fired for non-companion stranger)
  * `radio_trader_no_physical_trade`: PASS

### 4. Held-Out NLU Eval Baseline (`--eval-nlu --repo all`)
* **20/33 passed (60.6%)**, **0/3 OOD gibberish false positives**.
* Exact baseline failures to resolve in Phase 2 (or reconcile if semantic intent is legitimately `STOP`/`OFFER`):
  * `core_farewell_casual` (`"gotta run, stay safe"` -> `NO_MATCH`)
  * `core_apologize` (`"hey sorry about that"` -> `NO_MATCH`)
  * `core_threat` (`"i'll shoot you if you move"` -> `NO_MATCH`)
  * `core_followup_wait_why` (`"wait why?"` -> `REQUEST:STAY` 69% — `"wait"` steals elliptical `ASK_WHY`)
  * `ph_minimal_pair_dont_shoot` (`"dont shoot!"` -> `REQUEST:STAY` 91% — collides with `HOLD_FIRE`)
  * `ph_negation_dont_follow` (`"don't follow me"` -> `REQUEST:STOP` 100% — verify whether `STOP` vs `STAY` is canonical and align policy/eval)
  * `ph_non_companion_order_blocked` (`"stay here"` on stranger -> `COMMAND_ACCEPTED`)
  * `ph_casual_injury_concern` (`"you look kinda hurt"` -> `NO_MATCH`) & `ph_casual_hurt_short` (`"u hurt?"` -> `NO_MATCH`)
  * `ph_needs_check_casual` (`"need any food or water?"` -> `OFFER:ITEM` 89% — verify whether `OFFER_RECEIVED` vs `QUESTION_RECEIVED` is desired)
  * `ph_return_to_base` (`"head back to base"` -> `NO_MATCH`)
  * `dt_ask_destination` (`"where are you heading next?"` -> `NO_MATCH`)
  * `dt_slang_barter_browse` (`"got any meds or ammo?"` -> `NO_MATCH`)

### 5. Pool Audit Baseline (`--audit-all` per repo)
* `core` (102 pools): **0 findings**
* `hoomans` (586 pools): **7 flagged pools / 17 `unknown_when_key` findings** (`semantic.combat.assault.hostile_taunt` 4, `friendly_fire` 3, `leader_loss.reaction` 3, `farewell.depart` 3, `medical.distress.teammate` 2, `assault.react` 1, `question.activity` 1)
* `dt` (20 pools): **0 findings**
