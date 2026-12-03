# Architecture: 3-Mod Test Pipeline Modernization

## 1. Purpose & Ownership
Establish one canonical, token-efficient, Lua 5.1 / Kahlua2-accurate test architecture shared across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`.

- **Single Canonical Kernel Owner:** `psychopatzCore/tools/test_kernel/` owns all shared Lua test runtime primitives, PZ Build 42 engine boundary fakes, topology drivers, declarative contract runners, static/signature guards, manifest generation, and the unified CLI runner.
- **Adopter Test Ownership:** `ProjectHoomans/tests/` and `DynamicTrading/tests/` own only their domain suites, declarative API contract tables, benchmarks, and thin `tests/run_tests.py` shims delegating directly to `psychopatzCore/tools/test_kernel/py/unified_runner.py`.
- **Zero `pz-runtime-harness` Dependency:** `pz-runtime-harness` and `tests/native/*` fixtures are permanently removed from the active developer test pipeline. Engine signature accuracy is enforced offline against the decompiled Build 42 Java baseline (`/home/psychopatz/Desktop/Projects/ZomboidDecompiler/output/source/zombie`), while live rendering, pathing, and multiplayer feel remain user-owned native SP/MP acceptance.

---

## 2. Canonical Directory Layout

### Shared Test Kernel (`psychopatzCore/tools/test_kernel/`)
```text
psychopatzCore/tools/test_kernel/
├── lua/
│   ├── kernel.lua                 # Dynamic 42.xx layer discovery, clean package.path, package.loaded isolation, suite/test assertions
│   ├── kahlua51_guard.lua         # Runtime Lua 5.1 / Kahlua2 parity guard (bans bare table.sort, flags Lua 5.3-only APIs)
│   ├── pz_boundary_fakes.lua      # Single canonical PZ engine fake layer (annotated with @b42-class for signature checks)
│   ├── topology_driver.lua        # SP / LISTEN_HOST / MP_DEDICATED / MP_CLIENT / DT_STANDALONE / DT_EXPANDED boot driver
│   └── contract_matrix_runner.lua # Table-driven load-order & exported-API verifier (replaces 107 presence_boundary files)
├── py/
│   ├── b42_signature_guard.py     # Cross-checks pz_boundary_fakes.lua against ZomboidDecompiler/output/source/zombie
│   ├── tier0_gates.py             # Static Kahlua2 lint (pz-verify), anti-mock/anti-drift/ownership/contract gates
│   ├── manifest_builder.py        # Generates compact per-repo tests/test_manifest.json (prod module -> domain suites)
│   └── unified_runner.py          # Unified parallel CLI (--tier, --domain, --affected, --profile, --format agent|verbose|json)
└── tests/                         # Kernel self-tests & negative guardrail tests
```

### Standard Mod Test Layout (All 3 Repos)
```text
<Repo>/tests/
├── run_tests.py                   # Thin entrypoint delegating to psychopatzCore/tools/test_kernel/py/unified_runner.py
├── test_manifest.json             # Auto-generated compact map: production modules/domains -> test suites
├── contracts/
│   └── api_boundaries.lua         # Declarative require-order & exported-symbol contract table (Tier 0)
├── domains/
│   └── <domain_name>/
│       └── <suite>_test.lua       # Cohesive domain test suites (Tier 1 & Tier 2)
└── benchmarks/                    # On-demand profiler-OFF O(L) scale & stress benchmarks (Tier 3)
```

---

## 3. Evidence Hierarchy (3 Automated Tiers + Manual Live Gate)

Lower evidence classes must never be presented as higher ones:

| Tier | Name | Scope & Guarantees | Allowed Doubles | Target Speed |
| :--- | :--- | :--- | :--- | :--- |
| **Tier 0** | **Static & Contract Gates** | `pz-verify --kahlua --severity ERROR`, zero bare `table.sort`, zero hardcoded `42.xx` paths in `tests/domains/`, zero unapproved first-party module mocks, zero phase-named files in `tests/domains/`, zero root-owned files, `b42_signature_guard.py`, declarative `contracts/api_boundaries.lua` | None | 2–4s |
| **Tier 1** | **Pure Domain Units** | Deterministic pure logic (math, codecs, pricing, taxonomy, schema/IR compilers, hysteresis, scoring) + fast Python tool unit tests | None | 2–4s |
| **Tier 2** | **Production-Path Integration** | Vertical slices loading real `psychopatzCore` + `ProjectHoomans` / `DynamicTrading` production modules through `topology_driver.lua` (`SP`, `MP_DEDICATED`, `DT_STANDALONE`, `DT_EXPANDED`) under `lua5.1` + `kahlua51_guard.lua` | **PZ engine boundary only** (`pz_boundary_fakes.lua`) | ~10–15s full / <2s `--affected` |
| **Tier 3** | **On-Demand Heavy Lanes** | Profiler-OFF $O(L)$ scale benchmarks (`tests/benchmarks/*`), heavy semantic Python observatory/sweep lanes, slow `asset_harness` suite | PZ boundary fakes (benchmarks) | On-demand / pre-release |
| **Manual** | **User-Owned Native SP/MP** | Real Project Zomboid Build 42 rendering, animations, pathing, live audio, and real MP network feel | None (real engine) | Pre-release / user-owned |

---

## 4. Non-Negotiable Invariants

1. **True Lua 5.1 / Kahlua2 Runtime:** Default test execution uses `/usr/bin/lua` (`Lua 5.1.5`) wrapped with `kahlua51_guard.lua`, catching `table.unpack`, float `tostring` drift, circular `require` errors, IEEE754 quirks, and bare `table.sort` before code ever hits Project Zomboid.
2. **Mock Only the PZ Engine Boundary:** Tests under `tests/domains/` must never monkey-patch `PsychopatzCore.*`, `PNC.*`, or `DT*` production tables unless explicitly annotated with `-- @allow-fault-injection: <reason>` for narrow fault-injection boundaries.
3. **Dynamic Runtime Layer Resolution:** No test file under `tests/domains/` may hardcode `42.20`, `42.21`, `42.22`, or `42.23`. `kernel.lua` resolves active `42.xx` layers dynamically from environment variables or newest directory discovery.
4. **Zero-Assertion-Loss Consolidation:** Merging flat micro-smokes into cohesive domain suites must preserve every valid behavioral assertion as an independently named `T.test("...", fn)` case so failures still pinpoint the exact broken behavior in one line.
5. **Dual-Mode `DynamicTrading` Isolation:** Every `DynamicTrading` run verifies both **Profile A (`DT_STANDALONE`, `PNC == nil`)** and **Profile B (`DT_EXPANDED`, `DTHoomans` + `ProjectHoomans`)** across SP and Dedicated MP.
6. **Zero-Zombie-Failure Policy:** Every test in `main` must pass. Broken tests must be fixed or retired if their production feature was removed—never carried as "expected baseline failures."
7. **Token-Efficient Agent Output:** `--format agent` is the default output mode: a clean pass prints a single summary line (`PASS N/N | tier=... | Xs`), emitting detailed tracebacks only on failure.
8. **Zero Legacy Parallel Runners:** Once each repository migrates, its bespoke `tests/support/test.lua`, `tests/test_config.lua`, and duplicate runner logic are deleted in the same phase.
