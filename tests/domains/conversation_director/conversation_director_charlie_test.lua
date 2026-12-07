-- Consolidated ProjectHoomans domain test suite: conversation_director/conversation_director_charlie (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("conversation_director.conversation_director_charlie", function()
    T.test("night_camp_ritual_and_beats", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 100000
        local currentWorldHours = 29.0
        local currentTimeOfDay = 14.0

        getGameTime = function()
            return {
                getWorldAgeHours = function() return currentWorldHours end,
                getTimeOfDay = function() return currentTimeOfDay end,
            }
        end

        local squares = {}
        local function makeSquare(x, y, z)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                isSolid = function() return false end,
                isSolidTrans = function() return false end,
                haveFire = function() return false end,
                isFree = function() return true end,
                isOutside = function() return true end,
                getBuilding = function() return nil end,
                getCampfire = function() return nil end,
            }
        end
        for x = 90, 110 do
            for y = 90, 110 do
                squares[x .. ":" .. y .. ":0"] = makeSquare(x, y, 0)
            end
        end
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[math.floor(x) .. ":" .. math.floor(y) .. ":" .. math.floor(z)]
                end,
            }
        end

        local campfiresAdded = 0
        local campfiresLit = 0
        SCampfireSystem = {
            instance = {
                getLuaObjectOnSquare = function() return nil end,
                addCampfire = function(_, sq)
                    campfiresAdded = campfiresAdded + 1
                    local modData = {}
                    return {
                        getIsoObject = function()
                            return { getModData = function() return modData end }
                        end,
                        addFuel = function() end,
                        lightFire = function() campfiresLit = campfiresLit + 1 end,
                        saveData = function() end,
                    }
                end,
                removeCampfire = function() end,
            },
        }

        local recordsById = {}
        local nearbyPlayer = nil
        local emittedBeats = {}
        local stoppedScenes = {}

        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Core = {
                Now = function() return nowMs end,
                ForEachPlayer = function(fn)
                    if nearbyPlayer then fn(nearbyPlayer) end
                end,
            },
            Registry = {
                Get = function(id) return recordsById[tostring(id)] end,
            },
            AnimationScenes = {
                Stop = function(rec, z, reason)
                    stoppedScenes[#stoppedScenes + 1] = { id = rec.id, reason = reason }
                    if rec.runtime then rec.runtime.animationScene = nil end
                end,
            },
            ConvoEngine = {
                DialogueBeats = {
                    RegisterHook = function() end,
                    Emit = function(eventName, payload, at)
                        emittedBeats[#emittedBeats + 1] = { event = eventName, payload = payload, at = at }
                        return true, eventName
                    end,
                },
            },
        }

        T.load("ProjectHoomans", "server", "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_RoamAmbient_Policy.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_RoamAmbient_Schedule.lua")
        T.load("ProjectHoomans", "server", "PNC/World/PNC_NightCampService.lua")

        local RoamAmbient = PNC.AutonomyExecutors.RoamAmbient
        local NightCamp = PNC.NightCampService

        local function makeNPC(id, x, y)
            local rec = {
                id = id,
                name = id,
                alive = true,
                presenceState = "live",
                factionID = "campers",
                identitySeed = 42,
                x = x, y = y, z = 0,
                runtime = {},
            }
            recordsById[id] = rec
            local z = {
                getX = function() return rec.x end,
                getY = function() return rec.y end,
                getZ = function() return rec.z end,
            }
            return rec, z
        end

        -- 1. Daytime gate: 2:00 PM with worldAgeHours=29 must NOT trigger night sleep or campfire.
        do
            currentWorldHours = 29.0
            currentTimeOfDay = 14.0
            local rec, z = makeNPC("npc_day", 100.5, 100.5)
            local plan = RoamAmbient.GetActionPlan(rec, currentWorldHours)
            T.truthy(plan == nil or plan.action ~= "sleep",
                "daytime 14:00 should not schedule night camp sleep even when worldAgeHours=29")
            local cand = NightCamp.ResolveNightCandidate(rec, z, { wakeAt = 37 }, nowMs)
            T.equal(cand, nil, "NightCampService should refuse to build outdoor campfire during daytime")
            T.equal(campfiresAdded, 0, "no campfire should be spawned during daytime")
        end

        -- 2. Evening night camp (8:00 PM): live build ritual (LootLow) -> dialogue beats -> fire built -> circle seating.
        do
            NightCamp.Reset()
            recordsById = {}
            emittedBeats = {}
            campfiresAdded = 0
            campfiresLit = 0
            currentWorldHours = 35.0
            currentTimeOfDay = 20.0

            local r1, z1 = makeNPC("npc_a", 100.5, 100.5)
            local r2, z2 = makeNPC("npc_b", 101.5, 100.5)
            local r3, z3 = makeNPC("npc_c", 99.5, 100.5)

            local plan1 = RoamAmbient.GetActionPlan(r1, currentWorldHours)
            T.truthy(plan1 ~= nil and plan1.action == "sleep", "20:00 should trigger night camp plan")

            local c1 = NightCamp.ResolveNightCandidate(r1, z1, plan1, nowMs)
            local c2 = NightCamp.ResolveNightCandidate(r2, z2, plan1, nowMs)
            local c3 = NightCamp.ResolveNightCandidate(r3, z3, plan1, nowMs)

            T.truthy(c1 ~= nil, "builder candidate missing")
            T.equal(c1.role, "builder", "first camper should be designated campfire builder")
            T.equal(c1.target.sceneId, "ambient.roam.camp.build", "builder should use LootLow build scene")
            T.equal(campfiresAdded, 0, "campfire should NOT be spawned before build ritual completes")

            -- Other members gather in radius-2 circle around the planned campfire (never on it).
            local gCamp = NightCamp.GroupCamps["grp:campers"]
            T.equal(c2.role, "fireside", "second camper should sit in evening fireside circle")
            T.equal(c2.target.sceneId, "ambient.roam.camp.fireside", "evening camper should use fireside scene")
            T.equal(c3.role, "fireside", "third camper should sit in evening fireside circle")
            local dist2 = math.sqrt((c2.target.x - (gCamp.fireX + 0.5)) ^ 2 + (c2.target.y - (gCamp.fireY + 0.5)) ^ 2)
            local dist3 = math.sqrt((c3.target.x - (gCamp.fireX + 0.5)) ^ 2 + (c3.target.y - (gCamp.fireY + 0.5)) ^ 2)
            T.truthy(dist2 >= 1.9 and dist3 >= 1.9, "campers must sit in circle away from campfire center")
            T.truthy(c2.target.x ~= c3.target.x or c2.target.y ~= c3.target.y, "campers should take distinct circle slots")

            -- Builder starts building: emits build_start dialogue beat (propose -> wood -> lighter).
            local state1 = { action = "sleep", campRole = "builder", sceneId = "ambient.roam.camp.build", tempCampfireKey = gCamp.fireKey }
            local state2 = { action = "sleep", campRole = "fireside", sceneId = "ambient.roam.camp.fireside", tempCampfireKey = gCamp.fireKey }
            local state3 = { action = "sleep", campRole = "fireside", sceneId = "ambient.roam.camp.fireside", tempCampfireKey = gCamp.fireKey }

            NightCamp.TickCampMember(r1, z1, state1, nowMs, currentTimeOfDay)
            T.equal(#emittedBeats, 1, "build_start beat did not fire")
            T.equal(emittedBeats[1].event, "night_camp.build_start", "expected night_camp.build_start beat")
            T.equal(#emittedBeats[1].payload.helpers, 2, "build_start should include both group helpers")
            T.equal(campfiresAdded, 0, "campfire should wait for build duration to finish")

            -- Complete build duration -> campfire spawns & lights, builder transitions to fireside circle.
            nowMs = nowMs + NightCamp.CAMPFIRE_BUILD_DURATION_MS + 100
            local transitioned = NightCamp.TickCampMember(r1, z1, state1, nowMs, currentTimeOfDay)
            T.truthy(transitioned, "builder did not transition after finishing campfire build")
            T.equal(campfiresAdded, 1, "campfire was not created after build ritual")
            T.equal(campfiresLit, 1, "campfire was not lit after build ritual")
            T.equal(state1.campRole, "fireside", "builder did not join fireside circle")
            T.equal(state1.sceneId, "ambient.roam.camp.fireside", "builder scene did not switch to fireside")

            -- 3. Evening stories & player interaction beats.
            nowMs = nowMs + NightCamp.STORY_INTERVAL_MS + 1000
            NightCamp.TickCampMember(r1, z1, state1, nowMs, currentTimeOfDay)
            T.equal(emittedBeats[#emittedBeats].event, "night_camp.story", "evening fireside story beat did not fire")

            nearbyPlayer = {
                getX = function() return gCamp.fireX + 3 end,
                getY = function() return gCamp.fireY + 1 end,
                getZ = function() return 0 end,
                getUsername = function() return "Patz" end,
            }
            nowMs = nowMs + NightCamp.PLAYER_INTERACT_INTERVAL_MS + 1000
            NightCamp.TickCampMember(r2, z2, state2, nowMs, currentTimeOfDay)
            T.equal(emittedBeats[#emittedBeats].event, "night_camp.player_invite", "fireside player invite beat did not fire")

            -- 4. 11:00 PM curfew: 1 lookout (sentry), others sleep, watch_handoff & lookout_player beats fire.
            currentTimeOfDay = 23.2
            nowMs = nowMs + 2000
            T.truthy(NightCamp.TickCampMember(r1, z1, state1, nowMs, currentTimeOfDay), "r1 did not transition at 11 PM")
            T.truthy(NightCamp.TickCampMember(r2, z2, state2, nowMs, currentTimeOfDay), "r2 did not transition at 11 PM")
            T.truthy(NightCamp.TickCampMember(r3, z3, state3, nowMs, currentTimeOfDay), "r3 did not transition at 11 PM")

            local sentryCount, sleepCount = 0, 0
            for _, st in ipairs({ state1, state2, state3 }) do
                if st.campRole == "sentry" and st.sceneId == "ambient.roam.camp.sentry" then
                    sentryCount = sentryCount + 1
                elseif st.campRole == "sleeper" and st.sceneId == "ambient.roam.sleep.floor" then
                    sleepCount = sleepCount + 1
                end
            end
            T.equal(sentryCount, 1, "exactly 1 group member should stay awake on lookout at 11 PM")
            T.equal(sleepCount, 2, "remaining group members should sleep at 11 PM")

            local sawHandoff = false
            for i = 1, #emittedBeats do
                if emittedBeats[i].event == "night_camp.watch_handoff" then sawHandoff = true end
            end
            T.truthy(sawHandoff, "11 PM watch_handoff beat did not fire")

            -- Lookout interacts with nearby player during night watch.
            nowMs = nowMs + NightCamp.PLAYER_INTERACT_INTERVAL_MS + 1000
            local sentryRec = (state1.campRole == "sentry" and r1) or (state2.campRole == "sentry" and r2) or r3
            local sentryZ = (state1.campRole == "sentry" and z1) or (state2.campRole == "sentry" and z2) or z3
            local sentryState = (state1.campRole == "sentry" and state1) or (state2.campRole == "sentry" and state2) or state3
            NightCamp.TickCampMember(sentryRec, sentryZ, sentryState, nowMs, currentTimeOfDay)
            T.equal(emittedBeats[#emittedBeats].event, "night_camp.lookout_player", "lookout player beat did not fire")
        end
    end)

    T.test("npc_authoring_voice_preview", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = {}
        local stopped, parameters, played, ticks = {}, {}, {}, 0
        local actions, resumes, positions, music = {}, 0, 0, "MainMenu"
        local playing = true
        MainScreen = { instance = { inGame = false } }
        local emitter = {
            isPlaying = function() return playing end,
            stopSound = function(_, handle) stopped[#stopped + 1] = handle end,
            setParameterValueByName = function(_, handle, name, value) parameters[name] = { handle, value } end,
            tick = function() ticks = ticks + 1 end,
            setPos = function(_, x, y, z)
                T.equal(x, 0, "menu emitter origin x"); T.equal(y, 0, "menu emitter origin y"); T.equal(z, 0, "menu emitter origin z")
                positions = positions + 1; actions[#actions + 1] = "position"
            end,
        }
        getSoundManager = function() return {
            getUIEmitter = function() return emitter end,
            setMusicState = function(_, value) music = value; actions[#actions + 1] = "music:" .. value end,
            resumeSoundAndMusic = function() resumes = resumes + 1; actions[#actions + 1] = "resume" end,
            playUISound = function(_, name) if name ~= "VoiceMaleShoutHey" then return 0 end; T.equal(music, "InGame", "native menu routing is active before starting the voice"); actions[#actions + 1] = "play"; played[#played + 1] = name; return 100 + #played end,
        } end
        GameSounds = { isKnownSound = function(name) return name == "VoiceMaleShoutHey" end }
        local Preview = require "PNC/UI/NPCAuthoring/PNC_NPCAuthoringVoicePreview"
        local p = Preview.New()
        T.truthy(p:Play({ prefix = "VoiceMale", voiceType = 2, pitch = 100 }, "ShoutHey"), "no player is required")
        T.equal(parameters.CharacterVoicePitch[2], 100, "native pitch parameter receives endpoint")
        T.equal(parameters.CharacterVoiceType[2], 2, "native type parameter is applied")
        T.equal(ticks, 1, "emitter ticks after parameters are installed")
        T.equal(actions[1], "music:InGame", "menu playback follows native FMOD state routing")
        T.equal(actions[2], "resume", "character creation resumes the menu audio bus before playback")
        T.equal(actions[3], "play", "native playback follows audio resume")
        T.equal(actions[4], "position", "the actorless emitter is reset to the menu origin")
        T.truthy(p:Play({ prefix = "VoiceMale", voiceType = 1, pitch = -100 }, "ShoutHey"), "replay works")
        T.equal(stopped[1], 101, "replay stops only its previous handle")
        playing = false; p:Update()
        T.equal(music, "MainMenu", "completion restores menu music state")
        T.equal(stopped[2], 102, "Stop stops only the owned handle")
        p:Stop()
        T.equal(#stopped, 2, "Stop is idempotent")
        T.falsy(p:Play({ prefix = "MissingVoice" }, "NoEvent"), "native playback failure is reported")
        T.equal(#played, 2, "failed event did not create an owned handle")
        MainScreen.instance.inGame = true
        music = "InGame"; playing = true
        local beforeDebug = #actions
        T.truthy(p:Play({ prefix = "VoiceMale" }, "ShoutHey"), "in-game debug preview works")
        T.equal(resumes, 3, "debug playback does not resume unrelated paused gameplay audio")
        T.equal(positions, 2, "debug playback retains the live player emitter position")
        p:Stop()
        for index = beforeDebug + 1, #actions do T.falsy(string.find(actions[index], "music:", 1, true), "debug playback does not change world music state") end
        getSoundManager = function() return {} end
        T.falsy(p:Play({ prefix = "VoiceMale" }, "ShoutHey"), "dummy/unavailable audio is a normal rejection")
        local waves = 0
        getTimeInMillis = function() return 1234 end
        ISPNCUniqueNPCAppearanceWindow = { Internal = { tr = function(_, value) return value end, comboData = function() return "ShoutHey" end } }
        local appearance = setmetatable({
            draft = {}, commitPendingVoice = function() end, voiceProfile = function() return {} end,
            parentEditor = { setStatus = function() end, wavePortrait = function(_, now)
                T.equal(now, 1234); waves = waves + 1
            end },
        }, { __index = ISPNCUniqueNPCAppearanceWindow })
        T.load("ProjectHoomans", "client", "PNC/UI/UniqueNPCEditor/PNC_UniqueNPCAppearanceWindow_Voice.lua")
        appearance.voicePreview = { Play = function() return true end }
        appearance:onPlayVoice()
        T.equal(waves, 1, "play voice starts a wave immediately")
        appearance.voicePreview.Play = function() return false, "voice_play_failed" end
        appearance:onPlayVoice()
        T.equal(waves, 1, "failed playback does not start a wave")
    end)

    T.test("npc_voice", function()
        -- uses shared kernel T
        local calls = {
            played = {},
            stopped = {},
            world = {},
            parameters = {},
        }

        PNC = {
            Core = {},
            NPCVoice = {},
        }

        local emitter = {
            setParameterValueByName = function(_, handle, name, value)
                calls.parameters[#calls.parameters + 1] = {
                    handle = handle,
                    name = name,
                    value = value,
                }
            end,
            stopSoundLocal = function(_, handle)
                calls.stopped[#calls.stopped + 1] = handle
            end,
        }

        local positionalEmitter = {
            playSound = function(_, alias)
                calls.positionedAlias = alias
                return 77
            end,
            setParameterValueByName = emitter.setParameterValueByName,
        }

        local positionedWorldSound
        getWorld = function()
            return {
                getFreeEmitter = function(_, x, y, z)
                    calls.positionedX = x
                    calls.positionedY = y
                    calls.positionedZ = z
                    return positionalEmitter
                end,
            }
        end
        WorldSoundManager = {
            instance = {
                addSound = function(_, source, x, y, z, radius, volume, stressHumans)
                    positionedWorldSound = {
                        source = source,
                        x = x,
                        y = y,
                        z = z,
                        radius = radius,
                        volume = volume,
                        stressHumans = stressHumans,
                    }
                end,
            },
        }

        local body = {
            isFemale = function() return true end,
            playSoundLocal = function(_, alias)
                calls.played[#calls.played + 1] = alias
                return #calls.played
            end,
            getEmitter = function() return emitter end,
            addWorldSoundUnlessInvisible = function(_, radius, volume, stressHumans)
                calls.world[#calls.world + 1] = {
                    radius = radius,
                    volume = volume,
                    stressHumans = stressHumans,
                }
            end,
        }

        local voice = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Audio/PNC_NPCVoice.lua"
        )

        local snapshot = {
            id = "voice-profile",
            identitySeed = 321,
            isFemale = true,
        }
        local profile = voice.GetProfile(snapshot, body)
        local alias = voice.GetAlias(body, "PainFromBite", snapshot)
        local deathProfile = voice.GetProfile({
            id = "voice-profile",
            alive = false,
            deathMarker = true,
        }, body)

        T.truthy(profile.prefix == "VoiceFemale", "female prefix was not preserved")
        T.truthy(profile.voiceType >= 0 and profile.voiceType <= 3,
            "voice type was outside the engine range")
        T.truthy(profile.pitch >= voice.FEMALE_PITCH_MIN
            and profile.pitch <= voice.FEMALE_PITCH_MAX,
            "female pitch was outside the configured range")
        T.equal(deathProfile.seed, profile.seed,
            "death marker discarded the identity-seeded voice profile")
        T.equal(alias, "VoiceFemalePainFromBite", "gendered alias was not resolved")

        T.truthy(voice.PlayLocal(body, "PainFromBite", { snapshot = snapshot }) ~= 0,
            "local voice did not start")
        T.equal(calls.played[1], "VoiceFemalePainFromBite",
            "local voice used the wrong alias")
        T.equal(#calls.world, 0, "local voice created a world-sound event")
        T.equal(#calls.parameters, 2, "voice parameters were not applied")

        T.truthy(voice.PlayWorld(body, "PainFromFallHigh", {
            snapshot = snapshot,
            radius = 12,
            volume = 14,
            stressHumans = false,
        }) ~= 0, "world voice did not start")
        T.equal(calls.played[2], "VoiceFemalePainFromFallHigh",
            "world voice used the wrong alias")
        T.equal(#calls.world, 1, "world voice did not create one world-sound event")
        T.equal(calls.world[1].radius, 12, "world radius was not forwarded")
        T.equal(calls.world[1].volume, 14, "world volume was not forwarded")
        T.falsy(calls.world[1].stressHumans,
            "world voice unexpectedly stressed humans")
        T.equal(#calls.stopped, 1, "new voice did not stop the previous lane")

        T.truthy(voice.PlayWorldAt({
            id = "voice-profile",
            identitySeed = 321,
            isFemale = true,
            x = 10,
            y = 20,
            z = 0,
        }, "DeathAlone", {
            radius = 18,
            volume = 20,
            stressHumans = false,
        }) ~= 0, "position-only world voice did not start")
        T.equal(calls.positionedAlias, "VoiceFemaleDeathAlone",
            "position-only world voice used the wrong alias")
        T.equal(calls.positionedX, 10.5, "position-only emitter X was wrong")
        T.equal(calls.positionedY, 20.5, "position-only emitter Y was wrong")
        T.equal(calls.positionedZ, 0, "position-only emitter Z was wrong")
        T.equal(positionedWorldSound.x, 10, "position-only world sound X was wrong")
        T.equal(positionedWorldSound.y, 20, "position-only world sound Y was wrong")
        T.equal(positionedWorldSound.z, 0, "position-only world sound Z was wrong")
        T.equal(positionedWorldSound.radius, 18,
            "position-only world sound radius was wrong")
        T.equal(positionedWorldSound.volume, 20,
            "position-only world sound volume was wrong")
        T.falsy(positionedWorldSound.stressHumans,
            "position-only world sound stressed humans")
    end)

    T.test("npc_voice_triggers", function()
        -- uses shared kernel T
        local calls = {
            localCount = 0,
            worldCount = 0,
            localSuffix = nil,
            worldSuffix = nil,
        }
        local animationChanceRoll = 20

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
            },
            Core = {
                Now = function() return 1000 end,
            },
            Identity = {
                Index = function() return animationChanceRoll end,
            },
            NPCVoice = {
                MODE_LOCAL = "local",
                MODE_WORLD = "world",
                PlayWorldAt = function(_, suffix)
                    calls.worldCount = calls.worldCount + 1
                    calls.worldSuffix = suffix
                    return 303
                end,
            },
        }

        T.load("ProjectHoomans", "client", "PNC/Audio/PNC_NPCVoiceCatalog.lua")

        PNC.NPCVoice.PlayLocal = function(_, suffix)
            calls.localCount = calls.localCount + 1
            calls.localSuffix = suffix
            return 101
        end

        PNC.NPCVoice.PlayWorld = function(_, suffix)
            calls.worldCount = calls.worldCount + 1
            calls.worldSuffix = suffix
            return 202
        end

        local triggers = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Audio/PNC_NPCVoiceTriggers.lua"
        )

        local body = {}
        local snapshot = {
            id = "voice-npc",
            interestDetailed = true,
            presenceState = "live",
            alive = true,
            healthState = "normal",
            recentDamageUntil = 0,
            staminaState = "fresh",
            visualState = { moving = false },
        }

        T.falsy(
            triggers.Observe(snapshot, body, false, 1000),
            "initial snapshot emitted a voice event"
        )
        T.equal(calls.localCount, 0, "initial snapshot played local voice")
        T.equal(calls.worldCount, 0, "initial snapshot played world voice")

        snapshot = {
            id = "voice-npc",
            interestDetailed = true,
            presenceState = "live",
            alive = true,
            healthState = "normal",
            recentDamageUntil = 1900,
            bodyHealth = {
                wounds = {
                    Hand_L = {
                        type = "bite",
                        createdAt = 1100,
                        damage = 8,
                    },
                },
            },
            staminaState = "fresh",
            visualState = { moving = false },
        }

        triggers.Observe(snapshot, body, false, 1100)
        T.equal(calls.localCount, 1, "new damage did not play local voice")
        T.equal(calls.localSuffix, "PainFromBite", "damage type was not resolved")
        T.equal(calls.worldCount, 0, "hurt voice unexpectedly emitted world sound")

        triggers.Observe(snapshot, body, false, 1200)
        T.equal(calls.localCount, 1, "same damage snapshot replayed voice")

        snapshot.recentDamageUntil = 0
        snapshot.staminaState = "exhausted"
        snapshot.visualState = { moving = true, isRunning = true }
        triggers.Observe(snapshot, body, false, 2000)
        T.equal(calls.localCount, 2, "exhaustion did not play local effort voice")
        T.equal(calls.localSuffix, "Exercise", "wrong exhaustion voice suffix")

        triggers.Observe(snapshot, body, false, 2100)
        T.equal(calls.localCount, 2, "exhaustion snapshot replayed effort voice")

        snapshot.healthState = "incapacitated"
        snapshot.visualState = { moving = false, anim = "Downed" }
        triggers.Observe(snapshot, body, false, 2500)
        T.equal(calls.worldCount, 1, "incapacitation did not emit world voice")
        T.equal(calls.worldSuffix, "DeathAlone", "wrong downed voice suffix")

        triggers.Observe(snapshot, body, false, 2600)
        T.equal(calls.worldCount, 1, "incapacitation snapshot replayed world voice")

        T.truthy(
            triggers.Emit(body, "social.come_on", snapshot, { now = 3000 }),
            "semantic social voice event did not emit"
        )
        T.equal(calls.localSuffix, "LureCmon", "come-on event resolved incorrectly")

        T.truthy(
            triggers.Emit(body, "action.bandage", snapshot, { now = 3500 }),
            "bandage voice event did not emit"
        )
        T.equal(calls.localSuffix, "ApplyBandage", "bandage event resolved incorrectly")
        animationChanceRoll = 81
        T.falsy(
            triggers.Emit(
                body,
                "action.bandage",
                snapshot,
                { now = 3501, occurrenceKey = "bandage-chance-check" }
            ),
            "bandage voice ignored its 80 percent chance"
        )
        animationChanceRoll = 20

        T.truthy(
            triggers.ObserveDeath({
                id = "voice-npc",
                identitySeed = 4,
                isFemale = true,
                alive = false,
                deathMarker = true,
            }, nil, 4000),
            "terminal death did not emit world voice"
        )
        T.equal(calls.worldCount, 2, "terminal death did not use world lane")
        T.equal(calls.worldSuffix, "DeathAlone", "wrong terminal death suffix")
        T.falsy(
            triggers.ObserveDeath({ id = "voice-npc", alive = false }, body, 4100),
            "terminal death replayed after it was consumed"
        )
        T.equal(calls.worldCount, 2, "terminal death replayed world voice")

        triggers.Reset()
        local initialDownedBody = {}
        T.falsy(
            triggers.Observe({
                id = "initial-downed",
                interestDetailed = true,
                presenceState = "live",
                alive = true,
                healthState = "incapacitated",
                staminaState = "fresh",
                visualState = { anim = "Downed" },
            }, initialDownedBody, false, 5000),
            "initial incapacitated snapshot returned an edge result"
        )
        T.equal(calls.worldCount, 3, "initial incapacitation did not emit world voice")
        T.equal(calls.worldSuffix, "DeathAlone", "initial incapacitation used wrong voice")

        triggers.Reset()
        local animationBody = {}
        local animationSnapshot = {
            id = "animation-npc",
            interestDetailed = true,
            presenceState = "live",
            alive = true,
            healthState = "normal",
            staminaState = "fresh",
            visualState = { anim = "Idle" },
        }
        triggers.Observe(animationSnapshot, animationBody, false, 7000)
        animationSnapshot.visualState = {
            anim = "Sneeze",
            sceneBump = "Sneeze",
            sceneId = "idle.ambient",
            sceneRevision = 2,
            scenePlaybackRevision = 4,
            sceneStepId = "sneeze",
            sceneStepStartedAt = 7000,
        }
        triggers.Observe(animationSnapshot, animationBody, false, 7100)
        T.equal(calls.localSuffix, "SneezeLight",
            "sneeze animation used wrong respiratory voice")
        local animationVoiceCount = calls.localCount
        triggers.Observe(animationSnapshot, animationBody, false, 7200)
        T.equal(calls.localCount, animationVoiceCount,
            "sneeze animation replayed voice on the same snapshot")

        animationSnapshot.visualState = { anim = "Idle" }
        triggers.Observe(animationSnapshot, animationBody, false, 13000)
        animationChanceRoll = 21
        animationSnapshot.visualState = {
            anim = "Sneeze",
            sceneBump = "Sneeze",
            sceneId = "idle.ambient",
            sceneRevision = 2,
            scenePlaybackRevision = 5,
            sceneStepId = "sneeze",
            sceneStepStartedAt = 13000,
        }
        triggers.Observe(animationSnapshot, animationBody, false, 13100)
        T.equal(calls.localCount, animationVoiceCount,
            "sneeze animation ignored the 20 percent chance")

        triggers.Reset()
        local treatmentBody = {}
        local treatmentSnapshot = {
            id = "treatment-npc",
            interestDetailed = true,
            presenceState = "live",
            alive = true,
            healthState = "normal",
            staminaState = "fresh",
            visualState = { moving = false },
            treatmentState = { phase = "idle" },
        }
        triggers.Observe(treatmentSnapshot, treatmentBody, false, 6000)
        treatmentSnapshot.treatmentState = {
            phase = "bandaging",
            partId = "Hand_L",
            startedAt = 6000,
        }
        animationChanceRoll = 20
        triggers.Observe(treatmentSnapshot, treatmentBody, false, 6100)
        T.equal(calls.localSuffix, "ApplyBandage", "treatment edge used wrong voice")
        local treatmentVoiceCount = calls.localCount
        triggers.Observe(treatmentSnapshot, treatmentBody, false, 6200)
        T.equal(calls.localCount, treatmentVoiceCount,
            "treatment snapshot replayed bandage voice")

        triggers.Reset()
        local sleepBody = {}
        local sleepSnapshot = {
            id = "sleep-npc",
            interestDetailed = true,
            presenceState = "live",
            alive = true,
            healthState = "normal",
            staminaState = "fresh",
            visualState = { anim = "Idle" },
        }
        animationChanceRoll = 81
        triggers.Observe(sleepSnapshot, sleepBody, false, 14000)
        sleepSnapshot.visualState = {
            anim = "Bob_Asleep",
            sceneBump = "SleepBed",
            sceneId = "facility.sleep.bed",
            sceneRevision = 1,
            scenePlaybackRevision = 1,
            sceneStepId = "sleep",
            sceneStepStartedAt = 14000,
        }
        triggers.Observe(sleepSnapshot, sleepBody, false, 14100)
        T.equal(calls.localSuffix, "Sleep", "sleep animation used wrong voice")
        local sleepVoiceCount = calls.localCount
        triggers.Observe(sleepSnapshot, sleepBody, false, 14200)
        T.equal(calls.localCount, sleepVoiceCount,
            "sleep animation replayed voice on the same occurrence")

        local animationRules = PNC.NPCVoice.Catalog.AnimationTriggers
        animationRules[#animationRules + 1] = {
            id = "animation.future_gesture",
            eventID = "social.tsk",
            match = {
                fields = { "anim" },
                values = { "FutureGesture" },
                mode = "equals",
            },
            chancePercent = 100,
            cooldown = 0,
        }
        local futureBody = {}
        local futureSnapshot = {
            id = "future-animation-npc",
            interestDetailed = true,
            presenceState = "live",
            alive = true,
            healthState = "normal",
            staminaState = "fresh",
            visualState = { anim = "Idle" },
        }
        triggers.Observe(futureSnapshot, futureBody, false, 15000)
        futureSnapshot.visualState = { anim = "FutureGesture" }
        triggers.Observe(futureSnapshot, futureBody, false, 15100)
        T.equal(calls.localSuffix, "LureTsk",
            "generic animation rule did not use its configured event")

        T.truthy(
            PNC.NPCVoice.Catalog.Get("social.come_on").suffix == "LureCmon",
            "voice catalog lost future conversation event"
        )
    end)

    T.test("player_assault_and_looter_dialogue", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 10000
        local worldDays = 2.4
        local deliveredBarks = {}
        local recordedSocialEvents = {}

        isClient = function() return false end
        isServer = function() return true end
        getTimeInMillis = function() return nowMs end
        getTimestampMs = function() return nowMs end
        getCurrentSaveName = function() return "assault-smoke" end
        getText = function(k) return k end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return worldDays end,
                getWorldAgeHours = function() return worldDays * 24 end,
                getTimeOfDay = function() return 13 end,
            }
        end
        getClimateManager = function()
            return {
                isRaining = function() return false end,
                getRainIntensity = function() return 0 end,
                getFogIntensity = function() return 0 end,
                isSnowing = function() return false end,
                getTemperature = function() return 20 end,
            }
        end
        instanceof = function(obj, className)
            return type(obj) == "table" and obj._class == className
        end

        Events = {
            OnWeaponHitCharacter = { Add = function() end },
            OnTick = { Add = function() end },
            OnResetLua = { Add = function() end },
        }

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }

        PNC = PNC or {}
        PNC.CombatResolution = PNC.CombatResolution or {}
        PNC.Config = { EnableDamage = true, EnablePlayerDamage = true }
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        T.load(SHARED .. "Base/PNC_Core.lua")
        T.load(SHARED .. "Base/PNC_Constants.lua")
        T.load(SHARED .. "Base/PNC_Types.lua")
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Relationships/PNC_RelationshipTypes.lua")
        T.load(SHARED .. "Relationships/PNC_SocialEventDefinitions.lua")

        -- Minimal player/registry/network bridges compatible with PlayerDamage & Semantics
        local function makePlayer(opts)
            opts = opts or {}
            return {
                _class = "IsoPlayer",
                _onlineID = opts.onlineID or 11,
                _username = opts.username or "SurvivorPat",
                _forename = opts.forename or "Pat",
                _backpack = opts.backpack,
                _weapon = opts.weapon,
                _hasMoney = opts.hasMoney == true,
                _shove = opts.shove == true,
                getOnlineID = function(self) return self._onlineID end,
                getUsername = function(self) return self._username end,
                getDisplayName = function(self) return self._forename end,
                getDescriptor = function(self)
                    local name = self._forename
                    return { getForename = function() return name end }
                end,
                isLocalPlayer = function() return true end,
                isDoShove = function(self) return self._shove end,
                getX = function() return 10 end,
                getY = function() return 10 end,
                getZ = function() return 0 end,
                getClothingItem_Back = function(self) return self._backpack end,
                getWornItem = function(self, slot)
                    return slot == "Back" and self._backpack or nil
                end,
                getPrimaryHandItem = function(self) return self._weapon end,
                getInventory = function(self)
                    local hasMoney = self._hasMoney
                    return {
                        containsTypeRecurse = function(_, ft)
                            return ft == "Base.Money" and hasMoney
                        end,
                        getFirstType = function(_, ft)
                            return (ft == "Base.Money" and hasMoney) and {} or nil
                        end,
                        getItemCount = function(_, ft)
                            return (ft == "Base.Money" and hasMoney) and 5 or 0
                        end,
                    }
                end,
            }
        end

        local activePlayer = makePlayer({ shove = true })
        local npcStore = {}

        PNC.Core.Now = function() return nowMs end
        PNC.Core.IsAuthority = function() return true end
        PNC.Core.IsClientOnly = function() return false end
        PNC.Core.Distance = function(x1, y1, x2, y2)
            local dx, dy = (tonumber(x2) or 0) - (tonumber(x1) or 0), (tonumber(y2) or 0) - (tonumber(y1) or 0)
            return math.sqrt(dx * dx + dy * dy)
        end
        PNC.Core.DistanceSq = function(x1, y1, x2, y2)
            local dx, dy = (tonumber(x2) or 0) - (tonumber(x1) or 0), (tonumber(y2) or 0) - (tonumber(y1) or 0)
            return dx * dx + dy * dy
        end
        PNC.Core.ResolvePlayerByOnlineID = function(id)
            return tonumber(id) == 11 and activePlayer or nil
        end
        PNC.Core.ResolvePlayerByUsername = function(name)
            return tostring(name) == "SurvivorPat" and activePlayer or nil
        end
        PNC.Core.ForEachPlayer = function(cb)
            if activePlayer then cb(activePlayer) end
        end
        PNC.Registry = {
            Data = npcStore,
            Get = function(id) return npcStore[tostring(id)] end,
            MarkDirty = function() return true end,
        }
        PNC.Network = {
            BroadcastRemoval = function() end,
            SendConversationRelationshipForNPC = function(_, npcID, eventType, payload)
                deliveredBarks[#deliveredBarks + 1] = {
                    npcID = tostring(npcID),
                    eventType = tostring(eventType),
                    payload = payload,
                    ambientFlavor = payload and payload.ambientFlavor or nil,
                }
                return true
            end,
        }
        PNC.SocialEventHooks = {
            ResolvePlayerKey = function(player)
                return "player:" .. tostring(player:getUsername())
            end,
        }
        PNC.SocialEvents = {
            Emit = function(spec)
                recordedSocialEvents[#recordedSocialEvents + 1] = spec
                return { accepted = true, id = spec.id }
            end,
        }
        PNC.Factions = {
            Peek = function(id)
                if id == "fac_raiders" then
                    return { id = id, archetype = "raider", name = "Highway Raiders" }
                end
                return nil
            end,
        }
        PNC.NPCWounds = {
            ApplyCombatDamage = function(record, _, hit)
                record.health.current = math.max(1, (tonumber(record.health.current) or 100) - (tonumber(hit.amount) or 10))
                return true, { outcome = "wounded", targetAlive = true }
            end,
        }
        PNC.LiveBodyControl = { RecoverGroundedBody = function() end }

        -- Load Core + ProjectHoomans ConvoEngine stack
        T.load("PsychopatzCore", "common", "PsychopatzCore/Spatial/PsychopatzSpatialRelation.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load("ProjectHoomans", "common_lua", "PNC/ConvoEngine/Registry.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/SpeechRealization.lua")
        require("PNC/ConvoEngine/ConvoDSL/ConvoDSL").EnsureActiveLanguage()
        require("PNC/ConvoEngine/ConvoDSL/ConvoDSL").EnsureActiveLanguage()
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Social/Reaction.lua")

        -- Load damage, relationships & semantic assault stack
        T.load(SHARED .. "Relationships/PNC_Relationships.lua")
        T.load(SHARED .. "Combat/CombatResolution/PNC_CombatResolution_NPC.lua")
        T.load(SHARED .. "Health/PlayerDamage/PNC_PlayerDamage_Runtime.lua")
        T.load(SHARED .. "Health/PlayerDamage/PNC_PlayerDamage_ReportContract.lua")
        T.load(SHARED .. "Health/PlayerDamage/PNC_PlayerDamage_Policy.lua")
        T.load(SHARED .. "Health/PlayerDamage/PNC_PlayerDamage_Application.lua")
        T.load(SERVER .. "ConvoEngine/PNC_SemanticCombatReactionService.lua")
        T.load(SERVER .. "ConvoEngine/PNC_SemanticCombatTargetCallouts.lua")
        local Assault = T.load(SERVER .. "ConvoEngine/PNC_SemanticPlayerAssaultReactions.lua")

        local function assertCleanLine(text, label)
            T.truthy(type(text) == "string" and text ~= "", label .. " non-empty")
            T.falsy(string.find(text, "{", 1, true), label .. " has no unexpanded brace placeholders: " .. tostring(text))
            T.falsy(string.find(text, "%%s"), label .. " has no raw %s format specifiers: " .. tostring(text))
        end

        -- 1. Friendly push/shove escalation + daily relationship penalty + next-day reset
        local colonist = {
            id = "npc_colonist_1",
            name = "Meredith",
            alive = true,
            tacticalClass = "colonist",
            recruited = true,
            ownerUsername = "SurvivorPat",
            x = 10, y = 10, z = 0,
            runtime = {},
            health = { state = "normal", current = 100, max = 100 },
        }
        npcStore[colonist.id] = colonist
        local colonistBody = {
            _hp = 1000,
            setHealth = function(self, v) self._hp = v end,
            getHealth = function(self) return self._hp end,
        }

        T.equal(PNC.PlayerDamage.Internal.Runtime.IsShove(activePlayer, nil, 0), true, "Runtime.IsShove detects isDoShove")

        local ok1, r1 = PNC.PlayerDamage.Apply(colonist, colonistBody, activePlayer, nil, 0, "player_weapon_event", { isShove = true })
        T.equal(ok1, false, "friendly colonist damage blocked")
        T.equal(r1, "colonist_protected", "friendly protection preserved")
        T.equal(#deliveredBarks, 1, "first friendly shove emits dialogue")
        T.equal(#recordedSocialEvents, 0, "first shove does not apply penalty")
        T.equal(deliveredBarks[1].ambientFlavor.realizationFamily, "semantic.combat.assault.friendly_fire", "uses friendly_push family")
        T.equal(deliveredBarks[1].ambientFlavor.realizationID, "semantic.combat.assault.friendly_fire.first", "push 1 selects first variant")
        T.equal(deliveredBarks[1].ambientFlavor.context.friendlyPushTier, "first", "push 1 tier is first")
        assertCleanLine(deliveredBarks[1].ambientFlavor.text, "push 1 line")

        nowMs = nowMs + 2000
        PNC.PlayerDamage.Apply(colonist, colonistBody, activePlayer, nil, 0, "player_weapon_event", { isShove = true })
        T.equal(#deliveredBarks, 2, "second friendly shove emits warning dialogue")
        T.equal(#recordedSocialEvents, 0, "second shove still warns without penalty")
        T.equal(deliveredBarks[2].ambientFlavor.realizationID, "semantic.combat.assault.friendly_fire.warn", "push 2 selects warn variant")
        T.equal(deliveredBarks[2].ambientFlavor.context.friendlyPushTier, "warn", "push 2 tier is warn")
        assertCleanLine(deliveredBarks[2].ambientFlavor.text, "push 2 line")

        -- Rapid push under 650 ms debounce does not count as push 3
        nowMs = nowMs + 200
        PNC.PlayerDamage.Apply(colonist, colonistBody, activePlayer, nil, 0, "player_weapon_event", { isShove = true })
        T.equal(#recordedSocialEvents, 0, "debounced shove does not increment push count or trigger penalty")

        -- Push 3 on same day triggers relationship penalty
        nowMs = nowMs + 2500
        PNC.PlayerDamage.Apply(colonist, colonistBody, activePlayer, nil, 0, "player_weapon_event", { isShove = true })
        T.equal(#deliveredBarks, 3, "third shove emits penalty dialogue")
        T.equal(#recordedSocialEvents, 1, "third shove same day records player_harassed_friendly_npc")
        T.equal(recordedSocialEvents[1].type, "player_harassed_friendly_npc", "emits player_harassed_friendly_npc")
        T.equal(deliveredBarks[3].ambientFlavor.realizationID, "semantic.combat.assault.friendly_fire.penalty", "push 3 selects penalty variant")
        T.equal(deliveredBarks[3].ambientFlavor.context.friendlyPushTier, "penalty", "push 3 tier is penalty")
        assertCleanLine(deliveredBarks[3].ambientFlavor.text, "push 3 line")

        -- Daily penalty cap at 4 events
        for step = 4, 8 do
            nowMs = nowMs + 2500
            PNC.PlayerDamage.Apply(colonist, colonistBody, activePlayer, nil, 0, "player_weapon_event", { isShove = true })
        end
        T.equal(#recordedSocialEvents, 4, "daily harassment relationship penalties cap at 4 per day")

        -- Next day resets daily push counter back to first warning without immediate penalty
        worldDays = 3.1
        nowMs = nowMs + 2500
        PNC.PlayerDamage.Apply(colonist, colonistBody, activePlayer, nil, 0, "player_weapon_event", { isShove = true })
        T.equal(#recordedSocialEvents, 4, "next-day first push resets count without immediate penalty")
        T.equal(deliveredBarks[#deliveredBarks].ambientFlavor.context.friendlyPushTier, "first", "next-day push resets tier to first")

        -- 2. Neutral NPC turned hostile gets provoked dialogue (not looter taunt)
        local neutral = {
            id = "npc_neutral_1",
            name = "Dante",
            alive = true,
            tacticalClass = "neutral",
            x = 12, y = 10, z = 0,
            runtime = {},
            social = { personality = { bravery = 0.25, aggression = 0.2 } },
            health = { state = "normal", current = 100, max = 100 },
        }
        npcStore[neutral.id] = neutral
        local neutralBody = { isDead = function() return false end }

        nowMs = nowMs + 10000
        local bCountBefore = #deliveredBarks
        local hitApplied = PNC.CombatResolution.ApplyNPCDamage(neutral, neutralBody, {
            attackerKind = "player",
            attackerOnlineID = 11,
            amount = 15,
            attackType = "melee",
            attackKind = "player_weapon_event",
            woundType = "cut",
        })
        T.truthy(hitApplied, "neutral assault damage applies")
        T.equal(neutral.tacticalClass, "hostile", "neutral transitions to hostile")
        T.equal(neutral.hostility.originTacticalClass, "neutral", "hostility preserves originTacticalClass=neutral")
        T.equal(neutral.hostility.provokedByPlayer, true, "hostility records provokedByPlayer=true")
        T.equal(Assault.ResolveHostileArchetype(neutral), "neutral_turned_hostile", "archetype identifies provoked neutral")
        T.equal(#deliveredBarks, bCountBefore + 1, "neutral-turned-hostile emits assault line")
        local neutralLine = deliveredBarks[#deliveredBarks].ambientFlavor
        T.equal(neutralLine.realizationFamily, "semantic.combat.assault.react", "uses combat.assault.react family")
        T.equal(neutralLine.context.assaultKind, "neutral_turned_hostile", "carries assaultKind=neutral_turned_hostile")
        T.truthy(string.find(tostring(neutralLine.realizationID), "betrayal", 1, true), "selects betrayal variant")
        assertCleanLine(neutralLine.text, "neutral turned hostile line")

        -- Further hit or target acquisition on provoked neutral STILL avoids looter taunt
        nowMs = nowMs + 10000
        local reBefore = #deliveredBarks
        local reOk = PNC.ConvoEngine.CombatTargetCallouts.OnTargetChanged({
            target = { kind = "player", onlineID = 11, x = 10, y = 10, z = 0 },
            at = nowMs,
        }, neutral)
        T.truthy(reOk, "provoked neutral re-acquire emits reaction")
        T.equal(#deliveredBarks, reBefore + 1, "provoked neutral re-acquire emits new bark")
        local reLine = deliveredBarks[#deliveredBarks].ambientFlavor
        T.equal(reLine.context.assaultKind, "neutral_turned_hostile", "provoked neutral never switches to looter taunt")
        assertCleanLine(reLine.text, "provoked neutral re-acquire line")

        -- 3. Born-hostile looter taunts targeting player's backpack, weapon, money, and general gear
        local looter = {
            id = "npc_looter_1",
            name = "Spike",
            alive = true,
            tacticalClass = "hostile",
            archetype = "looter",
            factionID = "fac_raiders",
            x = 14, y = 10, z = 0,
            runtime = {},
            social = { personality = { bravery = 0.7, aggression = 0.85 } },
            health = { state = "normal", current = 100, max = 100 },
        }
        npcStore[looter.id] = looter

        local function testLootCategory(playerOpts, expectedCategory, expectedSubstring)
            Assault.ResetRuntime()
            if PNC.ConvoEngine.CombatReactionService.ResetRuntime then
                PNC.ConvoEngine.CombatReactionService.ResetRuntime()
            end
            activePlayer = makePlayer(playerOpts)
            nowMs = nowMs + 30000
            local before = #deliveredBarks
            PNC.ConvoEngine.CombatTargetCallouts.OnTargetChanged({
                target = { kind = "player", onlineID = 11, player = activePlayer, x = 10, y = 10, z = 0 },
                at = nowMs,
            }, looter)
            T.equal(#deliveredBarks, before + 1, "looter taunt emitted for " .. expectedCategory)
            local flav = deliveredBarks[#deliveredBarks].ambientFlavor
            T.equal(flav.realizationFamily, "semantic.combat.assault.hostile_taunt", "uses hostile_taunt family")
            T.equal(flav.realizationID, "semantic.combat.assault.hostile_taunt." .. expectedCategory,
                "selects hostile_taunt variant for " .. expectedCategory)
            T.equal(flav.context.lootCategory, expectedCategory, "selects loot category " .. expectedCategory)
            assertCleanLine(flav.text, "looter " .. expectedCategory .. " line")
            if expectedSubstring then
                T.truthy(string.find(string.lower(flav.text), string.lower(expectedSubstring), 1, true),
                    "looter line mentions loot item '" .. expectedSubstring .. "': " .. tostring(flav.text))
            end
        end

        testLootCategory({
            backpack = { getDisplayName = function() return "Large Alice Pack" end },
        }, "backpack", "Large Alice Pack")

        testLootCategory({
            weapon = {
                getFullType = function() return "Base.BaseballBat" end,
                getDisplayName = function() return "Spiked Bat" end,
            },
        }, "weapon", "Spiked Bat")

        testLootCategory({
            hasMoney = true,
        }, "money", "cash")

        testLootCategory({}, "general", nil)
    end)

    T.test("player_speech", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = { Conversation = {} }
        PNC = {
            Registry = {},
            Core = { Now = function() return 1000 end },
            ConvoEngine = {
                CompanionSpeech = {
                    ResolvePlayerCommand = function()
                        return {
                            fallback = "Hello from the player.",
                            semanticOwned = true,
                            responsePlanID = "semantic.command.player",
                            realizationFamily = "companion_command_player",
                            realizationID = "semantic.command.player.generic",
                        }
                    end,
                    ResolvePlayerEmote = function()
                        return {
                            fallback = "Hello from the player.",
                            semanticOwned = true,
                            responsePlanID = "semantic.emote.player",
                            realizationFamily = "emote_player",
                            realizationID = "semantic.emote.player.wavehi",
                        }
                    end,
                },
            },
        }
        local packets = {}
        local bridgeActive = true
        local playerSpeechEnabled = false
        local sayCount = 0
        local reactionCount = 0
        local now = 1000

        PsychopatzCore.BridgeBootstrap = {
            IsEnabled = function() return bridgeActive end,
        }
        PsychopatzCore.Bridge = {
            lifecycle = "READY",
            RegisterPacketChannel = function() return true end,
            SetPacketSnapshot = function() return true end,
            PublishPacket = function(namespace, channel, packet)
                packets[#packets + 1] = {
                    namespace = namespace,
                    channel = channel,
                    packet = packet,
                }
                return true
            end,
            RegisterCommand = function() return true end,
        }
        PsychopatzCore.Audio = {
            IsPlayerSpeechEnabled = function() return playerSpeechEnabled end,
        }
        getTimeInMillis = function() return now end
        getGameTime = function()
            return { getWorldAgeHours = function() return 24 end }
        end

        local player = {
            getUsername = function() return "player-one" end,
            getDescriptor = function()
                return {
                    isFemale = function() return false end,
                    getVoicePrefix = function() return "VoiceMale" end,
                    getVoiceType = function() return 1 end,
                    getVoicePitch = function() return -3 end,
                }
            end,
            Say = function(_, text)
                sayCount = sayCount + 1
                T.equal(text, "Hello from the player.", "fallback keeps flavor text")
            end,
        }
        getSpecificPlayer = function() return player end

        PNC.SemanticSpeechPresentation = {
            ReceivePlayerSpeech = function()
                reactionCount = reactionCount + 1
                return true
            end,
        }

        T.load("PsychopatzCore", "common", "PsychopatzCore/Events/PC_EventBus.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/Voice/PsychopatzVoiceGateway.lua")
        T.load("ProjectHoomans", "client", "PNC/Integrations/PNC_VoiceGateway.lua")
        T.load("ProjectHoomans", "client", "PNC/Audio/PNC_PlayerSpeech.lua")
        T.load("ProjectHoomans", "client", "PNC/Commands/PNC_CompanionCommandPresentation.lua")

        local Presentation = PNC.CompanionCommandPresentation

        Presentation.ShowPlayerSpeech(player, "wave", {})
        T.equal(sayCount, 1, "disabled player voice falls back to standard Say")
        T.equal(#packets, 0, "disabled player voice publishes no packet")
        T.equal(reactionCount, 1,
            "disabled player voice still reaches local social flavor")

        playerSpeechEnabled = true
        Presentation.ShowPlayerSpeech(player, "wave", { eventID = "event-one" })
        T.equal(sayCount, 2, "enabled player voice keeps the visible speech bubble")
        T.equal(#packets, 1, "enabled player voice uses the canonical endpoint")
        T.equal(packets[1].packet.speaker_kind, "player", "player packet kind")
        T.equal(packets[1].packet.speaker_id, "player-one", "player packet identity")
        T.equal(packets[1].packet.text, "Hello from the player.", "player packet text")
        T.equal(reactionCount, 2,
            "enabled player speech reaches local social flavor once")

        bridgeActive = false
        Presentation.ShowPlayerSpeech(player, "wave", {})
        T.equal(sayCount, 3, "inactive brain falls back to standard Say")
        T.equal(#packets, 1, "inactive brain publishes no player packet")
        T.equal(reactionCount, 3,
            "inactive brain still allows deterministic local flavor fallback")
    end)

    T.test("reload_nameplate_callout_kite", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
        })

        local function assertEq(actual, expected, msg)
            if actual ~= expected then
                error(string.format("%s (expected %s, got %s)", tostring(msg), tostring(expected), tostring(actual)), 2)
            end
        end

        local function assertTruthy(val, msg)
            if not val then
                error(tostring(msg or "expected truthy value"), 2)
            end
        end

        isServer = function() return true end
        isClient = function() return false end

        local nowMs = 30000
        local resolvedRoles = {}
        local deliveredBarks = {}
        local npcStore = {}

        local playerObj = {
            _x = 14, _y = 10, _z = 0, _dead = false,
            getX = function(self) return self._x end,
            getY = function(self) return self._y end,
            getZ = function(self) return self._z end,
            isDead = function(self) return self._dead end,
            getUsername = function() return "OwnerPlayer" end,
            getDescriptor = function() return { getForename = function() return "Alex" end } end,
        }

        PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }
        PNC = {
            Const = {
                RANGED_PREFERRED_MIN_DISTANCE = 5.0,
                COMBAT_HORDE_RADIUS = 6,
            },
            Core = {
                Now = function() return nowMs end,
                ForEachPlayer = function(fn) fn(playerObj) end,
            },
            Registry = { Data = npcStore },
            Perception = { AreWarningAllies = function() return true end },
            ZombieAggro = { ActiveSet = { order = {}, byID = {} }, State = { bites = {} } },
            CombatTactics = {
                Internal = {
                    AssessThreat = function(rec, tgt)
                        local d = math.sqrt(tonumber(tgt and tgt.distSq) or 0)
                        return { pressureCount = d < 4 and 2 or 0 }
                    end,
                },
            },
            ConvoEngine = {},
        }

        local ActivityStatus = require "PNC/Core/Activities/PNC_ActivityStatus"
        local S = require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_Situations"
        local Tactics = require "PNC/Core/Combat/CombatTactics/PNC_CombatTactics_RangedPositioning"

        S.ResolveAllyWarnTone = function() return "shaken" end
        S.BuildRichSpeechTokens = function(_, addr)
            return { ["listener.name"] = addr and (addr.displayName or addr.name) or "partner" }
        end
        S.ResolveSemanticLine = function(speaker, _, _, _, _, _, toks, extra)
            local role = extra and extra.replyRole or "default"
            resolvedRoles[#resolvedRoles + 1] = {
                speakerId = speaker.id,
                role = role,
                addressee = toks and toks["listener.name"],
            }
            return role, { realizationID = "test." .. role, presentationClass = "BARK" }
        end
        S.DeliverBark = function(speaker, _, opts)
            deliveredBarks[#deliveredBarks + 1] = {
                speakerId = speaker.id,
                interrupt = opts.interrupt,
                text = opts.text,
            }
            return 1
        end

        local gwen = {
            id = "npc_gwen",
            displayName = "Gwendolyn",
            alive = true,
            x = 10, y = 10, z = 0,
            health = { current = 90, max = 100 },
            runtime = {
                attackAction = {
                    attackType = "reload",
                    finishAt = nowMs + 2000,
                    reloadCurrentCount = 2,
                    reloadTargetCount = 6,
                    magazineCapacity = 6,
                    reloadIncremental = true,
                    reloadProgress = 0.33,
                },
            },
        }
        local emma = { id = "npc_emma", displayName = "Emma", alive = true, x = 13, y = 10, z = 0, runtime = {} }
        npcStore[gwen.id] = gwen
        npcStore[emma.id] = emma

        -- 1) Nameplate activity status reports Reloading with live bullet/mag count.
        local act = ActivityStatus.Build(gwen)
        assertTruthy(act, "ActivityStatus should resolve while reloading")
        assertEq(act.activityId, "reloading", "Activity ID should be reloading")
        assertEq(act.labelKey, "UI_PNC_Activity_Reloading", "Label key should be UI_PNC_Activity_Reloading")
        assertEq(act.fallback, "Reloading", "Fallback label should be Reloading")
        assertEq(act.reloadCurrent, 2, "Reload current count should be populated")
        assertEq(act.reloadCapacity, 6, "Reload capacity should be populated")

        PNC.NameplatePresentation = PNC.NameplatePresentation or {}
        require "PNC/UI/Nameplates/PNC_NameplatePresentation_Actions"
        local labelInc = PNC.NameplatePresentation.ActivityActionStatus({ actionInformation = act })
        assertEq(labelInc, "Reloading (2/6)", "Incremental reload nameplate should display Reloading (2/6)")

        local labelMag = PNC.NameplatePresentation.ActivityActionStatus({
            actionInformation = {
                kind = "activity",
                activityId = "reloading",
                fallback = "Reloading",
                reloadCurrent = 0,
                reloadCapacity = 15,
                reloadIncremental = false,
                reloadProgress = 0.5,
            },
        })
        assertEq(labelMag, "Reloading (0/15 50%)", "Magazine swap nameplate should display Reloading (0/15 50%)")

        -- 2) Blindside warning is suppressed while speaker is actively reloading.
        assertEq(S.TryEmitBlindsideWarning(gwen, emma, { semanticClass = "zombie", x = 12, y = 10 }, nowMs, "bs_1"), false,
            "Reloading NPC should not emit generic blindside warning for another ally")

        -- 3) Reload callout scales with threat intensity: calm when target is far, panic when close!
        local okCalm = S.TryEmitReloadCallout(gwen, { kind = "zombie", x = 18, y = 10, distSq = 64 }, nowMs, "rl_calm")
        assertEq(okCalm, true, "Calm reload callout should emit")
        assertEq(resolvedRoles[1].role, "reloading_cover", "Distant threat should use reloading_cover")
        assertEq(deliveredBarks[1].interrupt, false, "Calm reload should not force interrupt")

        nowMs = nowMs + 7000
        local okPanic = S.TryEmitReloadCallout(gwen, { kind = "zombie", x = 12, y = 10, distSq = 4 }, nowMs, "rl_panic")
        assertEq(okPanic, true, "High-pressure reload callout should emit")
        assertEq(resolvedRoles[2].role, "reloading_panic", "Close threat should escalate to reloading_panic")
        assertEq(deliveredBarks[2].interrupt, true, "Panicked reload should interrupt lower-priority barks")

        -- 4) Reload kiting steps NPC away from close threat without changing action state.
        local body = {
            _x = 10, _y = 10, _z = 0,
            getX = function(self) return self._x end,
            getY = function(self) return self._y end,
            getZ = function(self) return self._z end,
            setX = function(self, v) self._x = v end,
            setY = function(self, v) self._y = v end,
            setNextX = function() end,
            setNextY = function() end,
        }
        local kited, kReason = Tactics.StepReloadKite(gwen, body, { kind = "zombie", x = 12, y = 10, distSq = 4 }, nowMs)
        assertEq(kited, true, "Reloading NPC should kite away from close zombie")
        assertEq(kReason, "reloading_kiting", "Kite reason should be reloading_kiting")
        assertTruthy(body._x < 10, "NPC should step away in -X direction from zombie at +X")
        assertEq(gwen.x, body._x, "Record X should sync with body X")

        -- Far threat does not trigger unnecessary reload kiting.
        local kitedFar = Tactics.StepReloadKite(gwen, body, { kind = "zombie", x = 18, y = 10, distSq = 64 }, nowMs + 200)
        assertEq(kitedFar, false, "Distant threat should not trigger reload kite step")

        -- 5) Incremental round insertion & emergency partial-load fire interrupt.
        PNC.Firearms = {}
        PNC.Combat = { Internal = {} }
        PNC.Sandbox = { CompanionAmmoRealismEnabled = function() return false end }
        require "PNC/Core/Combat/PNC_Combat_Firearms/PNC_Combat_Firearms_Descriptors"
        require "PNC/Core/Combat/PNC_Combat_Firearms/PNC_Combat_Firearms_State"
        require "PNC/Core/Combat/PNC_Combat_Firearms/PNC_Combat_Firearms_Actions"

        local loadedShells = 0
        local shotgunItem = {
            getFullType = function() return "Base.Shotgun" end,
            isRackAfterShoot = function() return true end,
            getMaxAmmo = function() return 6 end,
            getAmmoType = function() return "Base.ShotgunShells" end,
        }
        PNC.Combat.Internal.resolveWeaponItem = function() return shotgunItem end
        PNC.Combat.Internal.EnsureMagazine = function()
            return { itemID = "sg_1", count = loadedShells, inventory = {} }, "ok"
        end
        PNC.Combat.Internal.UpdateMagazine = function(_, _, newCount)
            loadedShells = newCount
            return true
        end

        local reloadAction = {
            attackType = "reload",
            weaponFullType = "Base.Shotgun",
            startedAt = nowMs,
            finishAt = nowMs + 2800,
            ammoPerShot = 1,
            magazineCapacity = 6,
            reloadStartCount = 0,
            reloadCurrentCount = 0,
            reloadTargetCount = 6,
            reloadIncremental = true,
            reloadPerRoundMs = 450,
            reloadNextInsertAt = nowMs + 450,
            reloadProgress = 0,
        }

        -- At +500ms with distant target: inserts 1st shell, continues reloading!
        local done1, r1 = PNC.Firearms.StepReload(gwen, body, reloadAction, { x = 18, y = 10, distSq = 64 }, nowMs + 500)
        assertEq(done1, false, "Should keep reloading after 1st shell when threat is far")
        assertEq(loadedShells, 1, "1st shell should be inserted into magazine")
        assertEq(reloadAction.reloadCurrentCount, 1, "Action reloadCurrentCount should tick to 1")

        -- At +950ms even with close zombie (2.0 tiles): still reloads normally when not exhausted!
        local done2, r2 = PNC.Firearms.StepReload(gwen, body, reloadAction, { x = 12, y = 10, distSq = 4 }, nowMs + 950)
        assertEq(done2, false, "Normal reload should continue even with nearby zombie when ammo/stamina available")
        assertEq(loadedShells, 2, "2nd shell should be inserted cleanly")

        -- Failsafe: if NPC becomes stamina-exhausted with shells already loaded, finishes early so they can fire!
        PNC.Stamina = { GetRatio = function() return 0.05 end }
        local done3, r3 = PNC.Firearms.StepReload(gwen, body, reloadAction, { x = 12, y = 10, distSq = 4 }, nowMs + 1000)
        assertEq(done3, true, "Exhausted failsafe should end reload early once rounds are loaded")
        assertEq(r3, "reload_partial_exhausted", "Reason should be reload_partial_exhausted")
        assertEq(loadedShells, 2, "2 shells should remain loaded and ready to fire immediately")

        -- 6) StepReloadKite moves away from close hostile NPCs as well as zombies (unified pipeline).
        do
            local hostileNpc = { id = "npc_raider", alive = true, x = 12, y = 10, z = 0 }
            PNC.SpatialIndex = {
                QueryNPCs = function() return { hostileNpc } end,
            }
            PNC.Relationships = {
                AreNPCsEnemies = function(_, other) return other == hostileNpc end,
            }
            local shooter = { id = "npc_shooter", x = 10, y = 10, z = 0, runtime = {} }
            local sx, sy = 10, 10
            local body = {
                getX = function() return sx end,
                getY = function() return sy end,
                getZ = function() return 0 end,
                setX = function(_, v) sx = v end,
                setY = function(_, v) sy = v end,
                setNextX = function() end,
                setNextY = function() end,
            }
            local npcTarget = { kind = "npc", id = "npc_raider", x = 12, y = 10, z = 0, distSq = 4 }
            local kited, reason = Tactics.StepReloadKite(shooter, body, npcTarget, nowMs + 100)
            assertTruthy(kited, "StepReloadKite should backpedal away from close hostile NPC")
            assertEq(reason, "reloading_kiting", "Reload kite reason against hostile NPC")
            assertTruthy(sx < 10, "Shooter should move away (-X) from hostile NPC at +X")
        end

        -- 7) Unified Sandbox unlimited-ammo policy:
        --    * AI-owned NPCs always have unlimited reserve (still reload).
        --    * Player-owned colonists respect Sandbox NPCAmmoConsumption (false = unlimited reserve).
        do
            local ammoRealism = false
            PNC.Sandbox = {
                CompanionAmmoRealismEnabled = function() return ammoRealism end,
                NPCAmmoConsumptionEnabled = function() return ammoRealism end,
                GetBoolean = function(_, key) return key == "NPCAmmoConsumption" and ammoRealism or false end,
            }
            PNC.Firearms = PNC.Firearms or {}
            PNC.Combat = PNC.Combat or { Internal = {} }
            require "PNC/Core/Combat/PNC_Combat_Firearms/PNC_Combat_Firearms_State"
            local colonist = { id = "col_1", recruited = true, colonyOwned = true }
            local aiNpc = { id = "ai_1", recruited = false, colonyOwned = false }

            ammoRealism = false
            assertEq(PNC.Firearms.HasUnlimitedReserve(colonist), true,
                "Player-owned colonist has unlimited reserve when NPCAmmoConsumption is false")
            assertEq(PNC.Firearms.HasUnlimitedReserve(aiNpc), true,
                "AI-owned NPC always has unlimited reserve")

            ammoRealism = true
            assertEq(PNC.Firearms.HasUnlimitedReserve(colonist), false,
                "Player-owned colonist uses inventory ammo when NPCAmmoConsumption is true")
            assertEq(PNC.Firearms.HasUnlimitedReserve(aiNpc), true,
                "AI-owned NPC still has unlimited reserve when NPCAmmoConsumption is true")
        end

        print("PASS: pnc_reload_nameplate_callout_kite_smoke")
    end)

    T.test("server_conversation_command_handler", function()
        -- uses shared kernel T
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        T.addPackagePaths()

        local player = {}
        local received = {}

        PNC = {
            Const = {
                CMD_CONVERSATION_CATEGORY_REQUEST = "ConversationCategoryRequest",
                CMD_CONVERSATION_CHOICE_REQUEST = "ConversationChoiceRequest",
                CMD_CONVERSATION_RECRUIT_REQUEST = "ConversationRecruitRequest",
                CMD_CONVERSATION_AMBIENT_VISIT_REQUEST =
                    "ConversationAmbientVisitRequest",
            },
            ConversationScene = {
                CMD_BEGIN = "conversationBegin",
                CMD_END = "conversationEnd",
                CMD_CEASEFIRE = "conversationCeasefire",
                HandleClientCommand = function(receivedPlayer, command, args)
                    received.scene = {
                        player = receivedPlayer,
                        command = command,
                        args = args,
                    }
                end,
            },
            Conversation = {
                Authority = {
                    HandleCategory = function(receivedPlayer, args)
                        received.category = { player = receivedPlayer, args = args }
                    end,
                    HandleChoice = function(receivedPlayer, args)
                        received.choice = { player = receivedPlayer, args = args }
                    end,
                    HandleRecruit = function(receivedPlayer, args)
                        received.recruit = { player = receivedPlayer, args = args }
                    end,
                    HandleAmbientVisit = function(receivedPlayer, args)
                        received.ambientVisit = {
                            player = receivedPlayer,
                            args = args,
                        }
                    end,
                },
            },
        }

        local Router = require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerConversationCommandHandler"

        local sceneArgs = { npcID = "npc-1", token = "lease-1" }
        T.equal(Router.Handle("conversationBegin", player, sceneArgs), true,
            "scene begin handled")
        T.equal(received.scene.command, "conversationBegin", "scene command")
        T.equal(received.scene.args, sceneArgs, "scene payload")

        T.equal(Router.Handle("conversationEnd", player, nil), true,
            "scene end handled")
        T.equal(type(received.scene.args), "table", "scene nil payload normalized")

        local categoryArgs = { categoryID = "projecthoomans:wellbeing" }
        T.equal(Router.Handle(
            "ConversationCategoryRequest",
            player,
            categoryArgs
        ), true, "category handled")
        T.equal(received.category.args, categoryArgs, "category payload")

        local choiceArgs = { choiceID = "detail" }
        T.equal(Router.Handle(
            "ConversationChoiceRequest",
            player,
            choiceArgs
        ), true, "choice handled")
        T.equal(received.choice.args, choiceArgs, "choice payload")

        local recruitArgs = { npcID = "npc-1" }
        T.equal(Router.Handle(
            "ConversationRecruitRequest",
            player,
            recruitArgs
        ), true, "recruit handled")
        T.equal(received.recruit.args, recruitArgs, "recruit payload")

        local ambientVisitArgs = { npcID = "npc-1", requestID = "visit-1" }
        T.equal(Router.Handle(
            "ConversationAmbientVisitRequest",
            player,
            ambientVisitArgs
        ), true, "ambient visit handled")
        T.equal(received.ambientVisit.args, ambientVisitArgs,
            "ambient visit payload")

        PNC.Conversation = nil
        T.equal(Router.Handle(
            "ConversationCategoryRequest",
            player,
            {}
        ), true, "missing optional Authority still consumes command")
    end)

    T.test("social_greeting_presentation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local CLIENT = T.path("ProjectHoomans", "client", "")

        PsychopatzCore = { Conversation = {} }
        local diaryEntries = {}
        local state = {
            snapshots = {
                ["npc-one"] = { id = "npc-one", name = "Mara" },
            },
        }
        local player = {
            getUsername = function() return "player-one" end,
        }
        local body = {
            isDead = function() return false end,
            Say = function() error("ambient greeting should use canonical message bus") end,
        }

        PNC = {
            Core = { Now = function() return 1234 end },
            Network = { ClientState = state },
            NPCIdentityPresentation = {
                GetName = function(value) return value.name or value.id end,
            },
            Conversation = {
                Diary = {
                    Append = function(npcID, entry)
                        diaryEntries[#diaryEntries + 1] = {
                            npcID = npcID,
                            entry = entry,
                        }
                        return true
                    end,
                },
            },
            Registry = {
                Get = function(id) return state.snapshots[id] end,
                GetLiveZombie = function(id)
                    return id == "npc-one" and body or nil
                end,
            },
        }

        package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
            function() return PNC.NPCIdentityPresentation end
        getSpecificPlayer = function() return player end

        T.load("PsychopatzCore", "common",
            "PsychopatzCore/Events/PC_EventBus.lua")
        T.load("PsychopatzCore", "common",
            "PsychopatzCore/Conversation/PsychopatzConversationMessage.lua")
        T.load(CLIENT .. "PNC/UI/Nameplates/PNC_NameplateSpeech.lua")
        T.load(SHARED .. "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
        T.load(SHARED .. "PNC/ConvoEngine/Dialogue/RealizationAuthority.lua")
        T.load(SHARED .. "PNC/ConvoEngine/CompanionSpeech.lua")
        T.load(CLIENT .. "PNC/Commands/PNC_CompanionCommandPresentation.lua")

        local Message = PsychopatzCore.Conversation.Message
        local Speech = PNC.NameplateSpeech
        local Presentation = PNC.CompanionCommandPresentation

        T.equal(
            Presentation.HandleSocialGreeting({
                eventID = "conversation:proximity_greeting:one",
                npcID = "npc-one",
                poolID = "greeting",
                responsePlanID = "semantic.flow.greeting.opening",
                realizationFamily = "greeting",
                realizationID = "semantic.flow.greeting.opening.friendly",
                resolvedText = "Good to see you.",
                semanticOwned = true,
                npcType = "neutral",
                relationshipTier = "warm",
                greetingState = "first",
                greetingDay = 1,
                relationshipDelta = { approval = 2, familiarity = 2 },
                relationshipBefore = { approval = 30 },
                relationshipAfter = { approval = 32 },
                applied = true,
            }),
            true,
            "ambient greeting is presented"
        )
        local speech = Speech.Get("npc-one")
        T.truthy(speech, "ambient greeting reaches nameplate speech")
        T.equal(speech.message.speakerKind, "npc", "ambient greeting is NPC speech")
        T.equal(speech.message.presentationState.tts, true,
            "ambient greeting remains eligible for shared NPC TTS")
        T.truthy(speech.text and speech.text ~= "",
            "ambient greeting resolves dynamic flavor text")
        T.equal(#diaryEntries, 1, "ambient greeting is written to the diary")
        T.equal(diaryEntries[1].entry.kind, "npc_proximity_greeting",
            "diary identifies the proximity greeting")
        T.equal(
            Presentation.HandleSocialGreeting({
                eventID = "conversation:proximity_greeting:one",
                npcID = "npc-one",
                poolID = "greeting",
                responsePlanID = "semantic.flow.greeting.opening",
                realizationFamily = "greeting",
                realizationID = "semantic.flow.greeting.opening.friendly",
                semanticOwned = true,
            }),
            false,
            "duplicate ambient event is ignored"
        )

        local memoryModule = "PNC/Conversation/Memory/PNC_ConversationMemory"
        local definitionModule =
            "PNC/Conversation/Definitions/Memory/00_PNC_ConversationMemoryDefinitions"
        local previousMemoryLoader = package.preload[memoryModule]
        local previousDefinitionLoader = package.preload[definitionModule]
        package.preload[memoryModule] = function()
            error("conversation memory must come from composition")
        end
        package.preload[definitionModule] = function()
            error("conversation memory definitions must come from composition")
        end
        PNC.Conversation.Memory = nil
        T.equal(
            Presentation.HandleSocialGreeting({
                eventID = "conversation:corpse_reaction:without-memory",
                npcID = "npc-one",
                eventType = "corpse_reaction",
                gossipPacket = { c = "missing-template" },
            }),
            false,
            "corpse gossip waits for composed Conversation Memory"
        )
        package.preload[memoryModule] = previousMemoryLoader
        package.preload[definitionModule] = previousDefinitionLoader
        T.equal(Message.GetGameDay(speech.message.worldAgeHours), 0,
            "canonical speech message carries game-day metadata")
    end)

    T.test("social_greeting", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local SERVER = T.path("ProjectHoomans", "server", "")

        local player = {
            x = 0,
            y = 0,
            z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getUsername = function() return "Mara" end,
            CanSee = function() return true end,
        }

        local records = {
            ["npc-good"] = {
                id = "npc-good",
                alive = true,
                presenceState = "live",
                x = 3,
                y = 0,
                z = 0,
            },
            ["npc-hostile"] = {
                id = "npc-hostile",
                alive = true,
                presenceState = "live",
                x = 4,
                y = 0,
                z = 0,
                hostility = { attackPlayers = true },
            },
        }

        local bodies = {
            ["npc-good"] = {
                getX = function() return 3 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
                isDead = function() return false end,
                CanSee = function() return true end,
            },
            ["npc-hostile"] = {
                getX = function() return 4 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
                isDead = function() return false end,
                CanSee = function() return true end,
            },
        }

        local relationships = {
            ["npc-good"] = {
                approval = 35,
                respect = 15,
                familiarity = 5,
                state = "friend",
                memories = {},
                cooldowns = {},
                revision = 1,
            },
            ["npc-hostile"] = {
                approval = 35,
                respect = 15,
                familiarity = 5,
                state = "friend",
                memories = {},
                cooldowns = {},
                revision = 1,
            },
        }

        local applied = {}
        local relationshipBroadcasts = {}
        local speechBroadcasts = {}
        local presentationRequests = {}
        local abandonmentCalls = 0

        PNC = {
            Core = {
                IsAuthority = function() return true end,
                ForEachPlayer = function(callback) callback(player) end,
            },
            Const = {},
            Conversation = {},
            Registry = {
                GetLiveZombie = function(id) return bodies[id] end,
            },
            SpatialIndex = {
                QueryNPCs = function() return { records["npc-good"], records["npc-hostile"] } end,
            },
            PlayerCharacters = {
                GetEntityKey = function() return "player:slot:character-1" end,
            },
            RelationshipPresentation = {
                Summarize = function(value, exists)
                    return {
                        exists = exists == true,
                        approval = value.approval,
                        respect = value.respect,
                        familiarity = value.familiarity,
                        state = value.state,
                        revision = value.revision,
                    }
                end,
            },
            PresentationAnimations = {
                Request = function(targetRecord, targetBody, animationID, options)
                    presentationRequests[#presentationRequests + 1] = {
                        record = targetRecord,
                        body = targetBody,
                        animationID = animationID,
                        options = options,
                    }
                    return true, "started"
                end,
            },
            Relationships = {
                Get = function(npcID) return relationships[npcID] end,
                ApplyConversationEffect = function(npcID, _, effect, context)
                    local current = relationships[npcID]
                    local memory = {
                        type = effect.memoryType,
                        createdAt = context.worldAgeHours,
                    }
                    current.approval = current.approval + (effect.approval or 0)
                    current.respect = current.respect + (effect.respect or 0)
                    current.familiarity = current.familiarity
                        + (effect.familiarity or 0)
                    current.revision = current.revision + 1
                    current.memories[#current.memories + 1] = memory
                    applied[#applied + 1] = context
                    return true, "applied", {
                        relationship = current,
                        eventID = context.eventID,
                        memoryID = context.eventID,
                        memoryType = effect.memoryType,
                    }
                end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(_, npcID, reason, context)
                    relationshipBroadcasts[#relationshipBroadcasts + 1] = {
                        npcID = npcID,
                        reason = reason,
                        context = context,
                    }
                    return true
                end,
                SendSocialGreeting = function(_, payload)
                    speechBroadcasts[#speechBroadcasts + 1] = payload
                    return true
                end,
            },
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        local Lifecycle = T.load(
            SHARED .. "PNC/ConvoEngine/Interaction/Lifecycle.lua"
        )
        local lifecycleStore = Lifecycle.New({ worldHour = 0 })
        PNC.ConvoEngine = { InteractionLifecycle = Lifecycle }
        PNC.Conversation.InteractionLifecyclePersistence = {
            RecordNPCSpeech = function(spec)
                return Lifecycle.RecordNPCSpeech(lifecycleStore, spec)
            end,
            Project = function(playerUUID, npcID)
                return Lifecycle.Project(lifecycleStore, playerUUID, npcID)
            end,
        }

        T.load(SHARED .. "PNC/Core/Relationships/PNC_SocialEventDefinitions.lua")
        T.load(SHARED .. "PNC/Core/Commands/PNC_VanillaEmoteInteractions.lua")
        T.load(SERVER .. "PNC/Social/PNC_SocialMeetingService.lua")
        T.load(SERVER .. "PNC/Social/PNC_SocialGreetingService.lua")

        local Service = PNC.SocialGreeting
        local Meeting = PNC.SocialMeeting
        local Interactions = PNC.VanillaEmoteInteractions
        local relationship = relationships["npc-good"]

        Service.Reset()
        T.equal(Service.Pump(24), 1, "first proximity entry greets the player")
        T.equal(#applied, 1, "proximity greeting uses one relationship mutation")
        T.equal(#relationshipBroadcasts, 1, "proximity greeting uses central relationship transport")
        T.equal(#speechBroadcasts, 1, "proximity greeting sends NPC speech")
        T.truthy(speechBroadcasts[1].interaction,
            "proximity greeting carries NPC semantic provenance")
        T.equal(speechBroadcasts[1].interaction.provenance.flowID,
            "social_greeting",
            "greeting provenance identifies the production flow")
        local greetingProjection = Lifecycle.Project(
            lifecycleStore,
            "player:slot:character-1",
            "npc-good"
        )
        T.truthy(greetingProjection.thread and greetingProjection.thread.activeBeat,
            "greeting creates a bounded response beat")
        T.equal(#presentationRequests, 1,
            "proximity greeting requests one live presentation animation")
        T.equal(presentationRequests[1].animationID, "greeting.wavehi",
            "proximity greeting requests the safe greeting animation")
        T.equal(presentationRequests[1].body, bodies["npc-good"],
            "proximity greeting presents the live NPC body")
        T.equal(presentationRequests[1].options.eventID,
            "conversation:proximity_greeting:player:slot:character-1:npc-good:day:1",
            "proximity greeting animation uses the authoritative event identity")
        T.equal(presentationRequests[1].options.reason, "proximity_greeting",
            "proximity greeting animation reports its source")
        T.equal(
            speechBroadcasts[1].poolID,
            "greeting",
            "friendly neutral NPC uses the semantic greeting realization family"
        )
        T.equal(
            speechBroadcasts[1].responsePlanID,
            "semantic.flow.greeting.opening",
            "greeting carries its canonical semantic response plan"
        )
        T.contains(
            speechBroadcasts[1].realizationID,
            "semantic.flow.greeting.opening",
            "greeting carries its canonical semantic realization"
        )
        T.equal(
            Interactions.GreetingState(
                Interactions.Get("wavehi"),
                relationship,
                24
            ),
            "returning",
            "wavehi sees the automatic greeting as today's greeting"
        )

        local meets
        local meetingReason
        player.visible = false
        player.CanSee = function() return player.visible ~= false end
        meets, meetingReason = Meeting.CanPlayerMeetNPC(
            player,
            records["npc-good"],
            bodies["npc-good"],
            10
        )
        T.equal(meets, false, "meeting gate rejects an NPC outside player LOS")
        T.equal(meetingReason, "not_visible", "meeting gate reports the LOS reason")
        player.visible = true
        meets, meetingReason = Meeting.CanPlayerMeetNPC(
            player,
            records["npc-good"],
            bodies["npc-good"],
            10
        )
        T.equal(meets, true, "meeting gate accepts a visible nearby NPC")
        T.equal(meetingReason, "visible", "meeting gate reports a visible meeting")

        T.equal(Service.Pump(24.01), 0, "standing nearby does not retrigger greeting")
        T.equal(#applied, 1, "standing nearby does not add relationship points")

        player.x = 30
        T.equal(Service.Pump(25), 0, "leaving the radius produces no greeting")
        player.x = 0
        T.equal(Service.Pump(48), 1, "next day allows a new proximity greeting")
        T.equal(#applied, 2, "next day grants one new relationship mutation")
        T.equal(#speechBroadcasts, 2, "next day sends another NPC greeting")
        T.equal(#presentationRequests, 2,
            "next-day proximity greeting requests another live animation")
        T.equal(
            speechBroadcasts[2].greetingDay,
            2,
            "next-day greeting carries the authoritative day index"
        )

        PNC.FollowerAbandonment = {
            HasPending = function(record)
                return record and record.id == "npc-good"
            end,
            TryDeliver = function(_, record, _, _, meeting)
                abandonmentCalls = abandonmentCalls + 1
                T.equal(meeting.meetingEligible, true,
                    "abandonment delivery receives the reusable meeting result")
                T.equal(record.id, "npc-good",
                    "abandonment delivery is attempted for the pending follower")
                return true, "delivered"
            end,
        }
        Service.Reset()
        T.equal(Service.Pump(72), 0,
            "pending return commentary consumes the follower meeting edge")
        T.equal(abandonmentCalls, 1,
            "greeting pump delegates pending follower returns once")
        T.equal(#speechBroadcasts, 2,
            "pending return commentary does not add a duplicate daily greeting")

        T.equal(
            Interactions.IsAutomaticGreetingEligible(
                relationships["npc-hostile"],
                "hostile"
            ),
            false,
            "hostile NPCs do not receive friendly automatic greeting behavior"
        )
        T.equal(
            PNC.ConvoEngine.CompanionSpeech.ResolveGreeting({
                npcID = "npc-family",
                npcType = "family",
                relationshipTier = "warm",
                greetingState = "first",
                socialStyle = "friendly",
                eventID = "family-greeting-semantic",
            }).responsePlanID,
            "semantic.flow.greeting.opening",
            "family greeting uses the canonical semantic response plan"
        )
    end)

    T.test("speech_performance_pipeline", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
        })

        PNC = { Core = { Now = function() return 100000 end, NowWorldAgeHours = function() return 10 end } }

        local zombieNear = false
        PNC.Perception = {
            GetZombieCandidatesAt = function()
                return zombieNear and { { id = "z1" } } or {}
            end,
            IsActualZombieBody = function() return true end,
        }

        local Perf = require "PNC/ConvoEngine/PNC_SemanticSpeechPerformance"
        local Ceasefire = require "PNC/Social/PNC_CeasefireService"

        local playedSounds = {}
        local bumpHistory = {}
        local function makeNPC(id, isFemale)
            return {
                id = id,
                alive = true,
                isFemale = isFemale == true,
                x = 100,
                y = 100,
                z = 0,
                runtime = {},
                zombie = {
                    isFemale = function() return isFemale == true end,
                    playSound = function(_, snd) playedSounds[#playedSounds + 1] = snd end,
                    setBumpType = function(_, b) bumpHistory[#bumpHistory + 1] = b end,
                },
            }
        end

        -- 1. Play wavebye + gender-aware base-game voice, then auto-expire via Pump (never stuck)
        Perf.ResetRuntime()
        local npcF = makeNPC("npc_female", true)
        local ok, anim = Perf.Perform(npcF, { anim = "wavebye", animDurationMs = 2500, voice = "farewell" }, 100000)
        T.equal(ok, true, "wavebye animation started")
        T.equal(anim, "wavebye", "anim ID matches")
        T.equal(playedSounds[#playedSounds], "VoiceFemaleShoutHey", "female base-game voice cue played")
        T.equal(Perf.ActiveCount(), 1, "active animation tracked")
        T.equal(Perf.Pump(101000), 0, "still playing before duration expires")
        T.equal(Perf.Pump(103000), 1, "auto-cleared after bounded duration")
        T.equal(Perf.ActiveCount(), 0, "no stuck animation")
        T.equal(bumpHistory[#bumpHistory], "", "bumpType reset cleanly on expiry")

        -- 2. Smart zombie interruption cancels active animation immediately & blocks new ones
        local npcM = makeNPC("npc_male", false)
        local ok2 = Perf.Perform(npcM, { anim = "wavehi", animDurationMs = 4000, voice = "greet" }, 200000)
        T.equal(ok2, true, "wavehi started while safe")
        T.equal(playedSounds[#playedSounds], "VoiceMaleShoutHey", "male base-game voice cue played")
        zombieNear = true
        T.equal(Perf.Pump(200500), 1, "nearby zombie immediately interrupts active animation")
        T.equal(Perf.ActiveCount(), 0, "active count back to 0")
        local okBlocked, blockReason = Perf.Perform(npcM, { anim = "clap", animDurationMs = 2000 }, 201000)
        T.equal(okBlocked, false, "casual animation blocked when zombie is near")
        T.equal(blockReason, "zombie_danger", "blocked with zombie_danger")

        -- 3. Surrender plays bounded 5000ms animation even in human combat, and no_mercy interrupts it
        zombieNear = false
        Ceasefire.ResetRuntime()
        local looter = makeNPC("looter_1", false)
        local playerRef = { isPlayer = true, key = "player:1", id = "player:1", x = 105, y = 100 }
        looter.runtime.target = playerRef
        local okS, rS = Ceasefire.AttemptSurrender(looter, { playerRef }, { now = 300000 })
        T.equal(okS, true, "AI surrender initiated")
        T.equal(rS, "pending_player_mercy", "awaits player mercy choice")
        local activeSurr = Perf.GetActive("looter_1")
        T.truthy(activeSurr ~= nil and activeSurr.animID == "surrender", "surrender animation playing")
        T.equal(activeSurr.expiresAt, 305000, "surrender animation bounded to 5000ms")
        Ceasefire.ResolveMercyDecision(looter, playerRef, "no_mercy", { now = 301000 })
        T.equal(Perf.GetActive("looter_1"), nil, "no_mercy immediately interrupts surrender animation")

        -- 4. Verify declarative cue resolution across non-compat pools & compat exclusion
        local byeCue = Perf.ResolveCue({ poolID = "semantic.farewell", act = "FAREWELL" })
        T.truthy(byeCue and byeCue.anim == "wavebye" and byeCue.voice == "farewell", "farewell resolves wavebye + voice")
        local reliefCue = Perf.ResolveCue({ poolID = "semantic.world.exposure.relief", role = "out_of_rain_open" })
        T.truthy(reliefCue and reliefCue.anim == "thumbsup" and reliefCue.voice == "relief", "out_of_rain resolves thumbsup + relief sigh")
        local coldCue = Perf.ResolveCue({ poolID = "semantic.world.exposure.suggest", role = "freezing_exposure_open" })
        T.truthy(coldCue and coldCue.voice == "shiver", "freezing resolves shiver voice")
        local compatCue = Perf.ResolveCue({ poolID = "semantic.compat.bandits.hooman_hurt", act = "GREET" })
        T.equal(compatCue, nil, "modded compat pools are excluded from auto-cues")

        -- 5. Verify actor-agnostic PerformForPlayer (emote + gender-aware voice)
        local playerEmotes, playerSounds = {}, {}
        local mockPlayer = {
            isDead = function() return false end,
            isAttacking = function() return false end,
            isFemale = function() return true end,
            playEmote = function(_, e) playerEmotes[#playerEmotes + 1] = e end,
            playSound = function(_, s) playerSounds[#playerSounds + 1] = s end,
        }
        local okP = Perf.PerformForPlayer(mockPlayer, { act = "FAREWELL" }, 400000)
        T.equal(okP, true, "PerformForPlayer executes farewell emote + voice")
        T.equal(playerEmotes[#playerEmotes], "wavebye", "player waves goodbye")
        T.equal(playerSounds[#playerSounds], "VoiceFemaleShoutHey", "player plays gender-matched voice")

        print("pnc_speech_performance_pipeline_smoke: ok")
    end)

    T.test("swarm_help_callout", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "common_lua" },
        })

        isClient = function() return false end
        isServer = function() return true end
        getGameTime = function()
            return {
                getWorldAgeHours = function() return 42.5 end,
            }
        end

        local nowMs = 20000
        local npcStore = {}
        local deliveredBarks = {}
        local resolvedRoles = {}
        local enqueuedReplies = {}
        local relationshipEffects = {}

        local playerObj = {
            _x = 16, _y = 10, _z = 0, _dead = false, _attacking = false,
            getX = function(self) return self._x end,
            getY = function(self) return self._y end,
            getZ = function(self) return self._z end,
            isDead = function(self) return self._dead end,
            isAttacking = function(self) return self._attacking end,
            isAiming = function() return false end,
            isDoShove = function() return false end,
            getUsername = function() return "OwnerPlayer" end,
            getDescriptor = function() return { getForename = function() return "Alex" end } end,
        }

        local function makeZombie(id, opts)
            opts = opts or {}
            local md = {
                PNC_ZombiePursuitTarget = opts.npcTarget,
                PNC_ZombiePursuitUntil = opts.untilMs or (nowMs + 5000),
                PNC_AggroNPCId = opts.forcedNpc,
                PNC_AggroNPCUntil = opts.forcedUntilMs or 0,
            }
            return {
                _id = id,
                _target = opts.playerTarget,
                _attackedBy = opts.attackedBy,
                _dead = opts.dead == true,
                isDead = function(self) return self._dead end,
                getTarget = function(self) return self._target end,
                getAttackedBy = function(self) return self._attackedBy end,
                getModData = function() return md end,
            }
        end

        local activeOrder = {}
        local activeByID = {}
        local function setActiveZombies(list)
            activeOrder = {}
            activeByID = {}
            for i = 1, #list do
                local z = list[i]
                activeOrder[i] = z._id
                activeByID[z._id] = { zombie = z }
            end
        end

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        PNC = {
            Const = {
                ZOMBIE_TARGET_RADIUS = 16,
                ALLY_WARNING_RADIUS = 16,
            },
            Core = {
                Now = function() return nowMs end,
                ForEachPlayer = function(fn) fn(playerObj) end,
            },
            Store = {
                GetAll = function() return npcStore end,
            },
            Registry = {
                Data = npcStore,
            },
            Perception = {
                AreWarningAllies = function() return true end,
            },
            ZombieAggro = {
                ActiveSet = {
                    order = activeOrder,
                    byID = activeByID,
                },
                State = {
                    bites = {},
                },
            },
            Relationships = {
                ApplyConversationEffect = function(npcId, relKey, payload, meta)
                    relationshipEffects[#relationshipEffects + 1] = {
                        npcId = npcId,
                        relKey = relKey,
                        payload = payload,
                        meta = meta,
                    }
                    return true
                end,
            },
            ConvoEngine = {},
        }

        local function syncActiveSet()
            PNC.ZombieAggro.ActiveSet.order = activeOrder
            PNC.ZombieAggro.ActiveSet.byID = activeByID
        end

        local S = require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_Situations"
        local I = PNC.ConvoEngine.CombatTargetCalloutsInternal

        S.ResolveAllyWarnTone = function() return "shaken" end
        S.BuildRichSpeechTokens = function(speaker, addr, desc)
            return {
                ["target.name"] = addr and (addr.displayName or addr.name) or "partner",
                ["enemy.count"] = tostring(desc and desc.enemyCount or 1),
            }
        end
        S.ResolveSemanticLine = function(speaker, family, act, tCls, ref, _, toks, extra)
            local role = extra and extra.replyRole or "default"
            resolvedRoles[#resolvedRoles + 1] = {
                speakerId = speaker.id,
                role = role,
                targetName = toks and toks["target.name"],
                swarmCount = toks and toks["swarm.count"],
            }
            return role .. " -> " .. tostring(toks and toks["target.name"] or "?"), {
                realizationID = "test." .. role,
                presentationClass = "BARK",
            }
        end
        S.DeliverBark = function(speaker, at, opts)
            deliveredBarks[#deliveredBarks + 1] = {
                speakerId = speaker.id,
                text = opts.text,
                interrupt = opts.interrupt,
                speechEventID = opts.speechEventID,
            }
            return 1
        end
        S.EnqueueCustomReply = function(spec)
            enqueuedReplies[#enqueuedReplies + 1] = spec
            return true
        end

        local johnny = {
            id = "npc_johnny",
            displayName = "Johnny",
            alive = true,
            x = 10, y = 10, z = 0,
            ownerUsername = "OwnerPlayer",
            health = { current = 80, max = 100 },
            runtime = {},
        }
        local emma = {
            id = "npc_emma",
            displayName = "Emma",
            alive = true,
            x = 13, y = 10, z = 0,
            ownerUsername = "OwnerPlayer",
            health = { current = 90, max = 100 },
            runtime = {},
        }
        local rod = {
            id = "npc_rod",
            displayName = "Rod",
            alive = true,
            x = 18, y = 10, z = 0,
            ownerUsername = "OwnerPlayer",
            health = { current = 95, max = 100 },
            runtime = {},
        }
        npcStore = {
            [johnny.id] = johnny,
            [emma.id] = emma,
            [rod.id] = rod,
        }
        PNC.Registry.Data = npcStore

        -- 1) Johnny has 3 zombies, Emma has 2 zombies, Rod has 1 zombie, Player Alex has 0 zombies.
        --    Even though Emma is closest (3 tiles), Alex has 0 threats so Alex MUST be chosen!
        setActiveZombies({
            makeZombie(1, { npcTarget = johnny.id }),
            makeZombie(2, { npcTarget = johnny.id }),
            makeZombie(3, { npcTarget = johnny.id }),
            makeZombie(4, { npcTarget = emma.id }),
            makeZombie(5, { npcTarget = emma.id }),
            makeZombie(6, { npcTarget = rod.id }),
        })
        syncActiveSet()

        local function assertEq(actual, expected, msg)
            if actual ~= expected then
                error(string.format("%s (expected %s, got %s)", tostring(msg), tostring(expected), tostring(actual)), 2)
            end
        end

        local function assertTruthy(val, msg)
            if not val then
                error(tostring(msg or "expected truthy value"), 2)
            end
        end

        assertEq(I.CountThreatsOnActor(johnny, false, nowMs), 3, "Johnny should have 3 active threats")
        assertEq(I.CountThreatsOnActor(emma, false, nowMs), 2, "Emma should have 2 active threats")
        assertEq(I.CountThreatsOnActor(rod, false, nowMs), 1, "Rod should have 1 active threat")
        assertEq(I.CountThreatsOnActor(playerObj, true, nowMs), 0, "Player should have 0 active threats")

        local helper1 = I.FindLeastThreatenedHelper(johnny, 16, nowMs)
        assertTruthy(helper1, "Least-threatened helper should be found")
        assertEq(helper1.isPlayer, true, "Player with 0 threats should beat closer NPCs with threats")
        assertEq(helper1.name, "Alex", "Helper name should resolve to player forename")
        assertEq(helper1.relKey, "player:OwnerPlayer", "Player relationship key should include username")

        -- 2) Blindside warning is suppressed when speaker (Johnny) is swarmed; calls swarm_help to Alex instead.
        local spoke = S.TryEmitBlindsideWarning(johnny, emma, {
            semanticClass = "zombie",
            enemyCount = 3,
            x = 11, y = 10, z = 0,
        }, nowMs, "ref_1")
        assertEq(spoke, true, "Swarmed speaker should emit swarm_help instead of blindside warning")
        assertEq(#resolvedRoles, 1, "Exactly one callout should be resolved")
        assertEq(resolvedRoles[1].role, "swarm_help", "3 zombies should trigger swarm_help role")
        assertEq(resolvedRoles[1].targetName, "Alex", "Swarm help should address least-threatened player Alex")
        assertEq(resolvedRoles[1].swarmCount, "3", "Swarm count token should be populated")
        assertEq(deliveredBarks[1].interrupt, true, "Swarm help should interrupt lower-priority barks")

        -- 3) Rescue resolution: threats on Johnny drop to 1 after 2s -> relationship boost + swarm_rescue_thanks.
        nowMs = nowMs + 2500
        setActiveZombies({
            makeZombie(1, { npcTarget = johnny.id, untilMs = nowMs + 5000 }),
        })
        syncActiveSet()

        local rescued = S.CheckSwarmHelpResolution(johnny, nowMs)
        assertEq(rescued, true, "Swarm rescue should resolve when threats drop")
        assertEq(#relationshipEffects, 1, "Relationship effect should be applied to helper")
        assertEq(relationshipEffects[1].npcId, johnny.id, "Relationship effect speaker should be Johnny")
        assertEq(relationshipEffects[1].relKey, "player:OwnerPlayer", "Relationship effect should credit player helper")
        assertEq(relationshipEffects[1].payload.interactionType, "swarm_rescue", "Interaction type should be swarm_rescue")
        assertEq(resolvedRoles[2].role, "swarm_rescue_thanks", "Speaker should emit swarm_rescue_thanks")
        assertEq(resolvedRoles[2].targetName, "Alex", "Thanks should address Alex")

        -- 4) Actor-agnostic reverse case: Player has 2 threats, Emma has 1, Rod has 0.
        --    Johnny has 5 threats (swarm_overwhelmed) -> picks AI/companion NPC Rod + enqueues swarm_help_reply!
        nowMs = nowMs + 12000
        setActiveZombies({
            makeZombie(10, { npcTarget = johnny.id, untilMs = nowMs + 5000 }),
            makeZombie(11, { npcTarget = johnny.id, untilMs = nowMs + 5000 }),
            makeZombie(12, { npcTarget = johnny.id, untilMs = nowMs + 5000 }),
            makeZombie(13, { npcTarget = johnny.id, untilMs = nowMs + 5000 }),
            makeZombie(14, { npcTarget = johnny.id, untilMs = nowMs + 5000 }),
            makeZombie(15, { playerTarget = playerObj }),
            makeZombie(16, { playerTarget = playerObj }),
            makeZombie(17, { npcTarget = emma.id, untilMs = nowMs + 5000 }),
        })
        syncActiveSet()

        local helper2 = I.FindLeastThreatenedHelper(johnny, 16, nowMs)
        assertTruthy(helper2, "NPC helper should be found")
        assertEq(helper2.isPlayer, false, "NPC Rod with 0 threats should beat player with 2 threats")
        assertEq(helper2.id, rod.id, "Rod should be selected as least-threatened helper")

        local spokeOver = S.TryEmitSwarmHelpCall(johnny, nil, nowMs, "ref_2")
        assertEq(spokeOver, true, "5 zombies should trigger swarm_overwhelmed call")
        assertEq(resolvedRoles[3].role, "swarm_overwhelmed", "5+ threats should escalate to swarm_overwhelmed")
        assertEq(resolvedRoles[3].targetName, "Rod", "Overwhelmed call should address NPC Rod")
        assertEq(#enqueuedReplies, 1, "NPC helper should enqueue swarm_help_reply")
        assertEq(enqueuedReplies[1].speaker, rod, "Reply speaker should be Rod")
        assertEq(enqueuedReplies[1].role, "swarm_help_reply", "Reply role should be swarm_help_reply")

        -- 5) Rescue resolution for NPC helper credits npc:npc_rod relationship!
        nowMs = nowMs + 2500
        setActiveZombies({
            makeZombie(10, { npcTarget = johnny.id, untilMs = nowMs + 5000 }),
        })
        syncActiveSet()
        local rescuedNpc = S.CheckSwarmHelpResolution(johnny, nowMs)
        assertEq(rescuedNpc, true, "NPC helper rescue should also resolve")
        assertEq(#relationshipEffects, 2, "Second relationship effect should be applied")
        assertEq(relationshipEffects[2].relKey, "npc:npc_rod", "Relationship effect should credit NPC helper key")
        assertEq(resolvedRoles[4].role, "swarm_rescue_thanks", "Speaker should thank NPC helper")
        assertEq(resolvedRoles[4].targetName, "Rod", "Thanks should address Rod")

        -- 6) Idle Bystander Callout: 2 NPCs fighting (Johnny + Emma), Player Alex standing idle (0 threats, not attacking).
        nowMs = nowMs + 16000
        rod.alive = false -- isolate 2 NPCs + 1 idle player (3 total, 2 actively fighting)
        playerObj._attacking = false
        setActiveZombies({
            makeZombie(20, { npcTarget = johnny.id, untilMs = nowMs + 10000 }),
            makeZombie(21, { npcTarget = emma.id, untilMs = nowMs + 10000 }),
        })
        syncActiveSet()

        local by1, fighters1 = I.FindIdleBystanderHelper(johnny, 16, nowMs)
        assertTruthy(by1, "Idle player bystander should be found when 2 NPCs fight")
        assertEq(fighters1, 2, "Should count 2 active fighters")
        assertEq(by1.isPlayer, true, "Idle bystander should be the player")
        assertEq(by1.name, "Alex", "Bystander name should be Alex")

        -- First call starts the 3s idle grace timer without barking immediately
        assertEq(S.TryEmitBystanderHelpCall(johnny, nil, nowMs, "by_1"), false, "Should wait for 3s idle grace before calling out bystander")

        -- After 3.5s of still standing idle, Johnny calls out Alex!
        nowMs = nowMs + 3500
        assertEq(S.TryEmitBystanderHelpCall(johnny, nil, nowMs, "by_2"), true, "Should emit swarm_bystander_help after idle grace")
        assertEq(resolvedRoles[5].role, "swarm_bystander_help", "Role should be swarm_bystander_help")
        assertEq(resolvedRoles[5].targetName, "Alex", "Bystander callout should address idle player Alex")

        -- If Alex IS actively attacking, Alex is NOT treated as an idle bystander!
        playerObj._attacking = true
        local byWhileFighting, fightersWhileFighting = I.FindIdleBystanderHelper(johnny, 16, nowMs)
        assertEq(byWhileFighting, nil, "Actively attacking player should not be flagged as idle bystander")
        assertEq(fightersWhileFighting, 3, "Attacking player should count as 3rd active fighter")

        print("PASS: pnc_swarm_help_callout_smoke")
    end)

    T.test("trader_conversation_ownership", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local definitions = T.read(
            "ProjectHoomans",
            "common_lua",
            "PNC/Conversation/Composition/PNC_ConversationAdopterDefinitions.lua"
        )
        local categories = T.read(
            "ProjectHoomans",
            "common_lua",
            "PNC/Conversation/Definitions/10_PNC_ConversationCategories.lua"
        )
        local topics = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticTopicCatalog.lua"
        )

        T.falsy(string.find(
            definitions,
            "80_PNC_ConversationTrade",
            1,
            true
        ), "Project Hoomans must not register a duplicate trader graph")
        T.falsy(string.find(
            categories,
            "category.trade",
            1,
            true
        ), "Project Hoomans must not own Dynamic Trading trade content")
        T.falsy(string.find(
            topics,
            "projecthoomans:trade",
            1,
            true
        ), "Project Hoomans must not publish a duplicate trader topic")
    end)

    T.test("travel_conversation_hold", function()
        -- uses shared kernel T
        local now = 1000
        local combatTicks = 0
        local sceneInterrupts = 0
        local travelMoves = 0
        local threatActive = true
        local enemy = {
            kind = "zombie",
            zombieId = "zombie-1",
            x = 3,
            y = 0,
            z = 0,
            visible = true,
            threatening = true,
            lastSeenAt = -3000,
        }

        local player = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getOnlineID = function() return 7 end,
            getUsername = function() return "Tester" end,
        }

        local zombie = {
            isDead = function() return false end,
            getX = function() return 2 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }

        local record = {
            id = "traveler-1",
            alive = true,
            presenceState = "live",
            attackType = "auto",
            x = 2,
            y = 0,
            z = 0,
            orderSpec = { kind = "travel", journeyId = "journey-1" },
            travel = {
                journeyId = "journey-1",
                state = "en_route",
                destination = { x = 20, y = 0, z = 0 },
            },
            runtime = {},
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ORDER_TRAVEL = "travel",
                ORDER_ROAM = "roam",
                ORDER_CAMP = "camp",
                ORDER_GUARD = "guard",
                ORDER_PATROL = "patrol",
                ORDER_LUMBER = "lumber",
                ORDER_FISHING = "fishing",
                ORDER_SCAVENGE = "scavenge",
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_NONE = "none",
                TARGET_IMMEDIATE_THREAT_RADIUS = 6,
                THREAT_GUARD_SCAN_MS = 350,
                THREAT_GUARD_VALIDATE_MS = 250,
                THREAT_GUARD_RELEASE_GRACE_MS = 900,
            },
            Core = {
                Now = function() return now end,
                ResolvePlayerByOnlineID = function(id)
                    return id == 7 and player or nil
                end,
            },
            AnimationScenes = {
                definitions = {},
                Register = function(self, id, definition)
                    self.definitions[id] = definition
                    return true, definition
                end,
                Get = function(self, id)
                    return self.definitions[id]
                end,
                Request = function(_, targetRecord, _, id)
                    targetRecord.runtime.animationScene = {
                        id = id,
                        blocking = true,
                    }
                    return true, targetRecord.runtime.animationScene
                end,
                Stop = function(_, targetRecord)
                    targetRecord.runtime.animationScene = nil
                    return true
                end,
                Interrupt = function()
                    sceneInterrupts = sceneInterrupts + 1
                    return false
                end,
            },
            BehaviorMoveIntent = { Hold = function() return true end },
            BehaviorCommon = {
                SetCombatDebug = function() end,
                SetCombatTarget = function(targetRecord, target)
                    targetRecord.runtime.target = target
                    return true
                end,
                ClearCombatTarget = function(targetRecord)
                    targetRecord.runtime.target = nil
                end,
                MoveRecord = function()
                    travelMoves = travelMoves + 1
                    return true
                end,
            },
            BehaviorTargeting = {
                UpdateTargetFromWorld = function(_, current)
                    return threatActive and current or nil
                end,
                ResolveImmediateZombieThreat = function()
                    return threatActive and enemy or nil
                end,
            },
            Perception = {
                IsActualZombieTarget = function(value)
                    return value and value.kind == "zombie"
                end,
            },
            BehaviorCompanion = {
                Internal = {
                    ResolveThreatTarget = function()
                        return threatActive and enemy or nil
                    end,
                    EngageResolvedTarget = function()
                        return true
                    end,
                },
            },
            CombatEngagement = {
                Tick = function()
                    combatTicks = combatTicks + 1
                    return true
                end,
            },
            SpatialIndex = {
                QueryZombies = function() return {} end,
                QueryNPCs = function() return {} end,
                FindPlayerByUsername = function(username)
                    return username == "Tester" and player or nil
                end,
            },
            Relationships = {},
            PlayerCharacters = {
                GetEntityKey = function() return "player:Tester" end,
            },
            Conversation = {},
            Travel = {
                Service = {
                    Get = function(targetRecord) return targetRecord.travel end,
                    WorldHour = function() return 10 end,
                    Advance = function() return true end,
                    TickLive = function()
                        return {
                            x = 20,
                            y = 0,
                            z = 0,
                            mode = "walk",
                            stopDistance = 0.7,
                        }, "en_route"
                    end,
                },
            },
        }

        local definitions = PNC.AnimationScenes.definitions
        local registered = PNC.AnimationScenes.Register
        local getDefinition = PNC.AnimationScenes.Get
        local requestScene = PNC.AnimationScenes.Request
        local stopScene = PNC.AnimationScenes.Stop
        local interruptScene = PNC.AnimationScenes.Interrupt
        PNC.AnimationScenes.Register = function(id, definition)
            return registered(PNC.AnimationScenes, id, definition)
        end
        PNC.AnimationScenes.Get = function(id)
            return getDefinition(PNC.AnimationScenes, id)
        end
        PNC.AnimationScenes.Request = function(targetRecord, body, id, options)
            return requestScene(PNC.AnimationScenes, targetRecord, body, id, options)
        end
        PNC.AnimationScenes.Stop = function(targetRecord, body, reason)
            return stopScene(PNC.AnimationScenes, targetRecord, body, reason)
        end
        PNC.AnimationScenes.Interrupt = function(targetRecord, body, reason)
            return interruptScene(targetRecord, body, reason)
        end

        isClient = function() return false end
        getTimeInMillis = function() return now end
        PsychopatzCore = {
            Conversation = {
                Settings = {
                    Get = function(_, _, fallback) return fallback end,
                },
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Conversation/PNC_ConversationScene.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/PNC_Behavior_Combat.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/PNC_ConversationSafety.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/PNC_Behavior_Travel.lua"
        )

        local Scene = PNC.ConversationScene
        local ThreatGuard = PNC.BehaviorThreatGuard
        local Safety = PNC.Conversation.Safety

        local spec = {
            npcID = record.id,
            character = zombie,
            context = {
                player = player,
                entry = { id = record.id, record = record, zombie = zombie },
            },
        }

        local started, lease = Scene.Begin(
            record,
            zombie,
            player,
            "conversation-1",
            { maximumDistance = 5.5, dangerRadius = 6 }
        )
        T.truthy(started, "travel conversation did not begin")
        T.equal(lease.travelHold, true, "travel conversation did not mark its hold")
        T.equal(record.orderSpec.kind, "travel", "conversation replaced travel order")
        T.equal(record.travel.destination.x, 20, "travel destination was lost")

        local threatContext = ThreatGuard.Internal.ResolveContext(record)
        T.truthy(threatContext, "travel conversation did not create threat context")
        T.equal(threatContext.source, "conversation",
            "travel conversation used the wrong threat source")
        T.equal(threatContext.ownerKind, "travel",
            "travel conversation used the wrong threat owner")

        record.runtime.target = enemy
        T.falsy(Scene.Pump(record, zombie, now),
            "travel conversation ended when danger appeared")
        T.truthy(record.runtime.conversationLease,
            "travel conversation lease was lost during danger")
        now = 1200
        local heartbeat, heartbeatLease = Scene.Begin(
            record,
            zombie,
            player,
            "conversation-1",
            { maximumDistance = 5.5, dangerRadius = 6 }
        )
        T.truthy(heartbeat, "travel conversation heartbeat was blocked by danger")
        T.truthy(heartbeatLease.expiresAt > now,
            "travel conversation heartbeat did not renew its lease")

        T.truthy(ThreatGuard.Tick(record, zombie, now),
            "travel conversation did not enter ThreatGuard")
        T.equal(record.activeBehavior, "CombatGuard:engaged",
            "travel conversation did not enter combat guard")

        local combatResult = PNC.BehaviorCombat.TickEngage(record, zombie, enemy)
        T.truthy(combatResult, "conversation scene blocked defensive combat")
        T.equal(combatTicks, 1, "defensive combat did not reach the engagement layer")
        T.equal(sceneInterrupts, 0,
            "travel conversation scene was interrupted by defensive combat")

        threatActive = false
        now = 1300
        T.truthy(ThreatGuard.Tick(record, zombie, now),
            "ThreatGuard did not retain its release grace")
        now = 2100
        T.falsy(ThreatGuard.Tick(record, zombie, now),
            "ThreatGuard did not release after danger cleared")
        T.truthy(record.runtime.conversationLease,
            "conversation lease was lost after danger cleared")
        T.truthy(record.runtime.animationScene,
            "conversation hold scene was not restored after danger cleared")

        record.runtime.target = enemy
        local travelSafety = Safety.Check(spec)
        T.falsy(travelSafety,
            "client conversation safety still closed travel dialogue on danger")

        Scene.End(record, zombie, "conversation-1", "test_close", { player = player })
        T.falsy(record.runtime.conversationLease,
            "conversation close did not release the lease")
        T.falsy(record.runtime.animationScene,
            "conversation close did not release the hold scene")
        T.equal(record.orderSpec.kind, "travel",
            "conversation close changed the travel order")
        T.equal(record.travel.destination.x, 20,
            "conversation close changed the travel destination")
        T.truthy(PNC.BehaviorTravel.Tick(record, zombie),
            "travel behavior did not resume after conversation close")
        T.equal(travelMoves, 1,
            "travel behavior did not issue movement after conversation close")

        record.orderSpec.kind = "guard"
        record.travel = nil
        record.runtime.target = enemy
        local ordinarySafety = Safety.Check(spec)
        T.equal(ordinarySafety, "danger",
            "ordinary conversation danger policy was changed")
    end)

    T.test("u5_dialogue_director", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "common_lua" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common" },
        })

        local now = 100000
        Events = {
            OnGameBoot = { Add = function() end },
            OnInitGlobalModData = { Add = function() end },
            EveryTenMinutes = { Add = function() end },
            OnTick = { Add = function() end },
            OnWorldSound = { Add = function() end },
        }
        getText = function(key) return key end

        require "PsychopatzCore/Composition/PC_SharedComposition"
        local Social = require "PsychopatzCore/Actors/PsychopatzSocial"
        local okShock, shockFacade = PsychopatzCore.Require("core.shocking_events", "u5_smoke")
        local ShockBus = (okShock and type(shockFacade) == "table" and shockFacade)
            or PsychopatzCore.ShockingEventBus
        T.truthy(ShockBus and type(ShockBus.Emit) == "function",
            "ShockingEventBus capability loads cleanly")
        ShockBus.Reset()

        local seq = 0
        local records = {}
        local cancelledTaskCount = 0

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                GenerateID = function(prefix)
                    seq = seq + 1
                    return tostring(prefix or "id") .. "-" .. tostring(seq)
                end,
                DeepCopy = function(v)
                    if type(v) ~= "table" then return v end
                    local out = {}
                    for k, val in pairs(v) do
                        if type(val) == "table" then
                            local sub = {}
                            for sk, sv in pairs(val) do sub[sk] = sv end
                            out[k] = sub
                        else
                            out[k] = val
                        end
                    end
                    return out
                end,
                LogWarn = function() end,
                LogInfo = function() end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                DOMAIN_DELTA_PROTOCOL = 1,
                ORDER_CAMP = "camp",
                ORDER_ROAM = "roam",
                ORDER_GUARD = "guard",
                ORDER_FOLLOW = "follow",
                BODY_TAG_VERSION = 1,
            },
            Registry = {
                Data = records,
                Get = function(id) return records[tostring(id or "")] end,
            },
            SpatialIndex = {
                QueryNPCs = function(x, y, r)
                    local out = {}
                    local r2 = (r or 16) * (r or 16)
                    for _, rec in pairs(records) do
                        if rec.alive ~= false and rec.x ~= nil and rec.y ~= nil then
                            local dx = rec.x - x
                            local dy = rec.y - y
                            if dx * dx + dy * dy <= r2 then
                                out[#out + 1] = rec
                            end
                        end
                    end
                    table.sort(out, function(a, b) return tostring(a.id) < tostring(b.id) end)
                    return out
                end,
            },
            TaskPriority = {
                BANDS = {
                    HARD_EMERGENCY = 1,
                    CRITICAL_NEED = 2,
                    FORCED_ORDER = 3,
                    NORMAL_NEED = 4,
                    HIGH_WORK = 5,
                    NORMAL_WORK = 6,
                    OPTIONAL = 7,
                    IDLE = 8,
                },
                RANK = {
                    HARD_EMERGENCY = 1,
                    CRITICAL_NEED = 2,
                    FORCED_ORDER = 3,
                    NORMAL_NEED = 4,
                    HIGH_WORK = 5,
                    NORMAL_WORK = 6,
                    OPTIONAL = 7,
                    IDLE = 8,
                },
            },
            TaskLeaseService = {
                ByNPC = {},
                ForNPC = function(id) return PNC.TaskLeaseService.ByNPC[tostring(id or "")] end,
                CancelForNPC = function()
                    cancelledTaskCount = cancelledTaskCount + 1
                    return true
                end,
                Count = function()
                    local c = 0
                    for _ in pairs(PNC.TaskLeaseService.ByNPC) do c = c + 1 end
                    return c
                end,
            },
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
            Performance = {
                SafeCall = function(_, fn, ...)
                    return true, fn(...)
                end,
            },
        }

        -- Load Tasking Claims + Core + Events + Queries, SecondaryChannel, ReactionPolicy, AgitationService
        PNC.Tasking = {
            Commands = {},
            Queries = {},
            Events = {},
            Inbox = {},
            Providers = {},
            Executors = {},
            Internal = {},
            Dirty = { queue = {}, byNPC = {}, head = 1, tail = 0, pendingCount = 0 },
            Diagnostics = {
                byNPC = {},
                counters = {
                    reevaluations = 0,
                    candidates = 0,
                    preemptions = 0,
                    facilityLookups = 0,
                    executorTicks = 0,
                    callbackFailures = 0,
                    eventEmits = 0,
                },
                recentFailures = {},
                recentEvents = {},
            },
        }
        local Claims = require "PNC/Tasking/PNC_Tasking_Claims"
        require "PNC/Tasking/Tasking/PNC_Tasking_Core"
        require "PNC/Tasking/Tasking/PNC_Tasking_EventInbox"
        require "PNC/Tasking/Tasking/PNC_Tasking_Queries"
        require "PNC/ReactionPolicy/Registry"
        require "PNC/Core/Visuals/PNC_SecondaryChannel"
        require "PNC/Agitation/PNC_AgitationService"

        -- 1. Verify single-artifact ConvoEngine Registry + compact DIRECTOR_INDEX
        local ConversationRegistry = require "PNC/ConvoEngine/Registry"
        local Catalog = require "PNC/ConvoEngine/Interaction/Catalog"
        T.equal(#Catalog.Behaviors.List(), 30,
            "single-artifact ConvoEngine loads all 30 canonical behaviors")
        T.equal(#Catalog.Beats.List(), 3,
            "single-artifact ConvoEngine loads all 3 canonical beats")
        T.truthy(type(ConversationRegistry.DIRECTOR_INDEX) == "table"
            and type(ConversationRegistry.DIRECTOR_INDEX.byStimulus) == "table"
            and type(ConversationRegistry.DIRECTOR_INDEX.entries) == "table",
            "ConvoEngine Registry exposes compiled compact DIRECTOR_INDEX")
        local warnIndex = ConversationRegistry.DIRECTOR_INDEX.entries["behavior.warn"]
        T.truthy(warnIndex and warnIndex.act == "WARN",
            "DIRECTOR_INDEX entry carries act metadata")
        T.equal(warnIndex.payload, nil,
            "DIRECTOR_INDEX does NOT duplicate semantic body payload")
        T.equal(warnIndex.when, nil,
            "DIRECTOR_INDEX does NOT duplicate predicate AST")

        -- Load U5b services
        local SocialWitness = require "PNC/Social/PNC_SocialWitnessService"
        local JointLease = require "PNC/ConvoEngine/Social/PNC_JointSceneLeaseService"
        local DialogueDirector = require "PNC/ConvoEngine/Social/PNC_DialogueMicroBeatDirector"
        local StreetInteraction = require "PNC/ConvoEngine/Social/PNC_StreetInteractionService"
        local CoPresence = require "PNC/Tasking/Autonomy/PNC_CoPresenceService"
        local DebugRows = require "PNC/UI/Colonist/PNC_ColonistDebugRows"

        local alice = { id = "npc_alice", alive = true, x = 10, y = 10, z = 0, runtime = {}, social = Social.NewState() }
        local bob = { id = "npc_bob", alive = true, x = 12, y = 10, z = 0, runtime = {}, social = Social.NewState() }
        local carol = { id = "npc_carol", alive = true, x = 14, y = 10, z = 0, runtime = {}, social = Social.NewState() }
        local blockedObs = { id = "npc_blocked", alive = true, x = 24, y = 10, z = 0, runtime = {}, social = Social.NewState() }
        local distantObs = { id = "npc_distant", alive = true, x = 80, y = 80, z = 0, runtime = {}, social = Social.NewState() }
        records[alice.id] = alice
        records[bob.id] = bob
        records[carol.id] = carol
        records[blockedObs.id] = blockedObs
        records[distantObs.id] = distantObs

        -- 2. JointSceneLease: atomic 2-4 participants, partial failure rollback, SecondaryChannel without task cancellation, combat preemption
        PNC.TaskLeaseService.ByNPC[alice.id] = { leaseId = "work:1", npcId = alice.id, precedence = "NORMAL_WORK", sourceDomain = "work", revision = 1 }
        local busyOk, busyErr = JointLease.Acquire({
            participants = { alice, bob },
            speakerId = alice.id,
            responderId = bob.id,
        }, now)
        T.truthy(busyOk, "JointSceneLease acquires cleanly for idle/normal-work NPCs")
        T.equal(cancelledTaskCount, 0,
            "JointSceneLease + SecondaryChannel never cancel active TaskLeaseService task leases")
        T.equal(alice.runtime.secondaryChannel.posture, "conversing",
            "JointSceneLease sets conversing posture via SecondaryChannel")
        T.equal(bob.runtime.secondaryChannel.secondaryState, "listening",
            "Responder enters non-interrupting listening SecondaryState")
        T.truthy(Claims.Get("joint_scene:npc:" .. alice.id) ~= nil,
            "JointSceneLease registers claim in PNC.Tasking.Claims")

        -- Partial failure rollback when carol + already-leased alice attempted together
        local rollbackOk, rollbackReason = JointLease.Acquire({
            participants = { carol, alice },
            speakerId = carol.id,
            responderId = alice.id,
        }, now)
        T.falsy(rollbackOk, "JointSceneLease rejects partial busy participant")
        T.equal(rollbackReason, "JOINT_SCENE_PARTICIPANT_BUSY",
            "Partial failure returns BUSY reason before leaking claims")
        T.equal(Claims.Get("joint_scene:npc:" .. carol.id), nil,
            "Atomic rollback leaves zero leaked claims on uninvolved participant")

        -- Emergency combat preemption aborts active JointSceneLease
        PNC.TaskLeaseService.ByNPC[bob.id] = { leaseId = "combat:1", npcId = bob.id, precedence = "HARD_EMERGENCY", sourceDomain = "combat", revision = 1 }
        PNC.Tasking.Events.Emit("TASK_LEASE_CREATED", {
            npcId = bob.id,
            entityId = "combat:1",
            source = "TaskLeaseService",
            payload = { taskId = "combat:1", sourceDomain = "combat", precedence = "HARD_EMERGENCY" },
        }, { enqueue = false })
        T.equal(JointLease.GetForNPC(alice.id), nil,
            "HARD_EMERGENCY TASK_LEASE_CREATED auto-aborts active JointSceneLease")
        T.equal(Claims.Get("joint_scene:npc:" .. alice.id), nil,
            "Aborted JointSceneLease releases all claims")
        PNC.TaskLeaseService.ByNPC[bob.id] = nil

        -- 3. 5-stage Micro-Beat Director lifecycle + wait timeout + ephemeral tension discard + hearsay on close
        DialogueDirector.Reset()
        JointLease.Reset()
        local startedOk, scene = DialogueDirector.StartScene({
            act = "GREET",
            speakerId = alice.id,
            responderId = bob.id,
            participants = { alice, bob, carol },
            firstContact = true,
            maxTurns = 4,
            waitTimeoutMs = 5000,
        }, now)
        T.truthy(startedOk, "MicroBeatDirector StartScene succeeds with 3 NPCs")
        T.equal(scene.stage, "wait_with_timeout",
            "Director reaches wait_with_timeout after transition_in -> body -> local_or_global_mixin")
        T.equal(scene.llmCalls, 0, "DialogueDirector executes with zero LLM calls")
        T.equal(scene.stageHistory[1], "transition_in")
        T.equal(scene.stageHistory[2], "body")
        T.equal(scene.stageHistory[3], "local_or_global_mixin")
        T.equal(scene.stageHistory[4], "wait_with_timeout")

        -- 4. Non-fatal global mix-in interleaves and resumes cleanly
        now = now + 1000
        local mixOk, mixRes = DialogueDirector.InjectGlobalMixin(scene.sceneId, {
            mixinType = "bystander_bark",
            severity = "low",
            tensionDelta = 15,
            barkId = "bark.whisper_check",
        }, now)
        T.truthy(mixOk and mixRes.action == "interleaved",
            "Non-fatal global mix-in interleaves without aborting beat")
        T.equal(scene.stage, "wait_with_timeout",
            "Scene resumes wait_with_timeout cleanly after non-fatal mix-in")

        -- Wait timeout closes scene cleanly & discards ephemeral tension
        now = now + 6000
        local closedCount = DialogueDirector.SweepTimeouts(now)
        T.equal(closedCount, 1, "SweepTimeouts closes expired waiting micro-beat scene")
        T.equal(DialogueDirector.GetScene(scene.sceneId), nil,
            "Closed scene removes ephemeral state from ActiveScenes")
        local aliceTel = DialogueDirector.GetActorTelemetry(alice.id)
        T.truthy(aliceTel and aliceTel.closed == true and aliceTel.tension == nil,
            "Ephemeral local tension is discarded after transition_out")

        -- Fatal HARD_EMERGENCY shocking event via PsychopatzShockingEventBus auto-aborts active JointScene
        now = now + 1000
        local ok2, scene2 = DialogueDirector.StartScene({
            act = "GREET",
            speakerId = alice.id,
            responderId = bob.id,
            participants = { alice, bob },
            maxTurns = 4,
        }, now)
        T.truthy(ok2 and DialogueDirector.GetScene(scene2.sceneId) ~= nil,
            "Second scene active before shocking event")
        ShockBus.Emit({
            eventType = "shock.gunshot",
            x = alice.x,
            y = alice.y,
            z = 0,
            radius = 20,
            severity = "high",
            band = "HARD_EMERGENCY",
            sourceId = "raider_1",
            targetId = alice.id,
        }, now)
        T.equal(DialogueDirector.GetScene(scene2.sceneId), nil,
            "ShockingEventBus HARD_EMERGENCY gunshot cleanly aborts active JointScene")
        T.equal(JointLease.GetForNPC(alice.id), nil,
            "ShockingEventBus abort releases JointSceneLease")

        -- 5. RDR2 Street Interaction: GREET -> ANTAGONIZE -> DEFUSE (zero LLM calls)
        DialogueDirector.Reset()
        JointLease.Reset()
        PNC.AgitationService.Clear(bob.id)
        local playerObj = { id = "player_main", isPlayer = true, x = 11, y = 10, z = 0 }

        local greetOk, greetRes = StreetInteraction.HandleStreetAct(playerObj, bob, "GREET", {
            at = now,
            firstContact = true,
            witnessCandidates = { bob, carol, blockedObs, distantObs },
            losCheck = function(obs) return obs.id ~= blockedObs.id end,
        })
        T.truthy(greetOk and greetRes.llmCalls == 0, "Street GREET succeeds with zero LLM calls")
        T.equal(greetRes.beatId, "beat.suspicious_first_contact",
            "First-contact street GREET selects beat.suspicious_first_contact")

        now = now + 2000
        local antOk, antRes = StreetInteraction.HandleStreetAct(playerObj, bob, "ANTAGONIZE", {
            at = now,
            witnessCandidates = { bob, carol, blockedObs, distantObs },
            losCheck = function(obs) return obs.id ~= blockedObs.id end,
        })
        T.truthy(antOk and antRes.llmCalls == 0, "Street ANTAGONIZE succeeds with zero LLM calls")
        T.equal(antRes.beatId, "beat.argument_escalation",
            "Street ANTAGONIZE transitions to beat.argument_escalation")
        T.truthy(antRes.agitation and antRes.agitation.score >= 20,
            "Street ANTAGONIZE raises AgitationService score")

        now = now + 2000
        local defOk, defRes = StreetInteraction.HandleStreetAct(playerObj, bob, "DEFUSE", {
            at = now,
            witnessCandidates = { bob, carol, blockedObs, distantObs },
            losCheck = function(obs) return obs.id ~= blockedObs.id end,
        })
        T.truthy(defOk and defRes.llmCalls == 0, "Street DEFUSE succeeds with zero LLM calls")
        T.equal(defRes.beatId, "beat.reconciliation",
            "Street DEFUSE selects beat.reconciliation")

        -- 6. Witness-only PsychopatzSocial memory + hearsay spread (unobserved NPCs NEVER leak memories)
        T.truthy(#(bob.social.memoryBank or {}) >= 1,
            "Direct target NPC recorded witnessed street memories")
        T.truthy(#(carol.social.memoryBank or {}) >= 1,
            "In-range bystander NPC recorded witnessed street memories")
        T.equal(#(blockedObs.social.memoryBank or {}), 0,
            "Out-of-hearing + LOS-blocked NPC recorded ZERO social memories")
        T.equal(#(distantObs.social.memoryBank or {}), 0,
            "Out-of-range distant NPC recorded ZERO social memories")

        -- Bounded 1-hop hearsay spread between carol (witness) and isolated distantObs (when conversing later)
        local hearsay1 = SocialWitness.PropagateHearsay(carol, distantObs, { at = now + 5000 })
        T.truthy(hearsay1 and hearsay1.ok == true and hearsay1.propagated == true,
            "Co-presence/dialogue close propagates 1 shareable memory as hearsay")
        T.equal(hearsay1.hopCount, 1, "Hearsay sets hopCount = 1")
        local hearsayMem = distantObs.social.memoryBank[1]
        T.equal(hearsayMem.sourceMode, "hearsay", "Propagated memory marked sourceMode = hearsay")

        -- Prevent duplicate bounce-back of same baseEventId when target already holds all shareable events from speaker
        local dedupCountBefore = #(carol.social.memoryBank or {})
        local hearsayDup = SocialWitness.PropagateHearsay(distantObs, carol, { at = now + 6000 })
        T.falsy(hearsayDup.propagated, "Hearsay propagation does not bounce already-recorded baseEventId back")
        T.equal(#(carol.social.memoryBank or {}), dedupCountBefore,
            "Listener memoryBank count unchanged on bounce-back check")

        -- Closing active scene checks Debug GUI telemetry & ColonistDebugRows
        local brain = PNC.Tasking.Queries.BuildBrain(bob.id)
        T.truthy(brain and type(brain.dialogueDirector) == "table",
            "Tasking BuildBrain exposes dialogueDirector telemetry")
        local rows = DebugRows.Build({ id = bob.id, taskBrain = brain }, { provisionStorage = {} })
        local foundDialogueRow = false
        for i = 1, #rows do
            if rows[i].key == "debug_ai_dialogue_director" then
                foundDialogueRow = true
                break
            end
        end
        T.truthy(foundDialogueRow, "ColonistDebugRows renders Dialogue Director debug row")

        -- 7. CoPresenceService connects cleanly to SceneAdopters if present
        local submittedSocial = 0
        PNC.ConvoEngine.InteractionSceneAdopters = {
            SubmitSocial = function()
                submittedSocial = submittedSocial + 1
                return true, "ok"
            end,
        }
        CoPresence.Reset()
        local cpOk, cpReason = CoPresence.TryTriggerForNPC(alice, now + 10000, {
            situationId = "situation.camp_chat",
            peers = { carol },
        })
        T.truthy(type(cpOk) == "boolean" and cpReason ~= nil, "CoPresenceService executes without error with SceneAdopters wired")
    end)

    T.test("voice_gateway", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = { Conversation = {} }
        PNC = {
            Registry = {
                GetLiveZombie = function() return {
                    isFemale = function() return true end,
                    getModData = function() return { PNC_UUID = "npc-one" } end,
                } end,
                Get = function() return { id = "npc-one" } end,
            },
            Network = {
                ClientState = {
                    snapshots = {
                        ["snapshot-only"] = {
                            id = "snapshot-only",
                            identitySeed = 17,
                            isFemale = true,
                        },
                    },
                },
            },
        }
        local packets = {}
        PsychopatzCore.Bridge = {
            lifecycle = "READY",
            RegisterPacketChannel = function() return true end,
            SetPacketSnapshot = function() return true end,
            PublishPacket = function(namespace, channel, packet)
                packets[#packets + 1] = { namespace = namespace, channel = channel, packet = packet }
                return true, #packets
            end,
            RegisterCommand = function() return true end,
        }
        PsychopatzCore.Audio = {
            IsPlayerSpeechEnabled = function() return false end,
        }
        getTimeInMillis = function() return 2000 end
        getGameTime = function()
            return { getWorldAgeHours = function() return 72 end }
        end

        T.load("PsychopatzCore", "common", "PsychopatzCore/Events/PC_EventBus.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/Voice/PsychopatzVoiceGateway.lua")
        T.load("ProjectHoomans", "client", "PNC/Integrations/PNC_VoiceGateway.lua")

        local Message = PsychopatzCore.Conversation.Message
        Message.Publish(Message.New({
            saveUUID = "voice-save",
            conversationID = "voice-conversation",
            sequence = 1,
            speaker = "npc",
            speakerID = "npc-one",
            speakerName = "One",
            speakerKind = "npc",
            npcUUID = "npc-one",
            text = "Hello there.",
            worldAgeHours = 72,
            presentationState = {
                speech = {
                    effect_profile = "walkie-talkie",
                    environment = "water",
                    intensity = 0.75,
                },
            },
        }))

        T.equal(#packets, 1, "Hoomans adapter publishes NPC voice packet")
        T.equal(packets[1].packet.voice_binding.npc_uuid, "npc-one", "adapter binds NPC")
        T.equal(packets[1].packet.voice_binding.slot, "VoiceFemale:0", "adapter uses NPC profile")
        T.equal(packets[1].packet.speech.effect_profile, "walkie-talkie",
            "adapter forwards the requested audio effect")
        T.equal(packets[1].packet.speech.environment, "water",
            "adapter forwards the requested audio environment")
        T.equal(packets[1].packet.speech.intensity, 0.75,
            "adapter forwards the requested audio intensity")

        local player = {
            isFemale = function() return true end,
            getUsername = function() return "player-one" end,
            getDescriptor = function()
                return {
                    isFemale = function() return true end,
                    getVoicePrefix = function() return "VoiceFemale" end,
                    getVoiceType = function() return 2 end,
                    getVoicePitch = function() return 7.4 end,
                }
            end,
        }
        getSpecificPlayer = function() return player end

        Message.Publish(Message.New({
            saveUUID = "voice-save",
            conversationID = "voice-conversation",
            sequence = 2,
            speaker = "player",
            speakerID = "unbound",
            speakerName = "Player One",
            speakerKind = "player",
            playerUUID = "unbound",
            npcUUID = "npc-one",
            text = "I will speak now.",
            worldAgeHours = 72,
        }))
        T.equal(#packets, 1, "player speech remains disabled by default")

        PsychopatzCore.Audio.IsPlayerSpeechEnabled = function() return true end
        Message.Publish(Message.New({
            saveUUID = "voice-save",
            conversationID = "voice-conversation",
            sequence = 3,
            speaker = "player",
            speakerID = "unbound",
            speakerName = "Player One",
            speakerKind = "player",
            playerUUID = "unbound",
            npcUUID = "npc-one",
            text = "I will speak now.",
            worldAgeHours = 72,
        }))
        T.equal(#packets, 2, "enabled player speech publishes a voice packet")
        T.equal(packets[2].packet.speaker_kind, "player", "player kind is preserved")
        T.equal(packets[2].packet.speaker_id, "player-one", "player identity is preserved")
        T.equal(packets[2].packet.voice_binding.speaker_kind, "player", "player binding kind is preserved")
        T.equal(packets[2].packet.voice_binding.player_uuid, "player-one", "player binding identity is preserved")
        T.equal(packets[2].packet.voice_binding.slot, "VoiceFemale:2", "player descriptor selects voice slot")
        T.equal(packets[2].packet.voice_binding.pitch, 7, "player descriptor pitch is rounded safely")

        Message.Publish(Message.New({
            saveUUID = "voice-save",
            conversationID = "voice-conversation-snapshot",
            sequence = 1,
            speaker = "npc",
            speakerID = "snapshot-only",
            speakerName = "Snapshot Only",
            speakerKind = "npc",
            npcUUID = "snapshot-only",
            text = "I am still loading.",
            worldAgeHours = 72,
        }))
        T.equal(#packets, 3, "snapshot-only MP NPC publishes a voice packet")
        T.equal(packets[3].packet.voice_binding.npc_uuid, "snapshot-only",
            "snapshot-only NPC binding preserves identity")
    end)

    T.test("weather_thunder_exposure_beats", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
        })

        PNC = { Core = { Now = function() return 100000 end } }
        MoodleType = {
            WET = "WET",
            HYPOTHERMIA = "HYPOTHERMIA",
            HYPERTHERMIA = "HYPERTHERMIA",
            WINDCHILL = "WINDCHILL",
            HAS_A_COLD = "HAS_A_COLD",
        }
        CharacterStat = { WETNESS = "WETNESS" }

        local state = {
            isRaining = true,
            rainIntensity = 0.55,
            fogIntensity = 0,
            isSnowing = false,
            snowIntensity = 0,
            windIntensity = 0.2,
            windKph = 12,
            temp = 14,
            isThunder = false,
            isBlizzard = false,
            isTropical = false,
            isOutside = true,
            wetLevel = 3,
            wetness = 78,
            hypoLevel = 0,
            hyperLevel = 0,
            windchillLevel = 0,
            coldMoodleLevel = 0,
            hasCold = false,
        }

        function getClimateManager()
            return {
                isRaining = function() return state.isRaining end,
                getRainIntensity = function() return state.rainIntensity end,
                getFogIntensity = function() return state.fogIntensity end,
                isSnowing = function() return state.isSnowing end,
                getSnowIntensity = function() return state.snowIntensity end,
                getWindIntensity = function() return state.windIntensity end,
                getWindspeedKph = function() return state.windKph end,
                getTemperature = function() return state.temp end,
                getIsThunderStorming = function() return state.isThunder end,
                getWeatherPeriod = function()
                    return {
                        isRunning = function() return state.isBlizzard or state.isTropical or state.isThunder end,
                        isBlizzard = function() return state.isBlizzard end,
                        isTropicalStorm = function() return state.isTropical end,
                        isThunderStorm = function() return state.isThunder end,
                    }
                end,
            }
        end

        function getPlayer()
            return {
                getX = function() return 100 end,
                getY = function() return 100 end,
                getZ = function() return 0 end,
                isOutside = function() return state.isOutside end,
                getMoodles = function()
                    return {
                        getMoodleLevel = function(_, mt)
                            if mt == MoodleType.WET then return state.wetLevel end
                            if mt == MoodleType.HYPOTHERMIA then return state.hypoLevel end
                            if mt == MoodleType.HYPERTHERMIA then return state.hyperLevel end
                            if mt == MoodleType.WINDCHILL then return state.windchillLevel end
                            if mt == MoodleType.HAS_A_COLD then return state.coldMoodleLevel end
                            return 0
                        end,
                    }
                end,
                getStats = function()
                    return {
                        get = function(_, cs)
                            if cs == CharacterStat.WETNESS then return state.wetness end
                            return 0
                        end,
                    }
                end,
                getBodyDamage = function()
                    return { isHasACold = function() return state.hasCold end }
                end,
            }
        end

        -- Load ConvoDSL + new weather/exposure .convo files directly
        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local ConvoDSL = require "PNC/ConvoEngine/ConvoDSL/ConvoDSL"
        local convoFiles = {
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_weather_rain.convo",
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_weather_thunder.convo",
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_weather_conditions.convo",
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_exposure_suggest.convo",
        }
        for _, path in ipairs(convoFiles) do
            local fh = assert(io.open(path, "r"), "convo file exists: " .. path)
            local text = fh:read("*a")
            fh:close()
            local script, err = ConvoDSL.ParseText(text, path, "EN")
            T.equal(err, nil, "parse clean: " .. path)
            ConvoDSL.ApplyScripts({ script }, "EN")
        end

        -- 1. Verify all new weather, thunder, and exposure pools resolve cleanly
        local checks = {
            { "semantic.world.weather.thunder", "thunder_strike_open" },
            { "semantic.world.weather.thunder", "thunder_rumble_open" },
            { "semantic.world.weather.rain", "weather_storm_open" },
            { "semantic.world.weather.snow", "weather_blizzard_open" },
            { "semantic.world.weather.fog", "weather_fog_open" },
            { "semantic.world.weather.wind", "weather_wind_open" },
            { "semantic.world.weather.temperature", "weather_heat_open" },
            { "semantic.world.exposure.suggest", "soaking_wet_rain_open" },
            { "semantic.world.exposure.suggest", "freezing_exposure_open" },
            { "semantic.world.exposure.suggest", "overheating_exposure_open" },
            { "semantic.world.exposure.suggest", "catching_cold_open" },
        }
        for _, c in ipairs(checks) do
            local sel = Catalog.Select(c[1], { npcID = "npc1", combatReactionRole = c[2] }, "s1")
            T.truthy(sel ~= nil and type(sel.fallback) == "string" and #sel.fallback > 0,
                "resolved " .. c[1] .. " role=" .. c[2])
        end

        -- 2. Verify BeatContext weather + exposure detection
        local BC = require "PNC/ConvoEngine/PNC_SemanticBeatContext"
        local wRain = BC.GetWorldWeather(100000, true)
        T.equal(wRain.weather, "rain", "rain classified")
        T.equal(wRain.isHarshWeather, true, "rain is harsh weather")

        local exp = BC.GetPlayerExposure(nil, 100000, true)
        T.equal(exp.isOutside, true, "player outside detected")
        T.equal(exp.isSoakingWet, true, "soaking wet detected from wetLevel=3/wetness=78")

        -- 3. Verify Beats.CheckWeatherAndExposure + Beats.OnThunderEvent + upgraded AuditLog
        local Beats = require "PNC/ConvoEngine/PNC_SemanticDialogueBeats"
        local emittedEvents = {}
        local origEmitGroups = Beats.EmitForNearbyGroups
        Beats.EmitForNearbyGroups = function(eventName, payload)
            emittedEvents[#emittedEvents + 1] = { eventName = eventName, payload = payload }
            return true, "ok", 1
        end

        local auditEvents = {}
        PNC.PerformanceScalingDiagnostics = {
            BeatsAuditEnabled = true,
            LogBeatsAudit = function(ev, fields)
                auditEvents[ev] = fields
                return true
            end,
        }

        -- Loaded into already-raining world while outside and soaking wet -> fires soaking_wet_rain!
        Beats.ResetRuntime()
        local okExp = Beats.CheckWeatherAndExposure(200000)
        T.equal(okExp, true, "exposure beat emits when soaking wet outside even without rain transition")
        T.equal(emittedEvents[#emittedEvents].eventName, "environment.player_exposure", "emits player_exposure")
        T.equal(emittedEvents[#emittedEvents].payload.condition, "soaking_wet_rain", "condition is soaking_wet_rain")

        -- Indoors does not emit exposure beat
        state.isOutside = false
        local okIndoors = Beats.CheckWeatherAndExposure(500000)
        T.equal(okIndoors, false, "indoors suppresses outdoor exposure beat")

        -- Close thunder strike emits startled thunder beat, then respects cooldown
        local okThunder = Beats.OnThunderEvent(350, 400, true, true, false, 600000)
        T.equal(okThunder, true, "close thunder strike emits beat")
        T.equal(emittedEvents[#emittedEvents].eventName, "environment.thunder_event", "emits thunder_event")
        T.equal(emittedEvents[#emittedEvents].payload.isStrike, true, "marked as strike")
        local okThunderCd = Beats.OnThunderEvent(350, 400, true, true, false, 610000)
        T.equal(okThunderCd, false, "thunder strike cooldown prevents spam")

        -- Audit snapshot emits upgraded snapshot + env_state + exposure_state
        Beats.LogAuditSnapshot("test", 620000)
        T.truthy(auditEvents.snapshot ~= nil, "audit snapshot logged")
        T.truthy(auditEvents.env_state ~= nil, "audit env_state logged")
        T.truthy(auditEvents.exposure_state ~= nil, "audit exposure_state logged")

        Beats.EmitForNearbyGroups = origEmitGroups
        print("pnc_weather_thunder_exposure_beats_smoke: ok")
    end)

    T.test("world_and_item_beats", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 20000
        local worldDays = 14.2
        local elecShutDay = 14
        local waterShutDay = 14
        local powerGridOn = true
        local tvTurnedOn = false
        local tvCanPower = true
        local tvChannelName = "Life and Living TV"
        local tvMediaTitle = "Woodcraft"
        local worldSquareObjects = {}
        local deliveredBarks = {}
        local worldSoundHandlers = {}
        local ambientSoundHandlers = {}
        local elecChangedHandlers = {}
        local deviceTextHandlers = {}

        isClient = function() return false end
        isServer = function() return true end
        getTimeInMillis = function() return nowMs end
        getTimestampMs = function() return nowMs end
        getCurrentSaveName = function() return "world-beats-smoke" end
        getText = function(k) return k end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return worldDays end,
                getWorldAgeHours = function() return worldDays * 24 end,
                getTimeOfDay = function() return 15 end,
            }
        end
        getClimateManager = function()
            return {
                isRaining = function() return false end,
                getRainIntensity = function() return 0 end,
                getFogIntensity = function() return 0 end,
                isSnowing = function() return false end,
                getTemperature = function() return 19 end,
            }
        end
        getSandboxOptions = function()
            return {
                doesPowerGridExist = function() return powerGridOn end,
                getElecShutModifier = function() return elecShutDay end,
                getWaterShutModifier = function() return waterShutDay end,
            }
        end
        getWorld = function()
            return {
                isHydroPowerOn = function() return powerGridOn end,
            }
        end
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    local key = tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
                    local objs = worldSquareObjects[key] or {}
                    return {
                        getRoom = function() return nil end,
                        getObjects = function()
                            return {
                                size = function() return #objs end,
                                get = function(_, idx) return objs[idx + 1] end,
                            }
                        end,
                    }
                end,
            }
        end
        ZomboidRadio = {
            getInstance = function()
                return {
                    getChannelName = function(_, ch)
                        return ch == 203 and tvChannelName or "Triple-N"
                    end,
                }
            end,
        }
        instanceof = function(obj, className)
            return type(obj) == "table" and obj._class == className
        end

        Events = {
            OnWorldSound = { Add = function(fn) worldSoundHandlers[#worldSoundHandlers + 1] = fn end },
            OnAmbientSound = { Add = function(fn) ambientSoundHandlers[#ambientSoundHandlers + 1] = fn end },
            OnElectricityChanged = { Add = function(fn) elecChangedHandlers[#elecChangedHandlers + 1] = fn end },
            OnDeviceText = { Add = function(fn) deviceTextHandlers[#deviceTextHandlers + 1] = fn end },
            OnTick = { Add = function() end },
            OnResetLua = { Add = function() end },
        }

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }

        local playerObj = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getUsername = function() return "Pat" end,
            getDisplayName = function() return "Pat" end,
            getDescriptor = function() return { getForename = function() return "Pat" end } end,
        }

        PNC = {
            Const = {
                ZOMBIE_TARGET_RADIUS = 16,
                ALLY_WARNING_RADIUS = 16,
                TACTICAL_CLASS_HOSTILE = "hostile",
                PRESENCE_LIVE = "live",
            },
            Core = {
                Now = function() return nowMs end,
                ForEachPlayer = function(cb) cb(playerObj) end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = (x2 or 0) - (x1 or 0), (y2 or 0) - (y1 or 0)
                    return dx * dx + dy * dy
                end,
            },
            EntityRef = { ForNPC = function(id) return "npc:" .. tostring(id) end },
            Factions = {
                GetFactionID = function(rec) return rec.factionID end,
                AreAllied = function(f1, f2) return f1 == f2 end,
            },
            Relationships = {
                AreNPCsEnemies = function(a, b) return a.tacticalClass ~= b.tacticalClass end,
            },
            SecondaryChannel = { RequestBark = function() end },
            PerceptionService = {
                GetProfile = function() return { id = "default", hearingRange = 36, tactical = false } end,
            },
            Perception = {
                CanSeeWorldObject = function() return true end,
                GetTeamKey = function(rec) return rec.factionID or "colonists" end,
                AreWarningAllies = function(a, b) return a.id ~= b.id end,
                GetActiveSkirmish = function() return nil end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(_, npcID, eventType, payload)
                    deliveredBarks[#deliveredBarks + 1] = {
                        npcID = tostring(npcID),
                        eventType = tostring(eventType),
                        ambientFlavor = payload and payload.ambientFlavor or nil,
                    }
                    return true
                end,
            },
        }

        local npcA = {
            id = "npc_beat_1", name = "Sammie", fullName = "Sammie Patz",
            tacticalClass = "friendly", factionID = "colonists",
            x = 10, y = 10, z = 0, alive = true, presenceState = "live", runtime = {},
        }
        local npcB = {
            id = "npc_beat_2", name = "Adrienne", fullName = "Adrienne Patz",
            tacticalClass = "friendly", factionID = "colonists",
            x = 11, y = 10, z = 0, alive = true, presenceState = "live", runtime = {},
        }
        local npcStore = { [npcA.id] = npcA, [npcB.id] = npcB }
        PNC.Registry = { Data = npcStore, Get = function(id) return npcStore[tostring(id)] end }
        PNC.SpatialIndex = {
            QueryNPCs = function() return { npcA, npcB } end,
        }

        T.load("PsychopatzCore", "common", "PsychopatzCore/Spatial/PsychopatzSpatialRelation.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load("ProjectHoomans", "common_lua", "PNC/ConvoEngine/Registry.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/SpeechRealization.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Social/Reaction.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Compatibility/PNC_Compatibility_API.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Compatibility/PNC_Compatibility_Targeting.lua")

        T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts.lua")
        local BC = T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticBeatContext.lua")
        local Beats = T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticDialogueBeats.lua")

        local function assertCleanLine(text, label)
            T.truthy(type(text) == "string" and text ~= "", label .. " non-empty")
            T.falsy(string.find(text, "{", 1, true), label .. " has no unexpanded brace tokens: " .. tostring(text))
            T.falsy(string.find(text, "%%s"), label .. " has no raw %s: " .. tostring(text))
        end

        local function resetArbiter()
            local banter = PNC.ConvoEngine and PNC.ConvoEngine.CombatBanterArbiter
            if banter and banter.ResetRuntime then banter.ResetRuntime() end
        end

        -- 1. House alarm beat + spatial dedupe across OnWorldSound & OnAmbientSound
        Beats.ResetRuntime()
        resetArbiter()
        T.equal(#worldSoundHandlers > 0 and #ambientSoundHandlers > 0, true, "house alarm registers sound hooks")
        worldSoundHandlers[1](12, 11, 0, 100, 100, { _class = "Alarm" })
        T.equal(#deliveredBarks, 1, "house alarm opening bark emits")
        T.truthy(string.find(tostring(deliveredBarks[1].ambientFlavor.speechEventID), "house_alarm_open", 1, true), "opening uses house_alarm_open")
        assertCleanLine(deliveredBarks[1].ambientFlavor.text, "house alarm open")

        -- Duplicate burglar2 sound in same bucket within 65s is deduped
        nowMs = nowMs + 1000
        ambientSoundHandlers[1]("burglar2", 14, 12)
        Beats.Pump(nowMs)
        T.equal(#deliveredBarks, 2, "only reply turn arrives after pump; overlapping burglar2 sound was deduped")
        T.truthy(string.find(tostring(deliveredBarks[2].ambientFlavor.speechEventID), "house_alarm_reply", 1, true), "reply uses house_alarm_reply")
        assertCleanLine(deliveredBarks[2].ambientFlavor.text, "house alarm reply")

        -- 2. Electricity & Water shutoff (that day)
        Beats.ResetRuntime()
        resetArbiter()
        deliveredBarks = {}
        nowMs = nowMs + 70000
        powerGridOn = false
        elecShutDay = 14
        waterShutDay = 99 -- test power shutoff first, then water shutoff cleanly
        BC.GetWorldUtilities(nowMs, true)
        T.equal(BC.GetWorldUtilities(nowMs).powerOutToday, true, "BeatContext detects powerOutToday")
        Beats.CheckUtilities(nowMs)
        T.equal(#deliveredBarks, 1, "power shutoff beat emits on shutoff day")
        T.truthy(string.find(tostring(deliveredBarks[1].ambientFlavor.speechEventID), "power_shutoff_open", 1, true), "power shutoff variant selected")
        assertCleanLine(deliveredBarks[1].ambientFlavor.text, "power shutoff line")

        -- Re-checking same day does not re-emit power shutoff
        nowMs = nowMs + 10000
        resetArbiter()
        Beats.CheckUtilities(nowMs)
        T.equal(#deliveredBarks, 1, "power shutoff dedupes for the rest of the day")

        -- Water shutoff on same day 14
        waterShutDay = 14
        BC.GetWorldUtilities(nowMs, true)
        T.equal(BC.GetWorldUtilities(nowMs).waterOutToday, true, "BeatContext detects waterOutToday")
        Beats.CheckUtilities(nowMs)
        T.equal(#deliveredBarks, 2, "water shutoff beat emits on shutoff day")
        T.truthy(string.find(tostring(deliveredBarks[2].ambientFlavor.speechEventID), "water_shutoff_open", 1, true), "water shutoff variant selected")
        assertCleanLine(deliveredBarks[2].ambientFlavor.text, "water shutoff line")

        nowMs = nowMs + 10000
        resetArbiter()
        Beats.CheckUtilities(nowMs)
        T.equal(#deliveredBarks, 2, "water shutoff dedupes for the rest of the day")

        -- 3. Television vicinity (power ON reminisce vs power OFF reaction) + Life & Living OnDeviceText
        local tvObj = {
            _class = "IsoTelevision",
            getX = function() return 11 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getDeviceData = function()
                return {
                    getIsTelevision = function() return true end,
                    getIsTurnedOn = function() return tvTurnedOn end,
                    canBePoweredHere = function() return tvCanPower end,
                    getChannel = function() return 203 end,
                    getMediaData = function()
                        return { getTitleEN = function() return tvMediaTitle end }
                    end,
                }
            end,
        }
        worldSquareObjects["11:10:0"] = { tvObj }

        -- Power ON, TV off -> reminisce
        Beats.ResetRuntime()
        resetArbiter()
        deliveredBarks = {}
        powerGridOn = true
        elecShutDay = 30
        waterShutDay = 30
        tvTurnedOn = false
        tvCanPower = true
        nowMs = nowMs + 100000
        Beats.CheckNearbyWorldObjects(nowMs)
        T.equal(#deliveredBarks, 1, "off TV with power ON emits reminisce opening")
        T.truthy(string.find(tostring(deliveredBarks[1].ambientFlavor.speechEventID), "tv_reminisce_open", 1, true), "selects tv_reminisce_open")
        assertCleanLine(deliveredBarks[1].ambientFlavor.text, "tv reminisce open")
        nowMs = nowMs + 1200
        Beats.Pump(nowMs)
        T.equal(#deliveredBarks, 2, "tv_reminisce_reply delivers on Pump")
        T.truthy(string.find(tostring(deliveredBarks[2].ambientFlavor.speechEventID), "tv_reminisce_reply", 1, true), "selects tv_reminisce_reply")
        assertCleanLine(deliveredBarks[2].ambientFlavor.text, "tv reminisce reply")

        -- Power OFF -> power out TV reaction
        Beats.ResetRuntime()
        resetArbiter()
        deliveredBarks = {}
        powerGridOn = false
        tvCanPower = false
        elecShutDay = 14
        nowMs = nowMs + 100000
        Beats.CheckNearbyWorldObjects(nowMs)
        T.equal(#deliveredBarks, 1, "off TV with power OFF emits tv_power_out_open")
        T.truthy(string.find(tostring(deliveredBarks[1].ambientFlavor.speechEventID), "tv_power_out_open", 1, true), "selects tv_power_out_open")
        assertCleanLine(deliveredBarks[1].ambientFlavor.text, "tv power out open")

        -- TV ON watching Life and Living -> OnDeviceText beat with {slot.show.name} resolved
        Beats.ResetRuntime()
        resetArbiter()
        deliveredBarks = {}
        powerGridOn = true
        tvTurnedOn = true
        tvCanPower = true
        nowMs = nowMs + 100000
        deviceTextHandlers[1]("guid-tv-1", "show", 11, 10, 0, "Welcome to Woodcraft!", tvObj)
        T.equal(#deliveredBarks, 1, "active Life and Living TV OnDeviceText emits commentary")
        local watchFlavor = deliveredBarks[1].ambientFlavor
        T.truthy(string.find(tostring(watchFlavor.speechEventID), "tv_watching_life_and_living_open", 1, true), "selects Life and Living show commentary")
        assertCleanLine(watchFlavor.text, "tv watching life and living open")
        T.truthy(string.find(watchFlavor.text, "Woodcraft", 1, true), "show title substituted into dialogue: " .. tostring(watchFlavor.text))

        -- 4. Extensibility check: custom world-object hook
        local customHit = 0
        T.truthy(Beats.RegisterObjectBeatHook("test.acoustic_guitar", {
            priority = 80,
            cooldownMs = 1000,
            matches = function(obj) return type(obj) == "table" and obj.isAcousticGuitar == true end,
            evaluate = function(_, _, anchor, partner)
                customHit = customHit + 1
                return Beats.BuildWorldThread(anchor, partner, {
                    refPrefix = "world:custom_guitar",
                    family = "world_house_alarm",
                    poolID = "semantic.world.object.notice",
                    eventType = "world_television_beat",
                    openRole = "tv_reminisce_open",
                    priority = 40,
                })
            end,
        }), "custom object beat hook registers cleanly")

        worldSquareObjects["11:10:0"] = { { isAcousticGuitar = true } }
        nowMs = nowMs + 60000
        resetArbiter()
        Beats.CheckNearbyWorldObjects(nowMs)
        T.equal(customHit, 1, "custom world-object hook matches and evaluates nearby object")
        Beats.UnregisterObjectBeatHook("test.acoustic_guitar")
    end)
end)

return T.finish("conversation_director.conversation_director_charlie")
