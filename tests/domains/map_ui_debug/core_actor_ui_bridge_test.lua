-- Focused test for C4: Project Hoomans bridge overrides Core's 4 disclaimer
-- tabs in PsychopatzCore.CharacterWindow and registers PH actions/providers.
-- Kahlua2-safe Lua 5.1.

local T = dofile("../psychopatzCore/tools/test_kernel/lua/kernel.lua")

T.suite("map_ui_debug.core_actor_ui_bridge", function()
    T.test("ph_bridge_replaces_disclaimer_tabs_and_registers_actions", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })
        local CW = require("PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow")
        local MUI = require("PsychopatzCore/UI/ActorMonitor/PsychopatzActorMonitorWindow")
        local RUI = require("PsychopatzCore/UI/Relationships/PsychopatzRelationshipDebugWindow")
        local DebugClient = require("PsychopatzCore/Actors/PsychopatzActorDebugClient")

        T.equal(CW.GetTab("Skills").isPlaceholder, true, "Skills starts as placeholder stub")
        T.equal(CW.GetTab("Health").isPlaceholder, true, "Health starts as placeholder stub")
        T.equal(CW.GetTab("Protection").isPlaceholder, true, "Protection starts as placeholder stub")
        T.equal(CW.GetTab("Temperature").isPlaceholder, true, "Temperature starts as placeholder stub")

        local Bridge = require("PNC/Integrations/PNC_CoreActorUIBridge")
        T.truthy(Bridge and Bridge._installed, "PNC_CoreActorUIBridge installs cleanly")

        T.falsy(CW.GetTab("Skills").isPlaceholder, "Skills replaced by PH adapter")
        T.falsy(CW.GetTab("Health").isPlaceholder, "Health replaced by PH adapter")
        T.falsy(CW.GetTab("Protection").isPlaceholder, "Protection replaced by PH adapter")
        T.falsy(CW.GetTab("Temperature").isPlaceholder, "Temperature replaced by PH adapter")

        T.truthy(type(MUI._actions["pnc.forceLive"]) == "table", "PH Force Live action registered on Core ActorMonitor")
        T.truthy(type(MUI._actions["pnc.heal"]) == "table", "PH Heal action registered on Core ActorMonitor")
        T.truthy(type(RUI._actions["pnc.openRelLab"]) == "table", "PH Graph Lab action registered on Core RelationshipDebugUI")
        T.truthy(type(DebugClient._externalRosterProviders["ProjectHoomans"]) == "function",
            "PH roster provider registered on Core ActorDebugClient")

        -- Verify tab adapter preserves signature and degrades cleanly without live tab hooks
        local tab = CW.GetTab("Skills")
        T.equal(type(tab.render), "function", "PH Skills adapter exposes render hook")
        T.equal(type(tab.setContext), "function", "PH Skills adapter exposes setContext hook")
        local outY = tab.render({ npcId = "npc:1" }, {}, 12)
        T.equal(outY, 12, "render returns topY cleanly when hook is absent")
    end)
end)

return T.finish("map_ui_debug.core_actor_ui_bridge")
