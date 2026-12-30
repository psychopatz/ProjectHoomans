# Architecture: Unified N-Actor Conversation, Self-Registering Lexicon & World-Perspective Foundation

## 1. Parent Objective
Establish one clean, scalable, zero-split conversational foundation in **`psychopatzCore`** (adopted cleanly by **`ProjectHoomans`** and verified across **`DynamicTrading`** Standalone & Expanded) before retiring legacy handwritten conversation blocks:
1. **Self-Registering Knowledge & Pragmatic Seams (`F1`):** Eliminate the last hardcoded profanity assumptions in `LexiconRegistry.lua`, `PsychopatzSemanticParser_Pipeline.lua`, and `compile_lexicon.py` via declarative `LexiconRegistry.RegisterDomain(domainID, schema)` and priority-ordered `Parser.RegisterPragmaticAnnotator(id, fn, opts)`, cut lexicon RAM ~45-55% via compact Lua emission + 1993 Knox shock-term curation, protect Kahlua2's 65,535-constant limit via 600-entry auto-sharding, and keep `ParseCache` fast and coreference-safe.
2. **Unified N-Actor `ConversationFloor` & Epistemic Perspective (`F2`):** Collapse fragmented multi-actor systems (orphaned `DialogueCircle.lua`, unwired `GroupFloor.PickInterjection`, and chorus-spamming `PNC_ConversationGroup_Fanout.lua`) into **one** Core `PsychopatzCore.ConvoEngine.ConversationFloor` (`MAX_PARTICIPANTS = 6`) enforcing **1 Primary Responder + 0-1 Bystander Interjector (strict 1-hop cap)**, plus per-turn `EpistemicReference`-gated `BindTurnTokens(observer, speaker, listener, target)` so the exact same `Dialogue` pools scale seamlessly across 2 to 6 actors with zero name bleed.
3. **World-Perspective Patience & Living Hooks (`F2`–`F3`):** Wire existing `PsychopatzConvoAtmosphere` (`ClassifyWorldEra`, `NewPatience`, `TickTurn`) and `PsychopatzConvoHooks` (recent deeds, grief, promises, 90s close calls) into live conversations:
   - **Exhausted-Patience Small-Talk Cutoff:** When patience drains to `0` (pouring rain, freezing cold, bleeding, guard watch, or rapid repeat pestering), the NPC emits one grounded wrap-up cue AND politely declines/closes routine small talk — while **urgent commands, medical aid, and trade remain open** so gameplay is never soft-locked.
4. **Shared Per-Turn Context & Zero-Chorus Group Dispatch (`F3`):** Build the shared player/world context snapshot **once per player submit** (cutting group-chat CPU ~60-80%), route `PNC_ConversationGroup_Fanout.lua` through Core `ConversationFloor`, and pass live `WorkingMemory` + `groupFloor` into `Parser.Parse` so 3rd-person pronouns (`"he's an idiot"`, `"is she okay?"`, `"not him, you"`) resolve real squadmates in live play.
5. **Multi-Domain Proof & Legacy Retirement Audit (`F4`):** Prove zero-Core-edit multi-domain scaling by dropping in **Proof Pack #2: `survival_slang`** (`zed`, `deadheads`, `biters`, `banged up`, `wiped out`, `shells`, `smokes`, `grub`, `pouring`, `freezing`), add a 3-6 actor `convo_sandbox` eval suite (`eval_suites/multi_actor_group.json`), and emit a read-only retirement manifest for legacy `Conversation/Blocks/` & `PNC_DialogueMicroBeatDirector`.
6. **Unified Beat-to-Conversation Bridge & Player-Relative Directional Callouts (`F5`):** Bridge world-event beats and spatial zombie callouts (*"Heads up - 2 walkers to your left!"*) directly into the exact same Core kernel (`EventBeatRegistry`, `WorkingMemory`, `ConversationFloor`, `PsychopatzCore.Gossip`), compute `"to your left"` / `"right behind you"` relative to the player's facing when warning the player (`< 0.002 ms` pure 2D dot/cross math), remove remaining inline English strings in `Beats/` (`PNC_SemanticBeats_MedicalRescue.lua`), and expose `--beat` injection inside `convo_sandbox` so the full emergent loop (*NPC shouts callout -> player asks `"where?"` / `"ignore the zeds, follow me"`*) is deterministically testable.

---

## 2. Current Verified Dataset Inventory (Baseline Across All 3 Repos)
All active NLP datasets live in clean JSON under `tools/` and compile into deterministic Kahlua2-safe Lua (0 runtime JSON parsing):
1. **Word Lexicons (`compile_lexicon.py`):**
   - `psychopatzCore/tools/nlp_datasets/lexicons/upstream/dsojevic_en.json` — `434` rows (MIT upstream baseline)
   - `psychopatzCore/tools/nlp_datasets/lexicons/profanity_en.json` -> `ProfanityLexicon_EN.lua` — `458` entries, `894` aliases (pre-`F1` ~`1,026 KB` RAM; target `<= 550 KB` after `F1` compact emission & 1993 Knox curation)
   - *(Added in `F4`)* `psychopatzCore/tools/nlp_datasets/lexicons/survival_slang_en.json` -> `SurvivalSlangLexicon_EN.lua` (~`30-40` entries mapping 1993 apocalypse slang to existing combat/health/needs/ammo/weather concepts)
2. **Compiled Sentence Intent Datasets (`compile_intent_dataset.py` -> `PsychopatzSemanticIntentClassifier`):**
   - `ProjectHoomans/tools/nlp_datasets/en/companion_intents.json` -> `IntentDataset_EN.lua` — `28` intents, `331` examples
   - `DynamicTrading/tools/nlp_datasets/en/trader_intents.json` -> `IntentDataset_EN.lua` — `5` intents, `33` examples
3. **Held-Out NLU Eval & Scenario Suites (`convo_sandbox.py`):**
   - `eval_suites/core_social.json` (`13` cases), `dt_trader.json` (`8` cases), `hoomans_commands_and_chat.json` (`13` cases), `profanity_and_insults.json` (`30` cases), `working_memory_and_repair.json` (`8` cases) — **`72/72` passing, `0/4` OOD false positives**
   - `scenarios/convo_audit_regressions.json` (`13` scenarios)
   - *(Added in `F4`)* `eval_suites/multi_actor_group.json` (`3-6` actor addressing, coreference, epistemic name honesty, kin-defend bystander interjection, zero-chorus, exhausted-patience small-talk refusal, and `survival_slang`)

---

## 3. Core Architecture Contracts (Zero Breaking Schema Bumps)

### 3.1 Self-Registering `LexiconRegistry` & `Parser` Annotator Seams (`F1`)
- **`LexiconRegistry.RegisterDomain(domainID, schema)`:**
  - Declares `{ owner, whenKeys, forms, kinds, severities, forbidMirrorKinds }`.
  - Automatically registers `schema.whenKeys` onto `Dialogue.RegisterKnownWhenKeys(...)`.
  - Validates `RegisterPack(domain, lang, entries, opts)` and `Audit(domain)` strictly against the domain's registered schema (enforcing `forbidMirrorKinds`, e.g. `hate_speech => mirrorable == false`, ASCII canonicals, and zero alias collisions).
  - Compact entry defaults: omitted `exceptions` defaults to `nil` (zero empty `{}` table allocations on boot); omitted `mirrorable` defaults to `false`.
- **`PsychopatzSemanticParser.RegisterPragmaticAnnotator(id, fn, opts)`:**
  - Priority-ordered (`priority_desc`, `PC_Util.sort` static comparator) + `UnregisterPragmaticAnnotator(id)`.
  - `PsychopatzSemanticParser_Pipeline.lua` invokes all registered annotators via `PC_Util.safeBoundary` with `(text, result, options)` — zero hardcoded `require(".../ProfanityPragmatics")`.
  - `ProfanityPragmatics.lua` self-registers as `"core.profanity"` (`priority = 80`).
- **Coreference-Safe `ParseCacheKey`:**
  - Keep `ParseCache` active for fast O(1) hits on normal utterances; include `workingMemory.lastActorName` (or bypass cache) ONLY when the utterance contains a 3rd-person pronoun (`he/she/him/her/they/his/hers/them`) or target-flip cue (`"not him"`, `"not her"`, `"not you"`, `"no, you"`).
- **Schema-Driven, Compact, Auto-Sharded `compile_lexicon.py`:**
  - Reads `schemaVersion`, `domain`, `lang`, `owner`, `whenKeys`, `enums`, and `forbidMirrorKinds` directly from each `<domain>_en.json` header (zero per-domain Python edits).
  - Omits empty `exceptions = {}` and default `mirrorable = false` in emitted Lua; auto-shards into `<Domain>Lexicon_EN_01.lua`, `_02.lua`, ... whenever `len(entries) > 600` (Kahlua2 65,535-constant ceiling safety).
  - Prunes modern post-1993 internet-meme / porn-site shock entries (`1m1j`, `2g1c`, `bangbros`, `bangbus`, `bellesa`, `babeland`, `alabama hot pocket`, `ballcuzi`, `blue waffle`, `blumpkin`, `boston george`, etc.) from `profanity_en.json` while keeping 100% of real profanity, survival insults, and hate speech.
  - Emits/updates `common/media/lua/shared/PsychopatzCore/Definitions/Lexicons/LoadBuiltins.lua` for deterministic headless test loading while live PZ stays 100% self-registering.

### 3.2 Unified Core N-Actor `ConversationFloor` & Epistemic Token Binding (`F2`)
- **Single Owner (`PsychopatzCore.ConvoEngine.ConversationFloor`, `MAX_PARTICIPANTS = 6`):**
  - Replaces orphaned `DialogueCircle.lua` (delete once tests/callers migrate) and supersedes PH `GroupFloor.lua` (fold PH `GroupFloor.lua` onto Core).
  - Fixed bounded RAM-only ring (`MAX_FLOORS = 32`, `MAX_HISTORY = 8`, `0` persisted bytes, `0` `OnTick` loops).
  - **Turn Resolution API (`ConversationFloor.ResolveTurn(groupID, participants, turn, addressing, opts)`):**
    1. **Primary Responder (exactly 1, or all addressed for server command execution ONLY while 1 speaks):**
       - Explicit vocative (`"Marcus, ..."`) -> addressed member wins (`+60`).
       - Explicit `GROUP_EXCEPT` (`"everyone except Mom, ..."`) -> excludes Mom cleanly.
       - Otherwise scores by `implicitTargetID` (`+20`), `lastSpeakerID` (`+12`), command non-redundancy (`+25`), domain relevance (`HEALTH`/`MEDICAL` -> injured `+25`), sociability/bond, minus recency penalty so one NPC never hogs every turn.
    2. **Bystander Interjector (`0` or `1`, strict 1-hop cap — never chains onto an interjection):**
       - Evaluates each remaining living bystander from **their own relational perspective** (`SocialBonds` + `PsychopatzActorPersonality` numeric axes + `Feeling`):
         - `back_up`: spouse/family (`bondPriority >= 3`) or high-loyalty/brave ally when primary was insulted/threatened (`heat >= 20`, e.g. insult Mom -> Dad steps in).
         - `calm_down`: high-compassion/supportive bystander when primary hits `annoyed`/`fed_up`.
         - `concern`: allied/compassionate bystander when primary is injured/in pain/panicked.
         - `chime_in`: 1 brief confirmation on group broadcasts (`"everyone follow me"`) instead of a 5-NPC chorus.
         - `disagree`: rival/wary bystander when primary rejects or disagrees.
- **Dynamic Per-Turn Epistemic Token Binder (`ConvoEngine.BindTurnTokens(observer, speaker, listener, target, baseTokens)`):**
  - Uses `EpistemicReference.BuildTokens(observer, actor, prefix)` per turn so **observer A** (Mom) refers to Marcus by name while **observer B** (newly met Trader) refers to Marcus as `"your friend"` / `"that guy"` — using the exact same `Dialogue` pool across 2 to 6 actors.

### 3.3 World-Perspective Patience Cutoff & Living Hooks (`F2`–`F3`)
- **`PsychopatzConvoAtmosphere` Patience Lifecycle (0 Save Bytes, On-Submit Only):**
  - Initialize `session.patience = Atmosphere.NewPatience(actor, context)` on conversation open (`PsychopatzConversationSession` & PH session init).
  - Advance `Atmosphere.TickTurn(session.patience, actor, context, { isRepeat = ... })` on player turns.
  - **When `level == "low"`:** Append/surface the single grounded wrap-up cue (`wrapCue`) once (*"Look, I'm soaking wet out here - make the next one quick."*).
  - **When `level == "exhausted"` (`current <= 0`):**
    - **Routine small talk** (`GREET`, `QUESTION` small talk like `WEATHER`/`WHATS_UP`/`GOSSIP`/`ABOUT_YOU`, `JOKE`, `FLIRT`, `COMPLIMENT`, `BRAG`, `SWEAR_VENT`) is **politely declined / wrapped up** via pure-data pool `social.patience.exhausted` (keyed by `injured`, `raining`, `snowing`/`cold`, `role = "guard"`, `voiceRegister = "rough"`, `bondClass = "lover"|"family"`, `channel = "radio"`) and signals graceful session close (`closeConversation = true` on non-urgent small talk).
    - **Urgent / gameplay-critical turns ALWAYS bypass exhaustion:** companion commands (`FOLLOW`, `STAY`, `HOLD_FIRE`, `GUARD`, `CAMP`, `DEPOSIT_STORAGE`, etc.), medical aid / healing / bandages, active trade / haggle / rendezvous, threats / combat / surrender, and explicit apologies / farewells are NEVER blocked by small-talk exhaustion!
- **`PsychopatzConvoHooks` Opening & Landing Nudges:**
  - Query `ConvoHooks.Collect(actor, context, { playerKey = ... })` lazily on open (capped at `<= 2` hooks), deduplicate via `RepeatHistory` (`maxUses = 1` per hook `id`), and surface the top unseen hook as a grounded opening cue or 1st-person landing follow-up chip.

### 3.4 Unified Beat-to-Conversation Bridge & Spatial Callout Continuity (`F5`)
- **Core Self-Registering `EventBeatRegistry` (`psychopatzCore/.../ConvoEngine/EventBeatRegistry.lua`, `PC_Registry`-backed):**
  - Lets `ProjectHoomans`, `DynamicTrading`, and future mods drop in declarative event beats consuming `PC_EngineSignals` (`WEATHER_PERIOD`, `ELECTRICITY_CHANGED`, `HOUSE_ALARM`, `COMBAT_SPATIAL_CONTACT`, etc.) without locking beat registration inside `ProjectHoomans`.
  - Existing PH `Beats/PNC_SemanticBeats_*.lua` world sensors stay clean and modular while registering through / bridging cleanly onto Core `EventBeatRegistry` (zero duplicate parallel beat runners).
- **Beat -> `WorkingMemory` & `PsychopatzCore.Gossip` Continuity (0 Save Bytes for RAM WorkingMemory):**
  - When `SpeechTransport.Deliver` or `CombatTargetCallouts` delivers an overhead beat or directional callout (e.g., `"Heads up - 2 walkers to your left!"`, door breach, house alarm), stamp `{ lastTopic, lastLocation, lastThreatBearing, lastThreatCount, lastSpeakerID, eventType }` into the shared RAM-only `WorkingMemory` so pressing `/` seconds later and asking `"where?"`, `"how many?"`, or `"what was that?"` answers directly from that overhead callout instead of `ASK_CLARIFICATION`.
  - Significant world/combat beats (horde spotted, house alarm, door breach, ally rescued/injured/killed) also emit one compact fact into `PsychopatzCore.Gossip` / `WorldKnowledge` so camp circles and `DynamicTrading` caravans naturally reference it later.
- **Relational Turn-2 Beat Responders & Single Blocking Authority:**
  - Switch `DialogueBeats.BuildDynamicResponderResolver` (`PNC_SemanticDialogueBeats_Environment_Threads.lua`) from naive closest-tile `dSq` selection onto Core `ConversationFloor` (1 Primary + 0-1 Bystander 1-hop cap, honoring bonds/personality/roles).
  - Keep Server `ConversationFloor` + `DialogueBeats` as the sole semantic/cooldown arbiter, `SocialFlavorClient` strictly as presentation/TTS floor (never silently dropping urgent server-admitted callouts), and audible-radius checks anchored cleanly on the player bubble (zero per-line Java doorway/building scans).
- **Player-Relative Directional Bearings (`< 0.002 ms`, Zero Lag):**
  - In `PNC_SemanticCombatTargetCallouts_Context.lua` (`resolveRelativeBearing`), when an NPC is warning the player directly (`addressee == player`), compute relative sector (`to your left`, `to your right`, `right behind you`, `ahead`) from the **player's** forward vector (`player:getForwardDirection()`) via 2D dot/cross math against `(tx - px, ty - py)` — zero Java tile/LOS lookups, zero allocations, gated by the existing 5s callout cooldown.
- **Zero Inline Lua Strings in `Beats/` & `convo_sandbox --beat` Probe:**
  - Move the remaining inline English strings in `PNC_SemanticBeats_MedicalRescue.lua` (`no_rags_curtain`, `scavenge_open`, etc.) into pure-data Lua `Dialogue` pools (`DialogueQualityAudit` clean).
  - Add `--beat spatial_contact|door_breach|house_alarm` to `convo_sandbox.py` / `sandbox_worker.lua` so the full emergent Beat -> `WorkingMemory` -> NLP follow-up loop is deterministically testable offline.

---

## 4. Non-Negotiable Quality & Performance Invariants
- **Zero Split Systems & Zero Breaking Schema Bumps:** Keep `IR v1`, `Dialogue v1`, `0` extra persisted ModData bytes, pure-data Lua `Dialogue` only (`0` `.convo` files), pure ASCII (`-`), 1993 Knox Country voice.
- **Kahlua2 & Build 42 SP/MP Parity:** `PC_Util.sort` / `PNC.Core.Sort` with static comparators, zero `OnTick` polling, zero per-turn Java re-queries per group member (1 shared player/world context snapshot per submit), `<= 350 LOC` cohesive modules, zero temporary files under `Contents/mods/**/media/`.
- **Cross-Mod Non-Regression:** `psychopatzCore` (`social_conversation` + `--tier 0`), `ProjectHoomans` (`semantics_convo_engine`, `animation_choreography`, `mp_server_file_guard`, `--tier 0`), `DynamicTrading` (`dt_standalone` `PNC == nil` + `dt_expanded`), `convo_sandbox` strict gates (`--audit-lexicon all`, `--eval-nlu --repo all`, `--audit-all --audit-ui --audit-affordances --strict`), and `pz_verify.py --kahlua --severity WARNING` (`0` errors/warnings).
