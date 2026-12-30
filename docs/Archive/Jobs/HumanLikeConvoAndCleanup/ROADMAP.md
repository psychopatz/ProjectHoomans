# Roadmap: Human-Like Conversational Coherency, Self-Registering Shortcuts & Surgical Legacy Cleanup (`C1`–`C3`)

## Parent Objective
Upgrade the unified conversational engine across `psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading` into a natural, human-like, zero-split system by:
1. Unifying all QoL shortcuts, nested hubs (`whats_up`, `about_you`, future mod hubs), openings, introductions, and goodbyes onto self-registering Core `TopicRegistry` + `ConvoLifecycle` while surgically deleting proven 0-block dead legacy code (`C1`),
2. Adding classic conversational coherency engines (2-slot QUD expectation stack, 2-clause social+action splitting, slot-aware human clarification, 2-part tone-locked micro-planner + contradiction guard) (`C2`), and
3. Expanding human-breadth knowledge with 4 new self-registering word lexicons, a Core everyday social intent dataset, and a 200+ minimal-pair & multi-turn adversarial edge-case eval suite (`C3`).

## Non-Goals
- Do NOT delete working stateful gameplay flows (`PNC_ConversationComposer_{Gifts,Outcomes,Recruitment,Requests,Runtime}.lua`, `PNC_ConversationOpeners.lua`) or role QoL shortcuts (`RootChoices*`, `StaticProvider*` data).
- Do NOT build a Mission NPC gameplay system in this job — only provide and unit-test the self-registering `TopicRegistry.RegisterShortcutProvider` + `tags`/`archetypes`/`opensHub` contract so future Mission NPC mods drop in with zero Core/PH edits.
- No breaking `IR` (`v1`), `Dialogue` (`v1`), `TopicRegistry` (`v1`), or ModData save schema bumps (`0` extra persisted bytes).
- No `.convo` files, no `OnTick` polling, no remote Git push, no Workshop upload, no native PZ launch.

---

## Phase `C1` — Self-Registering Shortcut & Nested Hub Registry, Lifecycle Unification & Dead-Code Purge (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading` Verify)

### `C1-Core` (`psychopatzCore`)
1. **Extend `TopicRegistry` (`TopicRegistry.lua`, `_Register.lua`, `_Dispatch.lua`, new `TopicRegistry_Shortcuts.lua` `<= 350 LOC`):**
   - Support additive schema fields: `archetypes`, `factionTypes`, `tags`, `surfaces`, `semanticKey`, `salience`, `opensHub`, `parentHub`, `autoHideWhenEmpty`, `autoExitWhenEmpty`, `choice.commitThroughPipeline`.
   - Add `TopicRegistry.RegisterShortcutProvider(id, spec)` / `UnregisterShortcutProvider(id)` (`PC_Registry`-backed, `priority_desc`, O(1) `matches(ctx)` gate, `PC_Util.safeBoundary`).
   - Add `TopicRegistry.ProjectShortcuts(ctx, opts)` (cross-owner static + dynamic collection, single `ActorKnowledge` + `RepeatHistory` + `when` filter, `autoHideWhenEmpty` hub check, `semanticKey` dedup, deterministic `PC_Util.sort` pinning `isFarewell == true` last, surface flattening/capping for `root` / `inline` / `radio`).
   - Ensure clicked shortcuts commit cleanly through `WorkingMemory`, `ConversationFloor`, `ConvoAtmosphere`, and `RepeatHistory` identically to typed text.
2. **Add `ConvoLifecycle.lua` (`psychopatzCore/.../ConvoEngine/ConvoLifecycle.lua`, `<= 250 LOC`):**
   - `ResolveOpening(actor, ctx)`: unseen `ConvoHooks` -> `RepeatHistory` time-gap greeting (`< 2h` crisp resume vs. `>= 72h` reunion) -> channel/feeling/bond/`worldEra` standard opening.
   - `ResolveFarewell(actor, ctx)`: unified close farewell honoring `channel.medium`, `closeReason`, double-farewell suppression, always calling `RepeatHistory.RecordVisit` and clearing `activeQUD`.
   - Register built-in Core dynamic shortcut providers: `core.convo_hooks`, `core.social_inquiry`, `core.trade_registry`.
3. **`convo_sandbox` Shortcut Audit Hook (`convo_sandbox.py`, `sandbox_worker.lua`):**
   - Add `--audit-shortcuts` validating zero duplicate `semanticKey` collisions, valid 5-variant palette, valid `surfaces`, and zero 3rd-person meta labels across all registered shortcuts.

### `C1-Hoomans` (`ProjectHoomans`) & `DynamicTrading` Verify
1. **Collapse 4-Way Shortcut Split Onto `TopicRegistry.ProjectShortcuts`:**
   - Wire `PNC_ConversationComposer_Menu_Root_Choices.lua`, `Suggestions_Build_Sources.lua`, and `PNC_InlineChat.lua` (replacing `isPrebuiltRootRow` blacklist) onto `TopicRegistry.ProjectShortcuts(ctx, { surface = ... })`.
   - Register `ph.beat_offers`, `ph.faction_toll`, and `ph.generated_affordances` as dynamic shortcut providers.
   - Migrate `whats_up` and `about_you` nested hub definitions onto `opensHub`/`parentHub`/`autoHideWhenEmpty`/`autoExitWhenEmpty` + `choiceRepeat = { scope = "pair", oncePerDay = true }` (deleting `HubPresentationState.lua`).
   - Wire `ConvoLifecycle.ResolveOpening` / `ResolveFarewell` into PH opening & farewell close paths (retiring duplicated farewell/visit logic cleanly).
2. **Surgical Dead-Code Purge (Proven 0-Block Dead Legacy Only):**
   - Delete `01_PNC_ConversationDefinitionHelpers.lua`, `10_PNC_ConversationCategories.lua`, dead `categoryChoices()` / `BuildCategoryDiagnostics()`, `PNC_ConversationComposer_Blocks.lua`, and `PNC_ConversationComposer_Blocks_Graph.lua` (preserving `Gifts`, `Outcomes`, `Recruitment`, `Requests`, `Runtime`, and `PNC_ConversationOpeners.lua`).
   - Rewire `PNC_StreetInteractionService.lua` (`GREET`/`ANTAGONIZE`/`DEFUSE`) directly onto `PNC_SemanticDialogueBeats` + pure-data `Dialogue` pools (`PNC/Dialogue/Social/street_interactions.lua`), then delete `PNC_DialogueMicroBeatDirector.lua` and `PNC_DialogueMicroBeatDirector_Stages.lua` (`846` LOC) + update any debug/pump callers cleanly.
   - Update `PNC_SemanticDialogueBeats_Pump.lua` to read hooks directly from Core `EventBeatRegistry` (removing duplicate local `hooks` iteration).
3. **Acceptance Gate `C1`:**
   - Real unit/E2E tests proving: (a) synthetic `do.mission_npc` provider + custom nested hub drops in with zero Core/PH edits, (b) `semanticKey` dedup eliminates duplicate `ask_name` across surfaces, (c) empty `whats_up`/`about_you` auto-exits & hides parent button while manual typing still works, (d) clicking a QoL button stamps `WorkingMemory` identically to typing, (e) `convo_sandbox.py --audit-shortcuts` + `--audit-all --audit-ui --audit-affordances --strict` = `0` findings, (f) `psychopatzCore`, `ProjectHoomans` (`semantics_convo_engine`, `animation_choreography`, `mp_server_file_guard`), and `DynamicTrading` (`dt_standalone` + `dt_expanded`) PASS + `pz_verify.py --kahlua --severity WARNING` = `0`.
   - Local commits in strict dependency order (`psychopatzCore` -> `ProjectHoomans`).

---

## Phase `C2` — Human-Like Conversational Coherency Engine (`psychopatzCore` -> `ProjectHoomans`)

1. **2-Slot QUD Expectation Stack (`PsychopatzConvoWorkingMemory.lua` + `PsychopatzSemanticFollowUp.lua` + `core.qud_answers` provider):**
   - Add `WM.PushQUD`, `WM.ResolveQUD`, `WM.DecayQUD`, `WM.ClearQUD` (`ttlTurns = 2`, RAM-only, `0` save bytes) covering `YES_NO`, `HEALTH_CHECK`, `PROPOSAL`, `IDENTITY_CLAIM`, and `TOPIC_OFFER`.
   - Resolve bare human fragments (*"just a scratch"*, *"yeah, let's go"*, *"nah, too risky"*, *"maybe later"*, bare name `"Patz"`) against `activeQUD` cleanly.
   - Register `core.qud_answers` shortcut provider floating 2–3 clickable 1st-person answer chips to the `urgent` band whenever `activeQUD` is active.
2. **2-Clause Social + Action Splitting (`PsychopatzSemanticParser_Pipeline.lua` + `PragmaticCoherency.lua`):**
   - Detect and split compound `[Social/Repair Lead] + [Command/Question Core]` turns (*"Sorry about earlier, follow me"*, *"Thanks, now watch the door"*, *"Fuck it, let's move"*) so one turn attaches `ir.socialLead` AND executes the primary command/question.
3. **Slot-Aware Human Clarification & In-Character OOD (`psychopatzCore` + `ProjectHoomans`):**
   - Add pure-data pools `social.clarify.disambiguate` and `social.clarify.ood` (`common/.../Dialogue/Social/social_clarify.lua`).
   - When confidence is ambiguous (`0.30..0.64`) with a recognized entity/concept or top-2 close intents, ask a human disambiguation question (*"You asking where {slot.entity_name} is, or how {target.he_she}'s holding up?"*); for gibberish/OOD, reply in-character from mood/role instead of `"Didn't catch that."`.
4. **2-Part Compositional Micro-Planner & Contradiction Guard (`psychopatzCore/.../ConvoEngine/MicroPlanner.lua`, `<= 250 LOC`):**
   - Compose `[optional tone-locked 2-5 word lead-in] + [grounded core]` on compound turns (strictly `<= 2` sentences, locked to `feelingFamily`).
   - Validate realized replies against live state + policy outcome (preventing verbal agreement on refused commands or chipper health claims while bleeding).
5. **Acceptance Gate `C2`:**
   - Real non-mocked Lua tests in `psychopatzCore` and `ProjectHoomans` proving QUD fragment resolution + clickable QUD chips + 2-turn expiry, compound `"Sorry about earlier, follow me"` applying apology + `FOLLOW` with a 2-part reply, slot-aware disambiguation for `"what about Dennis?"`, and contradiction guard.
   - Full domain tests, `DynamicTrading` dual-profile verification, `pz_verify.py --kahlua --severity WARNING` = `0`, local commits (`psychopatzCore` -> `ProjectHoomans`).

---

## Phase `C3` — 4 New Lexicons, Core Social Intents & 200+ Adversarial Edge-Case Suite (All 3 Repos)

1. **4 Self-Registering Word Lexicons (`psychopatzCore/tools/nlp_datasets/lexicons/*_en.json` -> `compile_lexicon.py --all`):**
   - `roles_and_relations_en.json` (`leader/boss/chief/mayor`, `doc/medic/nurse`, `merchant/trader/vendor`, `guard/watch/sentry`, `raider/bandit/looter`, kin — immediately handles *"who leads this place?"*, *"where's the doc?"*, *"is your sister okay?"*).
   - `emotions_and_states_en.json` (`spooked`, `freaked out`, `terrified`, `pissed`, `burnt out`, `heartbroken`, `relieved`, `homesick`).
   - `compliment_features_en.json` (`gear`, `skill`, `character`, `appearance` — grammatical compliment mirroring via `social.act.compliment` + `{slot.compliment_term}`).
   - `knox_world_en.json` (`Muldraugh`, `West Point`, `Riverside`, `Rosewood`, `Louisville`, `chopper`, `blackout`, `water shutoff`, `sirens`, `roadblock`).
   - Register compact self-registering pragmatic annotators/bridges with **zero Core parser edits** and **zero normal-chat collisions**.
2. **Core Everyday Social Intent Dataset (`psychopatzCore/tools/nlp_datasets/en/social_intents.json` -> `compile_intent_dataset.py`):**
   - ~25–30 everyday human intents shared across Core, PH, and DT (empathy/reassurance, dark humor/jokes, planning/advice, world-event awareness, pre-outbreak backstory, discourse repair `"never mind"` / `"forget it"` / `"tell me more"`).
   - Pure-data `Dialogue` pools for any newly covered social acts (`DialogueQualityAudit` clean, pure ASCII `-`, 1993 Knox Country voice).
3. **200+ Adversarial Multi-Turn Eval Suite (`psychopatzCore/tools/convo_sandbox/eval_suites/adversarial_human_chat.json`):**
   - Expands total `--eval-nlu --repo all` coverage past **200 cases** covering: negation & double-negation, compound social+action turns, QUD fragments, partial-entity disambiguation, all 6 lexicon domains, sarcasm, reported speech, 3–6 actor vocative switches, and OOD gibberish (`0` OOD false positives).
   - Verify `convo_sandbox_gui.py` **Lex** tab lists and live-probes all 6 compiled lexicon domains cleanly.
4. **Final Cross-Repo Gates & Closure (`C3`):**
   - `python3 psychopatzCore/tools/compile_lexicon.py --all --check`
   - `python3 psychopatzCore/tools/compile_intent_dataset.py --all --check` (or equivalent dataset compile check)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-lexicon all`
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-shortcuts`
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-all --repo all --strict` (**`0` findings**)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-ui --audit-affordances --strict` (**`0` findings**)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --eval-nlu --repo all` (**200+ cases, `100%` pass, `0` OOD false positives**)
   - Full Lua & Tier-0 gates across `psychopatzCore`, `ProjectHoomans` (`semantics_convo_engine`, `animation_choreography`, `mp_server_file_guard`, `--tier 0`), and `DynamicTrading` (`dt_standalone` + `dt_expanded`)
   - `pz_verify.py --kahlua --severity WARNING` (`0` errors/warnings) + `git diff --check` clean across all 3 repos.
   - Update `PROGRESS.md` to **`READY FOR USER LIVE TEST`**, commit locally in strict dependency order (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`), and report back with exact commit SHAs, dataset/lexicon counts, RAM metrics, and a live playtest checklist.
