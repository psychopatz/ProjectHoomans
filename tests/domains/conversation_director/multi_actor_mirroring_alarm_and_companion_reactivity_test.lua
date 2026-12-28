local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function installMinimalUIStubs(nowBox)
    getCore = function()
        return {
            getScreenWidth = function() return 1280 end,
            getScreenHeight = function() return 720 end,
            getOptionUIFont = function() return nil end,
        }
    end
    getTimeInMillis = function() return nowBox.t end
    getTimestampMs = getTimeInMillis
    getGameTime = function() return { getWorldAgeHours = function() return 72 end } end

    ISPanel = ISPanel or {}
    function ISPanel:derive(name)
        local cls = { _name = name }
        setmetatable(cls, { __index = self })
        return cls
    end
    function ISPanel:new(x, y, w, h)
        local o = { x = x, y = y, width = w, height = h, children = {} }
        setmetatable(o, { __index = self })
        return o
    end
    function ISPanel:initialise() end
    function ISPanel:instantiate() end
    function ISPanel:addToUIManager() end
    function ISPanel:removeFromUIManager() end
    function ISPanel:setVisible(v) self._visible = v end
    function ISPanel:setX(v) self.x = v end
    function ISPanel:setY(v) self.y = v end
    function ISPanel:setWidth(v) self.width = v end
    function ISPanel:setHeight(v) self.height = v end
    function ISPanel:getX() return self.x end
    function ISPanel:getY() return self.y end
    function ISPanel:getWidth() return self.width end
    function ISPanel:getHeight() return self.height end
    function ISPanel:setAlwaysOnTop() end
    function ISPanel:bringToTop() end
    function ISPanel:addChild(c) self.children[#self.children + 1] = c end
    function ISPanel:update() end
    function ISPanel:prerender() end
    function ISPanel:drawRect() end
    function ISPanel:drawRectBorder() end
    function ISPanel:drawText() end
    function ISPanel:drawTextRight() end
    function ISPanel:drawTextCentre() end
    function ISPanel:onKeyRelease() return false end

    package.preload["ISUI/ISPanel"] = function() return ISPanel end
    package.preload["ISUI/ISButton"] = function() ISButton = ISButton or ISPanel:derive("ISButton"); return ISButton end
    package.preload["ISUI/ISTextEntryBox"] = function() ISTextEntryBox = ISTextEntryBox or ISPanel:derive("ISTextEntryBox"); return ISTextEntryBox end
    package.preload["ISUI/ISCollapsableWindow"] = function() ISCollapsableWindow = ISCollapsableWindow or ISPanel:derive("ISCollapsableWindow"); return ISCollapsableWindow end
    package.preload["ISUI/ISUIElement"] = function() ISUIElement = ISUIElement or ISPanel:derive("ISUIElement"); return ISUIElement end
    package.preload["ISUI/ISScrollingListBox"] = function() ISScrollingListBox = ISScrollingListBox or ISPanel:derive("ISScrollingListBox"); return ISScrollingListBox end
    package.preload["ISUI/ISComboBox"] = function() ISComboBox = ISComboBox or ISPanel:derive("ISComboBox"); return ISComboBox end
    package.preload["ISUI/ISTickBox"] = function() ISTickBox = ISTickBox or ISPanel:derive("ISTickBox"); return ISTickBox end
    package.preload["ISUI/ISToolTip"] = function() ISToolTip = ISToolTip or ISPanel:derive("ISToolTip"); return ISToolTip end
    package.preload["ISUI/ISModalDialog"] = function() ISModalDialog = ISModalDialog or ISPanel:derive("ISModalDialog"); return ISModalDialog end
    package.preload["ISUI/ISLabel"] = function() ISLabel = ISLabel or ISPanel:derive("ISLabel"); return ISLabel end
    package.preload["ISUI/ISImage"] = function() ISImage = ISImage or ISPanel:derive("ISImage"); return ISImage end
    package.preload["ISUI/ISUI3DModel"] = function() ISUI3DModel = ISUI3DModel or ISPanel:derive("ISUI3DModel"); return ISUI3DModel end
    package.preload["ISUI/ISSliderPanel"] = function() ISSliderPanel = ISSliderPanel or ISPanel:derive("ISSliderPanel"); return ISSliderPanel end
    package.preload["ISUI/ISRichTextPanel"] = function() ISRichTextPanel = ISRichTextPanel or ISPanel:derive("ISRichTextPanel"); return ISRichTextPanel end
    package.preload["ISUI/ISPanelJoypad"] = function() ISPanelJoypad = ISPanelJoypad or ISPanel:derive("ISPanelJoypad"); return ISPanelJoypad end
    package.preload["ISUI/ISTabPanel"] = function() ISTabPanel = ISTabPanel or ISPanel:derive("ISTabPanel"); return ISTabPanel end
    package.preload["ISUI/ISResizeableButton"] = function()
        ISResizableButton = ISResizableButton or ISPanel:derive("ISResizableButton")
        ISResizeableButton = ISResizableButton
        return ISResizableButton
    end
    package.preload["ISUI/ISResizeWidget"] = function() ISResizeWidget = ISResizeWidget or ISPanel:derive("ISResizeWidget"); return ISResizeWidget end
end

T.suite("conversation_director.multi_actor_mirroring_alarm_and_companion_reactivity", function()
    T.test("relationship_presentation_delegates_to_core_projections", function()
        T.addPackagePaths()
        isServer = function() return false end
        isClient = function() return false end
        getTimeInMillis = function() return 10000 end
        getTimestampMs = getTimeInMillis
        getGameTime = function() return { getWorldAgeHours = function() return 48 end } end
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnServerCommand = { Add = function() end },
            OnClientCommand = { Add = function() end },
            OnResetLua = { Add = function() end },
        }

        local CoreProj = require "PsychopatzCore/Actors/PsychopatzSocialProjections"
        local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
        SocialBonds.RegisterKind("brother", {
            class = "family",
            badge = "BROTHER",
            reciprocal = { male = "brother", female = "sister" },
            immutable = true,
            allowRomance = false,
        })

        require "PNC/Core/Base/PNC_Constants"
        require "PNC/Core/Base/PNC_Core"
        require "PNC/Core/Registry/PNC_Registry"
        require "PNC/Core/Relationships/PNC_RelationshipConstants"
        require "PNC/Core/Relationships/PNC_RelationshipMath"
        require "PNC/Core/Relationships/PNC_RelationshipGraph"
        require "PNC/Core/Relationships/PNC_RelationshipTypes"
        require "PNC/Core/Relationships/PNC_RelationshipRepository"
        local Pres = require "PNC/Core/Relationships/PNC_RelationshipPresentation"

        PNC.Registry.EnsureLoaded()
        PNC.Registry.AddRecord({ id = "carroll_1", name = "Carroll", alive = true, persist = false })
        local oraRec = {
            id = "ora_1",
            name = "Ora",
            alive = true,
            persist = false,
            social = {
                revision = 2,
                relationships = {
                    ["player:local:uuid1"] = {
                        approval = 35,
                        respect = 25,
                        familiarity = 60,
                        state = "friend",
                        bond = { class = "friend", kind = "friend" },
                        memories = {
                            { id = "mem_1", type = "camp_chitchat", approvalEffect = 2, respectEffect = 1, createdAt = 10 },
                            { id = "mem_2", type = "protected_from_attacker", approvalEffect = 12, respectEffect = 10, createdAt = 20, retentionClass = "ANCHOR", permanent = true },
                        },
                        revision = 2,
                    },
                    ["npc:carroll_1"] = {
                        approval = 50,
                        respect = 40,
                        familiarity = 75,
                        state = "friend",
                        bond = { class = "family", kind = "brother" },
                    },
                },
            },
        }
        PNC.Registry.AddRecord(oraRec)

        local summary = Pres.Summarize(oraRec.social.relationships["player:local:uuid1"], true)
        T.truthy(summary ~= nil, "Summarize returns summary")
        T.equal(#(summary.memories or {}), 2, "delegates memory projection to Core")
        T.equal(summary.memories[1].label, "Protected in combat", "humanizes newest anchor memory via Core")

        local circle = CoreProj.ProjectSocialCircle(oraRec, "player:local:uuid1", {
            resolveActor = function(otherID)
                local rec = PNC.Registry.Get(otherID)
                return rec and { name = rec.name, deceased = rec.alive == false } or nil
            end,
            graph = PNC.RelationshipGraph,
        })
        T.equal(#circle, 1, "Core ProjectSocialCircle projects Carroll from oraRec.social")
        T.equal(circle[1].name, "Carroll", "resolves live NPC name from PNC.Registry")
        T.equal(circle[1].bondBadge, "BROTHER", "projects bond badge via Core")
    end)

    T.test("delivery_mirrors_nearby_party_beats_with_identity_safe_labels", function()
        T.addPackagePaths()
        local nowBox = { t = 50000 }
        isServer = function() return false end
        isClient = function() return false end
        installMinimalUIStubs(nowBox)
        local playerObj = {
            getUsername = function() return "Pat" end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            Say = function() end,
        }
        getSpecificPlayer = function() return playerObj end
        getPlayer = getSpecificPlayer
        Events = {
            OnTick = { Add = function() end, Remove = function() end },
            OnServerCommand = { Add = function() end, Remove = function() end },
            OnResetLua = { Add = function() end, Remove = function() end },
        }

        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local FlavorClient = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"
        local Host = require "PsychopatzCore/UI/Conversation/PsychopatzConversationHost"
        require "PNC/Core/Base/PNC_Constants"
        require "PNC/Core/Base/PNC_Core"
        require "PNC/Core/Networking/PNC_Network"
        require "PNC/Conversation/PNC_ConversationDiary"
        require "PNC/Conversation/PNC_SemanticSpeechPresentation_Core"
        require "PNC/Conversation/PNC_SemanticSpeechPresentation_Delivery"

        PNC.Network.ClientState = PNC.Network.ClientState or {}
        PNC.Network.ClientState.npcPresentations = PNC.Network.ClientState.npcPresentations or {}
        local presMap = PNC.Network.ClientState.npcPresentations
        presMap["ora_1"] = { state = "known", displayName = "Ora" }
        presMap["carroll_2"] = { state = "known", displayName = "Carroll" }
        presMap["stranger_3"] = { state = "unknown", canAskName = true, displayName = "SecretName", fallbackLabel = "Stranger" }

        local host = Host.New({
            npcID = "ora_1",
            npcName = "Ora",
            mode = "in_person",
            persistHistory = false,
            groupActorIDs = { ora_1 = true, carroll_2 = true, stranger_3 = true },
            start = "start",
            nodes = { start = { choices = {} } },
        }, { surface = "full", skipLifecycle = true })

        -- 1. Companion Carroll's overhead house alarm beat mirrors into Ora's open conversation
        EventBus.emit(FlavorClient.EVENT_DELIVERED, {
            item = { eventID = "alarm_ev_1", speakerID = "carroll_2", speakerName = "Carroll", source = { kind = "semantic_speech", eventType = "world_event_beat" } },
            message = { speaker = "npc", speakerID = "carroll_2", speakerName = "Carroll", text = "House alarm! Move!", presentationState = { tts = true } },
            text = "House alarm! Move!",
        })
        T.equal(#host.historyPart.messages, 1, "overhead beat from nearby companion mirrors into open conversation log")
        T.equal(host.historyPart.messages[1].speakerName, "Carroll", "labels mirrored line with Carroll")

        -- 2. Unknown nearby stranger never leaks raw SecretName
        EventBus.emit(FlavorClient.EVENT_DELIVERED, {
            item = { eventID = "stranger_ev_1", speakerID = "stranger_3", speakerName = "SecretName", source = { kind = "semantic_speech", eventType = "world_event_beat" } },
            message = { speaker = "npc", speakerID = "stranger_3", speakerName = "SecretName", text = "Hear that siren?", presentationState = { tts = true } },
            text = "Hear that siren?",
        })
        T.equal(#host.historyPart.messages, 2, "nearby participant line appended")
        T.equal(host.historyPart.messages[2].speakerName, "Stranger", "unrevealed stranger name is protected as Stranger")

        -- 3. Distant non-participant does not leak into Ora's conversation log
        EventBus.emit(FlavorClient.EVENT_DELIVERED, {
            item = { eventID = "distant_ev_1", speakerID = "distant_99", speakerName = "FarGuy", source = { kind = "semantic_speech", eventType = "world_event_beat" } },
            message = { speaker = "npc", speakerID = "distant_99", speakerName = "FarGuy", text = "Should not appear", presentationState = { tts = true } },
            text = "Should not appear",
        })
        T.equal(#host.historyPart.messages, 2, "unrelated distant NPC does not leak into active conversation log")

        -- 4. ActiveConversationFor recognizes multi-actor participants via view.host:hasParticipant
        local convAPI = PsychopatzCore.Conversation
        local activeView = { spec = host.spec, host = host }
        convAPI.instance = activeView
        local isActiveCarroll = PNC.SemanticSpeechPresentationInternal.ActiveConversationFor("carroll_2")
        local isActiveDistant = PNC.SemanticSpeechPresentationInternal.ActiveConversationFor("distant_99")
        T.equal(isActiveCarroll, true, "ActiveConversationFor matches nearby participant carroll_2 via host:hasParticipant")
        T.equal(isActiveDistant, false, "ActiveConversationFor rejects distant_99")
        convAPI.instance = nil
        host:close("test_done")
    end)

    T.test("house_alarm_role_override_story_and_fast_following_companion_watchers", function()
        T.addPackagePaths()
        local nowMs = 100000
        local playerRoomName = "outside"
        local playerOutside = true
        local sentPackets = {}

        isServer = function() return false end
        isClient = function() return false end
        getTimeInMillis = function() return nowMs end
        getTimestampMs = getTimeInMillis
        getGameTime = function() return { getWorldAgeHours = function() return 72 end } end

        local playerObj = {
            getOnlineID = function() return 0 end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getUsername = function() return "Pat" end,
            getDisplayName = function() return "Pat" end,
            getDescriptor = function() return { getForename = function() return "Pat" end } end,
            isDead = function() return false end,
            isOutside = function() return playerOutside end,
            isLocalPlayer = function() return true end,
            getCurrentSquare = function()
                return {
                    getRoom = function()
                        if playerRoomName == "outside" then return nil end
                        return { getName = function() return playerRoomName end }
                    end,
                    haveElectricity = function() return true end,
                }
            end,
        }
        getSpecificPlayer = function() return playerObj end
        getPlayer = getSpecificPlayer
        getNumActivePlayers = function() return 1 end
        getOnlinePlayers = function()
            return { size = function() return 1 end, get = function() return playerObj end }
        end

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnWorldSound = { Add = function() end },
            OnAmbientSound = { Add = function() end },
            OnEveryTenMinutes = { Add = function() end },
            OnServerCommand = { Add = function() end },
            OnClientCommand = { Add = function() end },
            OnResetLua = { Add = function() end },
        }
        triggerEvent = function(evName, modId, cmd, args)
            if evName == "OnServerCommand" then
                sentPackets[#sentPackets + 1] = { mod = modId, cmd = cmd, args = args }
            end
        end
        sendServerCommand = function(p, modId, cmd, args)
            sentPackets[#sentPackets + 1] = { player = p, mod = modId, cmd = cmd, args = args }
        end

        local resetModules = {
            "PsychopatzCore/Runtime/PC_RuntimeRole",
            "PsychopatzCore/Runtime/PC_Players",
            "PsychopatzCore/Runtime/PC_Transport",
            "PNC/Core/Base/PNC_Core",
            "PNC/Core/Networking/PNC_Network",
            "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social",
            "PNC/ConvoEngine/PNC_SemanticSpeechTransport_Resolve",
            "PNC/ConvoEngine/PNC_SemanticSpeechTransport",
            "PNC/ConvoEngine/PNC_SemanticBeatContext",
            "PNC/ConvoEngine/PNC_SemanticDialogueBeats",
            "PNC/ConvoEngine/PNC_SemanticDialogueBeats_Environment",
            "PNC/ConvoEngine/PNC_ConvoSessionService",
            "PNC/ConvoEngine/Beats/PNC_SemanticBeats_StateWatcher",
            "PNC/ConvoEngine/Beats/PNC_SemanticBeats_DefaultWatchers",
            "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WeatherAndExposure",
            "PNC/ConvoEngine/Beats/PNC_SemanticBeats_HouseAlarm",
        }
        for i = 1, #resetModules do package.loaded[resetModules[i]] = nil end

        require "PsychopatzCore/Runtime/PC_RuntimeRole"
        require "PsychopatzCore/Runtime/PC_Players"
        require "PsychopatzCore/Runtime/PC_Transport"
        local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
        require "PNC/Dialogue/World/crisis_and_encounters"
        require "PNC/Dialogue/World/weather_and_rooms"
        require "PNC/Dialogue/Stories/world_and_camp"

        T.truthy(Stories.Get("convo.event.house_alarm") ~= nil, "convo.event.house_alarm story is registered")
        T.equal(#Stories.Get("convo.event.house_alarm").choices, 3, "convo.event.house_alarm defines 3 distinct tactical choices")

        require "PNC/Core/Base/PNC_Constants"
        require "PNC/Core/Base/PNC_Core"
        require "PNC/Core/Registry/PNC_Registry"
        require "PNC/Core/Spatial/PNC_SpatialIndex"
        require "PNC/Core/Perception/PNC_Perception"
        require "PNC/Core/Behaviors/PNC_Behavior_Common"
        require "PNC/Core/Networking/PNC_Network"
        require "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social"
        require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        require "PNC/ConvoEngine/SpeechRealization"
        require "PNC/ConvoEngine/Social/Reaction"
        local Transport = require "PNC/ConvoEngine/PNC_SemanticSpeechTransport"
        local BC = require "PNC/ConvoEngine/PNC_SemanticBeatContext"
        local Beats = require "PNC/ConvoEngine/PNC_SemanticDialogueBeats"
        require "PNC/ConvoEngine/PNC_SemanticDialogueBeats_Environment"
        local SessSvc = require "PNC/ConvoEngine/PNC_ConvoSessionService"
        require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_StateWatcher"
        require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_DefaultWatchers"
        require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_WeatherAndExposure"
        require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_HouseAlarm"

        local ora = {
            id = "ora_1", name = "Ora", fullName = "Ora Vance",
            tacticalClass = "friendly", factionID = "colonists",
            ownerUsername = "Pat", ownerOnlineID = 0, recruited = true, persist = false,
            x = 12, y = 10, z = 0, alive = true, presenceState = "live",
            isOutside = true, roomName = "",
            orderSpec = { kind = "follow", ownerUsername = "Pat", ownerOnlineID = 0 },
            runtime = { followOrderActive = true, target = { kind = "zombie" } },
        }
        local carroll = {
            id = "carroll_2", name = "Carroll", fullName = "Carroll Vance",
            tacticalClass = "friendly", factionID = "colonists",
            ownerUsername = "Pat", ownerOnlineID = 0, recruited = true, persist = false,
            x = 13, y = 10, z = 0, alive = true, presenceState = "live",
            isOutside = true, roomName = "",
            orderSpec = { kind = "follow", ownerUsername = "Pat", ownerOnlineID = 0 },
            runtime = { followOrderActive = true },
        }
        PNC.Registry.EnsureLoaded()
        if type(PNC.SpatialIndex.Clear) == "function" then PNC.SpatialIndex.Clear() end
        PNC.Registry.AddRecord(ora)
        PNC.Registry.AddRecord(carroll)
        if type(PNC.SpatialIndex.UpdateNPC) == "function" then
            PNC.SpatialIndex.UpdateNPC(ora)
            PNC.SpatialIndex.UpdateNPC(carroll)
        end

        -- 1. Explicit opts.role overrides stale context.combatReactionRole for house_alarm_open / reply
        local openText, openRes = Transport.ResolveLine(carroll, {
            eventType = "world_event_beat",
            eventID = "ha_role_1",
            poolID = "semantic.world.alarm.react",
            role = "house_alarm_open",
            context = { combatReactionRole = "stale_wrong_role" },
        })
        T.truthy(type(openText) == "string" and openText ~= "", "house_alarm_open resolves non-empty text")
        T.equal(openRes and openRes.realizationID, "wc_al_open", "opts.role overrides stale combatReactionRole to exact wc_al_open")

        -- 1b. Dialogue-selected combat callouts preserve exact role (never overwritten by unconditioned ConvoPlanFamily pool)
        require "PNC/Dialogue/Combat/callouts_and_horde"
        local swarmText, swarmRes = Transport.ResolveLine(carroll, {
            eventType = "combat_ally_warn_callout",
            eventID = "swarm_role_1",
            act = "WARN",
            topic = "combat",
            role = "swarm_help",
            context = { semanticThreatClass = "zombie", combatReactionStyle = "shaken" },
        })
        T.truthy(type(swarmText) == "string" and swarmText ~= "", "swarm_help resolves non-empty text")
        T.truthy(string.find(tostring(swarmRes and swarmRes.realizationID or ""), "swhl", 1, true),
            "swarm_help selects exact swarm_help variant id")
        T.falsy(string.find(swarmText, "mag", 1, true) or string.find(swarmText, "Thanks", 1, true),
            "swarm_help is never overwritten with reloading or rescue-thanks prose")

        -- 1c. Colonist proximity greetings never bleed DynamicTrading merchant lines
        require "PsychopatzCore/Dialogue/Social/opening"
        local CompanionSpeech = require "PNC/ConvoEngine/CompanionSpeech"
        local greetRes = CompanionSpeech.ResolveGreeting({
            npcID = "ora_1",
            eventID = "greet_colonist_1",
            npcType = "colonist",
            actorRole = "colonist",
            relationshipTier = "friendly",
            relationshipState = "friend",
            socialStyle = "friendly",
        })
        T.truthy(greetRes and type(greetRes.fallback) == "string" and greetRes.fallback ~= "", "colonist greeting resolves")
        T.falsy(string.find(greetRes.fallback, "customer", 1, true) or string.find(greetRes.fallback, "Buying, selling", 1, true),
            "colonist greeting never returns merchant sales prose")

        -- 2. BuildWorldThread honors allowInCombat=true AND Beats.Pump delivers Turn 2 even while Turn 2 speaker has runtime.target
        local plan = Beats.BuildWorldThread(ora, carroll, {
            refPrefix = "world:alarm_test",
            family = "world_house_alarm",
            poolID = "semantic.world.alarm.react",
            eventType = "world_event_beat",
            openRole = "house_alarm_open",
            replyRole = "house_alarm_reply",
            allowInCombat = true,
            delayMs = 500,
        })
        T.truthy(plan ~= nil, "BuildWorldThread does not drop house alarm when allowInCombat=true")
        T.equal(plan.opening.allowInCombat, true, "propagates allowInCombat onto opening turn")

        carroll.runtime.target = { kind = "zombie" }
        local pkBeforeCombatThread = #sentPackets
        local tidCombat, startedCombat = Beats.StartThread(plan, nowMs, { now = nowMs })
        T.equal(startedCombat, true, "allowInCombat thread starts cleanly")
        T.truthy(tidCombat ~= nil and #sentPackets > pkBeforeCombatThread, "allowInCombat opening delivered while ora has target")
        local pkAfterOpen = #sentPackets
        Beats.Pump(nowMs + 1000)
        T.truthy(#sentPackets > pkAfterOpen, "Beats.Pump delivers Turn 2 of allowInCombat thread even when carroll has runtime.target")
        carroll.runtime.target = nil

        -- 2b. SpeechRealization.Apply short-circuits dialogueResolved=true responses without overwriting
        local SR = require "PNC/ConvoEngine/SpeechRealization"
        local preserved = SR.Apply({
            dialogueResolved = true,
            templateID = "semantic.combat.ally_warn.callout.zombie",
            fallback = "Exact Dialogue-resolved line.",
        }, { npcID = "carroll_2" })
        T.equal(preserved.fallback, "Exact Dialogue-resolved line.", "SpeechRealization.Apply never overwrites dialogueResolved lines")

        -- 3. Real OnHouseAlarmSignal launches real ConvoSessionService convo.event.house_alarm circle and schedules urgent allowInCombat steps
        ora.runtime.target = nil
        Beats.ResetHouseAlarmRuntime()
        local okAlarm, alarmRes = Beats.OnHouseAlarmSignal(12, 10, 0, nowMs + 5000)
        T.equal(okAlarm, true, "OnHouseAlarmSignal succeeds")
        T.equal(alarmRes, "convo.event.house_alarm", "launches real convo.event.house_alarm ConvoSession circle")
        T.truthy(SessSvc._sessionByActor["ora_1"] ~= nil or SessSvc._sessionByActor["carroll_2"] ~= nil,
            "real ConvoSessionService tracks active house alarm session for participants")
        local foundUrgentStep = false
        for i = 1, #(Beats.PendingTurns or {}) do
            local pt = Beats.PendingTurns[i]
            if pt and pt.tag == SessSvc.STEP_TAG and pt.allowInCombat == true then
                foundUrgentStep = true
                break
            end
        end
        T.equal(foundUrgentStep, true, "urgent ConvoSessionService schedules follow-up step with allowInCombat=true")

        -- 4. Following companions react to player's entered room on 10s CheckEnvironment even with stale active_skirmish
        if PNC.Perception and type(PNC.Perception.RecordTeamSkirmish) == "function" then
            PNC.Perception.RecordTeamSkirmish("colonists", nowMs)
        elseif PNC.Perception and type(PNC.Perception.TeamSkirmishes) == "table" then
            PNC.Perception.TeamSkirmishes["colonists"] = { activeUntil = nowMs + 60000 }
        end

        local packetsBefore = #sentPackets
        Beats.LastWeather = "clear"
        Beats.NextEnvCheckAt = 0
        playerRoomName = "kitchen"
        playerOutside = false
        -- Companion ora is still outside doorway (ora.isOutside = true), player stepped into kitchen
        local fastFired = Beats.CheckEnvironment(nowMs + 11000)
        T.equal(fastFired, true, "10s CheckEnvironment fires fast room_entered watcher using followed player room despite stale active_skirmish")
        T.truthy(#sentPackets > packetsBefore, "delivered room notice beat packet over real PC_Transport")
    end)

    T.test("one_on_one_conversation_isolates_nearby_ambient_chatter_to_nameplates", function()
        T.addPackagePaths()
        local nowBox = { t = 75000 }
        isServer = function() return false end
        isClient = function() return false end
        installMinimalUIStubs(nowBox)
        local playerObj = {
            getUsername = function() return "PsychoPatz" end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            Say = function() end,
        }
        getSpecificPlayer = function() return playerObj end
        getPlayer = getSpecificPlayer
        Events = {
            OnTick = { Add = function() end, Remove = function() end },
            OnServerCommand = { Add = function() end, Remove = function() end },
            OnResetLua = { Add = function() end, Remove = function() end },
        }

        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local FlavorClient = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"
        local Message = require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
        local Host = require "PsychopatzCore/UI/Conversation/PsychopatzConversationHost"
        require "PNC/Core/Base/PNC_Constants"
        require "PNC/Core/Base/PNC_Core"
        require "PNC/Core/Networking/PNC_Network"
        require "PNC/Conversation/PNC_ConversationDiary"
        require "PNC/Conversation/PNC_SemanticSpeechPresentation_Core"
        require "PNC/Conversation/PNC_SemanticSpeechPresentation_Delivery"
        local NameplateSpeech = require "PNC/UI/Nameplates/PNC_NameplateSpeech"
        NameplateSpeech.Clear()

        PNC.Network.ClientState = PNC.Network.ClientState or {}
        PNC.Network.ClientState.npcPresentations = PNC.Network.ClientState.npcPresentations or {}
        local presMap = PNC.Network.ClientState.npcPresentations
        presMap["mitzi_1"] = { state = "known", displayName = "Mitzi" }
        presMap["cyrus_2"] = { state = "known", displayName = "Cyrus" }
        presMap["yi_3"] = { state = "known", displayName = "Yi Patz" }
        -- Place Cyrus and Yi right next to the player (within 2 tiles, well inside old 14-tile radius)
        PNC.Network.ClientState.npcSnapshots = PNC.Network.ClientState.npcSnapshots or {}
        local snapMap = PNC.Network.ClientState.npcSnapshots
        snapMap["mitzi_1"] = { id = "mitzi_1", alive = true, x = 11, y = 10, z = 0 }
        snapMap["cyrus_2"] = { id = "cyrus_2", alive = true, x = 11, y = 11, z = 0 }
        snapMap["yi_3"] = { id = "yi_3", alive = true, x = 10, y = 12, z = 0 }

        -- Standard 1-on-1 conversation host with Mitzi (no squadMembers, no groupActorIDs)
        local host = Host.New({
            npcID = "mitzi_1",
            npcName = "Mitzi",
            mode = "in_person",
            persistHistory = false,
            matchActorID = function(aKey, sKey)
                return tostring(aKey or "") == "mitzi_1"
                    or (sKey ~= nil and sKey ~= "" and tostring(sKey) == "mitzi_1")
            end,
            start = "start",
            nodes = { start = { choices = {} } },
        }, { surface = "full", skipLifecycle = true })

        local convAPI = PsychopatzCore.Conversation
        convAPI.instance = { spec = host.spec, host = host, session = host.session }

        -- Verify strict 1-on-1 host ownership: nearby Cyrus and Yi do NOT match Mitzi's host
        T.equal(convAPI.GetActiveHost("mitzi_1"), host, "GetActiveHost matches target Mitzi")
        T.equal(convAPI.GetActiveHost("cyrus_2"), nil, "GetActiveHost does NOT match nearby bystander Cyrus")
        T.equal(convAPI.GetActiveHost("yi_3"), nil, "GetActiveHost does NOT match nearby bystander Yi")
        T.equal(host:getAmbientMirrorPolicy(), "none", "1-on-1 host uses ambientMirrorPolicy=none")

        -- Emit ambient gossip lines for Cyrus and Yi (both Message.Publish for nameplates and EVENT_DELIVERED for delivery sink)
        local cyrusMsg = Message.New({
            messageID = "social-flavor:gossip_cyrus_1",
            conversationID = "ambient",
            speaker = "npc",
            speakerID = "cyrus_2",
            speakerName = "Cyrus",
            speakerKind = "npc",
            npcUUID = "cyrus_2",
            text = "Save the scary stories - keep your eyes on the treeline instead.",
            presentationState = { nameplate = true, conversationUI = false },
        })
        Message.Publish(cyrusMsg)
        EventBus.emit(FlavorClient.EVENT_DELIVERED, {
            item = { eventID = "gossip_cyrus_1", speakerID = "cyrus_2", speakerName = "Cyrus", source = { kind = "social_flavor", eventType = "gossip" } },
            message = cyrusMsg,
            text = cyrusMsg.text,
        })

        local yiMsg = Message.New({
            messageID = "social-flavor:gossip_yi_1",
            conversationID = "ambient",
            speaker = "npc",
            speakerID = "yi_3",
            speakerName = "Yi Patz",
            speakerKind = "npc",
            npcUUID = "yi_3",
            text = "Alright, dropping it. Eyes on the perimeter.",
            presentationState = { nameplate = true, conversationUI = false },
        })
        Message.Publish(yiMsg)
        EventBus.emit(FlavorClient.EVENT_DELIVERED, {
            item = { eventID = "gossip_yi_1", speakerID = "yi_3", speakerName = "Yi Patz", source = { kind = "social_flavor", eventType = "gossip" } },
            message = yiMsg,
            text = yiMsg.text,
        })

        -- 1-on-1 CONVERSATION LOG must have ZERO ambient bleed
        T.equal(#host.historyPart.messages, 0, "nearby bystander gossip never bleeds into 1-on-1 CONVERSATION LOG")

        -- Overhead nameplates must STILL display Cyrus and Yi's lines in the world
        local cyrusPlate = NameplateSpeech.Get("cyrus_2")
        local yiPlate = NameplateSpeech.Get("yi_3")
        T.truthy(cyrusPlate ~= nil, "Cyrus ambient speech stays on overhead nameplate")
        T.equal(cyrusPlate.text, "Save the scary stories - keep your eyes on the treeline instead.", "Cyrus nameplate text preserved")
        T.truthy(yiPlate ~= nil, "Yi ambient speech stays on overhead nameplate")
        T.equal(yiPlate.text, "Alright, dropping it. Eyes on the perimeter.", "Yi nameplate text preserved")

        -- Direct conversation turn with Mitzi still appends cleanly to 1-on-1 log
        host.session:append("npc", "Holding together alright?")
        T.equal(#host.historyPart.messages, 1, "direct target turn appends to 1-on-1 CONVERSATION LOG")
        T.equal(host.historyPart.messages[1].speakerID, "mitzi_1", "direct turn belongs to target Mitzi")

        -- Source regression guard: BuildDefinition must NOT reintroduce proximity earshot matching
        local builderSrc = T.read("runtime_client", "PNC/Conversation/Definition/PNC_ConversationDefinition_Builder.lua")
        T.equal(string.find(builderSrc, "isNearbyConversationParticipant", 1, true), nil,
            "BuildDefinition does not use proximity earshot matcher for 1-on-1 conversations")

        convAPI.instance = nil
        NameplateSpeech.Clear()
        host:close("test_done")
    end)
end)

return T.finish("conversation_director.multi_actor_mirroring_alarm_and_companion_reactivity")
