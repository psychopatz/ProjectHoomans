-- ProjectHoomans Phase 3 test suite: unified ActorDeparture bridge for
-- ambient visits, non-DT mobile settlement visits, DTLive commercial duration
-- alignment, player-base perimeter ejection, 6h re-entry block, Strike-3/fedUp
-- visitor storm-out, recruited colonist separation, and PH conversation shortcuts.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function setupPHEnv()
    T.addPackagePaths()

    local worldHours = 30.0
    local isStorming = false
    local nowMs = 5000
    _G.isServer = function() return false end
    _G.isClient = function() return false end
    _G.getText = function(s) return s end
    _G.SandboxVars = {
        PsychopatzCore = {
            RendezvousWaitHours = 3.0,
            ActorStopDurationHours = 6.0,
        },
    }
    _G.getGameTime = function()
        return {
            getWorldAgeHours = function() return worldHours end,
            getTimeOfDay = function() return 13 end,
        }
    end
    _G.getClimateManager = function()
        return {
            isRaining = function() return isStorming end,
            getRainIntensity = function() return isStorming and 0.9 or 0.0 end,
            isSnowing = function() return false end,
            getSnowIntensity = function() return 0 end,
        }
    end
    _G.getTimeInMillis = function() nowMs = nowMs + 50; return nowMs end
    _G.Events = _G.Events or setmetatable({}, {
        __index = function(t, k)
            local ev = { Add = function() end, Remove = function() end }
            rawset(t, k, ev)
            return ev
        end,
    })

    require "PsychopatzCore/Actors/PsychopatzActors"
    local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"
    require "PsychopatzCore/Dialogue/Social/actor_departure"
    require "PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics"
    local TurnPipeline = require "PsychopatzCore/ConvoEngine/TurnPipeline"
    local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"

    require "PNC/00_PNC_Init"
    require "PNC/Factions/PNC_FactionCore"
    require "PNC/Communities/PNC_CommunityService"
    require "PNC/Settlement/PNC_Settlement"
    require "PNC/World/PNC_AmbientVisitService"
    require "PNC/Director/PNC_MobileSettlementVisitService"
    local Bridge = require "PNC/World/PNC_ActorDepartureBridge"
    local Shortcuts = require "PNC/ConvoEngine/Topics/PNC_ConvoDepartureShortcuts"
    require "PNC/ConvoEngine/Facts/PHFactProviders"

    Departure.ResetRuntime()
    Bridge.Register()

    -- Clear ambient runtime keys in-place (zero first-party table replacement)
    local rt = PNC.AmbientVisitService.Runtime
    for k in pairs(rt.leases) do rt.leases[k] = nil end
    for k in pairs(rt.byNPC) do rt.byNPC[k] = nil end

    return {
        setHours = function(h) worldHours = h end,
        setStorm = function(v) isStorming = v == true end,
        Departure = Departure,
        TurnPipeline = TurnPipeline,
        Zones = Zones,
        Bridge = Bridge,
        Shortcuts = Shortcuts,
    }
end

T.suite("social_relationships.actor_departure_and_stormout", function()
    T.test("ambient_visit_sandbox_duration_extend_hold_and_force_eject", function()
        local env = setupPHEnv()
        local amb = PNC.AmbientVisitService
        T.equal(amb.MAX_DURATION_HOURS, 48, "MAX_DURATION_HOURS widened to 48")
        T.equal(amb.GetDefaultDurationHours(), 6.0, "default ambient visit honors ActorStopDurationHours")

        -- Register a real player base zone for perimeter ejection test
        local GridEditor = require "PsychopatzCore/World/PC_GridRegionEditor"
        local zID = "zone:test_player_base"
        local okZ, regZ = env.Zones.register({
            id = zID,
            kind = "base",
            geometry = GridEditor.rectangle(100, 100, 120, 120, 0),
        })
        T.truthy(okZ and regZ, "test player base zone registered with valid PC_GridRegion")
        local baseObj = { id = "base:hilltop", name = "Hilltop", baseZoneId = zID, factionId = "faction_player" }
        if type(PNC.SettlementRepository.Load) == "function" then PNC.SettlementRepository.Load() end
        PNC.SettlementRepository.State.bases["base:hilltop"] = baseObj

        -- Create a real non-colonist visitor NPC in PNC.Registry
        local npc = {
            id = "npc:vis_1", name = "Martha", alive = true, presenceState = "live",
            x = 110, y = 110, z = 0,
            orderSpec = { kind = "roam", roamMode = "area", x = 110, y = 110, z = 0 },
            runtime = {},
        }
        PNC.Registry.AddRecord(npc)
        -- Install a minimal active player_visitor lease directly via AmbientVisitService.Runtime
        local lease = {
            version = 1, kind = "ambient_visit", id = "ambient_visit:1:npc:vis_1",
            npcID = "npc:vis_1", accessClass = "player_visitor", purpose = "invited_visit",
            baseID = "base:hilltop", startedAt = 30.0, expiresAt = 36.0, revision = 1,
            status = "active", noNeeds = true, noItemEffects = true,
            site = { scope = "room", roomID = "r1", x = 110, y = 110, z = 0 },
        }
        amb.Runtime.leases[lease.id] = lease
        amb.Runtime.byNPC[npc.id] = lease.id
        npc.runtime.ambientVisit = { leaseID = lease.id, expiresAt = 36.0 }
        npc.orderSpec = { kind = "camp", ambientVisit = true, ambientVisitID = lease.id, x = 110, y = 110, z = 0 }

        -- Schedule resolves cleanly as player_turf
        local snap = env.Departure.ResolveSchedule(npc.id, nil, 31.0)
        T.truthy(snap, "ph.ambient_visit resolves active visitor lease")
        T.equal(snap.providerID, "ph.ambient_visit", "resolved by ph.ambient_visit")
        T.equal(snap.turf, "player_turf", "player_visitor maps to player_turf")
        T.equal(snap.canForceLeave, true, "player_visitor can be forced out")

        -- 1x stay extension mutates lease.expiresAt directly
        local ext1 = env.Departure.ExtendStay(npc.id, 2.0, { approval = 10 }, 31.0)
        T.equal(ext1.accepted, true, "first extend stay accepted")
        T.equal(lease.expiresAt, 38.0, "lease.expiresAt updated to 38.0")
        local ext2 = env.Departure.ExtendStay(npc.id, 2.0, { approval = 10 }, 31.0)
        T.equal(ext2.accepted, false, "second extend refused by 1x cap")

        -- Active conversationLease holds AmbientVisitService.Pump from expiring lease
        npc.runtime.conversationLease = { token = "tok_vis_1" }
        local expiredHeld = amb.Pump(39.0, 8)
        T.equal(expiredHeld, 0, "Pump does not expire lease while conversationLease is held")
        T.equal(lease.status, "active", "lease remains active while talking")

        -- Force leave during storm deducts harsh weather penalty, closes conversation,
        -- stamps 6h re-entry block, and sets perimeter ejection roam order!
        env.setStorm(true)
        local forced = env.Departure.ForceDepart(npc.id, "forced_out", { approval = 0 }, 35.0)
        T.equal(forced.ok, true, "force_leave on player_turf visitor succeeds")
        T.equal(forced.hazardKind, "storm", "storm hazard detected for weather penalty")
        T.equal(lease.status, "released", "ambient visit lease released")
        T.equal(npc.runtime.conversationLease, nil, "open conversation lease ended on force_leave")
        T.equal(env.Departure.IsReentryBlocked(npc.id, "base:hilltop", 37.0), true, "re-entry blocked for 6h")
        T.equal(env.Departure.IsReentryBlocked(npc.id, "base:hilltop", 42.0), false, "re-entry block clears after 6h")
        T.truthy(npc.orderSpec and npc.orderSpec.kind == "roam",
            "visitor received perimeter ejection roam order outside base")
        local outside = (npc.orderSpec.x < 100 or npc.orderSpec.x > 120 or npc.orderSpec.y < 100 or npc.orderSpec.y > 120)
        T.truthy(outside, "perimeter ejection target is outside player base bounds")
    end)

    T.test("settlement_visit_dt_alignment_reentry_block_and_colonist_guard", function()
        local env = setupPHEnv()
        -- Verify Arrival duration helper aligns DT commercial visits to ActorStopDurationHours
        -- while scaling non-DT mobile visits via GetScaledSettlementVisitHours
        local arrivalSrc = T.read("ProjectHoomans", "server", "PNC/Director/PNC_MobileSettlementVisitService_Arrival.lua")
        T.contains(arrivalSrc, "resolveVisitDurationHours", "Arrival computes visit duration via unified helper")
        T.contains(arrivalSrc, "GetActorStopDurationHours", "commercial/DT visits use 1x ActorStopDurationHours")
        T.contains(arrivalSrc, "GetScaledSettlementVisitHours", "non-DT mobile visits scale with ActorStopDurationHours")

        -- Register a player faction, a non-DT mobile visitor faction, and a DT caravan faction
        if type(PNC.Factions.EnsureLoaded) == "function" then PNC.Factions.EnsureLoaded() end
        local regF = PNC.Factions and PNC.Factions.Registry or nil
        local byID = regF and regF.byID or nil
        T.truthy(type(byID) == "table", "PNC.Factions.Registry.byID initialized by PNC_FactionCore")
        local mobileArch = "refugee"
        T.equal(PNC.FactionArchetypes.SupportsMobile(mobileArch), true, "refugee archetype supports mobile groups")
        byID["faction_player_col"] = { id = "faction_player_col", status = "active", ownerPlayerKey = "player:local" }
        local sitePrefix = (PNC.CommunityConstants and PNC.CommunityConstants.SITE_ID_PREFIX) or "site_"
        local normMobile = PNC.FactionTypes.NormalizeMobileGroup({
            active = true,
            site = { id = sitePrefix .. "drifter_1", x = 50, y = 50, z = 0, radius = 12 },
        })
        T.truthy(normMobile, "NormalizeMobileGroup builds valid mobile record")
        normMobile.visit = {
            active = true, id = "faction_drifters:settlement_visit:1", kind = "settlement_visit",
            settlementFactionID = "faction_player_col", communityID = "comm:hilltop",
            startedAt = 30.0, expiresAt = 48.0, pendingMemberIDs = { ["npc:drifter_1"] = true },
        }
        byID["faction_drifters"] = {
            id = "faction_drifters", status = "active", archetypeID = mobileArch, tags = { mobileGroup = true },
            mobile = normMobile,
        }
        byID["faction_dt_caravan"] = {
            id = "faction_dt_caravan", status = "active", archetypeID = mobileArch, tags = { mobileGroup = true, dynamicTrading = true },
            mobile = {
                active = true,
                visit = {
                    active = true, id = "faction_dt_caravan:settlement_visit:1", kind = "settlement_visit",
                    settlementFactionID = "faction_player_col", communityID = "comm:hilltop",
                    startedAt = 30.0, expiresAt = 36.0, pendingMemberIDs = { ["npc:dt_1"] = true },
                },
            },
        }
        local drifter = { id = "npc:drifter_1", alive = true, x = 50, y = 50, z = 0, affiliation = { factionID = "faction_drifters" }, runtime = {} }
        local dtNpc = { id = "npc:dt_1", alive = true, x = 52, y = 52, z = 0, affiliation = { factionID = "faction_dt_caravan" }, runtime = {} }
        local colonist = { id = "npc:col_1", alive = true, x = 54, y = 54, z = 0, recruited = true, colonyOwned = true, runtime = {} }
        PNC.Registry.AddRecord(drifter)
        PNC.Registry.AddRecord(dtNpc)
        PNC.Registry.AddRecord(colonist)

        -- DT faction is skipped by ph.settlement_visit (zero split timer with dt.trader_schedule!)
        local dtSnap = env.Departure.ResolveSchedule("npc:dt_1", { factionID = "faction_dt_caravan" }, 31.0)
        T.equal(dtSnap, nil, "ph.settlement_visit skips dynamicTrading factions")

        -- Colonist resolves as resident and refuses force_leave & storm-out
        local colDeny = env.Departure.ForceDepart("npc:col_1", "forced_out", { approval = -30 }, 31.0)
        T.equal(colDeny.ok, false, "recruited colonist cannot be forced out via ActorDeparture")
        local stormedCol, colReason = env.Bridge.TryStormOutVisitor(colonist, nil, { fedUp = true, approval = -35, actID = "INSULT" })
        T.equal(stormedCol, false, "TryStormOutVisitor skips recruited colonist")
        T.equal(colReason, "colonist_or_resident", "reason is colonist_or_resident")

        -- Non-DT mobile visitor at player colony resolves and storms out on Strike-3 / fedUp
        local drSnap = env.Departure.ResolveSchedule("npc:drifter_1", { factionID = "faction_drifters" }, 31.0)
        T.truthy(drSnap, "ph.settlement_visit resolves non-DT visitor")
        T.equal(drSnap.providerID, "ph.settlement_visit", "provider is ph.settlement_visit")
        T.equal(drSnap.turf, "player_turf", "player colony visit maps to player_turf")

        local barks = {}
        env.Departure.RegisterBarkEmitter("test_ph_barks", function(payload)
            barks[#barks + 1] = { actorID = payload.actorID, stage = payload.eventKind, line = payload.text }
            return true
        end, 200, "test")

        local stormed = env.Bridge.TryStormOutVisitor(drifter, nil, {
            approval = -25, hostilityCount = 3, actID = "INSULT", occurredAt = 32.0,
        })
        T.equal(stormed, true, "Strike-3 insult storms out non-DT visitor")
        T.equal(byID["faction_drifters"].mobile.visit, nil, "storm-out clears mobile.visit")
        T.truthy(#barks >= 1 and barks[1].stage == "bad_mood", "storm-out emits bad_mood bark")
        T.equal(env.Departure.IsReentryBlocked("faction_drifters", "comm:hilltop", 34.0), true, "storm-out stamps 6h settlement re-entry block")
    end)

    T.test("conversation_shortcuts_hub_routing_packing_promotion_and_turnpipeline", function()
        local env = setupPHEnv()
        local amb = PNC.AmbientVisitService
        local npc = {
            id = "npc:vis_chat", name = "Lori", alive = true, presenceState = "live",
            x = 10, y = 10, z = 0, runtime = {},
        }
        PNC.Registry.AddRecord(npc)
        local lease = {
            version = 1, kind = "ambient_visit", id = "ambient_visit:2:npc:vis_chat",
            npcID = npc.id, accessClass = "player_visitor", purpose = "invited_visit",
            baseID = "base:hilltop", startedAt = 30.0, expiresAt = 36.0, revision = 1,
            status = "active", noNeeds = true, noItemEffects = true,
            site = { scope = "room", roomID = "r1", x = 10, y = 10, z = 0 },
        }
        amb.Runtime.leases[lease.id] = lease
        amb.Runtime.byNPC[npc.id] = lease.id

        -- Settled stage: shortcut stays inside semantic_hub.whats_up (zero landing bloat)
        local candsSettled, seenSettled = {}, {}
        local added1 = env.Shortcuts.AppendCandidates(candsSettled, seenSettled, {
            npcID = npc.id, worldAgeHours = 31.0,
        }, nil, 1, { ROOT_GROUP_ID = "root" })
        T.truthy(added1 >= 1, "settled visitor adds departure shortcut")
        T.equal(seenSettled["core.shortcut.ask_departure"].groupID, "semantic_hub.whats_up",
            "settled departure shortcut routes under semantic_hub.whats_up")
        T.equal(env.Shortcuts.ResolvePackingOpening(npc.id, { worldAgeHours = 31.0 }), nil,
            "settled visitor keeps normal greeting")

        -- Packing up stage (<= 0.35h remaining): promotes Ask + Extend to ROOT_GROUP_ID + urgent opening
        local candsPack, seenPack = {}, {}
        env.Shortcuts.AppendCandidates(candsPack, seenPack, {
            npcID = npc.id, worldAgeHours = 35.8,
        }, nil, 2, { ROOT_GROUP_ID = "root" })
        T.equal(seenPack["core.shortcut.ask_departure"].groupID, "root",
            "packing_up promotes Ask departure shortcut to root landing")
        T.truthy(seenPack["core.shortcut.extend_stay"] ~= nil,
            "packing_up promotes Extend stay shortcut")
        local urgent = env.Shortcuts.ResolvePackingOpening(npc.id, { worldAgeHours = 35.8 })
        T.truthy(type(urgent) == "string" and urgent ~= "", "packing_up resolves urgent opening greeting")

        -- TurnPipeline answers WHEN_LEAVING directly via CoreDepartureTopics fact responder
        local reply = env.TurnPipeline.ResolveGroundedFactReply(
            { intent = "QUESTION", speechAct = "QUESTION", action = "WHEN_LEAVING", topic = "departure_schedule" },
            { actorID = npc.id, npcID = npc.id, worldAgeHours = 32.0 },
            nil,
            "When are you leaving?"
        )
        T.truthy(type(reply) == "string" and reply ~= "", "TurnPipeline answers PH departure Q&A via CoreDepartureTopics")
    end)
end)

T.finish("social_relationships.actor_departure_and_stormout")
