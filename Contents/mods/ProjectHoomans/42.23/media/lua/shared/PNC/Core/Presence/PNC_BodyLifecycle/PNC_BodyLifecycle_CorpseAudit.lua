-- Pending corpse finalization and bounded lightweight death-marker audits.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.BodyLifecycle = PNC.BodyLifecycle or {}
PNC.BodyLifecycle.Internal = PNC.BodyLifecycle.Internal or {}

local Lifecycle = PNC.BodyLifecycle
local Internal = Lifecycle.Internal
local Core = PNC.Core
local Const = PNC.Const

function Internal.pumpPendingCorpses()
    local cell = getCell and getCell() or nil
    local i
    local pending
    local record
    local square
    local found
    if not cell then
        return
    end
    for i = #Lifecycle.PendingCorpses, 1, -1 do
        pending = Lifecycle.PendingCorpses[i]
        pending.attempts = (tonumber(pending.attempts) or 0) + 1
        record = Internal.registry() and Internal.registry().GetDeathMarker
            and Internal.registry().GetDeathMarker(pending.npcId)
            or Internal.registry() and Internal.registry().Get
                and Internal.registry().Get(pending.npcId) or nil
        square = cell:getGridSquare(pending.x, pending.y, pending.z)
        found = nil
        Internal.forEachCorpse(square, function(corpse)
            local modData = corpse.getModData and corpse:getModData() or nil
            local markerId = modData and (
                modData.PNC_DeathMarkerID or modData.PNC_UUID
            ) or nil
            if not found and markerId
                and tostring(markerId) == tostring(pending.npcId)
            then
                found = corpse
            end
        end)
        if found and record then
            if Internal.removeManagedIdentityItems then
                Internal.removeManagedIdentityItems(found)
            end
            if Internal.ensureCorpseIdentityCard then
                Internal.ensureCorpseIdentityCard(record, found)
            end
            if Internal.ensureCorpseFactionDogTag then
                Internal.ensureCorpseFactionDogTag(record, found)
            end
            Internal.applyCorpseWornItems(found, pending.wornEntries)
            Internal.stampCorpse(record, found, pending.token)
            if Internal.markCorpseContainersExplored then
                Internal.markCorpseContainersExplored(found)
            end
            Internal.announceCorpse(found)
            if PNC.CorpseAwareness
                and PNC.CorpseAwareness.ObserveCorpse
            then
                PNC.CorpseAwareness.ObserveCorpse(record, found)
            end
            table.remove(Lifecycle.PendingCorpses, i)
        elseif pending.attempts >= 8 then
            if record then
                local state = Internal.registry().GetDeathMarkerRuntime
                    and Internal.registry().GetDeathMarkerRuntime(record.id)
                    or Internal.ensureRuntime(record)
                state.corpseState = "missing"
                if record.runtime then
                    Internal.mark(record, "corpse", "missing",
                        "corpse_finalize_timeout", "corpse_not_found")
                end
            end
            table.remove(Lifecycle.PendingCorpses, i)
        end
    end
end

function Internal.auditCorpseRecord(record)
    local cell = getCell and getCell() or nil
    local square
    local accepted
    local token
    local state
    local now
    local markerId
    local duplicates = {}
    local previousCorpseState
    local identityCardCreated = false
    local factionDogTagChanged = false
    if not cell or not record then
        return
    end
    state = Internal.registry() and Internal.registry().GetDeathMarkerRuntime
        and Internal.registry().GetDeathMarkerRuntime(record.id)
        or Internal.ensureRuntime(record)
    now = Core.Now()
    previousCorpseState = state.corpseState
    if PNC.CorpseHaulService
        and PNC.CorpseHaulService.IsRecordProtected
        and PNC.CorpseHaulService.IsRecordProtected(record)
    then
        state.corpseState = "hauling"
        state.missingSinceAt = 0
        return
    end
    local baseX = math.floor(tonumber(record.x) or 0)
    local baseY = math.floor(tonumber(record.y) or 0)
    local baseZ = math.floor(tonumber(record.z) or 0)
    square = cell:getGridSquare(baseX, baseY, baseZ)
    if not square then
        state.corpseState = "unloaded"
        return
    end
    token = record.corpseToken
        or record.corpse and record.corpse.token
    token = token and tostring(token) or nil
    local function scanSquare(sq)
        if not sq then return end
        Internal.forEachCorpse(sq, function(corpse)
            local modData = corpse.getModData and corpse:getModData() or nil
            local corpseId = modData
                and (modData.PNC_DeathMarkerID or modData.PNC_UUID) or nil
            local corpseToken = modData and modData.PNC_CorpseToken and tostring(modData.PNC_CorpseToken) or nil
            corpseId = corpseId and tostring(corpseId) or nil
            if corpseId == tostring(record.id)
                and (not token or not corpseToken or corpseToken == token)
            then
                if not token then
                    token = corpseToken or Core.GenerateID("corpse")
                    record.corpseToken = token
                end
                if not accepted then
                    accepted = corpse
                    markerId = modData and modData.PNC_DeathMarkerID or nil
                    if tostring(markerId or "") ~= tostring(record.id) then
                        Internal.stampCorpse(record, corpse, token)
                    end
                else
                    duplicates[#duplicates + 1] = corpse
                end
            end
        end)
    end
    scanSquare(square)
    -- 3x3 fallback recovery: ragdoll settle, fence falls, or dragging can shift
    -- an IsoDeadBody by 1 tile. Recover it and sync marker coordinates instead
    -- of marking the corpse missing and losing Knox reanimation.
    if not accepted then
        for dx = -1, 1 do
            for dy = -1, 1 do
                if dx ~= 0 or dy ~= 0 then
                    local adj = cell:getGridSquare(baseX + dx, baseY + dy, baseZ)
                    if adj then
                        scanSquare(adj)
                        if accepted then
                            local nx = accepted.getX and tonumber(accepted:getX()) or (baseX + dx + 0.5)
                            local ny = accepted.getY and tonumber(accepted:getY()) or (baseY + dy + 0.5)
                            record.x = nx
                            record.y = ny
                            if type(record.corpse) == "table" then
                                record.corpse.x = nx
                                record.corpse.y = ny
                            end
                            break
                        end
                    end
                end
            end
            if accepted then break end
        end
    end
    for _, duplicate in ipairs(duplicates) do
        -- Keep one marker-matched engine object. Extra bodies are independent
        -- render/network entries (often carrying the same inventory), so
        -- leaving them in the square produces the dark duplicate shadow and
        -- makes corpse lookup nondeterministic.
        Internal.removeCorpse(duplicate)
    end
    if accepted and Internal.markCorpseContainersExplored then
        Internal.markCorpseContainersExplored(accepted)
    end
    if accepted and Internal.ensureCorpseIdentityCard then
        local removed = Internal.removeManagedIdentityItems
            and Internal.removeManagedIdentityItems(accepted) or 0
        local _, _, _, changed =
            Internal.ensureCorpseIdentityCard(record, accepted)
        identityCardCreated = changed == true or removed > 0
    end
    if accepted and Internal.ensureCorpseFactionDogTag then
        local _, _, _, changed =
            Internal.ensureCorpseFactionDogTag(record, accepted)
        factionDogTagChanged = changed == true
    end
    if accepted and Lifecycle.IsReanimationDue
        and Lifecycle.IsReanimationDue(record)
        and Lifecycle.SpawnReanimatedZombie
    then
        local spawned = Lifecycle.SpawnReanimatedZombie(record, accepted)
        if spawned then return end
        if identityCardCreated or factionDogTagChanged then
            Internal.transmitCorpseState(accepted)
            identityCardCreated = false
            factionDogTagChanged = false
        end
        if state.corpseState == "reanimation_retry" then return end
    end
    if accepted then
        if identityCardCreated or factionDogTagChanged then
            Internal.transmitCorpseState(accepted)
        end
        if PNC.CorpseAwareness
            and PNC.CorpseAwareness.ObserveCorpse
        then
            PNC.CorpseAwareness.ObserveCorpse(record, accepted)
        end
        state.corpseState = "inert_loaded"
        state.missingSinceAt = 0
        return
    end
    state.corpseState = "missing"
    state.missingSinceAt = (tonumber(state.missingSinceAt) or 0) > 0
        and state.missingSinceAt or now
    if (previousCorpseState == "inert_loaded"
        or now - state.missingSinceAt
            >= (tonumber(Const.DEATH_MARKER_MISSING_GRACE_MS) or 5000))
        and Internal.registry() and Internal.registry().RemoveDeathMarker
    then
        Internal.registry().RemoveDeathMarker(record.id, "corpse_collected")
    end
end

local function _sortCmp1(a, b)
    return tostring(a.id or "") < tostring(b.id or "")
end

function Internal.auditCorpseBatch(reg)
    local dead = {}
    local batchSize = math.max(1, tonumber(Const.CORPSE_AUDIT_BATCH_SIZE) or 12)
    local startAt
    local count
    local i
    if reg.ForEachDeathMarker then
        reg.ForEachDeathMarker(function(candidate)
            dead[#dead + 1] = candidate
        end)
    else
        reg.ForEach(function(candidate)
            if candidate.alive == false then dead[#dead + 1] = candidate end
        end)
    end
    if #dead <= 0 then
        Lifecycle.CorpseAuditCursor = 1
        return
    end
    PC_Util.sort(dead, _sortCmp1)
    startAt = math.max(1, math.min(#dead, tonumber(Lifecycle.CorpseAuditCursor) or 1))
    count = math.min(batchSize, #dead)
    for i = 0, count - 1 do
        Internal.auditCorpseRecord(dead[((startAt - 1 + i) % #dead) + 1])
    end
    Lifecycle.CorpseAuditCursor = ((startAt - 1 + count) % #dead) + 1
end
