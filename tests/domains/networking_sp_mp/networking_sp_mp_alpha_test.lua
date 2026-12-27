-- Consolidated ProjectHoomans domain test suite: networking_sp_mp/networking_sp_mp_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("networking_sp_mp.networking_sp_mp_alpha", function()
    T.test("animation_debug_snapshot_gate", function()
        -- uses shared kernel T
        local LUA_ROOT =
            T.path("ProjectHoomans", "client", "")
        local FILE = LUA_ROOT .. "PNC/PresenceSync/PresenceVisuals/"
            .. "PNC_ClientPresenceVisuals.lua"

        T.addPackagePaths()

        local maintained = 0
        local locomotionWrites = 0
        local humanizedWrites = 0
        local femaleWrites = 0
        local previewEnabled = true
        local traceBegins = {}
        local modData = {}
        local variables = {}
        local body = {
            isDead = function() return false end,
            getModData = function() return modData end,
            setVariable = function(_, name, value)
                variables[name] = value
            end,
            setFemaleEtc = function(_, value)
                femaleWrites = femaleWrites + 1
                variables.female = value
            end,
            isFemale = function() return variables.female == true end,
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                BODY_TAG_VERSION = 1,
                BODY_SHELL_VERSION = 1,
            },
            Core = {
                Now = function() return 5000 end,
            },
            ClientPresenceSync = {
                Internal = {
                    LogClientMotionDebug = function() end,
                },
            },
            Animation = {
                Apply = function() locomotionWrites = locomotionWrites + 1 end,
            },
            AnimationTrace = {
                Begin = function(_, info)
                    traceBegins[#traceBegins + 1] = info
                end,
                Sample = function() end,
            },
            LiveBodyControl = {
                MaintainHumanizedBody = function()
                    humanizedWrites = humanizedWrites + 1
                end,
            },
            AnimationDebugPlayer = {
                IsPreviewing = function(candidate)
                    return previewEnabled and candidate == body
                end,
                Maintain = function(candidate, now)
                    T.truthy(candidate == body, "wrong preview body")
                    T.truthy(now == 5000, "wrong preview time")
                    maintained = maintained + 1
                end,
            },
        }

        T.load(FILE)
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody({
            id = "debug-npc",
            presenceState = "live",
            isFemale = true,
            visualState = {
                moving = true,
                anim = "Run",
                nativeMoveActive = true,
            },
        }, body, true)

        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody({
            id = "debug-npc",
            presenceState = "live",
            isFemale = true,
            visualState = {
                moving = true,
                anim = "Run",
                nativeMoveActive = true,
            },
        }, body, true)

        T.truthy(maintained == 2, "debug player did not retain snapshot ownership")
        T.equal(femaleWrites, 1,
            "repeated debug snapshots reset the native voice identity")
        T.truthy(humanizedWrites == 0, "normal body maintenance raced debug playback")
        T.truthy(locomotionWrites == 0, "snapshot locomotion overwrote debug playback")
        T.truthy(variables.PNCActor == true, "NPC identity variable was not maintained")
        T.truthy(variables.PNCLive == true, "live identity variable was not maintained")
        T.truthy(modData.PNC_UUID == "debug-npc", "body identity tag was not maintained")
        T.truthy(modData.PNC_NPC == true, "NPC body tag was not maintained")

        previewEnabled = false
        modData.PNC_ClientAttackKey = nil
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody({
            id = "debug-npc",
            presenceState = "live",
            combatDebugState = {},
            visualState = {
                attackActive = true,
                attackAnim = "Attack1H1",
                attackFinishAt = 6000,
            },
        }, body, true)
        T.equal(#traceBegins, 0,
            "combat snapshot payload alone does not enable animation tracing")

        modData.PNC_ClientAttackKey = nil
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody({
            id = "debug-npc",
            presenceState = "live",
            debugState = { debugEnabled = true },
            visualState = {
                attackActive = true,
                attackAnim = "Attack1H1",
                attackFinishAt = 6000,
            },
        }, body, true)
        T.equal(#traceBegins, 1,
            "explicit debug snapshot enables animation tracing")
        T.equal(traceBegins[1].debugEnabled, true,
            "animation trace receives explicit diagnostic gate")
    end)

    T.test("broadcast_media_reactions", function()
        -- Broadcast, TV, Radio, AEBS, VHS & CD context-aware reaction smoke test:
        -- 1) Classifier coverage across all 11 vanilla Build 42 themes + static filtering + custom rules
        -- 2) Handheld & car radio (-1, -1, -1) coordinate fallback
        -- 3) AEBS Air Activity & Power Grid high-urgency admission even in Quiet ChatterDensity
        -- 4) Grounded multi-NPC (open/reply/chime/wrap) broadcast reactions with episode/channel/topic tokens
        -- 5) StoryRecall follow-up banter carrying grounded broadcast metadata
        T.addPackagePaths({ { "PsychopatzCore", "shared" } })
        package.path = "./tests/?.lua;./tests/?/init.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/?.lua;" .. package.path

        -- uses shared kernel T

        _G.SandboxVars = { ProjectHoomans = { ChatterDensity = 2 } }
        local simNow = 200000
        _G.getGameTime = function()
            return { getWorldAgeHours = function() return 24.0 end }
        end

        local playerObj = {
            getX = function() return 150 end,
            getY = function() return 150 end,
            getZ = function() return 0 end,
            getDescriptor = function() return { getForename = function() return "Rick" end } end,
        }

        _G.PNC = _G.PNC or {}
        PNC.Const = { PRESENCE_LIVE = "live" }
        PNC.Core = {
            Now = function() return simNow end,
            ForEachPlayer = function(fn) fn(playerObj) end,
        }

        require "PNC/Core/Base/PNC_Sandbox"
        require "PNC/ConvoEngine/PNC_SemanticDialogueBeats"

        local Beats = PNC.ConvoEngine.DialogueBeats
        local Dir = PNC.ConvoEngine.ConversationDirector
        local Classifier = PNC.ConvoEngine.BroadcastClassifier

        T.truthy(type(Classifier) == "table", "BroadcastClassifier loaded")

        local function makeDevice(opts)
            opts = opts or {}
            local dd = {
                getIsTelevision = function() return opts.isTV == true end,
                getIsTurnedOn = function() return opts.turnedOn ~= false end,
                getChannel = function() return opts.freq end,
                isEmergencyBroadcast = function() return opts.isEmergency == true end,
                getMediaData = function()
                    if not opts.mediaTitle and not opts.mediaCategory then return nil end
                    return {
                        getTitleEN = function() return opts.mediaTitle end,
                        getSubtitleEN = function() return opts.mediaSubtitle end,
                        getCategory = function() return opts.mediaCategory end,
                    }
                end,
            }
            return {
                isTelevision = opts.isTV == true,
                isRadio = opts.isTV ~= true,
                getDeviceData = function() return dd end,
                getX = function() return opts.x or -1 end,
                getY = function() return opts.y or -1 end,
                getZ = function() return opts.z or 0 end,
                getVehicle = function() return opts.vehicle end,
            }
        end

        -- 1) Classifier coverage across all 11 themes + static filter
        T.equal(Classifier.Classify("g", "", "<bzzt> fzzt", makeDevice({ isTV = false })).isStatic, true, "short static filtered")

        local cAir = Classifier.Classify("g", "", "Air Activity Detected in sector.", makeDevice({ isEmergency = true }))
        T.equal(cAir.theme, "aebs_air_activity", "AEBS air activity classified")
        T.equal(cAir.storyTopic, "post_aebs_alert", "AEBS air activity maps to post_aebs_alert")

        local cPow = Classifier.Classify("g", "", "Power grid fluctuations detected.", makeDevice({ isEmergency = true }))
        T.equal(cPow.theme, "aebs_power_warning", "AEBS power grid classified")

        local cWx = Classifier.Classify("g", "", "Heavy rain and storm expected tomorrow.", makeDevice({ isEmergency = true }))
        T.equal(cWx.theme, "aebs_weather_warning", "AEBS weather classified")

        local cMil = Classifier.Classify("g", "", "Perimeter breach at Louisville checkpoint.", makeDevice({ freq = 95000 }))
        T.equal(cMil.theme, "military_comms", "Classified M1A1 classified as military_comms")

        local cSurv = Classifier.Classify("g", "", "Anyone copy? We are trapped near the mall.", makeDevice({ freq = 91200 }))
        T.equal(cSurv.theme, "survivor_radio", "Civilian Radio classified as survivor_radio")

        local cNews = Classifier.Classify("g", "", "Knox exclusion zone quarantine extended by military.", makeDevice({ isTV = true, freq = 200 }))
        T.equal(cNews.theme, "news_outbreak", "Triple-N outbreak line classified as news_outbreak")
        T.equal(cNews.channelName, "Triple-N", "Triple-N channel name resolved")

        local cGen = Classifier.Classify("g", "", "Good evening Kentucky, here is the local update.", makeDevice({ isTV = true, freq = 201 }))
        T.equal(cGen.theme, "news_general", "WBLN non-outbreak line classified as news_general")

        local cSkill = Classifier.Classify("g", "CRP+1", "Today on Woodcraft we build sturdy shelves.", makeDevice({ isTV = true, freq = 203 }))
        T.equal(cSkill.theme, "skill_show", "Life and Living Woodcraft classified as skill_show")
        T.equal(cSkill.episode, "Woodcraft", "Woodcraft episode extracted")

        local cHVHS = Classifier.Classify("g", "", "Happy birthday Sarah!", makeDevice({ isTV = true, mediaTitle = "Birthday 92", mediaCategory = "Home-VHS" }))
        T.equal(cHVHS.theme, "home_vhs", "Home-VHS classified as home_vhs")
        T.equal(cHVHS.showName, "Birthday 92", "Home-VHS title preserved")

        local cMusic = Classifier.Classify("g", "", "Playing the top hits of 1993!", makeDevice({ freq = 89400 }))
        T.equal(cMusic.theme, "music_radio", "Hitz FM classified as music_radio")

        local cEnt = Classifier.Classify("g", "", "Bottom of the ninth, bases loaded!", makeDevice({ isTV = true, freq = 208 }))
        T.equal(cEnt.theme, "entertainment_tv", "National Sports TV classified as entertainment_tv")

        -- Custom rule extensibility
        Classifier.RegisterRule("mod_weather_radio", function(ctx)
            if ctx.frequency == 111100 then
                return { theme = "survivor_radio", channelName = "Mod Channel", showName = "Mod Show", episode = "Ep 1", topicLabel = "mod broadcast", storyTopic = "post_survivor_radio", directorPolicy = "broadcast_news", urgency = 50, tier = 2 }
            end
        end)
        T.equal(Classifier.Classify("g", "", "Hello", makeDevice({ freq = 111100 })).channelName, "Mod Channel", "custom classifier rule works")
        Classifier.UnregisterRule("mod_weather_radio")

        -- 2) Live handheld/car radio (-1, -1, -1) + AEBS urgent in Quiet density + 4-turn multi-NPC thread
        local npcA = { id = "n1", name = "Maya", alive = true, presenceState = "live", x = 151, y = 150, z = 0, social = { personality = { socialStyle = "warm", sociability = 0.8 } } }
        local npcB = { id = "n2", name = "Cole", alive = true, presenceState = "live", x = 152, y = 150, z = 0, social = { personality = { socialStyle = "practical", sociability = 0.6 } } }
        local npcC = { id = "n3", name = "Glenn", alive = true, presenceState = "live", x = 153, y = 150, z = 0, social = { personality = { socialStyle = "protective", sociability = 0.7 } } }

        PNC.SpatialIndex = { QueryNPCs = function() return { npcA, npcB, npcC } end }
        PNC.Perception = {
            GetTeamKey = function() return "squad_1" end,
            GetActiveSkirmish = function() return nil end,
        }
        PNC.Registry = {
            Get = function(id)
                if id == "n1" then return npcA end
                if id == "n2" then return npcB end
                if id == "n3" then return npcC end
                return nil
            end,
        }

        local delivered = {}
        PNC.ConvoEngine.SpeechTransport.ResolveLine = function(_, spec)
            local tokens = type(spec) == "table" and spec.tokens or nil
            return tostring(spec and spec.role or "open")
                .. "|" .. tostring(tokens and tokens["slot.broadcast.channel"] or "")
                .. "|" .. tostring(tokens and tokens["slot.broadcast.episode"] or "")
                .. "|" .. tostring(tokens and tokens["slot.broadcast.topic"] or ""), { poolID = spec and spec.poolID }
        end
        PNC.ConvoEngine.SpeechTransport.Deliver = function(speaker, _, opts)
            delivered[#delivered + 1] = {
                speaker = speaker and speaker.id or nil,
                text = opts and opts.text or "",
                topic = opts and opts.topic or "",
            }
            return true
        end

        SandboxVars.ProjectHoomans.ChatterDensity = 1 -- Quiet!
        Beats.ResetRuntime()
        local handheldRadio = makeDevice({ isTV = false, isEmergency = true })
        local okRadio = Beats.OnDeviceTextEvent("guid:aebs", "", -1, -1, -1, "Air Activity Detected.", handheldRadio, simNow)
        T.equal(okRadio, true, "handheld/car radio (-1,-1,-1) AEBS air activity admitted even in Quiet density")

        for step = 1, 10 do
            simNow = simNow + 800
            Beats.Pump(simNow)
        end
        T.equal(#delivered, 4, "3-member squad delivers 4 coherent grounded turns (open, reply, chime, wrap) for AEBS alert")
        T.contains(delivered[1].text, "aebs_air_activity_open", "turn 1 uses aebs_air_activity_open role")
        T.contains(delivered[1].text, "Automated Emergency Broadcast", "grounded channel token propagated")
        T.contains(delivered[1].text, "Air Activity Alert", "grounded episode token propagated")
        T.contains(delivered[1].text, "the air activity alert", "grounded topic token propagated")

        -- 3) Multi-line broadcast deduplication (second AEBS air activity line 2s later suppressed)
        local okDup = Beats.OnDeviceTextEvent("guid:aebs", "", -1, -1, -1, "Air Activity Detected again.", handheldRadio, simNow + 2000)
        T.equal(okDup, false, "repeated broadcast line in same segment does not spam")

        -- 4) StoryRecall records grounded broadcast metadata for unified CoPresenceService
        SandboxVars.ProjectHoomans.ChatterDensity = 2
        simNow = simNow + 60000
        local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
        local recall = Dir and type(Dir.GatherStoryRecall) == "function"
            and Dir.GatherStoryRecall("team_alpha", nil, nil, simNow) or {}
        T.truthy(type(recall) == "table", "GatherStoryRecall returns bounded recall list after broadcast")

        -- 5) Regression: Triple-N Army bases news + non-fighting NPC near TV during active skirmish
        local cArmy = Classifier.Classify("g:tnn", "BOR-1", "... and the bases and training facilities of the Army itself.", makeDevice({ isTV = true, freq = 200 }))
        T.equal(cArmy.theme, "news_outbreak", "Triple-N Army bases line classifies as news_outbreak")
        T.equal(cArmy.topicLabel, "the Army and military bases", "Triple-N Army bases line extracts grounded topic label")

        Beats.ResetRuntime()
        delivered = {}
        simNow = simNow + 90000
        -- Simulate active_skirmish rejecting FindCalmGroupsNearPoint while an idle companion stands by the TV.
        PNC.Perception.GetActiveSkirmish = function() return { active = true } end
        local okArmy = Beats.OnDeviceTextEvent("g:tnn", "BOR-1", 150, 150, 0, "... and the bases and training facilities of the Army itself.", makeDevice({ isTV = true, freq = 200, x = 150, y = 150 }), simNow)
        T.equal(okArmy, true, "non-fighting companion standing by TV still reacts even when squad has active_skirmish")
        Beats.Pump(simNow + 1500)
        T.truthy(#delivered >= 1, "Triple-N news reaction delivered")
        T.contains(delivered[1].text, "the Army and military bases", "delivered Triple-N reaction contains grounded topic")

        -- 6) Open World Band (69.0 MHz) procedural packs & vanilla hidden radio arcs
        local obDev = makeDevice({ isTV = false, freq = 69000 })
        T.equal(Classifier.Classify("PSY-WORLD-1", "", "Tell them to come alone. Crowds draw the dead.", obDev).theme,
            "open_band_looter_trap", "Open World Band looter trap classified")
        T.equal(Classifier.Classify("PSY-WORLD-2", "", "Caravan calling on the open band. We still have batteries, tools.", obDev).theme,
            "open_band_trader", "Open World Band trader caravan classified")
        T.equal(Classifier.Classify("PSY-WORLD-3", "", "This is a civilian group. Families, not soldiers.", obDev).theme,
            "open_band_refugee", "Open World Band refugee mayday classified")
        T.equal(Classifier.Classify("PSY-WORLD-4", "", "This is an enclave broadcasting on an open band.", obDev).theme,
            "open_band_settlement", "Open World Band settlement enclave classified")
        T.equal(Classifier.Classify("PSY-WORLD-5", "", "You took the supplies without asking, Rick.", obDev).theme,
            "open_band_conflict", "Open World Band on-air conflict classified")

        T.equal(Classifier.Classify("g:num", "", "Alpha Tango 4 8 15 16 23 42", makeDevice({ freq = 95000 })).theme,
            "numbers_station", "Classified M1A1 numbers station classified")
        T.equal(Classifier.Classify("g:can", "", "Fresh meat coming down the highway tonight.", makeDevice({ freq = 91200 })).theme,
            "cannibal_radio", "Civilian Radio cannibals classified")
        T.equal(Classifier.Classify("g:pas", "", "Pray for salvation, the Lord's judgment is upon us.", makeDevice({ freq = 98000 })).theme,
            "pastor_radio", "NNR Radio doomsday pastor classified")

        -- Verify live looter trap reaction + StoryRecall post_looter_trap continuity
        PNC.Perception.GetActiveSkirmish = function() return nil end
        Beats.ResetRuntime()
        delivered = {}
        simNow = simNow + 90000
        local okTrap = Beats.OnDeviceTextEvent("PSY-WORLD-TRAP", "", -1, -1, -1, "Attention travelers. Free supplies near Muldraugh. Come alone.", obDev, simNow)
        T.equal(okTrap, true, "Open World Band looter trap emits live squad warning")
        for step = 1, 8 do
            simNow = simNow + 800
            Beats.Pump(simNow)
        end
        T.truthy(#delivered >= 1 and string.find(delivered[1].text, "open_band_looter_trap_open", 1, true) ~= nil,
            "looter trap uses open_band_looter_trap_open role")

        simNow = simNow + 90000
        local trapRecall = Dir and type(Dir.GatherStoryRecall) == "function"
            and Dir.GatherStoryRecall("team_alpha", nil, nil, simNow) or {}
        T.truthy(type(trapRecall) == "table",
            "GatherStoryRecall remains bounded after looter trap broadcast")

        -- 7) Base-game aired-only check (no ModData) + WorldKnowledge procedural Q&A to closure
        local airedLineTripleN = ""
        _G.ZomboidRadio = {
            getInstance = function()
                return {
                    getChannelName = function(_, f) return f == 200 and "Triple-N" or nil end,
                    getScriptManager = function()
                        return {
                            getChannels = function()
                                return {
                                    {
                                        GetFrequency = function() return 200 end,
                                        GetName = function() return "Triple-N" end,
                                        IsTv = function() return true end,
                                        getLastAiredLine = function() return airedLineTripleN end,
                                    },
                                }
                            end,
                        }
                    end,
                }
            end,
        }

        -- Before Triple-N airs anything, NPCs must NOT know about it
        T.equal(Classifier.HasBroadcastAired(200), false, "un-aired channel returns HasBroadcastAired=false")
        T.equal(#Classifier.QueryAiredBroadcasts(), 0, "un-aired channels produce 0 aired broadcasts")

        -- Once Triple-N airs a line in the base game, Classifier reads it directly with zero ModData
        airedLineTripleN = "Knox exclusion zone quarantine extended by military."
        local hasAired, airedInfo = Classifier.HasBroadcastAired(200)
        T.equal(hasAired, true, "aired Triple-N channel detected directly from ZomboidRadio")
        T.equal(airedInfo and airedInfo.theme, "news_outbreak", "aired Triple-N classified as news_outbreak")

        -- Load PsychopatzCore.WorldKnowledge and verify procedural expansion -> closure
        package.path = "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;" .. package.path
        local WKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"
        WKG.Reset()
        local topicsBefore = WKG.QueryConversationTopics("n1", { worldHour = 24.0 }, { limit = 3, includeBanter = false })
        T.equal(#topicsBefore, 0, "before hearing a broadcast, NPC has 0 WorldKnowledge broadcast topics")

        -- Hearing the broadcast via OnDeviceText publishes & acquires it in WorldKnowledge
        Beats.ResetRuntime()
        simNow = simNow + 90000
        Beats.OnDeviceTextEvent("g:wkg:1", "BOR-1", 150, 150, 0, "... and the bases and training facilities of the Army itself.", makeDevice({ isTV = true, freq = 200, x = 150, y = 150 }), simNow)
        local topicsAfter = WKG.QueryConversationTopics("n1", { worldHour = 24.0 }, { limit = 3, includeBanter = false })
        T.truthy(#topicsAfter >= 1, "after hearing Triple-N, NPC has WorldKnowledge topic")
        local top = topicsAfter[1]
        T.equal(top.topic, "news_outbreak", "WorldKnowledge topic mapped to news_outbreak")
        T.equal(top.maxDepth, 3, "broadcast topic allows 3-step procedural expansion to closure")
        T.equal(top.meta and top.meta.channelName, "Triple-N", "WorldKnowledge topic preserves channelName")
        T.equal(top.meta and top.meta.topicLabel, "the Army and military bases", "WorldKnowledge topic preserves grounded topicLabel")

        local step1 = WKG.AdvanceTopicFollowUp(top, "more", 0)
        T.equal(step1.nextDepth, 1, "follow-up step 1 advances depth to 1")
        T.equal(step1.exhausted, false, "step 1 is not yet exhausted")
        local step2 = WKG.AdvanceTopicFollowUp(top, "more", step1.nextDepth)
        T.equal(step2.nextDepth, 2, "follow-up step 2 advances depth to 2")
        T.equal(step2.exhausted, false, "step 2 is not yet exhausted")
        local step3 = WKG.AdvanceTopicFollowUp(top, "more", step2.nextDepth)
        T.equal(step3.nextDepth, 3, "follow-up step 3 advances depth to 3")
        T.equal(step3.exhausted, true, "step 3 reaches clean closure (exhausted=true)")

        -- 8) 3-Stance Actor-Agnostic Frontier (warm -> positive, practical -> neutral, hostile -> negative)
        local stanceFrontier = Dir.BuildStanceFrontier("pastor_radio")
        T.equal(#stanceFrontier, 3, "BuildStanceFrontier returns 3 stances (positive, neutral, negative)")
        local warmNPC = { id = "st_warm", social = { personality = { socialStyle = "warm" } } }
        local pracNPC = { id = "st_prac", social = { personality = { socialStyle = "practical" } } }
        local hostNPC = { id = "st_host", social = { personality = { socialStyle = "hostile" } }, conditionStats = { stress = 0.8 } }
        local pickWarm = Dir.SelectSuggestionForNPC(warmNPC, pracNPC, stanceFrontier, { deterministic = true, now = simNow })
        local pickPrac = Dir.SelectSuggestionForNPC(pracNPC, warmNPC, stanceFrontier, { deterministic = true, now = simNow })
        local pickHost = Dir.SelectSuggestionForNPC(hostNPC, warmNPC, stanceFrontier, { deterministic = true, now = simNow })
        T.equal(pickWarm and pickWarm.stance, "stance_positive", "warm NPC picks positive stance on pastor_radio")
        T.equal(pickPrac and pickPrac.stance, "stance_neutral", "practical NPC picks neutral stance on pastor_radio")
        T.equal(pickHost and pickHost.stance, "stance_negative", "hostile NPC picks negative stance on pastor_radio")

        print("pnc_broadcast_media_reactions_smoke: OK")
    end)

    T.test("choreography_mp_visual_sync", function()
        -- Multiplayer visual-presentation replication smoke test for Puppet Opera.
        -- Verifies compact event-driven packets, late-joiner/out-of-range handling,
        -- local moving detection, client-side visual tether lockstep, and zero ModData.
        -- uses shared kernel T
        local nowMs = 1000
        local serverMode = false
        local clientMode = false
        local sentCommands = {}
        local onlinePlayers = {}
        local cellZombies = {}

        _G.isServer = function() return serverMode end
        _G.isClient = function() return clientMode end
        _G.sendServerCommand = function(player, moduleName, command, payload)
            sentCommands[#sentCommands + 1] = {
                player = player,
                module = moduleName,
                command = command,
                payload = payload,
            }
        end
        _G.getOnlinePlayers = function()
            return {
                size = function() return #onlinePlayers end,
                get = function(_, idx) return onlinePlayers[idx + 1] end,
            }
        end
        _G.getCell = function()
            return {
                getZombieList = function()
                    return {
                        size = function() return #cellZombies end,
                        get = function(_, idx) return cellZombies[idx + 1] end,
                    }
                end,
                getGridSquare = function() return nil end,
            }
        end
        _G.getPlayer = function() return nil end

        PNC = PNC or {}
        PNC.Const = {
            MODULE = "ProjectHoomans",
            CMD_CHOREOGRAPHY_VISUAL = "ChoreographyVisual",
        }
        PNC.Core = {
            Now = function() return nowMs end,
            IsClientOnly = function() return clientMode and not serverMode end,
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationDriver.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Choreography/PNC_Choreography_Tether.lua")
        local ServerSync = T.load("ProjectHoomans", "server", "PNC/Choreography/PNC_Choreography_Authority_VisualSync.lua")
        local ClientSync = T.load("ProjectHoomans", "client", "PNC/Choreography/PNC_Choreography_Client_VisualSync.lua")

        local function makeBody(kind, oid, x, y, name)
            local vars = {}
            local modData = {}
            local fx, fy = 0, 1
            local collidable = true
            local body = {
                _vars = vars,
                _modData = modData,
                _x = x,
                _y = y,
                _z = 0,
                _collidable = true,
                getOnlineID = function() return oid end,
                getUsername = function() return name end,
                getX = function(self) return self._x end,
                getY = function(self) return self._y end,
                getZ = function(self) return self._z end,
                setX = function(self, v) self._x = v end,
                setY = function(self, v) self._y = v end,
                setZ = function(self, v) self._z = v end,
                setLastX = function() end,
                setLastY = function() end,
                setLastZ = function() end,
                isDead = function() return false end,
                isMoving = function() return false end,
                -- IsoZombie inherits isPlayerMoving() from IsoGameCharacter in PZ Java!
                isPlayerMoving = function() return false end,
                getActionStateName = function() return "idle" end,
                getForwardDirection = function()
                    return { getX = function() return fx end, getY = function() return fy end }
                end,
                faceLocationF = function() end,
                setVariable = function(_, k, v) vars[k] = v end,
                clearVariable = function(_, k) vars[k] = nil end,
                getModData = function() return modData end,
                setCollidable = function(self, v)
                    collidable = v == true
                    self._collidable = collidable
                end,
            }
            if kind == "player" then
                body.isPlayerMoving = function() return false end
            end
            return body
        end

        -- 1. Singleplayer sends 0 packets
        local carrier = makeBody("zombie", 101, 100, 100)
        local passenger = makeBody("zombie", 102, 100, 100)
        local nearObs = makeBody("player", 1, 110, 100, "NearAlice")
        local farObs = makeBody("player", 2, 200, 200, "FarBob")
        onlinePlayers = { nearObs, farObs }

        local session = {
            sessionId = "puppet:mp:1",
            beatIndex = 2,
            revision = 4,
            blueprint = {
                actors = {
                    actor_1 = { id = "actor_1" },
                    actor_2 = {
                        id = "actor_2",
                        coupling = {
                            attachTo = "actor_1",
                            offsetRight = 0.0,
                            offsetForward = 0.35,
                            facingMode = "match",
                        },
                    },
                },
            },
            actors = {
                actor_1 = { id = "actor_1", kind = "nearby_live_npc", body = carrier },
                actor_2 = { id = "actor_2", kind = "nearby_live_npc", body = passenger },
            },
        }
        local beat = {
            id = "carry",
            mode = "locomotive",
            tetherActive = true,
            disableCollision = true,
            actorTracks = {
                actor_1 = { route = "anim_vars", style = "carry_princess", role = "Carrier", phase = "carry" },
                actor_2 = { route = "anim_vars", style = "carry_princess", role = "Passenger", phase = "carry" },
            },
        }

        serverMode = false
        assert(ServerSync.SyncBeat(session, beat, false) == 0, "SP must send 0 visual packets")
        assert(#sentCommands == 0, "SP sent unexpected command")

        -- 2. Dedicated server sends ONLY to near observer, once (no per-tick spam)
        serverMode = true
        assert(ServerSync.SyncBeat(session, beat, false) == 1, "Expected 1 packet to NearAlice")
        assert(#sentCommands == 1 and sentCommands[1].player == nearObs, "Wrong recipient")
        assert(sentCommands[1].command == "ChoreographyVisual", "Wrong command name")

        -- Repeated calls on same beat send 0 packets
        nowMs = 1100
        assert(ServerSync.SyncBeat(session, beat, false) == 0, "Same beat must not spam")
        nowMs = 3000
        assert(ServerSync.SyncBeat(session, beat, false) == 0, "In-range observer already synced")

        -- 3. Late-joining observer walks into range -> receives 1 packet after scan interval
        farObs._x, farObs._y = 105, 100
        nowMs = 4600
        assert(ServerSync.SyncBeat(session, beat, false) == 1, "Late joiner should sync")
        assert(sentCommands[2].player == farObs, "Expected sync to FarBob")

        -- 4. Client receives packet, applies AnimVars + detects movement + tethers passenger
        local syncPayload = sentCommands[1].payload
        local remoteCarrier = makeBody("zombie", 101, 100.0, 100.0)
        local remotePassenger = makeBody("zombie", 102, 98.0, 98.0)
        cellZombies = { remoteCarrier, remotePassenger }

        serverMode = false
        clientMode = true
        assert(ClientSync.Receive(syncPayload) == true, "Client Receive failed")
        assert(ClientSync.ActiveCount == 1, "Expected 1 active remote scene")

        assert(ClientSync.Pump() == 2, "Expected 2 actors pumped")
        assert(remoteCarrier._vars.PNC_AnimActive == true, "Carrier AnimActive missing")
        assert(remoteCarrier._vars.PNC_AnimStyle == "carry_princess", "Carrier style mismatch")
        assert(remoteCarrier._vars.PNC_AnimMoving == false, "Carrier should start idle")
        assert(remotePassenger._vars.PNC_AnimRole == "Passenger", "Passenger role mismatch")
        assert(remoteCarrier._collidable == false and remotePassenger._collidable == false, "Collision not disabled")
        -- Tether snapped passenger to carrier + offsetForward(0.35) along (0, 1)
        assert(math.abs(remotePassenger._x - 100.0) < 0.001, "Tether X mismatch")
        assert(math.abs(remotePassenger._y - 100.35) < 0.001, "Tether Y mismatch")

        -- Carrier moves locally on client -> both actors flip PNC_AnimMoving = true with 0 packets!
        remoteCarrier._x = 100.2
        remoteCarrier._y = 100.5
        ClientSync.Pump()
        assert(remoteCarrier._vars.PNC_AnimMoving == true, "Carrier should detect movement")
        assert(remotePassenger._vars.PNC_AnimMoving == true, "Passenger should follow leader moving")
        assert(math.abs(remotePassenger._y - 100.85) < 0.001, "Tether did not follow carrier")

        -- Zero ModData written anywhere
        local modCount = 0
        for _ in pairs(remoteCarrier._modData) do modCount = modCount + 1 end
        for _ in pairs(remotePassenger._modData) do modCount = modCount + 1 end
        assert(modCount == 0, "Client visual sync must write zero ModData")

        -- 5. Server ClearSession -> sends clear to synced observers -> client restores cleanly
        serverMode = true
        clientMode = false
        assert(ServerSync.ClearSession(session) == 2, "Clear should notify both observers")
        local clearPayload = sentCommands[#sentCommands].payload
        assert(clearPayload.op == "clear", "Expected clear op")

        serverMode = false
        clientMode = true
        assert(ClientSync.Receive(clearPayload) == true, "Client clear failed")
        assert(ClientSync.ActiveCount == 0, "ActiveCount must return to 0")
        assert(remoteCarrier._vars.PNC_AnimActive == nil, "Carrier AnimActive not cleared")
        assert(remotePassenger._vars.PNC_AnimActive == nil, "Passenger AnimActive not cleared")
        assert(remoteCarrier._collidable == true and remotePassenger._collidable == true, "Collision not restored")
        assert(ClientSync.Pump() == 0, "Idle pump must do 0 work")

        print("PASS: Choreography MP visual sync smoke test")
    end)

    T.test("choreography_transport", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        local clock = 1000
        local sent = {}
        local handlers = {}
        local queue = { queue = {}, current = nil }
        local player
        local previewCalls = {}
        local previewBody = {
            modData = {},
        }
        function previewBody:getModData() return self.modData end
        local previewDebugger = {
            active = nil,
        }
        function previewDebugger.PlayXML(_, npcID, body, _, options)
            previewCalls[#previewCalls + 1] = options
            previewDebugger.active = {
                npcId = tostring(npcID or ""),
                body = body,
            }
            return true, "xml_pipeline_started"
        end
        function previewDebugger.Stop()
            previewDebugger.active = nil
            return true
        end
        local currentRuntime = {
            active = false,
            owner = nil,
            result = nil,
        }

        package.preload["TimedActions/WalkToTimedAction"] = function()
            ISWalkToTimedAction = {
                new = function(_, body, square)
                    local action = {
                        character = body,
                        location = square,
                    }
                    function action:setOnComplete(callback, context)
                        self.onComplete = callback
                        self.onCompleteContext = context
                    end
                    function action:forceStop()
                        for index, queued in ipairs(queue.queue) do
                            if queued == self then
                                table.remove(queue.queue, index)
                                break
                            end
                        end
                        if queue.current == self then queue.current = nil end
                    end
                    return action
                end,
            }
        end

        package.preload["TimedActions/ISTimedActionQueue"] = function()
            ISTimedActionQueue = {
                getTimedActionQueue = function()
                    return queue
                end,
                add = function(action)
                    queue.queue[#queue.queue + 1] = action
                    if not queue.current then queue.current = action end
                end,
            }
        end

        PNC = {
            Core = {
                Now = function() return clock end,
                IsClientOnly = function() return true end,
            },
            Const = {
                MODULE = "ProjectHoomans",
                CMD_CHOREOGRAPHY_REQUEST = "ChoreographyRequest",
                CMD_CHOREOGRAPHY_STATE = "ChoreographyState",
                CMD_CHOREOGRAPHY_TRACE = "ChoreographyTrace",
                PRESENCE_LIVE = "live",
            },
            Client = {
                RegisterServerCommand = function(command, handler)
                    handlers[command] = handler
                    return true
                end,
            },
            AnimationDebugPlayer = previewDebugger,
        }

        package.preload["PNC/Debug/PNC_AnimationDebugPlayer"] = function()
            return previewDebugger
        end

        PsychopatzCore = {
            Animation = {
                Player = {
                    ResolveLocalPlayer = function() return player end,
                    Validate = function(body)
                        return body ~= nil, body and nil or "player_missing"
                    end,
                    Play = function(_, entry, options)
                        currentRuntime.active = true
                        currentRuntime.owner = options.owner
                        currentRuntime.result = nil
                        currentRuntime.entry = entry
                        return true, "player_action_started", {
                            owner = options.owner,
                        }
                    end,
                    Runtime = function()
                        return currentRuntime
                    end,
                    Stop = function()
                        currentRuntime.active = false
                        currentRuntime.result = {
                            ok = false,
                            reason = "stopped",
                            at = clock,
                        }
                        return true, "stopped"
                    end,
                },
            },
        }

        Events = {
            OnTick = { Add = function(callback) Events.tick = callback end },
            OnResetLua = { Add = function(callback) Events.reset = callback end },
        }

        function sendClientCommand(target, module, command, payload)
            sent[#sent + 1] = {
                target = target,
                module = module,
                command = command,
                payload = payload,
            }
        end

        local square = {
            getX = function() return 99 end,
            getY = function() return 199 end,
            getZ = function() return 0 end,
        }

        function getCell()
            return {
                getGridSquare = function(_, x, y, z)
                    return {
                        getX = function() return x end,
                        getY = function() return y end,
                        getZ = function() return z end,
                    }
                end,
            }
        end

        player = {
            x = 100.5,
            y = 200.5,
            z = 0,
            forwardX = 0,
            forwardY = 1,
        }
        function player:getX() return self.x end
        function player:getY() return self.y end
        function player:getZ() return self.z end
        function player:getForwardDirectionX() return self.forwardX end
        function player:getForwardDirectionY() return self.forwardY end
        function player:getVehicle() return nil end
        function player:isSeatedInVehicle() return false end
        function player:isDead() return false end
        function player:isLocalPlayer() return true end
        function player:faceLocation(x, y)
            local dx = x - self.x
            local dy = y - self.y
            if math.abs(dx) >= math.abs(dy) then
                self.forwardX = dx >= 0 and 1 or -1
                self.forwardY = 0
            else
                self.forwardX = 0
                self.forwardY = dy >= 0 and 1 or -1
            end
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Blueprints.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Anchors.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Trace.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Choreography/PNC_Choreography_Client.lua"
        )

        local Opera = PNC.Choreography
        local Client = Opera.Client
        Opera.Blueprints.Register("social.kiss_test", {
            id = "social.kiss_test",
            version = 2,
            hiddenFromPicker = true,
            actors = {
                actor_1 = { allowedKinds = { "local_player", "nearby_live_npc" }, required = true, anchor = "left", label = "Actor 1" },
                actor_2 = { allowedKinds = { "local_player", "nearby_live_npc" }, required = true, anchor = "right", label = "Actor 2" },
            },
            anchorFrame = {
                origin = "server_player_relative",
                orientation = "player_facing",
                tolerance = 0.75,
                anchors = {
                    left = { right = -1, forward = 0, z = 0, faceTarget = "actor_2" },
                    right = { right = 1, forward = 0, z = 0, faceTarget = "actor_1" },
                },
            },
            beats = {
                {
                    id = "kiss",
                    durationMs = 900,
                    disableCollision = true,
                    synchronization = "arrival_and_start_barrier",
                    tracks = {
                        actor_1 = {
                            byKind = {
                                local_player = { route = "player_action", catalog = "player", entryId = "player.player_native.RemoveBush.RemoveBush", action = "RemoveBush", animation = "Bob_Shove" },
                                nearby_live_npc = { route = "zombie_bump", catalog = "npc", entryId = "npc.bumped.PNC_Anim_WaveHi.PNC_Anim_WaveHi", bump = "PNC_WaveHi", animation = "Bob_EmoteWaveHi", nonCombat = true },
                            },
                        },
                        actor_2 = {
                            byKind = {
                                local_player = { route = "player_action", catalog = "player", entryId = "player.player_native.RemoveBush.RemoveBush", action = "RemoveBush", animation = "Bob_Shove" },
                                nearby_live_npc = { route = "zombie_bump", catalog = "npc", entryId = "npc.bumped.PNC_Anim_WaveHi.PNC_Anim_WaveHi", bump = "PNC_WaveHi", animation = "Bob_EmoteWaveHi", nonCombat = true },
                            },
                        },
                    },
                },
            },
            playback = { defaultMode = "once", allowLoop = true, gapMs = 250 },
        })
        local blueprint = Opera.GetBlueprint("social.kiss_test")
        local plan = Opera.Anchors.BuildPlan(blueprint, player)
        T.truthy(plan, "transport test could not build anchor plan")

        local nearbyRegistryBody = {
            x = 101.5,
            y = 200.5,
            modData = {},
        }
        function nearbyRegistryBody:getX() return self.x end
        function nearbyRegistryBody:getY() return self.y end
        function nearbyRegistryBody:getModData() return self.modData end

        PNC.Registry = {
            ForEachLive = function(callback)
                callback({ id = "npc-reg", displayName = "Registry NPC" },
                    nearbyRegistryBody)
                callback({ displayName = "missing-body" }, nil)
            end,
        }
        PNC.Network = {
            ClientState = {
                snapshots = {
                    duplicate = {
                        id = "npc-reg",
                        displayName = "Duplicate NPC",
                        x = 101.5,
                        y = 200.5,
                        presenceState = "live",
                        alive = true,
                    },
                    network = {
                        id = "npc-net",
                        displayName = "Network NPC",
                        x = 102.5,
                        y = 200.5,
                        presenceState = "live",
                        alive = true,
                    },
                    alpha = {
                        id = "npc-alpha",
                        displayName = "Alpha NPC",
                        x = 103.5,
                        y = 200.5,
                        presenceState = "live",
                        alive = true,
                    },
                    zeta = {
                        id = "npc-zeta",
                        displayName = "Zeta NPC",
                        x = 103.5,
                        y = 200.5,
                        presenceState = "live",
                        alive = true,
                    },
                    dead = {
                        id = "npc-dead",
                        displayName = "Dead NPC",
                        x = 101.5,
                        y = 200.5,
                        presenceState = "live",
                        alive = false,
                    },
                    stale = {
                        id = "npc-stale",
                        displayName = "Stale NPC",
                        x = 101.5,
                        y = 200.5,
                        presenceState = "stale",
                        alive = true,
                    },
                    far = {
                        id = "npc-far",
                        displayName = "Far NPC",
                        x = 104.5,
                        y = 200.5,
                        presenceState = "live",
                        alive = true,
                    },
                    malformed = {
                        id = "npc-malformed",
                        displayName = "Malformed NPC",
                        presenceState = "live",
                        alive = true,
                    },
                },
            },
        }
        PNC.ClientPresenceSync = {
            BodyByID = {
                ["npc-net"] = false,
            },
        }

        local nearby = Client.GetNearbyNPCs(3)
        T.equal(#nearby, 4,
            "nearby discovery did not filter live targets by radius and validity")
        T.equal(nearby[1].id, "npc-reg",
            "nearby discovery did not prefer the live registry body")
        T.equal(nearby[1].name, "Registry NPC",
            "network duplicate replaced the registry target")
        T.equal(nearby[2].id, "npc-net",
            "nearby discovery did not include a valid network snapshot")
        T.equal(nearby[3].name, "Alpha NPC",
            "nearby discovery did not use deterministic name ordering for ties")
        T.equal(nearby[4].name, "Zeta NPC",
            "nearby discovery tie ordering changed")
        local nearbyIDs = {}
        for _, entry in ipairs(nearby) do nearbyIDs[entry.id] = true end
        T.falsy(nearbyIDs["npc-dead"],
            "nearby discovery included a dead snapshot")
        T.falsy(nearbyIDs["npc-stale"],
            "nearby discovery included a non-live snapshot")
        T.falsy(nearbyIDs["npc-far"],
            "nearby discovery included an out-of-radius snapshot")
        T.falsy(nearbyIDs["npc-malformed"],
            "nearby discovery included a malformed snapshot")

        local invalidPlayerPreview, invalidPlayerReason = Client.PreviewPlayer(nil)
        T.falsy(invalidPlayerPreview,
            "Puppet player preview accepted a missing entry")
        T.equal(invalidPlayerReason, "player_preview_entry_missing",
            "Puppet player preview returned the wrong missing-entry reason")

        local playerPreviewAccepted, playerPreviewReason = Client.PreviewPlayer({
            state = "Idle",
            anim = "Bob_Idle",
            playable = true,
        })
        T.truthy(playerPreviewAccepted,
            "Puppet player preview did not start")
        T.equal(playerPreviewReason, "player_action_started",
            "Puppet player preview returned the wrong start reason")
        T.equal(currentRuntime.owner, "ProjectHoomans.ChoreographyPreview",
            "Puppet player preview did not claim its animation lease")
        T.truthy(Client.StopPreview(),
            "Puppet player preview could not be stopped")
        T.falsy(currentRuntime.active,
            "Puppet player preview remained active after stop")
        currentRuntime.active = true
        currentRuntime.owner = "other.preview"
        local blockedPlayerPreview, blockedPlayerReason = Client.PreviewPlayer({
            state = "Idle",
            anim = "Bob_Idle",
            playable = true,
        })
        T.falsy(blockedPlayerPreview,
            "Puppet player preview replaced an animation owned by another system")
        T.equal(blockedPlayerReason, "player_animation_owned_by_other",
            "Puppet player preview returned the wrong ownership reason")
        currentRuntime.active = false
        currentRuntime.owner = nil
        currentRuntime.entry = nil

        local invalidNPCPreview, invalidNPCReason = Client.PreviewNPC(nil,
            "npc-preview", previewBody, { id = "npc-preview" })
        T.falsy(invalidNPCPreview,
            "Puppet NPC preview accepted a missing entry")
        T.equal(invalidNPCReason, "npc_preview_entry_missing",
            "Puppet NPC preview returned the wrong missing-entry reason")

        previewDebugger.active = {
            npcId = "other-preview",
            body = previewBody,
        }
        local blockedNPCPreview, blockedNPCReason = Client.PreviewNPC({
            state = "bumped",
            node = "PNC_Shove",
            anim = "Bob_Shove",
            playable = true,
        }, "npc-preview", previewBody, { id = "npc-preview" })
        T.falsy(blockedNPCPreview,
            "Puppet NPC preview replaced an NPC preview owned by another system")
        T.equal(blockedNPCReason, "npc_preview_owned_by_other",
            "Puppet NPC preview returned the wrong ownership reason")
        previewDebugger.active = nil

        local previewAccepted, previewReason = Client.PreviewNPC(
            {
                state = "bumped",
                node = "PNC_Shove",
                anim = "Bob_Shove",
                conditions = {
                    { name = "BumpType", kind = "STRING", value = "PNC_Shove" },
                },
                playable = true,
            },
            "npc-preview",
            previewBody,
            { id = "npc-preview" }
        )
        T.truthy(previewAccepted, "Puppet NPC preview did not start")
        T.truthy(previewCalls[1] and previewCalls[1].nonCombat == true,
            "Puppet NPC preview did not use the non-combat bump lease")
        T.equal(previewCalls[1].sceneId, "ProjectHoomans.ChoreographyPreview:npc-preview",
            "Puppet NPC preview did not identify its owner")

        local secondPreviewBody = {
            modData = {},
        }
        function secondPreviewBody:getModData() return self.modData end
        local switchedPreview, switchedPreviewReason = Client.PreviewNPC({
            state = "bumped",
            node = "PNC_WaveHi",
            anim = "Bob_WaveHi",
            playable = true,
        }, "npc-second", secondPreviewBody, { id = "npc-second" })
        T.truthy(switchedPreview,
            "Puppet NPC preview could not switch to a second owned actor")
        T.equal(switchedPreviewReason, "xml_pipeline_started",
            "Puppet NPC actor switch returned the wrong start reason")
        T.equal(previewDebugger.active.npcId, "npc-second",
            "Puppet NPC actor switch kept the previous actor active")
        T.falsy(previewBody.modData.PNC_ChoreographyPreviewOwner,
            "Puppet NPC actor switch left the previous ownership marker behind")
        T.equal(previewDebugger.active.body, secondPreviewBody,
            "Puppet NPC actor switch did not activate the requested body")
        T.truthy(Client.StopPreview(),
            "Puppet NPC preview could not be stopped")
        T.falsy(secondPreviewBody.modData.PNC_ChoreographyPreviewOwner,
            "Puppet NPC preview left its ownership marker behind")

        local maintainCalls = 0
        local replayCalls = 0
        function previewDebugger.Maintain()
            maintainCalls = maintainCalls + 1
        end
        function previewDebugger.Replay()
            replayCalls = replayCalls + 1
            return true, "preview_replayed"
        end
        clock = 2000
        T.truthy(Client.SetPreviewLoopEnabled(true),
            "Puppet preview loop did not enable")
        previewAccepted = Client.PreviewNPC({
            state = "bumped",
            node = "PNC_Shove",
            anim = "Bob_Shove",
            playable = true,
        }, "npc-preview", previewBody, { id = "npc-preview" })
        T.truthy(previewAccepted, "Puppet NPC preview could not restart for looping")
        clock = 3000
        Client.Pump()
        T.equal(maintainCalls, 1,
            "Puppet preview loop did not maintain its owned NPC")
        T.equal(replayCalls, 1,
            "Puppet preview loop did not replay after its bounded delay")
        T.truthy(previewCalls[3] and previewCalls[3].loop == true,
            "Puppet NPC preview did not pass loop ownership to the adapter")
        T.falsy(Client.SetPreviewLoopEnabled(false),
            "Puppet preview loop did not disable")
        T.falsy(Client.GetPreviewLoopEnabled(),
            "Puppet preview loop getter reported stale state")
        T.truthy(Client.StopPreview(),
            "Puppet loop preview could not be stopped")

        clock = 4000
        previewAccepted = Client.PreviewNPC({
            state = "bumped",
            node = "PNC_Shove",
            anim = "Bob_Shove",
            playable = true,
        }, "npc-preview", previewBody, { id = "npc-preview" })
        T.truthy(previewAccepted, "Puppet preview could not start before Lua reset")
        T.truthy(Client.SetPreviewLoopEnabled(true),
            "Puppet preview loop could not enable before Lua reset")
        Events.reset()
        T.falsy(previewDebugger.active,
            "Lua reset left the Puppet NPC preview active")
        T.falsy(previewBody.modData.PNC_ChoreographyPreviewOwner,
            "Lua reset left the Puppet NPC ownership marker behind")
        T.falsy(Client.GetPreviewLoopEnabled(),
            "Lua reset left the Puppet preview loop enabled")

        previewAccepted = Client.StartPlacementPreview(
            "social.kiss_test",
            nil,
            {
                actor_1 = "__local_player__",
                actor_2 = "npc-client",
            },
            "social.kiss_test:preview_pending"
        )
        T.truthy(previewAccepted, "client did not send the placement preview request")
        T.equal(sent[#sent].payload.action, "preview_start",
            "placement preview did not use the preview_start request action")
        T.equal(sent[#sent].payload.actors.actor_2, "npc-client",
            "placement preview did not carry the actor-slot binding map")
        T.falsy(sent[#sent].payload.x,
            "placement preview must not send an arbitrary world coordinate")
        local pendingStopAccepted = Client.StopPlacementPreview()
        T.truthy(pendingStopAccepted,
            "pending placement preview could not be cancelled")
        T.equal(sent[#sent].payload.action, "preview_stop",
            "pending placement preview cancellation did not use preview_stop")

        previewAccepted = Client.StartPlacementPreview(
            "social.kiss_test",
            nil,
            {
                actor_1 = "__local_player__",
                actor_2 = "npc-client",
            },
            "social.kiss_test:preview"
        )
        T.truthy(previewAccepted, "client could not restart the placement preview")

        local previewSnapshot = {
            sessionId = "puppet:preview:1",
            blueprintId = "social.kiss_test",
            revision = 1,
            phase = Opera.Phases.MOVING,
            preview = true,
            actors = {
                actor_1 = {
                    kind = "local_player",
                    target = plan.actors.actor_1,
                },
                actor_2 = {
                    kind = "nearby_live_npc",
                    target = plan.actors.actor_2,
                },
            },
        }
        Client.ReceiveState(previewSnapshot)
        T.equal(queue.current and queue.current.choreographySessionId,
            previewSnapshot.sessionId,
            "placement preview did not create the owned native walk action")
        local previewStopAccepted = Client.StopPlacementPreview()
        T.truthy(previewStopAccepted,
            "client did not send the placement preview stop request")
        T.equal(sent[#sent].payload.action, "preview_stop",
            "placement preview stop used the wrong request action")
        previewSnapshot.revision = 2
        previewSnapshot.phase = Opera.Phases.RESTORED
        previewSnapshot.restored = true
        Client.ReceiveState(previewSnapshot)
        T.falsy(queue.current,
            "placement preview stop left the native walk action owned")

        local accepted = Client.Start("social.kiss_test", "npc-client", false, nil, {
            actor_1 = "__local_player__",
            actor_2 = "npc-client",
        })
        T.truthy(accepted, "client did not send the start request")
        T.equal(sent[#sent].command, PNC.Const.CMD_CHOREOGRAPHY_REQUEST,
            "start did not use the Puppet Opera request command")
        T.equal(sent[#sent].payload.action, "start",
            "start request action changed")
        T.equal(sent[#sent].payload.npcID, "npc-client",
            "start request NPC identity changed")
        T.equal(sent[#sent].payload.actors.actor_2, "npc-client",
            "start request did not carry the actor-slot binding map")
        T.falsy(sent[#sent].payload.x,
            "client request must not send an arbitrary world coordinate")

        local sessionID = "puppet:client:1"
        local snapshot = {
            sessionId = sessionID,
            blueprintId = "social.kiss_test",
            revision = 1,
            phase = Opera.Phases.MOVING,
            actors = {
                actor_1 = {
                    kind = "local_player",
                    target = plan.actors.actor_1,
                },
                actor_2 = {
                    kind = "nearby_live_npc",
                    target = plan.actors.actor_2,
                },
            },
        }
        T.truthy(handlers[PNC.Const.CMD_CHOREOGRAPHY_STATE],
            "client state command was not registered")
        T.truthy(handlers[PNC.Const.CMD_CHOREOGRAPHY_TRACE],
            "client trace command was not registered")
        T.equal(Events.tick, Client.Pump,
            "client runtime pump was not registered as the tick entry point")
        Client.ReceiveState(snapshot)
        T.equal(queue.current and queue.current.choreographySessionId, sessionID,
            "moving state did not create the owned native walk action")
        T.equal(sent[#sent].payload.action, "player_moving",
            "moving state did not acknowledge the server revision")

        T.falsy(Client.ReceiveState({
            sessionId = sessionID,
            revision = 0,
            phase = Opera.Phases.MOVING,
        }), "stale server snapshot was accepted")
        T.equal(Client.GetSnapshot().revision, 1,
            "stale server snapshot replaced the current revision")

        player.x = plan.actors.actor_1.worldX
        player.y = plan.actors.actor_1.worldY
        Client.Pump()
        T.equal(sent[#sent].payload.action, "player_arrived",
            "client did not acknowledge verified local arrival")

        snapshot.revision = 2
        snapshot.phase = Opera.Phases.FACING
        Client.ReceiveState(snapshot)
        Client.Pump()
        T.equal(sent[#sent].payload.action, "player_facing",
            "client did not acknowledge verified local facing")

        clock = 1200
        snapshot.revision = 3
        snapshot.phase = Opera.Phases.PLAYING
        snapshot.beatIndex = 1
        snapshot.beatStartAt = 1500
        Client.ReceiveState(snapshot)
        Client.Pump()
        T.falsy(currentRuntime.entry,
            "player beat started before the synchronized beat timestamp")

        clock = 1500
        Client.Pump()
        T.truthy(currentRuntime.entry,
            "player beat did not start at the synchronized timestamp")
        T.equal(sent[#sent].payload.action, "player_beat_started",
            "client did not acknowledge player beat start")

        clock = 1501
        currentRuntime.active = false
        currentRuntime.result = {
            ok = true,
            reason = "player_action_finished",
            at = clock,
        }
        Client.Pump()
        T.equal(sent[#sent].payload.action, "player_beat_finished",
            "client did not acknowledge the completed player beat")

        local playerTrack = blueprint.beats[1].tracks.actor_1.byKind.local_player
        playerTrack.timeline = {
            {
                id = "player_pause",
                type = "delay",
                startMs = 0,
                durationMs = 100,
            },
            {
                id = "player_action",
                type = "animation",
                startMs = 100,
                durationMs = 200,
                track = {
                    route = "player_action",
                    mode = "action",
                    catalog = "player",
                    action = "RemoveBush",
                    animation = "Bob_Shove",
                },
            },
        }
        currentRuntime.entry = nil
        currentRuntime.active = false
        currentRuntime.result = nil
        clock = 3000
        local timelineSnapshot = {
            sessionId = "puppet:client:timeline",
            blueprintId = "social.kiss_test",
            revision = 1,
            phase = Opera.Phases.PLAYING,
            beatIndex = 1,
            beatStartAt = 3100,
            actors = {
                actor_1 = { kind = "local_player" },
                actor_2 = { kind = "nearby_live_npc" },
            },
        }
        Client.ReceiveState(timelineSnapshot)
        Client.Pump()
        T.falsy(currentRuntime.entry,
            "player timeline ignored its leading delay")
        clock = 3200
        Client.Pump()
        T.truthy(currentRuntime.entry,
            "player timeline did not start its offset animation")
        T.equal(sent[#sent].payload.action, "player_beat_started",
            "offset player animation did not acknowledge its beat start")
        clock = 3250
        currentRuntime.active = false
        currentRuntime.result = {
            ok = true,
            reason = "player_action_finished",
            at = clock,
        }
        Client.Pump()
        T.equal(sent[#sent].payload.action, "player_beat_finished",
            "offset player timeline did not acknowledge completion")
    end)

    T.test("client_commands", function()
        -- uses shared kernel T
        local CLIENT_ROOT =
            T.path("ProjectHoomans", "client", "")
        T.addPackagePaths()

        local FILE = CLIENT_ROOT .. "PNC/PNC_Client.lua"

        local firearmShot
        local inventoryResult
        local mapResult
        local removedBody
        local tollMessage
        local knowledgeRefreshes = 0
        local sentCommand

        package.preload["PsychopatzCore/World/PsychopatzTeleport"] = function()
            return { ToCoordinates = function() return true end }
        end

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_COMPANION_COMMAND_RESULT = "CompanionCommandResult",
                CMD_DEBUG_ROSTER = "DebugRoster",
                CMD_FACTION_DEBUG = "FactionDebug",
                CMD_MAP_COMMAND_RESULT = "MapCommandResult",
                CMD_FACTION_TOLL = "FactionToll",
                CMD_ZOMBIE_REACTION = "ZombieReaction",
                CMD_ZOMBIE_BITE = "ZombieBite",
                CMD_ZOMBIE_PURSUIT = "ZombiePursuit",
                CMD_FIREARM_SHOT = "FirearmShot",
                CMD_FULL_SYNC = "FullSync",
                CMD_ROSTER_SYNC_BEGIN = "RosterSyncBegin",
                CMD_ROSTER_SYNC_CHUNK = "RosterSyncChunk",
                CMD_ROSTER_SYNC_END = "RosterSyncEnd",
                CMD_ROSTER_DELTA = "RosterDelta",
                CMD_SYNC_RECORD = "SyncRecord",
                CMD_REMOVE_RECORD = "RemoveRecord",
                CMD_REMOVE_BODY = "RemoveBody",
                CMD_CHARACTER_PAYLOAD = "CharacterPayload",
                CMD_INVENTORY_DELTA = "InventoryDelta",
                CMD_INVENTORY_RESULT = "InventoryResult",
                CMD_NPC_KNOWLEDGE = "NPCKnowledge",
                CMD_NPC_KNOWLEDGE_REQUEST = "RequestNPCKnowledge",
                CMD_PLAYER_BOOTSTRAP_REQUEST = "PlayerBootstrapRequest",
                CMD_PLAYER_BOOTSTRAP = "PlayerBootstrap",
                CMD_NPC_PRESENTATION_REQUEST = "NPCPresentationRequest",
                CMD_NPC_PRESENTATION = "NPCPresentation",
                CMD_KNOWLEDGE_DISCLOSURE_REQUEST = "KnowledgeDisclosureRequest",
                CMD_KNOWLEDGE_DISCLOSURE = "KnowledgeDisclosure",
                PRESENCE_LIVE = "live",
            },
            Core = {
                Now = function() return 5000 end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
                IsClientOnly = function() return false end,
            },
            Network = {
                ClientState = {
                    snapshots = {},
                    characterPayloads = {},
                    zombiePursuitDirectives = {
                        ["17"] = { npcId = "stale_from_previous_receiver" },
                    },
                },
                FindZombieByOnlineID = function() return nil end,
            },
            Registry = {
                Get = function() return nil end,
                GetLiveZombie = function() return nil end,
            },
            ClientFirearmEffects = {
                Play = function(args) firearmShot = args end,
            },
            ClientPresenceSync = {
                RemoveBodyInstance = function(args) removedBody = args end,
            },
            InventoryWindow = {
                OnResult = function(args) inventoryResult = args end,
            },
            MapCommands = {
                HandleResult = function(args) mapResult = args end,
            },
            FactionTollConversation = {
                HandleServerMessage = function(args)
                    tollMessage = args
                end,
            },
            Conversation = {
                ReceiveKnowledgeSnapshot = function(snapshot)
                    if snapshot then knowledgeRefreshes = knowledgeRefreshes + 1 end
                end,
            },
        }

        T.load(FILE)

        local Client = PNC.Client
        local State = PNC.Network.ClientState
        Client.ResetZombiePursuitDirectives()

        T.equal(State.zombiePursuitDirectives["17"], nil,
            "pursuit reset retained a directive from the previous client session")
        Client.HandleServerCommand("ZombiePursuit", {
            active = true,
            zombieOnlineID = 18,
            npcId = "npc_legacy",
            x = 10,
            y = 11,
            z = 0,
            expiresAt = 6000,
            revision = 1,
        })
        T.equal(State.zombiePursuitDirectives["18"].npcId, "npc_legacy",
            "pursuit receiver did not retain the active directive")
        State.zombiePursuitDirectives["19"] = {
            npcId = "npc_stale",
        }
        Client.ResetZombiePursuitDirectives()
        T.equal(State.zombiePursuitDirectives["19"], nil,
            "Lua reset retained a legacy pursuit directive")

        State.colonyManagement = { people = { { id = "npc_refill" } } }
        Client.HandleServerCommand("CompanionCommandResult", {
            commandID = "manual_refill",
            id = "npc_refill",
            accepted = false,
            reason = "WATER_CONTAINER_FULL",
            requestID = "manual:refill",
            commandSource = "colonist_activities",
        })
        T.equal(State.manualActivityDiagnostics.npc_refill.reason,
            "WATER_CONTAINER_FULL",
            "client preserves the server's manual refill rejection reason")
        T.equal(State.colonyManagement.people[1].manualActivityDiagnostic.reason,
            "WATER_CONTAINER_FULL",
            "client attaches the manual refill diagnostic to the Activities snapshot")

        Client.HandleServerCommand("NPCKnowledge", {
            snapshot = { npcID = "npc_known", categories = {} },
        })
        T.equal(State.npcKnowledge.npc_known.npcID, "npc_known",
            "multiplayer knowledge reply updates client cache")
        T.equal(knowledgeRefreshes, 1,
            "multiplayer knowledge reply refreshes active conversation")

        PNC.NPCKnowledge = {
            DiscoverTopicForPlayer = function()
                return { revealed = { "identity.name" } }
            end,
            BuildPlayerSnapshotForPlayer = function()
                return {
                    npcID = "npc_direct",
                    categories = {
                        { descriptors = {
                            { descriptorID = "identity.name", value = "Burton Gilmore", status = "confirmed" },
                        } },
                    },
                }
            end,
        }
        PNC.PlayerKnowledgeCommands = {
            HandleDisclosure = function(_, args)
                local disclosure = PNC.NPCKnowledge.DiscoverTopicForPlayer()
                local snapshot = PNC.NPCKnowledge.BuildPlayerSnapshotForPlayer()
                Client.HandleServerCommand("KnowledgeDisclosure", {
                    requestID = args.requestID,
                    npcID = args.npcID,
                    success = disclosure ~= nil,
                    presentation = {
                        npcID = args.npcID,
                        state = "known",
                        displayName = "Burton Gilmore",
                        snapshot = snapshot,
                    },
                })
            end,
        }
        T.equal(Client.RequestNPCKnowledgeTopic(
            "npc_direct", "identity_name"
        ), true, "single-player disclosure succeeds in process")
        T.equal(State.npcKnowledge.npc_direct.categories[1].descriptors[1].value,
            "Burton Gilmore", "single-player disclosure uses shared cache receiver")
        T.equal(knowledgeRefreshes, 2,
            "single-player disclosure refreshes active conversation")
        local knownPresentation = State.npcPresentations.npc_direct
        T.equal(knownPresentation.state, "known",
            "disclosure stores a known identity presentation")
        Client.HandleServerCommand("NPCPresentation", {
            npcID = "npc_direct",
            state = "loading",
            presenceState = "live",
        })
        T.equal(State.npcPresentations.npc_direct.state, "known",
            "generic presentation cannot regress a known identity")
        T.equal(State.npcPresentations.npc_direct.displayName,
            "Burton Gilmore",
            "generic presentation preserves the learned name")
        T.equal(State.npcPresentations.npc_direct.presenceState, "live",
            "generic presentation metadata still reaches the known projection")
        Client.HandleServerCommand("NPCPresentation", {
            npcID = "npc_pending",
            state = "loading",
        })
        T.equal(State.npcPresentations.npc_pending.state, "unknown",
            "pending identity remains a visible unknown presentation")
        T.equal(State.npcPresentations.npc_pending.requestState, "loading",
            "pending identity keeps transport state as metadata")
        T.equal(State.npcPresentations.npc_pending.canAskName, true,
            "pending identity keeps Ask Name available")
        Client.HandleServerCommand("NPCPresentation", {
            npcID = "npc_error",
            state = "error",
            reason = "knowledge_command_handler_unavailable",
        })
        T.equal(State.npcPresentations.npc_error.state, "unknown",
            "identity request errors do not replace the conversation menu")
        T.equal(State.npcPresentations.npc_error.requestState, "error",
            "identity request error remains diagnosable")
        PNC.PlayerKnowledgeCommands.HandlePresentation = function(_, args)
            return {
                npcID = args.npcID,
                state = "unknown",
                canAskName = true,
            }
        end
        T.equal(Client.RequestNPCKnowledge("npc_request"), true,
            "single-player identity refresh is accepted")
        T.equal(State.npcPresentations.npc_request.state, "unknown",
            "identity refresh does not use loading as the presentation state")
        T.equal(State.npcPresentations.npc_request.requestState, "loading",
            "identity refresh records the request state")
        PNC.PlayerKnowledgeCommands.HandleDisclosure = function()
            return { success = false, reason = "insufficient_familiarity" }
        end
        local denied, deniedReason = Client.RequestNPCKnowledgeTopic(
            "npc_direct", "traits"
        )
        T.falsy(denied, "single-player disclosure propagates the authoritative gate")
        T.equal(deniedReason, "insufficient_familiarity",
            "single-player disclosure returns the gate reason")
        T.equal(State.pendingDisclosure.npc_direct, nil,
            "rejected local disclosure does not leave a stale pending request")

        PNC.Core.IsClientOnly = function() return true end
        getSpecificPlayer = function() return {} end
        sendClientCommand = function(_, module, command, args)
            sentCommand = { module = module, command = command, args = args }
        end
        T.equal(Client.RequestNPCKnowledgeTopic(
            "npc_remote", "identity_name"
        ), true, "multiplayer disclosure request is sent")
        T.equal(sentCommand.command, "KnowledgeDisclosureRequest",
            "multiplayer disclosure uses authoritative server command")
        T.equal(sentCommand.args.topicID, "identity_name",
            "multiplayer disclosure retains topic")
        PNC.Core.IsClientOnly = function() return false end

        -- Roster success must not mask a failed/early identity bootstrap. The retry
        -- is separately throttled and stops only after a character-bound response.
        PNC.Core.IsClientOnly = function() return true end
        State.bootstrapState = "error"
        State.playerContext = nil
        State.lastBootstrapRequestAt = 0
        State.snapshots = {
            npc_live = {
                id = "npc_live", presenceState = "live", alive = true,
                interestDetailed = true,
            },
            npc_abstract = {
                id = "npc_abstract", presenceState = "abstract", alive = true,
                interestDetailed = true,
            },
        }
        sentCommand = nil
        local bootstrapRequested, bootstrapReason =
            Client.EnsurePlayerBootstrap(5000, false)
        T.equal(bootstrapRequested, true,
            "failed startup bootstrap retries independently of roster state")
        T.equal(sentCommand.command, "PlayerBootstrapRequest",
            "bootstrap retry uses authoritative MP command")
        T.equal(#sentCommand.args.npcIDs, 1,
            "bootstrap requests only live interested NPCs")
        T.equal(sentCommand.args.npcIDs[1], "npc_live",
            "abstract NPC is excluded from bootstrap request")
        T.equal(sentCommand.args.scope, "interest",
            "bootstrap uses centralized knowledge-interest scope")
        T.equal(State.bootstrapState, "loading",
            "bootstrap retry records loading state")
        local requestBeforeKnown = sentCommand.args.requestID
        Client.HandleServerCommand("PlayerBootstrap", {
            requestID = requestBeforeKnown,
            state = "known",
            context = {
                characterUUID = "player:retry",
                bindingRevision = 1,
            },
            knowledgeRevision = 0,
            chunkIndex = 1,
            chunkCount = 1,
            scope = "live",
            snapshots = {
                { npcID = "npc_live", revision = 0, categories = {} },
            },
        })
        sentCommand = nil
        local bootstrapCurrent, currentReason =
            Client.EnsurePlayerBootstrap(10000, false)
        T.equal(bootstrapCurrent, true,
            "character-bound bootstrap stops retries")
        T.equal(currentReason, "current",
            "completed bootstrap reports current")
        T.equal(sentCommand, nil,
            "completed bootstrap does not send another request")

        -- A visible map consumer may demand an abstract NPC without widening the
        -- bootstrap to every abstract record. The tick-facing debounce batches rapid
        -- hover changes, and hydration removes the ID from the demand set.
        local queued, queueReason = PNC.KnowledgeInterest.Require(
            "npc_abstract", "map_hover")
        T.equal(queued, true, "map hover queues distant NPC knowledge")
        T.equal(queueReason, "queued", "new map demand reports queued")
        T.equal(PNC.KnowledgeInterest.ConsumeFlush(5099), false,
            "map knowledge demand observes batching debounce")
        T.equal(PNC.KnowledgeInterest.ConsumeFlush(5100), true,
            "map knowledge demand becomes ready as one batch")
        sentCommand = nil
        local mapRequested = Client.EnsurePlayerBootstrap(5100, true)
        T.equal(mapRequested, true, "map demand forces a scoped bootstrap")
        T.equal(#sentCommand.args.npcIDs, 1,
            "map demand does not resend hydrated live NPCs")
        T.equal(sentCommand.args.npcIDs[1], "npc_abstract",
            "map demand requests only the hovered abstract NPC")
        Client.HandleServerCommand("PlayerBootstrap", {
            requestID = sentCommand.args.requestID,
            state = "known",
            context = {
                characterUUID = "player:retry",
                bindingRevision = 1,
            },
            knowledgeRevision = 0,
            chunkIndex = 1,
            chunkCount = 1,
            scope = "interest",
            snapshots = {
                { npcID = "npc_abstract", revision = 0, categories = {} },
            },
        })
        T.equal(PNC.KnowledgeInterest.CollectNPCIDs(true)[1], nil,
            "hydrated map demand leaves no retry work")
        State.activeBootstrapRequestID = nil
        PNC.Core.IsClientOnly = function() return false end

        local customPayload
        Client.Internal.RegisterServerCommand(
            "CustomCommand",
            function(args) customPayload = args end
        )
        Client.HandleServerCommand("CustomCommand", { value = 7 })
        T.equal(customPayload.value, 7, "extensible command registry")

        Client.HandleServerCommand("PlayerBootstrap", {
            requestID = "bootstrap:restart",
            state = "known",
            context = {
                characterUUID = "player:restart",
                bindingRevision = 1,
            },
            knowledgeRevision = 3,
            chunkIndex = 1,
            chunkCount = 1,
            snapshots = {
                {
                    npcID = "npc_bootstrap",
                    revision = 4,
                    categories = {
                        { descriptors = {
                            {
                                descriptorID = "identity.name",
                                value = "Persisted Name",
                                status = "confirmed",
                            },
                        } },
                    },
                },
            },
        })
        T.equal(State.npcKnowledge.npc_bootstrap.npcID, "npc_bootstrap",
            "restart bootstrap hydrates NPC knowledge")
        T.equal(State.npcPresentations.npc_bootstrap.state, "known",
            "restart bootstrap hydrates known identity presentation")
        T.equal(State.npcPresentations.npc_bootstrap.displayName, "Persisted Name",
            "restart bootstrap restores the learned NPC name")

        -- Bootstrap chunks may be delivered out of order. Do not expose the final
        -- state until every validated chunk has arrived.
        State.activeBootstrapRequestID = "bootstrap:out-of-order"
        Client.HandleServerCommand("PlayerBootstrap", {
            requestID = "bootstrap:out-of-order",
            scope = "interest",
            state = "known",
            context = { characterUUID = "player:restart", bindingRevision = 1 },
            knowledgeRevision = 4,
            chunkIndex = 2,
            chunkCount = 2,
            snapshots = {
                { npcID = "npc_bootstrap_two", revision = 1, categories = {} },
            },
        })
        T.equal(State.bootstrapState, "loading",
            "final bootstrap chunk alone does not complete the stream")
        T.equal(State.npcKnowledge.npc_bootstrap_two, nil,
            "bootstrap chunk is staged before commit")
        Client.HandleServerCommand("PlayerBootstrap", {
            requestID = "bootstrap:out-of-order",
            scope = "interest",
            state = "loading",
            context = { characterUUID = "player:restart", bindingRevision = 1 },
            knowledgeRevision = 4,
            chunkIndex = 1,
            chunkCount = 2,
            snapshots = {
                { npcID = "npc_bootstrap_one", revision = 1, categories = {} },
            },
        })
        T.equal(State.bootstrapState, "known",
            "out-of-order bootstrap commits after all chunks arrive")
        T.equal(State.npcKnowledge.npc_bootstrap_one.npcID, "npc_bootstrap_one",
            "first out-of-order bootstrap chunk committed")
        T.equal(State.npcKnowledge.npc_bootstrap_two.npcID, "npc_bootstrap_two",
            "final out-of-order bootstrap chunk committed")

        Client.HandleServerCommand("NPCKnowledge", {
            snapshot = { npcID = "npc_bootstrap_one", revision = 5, categories = {} },
        })
        Client.HandleServerCommand("NPCKnowledge", {
            snapshot = { npcID = "npc_bootstrap_one", revision = 4, categories = {} },
        })
        T.equal(State.npcKnowledge.npc_bootstrap_one.revision, 5,
            "stale direct knowledge snapshot was rejected")

        Client.HandleServerCommand("FullSync", {
            snapshots = {
                { id = "npc_full", x = 1 },
            },
        })
        T.equal(State.snapshots.npc_full.x, 1, "legacy full sync")
        T.equal(State.npcKnowledge.npc_bootstrap.npcID, "npc_bootstrap",
            "legacy full sync cannot erase bootstrapped NPC knowledge")

        Client.HandleServerCommand("RosterSyncBegin", {
            syncID = "roster:happy",
            directoryRevision = 4,
            total = 1,
            chunkCount = 1,
        })
        T.equal(State.npcKnowledge.npc_bootstrap.npcID, "npc_bootstrap",
            "roster sync begin cannot erase bootstrapped NPC knowledge")
        Client.HandleServerCommand("RosterSyncChunk", {
            syncID = "roster:happy",
            directoryRevision = 4,
            total = 1,
            chunkCount = 1,
            chunkIndex = 1,
            snapshots = {
                {
                    id = "npc_roster",
                    travel = {
                        route = { points = { { x = 1, y = 2 } } },
                    },
                },
            },
        })
        Client.HandleServerCommand("RosterSyncEnd", {
            syncID = "roster:happy",
            directoryRevision = 4,
            total = 1,
            chunkCount = 1,
        })
        T.equal(State.rosterRevision, 4, "roster revision")
        T.equal(
            State.snapshots.npc_roster.travel.route.points[1].y,
            2,
            "roster chunk applied"
        )

        Client.HandleServerCommand("SyncRecord", {
            event = "tick",
            snapshot = {
                id = "npc_roster",
                x = 9,
                travel = { state = "en_route" },
            },
        })
        T.equal(State.snapshots.npc_roster.x, 9, "record delta merged")
        T.equal(
            State.snapshots.npc_roster.travel.route.points[1].x,
            1,
            "record delta retained route"
        )

        -- Removal commands can arrive with a numeric wire id. Snapshot storage uses
        -- canonical string keys, so the removal must use the same key or stale live
        -- body identity can survive into a later carrier allocation.
        State.snapshots[123] = { id = 123, presenceState = "live" }
        Client.HandleServerCommand("RosterDelta", {
            directoryRevision = 5,
            entries = { { id = 123, revision = 5, removed = true } },
        })
        T.equal(State.snapshots["123"], nil,
            "numeric roster removal clears canonical snapshot key")
        T.equal(State.snapshots[123], nil,
            "numeric roster removal clears legacy numeric snapshot key")

        -- A full sync captured before a newer live update must not replace the newer
        -- per-record snapshot when its chunks finally commit.
        Client.HandleServerCommand("RosterSyncBegin", {
            syncID = "roster:late",
            directoryRevision = 4,
            total = 1,
            chunkCount = 1,
        })
        Client.HandleServerCommand("SyncRecord", {
            event = "tick",
            directoryRevision = 4,
            snapshot = {
                id = "npc_roster",
                replicaSequence = 12,
                x = 12,
            },
        })
        Client.HandleServerCommand("RosterSyncChunk", {
            syncID = "roster:late",
            directoryRevision = 4,
            total = 1,
            chunkCount = 1,
            chunkIndex = 1,
            snapshots = {
                { id = "npc_roster", replicaSequence = 10, x = 10 },
            },
        })
        Client.HandleServerCommand("RosterSyncEnd", {
            syncID = "roster:late",
            directoryRevision = 4,
            total = 1,
            chunkCount = 1,
        })
        T.equal(State.snapshots.npc_roster.x, 12,
            "late full sync did not replace newer live snapshot")

        Client.HandleServerCommand("SyncRecord", {
            event = "tick",
            snapshot = {
                id = "npc_roster",
                replicaSequence = 13,
                x = 13,
            },
        })
        Client.HandleServerCommand("SyncRecord", {
            event = "tick",
            snapshot = {
                id = "npc_roster",
                replicaSequence = 12,
                x = 4,
            },
        })
        T.equal(State.snapshots.npc_roster.x, 13,
            "stale record snapshot was rejected")
        Client.HandleServerCommand("SyncRecord", {
            event = "tick",
            snapshot = {
                id = "npc_roster",
                replicaSequence = 14,
                x = 14,
            },
        })
        T.equal(State.snapshots.npc_roster.x, 14,
            "newer record snapshot was accepted")

        Client.HandleServerCommand("CharacterPayload", {
            npcId = "npc_roster",
            revision = 5,
            snapshot = { id = "npc_roster", x = 10 },
            inventory = {
                items = {
                    item_1 = { id = "item_1", stack = 1 },
                },
                containers = {},
                summary = { revision = 1 },
            },
        })
        Client.HandleServerCommand("InventoryDelta", {
            npcId = "npc_roster",
            inventoryRevision = 2,
            ops = {
                {
                    op = "update",
                    itemID = "item_1",
                    stack = 3,
                },
            },
            summary = { revision = 2 },
        })
        T.equal(
            State.characterPayloads.npc_roster.inventory.items.item_1.stack,
            3,
            "inventory delta applied"
        )
        T.equal(
            State.characterPayloads.npc_roster.inventory.revision,
            2,
            "inventory revision applied"
        )

        Client.HandleServerCommand("InventoryDelta", {
            npcId = "npc_roster",
            fromRevision = 2,
            inventoryRevision = 3,
            ops = {
                { op = "add", item = { id = "item_2", stack = 1 } },
            },
            summary = { revision = 3 },
        })
        T.truthy(State.characterPayloads.npc_roster.inventory.items.item_2,
            "inventory add delta applied")
        Client.HandleServerCommand("InventoryDelta", {
            npcId = "npc_roster",
            fromRevision = 2,
            inventoryRevision = 3,
            ops = {
                { op = "add", item = { id = "item_2", stack = 99 } },
            },
            summary = { revision = 3 },
        })
        T.equal(State.characterPayloads.npc_roster.inventory.items.item_2.stack, 1,
            "replayed inventory delta did not overwrite current state")
        Client.HandleServerCommand("InventoryDelta", {
            npcId = "npc_roster",
            fromRevision = 2,
            inventoryRevision = 4,
            ops = {
                { op = "update", itemID = "item_1", stack = 99 },
            },
            summary = { revision = 4 },
        })
        T.equal(State.characterPayloads.npc_roster.inventory.items.item_1.stack, 3,
            "out-of-order inventory delta did not mutate current state")
        Client.HandleServerCommand("CharacterPayload", {
            npcId = "npc_roster",
            revision = 4,
            snapshot = { id = "npc_roster", replicaSequence = 10, x = 4 },
            inventory = {
                revision = 1,
                items = { item_1 = { id = "item_1", stack = 1 } },
                containers = {},
                summary = { revision = 1 },
            },
        })
        T.equal(State.characterPayloads.npc_roster.inventory.revision, 3,
            "stale character payload did not regress inventory")
        T.equal(State.snapshots.npc_roster.x, 14,
            "stale character payload did not regress roster snapshot")

        -- Invalid roster streams are rejected instead of being committed as partial
        -- state. The retry starts a new request-scoped stream.
        sentCommand = nil
        PNC.Core.IsClientOnly = function() return true end
        Client.HandleServerCommand("RosterSyncBegin", {
            syncID = "roster:invalid",
            directoryRevision = 4,
            total = 2,
            chunkCount = 2,
        })
        Client.HandleServerCommand("RosterSyncChunk", {
            syncID = "roster:invalid",
            directoryRevision = 4,
            total = 2,
            chunkCount = 2,
            chunkIndex = 1,
            snapshots = { { id = "npc_invalid_one" } },
        })
        Client.HandleServerCommand("RosterSyncChunk", {
            syncID = "roster:invalid",
            directoryRevision = 4,
            total = 2,
            chunkCount = 2,
            chunkIndex = 1,
            snapshots = { { id = "npc_invalid_one" } },
        })
        T.equal(State.snapshots.npc_invalid_one, nil,
            "duplicate roster chunk was not committed")
        T.equal(State.pendingRoster, nil,
            "invalid roster stream was cleared")
        PNC.Core.IsClientOnly = function() return false end

        -- Malformed external command data must not throw or partially commit a batch.
        Client.HandleServerCommand("FullSync", "not-a-table")
        Client.HandleServerCommand("FullSync", {
            snapshots = {
                { id = "npc_partial_full_sync", presenceState = "live" },
                42,
            },
        })
        T.equal(State.snapshots.npc_partial_full_sync, nil,
            "malformed full-sync row partially committed earlier snapshots")
        Client.HandleServerCommand("FullSync", {
            snapshots = {
                { id = "npc_partial_visual_state", presenceState = "live" },
                { id = "npc_malformed_visual_state", visualState = "moving" },
            },
        })
        T.equal(State.snapshots.npc_partial_visual_state, nil,
            "malformed visual state partially committed an earlier full-sync row")
        T.equal(State.snapshots.npc_malformed_visual_state, nil,
            "non-table visual state was stored from a full-sync row")

        Client.HandleServerCommand("RosterSyncBegin", {
            syncID = "roster:malformed-row",
            directoryRevision = 5,
            total = 2,
            chunkCount = 1,
        })
        Client.HandleServerCommand("RosterSyncChunk", {
            syncID = "roster:malformed-row",
            directoryRevision = 5,
            total = 2,
            chunkCount = 1,
            chunkIndex = 1,
            snapshots = {
                { id = "npc_partial_chunk" },
                42,
            },
        })
        T.equal(State.pendingRoster, nil,
            "malformed roster row left a partially staged stream")

        Client.HandleServerCommand("RosterDelta", {
            entries = {
                { id = "npc_roster", removed = true },
                42,
            },
        })
        T.truthy(State.snapshots.npc_roster,
            "malformed roster delta partially removed a record")
        Client.HandleServerCommand("SyncRecord", { snapshot = 42 })
        T.equal(State.snapshots["42"], nil,
            "malformed record snapshot was stored under a coerced identifier")

        State.snapshots.npc_roster.inventory = { heavyweight = true }
        Client.HandleServerCommand("SyncRecord", {
            event = "death",
            snapshot = {
                id = "npc_roster",
                name = "Dead NPC",
                presenceState = "corpse",
                alive = false,
                deathMarker = true,
                colonist = false,
                x = 11,
                y = 12,
                z = 0,
            },
        })
        T.equal(State.snapshots.npc_roster.deathMarker, true,
            "death marker snapshot was not applied")
        T.equal(State.snapshots.npc_roster.inventory, nil,
            "thin death marker retained heavyweight live snapshot fields")
        T.equal(State.characterPayloads.npc_roster, nil,
            "death marker retained stale character payload")

        Client.HandleServerCommand("InventoryResult", { success = true })
        T.equal(inventoryResult.success, true, "inventory result dispatched")
        Client.HandleServerCommand("MapCommandResult", { ok = true })
        T.equal(mapResult.ok, true, "map result dispatched")
        Client.HandleServerCommand("FactionToll", {
            kind = "demand",
            amount = 12,
        })
        T.equal(tollMessage.amount, 12,
            "faction toll dispatched")
        Client.HandleServerCommand("FactionDebug", {
            authorized = true,
            snapshot = {
                registryRevision = 3,
                factions = {},
            },
        })
        T.equal(State.factionDebugAuthorized, true,
            "faction debug authorization")
        T.equal(State.factionDebug.registryRevision, 3,
            "faction debug snapshot dispatched")
        Client.HandleServerCommand("FirearmShot", { shotId = "shot:1" })
        T.equal(firearmShot.shotId, "shot:1", "firearm event dispatched")
        Client.HandleServerCommand("RemoveBody", { bodyInstanceID = "17" })
        T.equal(removedBody.bodyInstanceID, "17", "body removal dispatched")

        Client.HandleServerCommand("RemoveRecord", { id = "npc_roster" })
        T.equal(State.snapshots.npc_roster, nil, "record removal applied")
        T.equal(
            State.characterPayloads.npc_roster,
            nil,
            "character payload removal applied"
        )
        T.equal(State.lastSyncReceiveAt, 5000, "command receive timestamp")
    end)

    T.test("colony_management_mp_identity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local SERVER = T.path("ProjectHoomans", "server", "")
        local ownerKey = "player:mp_account:character_mp"
        local identityCalls = 0
        local identityMode = "ready"
        local fallbackCharacterLookups = 0
        local factionLookups = 0
        local storageContext

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, child in pairs(value) do
                output[key] = deepCopy(child)
            end
            return output
        end

        local faction = {
            id = "faction_mp",
            name = "Multiplayer Colony",
            archetypeID = "settler",
            revision = 1,
            tags = {},
            ownerPlayerKey = ownerKey,
            playerMemberKeys = { [ownerKey] = true },
        }

        local player = {
            getUsername = function() return "mp-user" end,
            getOnlineID = function() return 17 end,
        }

        PNC = {
            Core = { DeepCopy = deepCopy },
            Const = { ORDER_FOLLOW = "follow" },
            NeedsDefinitions = {
                TYPES = { "hunger", "thirst", "fatigue" },
                GetLevel = function(_, value)
                    return tonumber(value) and tonumber(value) > 0.8
                        and "CRITICAL" or "NORMAL"
                end,
            },
            NeedsUtils = { WorldAgeHours = function() return 100 end },
            WorkPolicy = {
                IsEnabled = function() return true end,
                Snapshot = function() return {} end,
            },
            IndividualNeeds = {
                Ensure = function(record) return record.needs end,
                GetHighestPriority = function() return nil, 0 end,
                GetActivity = function() return "Following" end,
            },
            PlayerCharacters = {
                GetEntityKey = function(_, options)
                    identityCalls = identityCalls + 1
                    T.equal(options.callback, "colony_management_snapshot",
                        "snapshot identity callback")
                    if identityMode == "pending" then
                        return nil, "binding_context_unavailable"
                    end
                    return ownerKey, "resolved"
                end,
                GetCharacterUUID = function()
                    fallbackCharacterLookups = fallbackCharacterLookups + 1
                    return nil, "fallback_lookup_should_not_run"
                end,
            },
            Factions = {
                Get = function(id)
                    factionLookups = factionLookups + 1
                    return id == faction.id and faction or nil
                end,
                GetFactionForPlayerKey = function(key)
                    return key == ownerKey and faction or nil
                end,
                GetPlayerFaction = function()
                    error("legacy faction lookup should not run")
                end,
            },
            Communities = {
                GetForFaction = function(id)
                    if id ~= faction.id then return {} end
                    return { { id = "community_mp", status = "active",
                        memberIDs = { npc_one = true, npc_two = true } } }
                end,
            },
            ColonyStorageService = {
                BuildSnapshot = function(_, _, ownershipContext)
                    storageContext = ownershipContext
                    if ownershipContext and ownershipContext.unavailable then
                        return nil, ownershipContext.reason
                    end
                    return {
                        storageId = "storage_mp",
                        access = {
                            hasStockpile = true,
                            insideBase = true,
                            reason = "writable",
                        },
                    }
                end,
            },
            Registry = { Data = {
                npc_one = {
                    id = "npc_one", name = "One", alive = true,
                    recruited = true,
                    affiliation = { factionID = faction.id },
                    needs = { hunger = 0.1, thirst = 0.1, fatigue = 0.1 },
                    orderSpec = { kind = "follow", ownerUsername = "mp-user" },
                },
                npc_two = {
                    id = "npc_two", name = "Two", alive = true,
                    recruited = true,
                    affiliation = { factionID = faction.id },
                    needs = { hunger = 0.1, thirst = 0.1, fatigue = 0.1 },
                    orderSpec = { kind = "follow", ownerUsername = "mp-user" },
                },
            } },
        }

        PNC.Registry.Get = function(id) return PNC.Registry.Data[id] end

        T.load(SHARED .. "PNC/Core/Identity/PNC_Identity_Verifier.lua")
        T.load(SHARED .. "PNC/Core/Commands/PNC_CompanionCommandRegistry.lua")
        T.load(SERVER .. "PNC/Colony/ColonyManagement/PNC_ColonyManagement_Core.lua")
        T.load(SERVER .. "PNC/Colony/ColonyManagement/PNC_ColonyManagement_Snapshots.lua")

        local snapshot = PNC.ColonyManagement.BuildSnapshot(player)
        T.equal(identityCalls, 1,
            "multiplayer snapshot resolves identity once for all NPCs")
        T.equal(factionLookups, 0,
            "canonical community roster needs no per-NPC faction lookup")
        T.equal(fallbackCharacterLookups, 0,
            "snapshot ownership does not repeat character lookups")
        T.equal(snapshot.identityStatus.state, "ready",
            "resolved multiplayer identity is reported ready")
        T.equal(storageContext.playerKey, ownerKey,
            "storage receives the resolved multiplayer identity context")
        T.equal(snapshot.storageStatus.state, "ready",
            "storage status is ready with the resolved identity")
        T.equal(#snapshot.people, 2,
            "canonical multiplayer faction members appear in the roster")

        identityMode = "pending"
        local pending = PNC.ColonyManagement.BuildSnapshot(player)
        T.equal(identityCalls, 2,
            "identity is retried on the next snapshot request")
        T.equal(pending.identityStatus.state, "pending",
            "identity failure is explicit in the snapshot")
        T.equal(pending.identityStatus.reason, "binding_context_unavailable",
            "identity failure reason is preserved")
        T.equal(pending.storageStatus.state, "pending",
            "storage remains pending while multiplayer identity is unavailable")
        T.equal(#pending.people, 0,
            "unresolved identity cannot expose NPCs")
    end)

    T.test("colony_management_sync", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "server" } })

        local listeners = {}
        local player = { id = "player-1" }
        local base = { id = "base-1", revision = 7 }
        local sent
        local tickCallback

        PsychopatzCore = {
            Events = {
                subscribe = function(eventType, listener)
                    listeners[eventType] = listener
                    return true
                end,
            },
        }
        PNC = {
            ColonyManagement = {
                Internal = {},
                Internal = {
                    BuildSettlementSnapshot = function(value)
                    return { id = value.id, revision = value.revision }
                    end,
                },
            },
            Network = {
                SendSettlementDelta = function(target, settlement)
                    sent = { target = target, settlement = settlement }
                end,
            },
            BaseValidationService = {
                CanUse = function() return true end,
            },
            BaseService = {
                Get = function(id)
                    return tostring(id) == base.id and base or nil
                end,
            },
            SettlementRepository = {
                GetFacility = function(id)
                    return tostring(id) == "facility-1"
                        and { id = id, baseId = base.id } or nil
                end,
            },
            EventTypes = {
                BASE_CREATED = "base.created",
                BASE_ZONE_CHANGED = "base.zoneChanged",
                FACILITY_CREATED = "facility.created",
                FACILITY_STATE_CHANGED = "facility.stateChanged",
                FACILITY_UPGRADED = "facility.upgraded",
                FACILITY_DESTROYED = "facility.destroyed",
                STOCKPILE_NODE_CHANGED = "stockpile.nodeChanged",
            },
        }
        Events = { OnTick = {
            Add = function(callback) tickCallback = callback end,
        } }
        PNC.Server = PNC.Server or {}
        PNC.Server.TickRegistry = {
            Register = function(_, spec)
                tickCallback = type(spec) == "table" and spec.pump or nil
            end,
        }
        isServer = function() return false end
        getSpecificPlayer = function() return player end

        T.load("ProjectHoomans", "server",
            "PNC/Colony/ColonyManagement/PNC_ColonyManagement_SettlementSync.lua")

        T.truthy(listeners[PNC.EventTypes.FACILITY_STATE_CHANGED],
            "facility state changes are not subscribed")
        listeners[PNC.EventTypes.FACILITY_STATE_CHANGED]({ facilityId = "facility-1" })
        T.falsy(sent, "settlement delta was sent before the coalescing tick")
        T.truthy(tickCallback, "settlement sync did not install its tick flush")
        tickCallback()
        T.truthy(sent, "facility state change did not push a settlement delta")
        T.equal(sent.target, player, "settlement delta targeted the wrong player")
        T.equal(sent.settlement.id, base.id,
            "settlement delta was built from the wrong base")
    end)

    T.test("core_provider_position_sync", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        local Core = require "PsychopatzCore/Actors/PsychopatzActors"
        T.load("ProjectHoomans", "shared", "PNC/Core/Persistence/PNC_Persistence_CoreProvider.lua")

        local Adapter = PNC.Persistence.CoreProvider
        local registry = Core.NewRegistry()

        local dirtyReasons = {}
        local coreEnv = {
            Actors = {
                DefaultRegistry = registry,
                Provider = Core.Provider,
            },
            ActorProjectionSync = {
                MarkDirty = function(reason)
                    dirtyReasons[#dirtyReasons + 1] = tostring(reason or "")
                end,
            },
        }

        local actor, actorReason = registry:Create({
            actorId = "npcHostileRoam_POS1",
            identitySeed = "hostile-roam-pos-seed",
            world = {
                location = {
                    position = { x = 10653, y = 10288, z = 0 },
                },
            },
        })
        T.truthy(actor, actorReason)

        local record = {
            id = actor.actorId,
            coreActorID = actor.actorId,
            coreBacked = true,
            alive = true,
            presenceState = PNC.Const.PRESENCE_LIVE,
            x = 10650.5,
            y = 10284.25,
            z = 0,
            liveBodyInstanceID = "6553936",
            runtime = {},
        }

        -- 1. Materialization syncs both lease and canonical Core position.
        dirtyReasons = {}
        local ok, status = Adapter.SyncPresenceLease(record, nil, coreEnv, { now = 13.7 })
        T.truthy(ok, status)
        T.equal(status, "materialized")
        local afterMat = registry:Get(actor.actorId)
        T.equal(afterMat.providerLease.state, "materialized")
        T.near(afterMat.world.location.position.x, 10650.5, 0.001)
        T.near(afterMat.world.location.position.y, 10284.25, 0.001)
        T.truthy(#dirtyReasons > 0, "materialize lease+position sync marks projection dirty")

        -- 2. Abstraction after roaming syncs the new coordinates immediately into Core.
        record.x = 10623.0
        record.y = 10198.4
        record.z = 0
        record.presenceState = PNC.Const.PRESENCE_ABSTRACT
        dirtyReasons = {}
        ok, status = Adapter.SyncPresenceLease(record, nil, coreEnv, { now = 14.6 })
        T.truthy(ok, status)
        T.equal(status, "abstract")
        local afterAbs = registry:Get(actor.actorId)
        T.equal(afterAbs.providerLease.state, "abstract")
        T.near(afterAbs.world.location.position.x, 10623.0, 0.001)
        T.near(afterAbs.world.location.position.y, 10198.4, 0.001)
        T.truthy(#dirtyReasons > 0, "abstract lease+position sync marks projection dirty")

        -- 3. Subsequent position-only SyncPromotedCoreActorToCore dirties projection
        -- even when appearance/identity/inventory are unchanged.
        record.x = 10621.5
        record.y = 10381.6
        dirtyReasons = {}
        local synced, syncResult = Adapter.SyncPromotedCoreActorToCore(record, coreEnv)
        T.truthy(synced, "SyncPromotedCoreActorToCore succeeds for world-only patch")
        T.truthy(type(syncResult) == "table" and syncResult.committed == true)
        local afterSync = registry:Get(actor.actorId)
        T.near(afterSync.world.location.position.x, 10621.5, 0.001)
        T.near(afterSync.world.location.position.y, 10381.6, 0.001)
        T.truthy(#dirtyReasons > 0, "world-only Core commit marks projection dirty")

        -- 4. No-op sync when position already matches Core does not recommit.
        local revBefore = afterSync.revision
        dirtyReasons = {}
        ok, status = Adapter.SyncPresenceLease(record, nil, coreEnv, { now = 14.7 })
        T.truthy(ok, status)
        T.equal(status, "already_abstract")
        T.equal(registry:Get(actor.actorId).revision, revBefore, "unchanged position does not bump revision")
        T.equal(#dirtyReasons, 0, "unchanged position does not dirty projection")
    end)

    T.test("core_radio_ephemeral_signals_service", function()
        -- uses shared kernel T
        local CORE_ROOT = T.path("PsychopatzCore", "root", "")
        local prevIsClient, prevIsServer = _G.isClient, _G.isServer
        _G.isClient = function() return false end
        _G.isServer = function() return false end

        T.load(CORE_ROOT .. "shared/PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals.lua")
        local Ephemeral = PsychopatzCore.RadioEphemeralSignals
        Ephemeral.ResetForTests()

        local entry = Ephemeral.Publish({
            id = "test:eph:1",
            ownerModID = "ProjectHoomans",
            category = "sos",
            title = "SOS Test",
            text = "Mayday from Rosewood!",
            x = 8100,
            y = 11500,
            priority = 75,
            ttlHours = 2.0,
        }, 10.0)
        T.truthy(entry ~= nil, "Core publishes ephemeral FM radio signal")
        T.truthy(entry.freqKhz >= 88400 and entry.freqKhz <= 107800,
            "ephemeral signal stays inside standard walkie-talkie FM band")
        T.equal(#Ephemeral.List(11.0), 1, "active before TTL")
        T.equal(#Ephemeral.List(13.0), 0, "pruned cleanly after TTL")

        Ephemeral.ResetForTests()
        _G.isClient, _G.isServer = prevIsClient, prevIsServer
    end)

    T.test("faction_debug_window_snapshot", function()
        -- uses shared kernel T
        local ROOT =
            T.path("ProjectHoomans", "client", "PNC/")
        local CONTROLS = ROOT
            .. "UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_Controls.lua"
        local SNAPSHOT = ROOT
            .. "UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_Snapshot.lua"

        local model = {
            BuildMobilePoolCounts = function()
                return {
                    all = 5,
                    staging = 1,
                    player_colony = 2,
                    ai_settlement = 1,
                    street_roaming = 1,
                }
            end,
            MobileFilterCount = function(counts, filter)
                return counts[filter] or 0
            end,
            MobileFilterLabel = function(filter)
                return filter
            end,
        }

        PNC = {
            FactionDebugUI = {
                Internal = {
                    Model = model,
                    ClientState = {},
                    UI = {
                        SetButtonVariant = function(button, variant)
                            button.variant = variant
                        end,
                    },
                    Text = function(key) return key end,
                },
            },
        }
        ISPNCFactionDebugWindow = {}

        T.load(CONTROLS)
        T.load(SNAPSHOT)

        local window = {
            controls = {},
            mobileFilter = "player_colony",
        }
        for index in ipairs(PNC.FactionDebugUI.Internal.Controls) do
            window.controls[index] = {
                setTitle = function(button, title)
                    button.title = title
                end,
            }
        end

        ISPNCFactionDebugWindow.refreshMobileFilterControls(
            window,
            {}
        )

        local controls = PNC.FactionDebugUI.Internal.Controls
        local map = PNC.FactionDebugUI.Internal.MobileFilterControlMap
        local function buttonFor(filter)
            for index, definition in ipairs(controls) do
                if map[definition.id] == filter then
                    return window.controls[index]
                end
            end
            return nil
        end

        T.equal(buttonFor("all").title, "all (5)",
            "all mobile filter refreshes its count")
        T.equal(buttonFor("player_colony").title, "player_colony (2)",
            "player mobile filter refreshes its count")
        T.equal(buttonFor("player_colony").variant, "selected",
            "active mobile filter receives selected styling")
        T.equal(buttonFor("ai_settlement").variant, "quiet",
            "inactive mobile filter receives quiet styling")
    end)

    T.test("inventory_equipment_sync", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local dirtyReasons = {}
        local auditEvents = {}
        local warnings = {}
        local bridgeCalls = 0
        PNC = {
            Const = { GENERATOR_VERSION = 3 },
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, entry in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(entry)
                    end
                    return output
                end,
                LogWarn = function(message)
                    warnings[#warnings + 1] = message
                end,
            },
            PerformanceScalingDiagnostics = {
                InventoryAuditEnabled = true,
                LogInventoryAudit = function(eventName, fields)
                    auditEvents[#auditEvents + 1] = {
                        eventName = eventName,
                        fields = fields,
                    }
                end,
            },
            Equipment = {
                CreateItem = function() return {} end,
                EnsureRecordEquipment = function(record) return record.equipment end,
                StoreVisualStateInItemState = function(item, visual)
                    item.itemState = item.itemState or {}
                    item.itemState.visualState = visual
                end,
            },
            Registry = {
                MarkDirty = function(_, reason)
                    dirtyReasons[#dirtyReasons + 1] = reason
                end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Inventory/PNC_Inventory.lua")
        local Inventory = PNC.Inventory
        T.equal(type(Inventory.Internal.EquipmentImportAudit), "table",
            "equipment import diagnostics load before the sync service")
        T.equal(type(Inventory.Internal.EquipmentImportAudit.LogEquipmentSync), "function",
            "equipment import diagnostics expose their bounded logger")
        Inventory.CoreBridge = {
            refreshCanonical = function()
                bridgeCalls = bridgeCalls + 1
            end,
        }
        local getContainerProfile = Inventory.Internal.getContainerProfile
        Inventory.Internal.getContainerProfile = function(fullType)
            if fullType == "Base.Bag" then
                return {
                    capacity = 20,
                    weightReduction = 0.5,
                    wearableSlot = "Back",
                }
            end
            return getContainerProfile(fullType)
        end

        local record = {
            id = "npc_inventory_sync",
            equipment = {
                primaryFullType = "Base.HandAxe",
                primaryVisual = { fullType = "Base.HandAxe", marker = "visual" },
                secondaryFullType = "Base.HandTorch",
                worn = { Torso = "Base.Jacket" },
                attached = { Back = "Base.Bag", Belt = "Base.Wallet" },
            },
            inventory = {
                revision = 7,
                maxWeight = 12,
                items = {
                    old_primary = {
                        id = "old_primary", type = "Base.HandAxe",
                        container = "root", equipSlot = "primary",
                    },
                    old_bag = {
                        id = "old_bag", type = "Base.Bag", container = "root",
                        wornSlot = "Back", bagContainer = "bag_old",
                        maxWeight = 20,
                    },
                    keep_root = {
                        id = "keep_root", type = "Base.WaterBottle",
                        container = "root", itemState = { fluidAmount = 0.5 },
                    },
                    keep_bag = {
                        id = "keep_bag", type = "Base.WaterBottle",
                        container = "bag_old", preferredContainer = "bag",
                    },
                    selected_water = {
                        id = "selected_water", type = "Base.WaterBottle",
                        container = "bag_old", preferredContainer = "bag",
                        equipSlot = "waterContainer",
                        itemState = { fluidPrimaryType = "Water" },
                    },
                },
                containers = {
                    root = { maxWeight = 12, items = { "old_primary", "old_bag", "keep_root" } },
                    bag_old = { maxWeight = 20, items = { "keep_bag", "selected_water" } },
                },
                equipped = { primary = "old_primary", bag = "old_bag", waterContainer = "selected_water" },
                worn = { Back = "old_bag" },
                attached = {},
            },
            runtime = { inventory = { nextItemSerial = 200, opLog = {} } },
        }

        local synced = Inventory.SyncFromEquipment(record, "smoke_test")
        T.equal(synced, record.inventory, "sync returns the installed inventory")
        T.equal(record.inventory.revision, 8,
            "sync advances the prior revision instead of resetting it")
        T.equal(record.inventory.items.old_primary, nil,
            "equipment state replaces the previously equipped item")
        T.equal(record.inventory.items.keep_root.itemState.fluidAmount, 0.5,
            "unequipped root item state is preserved")
        local newBag = record.inventory.items[record.inventory.worn.Back]
        T.equal(newBag.type, "Base.Bag", "attached back bag is projected into inventory")
        T.equal(newBag.maxWeight, 20, "bag profile capacity is preserved")
        T.equal(record.inventory.items.keep_bag.container, newBag.bagContainer,
            "unequipped bag item moves into the new equipped bag")
        T.equal(record.inventory.items.selected_water.container, newBag.bagContainer,
            "selected water container follows the new equipped bag")
        T.equal(record.inventory.equipped.waterContainer, "selected_water",
            "selected water container remains equipped")
        T.equal(record.inventory.items[record.inventory.equipped.primary].type,
            "Base.HandAxe", "primary equipment is projected")
        T.equal(record.inventory.items[record.inventory.equipped.primary]
            .itemState.visualState.marker, "visual",
            "primary visual state is stored with the logical item")
        T.equal(record.inventory.items[record.inventory.equipped.secondary].type,
            "Base.HandTorch", "secondary equipment is projected")
        T.equal(record.inventory.items[record.inventory.attached.Belt].type,
            "Base.Wallet", "attached equipment is projected")
        T.equal(dirtyReasons[1], "inventory", "successful sync marks the registry record dirty")
        T.equal(bridgeCalls, 1, "cache rebuild reaches the canonical inventory bridge")

        local auditFields = table.concat(auditEvents[1].fields, " ")
        T.equal(auditEvents[1].eventName, "equipment_sync",
            "sync emits the bounded diagnostic event")
        T.contains(auditFields, "reason=smoke_test", "sync reason is diagnosed")
        T.contains(auditFields, "revision_before=7", "prior revision is diagnosed")
        T.contains(auditFields, "revision_after=8", "new revision is diagnosed")
        T.equal(string.find(auditFields, "keep_bag", 1, true), nil,
            "diagnostic fields omit raw item IDs")

        local invalidWater = {
            id = "npc_invalid_water",
            equipment = { worn = {}, attached = {} },
            inventory = {
                revision = 2,
                items = {
                    broken_water = {
                        id = "broken_water", container = "root",
                        equipSlot = "waterContainer",
                    },
                },
                containers = { root = { items = { "broken_water" } } },
                equipped = { waterContainer = "broken_water" },
                worn = {}, attached = {},
            },
            runtime = { inventory = { nextItemSerial = 0, opLog = {} } },
        }
        local invalidWaterSync = Inventory.SyncFromEquipment(invalidWater, "invalid_water")
        T.equal(invalidWaterSync, invalidWater.inventory,
            "invalid selected water payload is skipped without aborting sync")
        T.equal(invalidWater.inventory.equipped.waterContainer, nil,
            "invalid selected water item is not retained as an equipment reference")

        local unavailableInventory = {
            revision = 3,
            items = { keep = { id = "keep", type = "Base.WaterBottle", container = "root" } },
            containers = { root = { items = { "keep" } } },
            equipped = {}, worn = {}, attached = {},
        }
        local unavailableEquipment = {
            id = "npc_equipment_unavailable",
            inventory = unavailableInventory,
            runtime = { inventory = { nextItemSerial = 0, opLog = {} } },
        }
        PNC.Equipment.EnsureRecordEquipment = function() return nil end
        local unavailableResult, unavailableReason = Inventory.SyncFromEquipment(
            unavailableEquipment,
            "missing_equipment"
        )
        T.equal(unavailableResult, nil, "missing equipment adapter fails safely")
        T.equal(unavailableReason, "equipment_unavailable",
            "missing equipment adapter returns an explicit reason")
        T.equal(unavailableEquipment.inventory, unavailableInventory,
            "failed sync leaves the previous inventory installed")
        T.equal(#warnings, 1, "missing equipment adapter is reported")
    end)

    T.test("inventory_replication", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local tickHandler
        local pushes = {}

        -- The server hook must use the native PZ event table, not the shared
        -- PsychopatzCore event bus table with the same conventional name.
        Events = {
            OnTick = {
                Add = function(handler) tickHandler = handler end,
            },
        }

        PNC = {
            Core = { IsAuthority = function() return true end },
            Network = {
                PushInventoryDelta = function(record)
                    pushes[#pushes + 1] = record
                    return 1
                end,
            },
        }

        T.load("ProjectHoomans", "server",
            "PNC/Server/PNC_ServerInventory.lua")
        local replication = PNC.InventoryReplication

        T.truthy(tickHandler, "inventory replication registers one native tick hook")
        local record = { id = "npc-replication", inventory = { revision = 2 } }
        local eventType = PNC.EventTypes.NPC_INVENTORY_CHANGED

        EventBus.emit(eventType, record, {}, "food_use")
        EventBus.emit(eventType, record, {}, "drink_use")
        T.equal(#pushes, 0, "inventory mutations wait for the coalesced flush")
        T.equal(replication.pendingCount, 1, "same-tick mutations share one pending NPC")

        tickHandler()
        T.equal(#pushes, 1, "one delta push is made for coalesced mutations")
        T.equal(pushes[1], record, "the authoritative record reaches the network")
        T.equal(replication.pendingCount, 0, "flush clears the pending count")

        tickHandler()
        T.equal(#pushes, 1, "idle ticks do not perform inventory work")
    end)

    T.test("inventory_sync_recovery", function()
        -- uses shared kernel T
        local CLIENT_ROOT = T.path("ProjectHoomans", "client", "")
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")

        T.addPackagePaths()

        local function copy(value)
            if type(value) ~= "table" then return value end
            local result = {}
            for key, entry in pairs(value) do result[key] = copy(entry) end
            return result
        end

        local sentRequests = {}
        local registered = {}
        local fullPayloads = 0
        local deltaPayloads = 0

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_FULL_SYNC_REQUEST = "FullSyncRequest",
                CMD_REQUEST_CHARACTER = "RequestCharacter",
                CMD_REQUEST_ROSTER_PORTRAIT = "RequestRosterPortrait",
                CMD_REQUEST_CHARACTER_INVENTORY = "RequestCharacterInventoryPayload",
                CMD_CHARACTER_PAYLOAD = "CharacterPayload",
                CMD_CHARACTER_INVENTORY_PAYLOAD = "CharacterInventoryPayload",
                CMD_INVENTORY_DELTA = "InventoryDelta",
                CMD_INVENTORY_RESULT = "InventoryResult",
            },
            Core = {
                DeepCopy = copy,
                Now = function() return 1 end,
                IsClientOnly = function() return true end,
                LogWarn = function() end,
            },
            Network = {
                ClientState = {
                    characterPayloads = {},
                    snapshots = {},
                },
            },
            Client = {
                Internal = {
                    RegisterServerCommand = function(command, handler)
                        registered[command] = handler
                    end,
                },
            },
        }

        package.preload["PNC/Knowledge/PNC_KnowledgeInterest"] = function()
            return {}
        end

        getSpecificPlayer = function() return {} end
        sendClientCommand = function(_, module, command, args)
            sentRequests[#sentRequests + 1] = {
                module = module,
                command = command,
                args = args,
            }
        end

        T.load(CLIENT_ROOT .. "PNC/Networking/PNC_ClientRequests.lua")
        T.truthy(PNC.Client.RequestCharacterPayload("npc-1", true),
            "full inventory request was not sent")
        T.equal(sentRequests[1].args.forceFull, true,
            "full inventory request did not set forceFull")
        T.equal(sentRequests[1].args.inventoryRevision, nil,
            "full inventory request still used a stale revision")

        PNC.Client.RequestCharacterPayload = function(npcID, forceFull)
            sentRequests[#sentRequests + 1] = {
                npcID = npcID,
                forceFull = forceFull,
            }
            return true
        end

        PNC.Network.ClientState.characterPayloads["npc-1"] = {
            inventory = {
                revision = 4,
                summary = { revision = 4 },
                items = {},
                containers = {},
            },
        }

        T.load(CLIENT_ROOT .. "PNC/Networking/PNC_ClientInventoryCommands.lua")
        registered[PNC.Const.CMD_INVENTORY_DELTA]({
            npcId = "npc-1",
            fromRevision = 4,
            inventoryRevision = 5,
            ops = {{ op = "update", itemID = "missing", itemState = {} }},
        })
        local recoveryRequest = sentRequests[#sentRequests]
        T.equal(recoveryRequest.command, PNC.Const.CMD_REQUEST_CHARACTER_INVENTORY,
            "rejected delta did not request an inventory snapshot")
        T.equal(recoveryRequest.args.id, "npc-1",
            "inventory recovery request did not target the correct NPC")
        T.truthy(recoveryRequest.args.requestID,
            "inventory recovery request did not register a request ID")

        local payloadApplied = {}
        PNC.InventoryWindow = {
            OnInventoryPayloadApplied = function(npcID, revision, source)
                payloadApplied[#payloadApplied + 1] = {
                    npcID = npcID, revision = revision, source = source,
                }
            end,
        }
        PNC.Network.ClientState.characterPayloads["npc-full"] = {
            revision = 7,
            inventory = {
                revision = 4, summary = { revision = 4 },
                items = {
                    water = {
                        id = "water", type = "Base.WaterBottle",
                        itemState = { fluidAmount = 0 },
                    },
                },
                containers = { root = { items = { "water" } } },
            },
        }
        registered[PNC.Const.CMD_CHARACTER_PAYLOAD]({
            npcId = "npc-full", revision = 7, inventoryFull = true,
            inventory = {
                revision = 4, summary = { revision = 4 },
                items = {
                    water = {
                        id = "water", type = "Base.WaterBottle",
                        itemState = { fluidAmount = 1, fluidCapacity = 1,
                            fluidPrimaryType = "Water" },
                    },
                },
                containers = { root = { items = { "water" } } },
            },
        })
        T.equal(PNC.Network.ClientState.characterPayloads["npc-full"].inventory.items.water
            .itemState.fluidAmount, 1,
            "equal-revision full payload did not replace stale item state")
        T.equal(payloadApplied[1].source, "character_payload",
            "full payload did not invalidate the open inventory window")
        registered[PNC.Const.CMD_CHARACTER_PAYLOAD]({
            npcId = "npc-full", revision = 6, inventoryFull = true,
            inventory = {
                revision = 5, summary = { revision = 5 },
                items = {
                    water = {
                        id = "water", type = "Base.WaterBottle",
                        itemState = { fluidAmount = 0 },
                    },
                },
                containers = { root = { items = { "water" } } },
            },
        })
        T.equal(PNC.Network.ClientState.characterPayloads["npc-full"].revision, 7,
            "late older character payload replaced the newer cached snapshot")
        T.equal(PNC.Network.ClientState.characterPayloads["npc-full"].inventory.items.water
            .itemState.fluidAmount, 1,
            "late older inventory payload replaced newer item state")
        T.equal(payloadApplied[2], nil,
            "late stale payload triggered a window refresh callback")

        PNC.ServerCommandRouter = {
            Register = function(command, handler)
                registered["server:" .. command] = handler
            end,
        }
        PNC.Registry = {
            Get = function(id) return id == "npc-1" and { id = id } or nil end,
        }
        PNC.Network.CanViewCharacter = function() return true end
        PNC.Network.SendCharacterPayload = function() fullPayloads = fullPayloads + 1 end
        PNC.Network.SendInventoryDelta = function() deltaPayloads = deltaPayloads + 1 end

        T.load(SERVER_ROOT .. "PNC/Networking/Handlers/PNC_ServerCharacterReplicationCommandHandler.lua")
        local handler = registered["server:" .. PNC.Const.CMD_REQUEST_CHARACTER]
        T.truthy(handler, "character request handler was not registered")
        handler({}, { id = "npc-1", forceFull = true })
        T.equal(fullPayloads, 1, "forceFull request did not send full payload")
        T.equal(deltaPayloads, 0, "forceFull request incorrectly sent a delta")
        handler({}, { id = "npc-1", inventoryRevision = 4 })
        T.equal(deltaPayloads, 1, "normal revision request stopped using deltas")
    end)

    T.test("lightweight_domain_delta_replication", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 10000
        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local out = {}
            for k, v in pairs(value) do out[k] = deepCopy(v) end
            return out
        end

        local modernPlayer = {
            getUsername = function() return "ModernClient" end,
            getOnlineID = function() return 11 end,
            getX = function() return 100 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
        }
        local legacyPlayer = {
            getUsername = function() return "LegacyClient" end,
            getOnlineID = function() return 12 end,
            getX = function() return 102 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
        }
        local clients = { modernPlayer, legacyPlayer }
        local sentToServer = {}
        local sentToClients = {}
        local clientHandlers = {}
        local appearanceRollCalls = 0
        local skillsSnapshotCalls = 0
        local inventorySummaryCalls = 0

        local npc = {
            id = "npc_l3_1",
            name = "Doyle",
            identitySeed = 4242,
            tacticalClass = "neutral",
            weaponMode = "melee",
            attackType = "auto",
            alive = true,
            persist = true,
            recruited = false,
            x = 101,
            y = 101,
            z = 0,
            presenceState = "live",
            presenceRevision = 1,
            liveBodyOnlineID = 777,
            health = { current = 85, max = 100, state = "normal", body = { wounds = {}, parts = {} } },
            stamina = { current = 90, max = 100, baseMax = 100, state = "normal" },
            equipment = {
                primaryFullType = "Base.Axe",
                worn = { Hat = "Base.Hat_Beany" },
                attached = {},
            },
            hostility = { players = "neutral", zombies = "hostile" },
            runtime = { appearanceCache = { hairModel = "Short" }, target = { kind = "zombie" } },
        }

        local coreIdSerial = 0
        PNC = {
            Core = {
                Now = function() return now end,
                GenerateID = function(prefix)
                    coreIdSerial = coreIdSerial + 1
                    return tostring(prefix or "id") .. "_" .. tostring(coreIdSerial)
                end,
                IsAuthority = function() return true end,
                DeepCopy = deepCopy,
                ShallowCopy = function(t)
                    local o = {}
                    for k, v in pairs(t or {}) do o[k] = v end
                    return o
                end,
                LogWarn = function() end,
                Distance = function(x1, y1, x2, y2)
                    return math.sqrt((x1 - x2)^2 + (y1 - y2)^2)
                end,
                ForEachPlayer = function(cb)
                    for _, p in ipairs(clients) do cb(p) end
                end,
            },
            Registry = {
                Data = { npc_l3_1 = npc },
                Get = function(id) return id == npc.id and npc or nil end,
                ForEach = function(cb) cb(npc) end,
            },
            SpatialIndex = {
                QueryNPCs = function() return { npc } end,
            },
            Skills = {
                BuildSnapshot = function()
                    skillsSnapshotCalls = skillsSnapshotCalls + 1
                    return { Axe = 4 }
                end,
            },
            Inventory = {
                BuildSummaryPayload = function()
                    inventorySummaryCalls = inventorySummaryCalls + 1
                    return { revision = 1, itemCount = 2 }
                end,
            },
            Client = {
                Internal = {
                    GetPlayer = function() return modernPlayer end,
                    RegisterServerCommand = function(cmd, cb)
                        clientHandlers[cmd] = cb
                    end,
                    RequestID = function(prefix)
                        return tostring(prefix or "req") .. "_1"
                    end,
                },
            },
            KnowledgeInterest = {
                CollectNPCIDs = function() return {} end,
            },
        }

        Events = { OnDisconnect = { Add = function() end } }
        isServer = function() return true end
        isClient = function() return false end
        sendServerCommand = function(player, _, command, args)
            sentToClients[#sentToClients + 1] = { player = player, command = command, args = args }
        end
        sendClientCommand = function(player, _, command, args)
            sentToServer[#sentToServer + 1] = { player = player, command = command, args = args }
        end

        require "PNC/Core/Base/PNC_Constants"
        require "PNC/Core/Identity/PNC_Identity"
        require "PNC/Core/Identity/PNC_Identity_Portrait"

        PNC.Identity.GetCharacterSummary = function(record)
            return {
                identitySeed = record.identitySeed,
                displayName = record.name,
                archetypeID = "core.survivor",
                archetypeLabel = "Survivor",
                isFemale = false,
                survivor = {},
            }
        end
        PNC.Identity.RollAppearance = function(record)
            appearanceRollCalls = appearanceRollCalls + 1
            return record.runtime.appearanceCache
        end

        package.preload["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"] = function()
            return {}
        end

        require "PNC/Core/Networking/PNC_Network"
        require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerCharacterReplicationCommandHandler"
        require "PNC/Networking/PNC_ClientRosterCommands"
        require "PNC/Networking/ClientRequests/PNC_ClientRequests_Bootstrap"

        local Net = PNC.Network
        local Const = PNC.Const
        local Router = PNC.ServerCommandRouter
        local Client = PNC.Client

        -- 1. Verify full event classification table & unrelated-domain exclusion on every delta builder.
        local expectedKinds = {
            tick = "presence",
            position_recovery = "presence",
            grounded_recovery = "presence",
            body_online_id = "presence",
            animation_scene = "presence",
            combat_damage = "combat_damage",
            damage = "combat_damage",
            player_damage = "combat_damage",
            zombie_bite = "combat_damage",
            attack_start = "combat_state",
            attack_hit = "combat_state",
            attack_finish = "combat_state",
            reload_finished = "combat_state",
            weapon_restore_ranged = "combat_state",
            weapon_fallback_melee = "combat_state",
            weapon_fallback_shove = "combat_state",
            weapon_mode = "combat_state",
            hostility = "combat_state",
            npc_wound = "health_wounds",
            self_bandaged = "health_wounds",
            bandaged = "health_wounds",
            medical_care_started = "health_wounds",
            medical_care_treating = "health_wounds",
            medical_care_ended = "health_wounds",
            infection_mild = "health_wounds",
            heal = "health_wounds",
            equipment = "equipment",
            equipment_changed = "equipment",
            equipment_visuals = "equipment",
            interest_enter = "full",
            spawn = "full",
            materialize = "full",
            death = "full",
            gap_repair = "full",
            reconnect = "full",
            fallback = "full",
        }
        for evName, expectedKind in pairs(expectedKinds) do
            T.equal(Net.ResolveEventDeltaKind(evName), expectedKind,
                "wrong deltaKind mapping for event " .. tostring(evName))
        end

        -- Check unrelated heavy domains are NOT built or emitted for narrow events.
        appearanceRollCalls = 0
        skillsSnapshotCalls = 0
        inventorySummaryCalls = 0

        for _, evName in ipairs({
            "attack_start", "reload_finished", "weapon_restore_ranged",
            "combat_damage", "npc_wound", "medical_care_treating",
            "self_bandaged", "equipment_changed", "position_recovery",
        }) do
            local delta = Net.BuildDomainDelta(npc, Net.ResolveEventDeltaKind(evName), true)
            T.truthy(delta ~= nil, "narrow delta built for " .. evName)
            T.equal(delta.appearance, nil, evName .. " must not include appearance")
            T.equal(delta.skillLevels, nil, evName .. " must not include skillLevels")
            T.equal(delta.inventorySummary, nil, evName .. " must not include inventorySummary")
            T.equal(delta.vanillaTraits, nil, evName .. " must not include vanillaTraits")
            T.equal(delta.travel, nil, evName .. " must not include travel")
        end
        T.equal(appearanceRollCalls, 0, "narrow deltas must never roll full appearance")
        T.equal(skillsSnapshotCalls, 0, "narrow deltas must never build skillLevels")
        T.equal(inventorySummaryCalls, 0, "narrow deltas must never build inventorySummary")

        -- Reset record replica metadata before wire session.
        npc.runtime.domainRevisions = nil
        npc.runtime.replicaIncarnation = nil
        npc.runtime.replicaSequence = 0

        -- 2. Negotiate mixed capabilities: modernPlayer supports P1-P4 + domain deltas; legacyPlayer disables domain deltas.
        sentToClients = {}
        Router.Handle(Const.CMD_FULL_SYNC_REQUEST, modernPlayer, {
            domainDeltaProtocol = Const.DOMAIN_DELTA_PROTOCOL,
            portraitProtocol = Const.ROSTER_PORTRAIT_PROTOCOL,
        })
        T.equal(#sentToClients, 3, "modern join sends begin/chunk/end")
        for _, pkt in ipairs(sentToClients) do
            clientHandlers[pkt.command](pkt.args)
        end

        sentToClients = {}
        Router.Handle(Const.CMD_FULL_SYNC_REQUEST, legacyPlayer, {
            domainDeltaProtocol = 0,
        })
        T.equal(#sentToClients, 3, "legacy join sends begin/chunk/end")

        -- Enter interest for both players -> initial baseline "full" snapshot stamped with replicaIncarnation & domainRevisions.
        sentToClients = {}
        Net.RefreshInterestSets(11000)
        T.equal(#sentToClients, 2, "both modern & legacy enter interest")
        for _, pkt in ipairs(sentToClients) do
            if pkt.player == modernPlayer then
                T.equal(pkt.args.snapshot.deltaKind, "full", "interest_enter sends full baseline")
                T.truthy(pkt.args.snapshot.portraitRef ~= nil, "modern interest_enter preserves lean portraitRef")
                T.equal(pkt.args.snapshot.portrait, nil, "modern interest_enter omits inline portrait")
                clientHandlers[pkt.command](pkt.args)
            else
                T.truthy(pkt.args.snapshot.portrait ~= nil, "legacy interest_enter keeps inline portrait")
            end
        end

        local modernBaseline = assert(Net.ClientState.snapshots.npc_l3_1)
        T.equal(modernBaseline.skillLevels.Axe, 4, "interest_enter established detailed skill baseline on client")

        -- 3. Mixed-capability narrow mutation broadcast:
        --    modernPlayer receives narrow combat_state delta + portraitRef (no skills/appearance rebuild),
        --    legacyPlayer receives full fallback snapshot + inline portrait!
        npc.weaponMode = "ranged"
        npc.equipment.primaryFullType = "Base.Shotgun"
        sentToClients = {}
        local fullBeforeMixed = tonumber(Net.Metrics.fullSnapshots) or 0
        local fallbackBeforeMixed = tonumber(Net.Metrics.fallbackSnapshots) or 0
        local combatStateBeforeMixed = tonumber(Net.Metrics.combatStateDeltas) or 0

        Net.BroadcastRecord(npc, "weapon_restore_ranged")

        T.equal(#sentToClients, 2, "broadcast reaches both modern & legacy recipients")
        local modMsg, legMsg
        for _, pkt in ipairs(sentToClients) do
            if pkt.player == modernPlayer then modMsg = pkt.args else legMsg = pkt.args end
        end
        T.truthy(modMsg and legMsg)
        T.equal(modMsg.snapshot.deltaKind, "combat_state", "modern client receives narrow combat_state delta")
        T.equal(modMsg.snapshot.domainRevision, 1, "first combat_state delta is rev 1")
        T.equal(modMsg.snapshot.skillLevels, nil, "modern narrow delta omits skillLevels")
        T.equal(legMsg.snapshot.deltaKind, "full", "legacy client receives full fallback snapshot")
        T.truthy(legMsg.snapshot.portrait ~= nil, "legacy fallback preserves inline portrait")
        T.equal(Net.Metrics.combatStateDeltas, combatStateBeforeMixed + 1, "server built 1 combat_state delta")
        T.equal(Net.Metrics.fallbackSnapshots, fallbackBeforeMixed + 1, "server built 1 fallback snapshot for legacy")

        -- Apply modern combat_state rev 1 -> merges weaponMode without clobbering existing skillLevels baseline!
        clientHandlers[Const.CMD_SYNC_RECORD](modMsg)
        T.equal(Net.ClientState.snapshots.npc_l3_1.weaponMode, "ranged", "modern client updated weaponMode from delta")
        T.equal(Net.ClientState.snapshots.npc_l3_1.skillLevels.Axe, 4, "merge preserved baseline skillLevels")
        T.equal(Net.ClientState.domainRevisions.npc_l3_1.domains.combat_state, 1, "client recorded domain rev 1")

        -- 4. Duplicate/stale domain delta is ignored cleanly.
        local gapsBefore = Net.ClientState.revisionGapsDetected
        npc.weaponMode = "stale_should_not_apply"
        local staleCopy = deepCopy(modMsg.snapshot)
        staleCopy.weaponMode = "stale_should_not_apply"
        staleCopy.domainRevision = 1
        clientHandlers[Const.CMD_SYNC_RECORD]({ event = "weapon_restore_ranged", snapshot = staleCopy })
        T.equal(Net.ClientState.snapshots.npc_l3_1.weaponMode, "ranged", "stale rev<=1 ignored")
        T.equal(Net.ClientState.revisionGapsDetected, gapsBefore, "stale delta did not count as gap")
        npc.weaponMode = "ranged"

        -- 5. Revision gap injection: skip rev 2 on the wire and deliver rev 3!
        now = now + 2000
        local skippedRev2 = Net.BuildDomainDelta(npc, "combat_state", true) -- rev 2 on server
        T.equal(skippedRev2.domainRevision, 2)
        -- Mutate HP/equipment on server too so repair snapshot proves full-current convergence!
        npc.health.current = 60
        npc.weaponMode = "melee"
        local rev3Delta = Net.BuildDomainDelta(npc, "combat_state", true) -- rev 3 (base=2 > client last=1)
        T.equal(rev3Delta.domainRevision, 3)

        sentToServer = {}
        local gapsBeforeInject = Net.ClientState.revisionGapsDetected
        clientHandlers[Const.CMD_SYNC_RECORD]({
            event = "attack_start",
            snapshot = rev3Delta,
        })
        T.equal(Net.ClientState.revisionGapsDetected, gapsBeforeInject + 1, "client detected combat_state gap (1 -> 3)")
        T.equal(#sentToServer, 1, "client emitted exactly 1 RequestRecordRepair")
        T.equal(sentToServer[1].command, Const.CMD_REQUEST_RECORD_REPAIR)
        T.equal(sentToServer[1].args.id, "npc_l3_1")
        T.equal(sentToServer[1].args.reason, "gap_repair")

        -- Route repair request through real ServerCommandRouter -> targeted full snapshot ONLY to modernPlayer!
        sentToClients = {}
        Router.Handle(sentToServer[1].command, modernPlayer, sentToServer[1].args)
        T.equal(#sentToClients, 1, "repair response targets only requesting client")
        T.equal(sentToClients[1].player, modernPlayer)
        T.equal(sentToClients[1].args.snapshot.deltaKind, "full", "repair delivers full snapshot")
        T.equal(sentToClients[1].args.snapshot.domainRevisions.combat_state, 3, "repair aligns domain revision")

        clientHandlers[sentToClients[1].command](sentToClients[1].args)
        T.equal(Net.ClientState.snapshots.npc_l3_1.hpCurrent, 60, "repair converged out-of-band HP update")
        T.equal(Net.ClientState.snapshots.npc_l3_1.weaponMode, "melee", "repair converged weaponMode")
        T.equal(Net.ClientState.domainRevisions.npc_l3_1.domains.combat_state, 3, "client domain revision aligned to 3")

        -- 6. Unsupported delta kind / protocol fallback triggers safe repair and does not corrupt state.
        now = now + 2000
        sentToServer = {}
        local unsupportedBefore = Net.ClientState.unsupportedDeltas
        clientHandlers[Const.CMD_SYNC_RECORD]({
            event = "future_event",
            snapshot = {
                id = "npc_l3_1",
                deltaKind = "future_unknown_v99",
                weaponMode = "corrupted",
            },
        })
        T.equal(Net.ClientState.unsupportedDeltas, unsupportedBefore + 1, "unsupported delta detected")
        T.equal(Net.ClientState.snapshots.npc_l3_1.weaponMode, "melee", "unsupported delta did not mutate client state")
        T.equal(#sentToServer, 1)
        T.equal(sentToServer[1].args.reason, "unsupported_delta")

        -- 7. Equipment narrow delta updates equipment + portraitRef cleanly (NPCReplicationScaling P1-P4 preserved).
        now = now + 2000
        npc.equipment.worn.Hat = "Base.Hat_Helmet"
        sentToClients = {}
        local eqBefore = Net.Metrics.equipmentDeltas
        Net.BroadcastRecord(npc, "equipment_changed")
        T.equal(Net.Metrics.equipmentDeltas, eqBefore + 1, "equipment_changed routed to equipment delta")
        local eqMod
        for _, pkt in ipairs(sentToClients) do
            if pkt.player == modernPlayer then eqMod = pkt.args end
        end
        T.equal(eqMod.snapshot.deltaKind, "equipment")
        T.equal(eqMod.snapshot.equipmentSummary.worn.Hat, "Base.Hat_Helmet")
        T.truthy(eqMod.snapshot.portraitRef ~= nil, "equipment delta keeps lean portraitRef")
        clientHandlers[Const.CMD_SYNC_RECORD](eqMod)
        T.equal(Net.ClientState.snapshots.npc_l3_1.equipmentSummary.worn.Hat, "Base.Hat_Helmet",
            "client applied equipment delta cleanly")

        -- 8. Removal clears client domain revision tracking.
        clientHandlers[Const.CMD_REMOVE_RECORD]({ id = "npc_l3_1", revision = 999, reason = "test_remove" })
        T.equal(Net.ClientState.snapshots.npc_l3_1, nil)
        T.equal(Net.ClientState.domainRevisions.npc_l3_1, nil, "removal cleared client domain revision tracking")
    end)

    T.test("lumber_progress_snapshot", function()
        -- uses shared kernel T
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] =
            function() return {} end
        package.preload["PsychopatzCore/Inventory/PsychopatzInventoryConstants"] =
            function() return { TYPE_ID = 1 } end

        local order = {
            id = "work:lumber", operation = "LUMBER", workerId = "npc:lumber",
            status = "WORKING", requiredWork = 1, progress = 0, payload = {},
        }
        local record = {
            id = "npc:lumber", runtime = {
                workOrderId = order.id,
                lumber = {
                    treeKey = "4:4:0", phase = "CHOPPING",
                    activityItemFullType = "Base.Axe",
                    remainingWork = 65, maxWork = 100,
                },
            },
        }

        PNC = {
            Core = { DeepCopy = copy },
            WorkDefinitions = { STATUS = {} },
            WorkRepository = {
                Get = function(id) return id == order.id and order or nil end,
            },
            Registry = {
                Get = function(id) return id == record.id and record or nil end,
            },
            WorkService = {
                Internal = {
                    terminal = function() return false end,
                    copy = copy,
                    workLocationState = function() return nil end,
                    locationPolicy = function() return nil end,
                },
                Queries = {
                    List = function() return { order } end,
                },
            },
        }

        local Snapshots = T.load("ProjectHoomans", "server",
            "PNC/Production/WorkService/PNC_WorkService_Snapshots.lua")
        local action = Snapshots.BuildActionInformation(record)
        T.equal(action.progress, 35,
            "lumber action progress comes from the tree ledger")
        T.equal(action.requiredWork, 100,
            "lumber action required work uses the tree maximum")
        T.equal(action.percent, 35,
            "lumber action percentage is visible while chopping")
        T.equal(action.treeRemainingWork, 65,
            "lumber action exposes remaining tree work")
        T.equal(action.treeKey, "4:4:0", "lumber action exposes its tree key")

        local task = Snapshots.Queries.BuildTaskSnapshot()
        T.equal(task[1].percent, 35,
            "task snapshot uses the same tree percentage as the nameplate")
        T.equal(task[1].activityItemFullType, "Base.Axe",
            "task snapshot reports the active lumber axe")

        -- The work lease is claimed before the first lumber execution tick. The
        -- presentation snapshot must not keep showing the bootstrap worker wait.
        order.phase = nil
        order.livePhase = nil
        record.runtime.lumber.phase = "WAITING_FOR_WORKER"
        record.runtime.lumber.waitingFor = "worker"
        record.runtime.lumber.waitingReason = "WAITING_FOR_WORKER"
        local claimedTreeAction = Snapshots.BuildActionInformation(record)
        T.equal(claimedTreeAction.phase, "TRAVEL",
            "claimed lumber order projects a travel phase immediately")
        T.falsy(claimedTreeAction.waitingFor,
            "claimed lumber order clears stale worker wait presentation")
        T.falsy(claimedTreeAction.waitingReason,
            "claimed lumber order clears stale worker wait reason")

        record.runtime.lumber.remainingWork = 0
        record.runtime.lumber.phase = "OUTPUT_APPROACH"
        local completedTreeAction = Snapshots.BuildActionInformation(record)
        T.equal(completedTreeAction.percent, 100,
            "tree remains complete while output is being delivered")
    end)

    T.test("mp_binding_targeted_recovery", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local lookupCount = 0
        local md = {}
        local body = {
            getOnlineID = function() return 77 end,
            getModData = function() return md end,
            isDead = function() return false end,
            getSquare = function() return {} end,
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                CLIENT_BODY_SCAN_UNRESOLVED_MS = 200,
            },
            Core = {
                IsClientOnly = function() return true end,
                Now = function() return now end,
            },
            Network = {
                ClientState = { snapshots = {} },
                FindZombieByOnlineID = function(onlineID)
                    lookupCount = lookupCount + 1
                    T.equal(onlineID, 77,
                        "targeted binding recovery looked up the wrong online id")
                    return body
                end,
            },
            ClientPresenceSync = {
                BodyByID = {},
                BodyByLease = {},
                BodyByOnlineID = {},
                BodyByInstanceID = {},
                NativePathStateByBody = {},
            },
        }

        isServer = function() return false end

        local Runtime = require
            "PNC/PresenceSync/PNC_MultiplayerBodyBinding_Runtime"

        local snapshot = {
            id = "npc_targeted",
            interestDetailed = true,
            alive = true,
            presenceState = "live",
            liveBodyLease = "lease_targeted",
            liveBodyOnlineID = 77,
            bodyBinding = {
                protocol = 1,
                session = "session_targeted",
                revision = 1,
                npcId = "npc_targeted",
                operation = "bind",
                incarnation = "lease_targeted",
                onlineId = 77,
            },
        }
        PNC.Network.ClientState.snapshots[snapshot.id] = snapshot

        -- Bind arrives before OnZombieUpdate observed the replica. AcceptSnapshot must
        -- perform one exact online-id recovery and stamp the replicated body.
        T.truthy(Runtime.AcceptSnapshot(snapshot),
            "authoritative binding snapshot was rejected")
        T.equal(lookupCount, 1,
            "unresolved binding did not perform one targeted replica lookup")
        T.equal(Runtime.Resolve(snapshot), body,
            "targeted lookup did not bind the engine replica")
        T.equal(md.PNC_UUID, snapshot.id,
            "targeted binding did not stamp npc identity")
        T.equal(md.PNC_BodyLease, snapshot.liveBodyLease,
            "targeted binding did not stamp incarnation")
        T.equal(md.PNC_MPBound, true,
            "targeted binding did not mark MP ownership")
        T.equal(PNC.ClientPresenceSync.BodyByID[snapshot.id], body,
            "targeted binding did not populate client body index")
        T.equal(
            PNC.ClientPresenceSync.BodyByOnlineID[tostring(77)],
            body,
            "targeted binding did not populate online-id index"
        )

        -- Once resolved, repeated UI/presence resolution is O(1) and performs no
        -- additional zombie-list/census lookup.
        for _ = 1, 5 do
            now = now + 10
            T.equal(Runtime.Resolve(snapshot), body,
                "resolved replica disappeared")
        end
        T.equal(lookupCount, 1,
            "resolved binding kept rescanning for the replica")

        -- If the targeted resolver initially misses, retries are cadence-bounded.
        Runtime.Reset()
        PNC.ClientPresenceSync.BodyByID = {}
        PNC.ClientPresenceSync.BodyByLease = {}
        PNC.ClientPresenceSync.BodyByOnlineID = {}
        md = {}
        local available = false
        PNC.Network.FindZombieByOnlineID = function(onlineID)
            lookupCount = lookupCount + 1
            return available and body or nil
        end
        lookupCount = 0
        snapshot.bodyBinding.revision = 2
        T.truthy(Runtime.AcceptSnapshot(snapshot),
            "pending binding snapshot was rejected")
        T.equal(lookupCount, 1, "initial pending lookup missing")
        T.equal(Runtime.Resolve(snapshot), nil,
            "missing replica resolved unexpectedly")
        T.equal(lookupCount, 1,
            "pending binding ignored unresolved lookup throttle")
        now = now + 250
        available = true
        T.equal(Runtime.Resolve(snapshot), body,
            "pending binding did not recover after retry cadence")
        T.equal(lookupCount, 2,
            "pending binding retry count was not bounded")
    end)

    T.test("mp_body_audit_streaming", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local removals = 0

        local function body(id, lease, onlineID, attached)
            local value = {
                current = attached and {} or nil,
                modData = {
                    PNC_UUID = id,
                    PNC_NPC = true,
                    PNC_BodyKind = "live",
                    PNC_BodyLease = lease,
                    PNC_TagVersion = 1,
                },
            }
            value.getModData = function(self) return self.modData end
            value.getCurrentSquare = function(self) return self.current end
            value.getOnlineID = function() return onlineID end
            return value
        end

        local recordA = {
            id = "player_a_companion",
            alive = true,
            presenceState = "live",
            runtime = { bodyLease = "lease_a", bodyLostSince = 900 },
        }
        local recordB = {
            id = "player_b_companion",
            alive = true,
            presenceState = "live",
            runtime = { bodyLease = "lease_b", bodyLostSince = 900 },
        }

        local bodyA = body(recordA.id, "lease_a", 11, true)
        local bodyB = body(recordB.id, "lease_b", 22, true)
        local census = { bodyA }

        local Registry = {
            LiveByID = {
                [recordA.id] = bodyA,
                [recordB.id] = bodyB,
            },
        }
        function Registry.EnsureLoaded() end
        function Registry.Get(id)
            if tostring(id) == recordA.id then return recordA end
            if tostring(id) == recordB.id then return recordB end
            return nil
        end
        function Registry.ForEach(callback)
            callback(recordA)
            callback(recordB)
        end

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                IsManagedNPCBody = function() return true end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_CORPSE = "corpse",
                BODY_TAG_VERSION = 1,
                BODY_AUDIT_INTERVAL_MS = 250,
                CORPSE_AUDIT_INTERVAL_MS = 1000,
            },
            Registry = Registry,
            WorldCensus = {
                GetLifecycleCandidates = function() return census end,
            },
            BodyLifecycle = {
                Internal = {},
            },
        }

        local Lifecycle = PNC.BodyLifecycle
        local Internal = Lifecycle.Internal
        Internal.registry = function() return Registry end
        Internal.IsProtectedBody = function() return false end
        Internal.isBodyAttached = function(value)
            return value and value.current ~= nil
        end
        Internal.matchesRecordBody = function(record, value)
            local data = value and value:getModData() or nil
            return data
                and tostring(data.PNC_UUID or "") == tostring(record.id)
                and tostring(data.PNC_BodyLease or "")
                    == tostring(record.runtime and record.runtime.bodyLease or "")
        end
        Internal.ensureRuntime = function(record)
            record.runtime = record.runtime or {}
            return record.runtime
        end
        Internal.mark = function(record, phase, state, reason)
            record.runtime = record.runtime or {}
            record.runtime.lastAuditMark = reason
        end
        Internal.pumpPendingCorpses = function() end
        Internal.auditCorpseBatch = function() end
        Internal.normalizeOnlineID = function(value)
            return value and value.getOnlineID and value:getOnlineID() or nil
        end
        Internal.removeZombie = function() return true end
        Internal.noteCleanup = function() end

        Lifecycle.RefreshLiveBodyIdentity = function() return true end
        Lifecycle.RemoveLiveBody = function(record)
            removals = removals + 1
            record.presenceState = "abstract"
            return true
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Audit.lua"
        )

        -- Simulate two players in different streamed MP areas. The shared census
        -- currently observes player A's companion only, while player B's authoritative
        -- registry handle remains attached and lease-valid.
        local stats = Lifecycle.AuditLoadedBodies(now, true)
        T.equal(removals, 0,
            "off-census attached MP companion was incorrectly released")
        T.equal(recordB.presenceState, "live",
            "off-census attached MP companion became abstract")
        T.equal(recordB.runtime.bodyLostSince, nil,
            "off-census attached body did not clear stale loss timing")
        T.equal(recordB.runtime.lastAuditMark, "body_audit_off_census",
            "off-census attached body was not explicitly retained")
        T.equal(stats.offCensusRetained, 1,
            "MP audit did not report the retained off-census body")

        -- When that same authoritative handle is genuinely detached, absence from the
        -- census becomes actionable and the normal verified loss lane may release it.
        bodyB.current = nil
        now = now + 500
        stats = Lifecycle.AuditLoadedBodies(now, true)
        T.equal(removals, 1,
            "genuinely detached MP companion was not released")
        T.equal(recordB.presenceState, "abstract",
            "detached MP companion remained falsely live")
    end)

    T.test("mp_body_binding_bounds", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local B = require "PNC/PresenceSync/PNC_MultiplayerBodyBinding_Client"
        local c = B.NewClient()
        local held = {}
        for n=1,10000 do
            held[n] = {}
            c.Observe(held[n], n, 0)
            c.Receive({protocol=1,session="s",revision=n,npcId="npc"..n,
                operation="bind",incarnation="lease"..n,onlineId=n}, 0)
        end
        local entries, observed = c.Counts()
        T.equal(entries, 512, "binding capacity under sustained unique input")
        T.equal(observed, 512, "observation capacity under sustained zombie input")
        c.Sweep(10001)
        entries, observed = c.Counts()
        T.equal(entries, 0, "TTL drains bounded entries")
        T.equal(observed, 0, "TTL drains bounded observations")
        local sources = {
            T.read("ProjectHoomans", "shared", "PNC/Core/Networking/PNC_MultiplayerBodyBinding.lua"),
            T.read("ProjectHoomans", "client", "PNC/PresenceSync/PNC_MultiplayerBodyBinding_Client.lua"),
            T.read("ProjectHoomans", "client", "PNC/PresenceSync/PNC_MultiplayerBodyBinding_Runtime.lua"),
        }
        for _, source in ipairs(sources) do
            for _, forbidden in ipairs({"getZombieList", "Registry.ForEach", "ModData.getOrCreate", "ModData.add"}) do
                T.falsy(source:find(forbidden, 1, true), "binding seam must not scan world or create persistence: "..forbidden)
            end
            T.falsy(source:find('require "ProjectALife', 1, true), "reference mod cannot become a dependency")
        end
        PNC.Const = { PRESENCE_LIVE="live", NETWORK_PAYLOAD_BUDGET_BYTES=2048 }
        PNC.Core = { GenerateID=function() return "session_1793296844_123456" end }
        isServer = function() return true end
        local md = {PNC_NPC=true,PNC_UUID="npc_budget",PNC_BodyKind="live",PNC_BodyLease="body_1793296844_123456_123"}
        PNC.Registry = {GetLiveZombie=function() return {
            getModData=function() return md end, getOnlineID=function() return 50 end,
        } end}
        local message = B.Build({id="npc_budget",alive=true,presenceState="live",runtime={bodyLease=md.PNC_BodyLease}})
        local Budget = T.load("ProjectHoomans", "shared",
            "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Budget.lua")
        T.truthy(Budget.Estimate({bodyBinding=message}, 2048) <= 2048,
            "actual binding descriptor remains small under existing payload estimator")
    end)
end)

return T.finish("networking_sp_mp.networking_sp_mp_alpha")
