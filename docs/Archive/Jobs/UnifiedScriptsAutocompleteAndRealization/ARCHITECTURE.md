# Architecture: Unified Spoken Scripts, Gift Pipeline, Capability-Gated Autocomplete & Compositional Realization (`E8A` - `E8B`)

## 1. Objective & Anti-Split Contract
Unify spoken multi-step commands ("codeblocks"), spoken gift offers with quantity & inventory validation, capability-gated predictive autocomplete/autocorrect, and compositional lexeme-driven NPC realization across **`psychopatzCore`**, **`ProjectHoomans`**, and **`DynamicTrading` (`DTAbstract` + `DTLive`)** with **ZERO new split systems**, **ZERO new ModStorage schemas**, strict **EN-only** scope, pure ASCII (`-`), and 1993 Knox Country voice.

### Hard Invariants
- **Single Linguistic Spine (Zero Execution Verbs in Primitives):** English verbs live in compiled data (`verb_lexemes_en.json` -> `LexiconRegistry` + `VerbForms`), never hardcoded inside execution primitives or duplicated across 4 split tables.
- **Single Quantity & Unit Parser:** `PsychopatzSemanticQuantity.lua` (`<= 140 LOC`) serves Gifts, Codeblocks (`TRANSFER`), Trading, and Autocomplete simultaneously.
- **Single Player Inventory Matcher:** Core `PsychopatzInventoryItemMatcher` is the sole player-inventory scanner/scorer (retiring duplicate PH `PNC_SemanticGiftSelection` scan/score logic).
- **Single Multi-Clause Splitter:** Core `PsychopatzSemanticClauseSplitter` absorbs `DialogueTurn`'s blind split and drives client, server, and `convo_sandbox` uniformly.
- **Single Capability Authority:** Canonical lowercase capability normalization & context resolution attaches directly to existing `PsychopatzConversationChannel` + `PC_CapabilityCatalog` (computed once per session; zero parallel capability services).
- **Single World Loot & Resource Discovery Layer:** `ActionPlanService` primitives reuse existing `PNC_WorldLoot_Scanner` (`MAX_SCANS_PER_TICK=1`, `MAX_TILES_PER_SCAN=16`, `MAX_SCAN_TIME_MS=2`) and `PNC_NearbyResourceLocator` (bounded with `PC_RingCache(128)` + unmount reset) — zero brute-force `O(R^2)` `getGridSquare` loops and zero per-object closures.
- **Single Compositional Realization Engine:** Upgrade Core `MicroPlanner` + `ClausePlan` + `SurfaceLexicon` in place (delegating PH `UtterancePlan` / `SpeechRealization` / `SpeechStyleContext` cleanly to Core).
- **Performance & Memory Budgets:** `0` save bytes for scripts/capabilities/caches; `bootRAM <= 1.60 MB`; `1,000`-NPC sparse `PAD + Gist` RAM `<= 25 KB`; `<= 20 KB` 100-turn soak drift; `p95 < 2.0 ms/turn` (`< 1.5 ms` target); `<= 350 LOC` per touched runtime Lua file; `0` bare `table.sort()`, `0` `next()`, `0` `OnTick` polling; `DT_STANDALONE` (`PNC == nil`) + `DT_EXPANDED` parity.

---

## 2. Four-Layer Foundation (`E8A`)

### 2.1 Layer 1: Linguistic Verb Lexemes & Shared Quantity Parser (`psychopatzCore`)
- **`verb_lexemes_en.json` -> `VerbLexemesLexicon_EN.lua` (`LexiconRegistry` domain `verb_lexemes`):**
  - Maps English action verbs and synonyms (`"stash"`, `"stow"`, `"chuck in"`, `"loot"`, `"ransack"`, `"board up"`, `"barricade"`, `"head home"`, `"hand over"`, `"brought"`) to canonical semantic predicate concepts (`PRED_MOVE`, `PRED_HOLD`, `PRED_TRANSFER_TAKE`, `PRED_TRANSFER_STORE`, `PRED_TRANSFER_GIVE`, `PRED_TRANSFER_DROP`, `PRED_GIFT_OFFER`, `PRED_USE_ITEM`, `PRED_WORLD_OP`, `PRED_POSTURE`, `PRED_VEHICLE`, `PRED_COMBAT`, `PRED_EMOTE`, `PRED_CONTROL`) and auto-registers surface forms into `PsychopatzSemanticRegistry.VerbForms`.
- **`PsychopatzSemanticQuantity.lua` (`<= 140 LOC`):**
  - Parses digits (`2`, `10`), number words (`one`..`twenty`, `a`, `an`, `both`), approximate quantifiers (`a pair of` -> `2`, `a couple of` -> `2`, `a few` -> `3`, `half a dozen` -> `6`, `a dozen` -> `12`, `all` / `all my` -> `"all"`), container/packaging units (`cans of`, `boxes of`, `packs of`, `bottles of`, `rolls of`, `bags of`), and English singularization (`apples` -> `apple`, `bandages` -> `bandage`, `berries` -> `berry`, `boxes` -> `box`, `knives` -> `knife`).
  - Replaces inline quantity regexes in `PsychopatzSemanticAutocomplete_Suggest`, `PNC_SemanticGiftSelection_Match`, and `PsychopatzGiftOffer`.

### 2.2 Layer 2: Concept-Bound `VerbFrameParser` & Single Verb-Aware `ClauseSplitter` (`psychopatzCore`)
- **Concept-Bound `VerbFrameParser`:**
  - `PsychopatzSemanticVerbFrameParser_Frames.lua` binds frames to canonical `PRED_*` concepts (retiring duplicate hardcoded English verb arrays).
  - Fix `MOVE.spatialAction = "MOVE_TO"` (never injecting an infinite `WAIT` on `"go to the fridge, grab the food"`).
  - **Preposition & Stopword Fuzzy Shield:** `fuzzyLookupVerbFrame` rejects prepositions, determiners, pronouns, and conjunctions (`near`, `from`, `into`, `onto`, `with`, `over`, `then`, `that`, `this`, `there`, `here`) before edit-distance matching and requires exact match for `<= 4`-char verbs (eliminating `"near"` -> `"wear"` -> `EQUIP`).
- **Single Verb-Aware `ClauseSplitter` (Merging `DialogueTurn`):**
  - `DialogueTurn.Parse` delegates compound splitting to `PsychopatzSemanticClauseSplitter`.
  - **Verb-Gated `" and "` Splitting:** Splits bare `" and "` ONLY when the token immediately after `"and"` resolves to a registered predicate verb in `LexiconRegistry` / `VerbForms` (preserving `"Meghan and Rory"` and `"food and water"`).
  - **Cross-Clause Anaphora & Operators:** Resolves object anaphora (`"it"`, `"them"`), spatial anaphora (`"there"` -> prior container/landmark target, e.g., `"go near the trash bin and stay there"` -> `MOVE(trash_bin) -> HOLD(wait, anchor=trash_bin)`), self-correction (`"actually..."`, `"wait, no..."` replacing prior clause), and exclusions (`"except..."`, `"not the..."` -> `excludeFilter`).

### 2.3 Unified Spoken Gift Pipeline (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`)
- **Natural Spoken Gift Parsing:**
  - Add `"heres"`/`"here's"` contractions in `EnglishNLP_DataEN.lua` and flexible gift framing in Core `PsychopatzGiftOffer` + `VerbFrameParser` (`"Heres an apple especially for you"`, `"Here are 2 apples for you"`, `"Take these two apples"`, `"Have a couple of bandages"`, `"I brought you 3 cans of beans"`, `"Give you half a dozen bullets"`, `"Sorry I yelled, here's 2 apples for you"`).
  - Distinguish listener-directed `"take this/these <item>"` (`OFFER / GIFT`) from world-object `"take <item> from <container>"` (`REQUEST / FETCH`).
- **Single Cached Inventory Pre-Flight & Outcomes:**
  - `PNC_SemanticGiftSelection.Find` becomes a thin wrapper over Core `PsychopatzInventoryItemMatcher.Match(player, query, { requestedQty = qty })`.
  - Deterministic, voice-conditioned handling across **exact match (`have >= qty`)**, **partial stock (`0 < have < qty`)**, **empty pockets (`have == 0`)**, **ambiguous tie (clickable chips preserving `requestedQty` & `isPeaceOffering`)**, **rotten/tainted/poison backfire (`PAD` `disgust`)**, **radio deflection (`in_person` required)**, and **`SocialPromises` / `SocialApology` integration**.
  - Add mock `player.inv` fixture in `sandbox_worker.lua` / `convo_sandbox.py` so `--eval-scripts` verifies all 6 gift cases offline in CI.

### 2.4 Self-Registering Capabilities, Fact Responders & Capability-Gated Autocomplete (All 3 Repos)
- **Canonical Session Capability Set (`PsychopatzConversationChannel` + `PC_CapabilityCatalog`):**
  - Normalize capabilities once per session into a lowercase boolean set (`{ ["dt.trade"] = true, ["core.social"] = true, ... }`); intersect channel capabilities (`in_person` vs. `radio`) with loaded-mod and actor capabilities (`hoomans.companion_orders` absent in `DTAbstract` and on non-companions).
- **Self-Registering Fact Responders (`TurnPipeline.RegisterFactResponder`):**
  - Replace hardcoded `if/elseif` action/subject branches in `TurnPipeline_Facts.lua` with self-registering responders (`core.tactical_assess`, `core.share_favor`, `core.world_events_intel`, `core.radio_freq`; PH `ph.ammo_check`, `ph.weapon_check`, `ph.needs_check`, `ph.active_plan_state`; DT `dt.haggle_and_market`).
  - Bridge PH `PNC/ConvoEngine/Dialogue/Facts.lua` providers into Core `ConvoFactsRegistry` for one unified fact plane.
- **Capability- & Channel-Gated `PsychopatzSemanticAutocomplete`:**
  - Preserve `capabilitiesRequired` and `modes` from JSON packs through `compile_intent_dataset.py` -> compiled Lua -> `Autocomplete_Index` (`phraseMeta[norm]`).
  - Pre-filter proposals in O(1) before scoring: `DTAbstract` (`PNC == nil`, `channel = "radio"`) emits **0** Project Hoomans physical/companion phrases; unresolved grievance boosts repair completions and suppresses cheerful small talk.
  - **Prefix-First Autocorrect Gate:** Run edit-distance autocorrect ONLY when `wordsByP1` has zero prefix hits (eliminating `"sor"` -> `"~for"`, `"fol"` -> `"~fog"`, `"hag"` -> `"~hug"`).
  - **~80% Faster Keystrokes:** Read pre-indexed `intent`/`action`/`topic` metadata directly on exact phrase/shortcut hits instead of calling `Parser.ParseCandidates` 10x per keystroke.
  - **Mod-Agnostic Participants:** Add `Autocomplete.RegisterParticipantProvider(id, fn)` retiring hardcoded `PNC.Network.ClientState` inside Core `PsychopatzConversationMsgInput_Interaction.lua`.

### 2.5 Layer 4: Unified 12-Primitive `ActionPlanService` & Legacy Cleanup (`ProjectHoomans` + Core)
- **12 Orthogonal Primitives (Zero Raw English):**
  1. `MOVE` (`targetKind = object|room|actor|home|coords`, `speed`, `stopDist` — non-blocking!)
  2. `HOLD` (`mode = wait|guard|follow|camp`, `anchor`, `durationMs?`, `untilEvent?`)
  3. `TRANSFER` (`direction = take|store|give|drop`, `source?`, `dest?`, `itemFilter`, `excludeFilter?`, `quantity`, `areaScope?`)
  4. `USE_ITEM` (`mode = consume|heal|refill|equip|unequip|read`, `itemFilter`, `targetActor?`)
  5. `WORLD_OP` (`op = open|close|lock|unlock|toggle|barricade|unbarricade|refuel|repair`, `targetRef`, `areaScope?`)
  6. `POSTURE` (`pose = sit|stand|sneak|sleep`, `seatTarget?`)
  7. `VEHICLE` (`op = board|exit|wait_by`, `vehicleRef?`, `seat?`)
  8. `COMBAT_STANCE` (`mode = engage|hold_fire|retreat`, `targetRef?`)
  9. `EMOTE` (`emoteID`, `targetActor?`)
  10. `SOCIAL_ACT` (`actID`, `targetActor`, `topic?` — Core-owned, works in `DTAbstract`)
  11. `TRADE_OP` (`op = open|haggle|browse|summon`, `category?`, `discount?` — DT-owned)
  12. `CONTROL` (`op = cancel|pause|resume|abort_on`, `eventTrigger?`, `fallbackPlan?`)
- **Single Executor & Scalable Runtime:**
  - Route multi-step action utterances as **one atomic `BEHAVIOR_SCRIPT` plan** on `PNC_SemanticTaskRequestService` -> `PNC_SemanticActionPlanService` (retiring `SubmitCompound` turn-overwriting on action chains and retiring the separate `record.runtime.behaviorScript` tick split in `PNC_BehaviorSystem_Tick_Ownership.lua`).
  - Route `TRANSFER` and `WORLD_OP` onto existing `PNC_WorldLoot_Scanner` + `PNC_NearbyResourceLocator` (bounded via `PC_RingCache(128)` + `ConvoRuntimeReset` unmount hook), deleting brute-force `O(R^2)` `getGridSquare` loops and per-object closures.
  - Enforce global `MAX_PLAN_STEPS_PER_TICK = 4` round-robin budget in `ActionPlanService_Pump`, **pre-speech validation** (capability + preconditions + `DialogueFlow.ResolveUtilityOutcome` compliance gate: `COMPLY_WILLINGLY` / `COMPLY_GRUDGINGLY` / `REFUSE_NEED` / `REFUSE_DANGER`), **displacement-based stall watchdog** (`< 0.5` tiles over 3 non-combat windows, immune to low-FPS throttling), combat pause/resume, soft step-failure continuation (e.g., empty fridge -> report & proceed to `MOVE(home)`), and `ph.active_plan_state` introspection (*"what are you doing?"* / *"why'd you stop?"*).
- **Dangling Legacy Closures (`L1` - `L5`):**
  - Remove dead `PNC.DialogueMicroBeatDirector` telemetry refs (`PNC_Tasking_Queries.lua`, `PNC_UnifiedAIDebugService.lua`).
  - Delegate `PNC/ConvoEngine/SpeechStyleContext.lua` to Core `PsychopatzActorPersonality_Voice` + `PAD`.
  - Delete dead `hasTrait` & memoize `ActorPersonality` require in `PNC_SemanticBeats_StrangerEncounters_Scoring.lua`.
  - Migrate `ActionContract.InstanceOrder` to `PC_RingCache.NewMap`.
  - Replace hardcoded `CONTAINER_WORDS` / `ALL_ITEM_WORDS` in `BehaviorScriptCompiler_Actions.lua` with `PNC_SemanticWorldTargetCatalog` (adding `trash_bin`, `dumpster`, `toolbox`, `generator`, `sink`, `gun_safe`) + Core `LexiconRegistry`.

---

## 3. Compositional Lexeme Realization, Non-Robotic `DTAbstract` & Smarter Causal Knowledge (`E8B`)

### 3.1 Compositional Lexeme Reply Engine (`MicroPlanner` + `ClausePlan` + `SurfaceLexicon`)
- **Strict Meaning vs. Voice Split:** `LexiconRegistry` decodes player meaning; `SurfaceLexicon` encodes tone-locked NPC output realizations keyed by `(conceptID, voiceRegister, profanityStyle, warmth, feelingFamily)` with POS/number agreement (`sg`/`pl`, `TextFilters.Apply` `{lex.x|a_an}` / `{lex.x|plural}`).
- **3-Slot Micro-Clause Assembly (`ClausePlan` + `MicroPlanner`):**
  `[PAD/Voice Opener] + [Grounded Fact / Causal Remedy / Plan Readback / Utility Outcome with {slot.echo_target}] + [Personality/Role Closer]`, capped by speaker `verbosity` (`terse`/`inCombat`: 1-2 clauses <= 14 words; `normal`: 2 clauses; `chatty`+calm: up to 3 clauses) and backed by `PC_RingCache` anti-repeat.
- **Delegate PH Realization & Upgrade `DTAbstract` Output:**
  - Delegate PH `UtterancePlan` / `SpeechRealization` concept lexemes cleanly to Core `SurfaceLexicon` + `ClausePlan`.
  - Route `DTCommon_TraderConvoPolicy` through full `EpistemicReference.HydrateTurnTokens` + `MicroPlanner` + `SurfaceLexicon` + `PAD`, retiring flat `"Tell me what you need from the road."` and adding in-character `social.action.out_of_scope` deflections when a player manually types an inactive-mod or radio-impossible command.

### 3.2 Build 42 Lexicons, 3-Axis VAD Affect & 6-Field Causal Survival Graph
- **Thicken the 7 Thin Lexicons (`compile_lexicon.py --all --check`):** Expand `knox_world` (B42 towns `Ekron`, `Brandenburg`, `Irvington`), `medical_and_wounds` (`laceration`, `deep wound`, `lodged bullet`, `burn`, `fracture`), `tactics_and_vehicles`, `roles_and_relations`, `emotions_and_states`, `trade_and_economy`, and `survival_slang` with Build 42 skills (`Knapping`, `Carving`, `Blacksmithing`, `Pottery`, `Masonry`, `AnimalCare`, `Glassmaking`) and room types.
- **3-Axis `(Valence, Arousal, Dominance)` Affect (`AffectLexicon_EN`):** Upgrade `compile_affect_lexicon.py` and `AffectiveFallbackScorer` / `ScoreBroadcast` to score `(V, A, D)` norms directly into `PAD` (distinguishing panic `high A, low D` from grief `low A, low D` and defiance `high A, high D`), keeping `bootRAM <= 1.60 MB`.
- **6-Field Causal Survival Graph (`survival_affordances_en.json` -> `SurvivalAffordances_EN.lua`):** Upgrade from `{ phrase, need, severity }` to `{ phrase, condition, risk, remedyItem, remedyAction, searchRooms, skill }` wired into conversational advice, pre-speech codeblock precondition feedback (missing nails/gas/scrap), and world-state coherence (`powerOn`, `waterOn`, `day`, `weather` — e.g., warning about rotten fridge food when `powerOn == false and day >= 6`).
