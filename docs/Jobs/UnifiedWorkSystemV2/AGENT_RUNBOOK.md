# UnifiedWorkSystemV2 — Agent Runbook

## 1. Startup Verification (Mandatory Every Session)
1. Check live Git state in `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` (`git status -sb`, `git rev-parse HEAD`). Never trust hashes in `HANDOFF.md` without verification.
2. Read `ProjectHoomans/AGENTS.md`, then `docs/Jobs/UnifiedWorkSystemV2/{PROGRESS.md,HANDOFF.md,ROADMAP.md,ARCHITECTURE.md}`.
3. Do **not** touch `/home/psychopatz/Zomboid/Workshop/psychopatzCore` (and never touch its 4 unrelated dirty Travel/SurvivorWorld files) unless a truly mod-agnostic reusable mechanism is proven necessary.

## 2. Coding & Kahlua2 Guardrails
- **Server-Only Guard:** Every file under `42.20/media/lua/server/` MUST start with the `PsychopatzCore.RuntimeRole.AllowsServerCode()` guard (`tests/pnc_mp_server_file_guard_smoke.lua`).
- **Kahlua2 Compatibility:** Lua 5.1 subset only (no `goto`, `continue`, `//`, `table.pack`, `table.unpack`, bitwise ops). Always use `PCUtil.sort(tbl, cmp)` with an explicit comparator—never bare `table.sort(tbl)`.
- **Game-Time Clocks:** Use `GameTime:getWorldAgeHours()` (via `PNC.WorldClock` or `Core`) for abstract progress, growth catch-up, and decay windows—never wall-clock ms.
- **Bounded Loops:** Cap tile scans to <= 64 tiles/slice and `WorldEffectJournal` chunk drains to <= 4 effects/tick.
- **File Ownership:** Ensure created/edited files are owned by `psychopatz:psychopatz` (0 root-owned files).

## 3. Validation Commands
Run from `/home/psychopatz/Zomboid/Workshop/ProjectHoomans`:
```bash
# Kahlua2 static lint (0 ERRORs required on all touched/new files)
python3 /home/psychopatz/Desktop/Projects/Zomboid-devSkills/skills/pz-kahlua-lint/scripts/pz_kahlua_lint.py lint \
  Contents/mods/ProjectHoomans/42.20/media/lua/server/PNC/Production \
  Contents/mods/ProjectHoomans/42.20/media/lua/server/PNC/Tasking \
  Contents/mods/ProjectHoomans/42.20/media/lua/server/PNC/Farming \
  Contents/mods/ProjectHoomans/42.20/media/lua/server/PNC/Lumber \
  Contents/mods/ProjectHoomans/42.20/media/lua/server/PNC/Fishing \
  --severity=ERROR --stats

# Focused Lua smokes during implementation
python3 tests/run_tests.py \
  pnc_mp_server_file_guard_smoke \
  pnc_u1_work_foundation_unification_smoke \
  pnc_work_service_presence_boundary_smoke

# Full Lua suite (phase gates / W5 only)
python3 tests/run_tests.py

# Diff hygiene
git diff --check
```

## 4. Evidence & Commit Discipline
- Label evidence honestly: `STATIC_ONLY`, `TEST_VERIFIED`, `LIVE_VERIFIED`.
- Never launch native Project Zomboid without explicit user authorization.
- At each phase gate (W0–W5): update `PROGRESS.md` and `HANDOFF.md`, stage exact phase-owned paths only (never `git add -A`), commit locally on `main` (never push, amend, rebase, or branch), then auto-continue to the next phase.
