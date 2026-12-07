-- Declarative router bridging PsychopatzCore.ScopedWorldEvents + VanillaDiscoveryAdapter
-- + AMBIENT_META sounds into live Project Hoomans NPC overhead reactions and
-- ConversationDirector StoryMoments (conversation context).
-- Zero polling, bounded cooldowns, Kahlua2 / Lua 5.1 safe.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.MetaEventRouter = PNC.ConvoEngine.MetaEventRouter or {}

local Router = PNC.ConvoEngine.MetaEventRouter

Router.VERSION = 1
Router._cooldownUntil = Router._cooldownUntil or {}

-- Semantic type -> reaction + conversation context routing policy.
-- react=true emits an immediate overhead beat (subject to cooldownMs).
-- react=false quietly feeds WorldKnowledge + StoryMoments for later chats.
Router.ROUTES = {
    -- A. Ambient Meta Sounds
    ["ambient.scream"] = { topic = "meta_scream", react = true, urgentWitness = true, usePlayerProximity = true, hearingRadius = 700, cooldownMs = 25000 },
    ["ambient.gunfire"] = { topic = "meta_gunshot", react = true, urgentWitness = true, usePlayerProximity = true, hearingRadius = 700, cooldownMs = 25000 },
    ["ambient.dog_bark"] = { topic = "meta_dog_bark", react = true, urgentWitness = true, usePlayerProximity = true, hearingRadius = 500, cooldownMs = 45000 },
    ["ambient.wildlife.wolf_howl"] = { topic = "meta_wolf_howl", react = true, urgentWitness = true, usePlayerProximity = true, hearingRadius = 600, cooldownMs = 60000 },
    ["ambient.wildlife.owl"] = { topic = "meta_wildlife", react = false, usePlayerProximity = true, hearingRadius = 400, cooldownMs = 90000 },
    ["ambient.wildlife"] = { topic = "meta_wildlife", react = false, usePlayerProximity = true, hearingRadius = 400, cooldownMs = 90000 },
    ["world.helicopter"] = { topic = "helicopter_event", react = true, urgentWitness = true, usePlayerProximity = true, hearingRadius = 900, cooldownMs = 45000 },

    -- B. Randomized Road / Vehicle Stories (all 23 RVS* classes)
    ["discovery.vehicle_story.ambulance_crash"] = { topic = "road_medical_wreck", react = true, radius = 28, cooldownMs = 60000 },
    ["discovery.vehicle_story.bandit_road"] = { topic = "road_bandit_ambush", react = true, urgentWitness = true, radius = 28, cooldownMs = 60000 },
    ["discovery.vehicle_story.police_blockade"] = { topic = "road_police_blockade", react = true, radius = 28, cooldownMs = 60000 },
    ["discovery.vehicle_story.crash_horde"] = { topic = "road_crash_horde", react = true, radius = 28, cooldownMs = 60000 },
    ["discovery.vehicle_story.road_blockage"] = { topic = "road_crash_horde", react = true, radius = 28, cooldownMs = 60000 },
    ["discovery.vehicle_story.road_crash"] = { topic = "road_car_crash", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.vehicle_story.burnt_vehicles"] = { topic = "road_car_crash", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.vehicle_story.supply_vehicle"] = { topic = "road_supply_van", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.vehicle_story.road_livestock"] = { topic = "road_livestock", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.vehicle_story.road_breakdown"] = { topic = "road_breakdown_utility", react = false, radius = 24, cooldownMs = 90000 },
    ["discovery.vehicle_story.utility_worksite"] = { topic = "road_breakdown_utility", react = false, radius = 24, cooldownMs = 90000 },
    ["discovery.vehicle_story.stranded_vehicle"] = { topic = "road_breakdown_utility", react = false, radius = 24, cooldownMs = 90000 },
    ["discovery.vehicle_story.roadkill"] = { topic = "road_roadkill", react = false, radius = 20, cooldownMs = 120000 },
    ["discovery.vehicle_story.road_scene"] = { topic = "road_car_crash", react = false, radius = 24, cooldownMs = 90000 },

    -- C. Randomized Zone Stories (all 40 RZS* classes)
    ["discovery.zone_story.overrun_camp"] = { topic = "zone_overrun_camp", react = true, radius = 28, cooldownMs = 60000 },
    ["discovery.zone_story.grave_site"] = { topic = "zone_overrun_camp", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.zone_story.tragic_scene"] = { topic = "zone_overrun_camp", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.zone_story.murder_scene"] = { topic = "zone_murder_or_occult", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.zone_story.occult_scene"] = { topic = "zone_murder_or_occult", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.zone_story.survivalist_camp"] = { topic = "zone_survivor_camp", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.zone_story.hunter_camp"] = { topic = "zone_survivor_camp", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.zone_story.campsite"] = { topic = "zone_survivor_camp", react = true, radius = 24, cooldownMs = 90000 },
    ["discovery.zone_story.old_shelter"] = { topic = "zone_survivor_camp", react = false, radius = 24, cooldownMs = 90000 },
    ["discovery.zone_story.hermit_camp"] = { topic = "zone_survivor_camp", react = false, radius = 24, cooldownMs = 90000 },
    ["discovery.zone_story.animal_site"] = { topic = "zone_livestock_wildlife", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.ranch_livestock"] = { topic = "zone_livestock_wildlife", react = true, radius = 28, cooldownMs = 75000 },
    ["discovery.zone_story.water_pump_site"] = { topic = "zone_water_or_worksite", react = false, radius = 24, cooldownMs = 90000 },
    ["discovery.zone_story.work_site"] = { topic = "zone_water_or_worksite", react = false, radius = 24, cooldownMs = 90000 },
    ["discovery.zone_story.burnt_wreck"] = { topic = "zone_water_or_worksite", react = false, radius = 24, cooldownMs = 90000 },
    ["discovery.zone_story.waste_dump"] = { topic = "zone_water_or_worksite", react = false, radius = 24, cooldownMs = 120000 },
    ["discovery.zone_story.party_scene"] = { topic = "zone_party_or_festival", react = false, radius = 24, cooldownMs = 90000 },
    ["discovery.zone_story.unique_landmark"] = { topic = "zone_survivor_camp", react = false, radius = 24, cooldownMs = 90000 },

    -- D. Randomized Building Stories & Observable Interiors
    ["discovery.building_scene.safehouse"] = { topic = "building_safehouse", react = true, radius = 24, cooldownMs = 60000 },
    ["discovery.building_scene.gunstore_siege"] = { topic = "building_siege", react = true, urgentWitness = true, radius = 26, cooldownMs = 60000 },
    ["discovery.building_scene.police_siege"] = { topic = "building_siege", react = true, urgentWitness = true, radius = 26, cooldownMs = 60000 },
    ["discovery.building_scene.clinic_medical"] = { topic = "road_medical_wreck", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.building_scene.burnt_structure"] = { topic = "building_burnt", react = true, radius = 24, cooldownMs = 75000 },
    ["discovery.building_scene.looted_structure"] = { topic = "building_looted_trashed", react = false, radius = 22, cooldownMs = 90000 },
    ["discovery.dead_survivor.bandit_raid"] = { topic = "road_bandit_ambush", react = true, urgentWitness = true, radius = 24, cooldownMs = 60000 },
    ["discovery.dead_survivor.zombies_eating"] = { topic = "zone_overrun_camp", react = true, radius = 22, cooldownMs = 60000 },
    ["discovery.dead_survivor.suicide_pact"] = { topic = "zone_murder_or_occult", react = true, radius = 22, cooldownMs = 75000 },
    ["discovery.dead_survivor.police_incident"] = { topic = "road_police_blockade", react = false, radius = 22, cooldownMs = 75000 },
    ["discovery.dead_survivor.corpse_scene"] = { topic = "zone_overrun_camp", react = false, radius = 22, cooldownMs = 75000 },
}

local SOUND_TO_SEMANTIC = {
    MetaScream = "ambient.scream",
    MetaAssaultRifle1 = "ambient.gunfire",
    MetaPistol1 = "ambient.gunfire",
    MetaPistol2 = "ambient.gunfire",
    MetaPistol3 = "ambient.gunfire",
    MetaShotgun1 = "ambient.gunfire",
    MetaDogBark = "ambient.dog_bark",
    MetaWolfHowl = "ambient.wildlife.wolf_howl",
    MetaOwl = "ambient.wildlife.owl",
    chopper = "world.helicopter",
}

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0
end

function Router.Reset()
    Router._cooldownUntil = {}
end

function Router.ResolveRoute(semanticType, subkind)
    local sem = tostring(semanticType or "")
    if sem == "" then return nil end
    if subkind and tostring(subkind) ~= "" then
        local specific = Router.ROUTES[sem .. "." .. tostring(subkind)]
        if specific then return specific end
    end
    return Router.ROUTES[sem]
end

function Router.ResolveAmbientSoundSemantic(soundName, category)
    local raw = tostring(soundName or "")
    if SOUND_TO_SEMANTIC[raw] then return SOUND_TO_SEMANTIC[raw] end
    local cat = tostring(category or "")
    if cat == "scream" then return "ambient.scream" end
    if cat == "gunshot" then return "ambient.gunfire" end
    if cat == "helicopter" then return "world.helicopter" end
    local lower = string.lower(raw)
    if lower == "" then return nil end
    if string.find(lower, "scream", 1, true) or string.find(lower, "eaten", 1, true) or string.find(lower, "woman", 1, true) then
        return "ambient.scream"
    end
    if string.find(lower, "gun", 1, true) or string.find(lower, "shot", 1, true) or string.find(lower, "pistol", 1, true) or string.find(lower, "rifle", 1, true) then
        return "ambient.gunfire"
    end
    if string.find(lower, "dog", 1, true) or string.find(lower, "bark", 1, true) then
        return "ambient.dog_bark"
    end
    if string.find(lower, "wolf", 1, true) or string.find(lower, "howl", 1, true) then
        return "ambient.wildlife.wolf_howl"
    end
    if string.find(lower, "owl", 1, true) then
        return "ambient.wildlife.owl"
    end
    if string.find(lower, "chopper", 1, true) or string.find(lower, "heli", 1, true) then
        return "world.helicopter"
    end
    return nil
end

local function recordStoryMoment(route, label, x, y, now)
    local dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    if dir and type(dir.RecordStoryMoment) == "function" then
        dir.RecordStoryMoment("world:nearby", {
            kind = route.topic,
            topic = route.topic,
            label = label or route.topic,
            x = x,
            y = y,
            at = now,
        })
    end
end

function Router.Dispatch(semanticType, spec, now)
    spec = type(spec) == "table" and spec or {}
    local route = Router.ResolveRoute(semanticType, spec.subkind)
    if not route then return false, "unrouted_semantic_type" end
    now = nowMs(now)
    local x, y = tonumber(spec.x), tonumber(spec.y)
    if not x or not y then return false, "coordinates_missing" end

    recordStoryMoment(route, spec.label, x, y, now)

    if route.react ~= true then
        return true, "story_moment_only"
    end

    local cdKey = tostring(route.topic)
    local untilAt = tonumber(Router._cooldownUntil[cdKey]) or 0
    if spec.bypassCooldown ~= true and now < untilAt then
        return false, "route_cooldown"
    end

    -- Route building/road discovery events through unified ConvoSession when calm nearby NPCs exist.
    local sessionSvc = PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService or nil
    if sessionSvc and type(sessionSvc.StartCircle) == "function"
        and (string.sub(tostring(route.topic or ""), 1, 9) == "building_"
            or string.sub(tostring(route.topic or ""), 1, 5) == "road_")
    then
        local reg = PNC.Registry
        local all = reg and type(reg.GetAll) == "function" and reg.GetAll() or nil
        if type(all) == "table" and x and y then
            local rSq = (route.radius or 28) * (route.radius or 28)
            local nearby = {}
            for _, rec in pairs(all) do
                if type(rec) == "table" and rec.alive ~= false and rec.x and rec.y then
                    local dx, dy = rec.x - x, rec.y - y
                    if (dx * dx + dy * dy) <= rSq then
                        nearby[#nearby + 1] = rec
                        if #nearby >= 4 then break end
                    end
                end
            end
            if #nearby >= 1 then
                local locLabel = tostring(spec.label or nearby[1].roomName or nearby[1].zoneName or "this place")
                local started = sessionSvc.StartCircle({
                    storyID = "convo.event.world_discovery",
                    topic = route.topic,
                    subject = "WORLD_DISCOVERY",
                    urgent = route.urgentWitness == true,
                    maxTurns = 4,
                    participants = nearby,
                    location = locLabel,
                    tokens = { ["scene.location"] = locLabel },
                    now = now,
                })
                if started == true then
                    Router._cooldownUntil[cdKey] = now + (tonumber(route.cooldownMs) or 45000)
                    return true, "convo_session_discovery"
                end
            end
        end
    end

    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if not beats or type(beats.OnWorldEventNearNPCs) ~= "function" then
        return false, "dialogue_beats_unavailable"
    end

    local ok, res = beats.OnWorldEventNearNPCs({
        topic = route.topic,
        x = x,
        y = y,
        factID = spec.factID,
        radius = route.radius or 28,
        hearingRadius = route.hearingRadius or 700,
        usePlayerProximity = route.usePlayerProximity == true,
        allowFollowingWitnesses = route.urgentWitness == true,
    }, now)
    if ok == true then
        Router._cooldownUntil[cdKey] = now + (tonumber(route.cooldownMs) or 45000)
        return true, res or "reacted"
    end
    return false, res or "no_witness_reacted"
end

function Router.HandleAmbientMetaSound(soundName, x, y, category, now)
    local semType = Router.ResolveAmbientSoundSemantic(soundName, category)
    if not semType then return false, "ignored_ambient_sound" end
    return Router.Dispatch(semType, {
        x = x,
        y = y,
        label = tostring(soundName or semType),
    }, now)
end

function Router.HandleCoreWorldEvent(ev, now)
    if type(ev) ~= "table" then return false, "invalid_event" end
    local meta = type(ev.metadata) == "table" and ev.metadata or {}
    local semType = tostring(meta.semanticType or "")
    if semType == "" then return false, "missing_semantic_type" end
    -- Ambient audio is dispatched immediately on OnAmbientSound to avoid double-firing.
    if string.sub(semType, 1, 8) == "ambient." then
        local route = Router.ResolveRoute(semType, meta.subkind)
        if route then
            recordStoryMoment(route, meta.storyLabel or semType, tonumber(meta.x), tonumber(meta.y), nowMs(now))
        end
        return true, "ambient_story_recorded"
    end
    return Router.Dispatch(semType, {
        x = meta.x,
        y = meta.y,
        subkind = meta.subkind,
        factID = meta.factID,
        label = meta.storyLabel or semType,
    }, now)
end

return Router
