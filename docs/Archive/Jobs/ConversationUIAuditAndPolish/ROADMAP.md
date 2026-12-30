# Roadmap: Conversation UI Audit, 1st-Person Perspective & Grounded NLP Polish

## Parent Objective
Deliver a fully audited, 1st-person spoken, functionally verified, and edge-case-hardened conversation UI and NLU pipeline across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`, backed by filterable `convo_sandbox` audit/eval tooling and permanent Tier-0 gates.

## Non-Goals
* Do not create a second dialogue engine, revive CodeBuilder, or reintroduce `.convo` files.
* Do not add runtime LLM dependencies; PBrainZ remains strictly optional.
* Do not patch vanilla Project Zomboid files or launch native PZ binaries.

## Phased Execution Plan

### Phase 0 — Harness Upgrade, Parity Fixes & Full Baseline (`psychopatzCore`)
* **Owned Paths:**
  * `ProjectHoomans/docs/Jobs/ConversationUIAuditAndPolish/{ARCHITECTURE,ROADMAP,PROGRESS}.md`
  * `psychopatzCore/tools/convo_sandbox/{sandbox_worker.lua,convo_sandbox.py,ui_perspective_audit.py,nlu_eval.py,transcript_crawler.py}`
  * `psychopatzCore/tools/convo_sandbox/eval_suites/{core_social,hoomans_commands_and_chat,dt_trader}.json`
* **Deliverables:**
  1. Fix `sandbox_worker.lua` `primaryBond(npc)` NPC-to-NPC bond leak (`player:*` keys only + isolated NPC-bond telemetry) and populate `ctx.actorAuthority` + surface/channel parity (`full` / `inline` / `radio`).
  2. Add `--repo`, `--surface`, `--persona`, `--suite` filters across `convo_sandbox.py`.
  3. Implement `--audit-context`, `--audit-ui` (with strict `[Tag]` whitelist), `--audit-affordances`, `--eval-nlu` (Confusion Matrix + minimal pairs + gibberish), `--crawl-ui` (Markdown + JSONL Context-Card Transcript Pack), and multi-turn `--run-scenarios`.
  4. Generate filtered baseline reports for `core`, `hoomans`, and `dt` and record the exact Defect Ledger in `PROGRESS.md`.
* **Acceptance Gate:** `convo_sandbox.py` runs cleanly across `--repo core`, `--repo hoomans`, `--repo dt`, and `--repo all`; `Tiffany Leonard` no longer calls the player `"Mom"`; baseline Defect Ledger is quantified with zero guesswork.

### Phase 1 — 1st-Person UI Refactor & Single-Source Copy Unification (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`) [COMPLETED]
* **Owned Paths:**
  * `psychopatzCore/.../ConvoEngine/{DialogueStories_Runners.lua,ConvoSession_Turns.lua,TopicRegistry.lua,UI/Dialogue/*.lua}`, `psychopatzCore/.../Dialogue/Stories/*.lua`, `psychopatzCore/.../translation/EN/Conversation/UI.json`
  * `ProjectHoomans/.../ConvoEngine/Dialogue/{Input_Lifecycle_Presentation_Interaction.lua,Input_Lifecycle_Presentation_Choices.lua,ResponseCatalog_PoolOffers.lua,Suggestions_*.lua}`, `.../ConvoEngine/Suggestions/*.lua`, `.../ConvoEngine/Topics/RootChoices*.lua`, `.../ConvoEngine/UI/Dialogue/CompanionCheckIn.lua`, `.../Dialogue/Stories/*.lua`, `.../Dialogue/UI/suggestion_labels.lua`, `.../translation/EN/Conversation/{UI.json,Text/UI_PNC_Conversation.json}`
  * `DynamicTrading/.../Conversation/{DTCommon_TraderConvoChoices.lua,DTCommon_TraderConvoPolicy.lua,Topics/*.lua}`, `.../Dialogue/Stories/trader_social.lua`
* **Deliverables:**
  1. Flip display selection in `suggestionText`, `DialogueStories_Runners`, and `ConvoSession_Turns` to render 1st-person spoken utterances by default, reserving `kind = "ui_utility"` for navigation/debug controls.
  2. Collapse drifted button copy between `UI.json`, `UI_PNC_Conversation.json`, `suggestion_labels.lua`, and Lua `labelFallback`s.
  3. Rewrite all remaining 3rd-person/meta button labels across Core, Hoomans (suggestions, check-ins, combat triage, root/category choices, all 29 stories), and DynamicTrading into natural 1st-person Knox Country speech with sparing, whitelisted `[Tag]` cues where disambiguation adds clarity.
* **Acceptance Gate:** `convo_sandbox.py --audit-ui --repo all --strict` returns **0** 3rd-person/meta leaks and **0** invalid `[Tag]` uses; all existing UI/story tests pass.

### Phase 2 — Broken Data, Functional Audit, NLU Collisions & Affordance Sanity (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`) [COMPLETED]
* **Owned Paths:**
  * `psychopatzCore/.../ConvoEngine/NLU/{PsychopatzSemanticClausePreParser*.lua,PsychopatzSemanticFollowUp.lua,PsychopatzSemanticParser*.lua,Social/PsychopatzSocialNLU.lua}`
  * `ProjectHoomans/.../ConvoEngine/{Dialogue/Policy_IntentBranch.lua,Suggestions/GeneratedAffordanceProvider.lua,Suggestions/StaticQuestionProvider.lua,Intents/IntentDataset_EN.lua}`, `ProjectHoomans/tools/nlp_datasets/en/companion_intents.json`, affected `PNC/Dialogue/*.lua` packs (17 `unknown_when_key` findings)
  * `DynamicTrading/.../Conversation/` & trader intent dataset
* **Deliverables:**
  1. Fix all 17 `unknown_when_key` pool findings across the 7 flagged pools and sweep high-frequency pools for shadowed/unreachable variants.
  2. Fix NLU edge cases exposed by `--eval-nlu`: `"dont shoot!"` -> `HOLD_FIRE` (not `STAY`), `"wait why?"` -> elliptical `ASK_WHY` (not `STAY`), non-companion command authority enforcement, negation handling, and slang/casual survival coverage via expanded compiled intent datasets (including a trader dataset for DT).
  3. Fix post-turn affordances: suppress debate affordances (`generated.accept`/`agree`/`disagree`) after `ASK_CLARIFICATION` and identity repetition; hide `question.identity` once `knowsName == true`.
  4. Verify every clickable choice, hub, and radio-vs-live route executes cleanly with zero no-ops or errors.
* **Acceptance Gate:** `--audit-all --strict` = 0 findings; `--audit-affordances --strict` = 0 errors; `--eval-nlu --repo all` meets >= 95% accuracy with 0% gibberish false positives and 0 minimal-pair collisions.

### Phase 3 — Conversational Polish ("Person Without LLM") (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`) [COMPLETED]
* **Owned Paths:** High-frequency `Dialogue/Social/*.lua`, `Dialogue/Questions/qa.lua`, `Dialogue/Needs/*.lua`, `Dialogue/Stories/*.lua`, session repeat/follow-up adapters, and EN/TL overlays.
* **Deliverables:**
  1. Audit the regenerated `--crawl-ui` Transcript Packs per repo (`core` -> `hoomans` -> `dt`) turn by turn.
  2. Eliminate generic fallback overrides on rich NPC states (e.g., `qa_wu_def` when injured, high-bond, panicked, or in crisis/storm).
  3. Polish session repeat escalation (`askCount >= 2`), reactive pragmatic follow-up pill promotion (surfacing direct 1st-person follow-ups to NPC hooks), persona-colored uncertainty deflections, and `channel.nearbyLive` radio coherence.
* **Acceptance Gate:** Regenerated `--crawl-ui` Transcript Packs across all personas & surfaces show 0 critical grounding/immersion flags and crisp, human-feeling exchanges.

### Phase 4 — Permanent Tier-0 Gates, Regression Suites & Multi-Repo Verification (All 3 Repos) [COMPLETED]
* **Owned Paths:** `psychopatzCore/.../ConvoEngine/DialogueQualityAudit*.lua`, `psychopatzCore/tools/test_kernel/`, domain `*_test.lua` suites & scenario JSONs across all 3 repos.
* **Deliverables:**
  1. Promote UI perspective checks, `[Tag]` whitelist enforcement, and `unknown_when_key == 0` into `DialogueQualityAudit.VerifyGate` (Tier 0).
  2. Add multi-turn regression scenario suites + Lua 5.1 domain tests for all fixed bugs.
  3. Run `pz_verify.py --kahlua --severity ERROR` and `python3 tests/run_tests.py --suite all` across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading` (both `DT_STANDALONE` and `DT_EXPANDED`).
* **Acceptance Gate:** 100% green across Tier 0, Lua 5.1 suites, Kahlua2 static lint, `--audit-ui`, `--audit-affordances`, `--eval-nlu`, and `--crawl-ui` across all 3 repos.
