# Handoff — Unified Loadout, Decoupled Factions & Core Weather Dressing

- **State:** READY FOR USER LIVE TEST (Clean new save recommended; zero legacy shims).

## Native SP / MP Acceptance Checklist
1. **Core Sandbox Options (`Psychopatz Core` tab):**
   - Verify `NPC Melee Weapon Spawn Chance (70)`, `NPC Ranged Weapon Spawn Chance (20)`, `Include Modded Weapons & Gear in NPC Loadouts (true)`, and `Modded NPC Loadout Mix (35)` appear cleanly on the `PsychopatzCore` page, and duplicate weapon sliders are gone from `ProjectHoomans`.
2. **Armed Settlements & Diverse Roles:**
   - Start a fresh SP or MP world, locate or teleport to a starter settlement, and confirm residents spawn with diverse archetypes (leader, trader, guard, medic, farmer, builder, mechanic, scavenger), visible holstered/slung weapons, backpacks with nested supplies/ammo, and zero naked/T-shirt-only clones.
3. **Modded Weapons Safety & Opt-Out (`MarketSense`):**
   - With a weapon mod + MarketSense active, verify modded guns spawn with matching ammo (and magazine if magazine-fed) and no ammo-less/explosive guns appear. Uncheck `Include Modded Weapons & Gear in NPC Loadouts` and confirm newly spawned NPCs draw strictly from curated pools.
4. **Weather Dressing & Cold/Rain Protection:**
   - Trigger rain or winter cold (`<= 8°C` / blizzard): verify wild NPCs and outdoor `DynamicTrading` caravan portraits put on rain ponchos / winter coats (and revert when clear), player-owned colonists only equip real items from personal inventory / colony storage, and winter coats noticeably slow hypothermia/cold buildup.
5. **Player-Owned World-Age Immunity:**
   - Spawn a starting companion or recruited colonist late in a world (Day 60+) and confirm their gear condition and supplies are unaffected by wild world-age wear curves.
