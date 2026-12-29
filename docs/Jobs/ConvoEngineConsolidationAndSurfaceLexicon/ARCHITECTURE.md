# Architecture: ConvoEngine Consolidation, Input-Catalog Collapse & Core SurfaceLexicon

## 1. Parent Objective
Stop layer bloat and eliminate redundant fixes by converging `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading` onto **one** narrow, non-redundant 4-stage conversational pipeline before expanding further:
1. **Stabilize & Close `C1`–`C3` Audit Blockers + Data-Driven Core Fallback (`S1`):**
   - Fix all 7 verified post-`C3` blockers (`Beats_Pump.lua` array-vs-hash bug silencing all 40 world/combat beats, `SocialIntents_EN` exact-match/normalization bugs causing 9 eval failures, `convo_working_memory_and_perf_test`, `mp_server_file_guard`, `PH_ShortcutProviders` headless load, `TopicRegistry_Shortcuts.lua` `531 -> <= 350 LOC` split).
   - Wire Core's already-built `C2` coherency primitives (`WorkingMemory` QUD stack, `MicroPlanner` 2-part lead-in + contradiction guard, `ConvoLifecycle`, `social.clarify.disambiguate` / `social.clarify.ood`, and a **single data-driven Core `(intent, subject) -> poolID` default router** inside `LocalResponse_Resolve.lua` / `LocalResponse_Questions.lua`) so any new Core intent (`ROLE_INQUIRY`, `EMOTION_STATE`, `WORLD_EVENT`, `HUMOR`, `PLANNING`, `REPAIR`, `COMFORT`) automatically resolves in ProjectHoomans & DynamicTrading with **zero** future PH `if/elseif` edits.
2. **Collapse 91 Handwritten `SemanticCatalog` Files -> Compiled Lexicons & Datasets (`S2`):**
   - Replace repetitive manual Lua concept/synonym lists in `ProjectHoomans/42.23/media/lua/shared/PNC/ConvoEngine/SemanticCatalog/` (`Concepts_*.lua` and repetitive phrase-only pattern files) with compact, self-registering compiled JSON lexicons (`compile_lexicon.py`) and compiled intent datasets (`compile_intent_dataset.py`).
   - Enforce strict separation: `LexiconRegistry` handles **word/entity tagging only**, `IntentClassifier` + `VerbFrameParser` handle **intent & slot extraction** — no more annotators inventing parallel intent classifiers (`HumanLexiconAnnotator` stops doing broken `.exact` lookups and delegates sentence intents cleanly to `IntentClassifier`).
   - Delete superseded `SemanticCatalog` Lua files only after `--eval-nlu --repo all` proves **100% parity (0 regressions, 0 OOD false positives)**.
3. **Core `SurfaceLexicon` & Compositional Output Migration (`S3`):**
   - Promote `ProjectHoomans/.../ConvoEngine/Lexicon.lua` (`0` registered packs today) into `PsychopatzCore/ConvoEngine/SurfaceLexicon.lua` (deleting the PH copy or leaving a thin 10-line delegator while migrating callers).
   - Wire `{lex.*}` expansion directly into `Dialogue` rendering (`Dialogue_Select.lua` / `TextBinding.lua`) with **tone-locked expansion** (every `{lex.*}` slot in one line reads the same `voiceRegister` + `feelingFamily`) and O(1) per-actor anti-repeat LRU.
   - Extend `compile_lexicon.py` to compile `tools/nlp_datasets/lexicons/surface/*.json` into self-registering `common/media/lua/shared/PsychopatzCore/Definitions/SurfaceLexicons/*.lua` packs (enforcing `<= 3` `{lex.*}` slots per sentence, pure ASCII `-`, and Kahlua2 600-entry auto-sharding).
   - Migrate high-repetition output pools (orders/acks, refusals, weather/rooms, combat callouts, needs/status, trader trade/haggle/operations, routine greetings/farewells) into compact compositional templates backed by `SurfaceLexicon` — while **keeping signature dramatic/humor/story beats hand-authored** so NPCs never sound like Mad-Libs.
4. **Combinatorial Grammar Audit & RAM/Kahlua2 Gate (`S4`):**
   - Extend `DialogueQualityAudit` and `convo_sandbox.py --audit-all --strict` to sample/validate expanded `{lex.*}` combinations (catching broken articles like `"a idiot"`, double spaces, tone leaks, or unexpanded `{lex.*}` tokens), verify `lua5.1` RAM footprint stays lean, and pass all cross-repo gates.

---

## 2. Clean 4-Stage Target Pipeline (Zero Split Systems)

```text
  [ STAGE 1: INPUT UNDERSTANDING (psychopatzCore) ]
   Normalizer -> LexiconRegistry (word/entity tagging ONLY; compiled JSON -> Lua)
              -> IntentClassifier (exact + TF-IDF datasets; SocialIntents + Companion + Trader)
                 + Slot/Command Extractor (VerbFrame + minimal structural patterns)
              -> WorkingMemory (coreference + 2-slot QUD + 90s recent beat)

  [ STAGE 2: POLICY & DATA-DRIVEN ROUTING (Core Default + Thin Mod Hooks) ]
   • Gameplay/world queries (orders, inventory, wounds, whereabouts, trade) -> mod domain hook
   • All conversational/social/world intents -> ONE Core data-driven (intent, subject) -> poolID map
     (zero 77-file PH if/elseif mirror for every new Core social intent!)

  [ STAGE 3: STATE & MULTI-ACTOR COORDINATION (psychopatzCore) ]
   • ConversationFloor (2-6 actors: 1 Primary + 0-1 Bystander 1-hop cap)
   • ConvoLifecycle (Opening priority + Farewell + RepeatHistory.RecordVisit)
   • TopicRegistry.ProjectShortcuts (self-registering static + dynamic shortcuts & nested hubs)
   • ConvoAtmosphere (worldEra + exhausted-patience small-talk cutoff)

  [ STAGE 4: COMPOSITIONAL OUTPUT REALIZATION (psychopatzCore) ]
   • Pure-data Dialogue pools (signature beats authored; repetitive beats compact templates)
   • Core SurfaceLexicon ({lex.*} tone-locked expansion, <= 3 slots/line, O(1) anti-repeat)
   • MicroPlanner (max 1 brief tone-locked lead-in + 1 grounded core + Contradiction Guard)
```

---

## 3. Non-Negotiable Quality, Performance & Safety Invariants
- **Zero Breaking Schema Bumps:** Keep `PsychopatzSemanticIR v1`, `Dialogue v1`, `TopicRegistry v1`, `0` extra ModData save bytes, pure-data Lua only (`0` `.convo` files), pure ASCII (`-`), 1993 Knox Country voice.
- **No Mad-Libs Output:** Hard cap `<= 3` `{lex.*}` tokens per template line, tone-locked to `voiceRegister` + `feelingFamily`; keep jokes, grief callbacks, romance confessions, and multi-beat `DialogueStories` hand-authored.
- **Kahlua2 & SP/MP Parity:** `PC_Util.sort` / `PNC.Core.Sort` with static comparators, zero `OnTick` polling, zero hot-path allocations/closures, `PC_RuntimeRole` & `PC_Players`, `<= 350 LOC` cohesive modules, zero temporary files under `Contents/mods/**/media/`.
- **Hard Safety & Quality Gates:** `hate_speech => mirrorable == false`, `0` OOD false positives, `0` strict `convo_sandbox` audit findings, `0` Kahlua2 warnings (`pz_verify.py --kahlua --severity WARNING`), and `100%` pass on all Core, ProjectHoomans, and DynamicTrading (`dt_standalone` + `dt_expanded`) test suites.
