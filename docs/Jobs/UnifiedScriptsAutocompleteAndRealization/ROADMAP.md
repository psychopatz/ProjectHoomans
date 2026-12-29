# Roadmap: Unified Spoken Scripts, Gift Pipeline, Capability-Gated Autocomplete & Compositional Realization (`E8A` - `E8B`)

Verified clean baseline on `main`: `psychopatzCore@26556360`, `ProjectHoomans@3ca0fbca4`, `DynamicTrading@bde9d1e1`.

---

## Phase `E8A` — Linguistic Verb & Quantity Spine, Unified Gift Pipeline, Capability-Gated Autocomplete, 12-Primitive Codeblocks & Legacy Cleanup (Pass 3A — All 3 Repos)

### `E8A-1` — Single Linguistic Verb & Quantity Spine (`psychopatzCore`)
1. **Shared Quantity, Unit & Singularization Parser (`PsychopatzSemanticQuantity.lua`, `<= 140 LOC`):**
   - Parse digits, number words (`one`..`twenty`, `a`, `an`, `both`), approximate counts (`a pair of`, `a couple of`, `a few`, `half a dozen`, `a dozen`, `all`/`all my`), container units (`cans of`, `boxes of`, `packs of`, `bottles of`, `rolls of`, `bags of`), and English plurals (`apples`->`apple`, `bandages`->`bandage`, `berries`->`berry`, `boxes`->`box`, `knives`->`knife`).
   - Wire into `PsychopatzGiftOffer`, `ClauseSplitter`, `Autocomplete_Suggest` (retiring inline `stripTrailingQuantityPrefix`), and `PNC_SemanticGiftSelection_Match`.
2. **Verb Lexemes & Concept-Bound `VerbFrameParser`:**
   - Author `psychopatzCore/tools/nlp_datasets/lexicons/verb_lexemes_en.json` -> compile via `compile_lexicon.py` into `VerbLexemesLexicon_EN.lua` (`LexiconRegistry` domain `verb_lexemes`, auto-registering surface forms into `PsychopatzSemanticRegistry.VerbForms`).
   - Bind `PsychopatzSemanticVerbFrameParser_Frames.lua` to canonical `PRED_*` concepts (retiring duplicated hardcoded verb arrays), fix `MOVE.spatialAction = "MOVE_TO"`, and add the preposition/determiner/pronoun + `<= 4`-char exact-match shield to `fuzzyLookupVerbFrame` (eliminating `"near"` -> `"wear"` -> `EQUIP`).
3. **Single Verb-Aware `ClauseSplitter` (Merging `DialogueTurn`):**
   - Delegate `DialogueTurn.Parse` compound splitting to `PsychopatzSemanticClauseSplitter`.
   - Implement verb-gated `" and "` splitting using registered predicate words from `LexiconRegistry` / `VerbForms` (splitting `"go near the trash bin and stay there"` and `"pick up everything in this room and put it in the crate"` while preserving `"Meghan and Rory"` and `"food and water"`).
   - Add spatial `"there"` anaphora, `"actually"` / `"wait, no"` self-correction replacement, and `"except"` / `"not the"` exclusion extraction (`excludeFilter`).

### `E8A-2` — Unified Spoken Gift Pipeline (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`)
4. **Natural Spoken Gift Parsing & Single Inventory Matcher:**
   - Add `"heres"`/`"here's"` contractions in `EnglishNLP_DataEN.lua` and flexible deictic/modifier gift framing in `PsychopatzGiftOffer` + `VerbFrameParser` (`"Heres an apple especially for you"`, `"Here are 2 apples for you"`, `"Take these two apples"`, `"Have a couple of bandages"`, `"I brought you 3 cans of beans"`, `"Give you half a dozen bullets"`, `"Sorry I yelled, here's 2 apples for you"`).
   - Distinguish listener-directed `"take this/these <item>"` (`OFFER / GIFT`) from container `"take <item> from <container>"` (`REQUEST / FETCH`).
   - Refactor `PNC_SemanticGiftSelection.Find` into a thin wrapper over Core `PsychopatzInventoryItemMatcher.Match` (retiring duplicate player-inventory scan/score code in PH).
   - Handle exact match (`have >= qty`), partial stock (`0 < have < qty`), empty pockets (`have == 0`), ambiguous tie chips preserving `requestedQty`/`isPeaceOffering`, rotten/tainted/poison backfire, radio deflection, and `SocialPromises`/`SocialApology` fulfillment.
   - Add lightweight mock `player.inv` support in `sandbox_worker.lua` / `convo_sandbox.py` (`--set player.inv=...`).

### `E8A-3` — Self-Registering Capabilities, Fact Responders & Capability-Gated Autocomplete (All 3 Repos)
5. **Single Normalized Capabilities & Fact Responders:**
   - Attach canonical lowercase `NormalizeCapabilities` / `ResolveForContext` directly onto `PsychopatzConversationChannel` + `PC_CapabilityCatalog` (computed once per session, intersected with channel medium `in_person` vs. `radio`).
   - Replace `TurnPipeline_Facts.lua`'s hardcoded `if/elseif` ladder with `TurnPipeline.RegisterFactResponder(id, spec)` (Core registers tactical/share/world-events/radio; PH self-registers ammo/weapon/needs/active-plan; DT self-registers haggle/market).
   - Mirror PH `PNC/ConvoEngine/Dialogue/Facts.lua` providers into Core `ConvoFactsRegistry`.
   - Add `Autocomplete.RegisterParticipantProvider(id, fn)` retiring direct `PNC.Network.ClientState` lookup inside Core `PsychopatzConversationMsgInput_Interaction.lua`.
6. **Capability- & Channel-Gated `Autocomplete` + Fast Keystrokes:**
   - Stamp `capabilitiesRequired` and `modes` on JSON intent packs (`spatial_and_navigation_en`, `base_and_chores_en` -> `hoomans.companion_orders` + `in_person`; `negotiation_and_settlements_en` -> `dt.trade`) and preserve metadata through `compile_intent_dataset.py --all` -> `Autocomplete_Index` (`phraseMeta`).
   - Add O(1) pre-proposal filtering in `Autocomplete_Suggest` (guaranteeing **0** PH physical/companion leaks in `DTAbstract` / non-companions / radio, plus grievance-aware repair boosting).
   - Enforce prefix-first autocorrect (`wordsByP1` prefix hits suppress spurious `~for`/`~fog`/`~hug`), read pre-indexed metadata directly on exact phrase/shortcut hits (cutting per-keystroke parser calls ~80%), and add `DT_STANDALONE` radio-trader checks to `--stress-autocomplete`.

### `E8A-4` — Unified 12-Primitive `ActionPlanService` & Dangling Legacy Cleanup (`ProjectHoomans` + Core)
7. **Unified 12-Primitive Executor (`MOVE`, `HOLD`, `TRANSFER`, `USE_ITEM`, `WORLD_OP`, `POSTURE`, `VEHICLE`, `COMBAT_STANCE`, `EMOTE`, `SOCIAL_ACT`, `TRADE_OP`, `CONTROL`):**
   - Register `BEHAVIOR_SCRIPT` cleanly on `PNC_SemanticTaskRequestService` -> `PNC_SemanticActionPlanService`, retiring the separate `record.runtime.behaviorScript` tick path (`PNC_BehaviorSystem_Tick_Ownership.lua`) and retiring `SubmitCompound`'s turn-overwriting loop when 2+ executable action clauses are chained.
   - Replace hardcoded `CONTAINER_WORDS` / `ALL_ITEM_WORDS` in `BehaviorScriptCompiler_Actions.lua` with `PNC_SemanticWorldTargetCatalog` (adding `trash_bin`, `dumpster`, `toolbox`, `generator`, `sink`, `gun_safe`) + Core `LexiconRegistry`.
   - Replace brute-force `O(R^2)` `getGridSquare`/closure scans in `PickupProvider` / `WorldInteractProvider` with existing `PNC_WorldLoot_Scanner` + `PNC_NearbyResourceLocator` (bounded via `PC_RingCache(128)` + `ConvoRuntimeReset` unmount cleanup).
   - Add global `MAX_PLAN_STEPS_PER_TICK = 4` round-robin budget in `ActionPlanService_Pump`, pre-speech validation + `DialogueFlow.ResolveUtilityOutcome` compliance gate (`COMPLY_WILLINGLY` / `COMPLY_GRUDGINGLY` / `REFUSE_NEED` / `REFUSE_DANGER`), displacement-based stall detection (`< 0.5` tiles over 3 non-combat windows), combat pause/resume, soft step-failure continuation, and `ph.active_plan_state` introspection (*"what are you doing?"* / *"why'd you stop?"*).
   - Keep `PNC_BehaviorScriptRunner.lua`, `PNC_SemanticActionPlanPickupProvider.lua`, and `PNC_SemanticActionPlanService_Pump.lua` cleanly sliced `<= 350 LOC`.
8. **Retire Dangling Legacy Remnants (`L1` - `L5`):**
   - Remove dead `PNC.DialogueMicroBeatDirector` refs in `PNC_Tasking_Queries.lua` and `PNC_UnifiedAIDebugService.lua`.
   - Delegate `PNC/ConvoEngine/SpeechStyleContext.lua` to Core `ActorPersonality_Voice` + `PAD`.
   - Delete dead `hasTrait` & memoize `ActorPersonality` require in `PNC_SemanticBeats_StrangerEncounters_Scoring.lua`.
   - Migrate `ActionContract.InstanceOrder` onto `PC_RingCache.NewMap`.
9. **Acceptance Gate `E8A` (Mandatory Pause Before `E8B`):**
   - Add **`convo_sandbox.py --eval-scripts`** (`eval_suites/scripts_and_gifts.json`) proving:
     1. `"go near the trash bin and stay there"` -> `MOVE(trash_bin) -> HOLD(wait, anchor=trash_bin)` (0 `EQUIP` misparse).
     2. `"loot all the items on the fridge then go home"` -> `MOVE(fridge) -> TRANSFER(take, source=fridge, filter=all) -> MOVE(home)`.
     3. `"pick up everything in this room and put it in the crate"` -> `TRANSFER(take, scope=room) -> MOVE(crate) -> TRANSFER(store, dest=crate)`.
     4. `"go to the fridge, grab the food, then wait by the door"` -> `MOVE(fridge) -> TRANSFER(take, food) -> MOVE(door) -> HOLD(wait, anchor=door)` (0 mid-plan deadlock).
     5. `"grab everything in the fridge except rotten food"` + `"wait, no, guard the back door"` (exclusion + self-correction).
     6. Spoken gifts with mock `player.inv`: `"Heres an apple especially for you"`, `"Here are 2 apples for you"` (exact `2`), partial (`1` of `2`), empty pockets (`0`), rotten backfire, radio deflection, `"Sorry I yelled, here's 2 apples for you"` compound peace-offering.
     7. `DT_STANDALONE` autocomplete proof: **0** PH physical/companion command suggestions across `head up`, `check `, `watch the`, `crouch`, `stay by`, `pile `, `wait `; prefix-first autocorrect (`sor`->`sorry`, `hag`->`haggle`, `0` `~for`/`~hug` spam).
     8. Compliance gate (`PAD`/threat/injured refusal vs. willing/grudging) & `ph.active_plan_state` introspection.
   - All 3 compilers (`compile_lexicon --all --check`, `compile_affect_lexicon --check`, `compile_intent_dataset --all --check`) PASS; `convo_sandbox.py --ci-full` (**`16/16` gates incl. `eval_scripts`**) PASS (`--eval-nlu` `100%`, `--eval-emotion` `9/9`, `--stress-ood < 1.5%`, `--stress-shortcuts` `100%`, `--stress-autocomplete` `100%` incl. `DT_STANDALONE`, `bootRAM <= 1.60 MB`, `p95 < 1.5 ms`, `1,000`-NPC sparse RAM `<= 25 KB`); all 3-repo Lua + Tier-0 suites (`dt_standalone` + `dt_expanded`) PASS; `pz_verify.py --kahlua --severity WARNING` = `0`; `0` touched runtime Lua files `> 350 LOC`; `git diff --check` clean; update `PROGRESS.md` (`E8A COMPLETE - READY FOR USER SANDBOX AUDIT BEFORE E8B`) and commit locally (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).

---

## Phase `E8B` — Compositional Lexeme Reply Engine, Non-Robotic `DTAbstract` Output, Causal Survival Graph & 3-Axis VAD Affect (Pass 3B — Final Closure)

1. **Compositional Lexeme Reply Engine (`MicroPlanner` + `ClausePlan` + `SurfaceLexicon`):**
   - Add concept->register surface lexeme tables in `surface_en.json` (`threat`, `supply`, `medical`, `opener.*`, `closer.*`) with `sg`/`pl` agreement via `TextFilters.Apply`, 3-slot micro-clause assembly capped by speaker `verbosity` + `PC_RingCache` anti-repeat, active-listening `{slot.echo_target}`, and delegate PH `UtterancePlan` / `SpeechRealization` cleanly to Core.
   - Replace hardcoded script readbacks in `PNC_BehaviorScriptRunner_Speech.lua` and hardcoded trader fallback `"Tell me what you need from the road."` in `DTCommon_TraderConvoPolicy.lua` with full `EpistemicReference` + `MicroPlanner` + `SurfaceLexicon` + in-character `social.action.out_of_scope` deflections.
2. **Build 42 Lexicon Expansion, 3-Axis `(V, A, D)` Affect & 6-Field Causal Survival Graph:**
   - Thicken the 7 thin EN lexicons (`knox_world`, `medical_and_wounds`, `tactics_and_vehicles`, `roles_and_relations`, `emotions_and_states`, `trade_and_economy`, `survival_slang`) with Build 42.23 towns, skills, wounds, and rooms.
   - Upgrade `compile_affect_lexicon.py` + `AffectLexicon_EN` + `AffectiveFallbackScorer` / `ScoreBroadcast` to 3-axis `(V, A, D)` norms directly feeding `PAD`.
   - Upgrade `survival_affordances_en.json` to the 6-field causal graph `{ phrase, condition, risk, remedyItem, remedyAction, searchRooms, skill }` wired into conversational advice, pre-speech codeblock precondition feedback, and world-state coherence (`powerOn`, `waterOn`, `day`, `weather`).
3. **Final Closure Gate (`E8B`):**
   - Expand `--stress-surface` with compositional 3-clause grammar & tone-lock verification (`0` unexpanded tokens, `0` `"a <vowel>"`, `0` double punctuation, `0` register/profanity leaks).
   - Expand `--eval-nlu` / `--eval-roleplay` with MultiWOZ/SGD-style multi-turn slot-carryover & constraint-refinement probes (`450+` NLU cases, `100.0%`, `0` OOD FP).
   - Re-verify all 3 compilers (`--check`), `convo_sandbox.py --ci-full` (`16/16` PASS, `bootRAM <= 1.60 MB`, `p95 < 2.0 ms`, `1,000`-NPC sparse RAM `<= 25 KB`, `--stress-ood < 1.5%`), full 3-repo Lua + Tier-0 suites (`dt_standalone` + `dt_expanded`), `pz_verify.py --kahlua --severity WARNING` (`0`), `0` touched runtime Lua files `> 350 LOC`, `git diff --check` clean; mark `PROGRESS.md` `READY FOR USER LIVE TEST` and commit locally (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).
