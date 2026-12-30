# Roadmap: Reusable Lexicon Framework, Compiler & English Profanity/Insult NLU (`L1`–`L4`)

## Parent Objective
Deliver a reusable, compiler-driven **Lexicon & Closed-Primitive Knowledge Framework** in `psychopatzCore` with **English Profanity, Survival Insults & Hate Speech** as Pack #1, full personality-driven anti-formulaic mirroring across `psychopatzCore` -> `ProjectHoomans` (+ `DynamicTrading` parity), and live inspection inside `convo_sandbox` (CLI + GUI + `DialogueQualityAudit`).

## Non-Goals
- English (`EN`) only for Phase 1 (keep `lang = "EN"` schema field ready for future languages without authoring non-EN packs yet).
- No breaking `IR` (`v1`), `Dialogue` (`v1`), or ModData save schema version bumps (`0` extra persisted bytes).
- No `.convo` files, no new parallel NLU/dialogue engines, and no `OnTick` polling.
- Never mirror hate-speech slurs back in NPC replies (`mirrorable = false` hard invariant).
- No remote Git push, Workshop publication, or native Project Zomboid launch.

---

## Phase `L1` — Generic Lexicon Framework, Compiler & `convo_sandbox` CLI Inspection (`psychopatzCore`)
**Owned Repo:** `/home/psychopatz/Zomboid/Workshop/psychopatzCore`
1. **Generic Core Runtime (`LexiconRegistry.lua`):**
   - Add `42.23/media/lua/shared/PsychopatzCore/ConvoEngine/Social/LexiconRegistry.lua` (`PC_Registry`-backed, `RegisterPack`, `LookupToken`, `MatchTokens` with longest-match + exception guard, `GetAliasesByFilter`, and `Audit(domain)` enforcing closed primitives, ASCII canonicals, `hate_speech => mirrorable == false`, and zero alias conflicts).
   - Register additive `Dialogue` condition fields (`insultForm`, `insultKind`, `insultSeverity`, `insultMirrorable`) via `Dialogue.RegisterKnownWhenKeys`.
2. **Deterministic Lexicon Compiler (`tools/compile_lexicon.py`):**
   - Reads `tools/nlp_datasets/lexicons/<domain>_en.json` and emits byte-identical, Kahlua2-safe Lua under `common/media/lua/shared/PsychopatzCore/Definitions/Lexicons/<Domain>Lexicon_EN.lua`.
   - Includes `--import-dsojevic` helper reading `tools/nlp_datasets/lexicons/upstream/dsojevic_en.json` (MIT, 434 entries / 809 match variants / 40 exception lists) and merging cleanly with curated 1993 Knox Country survival insults (with explicit `form`, `kind`, `severity`, `mirrorable`).
   - Built-in **Scunthorpe & Normal-Chat Collision Gate:** checks every alias against `eval_suites/*.json`, `ProjectHoomans/tools/nlp_datasets/en/companion_intents.json`, and PZ survival words (`grass`, `glass`, `pass`, `shell`, `basement`, `dam`, `cock the gun`, `shotgun`, `class`, `assume`, `assist`, `scrap`), failing non-zero on any collision.
3. **`convo_sandbox` CLI & Worker Inspection Hooks:**
   - Wire `AUDIT_LEXICON` and `INSPECT_LEXICON` RPC commands in `tools/convo_sandbox/sandbox_worker.lua`.
   - Add `--audit-lexicon [domain|all]` and `--inspect-lexicon <word>` flags to `tools/convo_sandbox/convo_sandbox.py`, and append `lex=(canonical|form|kind|severity|mirror=...)` to `--say` / REPL `[trace]` output when a lexicon match fires.

**Acceptance Gate `L1`:**
- `compile_lexicon.py --all --check` passes with `0` collisions and byte-identical round-trip.
- Add `psychopatzCore/tests/domains/social_conversation/lexicon_framework_and_profanity_test.lua` verifying `LexiconRegistry` O(1) lookup, exception guards, `Audit()` rejection of `hate_speech` with `mirrorable=true`, and alias conflict detection.
- `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py --domain social_conversation && python3 tests/run_tests.py --tier 0` + `pz_verify.py --kahlua --severity WARNING` PASS.
- Local commit on `psychopatzCore` `main`.

---

## Phase `L2` — English Profanity Pack, 7-Context Pragmatic NLU Router & Social Acts (`psychopatzCore`)
**Owned Repo:** `/home/psychopatz/Zomboid/Workshop/psychopatzCore`
1. **Curate & Compile `profanity_en.json` -> `ProfanityLexicon_EN.lua`:**
   - Combine curated 1993 Knox Country survival insults (`intelligence`: `idiot`, `moron`, `dumb`, `fool`, `dumbass`; `competence`: `useless`, `worthless`, `deadweight`, `loser`, `pathetic`; `character`: `coward`, `liar`, `snake`, `rat`, `selfish`, `bastard`, `scumbag`, `jerk`; `trade`: `crook`, `scammer`, `thief`, `ripoff`, `greedy`; `sanity`: `crazy`, `psycho`, `insane`, `freak`; `vulgar`: `asshole`, `bitch`, `dickhead`, `prick`, `fuckface`, `motherfucker`, `piece of shit`, `son of a bitch`) + MIT `dsojevic_en.json` (with `racial`/`lgbtq`/`religious` strictly marked `kind = "hate_speech", severity = "severe", mirrorable = false`, and all `exceptions` preserved).
2. **Pragmatic 7-Context Router in `PsychopatzSocialNLU.lua`:**
   - Populate `INSULT_NOUN`, `INSULT_ADJ`, `INSULT_PHRASE`, `PROFANITY_EXPLETIVE`, `HATE_SPEECH_TERM` concepts from `LexiconRegistry` on `SocialNLU.Register()`.
   - Capture `$capture.insult.text` on directed insults (`"you are an idiot"`, `"you're pathetic"`, `"you fucking coward"`, bare `"dumbass"`, etc.), normalizing to canonical `insultTerm`, `insultForm`, `insultKind`, `insultSeverity`, `insultMirrorable`.
   - Route all 7 pragmatic contexts cleanly:
     1. `HATE_SPEECH` (directed slur, `mirrorable = false`)
     2. `INSULT` (directed insult with captured metadata)
     3. `HOSTILE_REMARK` (directed dismissals: `"shut up"`, `"fuck off"`, `"go to hell"`)
     4. `SWEAR_VENT` (bare venting/exclamations: `"fuck"`, `"shit"`, `"damn it"`, `"what the fuck"`, `"holy shit"`, **`directed = false`, 0 penalty**)
     5. `COMPLAIN` (`"fuck this rain"`, `"fuck these zombies"`, `"this goddamn cold"`, `worldDirected = true`, 0 penalty, captures `{slot.complaint_target}`)
     6. `SELF_REFLECTION` (`"i'm an idiot"`, `"i'm fucking useless"`, `selfDirected = true`, 0 penalty, captures `{slot.insult_term}`)
     7. Positive/negated profanity (`"you're not an idiot"`, `"you aren't useless"` -> `COMPLIMENT`/`COMFORT`; `"thank fuck"` -> `THANK`; `"you're fucking awesome"` -> `COMPLIMENT`; `"hell yeah"` -> `AGREE`) + profane-intensifier stripping on normal commands (`"follow me goddamn it"` -> `FOLLOW` + `playerTone = "rough"`).
3. **SocialActRegistry & Feeling Updates:**
   - Register `SWEAR_VENT` (`directed = false`, `0` deltas) and `HATE_SPEECH` (`approvalDelta = -14`, `respectDelta = -10`, `escalationThreshold = 1`) in `SocialActRegistry.lua`.
   - Scale `INSULT` feeling intensity in `PsychopatzFeeling.lua` (`mild` vs `moderate` vs `severe`) and add `HATE_SPEECH` (`disgust`/`angry` strong) and `SWEAR_VENT` (neutral/calm/empathetic).

**Acceptance Gate `L2`:**
- Real Lua tests covering all 7 pragmatic contexts, obfuscations (`f*ck`, `@sshole`, `id10t`), Scunthorpe survival words (`"grass"`, `"cock the gun"`, `"pass me the bandage"`), and `hate_speech` `mirrorable = false`.
- `python3 tests/run_tests.py --domain social_conversation && python3 tests/run_tests.py --tier 0` + `pz_verify.py --kahlua --severity WARNING` PASS.
- Local commit on `psychopatzCore` `main`.

---

## Phase `L3` — Anti-Formulaic Mirrored Dialogue, Cross-Mod Wiring & `DialogueQualityAudit` Matrix (`psychopatzCore` -> `ProjectHoomans`)
1. **Core Pure-Data `Dialogue` Pools (`psychopatzCore`):**
   - Author/upgrade `social.act.insult`, `social.act.hate_speech`, `social.act.swear_vent`, `social.act.complain`, and `social.act.self_reflection` (pure ASCII `-`, 1993 Knox Country voice).
   - Mix **2-3 mirrored lines + 3-4 non-mirrored lines inside the same variant** (never adding `requiresTokens` on a separate higher-scoring variant!) so mirroring lands ~35-45% naturally on Hit 1, respects `insultForm` (`noun` vs `adj` vs `phrase`), answers `insultKind` (`trade`, `character`, `competence`, `intelligence`, `sanity`, `vulgar`), respects personality/bond/feeling (`rough`/bandit claps back, sibling banters on mild, spouse reacts with hurt, afraid recoils, Hit 2+ drops mirroring completely), and **never** echoes `hate_speech`.
   - Forward `insultForm`, `insultKind`, `insultSeverity`, `insultMirrorable`, and guarded `tokens["slot.insult_term"]` in `PsychopatzActorSocialServer.lua`.
   - Extend `DialogueQualityAudit_Matrix.lua` with the 4 canonical primitive probes (`idiot`, `useless`, `piece of shit`, synthetic `hate_speech`) asserting `0` unexpanded `{slot.*}`, `0` broken English (`"a idiot"`, `"an coward"`, `"the useless here"`), `0` slur echo, and distinct persona reactions across all 8 personas.
2. **`ProjectHoomans` Wiring & Dialogue Extensions:**
   - Forward `insultForm`, `insultKind`, `insultSeverity`, `insultMirrorable`, `slot.insult_term` (only when `mirrorable == true`, `hostilityCount < 1`, and `not lastMirroredTurn`), and `slot.complaint_target` in `LocalResponse_SelectorContext.lua` + `LocalResponse_Resolve.lua` + RAM-only `lastMirroredTurn` session guard.
   - Route `SWEAR_VENT` (`SOCIAL_ACKNOWLEDGED`, `0` server penalty) and `HATE_SPEECH` (`HOSTILE_REMARK_RECEIVED`, instant cutoff + `-14` approval) cleanly through `Policy_IntentBranch.lua`, `Input_Actions_Core.lua`, `PNC_ClientRequests_Semantic.lua`, and `PNC_ServerSemanticSocialInteractionCommandHandler*.lua`, scaling `INSULT` deltas by `insultSeverity`.
   - Enrich `conflict_and_reactions.lua` with PH role/bond/feeling variants for `semantic.hostile_remark`, `social.act.insult`, `social.act.swear_vent`, and `social.act.hate_speech`.

**Acceptance Gate `L3`:**
- Real non-mocked tests in both `psychopatzCore` and `ProjectHoomans` proving grammatical noun/adj mirroring, `lastMirroredTurn` anti-repeat, `0` penalty on `SWEAR_VENT` / `COMPLAIN` / `SELF_REFLECTION`, severity-scaled `INSULT` approval deltas, instant cutoff + zero slur echo on `HATE_SPEECH`, and `mp_server_file_guard` PASS.
- Local commits in dependency order (`psychopatzCore` -> `ProjectHoomans`).

---

## Phase `L4` — `convo_sandbox` GUI Lexicon Inspector, Golden Eval Suite & Cross-Repo Closure (`psychopatzCore` · `ProjectHoomans` · `DynamicTrading`)
1. **Golden Held-Out Eval Suite (`psychopatzCore/tools/convo_sandbox/eval_suites/profanity_and_insults.json`):**
   - Covers all 7 pragmatic contexts, minimal pairs (`"fuck you"` vs `"fuck"` vs `"fuck this rain"` vs `"thank fuck"`), negated insults (`"you're not an idiot"`), profane commands (`"follow me goddamn it"`), Scunthorpe survival words (`"grass"`, `"cock the gun"`, `"pass me the bandage"`), and `hate_speech` cutoff.
2. **Compact Lexicon Inspector Tab in `convo_sandbox_gui.py`:**
   - Add a clean **Lexicons** tab inside `convo_sandbox_gui.py` (domain/kind/severity/mirrorable filters, searchable table of compiled entries, and a live test bar showing token match, pragmatic frame, `{slot.insult_term}`, and NPC reply).
3. **Full Cross-Repo Verification & Doc Closure:**
   - `psychopatzCore`: `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py --suite all`, `compile_lexicon.py --all --check`, `convo_sandbox.py --audit-lexicon all`, `convo_sandbox.py --eval-nlu --suite profanity`, `convo_sandbox.py --audit-all --audit-ui --audit-affordances --strict`.
   - `ProjectHoomans`: `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py --domain semantics_convo_engine --domain animation_choreography && python3 tests/run_tests.py --case mp_server_file_guard && python3 tests/run_tests.py --tier 0`.
   - `DynamicTrading`: `python3 tests/run_tests.py --suite all --profile dt_standalone` and `--profile dt_expanded` (0 regressions).
   - `pz_verify.py --kahlua --severity WARNING` (`0` errors/warnings across all touched Lua files) and `git diff --check` clean across all 3 repos.
   - Update `PROGRESS.md` to **`READY FOR USER LIVE TEST`**.

---

## Phase `L5` — Post-`L4` Audit Wiring, Regression & Modularity Closure (`psychopatzCore` -> `ProjectHoomans`)
Close all 6 verified gaps uncovered by post-`L4` live auditing:
1. **`psychopatzCore` (`L5-Core`):**
   - Set `subject = "RECIPIENT"` on directed acts (`INSULT`, `HATE_SPEECH`, `HOSTILE_REMARK`, `THREATEN`, `MOCK`) inside `ProfanityPragmatics.lua` so `semantics_convo_engine_india_test.lua:1189` passes.
   - Pass `options` as the 3rd arg to `Pragmatics.AnnotateResult(text, chosen, options)` in `PsychopatzSemanticParser_Pipeline.lua:109` (and any second call site in the pipeline) so `PragmaticCoherency.ResolveCoreference(roles, options.workingMemory)` receives live working memory.
   - Split `ProfanityPragmatics.lua` (`613` LOC) and `LexiconRegistry.lua` (`589` LOC) into cohesive `<= 350` LOC modules while keeping public require paths and APIs 100% intact.
   - Add pure-data `Dialogue` variants for `COMPLAIN` (`{slot.complaint_target}` + `realityMismatch = "no_rain"|"no_snow"|"no_zombies"`), `PROTEST` (`"don't call me an idiot"`), `REPORTED` (`"he called you a crook"`), and `THIRD_PARTY` (`"he's an idiot"`), plus `repairGuarded` apology callbacks.
2. **`ProjectHoomans` (`L5-Hoomans`):**
   - Wire `COMPLAIN` (`social.act.complain` + `slot.complaint_target`), `INFORM:THIRD_PARTY`, `PROTEST`, and `REPORTED`/`HYPOTHETICAL` in `LocalResponse_Resolve.lua` (zero `"Understood."` fallthrough) and invoke `PragmaticCoherency.GroundContext` + `EvaluateRepairMomentum` before `catalogResponse`.
   - Fix `lastMirroredTurn` in `LocalResponse_Resolve.lua:630` to inspect `resp.text or resp.fallback`.
   - Forward `insultSeverity` from `Input_Actions_Social.lua` -> `Client.RequestSemanticSocialInteraction` -> `PNC_ServerSemanticSocialInteractionCommandHandler_ApplySocialEvent.lua`; apply real severity-scaled `INSULT` deltas (`mild -3`, `moderate -6`, `severe -10`) and `HATE_SPEECH` (`-14` approval + immediate `fed_up`/cutoff) on PH server.
3. **Mandatory Verification (`L5`):**
   - Live `convo_sandbox.py --say` proves grounded non-`"Understood."` replies for `"fuck this rain"`, `"he's an idiot"`, `"he called you a crook"`, `"don't call me an idiot"`, and `realityMismatch` (`"fuck this rain"` when sunny).
   - `ProjectHoomans` `--case semantic_social`, `--case profanity_lexicon_routing`, `--case mp_server_file_guard`, `psychopatzCore` `--domain social_conversation`, `DynamicTrading` `dt_standalone` + `dt_expanded`, `compile_lexicon.py --all --check`, `convo_sandbox.py --audit-lexicon all --eval-nlu --repo all --audit-ui --audit-affordances --strict`, and `pz_verify.py --kahlua --severity WARNING` all PASS.

---

## Phase `L6` — Self-Registering Foundation Generalization, Compact/Sharded Compiler & 1993 Knox Curation (`psychopatzCore` Primary)
Generalize the lexicon & pragmatic foundation so future domains (`compliment_features`, `survival_slang`, modder packs, future languages) drop in with zero Core edits, and optimize Kahlua2 RAM/constant-pool headroom before retiring legacy handwritten convos:
1. **`LexiconRegistry.RegisterDomain(domainID, schema)` (`psychopatzCore`):**
   - Replace private hardcoded `DOMAIN_KINDS` / `VALID_FORMS` / `VALID_SEVERITIES` inside `LexiconRegistry.lua` with declarative `RegisterDomain(domainID, { owner, whenKeys, forms, kinds, severities, forbidMirrorKinds })` (auto-registering `whenKeys` onto `Dialogue.RegisterKnownWhenKeys`, and enforcing `forbidMirrorKinds` such as `{ hate_speech = true }` in both `RegisterPack` and `Audit()`).
2. **`PsychopatzSemanticParser.RegisterPragmaticAnnotator(id, fn, opts)` (`psychopatzCore`):**
   - Replace hardcoded `require(".../ProfanityPragmatics")` inside `PsychopatzSemanticParser_Pipeline.lua` with an ordered (`priority_desc`, `PC_Util.sort` static comparator) self-registering annotator registry passing `(text, result, options)`.
   - Have `ProfanityPragmatics.lua` self-register as `"core.profanity"` (`priority = 80`) on load.
3. **Self-Registering `Definitions/Lexicons/LoadBuiltins.lua` (`psychopatzCore`):**
   - Add a thin `LoadBuiltins.lua` helper for headless `lua5.1` tests while live Project Zomboid remains 100% drop-in self-registering.
4. **Schema-Driven, Compact, Auto-Sharded `compile_lexicon.py` + 1993 Knox Curation (`psychopatzCore`):**
   - Read domain `enums` (`form`, `kind`, `severity`), `whenKeys`, and `forbidMirrorKinds` from each JSON header (`schemaVersion = 1`) so new lexicon domains compile with zero Python edits.
   - Emit compact Lua: omit empty `exceptions = {}` and default `mirrorable = false` (cutting runtime RAM ~40-45% and table allocations on boot), and auto-shard into `<Domain>Lexicon_EN_01.lua`, `_02.lua` whenever a lexicon exceeds `600` entries (protecting Kahlua2's 65,535-constant limit).
   - Add a 1993 Knox Country curation filter (`exclude_tags` / `drop_modern_shock`) pruning modern internet-meme/porn-site noise (`1m1j`, `2g1c`, `bangbros`, `bellesa`, `alabama hot pocket`, `ballcuzi`, etc.) from `profanity_en.json` while keeping 100% of real profanity, survival insults, and hate speech.
5. **Multi-Domain Extensibility Proof & Cross-Repo Gates:**
   - Add a unit test registering a synthetic second domain (`compliment_features`) + custom pragmatic annotator proving zero Core edits are required and `LexiconRegistry.Audit("compliment_features")` + `convo_sandbox --audit-lexicon all` pass cleanly.
   - Verify `compile_lexicon.py --all --check`, `convo_sandbox.py --audit-lexicon all`, `convo_sandbox.py --eval-nlu --repo all` (`72/72`), `psychopatzCore` `social_conversation` + `--tier 0`, `ProjectHoomans` `profanity_lexicon_routing` + `semantic_social` + `mp_server_file_guard`, `DynamicTrading` `dt_standalone` + `dt_expanded`, `pz_verify.py --kahlua --severity WARNING`, and `git diff --check`.
