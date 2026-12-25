-- Hoomans -> Core social state synchronization (SyncToCore).

local Adapter = PNC.Persistence.CoreSocial
local Internal = Adapter.Internal
local service = Internal.Service
local clone = Internal.Clone
local hasEntries = Internal.HasEntries
local peekCoreActor = Internal.PeekCoreActor

local function shallowCopy(val)
    if type(val) ~= "table" then return val end
    local res = {}
    for k, v in pairs(val) do res[k] = v end
    return res
end

function Adapter.SyncToCore(record, core, changeSpec, changedTargetKey)
    core = core or PsychopatzCore
    if not core or not core.Actors or not core.Actors.DefaultRegistry then
        return false, "core_registry_unavailable"
    end
    if type(record) ~= "table" or type(record.social) ~= "table" then
        return false, "record_social_missing"
    end
    local actor, actorID = peekCoreActor(record, core)
    if not actor then
        return false, actorID or "core_actor_not_found"
    end

    local Social = service(core)
    if not Social then
        return false, "core_social_unavailable"
    end

    local isTransientView = record.runtimeView == true and record.persist == false
    local runtime = type(record.runtime) == "table" and record.runtime or nil
    local actorSocial = type(actor.social) == "table" and actor.social or nil
    local actorCoreRev = tonumber(actorSocial and actorSocial.revision) or 0
    local syncedRev = runtime and tonumber(runtime._coreSyncedSocialRev) or nil
    local coreDrifted = syncedRev == nil or actorCoreRev > syncedRev
        or (runtime and runtime.coreSocialHydrationPending == true)
        or record.social.authority == "core"

    local singleTargetKey = changedTargetKey
    if singleTargetKey == nil and type(changeSpec) == "table"
        and type(changeSpec.targetKey) == "string" and changeSpec.targetKey ~= ""
    then
        singleTargetKey = changeSpec.targetKey
    end
    local isMemoryRemoval = type(changeSpec) == "table"
        and changeSpec.kind == "memory_removed"
        and type(changeSpec.memoryID) == "string"
    local isFullSync = type(changeSpec) == "table" and changeSpec.fullSync == true
    local useIncrementalEdge = singleTargetKey ~= nil
        and actorSocial ~= nil
        and not coreDrifted
        and not isTransientView
        and not isMemoryRemoval
        and not isFullSync
        and type(record.social.relationships) == "table"
        and type(record.social.relationships[singleTargetKey]) == "table"

    -- Non-destructive Core-first mutation: shallow-copy top-level containers so
    -- untouched relationships/memories are not deep-cloned before registry:Commit
    -- (which performs its own canonical clone/normalize pass).
    local currentSocial
    if actorSocial then
        currentSocial = shallowCopy(actorSocial)
        currentSocial.relationships = shallowCopy(actorSocial.relationships or {})
        currentSocial.extensions = shallowCopy(actorSocial.extensions or {})
        currentSocial.memoryBank = shallowCopy(actorSocial.memoryBank or {})
        currentSocial.recentEventIDs = shallowCopy(actorSocial.recentEventIDs or {})
    else
        currentSocial = Social.NewState()
    end

    -- A newly registered Core actor may legitimately have an empty social
    -- personality while the existing Hoomans record already carries the
    -- authored/generated profile. Seed that empty Core slot once; never let a
    -- stale Hoomans projection replace a non-empty Core-owned personality.
    if not hasEntries(currentSocial.personality)
        and hasEntries(record.social.personality)
    then
        currentSocial.personality = clone(record.social.personality)
    end
    if not hasEntries(currentSocial.personalityOverrides)
        and hasEntries(record.social.personalityOverrides)
    then
        currentSocial.personalityOverrides = clone(record.social.personalityOverrides)
    end

    -- 1. Preserve foreign top-level extensions, update ProjectHoomans top-level
    local conductCopy = clone(record.social.conduct)
    if type(conductCopy) == "table" then
        conductCopy.scores = nil
    end
    currentSocial.extensions.ProjectHoomans = {
        morale = tonumber(record.social.morale) or 0,
        moraleBaseline = tonumber(record.social.moraleBaseline) or 0,
        conduct = conductCopy,
        lastEvaluatedAt = tonumber(record.social.lastEvaluatedAt) or 0,
    }

    -- 2. Non-destructively merge relationships and actor-level memoryBank
    local memoriesMutated = false
    if isMemoryRemoval then
        if type(Social.RemoveMemory) == "function" then
            Social.RemoveMemory(currentSocial, changeSpec.memoryID, "server")
        else
            local filtered = {}
            for _, m in ipairs(currentSocial.memoryBank) do
                local mid = m.id or m.eventID
                if mid ~= changeSpec.memoryID then
                    filtered[#filtered + 1] = m
                end
            end
            currentSocial.memoryBank = filtered
        end
        memoriesMutated = true
    end

    local existingMemoryIDs = nil
    local function ensureMemoryIndex()
        if existingMemoryIDs ~= nil then return existingMemoryIDs end
        existingMemoryIDs = {}
        for _, m in ipairs(currentSocial.memoryBank) do
            local mid = m.id or m.eventID
            if mid then existingMemoryIDs[mid] = true end
        end
        return existingMemoryIDs
    end
    local maxWorldAge = nil

    local function syncRelationshipEdge(targetKey, hoomRel, forceEdge)
        if type(targetKey) ~= "string" or type(hoomRel) ~= "table" then
            return
        end
        local resolvedKey = targetKey
        if currentSocial.aliases and currentSocial.aliases[targetKey] then
            resolvedKey = currentSocial.aliases[targetKey]
        end

        local existingRel = currentSocial.relationships[resolvedKey]
        local hoomRev = tonumber(hoomRel.revision) or 0
        local relRev = tonumber(existingRel and existingRel.revision) or 0
        local hoomMems = type(hoomRel.memories) == "table" and hoomRel.memories or nil
        local hasNewMem = false
        if hoomMems and #hoomMems > 0 then
            local memIdx = ensureMemoryIndex()
            for _, m in ipairs(hoomMems) do
                local mid = m.id or m.eventID
                if mid and not memIdx[mid] then
                    hasNewMem = true
                    break
                end
            end
        end

        -- Skip cloning & bumping revision on untouched edges during full syncs.
        if not forceEdge
            and existingRel ~= nil
            and hoomRev <= relRev
            and not hasNewMem
            and type(existingRel.extensions) == "table"
            and existingRel.extensions.ProjectHoomans ~= nil
        then
            return
        end

        local rel
        if existingRel then
            -- Clone only the mutated edge so actor.social stays immutable prior to commit.
            rel = shallowCopy(existingRel)
            rel.extensions = shallowCopy(existingRel.extensions or {})
            currentSocial.relationships[resolvedKey] = rel
        else
            local createdRel = Social.GetOrCreate(currentSocial, resolvedKey)
            rel = createdRel or currentSocial.relationships[resolvedKey]
        end

        if not rel then return end

        local hoomExt = {
            bond = clone(hoomRel.bond),
            interactionRevision = tonumber(hoomRel.interactionRevision) or 0,
        }
        if isTransientView then
            hoomExt.interactionJournal = clone(hoomRel.interactionJournal)
        end

        if hoomRev >= relRev or forceEdge then
            if hoomRel.approval ~= nil then
                rel.approval = math.max(Social.MIN_APPROVAL or -100,
                    math.min(Social.MAX_APPROVAL or 100, tonumber(hoomRel.approval) or 0))
            end
            if hoomRel.respect ~= nil then
                rel.respect = math.max(Social.MIN_RESPECT or -100,
                    math.min(Social.MAX_RESPECT or 100, tonumber(hoomRel.respect) or 0))
            end
            if hoomRel.familiarity ~= nil then
                rel.familiarity = math.max(Social.MIN_FAMILIARITY or 0,
                    math.min(Social.MAX_FAMILIARITY or 100, tonumber(hoomRel.familiarity) or 0))
            end
            if hoomRel.baselineApproval ~= nil then
                rel.baselineApproval = tonumber(hoomRel.baselineApproval) or 0
            end
            if hoomRel.baselineRespect ~= nil then
                rel.baselineRespect = tonumber(hoomRel.baselineRespect) or 0
            end
            if hoomRel.state ~= nil then rel.state = hoomRel.state end
            if hoomRel.previousState ~= nil then rel.previousState = hoomRel.previousState end
            if hoomRel.cooldowns ~= nil then rel.cooldowns = clone(hoomRel.cooldowns) end
            if hoomRel.saturation ~= nil then rel.saturation = clone(hoomRel.saturation) end
            if hoomRel.lastEvaluatedAt ~= nil then
                rel.lastEvaluatedAt = tonumber(hoomRel.lastEvaluatedAt) or 0
            end
        end

        rel.lastEventAt = math.max(
            tonumber(rel.lastEventAt) or 0,
            tonumber(hoomRel.lastInteractionAt) or 0,
            tonumber(hoomRel.lastEvaluatedAt) or 0
        )

        -- Preserve any foreign adopter extensions (e.g. DynamicTrading)
        rel.extensions = rel.extensions or {}
        if hoomRev >= relRev or forceEdge or not rel.extensions.ProjectHoomans then
            rel.extensions.ProjectHoomans = hoomExt
        end

        rel.memories = nil
        local ageCandidate = tonumber(hoomRel.lastEvaluatedAt) or tonumber(rel.lastEvaluatedAt)
        if ageCandidate ~= nil and (maxWorldAge == nil or ageCandidate > maxWorldAge) then
            maxWorldAge = ageCandidate
        end

        -- Deduplicating memory merge into Core actor-level memoryBank
        if hasNewMem and hoomMems then
            local memIdx = ensureMemoryIndex()
            for _, m in ipairs(hoomMems) do
                local mid = m.id or m.eventID
                if mid and not memIdx[mid] then
                    memIdx[mid] = true
                    memoriesMutated = true
                    local cloned = clone(m)
                    cloned.id = mid
                    cloned.aboutKey = resolvedKey
                    if Social.ConsolidateOrInsertMemory then
                        Social.ConsolidateOrInsertMemory(currentSocial, cloned, {
                            consolidate = false,
                            worldAgeHours = ageCandidate,
                        })
                    else
                        currentSocial.memoryBank[#currentSocial.memoryBank + 1] = cloned
                    end
                end
            end
        end

        rel.revision = math.max(relRev, hoomRev) + 1
    end

    if useIncrementalEdge then
        syncRelationshipEdge(
            singleTargetKey,
            record.social.relationships[singleTargetKey],
            true
        )
    elseif type(record.social.relationships) == "table" then
        for targetKey, hoomRel in pairs(record.social.relationships) do
            syncRelationshipEdge(targetKey, hoomRel, targetKey == singleTargetKey)
        end
    end

    if memoriesMutated or not useIncrementalEdge then
        if Social.PruneMemories then
            Social.PruneMemories(currentSocial, maxWorldAge)
        else
            local maxActorMemories = Social.MAX_ACTOR_MEMORIES or Social.MAX_MEMORIES or 96
            while #currentSocial.memoryBank > maxActorMemories do
                table.remove(currentSocial.memoryBank, 1)
            end
        end
        if type(Social.InvalidateMemoryIndex) == "function" then
            Social.InvalidateMemoryIndex(currentSocial)
        end
    end

    local recordRecent = record.social.recentEventIDs
    if type(recordRecent) == "table" and #recordRecent > 0 then
        local seenRecent = {}
        for _, eid in ipairs(currentSocial.recentEventIDs) do
            seenRecent[eid] = true
        end
        for _, eid in ipairs(recordRecent) do
            if type(eid) == "string" and eid ~= "" and not seenRecent[eid] then
                seenRecent[eid] = true
                currentSocial.recentEventIDs[#currentSocial.recentEventIDs + 1] = eid
            end
        end
        local maxRecent = Social.MAX_RECENT_EVENTS or 128
        while #currentSocial.recentEventIDs > maxRecent do
            table.remove(currentSocial.recentEventIDs, 1)
        end
    end

    currentSocial.revision = (tonumber(currentSocial.revision) or 0) + 1

    local authority = core.Actors.SocialAuthority
    if not authority or type(authority.CommitSocial) ~= "function" then
        return false, "core_social_authority_unavailable"
    end
    local committed, commitReason = authority.CommitSocial(
        actorID,
        currentSocial,
        core,
        actor.revision,
        { returnClone = false }
    )
    if not committed then
        return false, commitReason
    end

    local reg = core.Actors.DefaultRegistry
    local savedActor = committed.social and committed
        or (reg and type(reg.Peek) == "function" and reg:Peek(actorID))
        or nil
    local savedSocial = (savedActor and savedActor.social) or currentSocial

    if useIncrementalEdge then
        -- Core had no unseen external edits prior to this commit, so update
        -- Hoomans' synchronized view in-place instead of rebuilding & normalizing
        -- the entire social graph via FromCoreSocial.
        local resolvedKey = singleTargetKey
        if savedSocial.aliases and savedSocial.aliases[singleTargetKey] then
            resolvedKey = savedSocial.aliases[singleTargetKey]
        end
        local savedRel = type(savedSocial.relationships) == "table"
            and savedSocial.relationships[resolvedKey] or nil
        local localRel = record.social.relationships[singleTargetKey]
        if savedRel and type(localRel) == "table" then
            localRel.revision = tonumber(savedRel.revision) or localRel.revision
            if type(savedRel.extensions) == "table" then
                localRel.extensions = clone(savedRel.extensions)
            end
        end
        record.social.revision = tonumber(savedSocial.revision) or currentSocial.revision
    else
        local refreshed = Adapter.FromCoreSocial(
            savedSocial,
            record.social
        )
        if refreshed then
            record.social = refreshed
        end
    end
    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    record.runtime.coreSocialHydrationPending = nil
    record.runtime._coreSyncedSocialRev = tonumber(
        (type(record.social) == "table" and record.social.revision)
        or (savedActor and savedActor.social and savedActor.social.revision)
        or currentSocial.revision
    ) or 0

    return true
end

