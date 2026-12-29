-- Non-mocked ProjectHoomans tests verifying:
-- 1. Single Core Events.OnDeviceText listener (zero duplicate PH listener/publish),
--    PNC_BroadcastClassifier Core delegation, and SpatialIndex.QueryNPCs PAD wave.
-- 2. PH 18 GossipTemplates/** registered into Core PsychopatzCore.Gossip thin delegate.
-- 3. ActorDialogueProfile delegates kinship to Core SocialBonds (no duplicate table).
-- 4. ConversationSwitchAndFarewell pumps pending switches via Core TickBus (0 OnTick).
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.single_device_text_and_core_gossip", function()
    T.test("sole_core_on_device_text_and_spatial_pad_wave", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })
        local deviceTextHandlers = {}
        _G.Events = {
            OnDeviceText = { Add = function(fn) deviceTextHandlers[#deviceTextHandlers + 1] = fn end },
            OnTick = { Add = function() end },
            EveryTenMinutes = { Add = function() end },
            EveryHours = { Add = function() end },
        }

        local EngineSignals = require("PsychopatzCore/Events/PC_EngineSignals")
        local WKG = require("PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge")
        local Digest = require("PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest")
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        WKG.Reset()
        Digest.Reset()
        Feeling.Reset()
        EngineSignals._hookedEvents = {}

        local WorldObjects = require("PNC/ConvoEngine/Beats/PNC_SemanticBeats_WorldObjects")
        local Classifier = require("PNC/ConvoEngine/Beats/PNC_BroadcastClassifier")
        require("PNC/ConvoEngine/Beats/PNC_SemanticBeats_Television")

        T.equal(#deviceTextHandlers, 1, "strictly 1 Events.OnDeviceText listener (Core sole owner)")
        T.truthy(type(WorldObjects) == "table", "WorldObjects module loaded")

        -- PNC_BroadcastClassifier delegates cleanly to Core BroadcastDigest.
        local cls = Classifier.Classify(nil, "", "Reports indicate the military perimeter near Louisville has collapsed.", nil, { channelName = "Triple-N" })
        T.equal(cls.place, "Louisville")
        T.equal(cls.theme, "news_outbreak")

        -- Use the REAL PNC_SpatialIndex (zero first-party mocks!) and fire the sole OnDeviceText hook.
        require("PNC/Core/Base/PNC_Core")
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Spatial/PNC_SpatialIndex")
        local SpatialIndex = PNC.SpatialIndex
        local timidNpc = { id = "ph_timid_1", actorID = "ph_timid_1", x = 100, y = 100, alive = true, personality = { bravery = 18, aggression = 20 } }
        local braveNpc = { id = "ph_brave_1", actorID = "ph_brave_1", x = 101, y = 100, alive = true, personality = { bravery = 88, aggression = 80 } }
        SpatialIndex.UpdateNPC(timidNpc)
        SpatialIndex.UpdateNPC(braveNpc)
        deviceTextHandlers[1]("guid_tv", "", 100, 100, 0, "Reports indicate the military perimeter near Louisville has collapsed.", {
            getDeviceData = function()
                return {
                    getIsTelevision = function() return true end,
                    getChannel = function() return 200 end,
                    getChannelName = function() return "Triple-N" end,
                }
            end,
        })
        SpatialIndex.RemoveNPC("ph_timid_1")
        SpatialIndex.RemoveNPC("ph_brave_1")
        local fT = Feeling.Resolve(timidNpc, { actor = timidNpc, actorID = "ph_timid_1", worldAgeHours = 0 })
        local fB = Feeling.Resolve(braveNpc, { actor = braveNpc, actorID = "ph_brave_1", worldAgeHours = 0 })
        T.truthy(fT.pad.d < 0, "timid listening NPC receives negative dominance shift")
        T.truthy(fB.pad.d > 0, "brave listening NPC receives positive dominance shift")
        T.truthy(WKG.KnowledgeState.byActor["ph_timid_1"] ~= nil, "timid NPC acquired 1-string factID reference")
    end)

    T.test("core_gossip_delegation_kinship_and_tickbus_switch", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })
        local CoreGossip = require("PsychopatzCore/WorldKnowledge/PsychopatzGossip")
        require("PNC/Core/Base/PNC_Core")
        require("PNC/Conversation/Memory/PNC_ConversationMemory")
        require("PNC/Conversation/Memory/PNC_ConversationMemory_Gossip")
        local gossipFiles = {
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Negative/Suspicion/ChangingStory/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Negative/Warning/Danger/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Negative/Warning/Abandonment/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Negative/Mockery/LostGear/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Negative/Mockery/Retreat/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Positive/Praise/Helping/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Positive/Praise/Rescue/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Positive/Praise/Protection/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Positive/Sympathy/Loss/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Death/Sacrifice/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Death/CorpseReaction/Friend/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Death/CorpseReaction/Hostile/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Death/CorpseReaction/Relative/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Death/CorpseReaction/Comrade/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Death/CorpseReaction/Neutral/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Death/Report/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Neutral/Sighting/01_PNC_GossipTemplate",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Neutral/Survival/HordeAttack/01_PNC_GossipTemplate",
        }
        for i = 1, #gossipFiles do
            T.load("ProjectHoomans", "common_shared", gossipFiles[i] .. ".lua")
        end
        local Memory = PNC.Conversation.Memory
        local allPH = CoreGossip.GetTemplates({ mod = "ProjectHoomans" })
        T.truthy(#allPH >= 18, "PH 18 GossipTemplates registered into Core Gossip (got " .. tostring(#allPH) .. ")")
        local tpl = Memory.SelectGossipTemplate(allPH[1].event, "ph_gossip_seed_1", "salt1")
        T.truthy(type(tpl) == "table" and tpl.id ~= nil, "PH gossip thin delegate selects template via Core Gossip")

        -- ActorDialogueProfile has zero duplicate KINSHIP_TERMS table (delegates to Core).
        local srcProfile = T.read("ProjectHoomans", "shared", "PNC/ConvoEngine/ActorDialogueProfile.lua")
        T.falsy(string.find(srcProfile, "KINSHIP_TERMS%s*=") ~= nil, "duplicate KINSHIP_TERMS table removed from ActorDialogueProfile")

        -- ConversationSwitchAndFarewell uses Core TickBus (zero raw Events.OnTick.Add call).
        local srcSwitch = T.read("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/ConversationSwitchAndFarewell.lua")
        T.falsy(string.find(srcSwitch, "Events%.OnTick%.Add%s*%(") ~= nil, "ConversationSwitchAndFarewell moved off raw Events.OnTick.Add")
        T.truthy(string.find(srcSwitch, "TickBus", 1, true) ~= nil, "ConversationSwitchAndFarewell uses PsychopatzCore.TickBus")
    end)
end)

T.finish()
