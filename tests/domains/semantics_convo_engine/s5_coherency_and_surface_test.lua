-- Non-mocked S5 tests for ProjectHoomans coherency wiring:
--   * WorkingMemory QUD push / resolve / clear round-trip
--   * SocialDefaultRouter disambiguate & OOD clarification pools
--   * ConvoLifecycle.ResolveFarewell clears QUD cleanly
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.s5_coherency_and_surface", function()
    T.test("qud_push_resolve_and_lifecycle_farewell_clear", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" },
            { "ProjectHoomans", "shared" },
        })
        local WM = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
        local Lifecycle = require("PsychopatzCore/ConvoEngine/ConvoLifecycle")
        local wm = WM.New()
        WM.PushQUD(wm, { kind = "HEALTH_CHECK", ttlTurns = 2 })
        T.truthy(WM.GetActiveQUD(wm) ~= nil, "QUD must be active after PushQUD")
        local res = WM.ResolveQUD(wm, "just a scratch")
        T.truthy(type(res) == "table" and res.polarity == "OK", "HEALTH_CHECK QUD resolves 'just a scratch'")
        T.falsy(WM.GetActiveQUD(wm), "QUD clears after resolution")

        WM.PushQUD(wm, { kind = "PROPOSAL", topic = "loot", ttlTurns = 2 })
        Lifecycle.ResolveFarewell({ id = "npc_s5" }, { workingMemory = wm, actorID = "npc_s5", playerID = "p_s5" })
        T.falsy(WM.GetActiveQUD(wm), "ConvoLifecycle.ResolveFarewell must clear active QUD")
    end)

    T.test("social_default_router_disambiguate_and_ood_resolve", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" },
            { "ProjectHoomans", "shared" },
        })
        local Router = require("PsychopatzCore/ConvoEngine/SocialDefaultRouter")
        require("PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
        local disambig = Router.ResolveClarify("disambiguate", {
            npcID = "npc_d",
            feelingFamily = "baseline",
            tokens = { ["slot.entity_name"] = "Dennis", ["target.he_she"] = "he", ["target.him_her"] = "him" },
        })
        T.truthy(type(disambig) == "table" and type(disambig.text) == "string" and #disambig.text > 5, "disambiguate reply must be grounded")
        T.equal(disambig.poolID, "social.clarify.disambiguate")

        local ood = Router.ResolveClarify("ood", { npcID = "npc_o", feelingFamily = "baseline" })
        T.truthy(type(ood) == "table" and type(ood.text) == "string" and #ood.text > 5, "ood reply must be grounded")
        T.equal(ood.poolID, "social.clarify.ood")
        T.falsy(string.find(ood.text, "{lex.", 1, true), "ood reply must not contain unexpanded {lex.*} tokens")
    end)
end)

T.finish("semantics_convo_engine.s5_coherency_and_surface")
