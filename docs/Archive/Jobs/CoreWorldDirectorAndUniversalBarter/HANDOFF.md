# Handoff — Core World Director, Population & Universal Barter

- **State:** READY FOR USER LIVE TEST (Fresh SP or MP save recommended).

## Native SP / MP Acceptance Checklist
1. **Immediate Radio OS Trader Signals & Zero Startup Freeze (`DTLive` == `DTAbstract`):**
   - Start a fresh save with `PsychopatzCore` + `MarketSense` + `ProjectHoomans` + `DynamicTrading` (`DTCommon`, `DTAbstract`, `DTLive`) enabled.
   - Confirm Frame 1 enters smoothly with no "Not Responding" dialog and **3 abstract caravans** immediately show up on Radio OS (`Signals: 3 total`) at `260–520` tiles away (`console.txt` has zero `reason=position_required` errors), trickling up to `MaxRoamingTraders` on hourly ticks.
2. **Player-As-Eyes/Ears Hearing & Unmissable Urgent Alarms:**
   - Trigger a house alarm (both while calm and while fighting zombies): confirm squadmates react immediately with interrupting shout callouts (`witnessRadius = 26`, no doorway `CAN_HEAR_MUFFLED` drops, all urgent session participants locked cleanly), `environment.house_alarm_ended` fires audibly when the siren stops, and `BeatsAudit` logs `line=...` for scene turns too.
3. **Self-Registering Core Gossip & Zero Vague Loops:**
   - Observe ambient squad banter after a house alarm or a DynamicTrading market event: confirm companions mention the actual alarm or market news once (never repeating `"Word's going around - things are shifting fast out there."` when no fresh rumor exists), and rotate into natural check-in/camp/weather conversations otherwise.
4. **Universal Grounded Survivor Barter & Shared Squad Gear Adoption:**
   - Talk to any calm non-hostile survivor, click **"Want to trade supplies?"**, confirm only surplus/scavenged loot is listed (essentials protected), and swap a better backpack, weapon, or winter coat — verify immediate adoption onto the squad member who benefits most.
