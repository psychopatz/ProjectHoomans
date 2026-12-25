# Progress — Unified Loadout, Decoupled Factions & Core Weather Dressing

- **Status:** READY FOR USER LIVE TEST (Developer-side Phases 0–5 COMPLETE)
- **Verified Automated Evidence:**
  - `psychopatzCore`: `PASS 37/37 lua | tier0=17/17` (including new 7-case `unified_loadout_factions_weather_test.lua` + 200-spawn balance distribution audit); `pz_verify.py --kahlua --changed --severity WARNING` -> **0 errors, 0 warnings** (39 files).
  - `ProjectHoomans`: `inventory_equipment_alpha_test.lua` (18/18 PASS), `unified_loadout_weather_integration_test.lua` (4/4 PASS), `factions` domain (2/2 PASS), `weather_dressing`, `core_authored_archetype_adapter`, `sandbox_options`, and `tier0=17/17`; `pz_verify.py --kahlua --changed --severity WARNING` -> **0 errors, 0 warnings** (15 files).
  - `DynamicTrading`: `PASS 19/19 lua | tier0=17/17`; `pz_verify.py --kahlua --changed --severity WARNING` -> **0 errors, 0 warnings** (2 files).
  - `MarketSense`: `PASS 18/18 lua | tier0=17/17` (read-only verification participant; unchanged).
- **Zero Split Systems Verified:**
  - Retired `PNC_EquipmentPools.lua`, `PNC_Inventory_EquipmentPools.lua`, `PNC_Inventory_EquipmentGeneration.lua`, and duplicate `ProjectHoomans.NPC{Melee,Ranged}WeaponSpawnChance` sandbox options.
  - Single Core `LoadoutPools` + `LoadoutResolver` + `WeatherDressing` + `FactionProfiles` authority shared across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`.
