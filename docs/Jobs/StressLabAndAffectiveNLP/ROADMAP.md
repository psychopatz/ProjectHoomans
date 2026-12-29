# Roadmap: EN Offline Stress Lab, Affective Fallback & Dataset Distillation (`K6-0`–`K6-4`)

## Parent Objective
Harden the English (`EN`) conversational pipeline across `psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading` with a 6-mode deterministic Offline Stress Lab, permissive open-dataset Affective Fallback (MIT VADER + Apache-2.0 GoEmotions), compact Survival Affordances, EN indirect-speech normalization, and collision-checked EN synonym expansion—keeping `< 2 ms/turn`, flat RAM (`<= 1.6 MB` boot, `<= 20 KB` soak drift), `0` ModData save bytes, and `100%` 1993 Knox Country voice.

## Non-Goals
- **EN-Only First:** Do NOT add Tagalog (`TL`) or non-EN dataset extraction/mining in this job (preserve `lang = "EN"` extension keys cleanly).
- Do NOT dump raw multi-MB corpora (`ConceptNet 5.5`) or NC-SA text (`DailyDialog`) into shipping Lua files.
- No breaking `IR` (`v1`), `Dialogue` (`v1`), `TopicRegistry` (`v1`), or ModData save schema bumps.
- No `.convo` files, no `OnTick` polling, no Mad-Libs (`<= 3` `{lex.*}` slots/line), no remote Git push, no Workshop upload, no native PZ launch.

---

## Phase `K6-0` — Close 3 Verified Post-`K5` Live Edge Cases & Add EN Indirect-Speech Wrappers (`psychopatzCore` -> `ProjectHoomans`)

1. **Close 3 Live Edge Cases Spotted in Post-`K5` Probes:**
   - **Negated Fire Promotion (`DialogueStateReranker.lua` / `Parser_Pipeline.lua`):** Ensure `"hey there, don't shoot, i'm friendly"` promotes cleanly to `HOLD_FIRE` / `CEASEFIRE` (never `ATTACK(35%) -> OOD`).
   - **Beat Threat Bridge & Grounded Unarmed/Unknown Fallbacks (`ConvoFactsRegistry.lua`, `TurnPipeline.lua`, `PHFactProviders.lua`):** Bridge `wm.recentBeat` (`threatCount`, `bearing`) into `core.perception_threat` when live `threatSnapshot` isn't explicitly passed, and add grounded unarmed/unknown fallbacks for `AMMO_CHECK` and `TACTICAL_ASSESS` (never `"Hard to say right now."`).
   - **Vehicle Boarding Precedence (`Parser_Pipeline.lua` / `DialogueStateReranker.lua`):** Ensure `"forget the deadheads, get in the car"` resolves to `BOARD_VEHICLE` ahead of `FETCH`.
2. **EN Indirect-Speech & Litotes Normalization (`PsychopatzSemanticEnglishNLP.lua`):**
   - Add `~60–80` pure-data EN indirect-request prefix strippers (`"any chance you could ..."`, `"mind <verb>ing ..."`, `"would you please ..."`, `"could you maybe ..."`, `"do you think you could ..."`) + litotes markers (`"not bad"` / `"not terrible"` -> positive, `"not great"` -> negative), stamping `normalized.indirectRequest = true` while preserving `rawText`.
3. **Acceptance Gate `K6-0`:**
   - Live `convo_sandbox.py --say` proves all 3 edge cases + polite indirect requests (*"Any chance you could wait here?"*, *"Mind watching the door?"*, *"Not a bad shot"*) resolve cleanly.
   - `301/301` `--eval-nlu --repo all --strict`, `6/6` `--eval-roleplay`, Core/PH/DT suites PASS, `pz_verify.py --kahlua --severity WARNING` = `0`; local commits (`psychopatzCore` -> `ProjectHoomans`).

---

## Phase `K6-1` — Build the 6-Mode EN Offline Stress Lab (`psychopatzCore/tools/convo_sandbox/`)

1. **Fetch & Commit CC-BY 3.0 CLINC150 OOS Test Corpus (Offline Harness Input Only):**
   - Save `1,000` real English OOS test queries to `psychopatzCore/tools/nlp_datasets/lexicons/upstream/clinc150_oos.json` alongside `LICENSE_clinc150_CCBY3.txt` (verified pure UTF-8/ASCII JSON, never loaded into PZ mod runtime).
2. **Add `tools/convo_sandbox/stress_lab.py` (Modular Helper) & Wire 6 CLI Flags Into `convo_sandbox.py`:**
   - **`--stress-fuzz --seed 42`:** Generates `2,000+` mutated turns from golden eval cases (typos, dropped apostrophes, elongation `"pleeease"`, casual prefixes `"yo man, ..."`, ALL-CAPS, random 2-clause splices); prints per-stage failure attribution (`PatternMatcher` / `VerbFrameParser` / `IntentClassifier` / `LexiconRegistry` / `Policy`); asserts `>= 94%` intent stability and `0` false `INSULT`/`ATTACK`.
   - **`--stress-ood`:** Runs all `1,000` CLINC150 OOS queries through `sandbox_worker.lua` (`TurnPipeline`); prints per-stage false-positive breakdown; asserts **`< 1.5%` OOD false positives** and **`0%` false `ATTACK`/`INSULT`/`GIFT`/`TRADE`**.
   - **`--stress-soak`:** Runs `100` turns × `8` personas × `3` channels directly in `lua5.1`; asserts `<= 20 KB` heap drift across 100 consecutive turns, `p95 < 2.0 ms/turn`, `0` Lua errors, `0` consecutive duplicate replies, `0` stuck `activeForm`/`activeQUD`.
   - **`--stress-surface`:** Exhaustively expands every `{lex.*}` template across `(feelingFamily × role × socialStyle × bondClass)` via real `Dialogue.Select`; asserts `0` stripped punctuation-only lines, `0` `"a <vowel>"`, `0` double spaces, `0` unexpanded `{lex.*}`.
   - **`--stress-bot`:** Automated multi-turn state-machine player mixing shortcut clicks, 2-word QUD fragments, mid-form digressions, insult->apology recovery, and combat-beat follow-ups; asserts `0` dead ends, `0` crashes, `0` forbidden replies.
   - **`--stress-autocomplete`:** Pulls every registered `PsychopatzSemanticAutocomplete` suggestion and submits it back through `TurnPipeline`; asserts **`100%` execution parity** (zero bounces to `ASK_CLARIFICATION`).
3. **Acceptance Gate `K6-1`:**
   - Run all 6 `--stress-*` modes and record clean baseline metrics & any real failures discovered (feeding directly into `K6-4`). Commit `psychopatzCore` locally.

---

## Phase `K6-2` — Distilled Open-Dataset Affective Fallback (MIT VADER + Apache-2.0 GoEmotions) & Survival Affordances (`psychopatzCore` -> `ProjectHoomans`, `DynamicTrading` Verify)

1. **Commit Permissive Upstream Extracts + Licenses (`psychopatzCore/tools/nlp_datasets/lexicons/upstream/`):**
   - `vader_lexicon.txt` + `LICENSE_vader_MIT.txt` (MIT)
   - `goemotions_cues.json` + `LICENSE_goemotions_APACHE2.txt` (Apache-2.0)
2. **Offline Compiler (`psychopatzCore/tools/compile_affect_lexicon.py` with `--check`):**
   - Filters strictly to pure ASCII, 1993 Knox Country English (explicit modern/internet/tech blocklist).
   - Emits `<= 600`-entry auto-sharded Kahlua2-safe Lua tables under `common/media/lua/shared/PsychopatzCore/Definitions/Lexicons/AffectLexicon_EN*.lua` (~`1,200–1,500` valence/emotion words + degree modifiers; RAM `<= 250 KB`).
3. **`AffectiveFallbackScorer.lua` (`<= 250 LOC`) + `social_affect_fallback.lua` (`psychopatzCore`):**
   - Wired strictly inside `TurnPipeline.lua` ONLY when no concrete intent matched (`conf < 0.60`), guarded against factual/task OOD questions (`"what's my bank balance?"`, `"book a flight"`, etc.).
   - Respects `negatedSpan` valence flipping and degree modifiers; maps strong affective signal (`|valence| >= 0.45` or emotion cue) to `grief` / `fear` / `anger` / `gratitude` / `warmth` / `relief` / `despair`.
   - Author pure-data `Dialogue` pools in `common/.../Dialogue/Social/social_affect_fallback.lua` gated by `bondClass`, `feelingFamily`, and personality (`warm` companion comforts, `guarded` stranger stays grounded, `hostile` rival sneers — zero generic customer-service empathy).
4. **Compact Survival Affordance Map (`survival_affordances_en.json` -> `SurvivalAffordances_EN.lua`):**
   - Curated `~60`-entry survival problem-to-need table (`bleeding -> bandage`, `freezing -> warmth_fire`, `dark -> flashlight`, `locked -> crowbar`, `starving -> food`, `out of shells -> ammo`) consulted in `TurnPipeline.lua` when the player expresses a bare survival symptom without an explicit command.
5. **Acceptance Gate `K6-2`:**
   - Non-mocked tests proving emotional survival statements (*"Everything we worked for is gone and I'm sick of burying friends."*, *"I'm freezing out here"*, *"I'm bleeding bad"*) get in-character personality/bond-grounded responses while neutral OOD (`"what's my bank balance?"`, `"purple elephant saxophone"`) stays `0%` false-positive.
   - `compile_affect_lexicon.py --check`, `--stress-ood` (`< 1.5%` FP), boot RAM `<= 1.6 MB`, `pz_verify.py --kahlua --severity WARNING` = `0`, Core/PH/DT suites PASS; local commits (`psychopatzCore` -> `ProjectHoomans`).

---

## Phase `K6-3` — EN Collision-Checked Synonym Mining (OEWN + Moby) & Unified `--triage-misses` (All 3 Repos)

1. **Offline EN Synonym Mining Tool (`psychopatzCore/tools/mine_dataset_candidates.py`):**
   - Offline tool taking Open English WordNet (**CC-BY 4.0**) / Moby Thesaurus (**Public Domain**) candidate lists (EN-only), running the strict 1993 Knox Country blocklist + cross-domain collision check against all 13 input lexicons and `--stress-ood`, and outputting a clean collision-free candidate report.
   - Curate & fold the highest-value colloquial EN survival/trade/medical/tactical aliases into the 13 input lexicons, 3 intent datasets (`social_intents.json`, `companion_intents.json`, `trader_intents.json`), and 4 surface packs (`compile_lexicon.py --all --check`, `0` collisions).
2. **Unify `--triage-misses` (`convo_sandbox.py` + `tools/ingest_telemetry_to_dataset.py`):**
   - Add `convo_sandbox.py --triage-misses <logfile>` that reads `MissedUtteranceCollector` JSONL / telemetry logs, runs each unique miss through `sandbox_worker.lua`, and buckets it automatically into `PARAPHRASE_GAP` / `PRECEDENCE_COLLISION (stage)` / `REPLY_POOL_GAP` / `TRUE_OOD`.
3. **Acceptance Gate `K6-3`:**
   - `compile_lexicon.py --all --check`, `--audit-lexicon all` (`0` errors), `--triage-misses` smoke test on a sample JSONL log, `--eval-nlu --repo all --strict` (`100%`), `--stress-ood` (`< 1.5%` FP), `pz_verify.py --kahlua --severity WARNING` = `0`; local commits (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).

---

## Phase `K6-4` — Stress-Driven Fix Pass & Final All-3-Repo Gate Closure (All 3 Repos)

1. **Close Every Real Defect Surfaced by the 6-Mode Stress Lab:**
   - Resolve every fuzz collision, CLINC150 OOD false positive (`ATTACK`/`INSULT`/`GIFT`/`TRADE` must be strictly `0`), autocomplete bounce, surface edge case, or soak drift uncovered in `K6-1`–`K6-3`.
   - Expand `--eval-nlu --repo all` with regression cases covering EN indirect requests, affective fallback statements, survival symptom statements, and newly fixed fuzz/OOD edge cases (`330+` cases, `100.0%` pass).
2. **Final Mandatory All-3-Repo Verification Gates (Every Single Gate Must Pass Live):**
   - `python3 psychopatzCore/tools/compile_lexicon.py --all --check`
   - `python3 psychopatzCore/tools/compile_affect_lexicon.py --check`
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-lexicon all` (`0` errors)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-shortcuts` (`0` errors, `0` warnings)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-all --repo all --strict` (**`0` findings**, including real `Dialogue.Select` `AuditSurfaceTemplates`)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-ui --audit-affordances --strict` (**`0` findings**, `10/10` affordances)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --eval-nlu --repo all --strict` (**`330+` cases, `100.0%` pass, `0` OOD FP**)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --eval-roleplay` (**`6/6` non-vacuous scenarios PASS**)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --stress-fuzz --seed 42` (**`>= 94%` stability, `0` false `INSULT`/`ATTACK`**)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --stress-ood` (**`< 1.5%` FP over 1,000 CLINC150 OOS queries, `0` false `ATTACK`/`INSULT`/`GIFT`/`TRADE`**)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --stress-soak` (**`<= 20 KB` drift, `p95 < 2.0 ms/turn`, `0` errors, `0` stuck forms/QUDs**)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --stress-surface` (**`0` broken expansions**)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --stress-bot` (**`0` dead ends / crashes / forbidden replies**)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --stress-autocomplete` (**`100%` execution parity**)
   - Full Lua & Tier-0 gates across `psychopatzCore` (`social_conversation`, `convo_engine_semantics`, `--tier 0`), `ProjectHoomans` (`semantics_convo_engine_echo`, targeted convo suites, `animation_choreography`, `mp_server_file_guard`, `--tier 0`), and `DynamicTrading` (`dt_standalone` + `dt_expanded`).
   - `pz_verify.py --file <each touched Lua file> --kahlua --severity WARNING` (**`0` errors, `0` warnings**), `0` touched Lua files `> 350` LOC, total `lua5.1` boot RAM `<= 1.6 MB`, and `git diff --check` clean across all 3 repos.
   - Update `PROGRESS.md` to **`READY FOR USER LIVE TEST`**, commit locally in strict dependency order (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`), verify all 3 worktrees clean on `main`, and report exact SHAs, all 6 stress-lab metrics, RAM/latency measurements, and a concise SP/MP playtest checklist.
