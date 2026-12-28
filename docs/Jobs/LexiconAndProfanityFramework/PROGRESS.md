# Progress: Reusable Lexicon Framework, Compiler & English Profanity/Insult NLU

## Status
- **Current State:** `READY FOR USER LIVE TEST`
- **Active Next Chunk:** User live in-game verification of profanity/insult mirroring, `SWEAR_VENT` (0 penalty), `COMPLAIN` (0 penalty), `SELF_REFLECTION` (0 penalty), `HATE_SPEECH` (instant cutoff, zero slur echo), and `convo_sandbox` GUI **Lexicons** tab.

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
- [x] **`L4`** (All 3 Repos): `eval_suites/profanity_and_insults.json` (16/16 = 100.0%, 0 OOD false positives), compact **Lexicons** tab in `convo_sandbox_gui.py`, full cross-repo Lua/Tier-0/DT (`dt_standalone` 26/26, `dt_expanded` 26/26)/`mp_server_file_guard`/Kahlua2/sandbox strict gates PASS.

## Final Verification Notes
- `compile_lexicon.py --all --check`: `OK (checked ProfanityLexicon_EN.lua, 438 entries, 0 collisions)`
- `convo_sandbox.py --audit-lexicon all`: `OK (domains=1 entries=438 aliases=848 hate_speech=116 mirrorable=41 errors=0)`
- `convo_sandbox.py --eval-nlu --suite profanity`: `16/16 passed (100.0%) | OOD false positives: 0/0`
- `convo_sandbox.py --audit-all --audit-ui --audit-affordances --strict`: `UI Perspective Audit findings=0`
- `psychopatzCore`: `social_conversation` `28/28 lua | tier0=18/18`
- `ProjectHoomans`: `profanity_lexicon_routing` `1/1`, `mp_server_file_guard` `1/1`, `tier0=18/18`
- `DynamicTrading`: `dt_standalone` `26/26 lua | tier0=18/18`, `dt_expanded` `26/26 lua | tier0=18/18`
- `ProjectHoomans` pre-existing unrelated baseline failures observed outside Lexicon scope: `semantics_convo_engine_delta_test` (`AFFECTION_SAFE_LEAD` vs `INTENSIFIER` alias collision on `really`/`so`) and `semantics_convo_engine_india_test:662` (`really great seeing you again`).
