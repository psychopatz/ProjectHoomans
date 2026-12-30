# Roadmap: ConvoEngine Consolidation, Input-Catalog Collapse & Core SurfaceLexicon (`S1`–`S4`)

## Parent Objective
Converge `psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading` onto one lean, non-redundant 4-stage conversational pipeline by:
1. Fixing all 7 verified `C1`–`C3` audit blockers and wiring a **single data-driven Core `(intent, subject) -> poolID` default router + `C2` coherency** into live `ProjectHoomans` (`S1`),
2. Collapsing repetitive manual Lua concept/phrase files in `ProjectHoomans/.../SemanticCatalog/` (`91` files) into compiled self-registering JSON lexicons & intent datasets while keeping `LexiconRegistry` strictly for word/entity tagging and `IntentClassifier` for sentence intents (`S2`),
3. Promoting `PNC/ConvoEngine/Lexicon.lua` into Core `SurfaceLexicon.lua` (`{lex.*}` tone-locked expansion) and migrating repetitive output `Dialogue` pools (~70% target, keeping signature dramatic/humor/story beats hand-authored) onto compiled `surface/*.json` packs (`S3`), and
4. Adding combinatorial `{lex.*}` grammar auditing, RAM/perf checks, and full cross-repo closure (`S4`).

## Non-Goals
- No breaking `IR` (`v1`), `Dialogue` (`v1`), `TopicRegistry` (`v1`), or ModData save schema bumps (`0` extra persisted bytes).
- Do NOT convert signature dramatic beats (jokes, grief stories, romance confessions, multi-beat `DialogueStories`) into Mad-Libs templates.
- Do NOT delete working stateful gameplay flows (`Gifts`, `Outcomes`, `Recruitment`, `Requests`, `PNC_ConversationOpeners.lua`) or role QoL shortcuts.
- No `.convo` files, no `OnTick` polling, no remote Git push, no Workshop upload, no native PZ launch.

---

## Phase `S1` — Stabilize All 7 Post-`C3` Blockers & Wire Data-Driven Core Fallback (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading` Verify)

### `S1-Core` (`psychopatzCore`)
1. **Fix `SocialIntents_EN` Exact-Match & 9 Failing Eval Cases (`202/211 -> 211/211 = 100%`):**
   - Stop `HumanLexiconAnnotator.lua` from duplicating a broken `.exact` lookup on `SocialIntents_EN.lua` (which is a raw dataset for `IntentClassifier`, not a pre-indexed `.exact` map); ensure `SocialIntents_EN.lua` registers cleanly with `IntentClassifier` on boot AND in `LoadBuiltins.lua` / `sandbox_worker.lua`.
   - Fix all 9 failing cases in `adversarial_human_chat.json` (`"you're gonna make it"` hijacked by `WAIT_AT`, `"never mind"`, `"forget it"`, `"change the subject"`, `"who's in charge"`, `"i'm freaking out"`, `"i'm burnt out"`, `"feeling hopeful"`, `"feeling paranoid"`) cleanly in the real parser/classifier/lexicon pipeline with **0 OOD false positives** (`0/14`).
2. **Fix Core Regression & Modularity Cap:**
   - Fix `convo_working_memory_and_perf_test.lua:78` (`WM.RecoverPartial("how is Elena doing", ctx)` must keep `branch == "SOCIAL_INQUIRY_HINT"`, using `CLARIFY_DISAMBIGUATE` only for genuinely ambiguous partial-entity prompts like `"what about Elena?"` / `"what about Dennis?"`).
   - Split `TopicRegistry_Shortcuts.lua` (`531` LOC) into `TopicRegistry_Shortcuts.lua` (provider registry + filtering, `<= 350` LOC) and `TopicRegistry_Shortcuts_Project.lua` (hub auto-hide, `semanticKey` dedup, sorting, surface cap, `<= 350` LOC) with zero public API break.
3. **Add Core Data-Driven Default Social Router (`PsychopatzCore/ConvoEngine/SocialDefaultRouter.lua`, `<= 200` LOC):**
   - One declarative table mapping `(intent, subject/topic)` -> `{ poolID, branch }` covering all Core everyday/human-lexicon intents (`COMFORT/EMPATHY` -> `core.social.empathy`, `JOKE/HUMOR` -> `core.social.humor`, `QUESTION/PLANNING` -> `core.social.planning`, `QUESTION/WORLD_EVENT` -> `core.social.world_event`, `QUESTION/BACKSTORY` -> `core.social.backstory`, `REPAIR`/`DISCOURSE_REPAIR` -> `core.social.repair`, `QUESTION/ROLE_INQUIRY` -> `core.social.role_inquiry`, `INFORM/EMOTION_STATE` -> `core.social.emotion_state`, `CLARIFY_DISAMBIGUATE` -> `social.clarify.disambiguate`, `OOD` -> `social.clarify.ood`) with pure-data pools registered in `social_everyday.lua` / `social_clarify.lua`.

### `S1-Hoomans` (`ProjectHoomans`) & `DynamicTrading` Verify
1. **Fix CRITICAL `Beats_Pump.lua` Array-vs-Hash Bug (Restores All 40 World/Combat Beats!):**
   - In `PNC_SemanticDialogueBeats_Pump.lua`: match array `h.eventTypes` (iterating `1..#h.eventTypes` OR normalizing `eventTypes` into a hash set in `EventBeatRegistry` / `Beats_Pump`) so `EventBeatRegistry` hooks actually match incoming events instead of silencing all 40 hooks! Add a non-mocked unit test proving `Beats.Emit("environment.house_alarm", ...)` dispatches through Core `EventBeatRegistry`.
2. **Wire Core `C2` Coherency, `ConvoLifecycle` & `SocialDefaultRouter` Into Live `ProjectHoomans`:**
   - Wire `WorkingMemory` QUD (`PushQUD` / `ResolveQUD` / `DecayQUD`) into `Input_Lifecycle_Submission_Single_Interpretation.lua` & `Single_Commit.lua`, and stamp `WorkingMemory` when QoL shortcuts are clicked.
   - Wire `MicroPlanner.Compose` (passing `ir.socialLead` + `feelingFamily`) and `MicroPlanner.GuardConsistency` into PH response realization (`Input_Presentation` / `LocalResponse_Resolve.lua`) so `"sorry about earlier, follow me"` composes apology lead-in + command reply cleanly.
   - Wire `SocialDefaultRouter.Resolve(ir, context)` as the single clean fallback at the end of `LocalResponse_Resolve.lua` / `LocalResponse_Questions.lua` (and `social.clarify.disambiguate` / `social.clarify.ood` for ambiguous/OOD turns) so `"who leads this place?"`, `"what about Dennis?"`, `"never mind"`, and `"purple elephant saxophone"` all return grounded human responses instead of `"Let me think about that."` / `"Say again - keep it plain."`.
   - Wire `ConvoLifecycle.ResolveOpening` / `ResolveFarewell` cleanly into PH conversation open/close paths (guaranteeing `RepeatHistory.RecordVisit` on close).
3. **Fix Hygiene & Broken Test:**
   - Require `PNC/ConvoEngine/Topics/PH_ShortcutProviders` in `RootChoices.lua` (and PH shared convo init) so headless tests and `convo_sandbox` load `ph.faction_toll` / `ph.beat_offers` cleanly.
   - Update `ProjectHoomans/tests/domains/networking_sp_mp/networking_sp_mp_bravo_test.lua:2620` server file count (`1098 -> 1096`, or exact post-`S1` count) so `mp_server_file_guard` passes.
   - Audit & remove any remaining dead `PNC_ConversationComposer_Blocks.lua` dead functions (or delete the file if `0` live callers remain after verifying `Outcomes` / `Lifecycle_Refresh`).
4. **Acceptance Gate `S1`:**
   - `convo_sandbox.py --eval-nlu --repo all`: **`211/211` (`100.0%`), `0/14` OOD FP**.
   - Live `convo_sandbox.py --say` proves grounded replies for `"who leads this place?"`, `"where's the doc?"`, `"nice jacket"`, `"tell me a joke"`, `"sorry about earlier, follow me"`, `"what about Dennis?"`, `"never mind"`, `"purple elephant saxophone"`.
   - `psychopatzCore` (`social_conversation` + `convo_engine_semantics` + `--tier 0`), `ProjectHoomans` (`profanity_lexicon_routing`, `multi_actor_floor_and_patience`, `beat_bridge_and_bearing`, `animation_choreography`, `mp_server_file_guard`, `--tier 0`), and `DynamicTrading` (`dt_standalone` + `dt_expanded`) 100% PASS; `pz_verify.py --kahlua --severity WARNING` = `0`.
   - Local commits (`psychopatzCore` -> `ProjectHoomans`).

---

## Phase `S2` — Collapse Handwritten `SemanticCatalog` (`91` Files) -> Compiled Input Lexicons & Datasets (`psychopatzCore` -> `ProjectHoomans`)

1. **Audit & Partition `SemanticCatalog/` (`91` files):**
   - Separate **pure synonym/vocabulary lists** (`Concepts_BasicFood`, `Concepts_Consumables`, `Concepts_Equipment`, `Concepts_Items`, `Concepts_Needs`, `Concepts_Resources`, `Concepts_SpecializedSupplies`, `Concepts_Utilities`, `Concepts_Actions`, `Concepts_Dialogue`, `Concepts_SpeechActs`, `Concepts_Context`) and **phrase-only conversation/command patterns** from **structural slot-capture patterns** (multi-slot grammar like `"put X in Y"`, `"camp in the kitchen"`).
2. **Migrate Vocabulary & Phrase Lists Into Compiled JSON Packs (`compile_lexicon.py` + `compile_intent_dataset.py`):**
   - Emit compact, auto-sharded (`<= 600` entries) self-registering JSON lexicons under `tools/nlp_datasets/lexicons/` (keeping `LexiconRegistry` strictly for word/entity tagging and `IntentClassifier` for sentence intents — zero parallel recognizers).
   - Wire `ConceptMatcher` / `SemanticRegistry` to hydrate concept aliases directly from registered `LexiconRegistry` packs where appropriate so zero synonym lists are duplicated between Lua and JSON.
3. **Delete Superseded `SemanticCatalog` Lua Files Safely:**
   - Remove every migrated `SemanticCatalog/*.lua` file in the same phase once all tests and evals prove parity (updating `mp_server_file_guard` if any server count changes and keeping zero broken `require`s).
   - Target: cut `SemanticCatalog/` file count by **`>= 50%`** (`91 -> <= 45` minimal structural slot-capture files) with **zero** regression in `--eval-nlu --repo all` (`100%`, `0` OOD FP) or `semantics_convo_engine`.
4. **Acceptance Gate `S2`:**
   - `compile_lexicon.py --all --check`, `--audit-lexicon all`, `--eval-nlu --repo all` (`100%`, `0` OOD FP), full Core/PH/DT Lua & Tier-0 suites, `pz_verify.py --kahlua --severity WARNING` = `0`, update `PROGRESS.md`, commit locally (`psychopatzCore` -> `ProjectHoomans`).

---

## Phase `S3` — Promote Core `SurfaceLexicon` & Migrate Repetitive Output `Dialogue` Pools (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`)

1. **Core `SurfaceLexicon.lua` (`psychopatzCore/.../ConvoEngine/SurfaceLexicon.lua`, `<= 300` LOC):**
   - Promote `PNC/ConvoEngine/Lexicon.lua` into `PsychopatzCore.ConvoEngine.SurfaceLexicon` (turn `PNC/ConvoEngine/Lexicon.lua` into a thin delegator over Core with zero duplicated logic).
   - Wire `{lex.<key>}` expansion directly into `Dialogue_Select.lua` / `TextBinding.lua`:
     - **Tone-locked expansion:** every `{lex.*}` in a single line uses the same `voiceRegister` + `feelingFamily` + `role` context.
     - **O(1) bounded anti-repeat LRU** per actor/key (`MAX_HISTORY = 256`, `MAX_DEPTH = 2`).
     - **Article polish:** normalize `"a <vowel>"` -> `"an <vowel>"` cleanly during token binding so combinatorial slots never emit broken English.
2. **Extend `compile_lexicon.py` for Output Surface Packs (`tools/nlp_datasets/lexicons/surface/*.json`):**
   - Compile `surface/*.json` into self-registering `common/media/lua/shared/PsychopatzCore/Definitions/SurfaceLexicons/*.lua` (+ `LoadBuiltins.lua`).
   - Enforce pure ASCII (`-`), 1993 Knox Country voice, valid tone/register `when` keys, and `<= 600` entry Kahlua2 sharding.
   - Add `convo_sandbox.py --preview-surface <poolID>` to render 10–20 deterministic expanded samples across tones/moods.
3. **Migrate Repetitive Output `Dialogue` Pools (Batch-Verified, Zero Mad-Libs):**
   - Convert high-repetition pools across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading` into compact templates using `<= 3` `{lex.*}` slots per sentence:
     - **Core:** routine `opening`, `farewell`, `social_patience`, `social_beats`, `social_clarify`, routine `social_acts` acks.
     - **ProjectHoomans:** `Commands/orders.lua`, `Combat/callouts_and_horde.lua`, `World/weather_and_rooms.lua`, `Needs/survival_needs.lua`, routine `Questions/qa.lua` stubs.
     - **DynamicTrading:** `trader_trade_ops.lua`, `trader_trade_exchange.lua`, `trader_haggle.lua`, `trader_operations.lua`, `trader_farewell.lua`.
   - **Keep Hand-Authored:** Jokes (`social_everyday`), grief callbacks, romance confessions (`social_acts_love`), bandit holdups, and multi-beat `DialogueStories`.
4. **Acceptance Gate `S3`:**
   - Measurable LOC reduction across migrated `Dialogue/*/*.lua` packs while maintaining or increasing distinct realized variation counts.
   - `compile_lexicon.py --all --check`, `--audit-all --repo all --strict` (`0` findings), `--audit-ui --audit-affordances --strict` (`0` findings), Core/PH/DT dual-profile suites PASS, `pz_verify.py --kahlua --severity WARNING` = `0`, update `PROGRESS.md`, commit locally (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).

---

## Phase `S4` — Combinatorial Grammar Audit, RAM/Perf Benchmark & Final Cross-Repo Closure (All 3 Repos)

1. **Combinatorial `{lex.*}` Grammar & Quality Audit (`DialogueQualityAudit.lua` + `convo_sandbox`):**
   - Extend `DialogueQualityAudit` to expand `{lex.*}` slots across representative `{ voiceRegister, feelingFamily, role }` contexts and flag:
     - `> 3` `{lex.*}` tokens in any single template line (anti-Mad-Libs guardrail),
     - unexpanded `{lex.*}` or unresolved token references,
     - double spaces, broken punctuation, or broken `"a <vowel>"` articles.
2. **RAM & Turn-Latency Verification (`lua5.1`):**
   - Measure total `LexiconRegistry` + `SurfaceLexicon` boot RAM under `lua5.1` and average turn latency (`< 2 ms/turn`, zero `OnTick` polling, `0` extra ModData bytes).
3. **Final All-3-Repo Verification Gates & Closure:**
   - `python3 psychopatzCore/tools/compile_lexicon.py --all --check`
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-lexicon all`
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-shortcuts`
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-all --repo all --strict` (**`0` findings**)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-ui --audit-affordances --strict` (**`0` findings**)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --eval-nlu --repo all` (**`211+` cases, `100%` pass, `0` OOD FP**)
   - Full Lua & Tier-0 gates across `psychopatzCore`, `ProjectHoomans` (`semantics_convo_engine` targeted + `animation_choreography` + `mp_server_file_guard` + `--tier 0`), and `DynamicTrading` (`dt_standalone` + `dt_expanded`).
   - `pz_verify.py --kahlua --severity WARNING` (`0` errors, `0` warnings) + `git diff --check` clean across all 3 repos.
   - Update `PROGRESS.md` to **`READY FOR USER LIVE TEST`**, commit locally in strict dependency order (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`), and report exact commit SHAs, file-count & LOC reductions (`SemanticCatalog` + `Dialogue`), RAM delta, and a concise SP/MP playtest checklist.

---

## Phase `S5` — Post-`S4` Audit Closure: Fix `{lex.*}` Rendering Bug, Complete Live PH Coherency Wiring & Finish Real `S2`/`S3` Lexicon Migrations (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`)

Close all 5 verified post-`S4` audit findings across `psychopatzCore` (`49d7298a`) -> `ProjectHoomans` (`399804623`) -> `DynamicTrading` (`1c21e816`):

1. **CRITICAL — Fix `{lex.*}` Stripping Bug in `Dialogue_Select.lua` & Real `Dialogue.Select` Audit (`psychopatzCore`):**
   - In `Dialogue_Select.lua:37-43` (`lineTokensPresent`) and `Dialogue_Select.lua:134-146` (`selectFromPool`):
     - Treat `{lex.*}` tokens as **SurfaceLexicon-resolved** (do NOT reject a line in `lineTokensPresent` just because `tokens["lex.ack.follow"]` is nil!).
     - Expand `{lex.*}` via `SurfaceLexicon.Expand(text, ctx, tokens, { salt = salt })` **BEFORE** `Dialogue.RenderTokens(...)` (or exempt `{lex.*}` from `RenderTokens` stripping) AND ensure `SurfaceLexicons/LoadBuiltins.lua` is loaded on demand if `SurfaceLexicon` has 0 registered packs.
     - Prove directly under `lua5.1` that `Dialogue.Select("semantic.command.ack", { combatReactionRole = "ack_follow", socialStyle = "warm" | "hostile" | "neutral" })` NEVER returns `"."` or `". Lead the way."`!
   - Wire `DialogueQualityAudit.AuditSurfaceTemplates()` directly into **`convo_sandbox.py --audit-all --strict`** (`sandbox_worker.lua` `auditAllPools`) AND test real `Dialogue.Select(poolID, ctx)` output (not only raw `SurfaceLexicon.Expand`) so any empty/stripped `{lex.*}` line immediately fails `--audit-all --strict`.
   - Fix `--preview-surface dt.trader.farewell` (`trader_farewell.lua` defines `actor.farewell.npc`, not `dt.trader.farewell` — verify `--preview-surface actor.farewell.npc` + `semantic.command.ack` + `social.clarify.ood` all produce rich varied lines).

2. **Wire Remaining Half-Wired Live `ProjectHoomans` Paths (`S1`/`C2` Closure):**
   - **QUD Active Consumption & Push (`Input_Lifecycle_Submission_Single_Interpretation.lua` & `Single_Commit.lua`):** Consume `qudResolution` (lines `103-111` — currently a dead local!) so resolved QUD fragments (`"just a scratch"`, `"yeah, let's go"`, `"nah, too risky"`, bare name `"Patz"`) actually override/guide `preview.ir`, AND call `WM.PushQUD(wm, ...)` when an NPC emits an identity prompt, health check, or tactical proposal.
   - **Reachable `CLARIFY_DISAMBIGUATE` & `OOD_DEFLECT` (`Policy_IntentBranch.lua` / `LocalResponse_Resolve.lua`):** Route ambiguous partial-entity prompts (`"what about Dennis?"`, `"what about Elena?"`) to `CLARIFY_DISAMBIGUATE` (`social.clarify.disambiguate`) and pure gibberish OOD (`"purple elephant saxophone"`) to `OOD_DEFLECT` (`social.clarify.ood`) while preserving `convo_sandbox.py --audit-affordances --strict` (`10/10` pass) and `211/211` NLU eval (`0/14` OOD FP).
   - **Wire `ConvoLifecycle.ResolveOpening` / `ResolveFarewell`:** Connect Core `ConvoLifecycle` into PH conversation opening & close paths (`PNC_ConversationFarewell.lua` / `ConversationSwitchAndFarewell.lua`), guaranteeing `RepeatHistory.RecordVisit` and `WM.ClearQUD` on close.

3. **Complete Real `S2` Input Vocabulary -> Compiled JSON Lexicons & Fix 5 `> 350 LOC` `SemanticCatalog` Files (`psychopatzCore` -> `ProjectHoomans`):**
   - Extract the remaining handwritten vocabulary/synonym tables out of `PNC_SemanticCatalog_Concepts.lua` (`381` LOC) and `PNC_SemanticCatalog_Concepts_Items.lua` (`314` LOC) into clean self-registering compiled JSON input lexicons under `psychopatzCore/tools/nlp_datasets/lexicons/` (`items_and_gear_en.json`, `consumables_and_food_en.json`, `needs_and_actions_en.json`, `places_and_rooms_en.json`), compiled via `compile_lexicon.py --all --check` and hydrated directly into `SemanticRegistry` concept aliases (zero duplicated Lua synonym lists!).
   - Split all 5 `SemanticCatalog` files that crossed `350 LOC` in `S2` back down to `<= 350 LOC` cohesive modules (`ConversationPatterns_Social.lua` 546, `ContextReference.lua` 453, `Environment.lua` 424, `CommandPatterns_Basic.lua` 382, `Concepts.lua` 381).

4. **Complete Real `S3` High-Repetition Output `Dialogue` Pool Migration (All 3 Repos, Anti-Mad-Libs Guarded):**
   - Expand `psychopatzCore/tools/nlp_datasets/lexicons/surface/surface_en.json` (plus domain packs if cleaner, e.g. `surface_combat_en.json`, `surface_trade_en.json`) with tone-locked fragments for combat callouts, weather/rooms, survival needs, refusals, greetings/openings, farewells, and trader haggle/ops.
   - Migrate repetitive variants across the planned `S3` pools while keeping `<= 3` `{lex.*}` slots/line and keeping signature jokes, grief callbacks, romance confessions, bandit holdups, and multi-beat `DialogueStories` hand-authored:
     - **Core:** `opening.lua`, `farewell.lua`, `social_patience.lua`, `social_beats.lua`, `social_clarify.lua`, routine `social_acts.lua` acks.
     - **ProjectHoomans:** `Commands/orders.lua`, `Combat/callouts_and_horde.lua`, `World/weather_and_rooms.lua`, `Needs/survival_needs.lua`.
     - **DynamicTrading:** `trader_trade_ops.lua`, `trader_trade_exchange.lua`, `trader_haggle.lua`, `trader_operations.lua`, `trader_farewell.lua`.

5. **Repo Hygiene, Non-Mocked E2E Tests & Full 3-Repo Closure Gate (`S5`):**
   - Stage and commit the pending `ProjectHoomans/docs/Jobs/HumanLikeConvoAndCleanup/PROGRESS.md` update cleanly.
   - Add non-mocked Lua tests proving: (a) `Dialogue.Select` expands `{lex.*}` cleanly across all styles/tones (never `"."`), (b) `DialogueQualityAudit.AuditSurfaceTemplates()` catches unexpanded `{lex.*}` and passes with `0` issues across all real pools, (c) live PH QUD push/resolve, `CLARIFY_DISAMBIGUATE`, `OOD_DEFLECT`, and `ConvoLifecycle` open/close + `RecordVisit`.
   - Every gate must be 100% green: `compile_lexicon.py --all --check`, `--audit-lexicon all`, `--audit-shortcuts`, `--audit-all --repo all --strict` (including `AuditSurfaceTemplates` = `0` findings), `--audit-ui --audit-affordances --strict` (`0` findings), `--eval-nlu --repo all` (`211+` cases, `100.0%`, `0/14` OOD FP), `--preview-surface semantic.command.ack` & `actor.farewell.npc`, Core `social_conversation` + `convo_engine_semantics` + `--tier 0`, PH targeted + `animation_choreography` + `mp_server_file_guard` + `--tier 0`, DT `dt_standalone` + `dt_expanded`, `pz_verify.py --kahlua --severity WARNING` = `0`, zero `> 350 LOC` files in touched modules, and clean worktrees on `main` across all 3 repos.
