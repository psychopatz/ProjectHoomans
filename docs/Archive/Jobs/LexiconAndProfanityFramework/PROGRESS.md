# Progress: Reusable Lexicon Framework, Compiler & English Profanity/Insult NLU

## Status
- **Current State:** `L1-L5 COMPLETE (L6 PROMOTED INTO UnifiedConvoFoundation F1-F4)`
- **Active Next Chunk:** Superseded cleanly by `ProjectHoomans/docs/Jobs/UnifiedConvoFoundation/` (**Phase `F1`–`F4`**), which bundles `L6` foundation generalization alongside N-actor `ConversationFloor`, epistemic per-turn token binding, world-perspective patience/hooks, `survival_slang` Proof Pack #2, and the legacy retirement audit.

## Verified Live Baseline (Captured Before Execution)
| Repository | Branch | HEAD | Worktree Note |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `b2dcf1ff` | Clean + newly staged upstream MIT dataset under `tools/nlp_datasets/lexicons/upstream/` (`dsojevic_en.json`, `LICENSE_dsojevic_MIT.txt`) |
| `ProjectHoomans` | `main` | `c630f0921` | `M tests/test_manifest.json` (verify/preserve unrelated diff before committing) |
| `DynamicTrading` | `main` | `9eb0e262` | Clean (read-only non-regression participant) |

## Verified Upstream MIT Dataset (`psychopatzCore/tools/nlp_datasets/lexicons/upstream/dsojevic_en.json`)
- **Source:** `dsojevic/profanity-list` (`en.json`, MIT License saved alongside at `LICENSE_dsojevic_MIT.txt`)
- **Verified Counts:** `434` entries, `809` pipe-delimited match variants, `40` entries with explicit `exceptions` lists
- **Keys:** `id`, `match`, `severity` (`1`: 28, `2`: 44, `3`: 331, `4`: 31), `tags` (`sexual`: 262, `lgbtq`: 74, `racial`: 48, `general`: 34, `shock`: 9, `religious`: 7), `exceptions`
- **Mapping Policy:**
  - `racial`, `lgbtq`, `religious` tags -> `kind = "hate_speech"`, `severity = "severe"`, `mirrorable = false` (hard invariant enforced by compiler & `LexiconRegistry.Audit()`)
  - Curated 1993 Knox Country survival insults (`idiot`, `moron`, `coward`, `crook`, `scammer`, `useless`, `deadweight`, `liar`, `snake`, `rat`, `psycho`, `pathetic`, `selfish`, `bastard`, `dumbass`, `asshole`, etc.) fill out `intelligence`, `competence`, `character`, `trade`, `sanity`, and `vulgar` with exact `form = "noun" | "adj" | "phrase" | "expletive"` and `mirrorable = true`.

## Verified Pre-`L1` Live `convo_sandbox.py` Defects
1. Bare venting (`"fuck"`, `"shit"`, `"damn it"`) misroutes to `HOSTILE_REMARK` (`-4` approval / `-3` respect -> `CLOSED(hostile_cutoff)`).
2. World curse (`"fuck this rain"`) misroutes to `HOSTILE_REMARK` (`-4` approval -> cutoff) instead of `COMPLAIN` (`0` penalty).
3. Shock/venting (`"what the fuck"`) returns `parse=?(0%) -> ASK_CLARIFICATION`.
4. Common survival insults (`"you're a coward"`) return `parse=?(0%) -> ASK_CLARIFICATION`.
5. Negated insults (`"you're not an idiot"`) return `parse=?(0%) -> ASK_CLARIFICATION`.
6. Directed insults (`"you are an idiot"`) never capture `slot.insult_term` / `insultForm` / `insultKind` / `insultSeverity`, so NPCs cannot mirror grammatically or answer the accusation contextually.

## Phase Tracker
- [x] **`L1`** (`psychopatzCore`): `LexiconRegistry.lua`, `tools/compile_lexicon.py` (with `--import-dsojevic` & collision gate), `convo_sandbox` CLI `--audit-lexicon` / `--inspect-lexicon` / trace hooks, unit tests + local commit (`76f8e7d1`).
- [x] **`L2`** (`psychopatzCore`): `profanity_en.json` -> compiled `ProfanityLexicon_EN.lua` (438 entries, 848 aliases, 116 `hate_speech`, 41 `mirrorable`, 0 collisions), `ProfanityPragmatics.lua` 7-context pragmatic router, `PsychopatzSocialNLU.lua`, `SocialActRegistry.lua`, `PsychopatzFeeling.lua`, unit tests + local commit (`61960b40`).
- [x] **`L3`** (`psychopatzCore` -> `ProjectHoomans`): Anti-formulaic mixed mirrored/non-mirrored `Dialogue` pools (`social_profanity.lua`, `social.act.insult`, PH `conflict_and_reactions.lua`), `PsychopatzActorSocialServer.lua`, `DialogueQualityAudit_Matrix.lua` 4 canonical probes, PH `LocalResponse_SelectorContext` / `LocalResponse_Resolve` (`lastMirroredTurn` guard) / `Policy_IntentBranch` / `Input_Actions_Core` / client+server `HATE_SPEECH` & `insultSeverity` wiring + local commits (`3deaccd6`, `caa3f920`, PH `bfb7edc23`).
- [x] **`L4`** (All 3 Repos): `eval_suites/profanity_and_insults.json` (expanded to `30/30` = 100.0%, `458` entries / `894` aliases / `61` mirrorable), compact **Lexicons** tab in `convo_sandbox_gui.py`, plus `PragmaticRoles` + `PragmaticCoherency` expansions; reopened by independent audit (`6` runtime/wiring gaps; see `L5`).
- [x] **`L5`** (`psychopatzCore` -> `ProjectHoomans`, `DynamicTrading` verification): Closed all 6 verified post-`L4` gaps:
  1. Wired `COMPLAIN` (`social.act.complain` + `{slot.complaint_target}`), `INFORM:THIRD_PARTY`, `PROTEST`, and `REPORTED`/`HYPOTHETICAL` in `LocalResponse_Resolve.lua` + Core `social_profanity.lua` (zero `"Understood."` fallthrough).
  2. Stamped `subject = "RECIPIENT"` on directed acts in `ProfanityPragmatics.lua` (`buildSocialIR`).
  3. Forwarded `insultSeverity` from `Input_Actions_Social.lua` -> client -> server, applied severity-scaled `INSULT` deltas (`mild -3/-2`, `moderate -6/-4`, `severe -10/-7`), and wired `HATE_SPEECH` (`-14/-10` + instant `fedUp`/`hostileCutoff`/`closeConversation`) on PH server.
  4. Passed `options` into all 3 `Pragmatics.AnnotateResult(text, ..., options)` call sites in `PsychopatzSemanticParser_Pipeline.lua` and wired `PragmaticCoherency.GroundContext` + `EvaluateRepairMomentum` into `LocalResponse_Resolve.lua` and `LocalResponse_SelectorContext.lua`.
  5. Fixed `lastMirroredTurn` in `LocalResponse_Resolve.lua` to inspect `resp.text or resp.fallback`.
  6. Split `ProfanityPragmatics.lua` (`326` LOC + `ProfanityPragmatics_Matchers.lua` `204` LOC) and `LexiconRegistry.lua` (`340` LOC + `LexiconRegistry_Audit.lua` `177` LOC); synced verified counts (`458` entries, `894` aliases, `116` `hate_speech`, `61` `mirrorable`, `30/30` profanity / `72/72` total NLU eval).
- [ ] **`L6`** (`psychopatzCore` primary, `ProjectHoomans` & `DynamicTrading` verification): Generalize the foundation before adding more lexicons or retiring legacy convos:
  1. `LexiconRegistry.RegisterDomain(domainID, schema)` (self-registering closed `forms`, `kinds`, `severities`, additive `whenKeys` auto-registered on `Dialogue`, optional invariants — removing hardcoded `DOMAIN_KINDS`/`VALID_FORMS`/`VALID_SEVERITIES` from `LexiconRegistry.lua`).
  2. `PsychopatzSemanticParser.RegisterPragmaticAnnotator(id, fn, opts)` (priority-ordered, `PC_Util.sort` static comparator) replacing hardcoded `require(".../ProfanityPragmatics")` in `PsychopatzSemanticParser_Pipeline.lua`.
  3. `Definitions/Lexicons/LoadBuiltins.lua` for deterministic headless test loading while live PZ stays 100% self-registering.
  4. Schema-driven, compact, auto-sharded `tools/compile_lexicon.py` (reads `enums`/`whenKeys` from each JSON header, omits empty `exceptions = {}` and default `mirrorable = false` to cut RAM ~40-45%, auto-shards >600 entries, and filters modern internet-meme/porn-site shock entries from `profanity_en.json` while keeping 100% of real profanity, survival insults, and hate speech).
  5. Multi-domain extensibility test proving a brand-new domain (`compliment_features`) + pragmatic annotator drops in with zero Core edits.

## Final Verification Notes
- `compile_lexicon.py --all --check`: `OK (checked ProfanityLexicon_EN.lua, 458 entries, 0 collisions)`
- `convo_sandbox.py --audit-lexicon all`: `OK (domains=1 entries=458 aliases=894 hate_speech=116 mirrorable=61 errors=0)`
- `convo_sandbox.py --eval-nlu --repo all`: `72/72 passed (100.0%) | OOD false positives: 0/4` (`profanity`: `30/30`)
- `convo_sandbox.py --audit-all --audit-ui --audit-affordances --strict`: `UI Perspective Audit findings=0`
- `psychopatzCore` (`bfc244c6`): `social_conversation` `29/29 lua | tier0=18/18`
- `ProjectHoomans`: `profanity_lexicon_routing` `1/1`, `tier0=18/18`
- `DynamicTrading` (`9eb0e262`): `dt_standalone` `26/26 lua | tier0=18/18`, `dt_expanded` `26/26 lua | tier0=18/18`
- `pz_verify.py --kahlua --severity WARNING`: `0 errors / 0 warnings` on every touched Lua file across `psychopatzCore` and `ProjectHoomans`.
