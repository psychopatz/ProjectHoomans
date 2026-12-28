-- Tests player-relative directional bearings, MedicalRescue pure-data Dialogue
-- pools, and Core EventBeatRegistry bridge from ProjectHoomans.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.beat_bridge_and_bearing", function()
    T.test("player_relative_bearing_left_right_behind_ahead", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })
        local Callouts = require("PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_Context")
        T.truthy(type(Callouts.ResolvePlayerRelativeBearing) == "function")

        -- Player facing North (0, -1): screen-Y grows South.
        local playerNorth = { x = 10, y = 10, forwardX = 0, forwardY = -1 }
        T.equal(Callouts.ResolvePlayerRelativeBearing(playerNorth, 10, 5), "ahead of you")
        T.equal(Callouts.ResolvePlayerRelativeBearing(playerNorth, 10, 15), "right behind you")
        T.equal(Callouts.ResolvePlayerRelativeBearing(playerNorth, 5, 10), "to your left")
        T.equal(Callouts.ResolvePlayerRelativeBearing(playerNorth, 15, 10), "to your right")
    end)

    T.test("medical_rescue_pure_data_dialogue_pools_registered", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" },
            { "ProjectHoomans", "shared" },
        })
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        dofile("Contents/mods/ProjectHoomans/common/media/lua/shared/PNC/Dialogue/Social/medical_rescue.lua")
        local required = {
            "ph.medical_rescue.no_rags_notice",
            "ph.medical_rescue.no_rags_curtain",
            "ph.medical_rescue.no_rags_drawer",
            "ph.medical_rescue.scavenge_open",
            "ph.medical_rescue.scavenge_curtain_open",
            "ph.medical_rescue.approach_burn_open",
            "ph.medical_rescue.approach_bleed_open",
            "ph.medical_rescue.stabilized_open",
        }
        for i = 1, #required do
            T.truthy(Dialogue.HasPool(required[i]), "missing pool " .. required[i])
        end
    end)

    T.test("audience_resolve_exposes_live_player_for_dedicated_mp_bearing", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })
        local Audience = require("PNC/ConvoEngine/PNC_SemanticAudienceContext")
        local fakePlayer = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getForwardDirection = function() return { x = 0, y = -1 } end,
            getUsername = function() return "Patz" end,
        }
        local aud = Audience.Resolve(
            { id = "npc_1", x = 10, y = 10, z = 0, isCompanion = true },
            { { id = "player", name = "Patz", isPlayer = true, player = fakePlayer } },
            { includeNearbyPlayer = false, requireAlly = true }
        )
        T.equal(aud.includesPlayer, true)
        T.equal(aud.player, fakePlayer, "Audience.Resolve must expose live player object for Dedicated MP bearings")
    end)
end)

T.finish("beat_bridge_and_bearing")
