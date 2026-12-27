-- Contract guard for ProjectHoomans Root Lander schema:
--   1. Every TopicRegistry root choice must declare modes (in_person / radio).
--   2. Zero *_confirm or *_cancel confirmation rows may live on the root lander.
--   3. Radio vs in_person role filtering works cleanly with zero duplicate IDs.

local kernel = require "tools.test_kernel.lua.kernel"
local T = kernel.forMod("ProjectHoomans")

T.addPackagePaths()

local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
local RootChoices = require "PNC/ConvoEngine/Topics/RootChoices"

T.suite("conversation_director.convo_lander_contract_guard", function()
    T.test("all_root_choices_declare_modes_and_forbid_confirm_cancel_bleed", function()
        RootChoices.Register({ force = true })
        local map = TopicRegistry.ByOwner[RootChoices.OWNER]
        T.equal(type(map) == "table", true, "ProjectHoomans root choices registered")

        local count = 0
        for id, record in pairs(map) do
            count = count + 1
            T.equal(type(record.modes) == "table", true,
                "root choice '" .. tostring(id) .. "' must declare modes (in_person/radio)")
            local cid = record.choice and tostring(record.choice.id or "") or ""
            local isConfirmOrCancel = (string.find(cid, "_confirm", 1, true) ~= nil)
                or (string.find(cid, "_cancel", 1, true) ~= nil)
            T.equal(isConfirmOrCancel, false,
                "confirmation/cancel choice '" .. cid .. "' must use Session:openConfirmBranch, never RootChoices")
        end
        T.equal(count >= 10, true, "expected at least 10 registered root choices")
    end)

    T.test("radio_vs_in_person_lander_filtering_and_zero_duplicate_ids", function()
        RootChoices.Register({ force = true })

        local function idSet(rows)
            local set = {}
            for i = 1, #rows do
                local id = tostring(rows[i].id or "")
                T.equal(set[id], nil, "duplicate root choice id: " .. id)
                set[id] = true
            end
            return set
        end

        local radioColonist = TopicRegistry.BuildChoices(RootChoices.OWNER, {
            npcID = "npc_1",
            recruited = true,
            isRadioCompanion = true,
            mode = "radio",
            channel = "radio",
        }, { liveComposer = true })
        local radioIDs = idSet(radioColonist)
        T.equal(radioIDs["pnc.radio.check_in"], true, "radio colonist includes check_in")
        T.equal(radioIDs["pnc.radio.return_home"], true, "radio colonist includes return_home")
        T.equal(radioIDs["pnc.radio.follow_me"], true, "radio colonist includes follow_me")
        T.equal(radioIDs["disband"], nil, "radio colonist excludes in_person-only disband")
        T.equal(radioIDs["recruit"], nil, "radio colonist excludes in_person-only recruit")
        T.equal(radioIDs["goodbye"], true, "radio colonist includes goodbye")

        local inPersonColonist = TopicRegistry.BuildChoices(RootChoices.OWNER, {
            npcID = "npc_1",
            recruited = true,
            mode = "in_person",
            channel = "in_person",
        }, { liveComposer = true })
        local liveIDs = idSet(inPersonColonist)
        T.equal(liveIDs["disband"], true, "in_person colonist includes disband")
        T.equal(liveIDs["pnc.radio.check_in"], nil, "in_person colonist excludes radio-only check_in")
        T.equal(liveIDs["pnc.radio.follow_me"], nil, "in_person colonist excludes radio-only follow_me")
    end)
end)

return T.finish("conversation_director.convo_lander_contract_guard")
