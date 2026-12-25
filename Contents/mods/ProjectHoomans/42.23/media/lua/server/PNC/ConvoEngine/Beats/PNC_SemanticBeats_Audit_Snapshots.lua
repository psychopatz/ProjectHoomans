-- Local bubble inspection and periodic audit snapshot logging for DialogueBeats.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Snapshots = {}

local SNAPSHOT_INTERVAL_MS = 30000

local function resolveHumanFactionName(rec, factionId)
    if type(rec) == "table" and type(rec.affiliation) == "table"
        and type(rec.affiliation.factionName) == "string" and rec.affiliation.factionName ~= ""
    then
        return rec.affiliation.factionName
    end
    if factionId and factionId ~= "none" and PNC and PNC.Factions then
        local f = nil
        if type(PNC.Factions.GetPresentation) == "function" then
            f = PNC.Factions.GetPresentation(factionId)
        elseif type(PNC.Factions.Get) == "function" then
            f = PNC.Factions.Get(factionId)
        end
        if type(f) == "table" and type(f.name) == "string" and f.name ~= "" then
            return f.name
        end
    end
    if not factionId or factionId == "none" then
        return "Independent"
    end
    return tostring(factionId)
end

local function formatHookEntries(entries)
    if type(entries) ~= "table" or #entries == 0 then return "none" end
    local parts = {}
    for i = 1, #entries do
        local e = entries[i]
        local rem = math.max(0, math.floor(tonumber(e.cooldownRemainingMs) or 0))
        local ready = rem <= 0 and "ready" or ("cd:" .. tostring(rem) .. "ms")
        parts[#parts + 1] = tostring(e.id) .. "(p=" .. tostring(e.priority or 0) .. "," .. ready .. ")"
    end
    return table.concat(parts, ";")
end

function Snapshots.attach(Beats, nowMs)
    local lastPeriodicSnapshotAt = -SNAPSHOT_INTERVAL_MS

    function Beats.InspectLocalBubble(radius, at)
        local now = nowMs(at)
        local r = tonumber(radius) or 16
        local list = type(Beats.QueryLocalBubbleNPCs) == "function"
            and Beats.QueryLocalBubbleNPCs(r, 32) or {}
        local perc = PNC and PNC.Perception
        local Dir = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
        local out = {}
        local tuning = Dir and type(Dir.GetSandboxTuning) == "function" and Dir.GetSandboxTuning() or nil
        local ambientOff = tuning and tuning.ambientEnabled == false
        for i = 1, #list do
            local rec = list[i]
            local idStr = tostring(rec.id or "?")
            local tk = perc and type(perc.GetTeamKey) == "function" and perc.GetTeamKey(rec) or nil
            local faction = (type(rec.affiliation) == "table" and rec.affiliation.factionID)
                or rec.factionID or "none"
            local factionName = resolveHumanFactionName(rec, faction)
            local gKey = tostring(tk or faction or ("solo:" .. idStr))
            local calm = true
            local calmReason = "calm"
            if rec.alive == false then
                calm, calmReason = false, "dead"
            elseif type(rec.runtime) == "table" and (rec.runtime.target ~= nil or rec.runtime.attackAction ~= nil) then
                calm, calmReason = false, "combat"
            elseif tk and perc and type(perc.GetActiveSkirmish) == "function" and perc.GetActiveSkirmish(tk, now) ~= nil then
                calm, calmReason = false, "skirmish"
            end
            local lastAt = Dir and type(Dir.GetLastSpokenAt) == "function" and Dir.GetLastSpokenAt(idStr) or nil
            local lastAgo = lastAt and math.max(0, math.floor(now - lastAt)) or -1
            local blocker = "Ready"
            if not calm then
                blocker = "Busy (" .. calmReason .. ")"
            elseif ambientOff then
                blocker = "Ambient chatter OFF"
            elseif lastAgo >= 0 and lastAgo < 15000 then
                blocker = "Just spoke (" .. tostring(math.floor(lastAgo / 1000)) .. "s ago)"
            elseif #list < 2 then
                blocker = "Alone nearby"
            end
            out[#out + 1] = {
                id = idStr,
                name = tostring(rec.name or rec.fullName or idStr),
                faction = tostring(faction),
                factionName = factionName,
                groupKey = gKey,
                job = tostring(rec.activeJob or rec.activeBehavior or "idle"),
                calm = calm,
                calmReason = calmReason,
                lastSpokeAgoMs = lastAgo,
                eligibilityBlocker = blocker,
            }
        end
        return out
    end

    function Beats.ProbeLocalBeat(at)
        local now = nowMs(at)
        local coPresence = PNC and PNC.CoPresenceService
        if coPresence and type(coPresence.TryTriggerAmbientBubble) == "function" then
            local ok, reason, res = coPresence.TryTriggerAmbientBubble(now, { forceProbe = true })
            if ok then
                local sceneID = type(res) == "table" and (res.sceneID or (res.scene and res.scene.id)) or res
                return { ok = true, reason = "probed_social_scene", threadID = tostring(sceneID or "") }
            end
            return { ok = false, reason = tostring(reason or "NO_ELIGIBLE_PAIR") }
        end
        return { ok = false, reason = "copresence_unavailable" }
    end

    function Beats.LogAuditSnapshot(reason, at)
        if not Beats.IsAuditEnabled() then return false end
        local now = nowMs(at)
        local hookEntries = type(Beats.GetHookAuditEntries) == "function"
            and Beats.GetHookAuditEntries(now) or {}
        local objEntries = type(Beats.GetObjectHookAuditEntries) == "function"
            and Beats.GetObjectHookAuditEntries(now) or {}
        local devEntries = type(Beats.GetDeviceHookAuditEntries) == "function"
            and Beats.GetDeviceHookAuditEntries(now) or {}
        local activeThreads = 0
        if type(Beats.ActiveThreads) == "table" then
            for _ in pairs(Beats.ActiveThreads) do activeThreads = activeThreads + 1 end
        end

        local convoPools = 0
        local convoPending = 0
        local convoErrors = 0
        local cat = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ResponseCatalog or nil
        if type(cat) == "table" then
            convoPools = tonumber(cat.POOL_COUNT) or 0
        end
        local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
        if type(dlg) == "table" then
            if type(dlg._pools) == "table" then
                convoPools = 0
                for _ in pairs(dlg._pools) do convoPools = convoPools + 1 end
            end
            if type(dlg._diagnostics) == "table" and type(dlg._diagnostics.errors) == "table" then
                convoErrors = #dlg._diagnostics.errors
            end
        end

        Beats.AuditLog("snapshot", {
            "reason=" .. tostring(reason or "manual"),
            "now=" .. tostring(math.floor(now)),
            "pendingCount=" .. tostring(tonumber(Beats.PendingCount) or 0),
            "nextDueAt=" .. tostring(Beats.NextDueAt or "nil"),
            "nextEnvCheckAt=" .. tostring(tonumber(Beats.NextEnvCheckAt) or 0),
            "nextFloorAt=" .. tostring(math.floor(tonumber(Beats.NextFloorAt) or 0)),
            "floorRemainingMs=" .. tostring(math.max(0, math.floor((tonumber(Beats.NextFloorAt) or 0) - now))),
            "activeThreads=" .. tostring(activeThreads),
            "lastWeather=" .. tostring(Beats.LastWeather or "nil"),
            "hookCount=" .. tostring(#hookEntries),
            "objectHookCount=" .. tostring(#objEntries),
            "deviceHookCount=" .. tostring(#devEntries),
            "convoPools=" .. tostring(convoPools),
            "convoPending=" .. tostring(convoPending),
            "convoErrors=" .. tostring(convoErrors),
            "thunderHooked=" .. tostring(Beats._ThunderEventHooked == true),
            "worldSoundHooked=" .. tostring(Beats._HouseAlarmWorldSoundHooked == true),
            "ambientSoundHooked=" .. tostring(Beats._HouseAlarmAmbientSoundHooked == true),
            "metaAmbientSoundHooked=" .. tostring(Beats._MetaAmbientSoundHooked == true),
            "electricityHooked=" .. tostring(Beats._UtilitiesElectricityHooked == true),
            "deviceTextHooked=" .. tostring(Beats._WorldObjectDeviceTextHooked == true),
        })

        Beats.AuditLog("possible_beats", {
            "hooks=" .. formatHookEntries(hookEntries),
            "objectHooks=" .. formatHookEntries(objEntries),
            "deviceHooks=" .. formatHookEntries(devEntries),
        })

        local BC = PNC and PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
        if BC then
            local w = type(BC.GetWorldWeather) == "function" and BC.GetWorldWeather(now) or nil
            local u = type(BC.GetWorldUtilities) == "function" and BC.GetWorldUtilities(now) or nil
            local utilState = type(Beats.GetUtilitiesAuditState) == "function"
                and Beats.GetUtilitiesAuditState() or {}
            Beats.AuditLog("env_state", {
                "weather=" .. tostring(w and w.weather or "nil"),
                "isHarsh=" .. tostring(w and w.isHarshWeather == true),
                "isRaining=" .. tostring(w and w.isRaining == true),
                "rainIntensity=" .. tostring(w and w.rainIntensity or "nil"),
                "isSnowing=" .. tostring(w and w.isSnowing == true),
                "snowIntensity=" .. tostring(w and w.snowIntensity or "nil"),
                "fogIntensity=" .. tostring(w and w.fogIntensity or "nil"),
                "windIntensity=" .. tostring(w and w.windIntensity or "nil"),
                "windKph=" .. tostring(w and w.windSpeedKph or "nil"),
                "isThunder=" .. tostring(w and w.isThunderStorming == true),
                "isBlizzard=" .. tostring(w and w.isBlizzard == true),
                "isTropical=" .. tostring(w and w.isTropicalStorm == true),
                "temp=" .. tostring(w and w.temperature or "nil"),
                "timeOfDay=" .. tostring(w and w.timeOfDay or "nil"),
                "currentDay=" .. tostring(u and u.currentDay or "nil"),
                "powerOn=" .. tostring(u and u.powerOn),
                "waterOn=" .. tostring(u and u.waterOn),
                "powerOutToday=" .. tostring(u and u.powerOutToday == true),
                "waterOutToday=" .. tostring(u and u.waterOutToday == true),
                "lastPowerState=" .. tostring(utilState.lastPowerState),
                "lastWaterState=" .. tostring(utilState.lastWaterState),
                "emittedPowerDay=" .. tostring(utilState.emittedPowerDay or "nil"),
                "emittedWaterDay=" .. tostring(utilState.emittedWaterDay or "nil"),
            })
            if type(BC.GetPlayerExposure) == "function" then
                local exp = BC.GetPlayerExposure(nil, now)
                local wxState = type(Beats.GetWeatherExposureAuditState) == "function"
                    and Beats.GetWeatherExposureAuditState(now) or {}
                Beats.AuditLog("exposure_state", {
                    "hasPlayer=" .. tostring(exp and exp.hasPlayer == true),
                    "isOutside=" .. tostring(exp and exp.isOutside == true),
                    "wetLevel=" .. tostring(exp and exp.wetLevel or 0),
                    "wetness=" .. tostring(exp and math.floor(tonumber(exp.wetness) or 0) or 0),
                    "hypo=" .. tostring(exp and exp.hypoLevel or 0),
                    "hyper=" .. tostring(exp and exp.hyperLevel or 0),
                    "windchill=" .. tostring(exp and exp.windchillLevel or 0),
                    "hasCold=" .. tostring(exp and exp.hasCold == true),
                    "isSoakingWet=" .. tostring(exp and exp.isSoakingWet == true),
                    "lastCondition=" .. tostring(wxState.lastCondition or "none"),
                    "exposureCdMs=" .. tostring(wxState.exposureCooldownRemainingMs or 0),
                    "thunderStrikeCdMs=" .. tostring(wxState.thunderStrikeCooldownRemainingMs or 0),
                    "thunderRumbleCdMs=" .. tostring(wxState.thunderRumbleCooldownRemainingMs or 0),
                    "outdoorRainDwellMs=" .. tostring(wxState.outdoorRainDwellMs or 0),
                })
            end
        end

        if type(Beats.GetHouseAlarmAuditState) == "function" then
            local a = Beats.GetHouseAlarmAuditState(now)
            Beats.AuditLog("alarm_state", {
                "dedupeMs=" .. tostring(a.dedupeMs or 0),
                "retryMs=" .. tostring(a.retryMs or 0),
                "hearRadius=" .. tostring(a.hearRadius or 0),
                "bucketTiles=" .. tostring(a.bucketTiles or 0),
                "seenBucketCount=" .. tostring(a.seenBucketCount or 0),
                "retryBucketCount=" .. tostring(a.retryBucketCount or 0),
            })
        end

        if type(Beats.GetWorldObjectAuditState) == "function" then
            local wo = Beats.GetWorldObjectAuditState(now)
            Beats.AuditLog("world_object_state", {
                "nextObjectScanRemainingMs=" .. tostring(wo.nextObjectScanRemainingMs or 0),
                "globalCooldownRemainingMs=" .. tostring(wo.globalCooldownRemainingMs or 0),
                "deviceTextBucketCount=" .. tostring(wo.deviceTextBucketCount or 0),
            })
        end

        local Dir = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
        if Dir and type(Dir.GetAuditState) == "function" then
            local ds = Dir.GetAuditState(now)
            Beats.AuditLog("director_state", {
                "density=" .. tostring(ds.densityName or "cinematic") .. "(" .. tostring(ds.densityLevel or 2) .. ")",
                "cooldownScale=" .. tostring(ds.cooldownScale or 1.0),
                "thresholdScale=" .. tostring(ds.thresholdScale or 1.0),
                "voiceCache=" .. tostring(ds.voiceCacheCount or 0),
                "saturation=" .. tostring(ds.saturationCount or 0),
                "storyGroups=" .. tostring(ds.storyGroupCount or 0),
                "storyMoments=" .. tostring(ds.storyMomentCount or 0),
                "pairBudgets=" .. tostring(ds.pairBudgetCount or 0),
                "evals=" .. tostring(ds.evalCount or 0),
                "admitted=" .. tostring(ds.admittedCount or 0),
                "suppressed=" .. tostring(ds.suppressedCount or 0),
                "relDeltas=" .. tostring(ds.relationshipDeltaCount or 0),
            })
        end

        local coPresence = PNC and PNC.CoPresenceService
        if coPresence then
            local rem = math.max(0, (tonumber(coPresence.AmbientGlobalCooldownUntil) or 0) - now)
            Beats.AuditLog("social_ambient_state", {
                "globalCooldownRemainingMs=" .. tostring(rem),
            })
        end

        if type(Beats.GetStateWatcherAuditState) == "function" then
            local sw = Beats.GetStateWatcherAuditState()
            Beats.AuditLog("watcher_state", {
                "registered=" .. tostring(sw.registeredCount or 0),
                "tracked=" .. tostring(sw.trackedEntries or 0),
                "transitions=" .. tostring(sw.transitionCount or 0),
                "activeCount=" .. tostring(sw.activeCount or 0),
                "armedCount=" .. tostring(sw.armedCount or 0),
                "armed=" .. tostring(sw.armed or "none"),
            })
        end

        local dsHealth = (Dir and type(Dir.GetAuditState) == "function") and Dir.GetAuditState(now) or {}
        local swHealth = type(Beats.GetStateWatcherAuditState) == "function"
            and Beats.GetStateWatcherAuditState() or {}
        local players = PsychopatzCore and PsychopatzCore.Players or nil
        local auditPlayer = (players and type(players.GetFirstAuthorityPlayer) == "function")
            and players.GetFirstAuthorityPlayer() or nil
        if not auditPlayer and not PC_RuntimeRole.IsServer() and type(getPlayer) == "function" then
            auditPlayer = getPlayer()
        end
        local pRoom = (BC and type(BC.GetActorRoomKind) == "function" and auditPlayer ~= nil)
            and BC.GetActorRoomKind(auditPlayer) or "unknown"
        Beats.AuditLog("beats_health", {
            "convoPools=" .. tostring(convoPools),
            "convoPending=" .. tostring(convoPending),
            "convoErrors=" .. tostring(convoErrors),
            "dirEvals=" .. tostring(dsHealth.evalCount or 0),
            "dirAdmitted=" .. tostring(dsHealth.admittedCount or 0),
            "dirSuppressed=" .. tostring(dsHealth.suppressedCount or 0),
            "watcherTransitions=" .. tostring(swHealth.transitionCount or 0),
            "armedWatchers=" .. tostring(swHealth.armedCount or 0),
            "playerRoom=" .. tostring(pRoom),
        })

        return true
    end

    function Beats.MaybeLogPeriodicAuditSnapshot(reason, at)
        if not Beats.IsAuditEnabled() then return false end
        local now = nowMs(at)
        if now < (lastPeriodicSnapshotAt + SNAPSHOT_INTERVAL_MS) then
            return false
        end
        lastPeriodicSnapshotAt = now
        return Beats.LogAuditSnapshot(reason or "periodic", now)
    end

    return function()
        lastPeriodicSnapshotAt = -SNAPSHOT_INTERVAL_MS
    end
end

return Snapshots
