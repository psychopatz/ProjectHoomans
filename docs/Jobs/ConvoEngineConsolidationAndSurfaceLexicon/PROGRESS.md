# Progress: ConvoEngine Consolidation, Input-Catalog Collapse & Core SurfaceLexicon

## Status
- **Current State:** `READY FOR USER LIVE TEST`
- **Active Next Chunk:** All 4 phases (`S1`–`S4`) complete and committed cleanly on `main` across all 3 repos. Ready for SP/MP in-game playtest!

## Verified Live Baseline (Captured Before Execution)
| Repository | Branch | HEAD | Worktree Note |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `3fcaacb2` | Clean pre-`S1` baseline (`S1` fixes applied & verified: `211/211` NLU eval, `31/31` social, `8/8` semantics, `18/18` tier0) |
| `ProjectHoomans` | `main` | `f74196617` | Clean pre-`S1` baseline (`S1` fixes applied & verified: `Beats_Pump` array-vs-hash fixed, `mp_server_file_guard` 1096 PASS, `SocialDefaultRouter` + `MicroPlanner` + `QUD` wired) |
| `DynamicTrading` | `main` | `8837aff3` | Clean (`dt_standalone` 26/26 & `dt_expanded` 26/26 PASS) |

## Verified Baseline Estate Sizes (Pre-`S1`)
- **Input Rules:** `91` handwritten Lua files in `ProjectHoomans/.../SemanticCatalog/` + `6` compiled Core input lexicons (`443` entries, `1,021` aliases) + `3` intent datasets (`SocialIntents_EN`, `ProjectHoomans/IntentDataset_EN`, `DynamicTrading/IntentDataset_EN`).
- **Output Dialogue Packs:** `18,397` total LOC across `985` pure-data Lua pools (`6,488` Core + `7,807` PH + `4,102` DT); `PNC/ConvoEngine/Lexicon.lua` currently has `0` registered surface packs.

## Phase Tracker
- [x] **`S1`** (`psychopatzCore` -> `ProjectHoomans`, `DynamicTrading` verify): Fixed all 7 post-`C3` audit blockers (`Beats_Pump`, `211/211 = 100%` NLU eval / `0/14` OOD FP, `convo_working_memory_and_perf_test`, `mp_server_file_guard` 1096, `PH_ShortcutProviders` require, `TopicRegistry_Shortcuts` split `<= 350` LOC) + Core `SocialDefaultRouter` + wired `MicroPlanner`/`QUD` into live PH + local commits.
- [x] **`S2`** (`ProjectHoomans`): Collapsed handwritten `SemanticCatalog/` from **`91 -> 25` files (-72.5%, 66 shard files deleted)** with zero stale requires, **`211/211 (100.0%)` NLU eval**, **`0/14` OOD FP**, and `0/25` Kahlua2 flagged files + local commit.
- [x] **`S3`** (`psychopatzCore` `0d805a40` -> `ProjectHoomans` `abed4e43e` -> `DynamicTrading` `1c21e816`): Promoted `PNC/ConvoEngine/Lexicon.lua` (305 -> 7 LOC delegator) into Core `SurfaceLexicon.lua`, compiled `surface_en.json` (12 keys / 98 words), added `--preview-surface`, migrated representative output pools (`social_clarify`, `orders`, `trader_farewell`), verified `0` strict audit findings & `0` Kahlua2 warnings + local commits.
- [x] **`S4`** (All 3 Repos): Added combinatorial `AuditSurfaceTemplates()` to `DialogueQualityAudit.lua` (`0` issues), verified lean RAM (`857.0 KB` boot delta, `0` ModData save bytes) & turn latency (`0.0152 ms/turn`), passed every strict gate across Core, PH, and DT (`211/211 = 100.0%` NLU eval, `0/14` OOD FP, `0` strict audit findings, `0` UI audit findings, `0` Kahlua2 warnings) + local commits.
