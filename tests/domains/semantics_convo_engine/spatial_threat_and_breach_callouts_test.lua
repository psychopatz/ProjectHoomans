-- End-to-end regression tests for dynamic spatial enemy callouts:
--   * PZ B42 IsoMovingObject:getThumpTarget() (door, window, barricaded window, indoor & outdoor)
--   * Dynamic room / POI / modded RoomDef resolution (livingroom, gigamart, mod_undergroundVault2, upstairs)
--   * Actual rendered combat callout prose interpolating {scene.location} and {target.name}
--   * Massive horde detection (20+ walkers inside GigaMart)
--   * Event-driven OnWorldSound -> OnBarrierThump for ALL live NPCs (settlers, companions, bandits)
--   * Real SecondaryChannel gaze/facing snap + RAM-only lastSpatialThreat ConvoHooks bridge (0 bytes saved)
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function makeMockSquare(roomName, movingObjects)
    local room = roomName and {
        getName = function() return roomName end,
        getRoomDef = function() return { getName = function() return roomName end } end,
    } or nil
    local movs = movingObjects or {}
    return {
        getRoom = function() return room end,
        getMovingObjects = function()
            return {
                size = function() return #movs end,
                get = function(_, idx) return movs[idx + 1] end,
            }
        end,
    }
end

T.suite("semantics_convo_engine.spatial_threat_and_breach_callouts", function()
    T.test("b42_getThumpTarget_and_dynamic_room_poi_metadata", function()
        T.addPackagePaths()
        require("PsychopatzCore/Spatial/PsychopatzLocationCallout")
        require("PNC/Core/Perception/PNC_Perception/AllyThreatMeta")
        local Internal = PNC.Perception.Internal

        local kitchenSq = makeMockSquare("kitchen")
        local livingSq = makeMockSquare("livingroom")
        local gigaSq = makeMockSquare("gigamart")
        local modSq = makeMockSquare("mod_undergroundVault2")

        local doorThump = {
            getObjectName = function() return "IsoDoor" end,
            getSquare = function() return kitchenSq end,
            isBarricaded = function() return false end,
        }
        local winBarricadedThump = {
            getObjectName = function() return "IsoWindow" end,
            getSquare = function() return livingSq end,
            isBarricaded = function() return true end,
        }

        -- Real B42 API: getThumpTarget() (NOT getThumped()) on an outdoor zombie
        local zOutdoorDoor = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return makeMockSquare(nil) end,
            getThumpTarget = function() return doorThump end,
        }
        local mDoor = Internal.ExtractThreatMeta("zombie", { kind = "zombie" }, { object = zOutdoorDoor, semanticClass = "zombie" }, 10, 10, 0)
        T.equal(mDoor.roomPortal, "door", "getThumpTarget() resolves IsoDoor")
        T.equal(mDoor.roomName, "kitchen", "door square resolves exact room name")
        T.equal(mDoor.isBarricaded, false)

        -- Indoor zombie banging on an interior barricaded window
        local zIndoorBar = {
            getX = function() return 12 end,
            getY = function() return 12 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return livingSq end,
            getThumpTarget = function() return winBarricadedThump end,
        }
        local mBar = Internal.ExtractThreatMeta("zombie", { kind = "zombie" }, { object = zIndoorBar, semanticClass = "zombie" }, 12, 12, 0)
        T.equal(mBar.roomPortal, "window", "indoor zombie still detects thump portal")
        T.equal(mBar.isBarricaded, true, "barricaded window detected")
        T.equal(mBar.roomName, "living room")

        -- Commercial POI (GigaMart) and modded RoomDef
        local zGiga = {
            getX = function() return 50 end,
            getY = function() return 50 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return gigaSq end,
        }
        local mGiga = Internal.ExtractThreatMeta("zombie", { kind = "zombie" }, { object = zGiga, semanticClass = "zombie" }, 50, 50, 0)
        T.equal(mGiga.roomName, "GigaMart")
        T.equal(mGiga.isRoomPOI, true)

        local zMod = {
            getX = function() return 70 end,
            getY = function() return 70 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return modSq end,
        }
        local mMod = Internal.ExtractThreatMeta("zombie", { kind = "zombie" }, { object = zMod, semanticClass = "zombie" }, 70, 70, 0)
        T.equal(mMod.roomName, "underground vault", "modded RoomDef humanized dynamically")

        -- EstimateThreatCount scales up to 25 for massive hordes
        local entries = {}
        for i = 1, 20 do
            entries[i] = {
                zombie = {
                    isDead = function() return false end,
                    getX = function() return 50 + (i % 4) end,
                    getY = function() return 50 + math.floor(i / 5) end,
                },
            }
        end
        local caller = { runtime = { perceptionFrame = { entries = entries } } }
        local cnt = Internal.EstimateThreatCount(caller, { kind = "zombie", x = 50, y = 50, z = 0, enemyCount = 1 }, {})
        T.equal(cnt, 20, "EstimateThreatCount counts massive 20-zombie horde without capping at 10")
    end)

    T.test("rendered_callouts_include_room_poi_horde_and_onworldsound_barrier_thump", function()
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Dialogue")
        T.autoLoadDir("ProjectHoomans", "common_shared", "PNC/Dialogue")

        require("PsychopatzCore/Spatial/PsychopatzLocationCallout")
        require("PNC/Core/Base/PNC_Core")
        require("PNC/Core/Registry/PNC_Registry")
        require("PNC/Core/Visuals/PNC_SecondaryChannel")
        require("PNC/ConvoEngine/Social/Reaction_Pools")
        require("PNC/ConvoEngine/Social/Reaction")
        require("PNC/Core/Perception/PNC_Perception/AllyThreatMeta")
        require("PNC/Core/Perception/PNC_Perception/AllyThreatTargets")
        local PerceptionService = require("PNC/Core/Perception/PNC_PerceptionService")
        local Callouts = require("PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts")
        local Hooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")

        -- Capture delivered barks cleanly via transport boundary while running all real first-party modules
        local delivered = {}
        local origDeliver = Callouts.DeliverBark
        local origGetCell = _G.getCell
        local origGetTimestampMs = _G.getTimestampMs

        _G.getTimestampMs = function() return 100000 end
        Callouts.DeliverBark = function(rec, now, opts)
            delivered[#delivered + 1] = {
                speakerId = rec.id,
                text = opts.text,
                eventRef = opts.eventRef,
                family = opts.family,
                acousticClass = opts.acousticClass,
                witnessRadius = opts.witnessRadius,
                offerIDs = opts.offerIDs,
                presentationClass = opts.presentationClass,
            }
            return 1
        end

        local ok, err = pcall(function()
            Callouts.ResetBarrierThumpCooldowns()
            PerceptionService.Reset()

            -- 1. BuildRichSpeechTokens + ResolveSemanticLine for livingroom contact
            local speaker = { id = "npc_1", name = "Sarah Miller", x = 10, y = 10, z = 0, alive = true, runtime = {} }
            local descLiving = {
                kind = "zombie", semanticClass = "zombie", enemyType = "zombie",
                enemyCount = 4, x = 14, y = 10, z = 0, roomName = "livingroom", isIndoors = true,
            }
            local toksL = Callouts.BuildRichSpeechTokens(speaker, { name = "Player" }, descLiving, 100000, "neutral", {})
            T.equal(toksL["scene.location"], "in the living room")
            T.equal(toksL["target.name"], "a few walkers")
            local lineL = Callouts.ResolveSemanticLine(speaker, "combat_ally_warn_callout", "WARN", "zombie", "ref-lr", nil, toksL, { replyRole = "spatial_contact" })
            T.truthy(type(lineL) == "string" and string.find(lineL, "living room", 1, true) ~= nil,
                "living room callout must mention living room: " .. tostring(lineL))

            -- 2. Massive horde inside the GigaMart (20 walkers)
            local descGiga = {
                kind = "zombie", semanticClass = "zombie", enemyType = "zombie",
                enemyCount = 20, x = 20, y = 10, z = 0, roomName = "gigamart", isRoomPOI = true, isIndoors = true,
            }
            local toksG = Callouts.BuildRichSpeechTokens(speaker, { name = "Player" }, descGiga, 100000, "neutral", {})
            T.equal(toksG["scene.location"], "inside the GigaMart")
            T.equal(toksG["target.name"], "a massive horde of walkers")
            local lineG = Callouts.ResolveSemanticLine(speaker, "combat_ally_warn_callout", "WARN", "zombie", "ref-gm", nil, toksG, { replyRole = "horde_spotted" })
            T.truthy(type(lineG) == "string" and string.find(lineG, "GigaMart", 1, true) ~= nil,
                "horde callout must mention GigaMart: " .. tostring(lineG))

            -- 3. Event-driven OnWorldSound -> OnBarrierThump (non-companion settler out of combat!)
            local settler = { id = "npc_settler", name = "Dale", role = "settler", x = 30, y = 30, z = 0, alive = true, runtime = {} }
            local companion = { id = "npc_comp", name = "Maggie", role = "companion", x = 32, y = 30, z = 0, alive = true, runtime = {} }
            local regData = PNC.Registry.Data
            regData["npc_settler"] = settler
            regData["npc_comp"] = companion

            local kitchenSq = makeMockSquare("kitchen")
            local doorObj = {
                getObjectName = function() return "IsoDoor" end,
                getSquare = function() return kitchenSq end,
                isBarricaded = function() return false end,
            }
            local thumpingZombie = {
                isDead = function() return false end,
                getThumpTarget = function() return doorObj end,
            }
            local outsideSq = makeMockSquare(nil, { thumpingZombie })
            _G.getCell = function()
                return {
                    getGridSquare = function(_, gx, gy, gz)
                        if gx == 33 and gy == 30 and gz == 0 then return outsideSq end
                        return makeMockSquare(nil)
                    end,
                }
            end

            local heard = PerceptionService.OnWorldSound(33, 30, 0, 12, 25, thumpingZombie)
            T.equal(heard, 2, "both nearby live NPCs hear the door thump")
            T.equal(#delivered, 1, "exactly one crisp breach callout emitted for the team")
            T.truthy(string.find(delivered[1].text, "kitchen door", 1, true) ~= nil,
                "door breach callout mentions exact room door: " .. tostring(delivered[1].text))
            -- Closest speaker is companion Maggie -> attaches 1-click breach tactical prompt!
            T.equal(delivered[1].presentationClass, "TACTICAL_PROMPT", "companion breach callout presents tactical prompt")
            T.truthy(type(delivered[1].offerIDs) == "table" and #delivered[1].offerIDs == 2,
                "companion breach callout includes hold/fallback tactical offers")
            -- Verify real SecondaryChannel recorded gaze toward the pounded door on both listeners!
            local scComp = companion.runtime and companion.runtime.secondaryChannel
            local scSettler = settler.runtime and settler.runtime.secondaryChannel
            T.truthy(type(scComp) == "table" and scComp.gazeX == 33 and scComp.gazeY == 30,
                "closest speaker snaps real SecondaryChannel gaze toward the pounded door")
            T.truthy(type(scSettler) == "table" and scSettler.gazeX == 33 and scSettler.gazeY == 30,
                "nearby settler also turns real SecondaryChannel gaze toward the pounded door")

            -- Cooldown suppresses immediate repeat thumps on the same door
            PerceptionService.OnWorldSound(33, 30, 0, 12, 25, thumpingZombie)
            T.equal(#delivered, 1, "12s portal cooldown prevents thump spam")

            -- RAM-only lastSpatialThreat flows directly into PsychopatzConvoHooks (0 bytes persisted)
            T.truthy(type(settler.runtime.lastSpatialThreat) == "table", "settler recorded RAM-only spatial threat")
            T.equal(settler.social, nil, "0 bytes written to persisted social table")
            local hooks = Hooks.Select(settler, { now = (settler.runtime.lastSpatialThreat.at or 0) + 5000 })
            T.equal(hooks[1] and hooks[1].kind, "spatial_threat")
            T.truthy(string.find(hooks[1].line, "kitchen door", 1, true) ~= nil,
                "ConvoHooks surfaces fresh door banging on chat open: " .. tostring(hooks[1].line))

            -- 4. Personality-driven combat callout tone via PsychopatzActorPersonality
            require("PsychopatzCore/Actors/PsychopatzActorPersonality")
            local timidNpc = { id = "npc_timid", traits = { "Cowardly", "Agoraphobic" } }
            T.equal(Callouts.ResolveAllyWarnTone(timidNpc, nil), "shaken",
                "cowardly/cautious personality derives shaken callout tone")

            -- 5. Breach-broken, room-cleared, alarm-location, and dynamic modded room pools
            local lineBroken = Callouts.ResolveSemanticLine(
                speaker, "combat_ally_warn_callout", "WARN", "zombie", "ref-brk", nil,
                { ["scene.location"] = "on the kitchen door" }, { replyRole = "breach_broken" }
            )
            T.truthy(type(lineBroken) == "string" and string.find(lineBroken, "kitchen door", 1, true) ~= nil,
                "breach_broken callout mentions exact portal: " .. tostring(lineBroken))

            local lineClear = Callouts.ResolveSemanticLine(
                speaker, "combat_ally_warn_callout", "WARN", "zombie", "ref-clr", nil,
                { ["scene.location"] = "in the living room" }, { replyRole = "checkin_clear" }
            )
            T.truthy(type(lineClear) == "string" and string.find(lineClear, "living room", 1, true) ~= nil,
                "room-cleared checkin mentions exact room: " .. tostring(lineClear))

            local lineAlarm = Callouts.ResolveSemanticLine(
                speaker, "world_event_beat", "WARN", "zombie", "ref-alm", nil,
                { ["scene.location"] = "inside the GigaMart" },
                { replyRole = "house_alarm_open", poolID = "semantic.world.alarm.react", inCombat = false }
            )
            T.truthy(type(lineAlarm) == "string" and string.find(lineAlarm, "GigaMart", 1, true) ~= nil,
                "house alarm beat mentions exact POI: " .. tostring(lineAlarm))

            local lineDynRoom = Callouts.ResolveSemanticLine(
                speaker, "world_state_watcher_beat", "REACT", "zombie", "ref-dyn", nil,
                { ["scene.location"] = "the underground vault" },
                { replyRole = "room_dynamic_open", poolID = "semantic.world.room.notice", inCombat = false }
            )
            T.truthy(type(lineDynRoom) == "string" and string.find(lineDynRoom, "underground vault", 1, true) ~= nil,
                "dynamic modded room-entry beat mentions modded room: " .. tostring(lineDynRoom))

            -- 6. PoolOffers registers dedicated breach tactical offers without mutating horde.prompt (3) or ally_warn (BARK)
            local PoolOffers = require("PNC/ConvoEngine/Dialogue/ResponseCatalog_PoolOffers")
            local hordeOffers = PoolOffers.OffersForPool("semantic.combat.horde.prompt")
            local breachOffers = PoolOffers.OffersForPool("semantic.combat.breach.prompt")
            T.equal(type(hordeOffers) == "table" and #hordeOffers or 0, 3,
                "semantic.combat.horde.prompt preserves exact 3 tactical offers")
            T.equal(type(breachOffers) == "table" and #breachOffers or 0, 2,
                "semantic.combat.breach.prompt exposes 2 breach tactical offers")
        end)

        Callouts.DeliverBark = origDeliver
        _G.getCell = origGetCell
        _G.getTimestampMs = origGetTimestampMs
        if PNC.Registry and PNC.Registry.Data then
            PNC.Registry.Data["npc_settler"] = nil
            PNC.Registry.Data["npc_comp"] = nil
        end
        if not ok then error(err) end
    end)
end)

T.finish("semantics_convo_engine.spatial_threat_and_breach_callouts")
