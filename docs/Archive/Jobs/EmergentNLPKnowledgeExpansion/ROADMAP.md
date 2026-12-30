# Roadmap: Emergent NLP Knowledge Expansion & Conversational Coherence (`K1`–`K4`)

## Parent Objective
Turn the consolidated 4-stage `ConvoEngine` across `psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading` into an immersive, 100% NLP-driven, human-like emergent conversational system by:
1. Closing all 6 live precedence hijacks from the 31-line unscripted roleplay stress test and adding Core chatbot coherence foundations (Dialogue-State Reranker, Negation Scope & Modality, Typed Multi-Entity Anaphora + Elliptical Substitution, Clarify/OOD Anti-Loop Ladder, extensible `SocialDefaultRouter.RegisterRoute`, and grievance-aware `SocialApology` on compound turns) (`K1`),
2. Expanding all 3 compiled intent datasets (`trader_intents`, `companion_intents`, `social_intents`), adding 3 new self-registering input lexicons (`tactics_and_vehicles`, `medical_and_wounds`, `trade_and_economy`) + base emotion words, and expanding tone-locked `surface/*.json` packs to eliminate dry `"Okay."` acks (`K2`),
3. Adding interactive chatbot coherence (Multi-Turn Slot-Filling Forms with digression recovery, Top-1/Top-2 Margin Disambiguation + QUD pills, Mixed-Initiative Follow-Ups, Fuzzy Proper-Noun Entity Linker) AND connecting intents to **live world-truth fact providers** (`core.perception_threat`, `core.world_events_intel`, `ph.inventory_readiness`, `dt.market_and_route`), real spoken gameplay actions, radio capability guards, and emotive `Performance.Pipeline` hooks (`K3`), and
4. Adding permanent multi-turn roleplay quality regression (`convo_sandbox.py --eval-roleplay`), opt-in missed-utterance clustering (`--cluster-misses`), and a `300+`-case `--eval-nlu --repo all` gate across all 3 repos (`K4`).

## Non-Goals
- No breaking `IR` (`v1`), `Dialogue` (`v1`), `TopicRegistry` (`v1`), or ModData save schema bumps (`0` extra persisted bytes).
- Do NOT build a Mission NPC gameplay system (`Dynamic-Objectives`) in this job — only make `SocialDefaultRouter.RegisterRoute` extensible alongside `TopicRegistry.RegisterShortcutProvider` / `LexiconRegistry.RegisterDomain` / `EventBeatRegistry.RegisterBeat` so future mods drop in cleanly.
- No `.convo` files, no `OnTick` polling, no Mad-Libs (`<= 3` `{lex.*}` slots/line), no remote Git push, no Workshop upload, no native PZ launch.

---

## Phase `K1` — Precedence Fixes, Core Chatbot Coherence Foundations & Extensible Routing (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading` Verify)

### `K1-Core` (`psychopatzCore`)
1. **Negation Scope, Modality & Hedging (`PsychopatzSemanticNormalizer.lua` / `PsychopatzSemanticEnglishGrammar.lua`):**
   - Emit `negatedSpan` (`not`/`don't`/`never`/`stop` binding 1–3 content tokens), `modality` (`IMPERATIVE` | `CONDITIONAL` | `HYPOTHETICAL` | `ABILITY` | `DECLARATIVE`), and `hedge` (`maybe`/`kinda`/`i guess`/`sort of`) during normalization.
   - Ensure negated shoot/fire phrases (`"don't shoot"`, `"do not fire"`, `"hold your fire"`, `"i'm friendly"`) NEVER parse as `ATTACK` — resolve cleanly to `HOLD_FIRE` / `CEASEFIRE`.
2. **Context-Conditioned Intent Reranker (`PsychopatzCore/ConvoEngine/NLU/DialogueStateReranker.lua`, `<= 200 LOC`):**
   - Rerank top-3 candidates in `Parser_Pipeline.lua` with bounded `+-0.10..0.15` priors from live `options.dialogueState` (combat/recent `spatial_contact` beat boosts `TACTICAL`/`HOLD_FIRE`/`RETREAT` and penalizes `TRADE`; `role == "trader"` boosts `STOCK_QUERY`/`HAGGLE`/`BUYING_POLICY`; `npcInjured` boosts `MEDICAL`/`WELLBEING`).
   - Block `"take them/him/her/us/it on"` from matching trader `buying_policy` (`"will you take [item]?"`).
3. **Generalize `splitSocialLead` & Fix `HumanLexiconAnnotator` Role/Gift Precedence:**
   - Generalize `splitSocialLead` (`Parser_Pipeline.lua`) so any leading social/apology/thanks/dismissal clause (`sorry ...`, `my bad ...`, `thanks ...`, `forget the ...`, `never mind the ...`) before `,` or `;` + a valid command/question tail splits cleanly without dropping `"follow me"` or `"get in the car"`.
   - Split `kind == "hostile"` (`bandits`, `raiders`, `looters`) in `HumanLexiconAnnotator.lua` out of `ROLE_INQUIRY` into `subject = "THREAT"` / `"ROAD_DANGER"`.
   - Prevent `GIFT` from stealing trader stock queries containing `"for sale"`, `"selling"`, `"trade"`, or `"buy"`.
   - Add everyday base emotion words (`scared`, `afraid`, `worried`, `stressed`, `anxious`, `angry`, `mad`, `sad`, `lonely`) to `emotions_and_states_en.json` and recompile via `compile_lexicon.py --all --check`.
4. **Typed Multi-Entity Anaphora, Elliptical Substitution & Clarify Anti-Loop Ladder (`PsychopatzConvoWorkingMemory.lua`, `social_clarify.lua`):**
   - Track 4 typed RAM-only registers (`lastPerson`, `lastItem`, `lastPlace`, `lastThreat`) + `lastQuestionIR` so `"it"`/`"one"`, `"there"`, `"them"`, `"and Sarah?"`, `"what about ammo?"`, and slot repairs (`"I meant X"`) resolve seamlessly.
   - Add `wm.clarifyStreak` (`0..3`, reset on any understood turn) + `social.clarify.ood` streak variants so Miss #1 asks politely, Miss #2 lists 2 contextual things the NPC can help with right now, and Miss #3 wraps up crisply (zero consecutive duplicate OOD lines).
5. **Extensible `SocialDefaultRouter.RegisterRoute(key, spec)` (`SocialDefaultRouter.lua`):**
   - Back `SocialDefaultRouter` with `PC_Registry` (`RegisterRoute`, `UnregisterRoute`, `ListRoutes`) so Core, PH, DT, and future mods register default social routes declaratively with zero Core edits.

### `K1-Hoomans` (`ProjectHoomans`) & `DynamicTrading` Verify
1. **Pass Live `dialogueState` Into Parser & Wire `SocialApology` on Compound Apology Turns:**
   - Pass `{ inCombat, recentBeatType, actorRole, npcInjured, channelMedium }` into `Parser.Parse` in `Input_Lifecycle_Submission_Single_Interpretation.lua`.
   - When an apology turn (`"my bad, I'm just stressed"`, `"sorry I snapped, follow me"`) fires while an active grievance exists, route through `PsychopatzSocialApology.Evaluate` so the NPC acknowledges the specific offense, clears `annoyed` if sincere, and updates portrait/mood live.
2. **Acceptance Gate `K1`:**
   - All 6 hijacks from the 31-line stress test fixed & verified via non-mocked Core + PH tests + live `convo_sandbox.py --say` probes.
   - `compile_lexicon.py --all --check`, `--audit-lexicon all`, `--audit-all --audit-ui --audit-affordances --strict` (`0` findings), `--eval-nlu --repo all` (`100%`, `0` OOD FP), Core/PH/DT suites PASS, `pz_verify.py --kahlua --severity WARNING` = `0`; local commits (`psychopatzCore` -> `ProjectHoomans`).

---

## Phase `K2` — Expand All 3 Intent Datasets, Add 3 Input Lexicons & Richer Surface Packs (All 3 Repos)

1. **Expand All 3 Compiled Intent Datasets (`compile_intent_dataset.py`):**
   - **`DynamicTrading/tools/nlp_datasets/en/trader_intents.json` (`5 -> 14+` intents):** Haggle/price pushback (*"too expensive, cut me a deal"*), direct trade open (*"let's trade"*, *"got anything good for sale?"*), sell/barter offer (*"want to buy my ..."*), road danger/bandit intel (*"any bandits on the highway?"*), cancel/delay rendezvous (*"call off the meet"*), trader specialty/role (*"what kind of trader are you?"*).
   - **`ProjectHoomans/tools/nlp_datasets/en/companion_intents.json` (`28 -> 45+` intents):** `BOARD_VEHICLE` (*"get in the car"*), `EXIT_VEHICLE` (*"bail out"*), `TACTICAL_ASSESS` (*"can we take them or should we run?"*), `RETREAT_FLEE` (*"fall back!"*, *"run!"*), `CARRY_ALLY` (*"carry Dennis"*, *"pick him up"*), `OFFER_MEDICAL_AID` (*"hold still, let me patch you up"*), `AMMO_CHECK` (*"how much ammo do you have left?"*), `WEAPON_CHECK`, `DIRECT_NEEDS_CHECK` (*"are you hungry or tired?"*), `RECRUIT_INVITE` (*"want to team up?"*), `CEASEFIRE_FRIENDLY` (*"don't shoot, I'm friendly"*), `RADIO_FREQ_REQUEST` (*"can I get your radio frequency?"*).
   - **`psychopatzCore/tools/nlp_datasets/en/social_intents.json` (`28 -> 45+` intents):** `SURVIVAL_DURATION` (*"how long have you been out here?"*), `OTHER_SURVIVORS` (*"seen any other survivors around?"*), `TOWN_HISTORY` (*"what happened to this town?"*), `SEASON_OUTLOOK` (*"will we make it through winter?"*), `PROMISE_HELP` (*"I've got your back"*), `ASK_RUMOR` (*"any news from the road?"*), `PRAISE_COMBAT` (*"nice shot!"*, *"you saved my life"*), `WARN_DANGER` (*"quiet, I heard something"*).
2. **Add 3 New Self-Registering Compiled Input Lexicons (`compile_lexicon.py --all --check`):**
   - `tactics_and_vehicles_en.json` (`car`/`truck`/`van`/`ride`/`trunk`, `stealth`/`flank`/`retreat`/`fall back`/`cover me`/`hold fire`).
   - `medical_and_wounds_en.json` (`bleeding`/`bitten`/`scratched`/`laceration`/`burn`/`fracture`/`splint`/`stitch`/`disinfect`/`painkillers`/`patch up`/`tourniquet`).
   - `trade_and_economy_en.json` (`price`/`expensive`/`rip-off`/`discount`/`bargain`/`haggle`/`fair deal`/`barter`/`scarce`/`stock`/`caravan`).
   - Ensure `0` collisions across all `13` compiled input lexicon domains and `0` OOD false positives.
3. **Expand Tone-Locked Output Surface Lexicons (`surface/*.json`, `<= 3` `{lex.*}` slots/line):**
   - Add `surface_combat_en.json`, `surface_trade_en.json`, and `surface_survival_en.json` (compiled into `SurfaceLexicons/` + `LoadBuiltins.lua`).
   - Upgrade dry ack pools (`semantic.command.accepted` for `DEPOSIT_STORAGE`, `BOARD_VEHICLE`, `RETREAT`, plus `trader_haggle`, `trader_trade_ops`, `callouts_and_horde`, `weather_and_rooms`, `survival_needs`) so NPCs never reply with a flat `"Okay."`.
   - Register grounded pure-data `Dialogue` pools for all newly added Core/PH/DT intents (`social_survival_lore.lua`, etc., `DialogueQualityAudit` + `AuditSurfaceTemplates` clean).
4. **Acceptance Gate `K2`:**
   - `compile_lexicon.py --all --check`, `compile_intent_dataset.py` parity across all 3 repos, `--audit-lexicon all` (`13` domains, `0` errors), `--audit-all --audit-ui --audit-affordances --strict` (`0` findings), Core/PH/DT suites PASS, `pz_verify.py --kahlua --severity WARNING` = `0`; local commits (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).

---

## Phase `K3` — Interactive Chatbot Coherence, Live World-Truth Fact Providers & Spoken Action/Radio Wiring (All 3 Repos)

### `K3-Core` (`psychopatzCore`)
1. **Multi-Turn Slot-Filling Forms With Digression Recovery (`PsychopatzConvoWorkingMemory.lua` / `ConvoForms.lua`, `<= 250 LOC`):**
   - Add `WM.StartForm`, `WM.AdvanceForm`, `WM.ClearForm` (`activeForm = { intent, action, requiredSlots, filledSlots, promptSlot, ttlTurns = 3 }`).
   - Support underspecified commands (*"go scavenge"* -> asks *"Food, meds, or ammo?"* -> `"meds"` executes `SCAVENGE(medical)`) AND mid-form digressions (*"Wait, are you hurt?"* answers first, then resumes *"Still want me hunting for meds?"*).
2. **Top-1/Top-2 Margin Disambiguation (`DialogueStateReranker.lua` + `core.qud_answers`):**
   - When `top1.score - top2.score < 0.12`, emit `DISAMBIGUATE_CHOICE` with 2 concrete options and push clickable QUD answer chips so ambiguous turns never silently misroute.
3. **Mixed-Initiative Follow-Ups (`MicroPlanner.lua` + `WorkingMemory`):**
   - Allow NPCs to occasionally append 1 grounded question back (capped at max 1 per 3–4 turns, suppressed in combat/urgency/low patience) and call `WM.PushQUD(...)` so the player's short reply keeps the exchange flowing naturally.
4. **Fuzzy Proper-Noun Entity Linker (`PsychopatzCore/ConvoEngine/NLU/FuzzyEntityLinker.lua`, `<= 220 LOC`):**
   - Edit-distance (`<= 2`) canonicalizer over live nearby NPC names, Knox towns (`knox_world`), and known factions (*"how's Deniss?"* -> `"Dennis"`, *"heard about Muldrah?"* -> `"Muldraugh"`).
5. **Core Live World-Truth Fact Providers (`Facts.RegisterProvider`):**
   - `core.perception_threat` (reuses `PsychopatzPerceptionCache.GetThreatSnapshot` — zero extra scans) powering `"can we take them or should we run?"` and `"is it safe out here?"`.
   - `core.world_events_intel` (reuses `ScopedWorldEvents` + `WorldKnowledge`/`Gossip` with strict `witnessed`/`rumor`/`unknown` provenance) powering `"any bandits on the highway?"`, `"what happened to this town?"`, and `"heard anything about Louisville?"`.

### `K3-Hoomans` (`ProjectHoomans`) & `K3-DT` (`DynamicTrading`)
1. **`ProjectHoomans` Live Readiness Provider & Spoken Action Bridges:**
   - Register `ph.inventory_readiness` (reads real `rec.inventory` weapon/ammo counts + `IndividualNeeds`) powering `"how much ammo do you have left?"`, `"what weapon you using?"`, and `"are you hungry or tired?"`.
   - Connect spoken intents to real gameplay dispatchers: `"want to team up?"` -> `RECRUIT`, `"radio frequency?"` -> `radio_contact_exchange`, `"get in the car"` / `"bail out"` -> vehicle board/exit, `"carry Dennis"` -> `CarryService`, `"hold still, let me patch you up"` -> medical triage action.
   - Enforce `Channel.HasCapability` deflections for physical-only intents over radio (*"Can't hop in over the radio - swing by my coordinates first."*) and tie high-emotion intents (`PRAISE_COMBAT`, `PROMISE_HELP`, `CONFIDE` fear) to `Performance.Pipeline` emotive cues.
2. **`DynamicTrading` Live Market/Route Provider & Spoken Trader Actions:**
   - Register `dt.market_and_route` (reuses `SettlementMarket` + `HaggleService` + Caravan route) powering `"that's too expensive, cut me a deal"`, `"how are prices?"`, and `"which way are you headed?"`.
   - Connect spoken intents to real trader actions: `"let's trade"` / `"got anything good for sale?"` -> opens `TradeWindow` (strictly honoring `IsTradeLockedOut` cutoff gate), `"call off the meet"` -> `handleCancelRendezvous`, and radio `"where are you?"` / `"I'm on my way"` -> refreshes timed map tracking pin (`RadioTrackingDurationHours`).
3. **Acceptance Gate `K3`:**
   - Real non-mocked Lua tests across Core, PH, and DT proving: slot-filling form + digression recovery, top1/top2 margin disambiguation, mixed-initiative QUD push + cooldown cap, fuzzy proper-noun linking (`"Deniss"`, `"Muldrah"`), live world-truth answers (`ammo`, `tactical assess`, `bandits/raider surge` epistemic provenance, `market/haggle`), spoken action dispatch + radio physical-action deflection.
   - Full Core/PH/DT (`dt_standalone` + `dt_expanded`) suites PASS, `pz_verify.py --kahlua --severity WARNING` = `0`; local commits (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).

---

## Phase `K4` — `--eval-roleplay` Multi-Turn Quality Gate, Missed-Utterance Collector & Full 3-Repo Closure (All 3 Repos)

1. **Multi-Turn Realized Quality Harness (`convo_sandbox.py --eval-roleplay` + `eval_suites/roleplay_scenarios.json`):**
   - Permanently encode **6 multi-turn unscripted roleplay scenarios**:
     1. Stranger First Meet & Survival Lore,
     2. Injured Companion Tactical, Medical & Emotional Support,
     3. Trader Negotiation, Haggle & Road Intel,
     4. Combat Beat (`spatial_contact`) + Slang + Conflict + Apology Repair,
     5. Radio Call Rendezvous & Physical-Action Deflection,
     6. Multi-Actor Group Vocative, Typed Anaphora & Slot-Filling Form.
   - Assert **realized reply quality** (not just intent parsing): automatically fail on dry `"Okay."`, generic `"Let me think about that."`, consecutive duplicate OOD replies, combat/trade hijacks, or broken `{lex.*}` tokens.
2. **Opt-In Missed-Utterance Collector & CLI Clusterer (`--cluster-misses`):**
   - Bounded debug-only local miss logger (`0` ModData save bytes, zero overhead when debug OFF) + `convo_sandbox.py --cluster-misses <logfile>` grouping real playtest misses by role, channel, and normalized phrase.
3. **Expand `--eval-nlu --repo all` to `300+` Cases (`100.0%` Pass, `0` OOD FP):**
   - Cover all new intents, 13 input lexicons, negation/modality pairs, typed anaphora, fuzzy proper nouns, and adversarial OOD gibberish.
4. **Final Cross-Repo Gates & Closure:**
   - `python3 psychopatzCore/tools/compile_lexicon.py --all --check`
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-lexicon all` (`13` domains, `0` errors)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-shortcuts` (`0` errors, `0` warnings)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-all --repo all --strict` (**`0` findings**, including `AuditSurfaceTemplates`)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-ui --audit-affordances --strict` (**`0` findings**, `10/10` affordances)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --eval-nlu --repo all` (**`300+` cases, `100.0%` pass, `0` OOD FP**)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --eval-roleplay` (**`6/6` scenarios PASS**)
   - Full Lua & Tier-0 gates across `psychopatzCore` (`social_conversation`, `convo_engine_semantics`, `--tier 0`), `ProjectHoomans` (`semantics_convo_engine` targeted + `echo` + `animation_choreography` + `mp_server_file_guard` + `--tier 0`), and `DynamicTrading` (`dt_standalone` + `dt_expanded`).
   - `pz_verify.py --kahlua --severity WARNING` (`0` errors, `0` warnings), `0` touched files `> 350` LOC, `lua5.1` RAM & `< 2 ms/turn` latency check, and `git diff --check` clean across all 3 repos.
   - Update `PROGRESS.md` to **`READY FOR USER LIVE TEST`**, commit locally in strict dependency order (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`), verify all 3 worktrees clean on `main`, and report exact commit SHAs, dataset/lexicon counts, RAM delta, `--eval-roleplay` results, and a concise SP/MP playtest checklist.

---

## Phase `K5` — Post-`K4` Deep Audit Closure: Fix Vacuous Harness, Eliminate Fuzzy Profanity & VerbFrame Hijacks, Wire All 7 Modules Live via `TurnPipeline.lua` (All 3 Repos)

Verified post-`K4` baseline: `psychopatzCore@25598d6d`, `ProjectHoomans@a842ca7e7`, `DynamicTrading@207661f5` (all clean on `main`; `--eval-nlu` currently `278/301 = 92.4%`; unscripted 31-line roleplay currently `20/31 = 65%`; `--eval-roleplay` vacuous `6/6`).

### 1. Fix Vacuous `--eval-roleplay` Harness (`psychopatzCore/tools/convo_sandbox/convo_sandbox.py:593-648`)
- Read the actual `sandbox_worker.lua` `SAY` response shape (`res.get("reply")`, `tr = res.get("trace") or {}`, `tr.get("branch")`, `tr.get("chosenPool")`, `(tr.get("parse") or {}).get("intent")`), NOT `res.get("text")`/`branch`/`poolID`/`parse`.
- Send `"beat": sc["beat"]` (not `"eventType"`) to `INJECT_BEAT` (`sandbox_worker.lua:3505`).
- Apply per-scenario `sets` (`role`, `isCompanion`, `injured`, `channelMedium`, etc.) in `roleplay_scenarios.json` via `SET` (plus `RESET` between scenarios so state does not leak).
- Enforce `turn.get("expectNotOOD")` (fail on `ASK_CLARIFICATION` / `OOD_DEFLECT` / `social.clarify.*` / `0%` parse), empty reply, `"Not happening"` on friendly/trader thanks, `forbiddenReplies` (`"Okay."`, `"Let me think about that."`), unexpanded `{lex.*}`, and consecutive duplicate OOD replies.

### 2. Fix `LexiconRegistry` Fuzzy Profanity Hijacks (`psychopatzCore`)
- Verified live root cause: `LexiconRegistry.MatchTokens` (`LexiconRegistry.lua:284-289`) calls `LexiconRegistry.LookupFuzzy` unconditionally, causing normal English words to match insults (`"lower"` -> `"loser"` `kind=competence`, `"pick"` -> `"prick"` `kind=vulgar`), and `ProfanityLexicon_EN.lua:297` tags `"ripoff"` (`kind=trade`) as a directed insult inside `ProfanityPragmatics.lua`.
- Tighten `LookupFuzzy` / `MatchTokens` so innocent dictionary words (or tokens inside a matched trade/action intent, or `len <= 5` non-exact common English words) do not trigger fuzzy profanity matches (`"can you lower the price"`, `"pick her up"`). Keep targeted leet/obfuscation folding (`NormalizeToken`) + exact/phrase matching + known typo variants intact.
- Route `kind == "trade"` (`"ripoff"`, `"rip-off"`, `"rip off"`) away from `lexicon.directed_insult` when in a price/trader context so `"thats a ripoff"` hits `HAGGLE` (or trade complaint) cleanly instead of `HOSTILE_REMARK_RECEIVED`.

### 3. Fix `VerbFrameParser` Precedence Hijacks, Negation Override & Missing `COMMAND_ACTIONS` (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`)
- **Missing `COMMAND_ACTIONS` (`ProjectHoomans/.../Dialogue/Policy_Core.lua`):** Register `BOARD_VEHICLE`, `EXIT_VEHICLE`, `RETREAT`, `FLANK`, `STEALTH`, `CARRY_ALLY`, `HAGGLE`, `CANCEL_RENDEZVOUS`, `DELAY_RENDEZVOUS` (plus wire non-companion gate / handler / `{lex.*}` ack pool entries; verify `DT_STANDALONE` keeps `PNC == nil` parity).
- **Stop `VerbFrameParser` From Hijacking `IntentClassifier` & Negated Phrases (`PsychopatzSemanticParser_Pipeline.lua`, `PsychopatzSemanticVerbFrameParser_Frames.lua`, `DialogueStateReranker.lua`):**
  - Check `Reranker.IsNegatedFirePhrase` BEFORE `VerbFrame` returns `ATTACK` so `"hey there, don't shoot, i'm friendly"` resolves to `HOLD_FIRE`/`CEASEFIRE` instead of `core.verb_frame.attack.transitive`.
  - Allow strong exact `IntentClassifier` matches (`0.88`, e.g. `tactical_assess`, `radio_freq_request`, `promise_help`, `board_vehicle`, `carry_ally`, `haggle`, `cancel_rendezvous`, `sell_barter_offer`) to compete cleanly instead of being short-circuited by weak `VerbFrame` hits (`take` -> `FETCH`, `fight` -> `ATTACK`, `get` -> `FETCH`, `watch` -> `GUARD`, `leave` -> `DROP`).
  - Handle `"thanks for the trade, watch the roads"` cleanly via `splitSocialLead` / farewell precedence so `"watch"` does not steal a trader thanks/goodbye line.
  - Handle `"want to buy my spare ammo"` as `OFFER` (sell/barter offer) rather than `GUARD_REFERRAL` (`QUESTION`).
- **Fix 2 Misaligned Eval Labels in `k4_expanded_cases.json`:** Review `k4_trade_20` (`"where are you right now"` -> `QUESTION`, currently labeled `INFORM`) and `k4_lore_5` (`"i've got your back"` -> `COMFORT` or `INFORM`, align consistently with `social_intents.json` and `Policy_IntentBranch`) without distorting genuine NLU semantics.
- Keep `PsychopatzSemanticParser_Pipeline.lua` (`530` LOC) cleanly refactored or <= 350 LOC if modified substantially.

### 4. Wire All 7 Unwired `K3`/`K4` Modules Into One Shared Orchestrator (`Core/ConvoEngine/TurnPipeline.lua`, `<= 250 LOC`)
Wire **one** Core turn orchestrator used by BOTH live gameplay (`Input_Lifecycle_Submission_Single_Interpretation.lua` / `LocalResponse_*`) AND `sandbox_worker.lua` (so nothing sits unwired on disk):
1. **`FuzzyEntityLinker.lua`:** Run bounded `<= 2`-edit canonicalization for unknown proper nouns (`"Deniss"`, `"Muldrah"`) before parsing/lookup.
2. **`ConvoForms.lua` + `WorkingMemory`:** Handle active slot-filling forms (`"go scavenge"` -> `"Food, meds, ammo, or tools?"` -> digression -> `"meds"` -> `SCAVENGE(medical)`), typed anaphora, and `QUD`.
3. **`DialogueStateReranker.lua`:** Apply combat/trader/injured/radio priors + close-margin `DISAMBIGUATE_CHOICE`.
4. **`PHFactProviders.lua` & `DTFactProviders.lua`:** Require both cleanly on mod boot and in `sandbox_worker.lua`; call `SpokenActionBridge.ResolveSpokenAction` (including radio physical-only deflections + emotive cues + `IsTradeLockedOut` cutoff gate).
5. **`ConvoFactsRegistry.lua`:** Query live facts in `LocalResponse_Questions.lua` / `LocalResponse_Resolve.lua` / `SocialDefaultRouter.lua` BEFORE falling back to generic lines:
   - `AMMO_CHECK` / `WEAPON_CHECK` / `DIRECT_NEEDS_CHECK` -> `ph.inventory_readiness` (exact ammo/weapon/need state, never `"Let me think about that."`).
   - `TACTICAL_ASSESS` -> `core.perception_threat` + NPC `bravery`/`injured`/ammo (never `0%` or `GUARD_REFERRAL`).
   - `THREAT` / `ROAD_DANGER` / `WORLD_EVENT` -> `core.world_events_intel` preserving `witnessed` / `rumor` / `unknown` provenance.
   - `HAGGLE` / `STOCK_QUERY` / `MARKET_PRICES` / `DESTINATION` -> `dt.market_and_route`.
6. **`MixedInitiative.lua` + `MicroPlanner.lua` + `SocialApology`:** Append <= 1 calm grounded follow-up per 3 turns pushing `activeQUD`, route compound/emotion apology turns (`"sorry I snapped at you earlier, follow me"`, `"my bad, i'm just stressed out"`) through `PsychopatzSocialApology.Evaluate` so active `annoyed` mood clears on sincere apology, and upgrade `semantic.command.accepted` (including `DEPOSIT_STORAGE`) with `{lex.*}` surface pools so NPCs never reply a flat `"Okay."`.
7. **`MissedUtteranceCollector.lua`:** Record `ASK_CLARIFICATION` / `OOD_DEFLECT` turns when `Collector.Enabled == true` (`0` overhead when OFF, `0` ModData save bytes).

### 5. Acceptance Gate `K5` (Every Single Gate Must Pass Live — No Vacuous Checks)
- `python3 psychopatzCore/tools/compile_lexicon.py --all --check`
- `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-lexicon all` (`13` domains, `0` errors)
- `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-shortcuts` (`0` errors, `0` warnings)
- `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-all --repo all --strict` (`0` findings, incl. real `Dialogue.Select` `AuditSurfaceTemplates`)
- `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-ui --audit-affordances --strict` (`0` findings, `10/10` affordances)
- `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --eval-nlu --repo all --strict` (**`301/301` = `100.0%`**, `0/24` OOD FP)
- `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --eval-roleplay` (**`6/6` real non-vacuous scenarios PASS** — also verified by intentionally confirming it catches a known bad line during implementation tests!)
- Re-run the exact 31-line unscripted 4-scenario stress test (`Stranger`, `Injured Companion`, `Trader`, `Combat+Conflict+Repair`) and print actual realized replies (target >= `29/31` natural/grounded, `0` hijacks, `0` `"Okay."`, `0` `"Let me think about that."`).
- Full Lua & Tier-0 gates:
  - `psychopatzCore`: `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py --domain social_conversation --domain convo_engine_semantics && python3 tests/run_tests.py --tier 0`
  - `ProjectHoomans`: `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py semantics_convo_engine_echo profanity_lexicon_routing multi_actor_floor_and_patience beat_bridge_and_bearing beats_pump_core_registry s5_coherency_and_surface k3_ph_actions && python3 tests/run_tests.py --domain animation_choreography && python3 tests/run_tests.py --case mp_server_file_guard && python3 tests/run_tests.py --tier 0`
  - `DynamicTrading`: `python3 tests/run_tests.py --suite all --profile dt_standalone && python3 tests/run_tests.py --suite all --profile dt_expanded`
- `pz_verify.py --file <each touched Lua file> --kahlua --severity WARNING` (`0` errors, `0` warnings) + `git diff --check` clean across all 3 repos.
- Mark `K4` & `K5` `[x]` and `PROGRESS.md` `READY FOR USER LIVE TEST`, commit locally on `main` in strict dependency order (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`), verify all 3 worktrees clean, and report exact SHAs + live stress-test transcript proof.
