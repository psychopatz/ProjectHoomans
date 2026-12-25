-- Leader moodle watch, suggestion care, and local-bubble moodle/Knox watcher.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Sub = {}

local function safeCall(obj, method, ...)
    if obj and type(obj[method]) == "function" then
        local ok, res = pcall(obj[method], obj, ...)
        if ok then return res end
    end
    return nil
end

function Sub.attach(Beats, deps)
    local nowMs = deps.nowMs
    local CHECK_COOLDOWN_MS = deps.CHECK_COOLDOWN_MS
    local SUGGEST_COOLDOWN_MS = deps.SUGGEST_COOLDOWN_MS
    local NEED_CRITICAL_COOLDOWN_MS = deps.NEED_CRITICAL_COOLDOWN_MS
    local SUGGEST_WATCH_TTL_MS = deps.SUGGEST_WATCH_TTL_MS
    local isCalmNPC = deps.isCalmNPC
    local distanceSq = deps.distanceSq
    local readPlayerMoodleLevel = deps.readPlayerMoodleLevel
    local readNPCKnoxStage = deps.readNPCKnoxStage
    local cooldownAllows = deps.cooldownAllows
    local setIntensityCooldown = deps.setIntensityCooldown
    local pumpKnoxSymptomFX = deps.pumpKnoxSymptomFX
    local speakCompanionLine = deps.speakCompanionLine
    local suggestCooldowns = deps.suggestCooldowns
    local suggestOrder = deps.suggestOrder
    local selfNeedCooldowns = deps.selfNeedCooldowns
    local selfNeedOrder = deps.selfNeedOrder
    local pendingSuggestions = deps.pendingSuggestions

    local lastMoodleKnoxCheckAt = 0

    local function checkWatchedPlayerMoodles(leader, now)
        local watch = pendingSuggestions[leader.key]
        if not watch then return false end
        if now > (tonumber(watch.expiresAt) or 0) then
            pendingSuggestions[leader.key] = nil
            return false
        end
        if leader.kind ~= "player" then return false end
        local p = leader.actor
        local satisfied = false
        if watch.need == "eat" then
            satisfied = readPlayerMoodleLevel(p, "FOOD_EATEN") >= 1
                or readPlayerMoodleLevel(p, "HUNGRY") < (tonumber(watch.initialSeverity) or 2)
        elseif watch.need == "drink" then
            satisfied = readPlayerMoodleLevel(p, "THIRST") < (tonumber(watch.initialSeverity) or 2)
        elseif watch.need == "drop_load" then
            satisfied = readPlayerMoodleLevel(p, "HEAVY_LOAD") < (tonumber(watch.initialSeverity) or 2)
        elseif watch.need == "sleep" then
            satisfied = safeCall(p, "isAsleep") == true
                or readPlayerMoodleLevel(p, "TIRED") < (tonumber(watch.initialSeverity) or 2)
        elseif watch.need == "sit" or watch.need == "rest" then
            local mirrorSit = PNC.BehaviorCompanion and PNC.BehaviorCompanion.Internal
                and PNC.BehaviorCompanion.Internal.MirrorSit or nil
            if mirrorSit and mirrorSit.IsActorSeated(p) then satisfied = true end
        end
        if satisfied then
            return Beats.OnLeaderActionObserved(p, watch.need, now)
        end
        return false
    end

    local function queryLocalBubbleNPCs(radius, cap)
        if type(Beats.QueryLocalBubbleNPCs) == "function" then
            return Beats.QueryLocalBubbleNPCs(radius, cap)
        end
        local sp, core = PNC.SpatialIndex, PNC.Core
        if not sp or type(sp.QueryNPCs) ~= "function" then return {} end
        local out, seen, limit = {}, {}, tonumber(cap) or 32
        if core and type(core.ForEachPlayer) == "function" then
            core.ForEachPlayer(function(p)
                if #out >= limit then return end
                local px = p and type(p.getX) == "function" and tonumber(p:getX()) or nil
                local py = p and type(p.getY) == "function" and tonumber(p:getY()) or nil
                if not px or not py then return end
                local near = sp.QueryNPCs(px, py, radius or 22) or {}
                for i = 1, #near do
                    if #out >= limit then break end
                    local r = near[i]
                    if type(r) == "table" and r.id ~= nil and not seen[r.id] then
                        seen[r.id] = true
                        out[#out + 1] = r
                    end
                end
            end)
        else
            local near = sp.QueryNPCs(0, 0, radius or 22) or {}
            for i = 1, math.min(limit, #near) do out[i] = near[i] end
        end
        return out
    end

    local function tryLeaderMoodleCare(rec, leader, now)
        -- 1) Check if leader followed through on a previous companion suggestion
        if checkWatchedPlayerMoodles(leader, now) then
            return true
        end

        -- 2) Companion observes leader's moodles & suggests an action
        if not pendingSuggestions[leader.key] then
            local moodleHit = Beats.InspectLeaderMoodles(leader)
            if moodleHit then
                local cdKey = tostring(rec.id) .. ":" .. leader.key .. ":" .. moodleHit.need
                if cooldownAllows(suggestCooldowns, cdKey, moodleHit.intensity, now) then
                    local ok = speakCompanionLine(
                        rec,
                        leader.kind == "npc" and leader.actor or nil,
                        "semantic.companion.moodle_suggest",
                        "suggest_" .. moodleHit.need,
                        "SUGGEST",
                        "companion_moodle_care",
                        leader.name,
                        now,
                        {
                            family = "companion_moodle_suggest",
                            need = moodleHit.need,
                            intensity = moodleHit.intensity,
                            priority = moodleHit.intensity == "critical" and 58 or 52,
                        }
                    )
                    if ok then
                        local cd = moodleHit.intensity == "critical" and NEED_CRITICAL_COOLDOWN_MS or SUGGEST_COOLDOWN_MS
                        setIntensityCooldown(suggestCooldowns, suggestOrder, cdKey, now + cd, moodleHit.intensity)
                        if leader.kind == "npc" and leader.id ~= nil then
                            setIntensityCooldown(
                                selfNeedCooldowns, selfNeedOrder,
                                tostring(leader.id) .. ":" .. moodleHit.need,
                                now + cd, moodleHit.intensity
                            )
                        end
                        pendingSuggestions[leader.key] = {
                            advisorId = rec.id,
                            leaderName = leader.name,
                            need = moodleHit.need,
                            initialSeverity = moodleHit.severity,
                            intensity = moodleHit.intensity,
                            suggestedAt = now,
                            expiresAt = now + SUGGEST_WATCH_TTL_MS,
                        }
                        if type(Beats.AuditLog) == "function" then
                            Beats.AuditLog("companion_need_suggest", {
                                "speaker=" .. tostring(rec.id),
                                "leader=" .. tostring(leader.key),
                                "need=" .. tostring(moodleHit.need),
                                "intensity=" .. tostring(moodleHit.intensity),
                            })
                        end
                        return true
                    end
                end
            end
        end
        return false
    end

    -- Lightweight local-bubble-only watcher for player moodle care and Knox symptom FX.
    -- Strictly avoids scanning NPC self-needs or GroupItemShare (which are event-driven
    -- from PNC_NeedsScheduler via Beats.OnCompanionNeedUpdated).
    function Beats.CheckLeaderMoodlesAndKnoxFX(at)
        local now = nowMs(at)
        if now < (lastMoodleKnoxCheckAt + CHECK_COOLDOWN_MS) then return false end
        lastMoodleKnoxCheckAt = now

        local localNPCs = queryLocalBubbleNPCs(12, 16)
        if #localNPCs == 0 then return false end

        local acted = false
        for i = 1, #localNPCs do
            local rec = localNPCs[i]
            if isCalmNPC(rec, now) then
                local knoxTier = readNPCKnoxStage(rec)
                if knoxTier then
                    pumpKnoxSymptomFX(rec, knoxTier, now)
                end
                if not acted then
                    local leader = Beats.ResolveLeaderForCompanion(rec)
                    if leader and leader.kind == "player" and leader.key
                        and math.abs((tonumber(rec.z) or 0) - (tonumber(leader.z) or 0)) < 1
                        and distanceSq(rec.x, rec.y, leader.x, leader.y) <= (12 * 12)
                    then
                        if tryLeaderMoodleCare(rec, leader, now) then
                            acted = true
                        end
                    end
                end
            end
        end
        return acted
    end

    return {
        queryLocalBubbleNPCs = queryLocalBubbleNPCs,
        tryLeaderMoodleCare = tryLeaderMoodleCare,
        reset = function()
            lastMoodleKnoxCheckAt = 0
        end,
    }
end

return Sub
