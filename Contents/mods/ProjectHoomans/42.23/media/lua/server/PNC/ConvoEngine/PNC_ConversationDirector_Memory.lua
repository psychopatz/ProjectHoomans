-- Story moments, chronicles, recall providers, interruptions, and recent realization rings.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Memory = {}

local MAX_STORY_GROUPS = 24
local MAX_STORY_MOMENTS = 6
local MAX_CHRONICLE_PER_GROUP = 5
local CHRONICLE_PROMOTE_SALIENCE = 58
local STORY_TTL_MS = 12 * 60 * 1000
local MAX_INTERRUPTED_GROUPS = 16
local INTERRUPTION_TTL_MS = 60000
local MAX_RECENT_LINE_SPEAKERS = 64
local MAX_RECENT_LINES_PER_SPEAKER = 16

local function compareStringAsc(a, b)
    if type(a) == "number" and type(b) == "number" then return a < b end
    return tostring(a) < tostring(b)
end

function Memory.attach(Director, deps)
    local nowMs = deps.nowMs
    local lruPut = deps.lruPut
    local sortList = deps.sortList

    local storyMoments, storyGroupOrder = {}, {}
    local groupChronicles, chronicleGroupOrder = {}, {}
    local interruptedThreads, interruptedOrder = {}, {}
    local recentLinesBySpeaker, recentLineSpeakerOrder = {}, {}
    local storyRecallProviders = {}
    local storyRecallProviderOrder = {}

    function Director.PromoteToChronicle(groupKey, moment, at)
        if type(moment) ~= "table" then return false end
        local gKey = tostring(groupKey or "global")
        local kind = tostring(moment.kind or "event")
        local ring = groupChronicles[gKey]
        if not ring then
            ring = {}
            lruPut(groupChronicles, chronicleGroupOrder, gKey, ring, MAX_STORY_GROUPS)
        end
        for i = #ring, 1, -1 do
            if ring[i].kind == kind then
                table.remove(ring, i)
            end
        end
        while #ring >= MAX_CHRONICLE_PER_GROUP do
            table.remove(ring, 1)
        end
        ring[#ring + 1] = {
            kind = kind,
            topic = tostring(moment.topic or "world_event"),
            actorId = moment.actorId and tostring(moment.actorId) or nil,
            salience = tonumber(moment.salience) or CHRONICLE_PROMOTE_SALIENCE,
            at = nowMs(at),
        }
        return true
    end

    function Director.GetChronicle(groupKey)
        local gKey = tostring(groupKey or "global")
        local ring = groupChronicles[gKey]
        local out = {}
        if type(ring) ~= "table" then return out end
        for i = #ring, 1, -1 do
            out[#out + 1] = ring[i]
        end
        return out
    end

    function Director.RecordStoryMoment(groupKey, moment, at)
        if type(moment) ~= "table" then return false end
        local now = nowMs(at)
        local gKey = tostring(groupKey or "global")
        local ring = storyMoments[gKey]
        if not ring then
            ring = {}
            lruPut(storyMoments, storyGroupOrder, gKey, ring, MAX_STORY_GROUPS)
        end
        while #ring >= MAX_STORY_MOMENTS do
            table.remove(ring, 1)
        end
        local entry = {
            kind = tostring(moment.kind or "event"),
            topic = tostring(moment.topic or "world_event"),
            actorId = moment.actorId and tostring(moment.actorId) or nil,
            valence = tonumber(moment.valence) or 0,
            salience = tonumber(moment.salience) or 50,
            meta = type(moment.meta) == "table" and moment.meta or nil,
            at = now,
            expiresAt = now + (tonumber(moment.ttlMs) or STORY_TTL_MS),
        }
        ring[#ring + 1] = entry
        if entry.salience >= CHRONICLE_PROMOTE_SALIENCE or moment.chronicle == true then
            Director.PromoteToChronicle(gKey, entry, now)
        end
        if PNC and PNC.PerformanceScalingDiagnostics
            and PNC.PerformanceScalingDiagnostics.BeatsAuditEnabled == true
            and PNC.PerformanceScalingDiagnostics.LogBeatsAudit
        then
            PNC.PerformanceScalingDiagnostics.LogBeatsAudit("director_story_moment", {
                "group=" .. gKey,
                "kind=" .. tostring(moment.kind or "event"),
                "topic=" .. tostring(moment.topic or "world_event"),
                "actor=" .. tostring(moment.actorId or "nil"),
                "salience=" .. tostring(tonumber(moment.salience) or 50),
            })
        end
        return true
    end

    function Director.GetRecentStoryMoment(groupKey, at)
        local now = nowMs(at)
        local gKey = tostring(groupKey or "world:nearby")
        local ring = storyMoments[gKey]
        if type(ring) ~= "table" then return nil end
        for i = #ring, 1, -1 do
            local m = ring[i]
            if type(m) == "table" and now < (tonumber(m.expiresAt) or 0) then
                return m
            end
        end
        return nil
    end

    function Director.GatherStoryRecall(groupKey, members, playerKey, at)
        local now = nowMs(at)
        local out = {}
        local gKey = tostring(groupKey or "global")
        local ring = storyMoments[gKey]
        if type(ring) == "table" then
            for i = #ring, 1, -1 do
                local m = ring[i]
                if now < (tonumber(m.expiresAt) or 0) then
                    out[#out + 1] = {
                        source = "short_term",
                        kind = m.kind,
                        topic = m.topic,
                        actorId = m.actorId,
                        valence = m.valence,
                        salience = m.salience,
                        meta = m.meta,
                        ageMs = math.max(0, now - (tonumber(m.at) or now)),
                    }
                    if #out >= 4 then break end
                end
            end
        end
        local wkg = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
        if #out < 4 and wkg and type(wkg.QueryActorFacts) == "function"
            and type(members) == "table" and members[1]
        then
            local ok, facts = pcall(wkg.QueryActorFacts, members[1].actorID or members[1].id, { limit = 4 })
            if ok and type(facts) == "table" then
                for i = 1, #facts do
                    local f = facts[i]
                    if type(f) == "table" and f.factKind then
                        out[#out + 1] = {
                            source = "world_knowledge",
                            kind = tostring(f.factKind),
                            topic = tostring(f.factKind),
                            salience = math.floor((tonumber(f.salience) or 0.5) * 80),
                            valence = 0,
                            factID = f.factID,
                        }
                        if #out >= 4 then break end
                    end
                end
            end
        end
        if #out < 4 and #storyRecallProviderOrder > 0 then
            for pi = 1, #storyRecallProviderOrder do
                if #out >= 4 then break end
                local pid = storyRecallProviderOrder[pi]
                local fn = storyRecallProviders[pid]
                if type(fn) == "function" then
                    local ok, items = pcall(fn, gKey, members, playerKey, now)
                    if ok and type(items) == "table" then
                        for ii = 1, #items do
                            local item = items[ii]
                            if type(item) == "table" and item.topic then
                                out[#out + 1] = {
                                    source = tostring(item.source or pid),
                                    kind = tostring(item.kind or item.topic),
                                    topic = tostring(item.topic),
                                    actorId = item.actorId and tostring(item.actorId) or nil,
                                    valence = tonumber(item.valence) or 0,
                                    salience = tonumber(item.salience) or 50,
                                    ageMs = tonumber(item.ageMs) or 0,
                                }
                                if #out >= 4 then break end
                            end
                        end
                    end
                end
            end
        end
        return out
    end

    function Director.RegisterStoryRecallProvider(id, fn)
        id = tostring(id or "")
        if id == "" or type(fn) ~= "function" then return false end
        if storyRecallProviders[id] == nil then
            storyRecallProviderOrder[#storyRecallProviderOrder + 1] = id
            sortList(storyRecallProviderOrder, compareStringAsc)
        end
        storyRecallProviders[id] = fn
        return true
    end

    function Director.UnregisterStoryRecallProvider(id)
        id = tostring(id or "")
        if storyRecallProviders[id] == nil then return false end
        storyRecallProviders[id] = nil
        for i = #storyRecallProviderOrder, 1, -1 do
            if storyRecallProviderOrder[i] == id then
                table.remove(storyRecallProviderOrder, i)
                break
            end
        end
        return true
    end

    function Director.RecordInterruption(groupKey, info, at)
        groupKey = tostring(groupKey or "")
        if groupKey == "" or type(info) ~= "table" or not info.topic then return false end
        local now = nowMs(at)
        lruPut(interruptedThreads, interruptedOrder, groupKey, {
            topic = tostring(info.topic),
            speakerID = info.speakerID and tostring(info.speakerID) or nil,
            reason = tostring(info.reason or "interrupted"),
            recordedAt = now,
            expiresAt = now + (tonumber(info.ttlMs) or INTERRUPTION_TTL_MS),
        }, MAX_INTERRUPTED_GROUPS)
        return true
    end

    function Director.ConsumeInterruption(groupKey, at)
        groupKey = tostring(groupKey or "")
        local entry = interruptedThreads[groupKey]
        if type(entry) ~= "table" then return nil end
        interruptedThreads[groupKey] = nil
        local now = nowMs(at)
        if now > (tonumber(entry.expiresAt) or 0) then
            return nil
        end
        return entry
    end

    function Director.RecordRecentRealization(speakerID, lineKey)
        speakerID = tostring(speakerID or "")
        lineKey = tostring(lineKey or "")
        if speakerID == "" or lineKey == "" then return false end
        local bucket = recentLinesBySpeaker[speakerID]
        if not bucket then
            while #recentLineSpeakerOrder >= MAX_RECENT_LINE_SPEAKERS do
                local oldest = table.remove(recentLineSpeakerOrder, 1)
                recentLinesBySpeaker[oldest] = nil
            end
            bucket = { order = {}, set = {} }
            recentLinesBySpeaker[speakerID] = bucket
            recentLineSpeakerOrder[#recentLineSpeakerOrder + 1] = speakerID
        end
        if bucket.set[lineKey] then
            for i = #bucket.order, 1, -1 do
                if bucket.order[i] == lineKey then
                    table.remove(bucket.order, i)
                    break
                end
            end
        else
            while #bucket.order >= MAX_RECENT_LINES_PER_SPEAKER do
                local evicted = table.remove(bucket.order, 1)
                bucket.set[evicted] = nil
            end
            bucket.set[lineKey] = true
        end
        bucket.order[#bucket.order + 1] = lineKey
        return true
    end

    function Director.HasRecentRealization(speakerID, lineKey)
        speakerID = tostring(speakerID or "")
        lineKey = tostring(lineKey or "")
        if speakerID == "" or lineKey == "" then return false end
        local bucket = recentLinesBySpeaker[speakerID]
        return bucket ~= nil and bucket.set[lineKey] == true
    end

    function Director.GetRecentRealizations(speakerID)
        local bucket = recentLinesBySpeaker[tostring(speakerID or "")]
        if not bucket then return {} end
        local out = {}
        for i = 1, #bucket.order do
            out[i] = bucket.order[i]
        end
        return out
    end

    return {
        reset = function()
            storyMoments, storyGroupOrder = {}, {}
            groupChronicles, chronicleGroupOrder = {}, {}
            interruptedThreads, interruptedOrder = {}, {}
            recentLinesBySpeaker, recentLineSpeakerOrder = {}, {}
        end,
        storyCounts = function(now)
            local activeStoryMoments = 0
            for i = 1, #storyGroupOrder do
                local ring = storyMoments[storyGroupOrder[i]]
                if type(ring) == "table" then
                    for j = 1, #ring do
                        if now < (tonumber(ring[j].expiresAt) or 0) then
                            activeStoryMoments = activeStoryMoments + 1
                        end
                    end
                end
            end
            return #storyGroupOrder, activeStoryMoments
        end,
    }
end

return Memory
