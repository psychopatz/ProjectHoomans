# Handoff — Core World Director, Population & Universal Barter

- **State:** READY FOR USER LIVE TEST (Start a fresh SP or MP save to verify smooth startup and clean world population).

## Native SP / MP Acceptance Checklist
1. **Zero First-Start Freeze & Clean Starting Neighborhood:**
   - Start a fresh save with `PsychopatzCore` + `MarketSense` + `ProjectHoomans` + `DynamicTrading` (`DTCommon`, `DTAbstract`, `DTLive`) enabled and 4–6 starting companions selected.
   - Verify the game enters Frame 1 smoothly without the OS "Project Zomboid is not responding" dialog: starting companions trickle in 1/tick, and no 8-caravan ring spawns 45–90 tiles around your house (`console.txt` should show abstract caravan starts >= 260 tiles away, no `Server.StartingCompanionCustomization:6036ms` spike, no `provisionQueue=90` churn, and no `ambient.world_loot_pack_full` spam from caravans).
2. **Guard Decoupling & Zero `"Caravan"` Referral Bug:**
   - Talk to a caravan guard and ask to buy something: verify they never say `"Caravan is the merchant..."` (either using the merchant's real first name or `"our merchant"`), and confirm merchant-only market/haggle choices do not appear on guards.
3. **Universal Grounded Survivor Barter & Live Gear Adoption:**
   - Talk to any calm non-hostile, non-trader NPC (settler, scavenger, refugee, settlement guard) and pick **"Want to trade supplies?"** (opens Core `PsychopatzTradeWindow`).
   - Confirm only genuine surplus/scavenged loot appears on their side (worn clothes, weapons, matching ammo, radio, and minimum survival floor are protected).
   - Trade them a better **backpack** (e.g. Hiking Bag / ALICE Pack), **weapon**, or **winter coat/armor** (either for cash or pure item-for-item swap): verify they visibly equip it immediately, their carry capacity expands, and selling upgrades to a caravan equips the squad member who benefits most.
4. **Plug-and-Play Core Registries (`README_MODDING.md`):**
   - Confirm future mods can drop 1 self-registering file in `common/` registering a `FactionProfile`, `PopulationRegistry` entry, `DestinationDirector` scorer, and `TradeRegistry` provider with zero core edits.
