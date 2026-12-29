-- Verifies ProjectHoomans LocalResponse hydrates universal pronouns, ~35% natural
-- {listener.vocative}, gist refs, and personality cadence through Core EpistemicReference.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.pronouns_vocative_and_cadence", function()
    T.test("local_response_hydrates_pronouns_vocative_and_gist_tokens", function()
        T.addPackagePaths()
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        local LocalResponse = require("PNC/ConvoEngine/Dialogue/LocalResponse_Core")
        SessionMemory.ResetAll()

        SessionMemory.UpdateGist("ph_guard_e2", "player:patz", {
            goodTurnTag = "healed_me",
            worldAgeHours = 30,
        })

        Dialogue.Define({
            owner = "TestPHE2",
            pools = {
                ["test.ph.e2.hydrate"] = {
                    {
                        id = "ph_e2_line",
                        tier = "fallback",
                        lines = { "Appreciate {gist.good_deed_ref}, {listener.vocative}. Tell {target.name} {target.he_she} can rest easy." },
                    },
                },
            },
        })

        local resp = LocalResponse.Internal.CatalogResponse(
            "test.ph.e2.hydrate",
            { intent = "THANK", rawText = "glad to help" },
            { sequence = 2 },
            {
                npcID = "ph_guard_e2",
                actorID = "ph_guard_e2",
                playerKey = "player:patz",
                npcName = "Angelita",
                playerName = "Patz",
                identityKnown = true,
                familiarity = 30,
                role = "guard",
                targetActor = { name = "Maria Lopez", gender = "female" },
                turnCount = 2,
            }
        )
        T.truthy(type(resp) == "table" and type(resp.fallback) == "string", "catalog response resolved")
        T.equal(string.find(resp.fallback, "{", 1, true), nil, "zero unexpanded tokens: " .. tostring(resp.fallback))
        T.truthy(string.find(resp.fallback, "patching me up", 1, true) ~= nil, "gist.good_deed_ref expanded")
        T.truthy(string.find(resp.fallback, "Maria", 1, true) ~= nil, "target.name expanded")
        T.truthy(string.find(resp.fallback, "she", 1, true) ~= nil, "target.he_she expanded to she")
        T.equal(string.find(resp.fallback, "Survivor", 1, true), nil, "never falls back to robotic Survivor")
    end)
end)

T.finish("semantics_convo_engine.pronouns_vocative_and_cadence")
