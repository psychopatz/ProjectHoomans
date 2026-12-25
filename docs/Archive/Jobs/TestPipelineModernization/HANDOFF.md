---
handoff_schema: 1
state: COMPLETE
parent_status: COMPLETE
primary_repo: /home/psychopatz/Zomboid/Workshop/ProjectHoomans
current_phase: Phase T5 — Anti-Drift Guardrails & AGENTS.md Finalization (COMPLETE)
current_chunk: None — parent goal complete
---

# Handoff: TestPipelineModernization

## Final Repository Vector (`main`, local commits, no push)
- `psychopatzCore`: `main` (T0–T5 committed, canonical `tools/test_kernel/` + 20 domain suites + `AGENTS.md`)
- `DynamicTrading`: `main` (T0, T3, T5 committed, 10 domain suites + `AGENTS.md`)
- `ProjectHoomans`: `main` (T0, T4, T5 committed, 76 domain suites + `tests/contracts/api_boundaries.lua` + `AGENTS.md` + job docs)

## Before / After Metrics (Lua 5.1.5)
| Repository | Before | After | Reduction | Verified Tier 0–2 |
| --- | --- | --- | --- | --- |
| `psychopatzCore` | 240 Lua files (`230/232` PASS, 8 orphans) | 22 Lua files (`20` domain suites, 0 flat smokes) | **-90.8%** | `PASS 20/20 lua \| py=3/3 \| tier0=8/8` |
| `DynamicTrading` | 106 Lua files (`95/98` PASS, 4 `tests/native/*`) | 12 Lua files (`10` domain suites, 0 flat smokes, 0 native) | **-88.7%** | `PASS 10/10 lua \| tier0=8/8` |
| `ProjectHoomans` | 1,329 Lua files (`1,234/1,240` PASS, 80 `tests/native/*`) | 97 Lua files (`76` domain suites + `1` contract, 0 flat smokes, 0 native) | **-92.7%** | `PASS 76/76 lua \| py=1/1 \| tier0=8/8` |
| **Total** | **1,675 Lua files (11 baseline failures, 84 native)** | **131 Lua files (0 failures, 0 native, 0 root-owned)** | **-92.2%** | **100% PASS** |

## Canonical Test Invocation (All 3 Repos)
```bash
python3 tests/run_tests.py --suite all
```
- Fast targeted runs: `--domain <name>`, `--affected`, or `--tier 0`.
- Heavy suites (benchmarks, `asset_harness`, 16-minute `tools/providers/pnc/tests` semantic sweep): `--tier 3`.

## Next Action
None. All phases T0–T5 are complete and committed locally on `main` across all three repositories. Push to remotes only if and when explicitly authorized by the user.
