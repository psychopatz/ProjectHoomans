-- On-demand corpse & reanimated-zombie beat-trigger collector for
-- Psychopatz Preview Hub -> Hoomans Perception.
-- Strictly event/refresh driven (zero OnTick loops) and reuses
-- PsychopatzCore.WorldOutline for native IsoObject outlining.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and PsychopatzCore.RuntimeRole.AllowsClientCode
    and not PsychopatzCore.RuntimeRole.AllowsClientCode()
then return end

PNC = PNC or {}
PNC.PerceptionDebug = PNC.PerceptionDebug or {}

local CorpseTriggers = PNC.PerceptionDebug.CorpseTriggers or {}
PNC.PerceptionDebug.CorpseTriggers = CorpseTriggers

local okOutline, WorldOutline = pcall(require, "PsychopatzCore/Preview/PC_WorldOutline")
WorldOutline = okOutline and WorldOutline or (PsychopatzCore and PsychopatzCore.WorldOutline or nil)
local okProfile, ActorProfile = pcall(require, "PNC/ConvoEngine/ActorDialogueProfile")
ActorProfile = okProfile and ActorProfile or (PNC.ConvoEngine and PNC.ConvoEngine.ActorDialogueProfile or nil)

CorpseTriggers.HandlesByKey = CorpseTriggers.HandlesByKey or {}

CorpseTriggers.COLORS = {
    reanimated_live = { r = 1.00, g = 0.16, b = 0.45, a = 1.00 },
    reanimated_fallen = { r = 0.85, g = 0.25, b = 0.85, a = 1.00 },
    corpse_infected = { r = 1.00, g = 0.58, b = 0.10, a = 1.00 },
    corpse_named = { r = 0.35, g = 0.82, b = 1.00, a = 1.00 },
}

local WITNESS_RADIUS = 18
local WITNESS_RADIUS_SQ = WITNESS_RADIUS * WITNESS_RADIUS

local function nowMs()
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    if type(getTimeInMillis) == "function" then return tonumber(getTimeInMillis()) or 0 end
    return 0
end

local function inspectCardFallback(obj)
    if not obj then return nil end
    if PNC.BodyLifecycle and type(PNC.BodyLifecycle.ExtractIdentityFromContainer) == "function" then
        local ok, info = pcall(PNC.BodyLifecycle.ExtractIdentityFromContainer, obj)
        if ok and type(info) == "table" and info.id then
            return info
        end
    end
    local inv = (obj.getContainer and obj:getContainer())
        or (obj.getInventory and obj:getInventory())
        or nil
    local items = inv and inv.getItems and inv:getItems() or nil
    if not items or not items.size or not items.get then return nil end
    local count = math.min(tonumber(items:size()) or 0, 64)
    local card = nil
    local dogTagFaction = nil
    for idx = 0, count - 1 do
        local item = items:get(idx)
        local imd = item and item.getModData and item:getModData() or nil
        if type(imd) == "table" then
            if imd.PNC_IDCard == true
                and imd.PNC_IDCardNPCId ~= nil and tostring(imd.PNC_IDCardNPCId) ~= ""
            then
                card = {
                    id = tostring(imd.PNC_IDCardNPCId),
                    name = tostring(imd.PNC_IDCardNPCName or "Unknown NPC"),
                    factionID = imd.PNC_IDCardFactionId and tostring(imd.PNC_IDCardFactionId) or nil,
                    ownerOnlineID = imd.PNC_IDCardOwnerOnlineID ~= nil and tonumber(imd.PNC_IDCardOwnerOnlineID) or nil,
                    ownerUsername = imd.PNC_IDCardOwnerUsername and tostring(imd.PNC_IDCardOwnerUsername) or nil,
                    colonyOwned = imd.PNC_IDCardColonyOwned == true,
                }
            elseif imd.PNC_FactionDogTag == true
                and imd.PNC_FactionDogTagFactionId ~= nil
                and tostring(imd.PNC_FactionDogTagFactionId) ~= ""
            then
                dogTagFaction = tostring(imd.PNC_FactionDogTagFactionId)
            end
        end
    end
    if card and (not card.factionID or card.factionID == "") and dogTagFaction then
        card.factionID = dogTagFaction
    end
    return card
end

local function collectLiveNPCs(vx, vy, vz)
    local list = {}
    if PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        local near = PNC.SpatialIndex.QueryNPCs(vx, vy, WITNESS_RADIUS) or {}
        for i = 1, #near do list[#list + 1] = near[i] end
        return list
    end
    if PNC.Registry and type(PNC.Registry.ForEachLive) == "function" then
        PNC.Registry.ForEachLive(function(rec)
            if type(rec) == "table" and rec.alive ~= false then
                local rx, ry, rz = tonumber(rec.x), tonumber(rec.y), tonumber(rec.z) or 0
                if rx and ry and math.abs(rz - vz) <= 1 then
                    local dx, dy = rx - vx, ry - vy
                    if (dx * dx + dy * dy) <= WITNESS_RADIUS_SQ then
                        list[#list + 1] = rec
                    end
                end
            end
        end)
    end
    return list
end

local function summarizeWitnesses(victim, obj, vx, vy, vz, now, isReanimated)
    local npcs = collectLiveNPCs(vx, vy, vz)
    local lines = {}
    local readyCount = 0
    local canSeeFn = PNC.Perception and type(PNC.Perception.CanSeeWorldObject) == "function"
        and PNC.Perception.CanSeeWorldObject or nil
    local constraints = PNC.CombatConstraints
    local vid = tostring(victim.id or "")
    for i = 1, #npcs do
        local rec = npcs[i]
        if type(rec) == "table" and rec.alive ~= false and tostring(rec.id or "") ~= vid then
            local rx, ry, rz = tonumber(rec.x) or vx, tonumber(rec.y) or vy, tonumber(rec.z) or vz
            local dSq = ((rx - vx) ^ 2) + ((ry - vy) ^ 2)
            if math.abs(rz - vz) <= 1 and dSq <= WITNESS_RADIUS_SQ then
                local dist = math.sqrt(dSq)
                local bond = ActorProfile and type(ActorProfile.ResolveBond) == "function"
                    and ActorProfile.ResolveBond(rec, victim)
                    or { bondTier = "default" }
                local incap = rec.health and rec.health.state == "incapacitated"
                local sees = nil
                if obj and canSeeFn then
                    local okS, val = pcall(canSeeFn, rec, obj)
                    if okS then sees = val == true end
                end
                local status
                if incap then
                    status = "INCAPACITATED"
                else
                    readyCount = readyCount + 1
                    status = sees == false and "NO_LOS" or "READY"
                end
                local extra = ""
                if isReanimated then
                    local seenEntry = rec.runtime and rec.runtime.seenReanimatedIds
                        and rec.runtime.seenReanimatedIds[vid] or nil
                    if type(seenEntry) == "table" then
                        local remSec = math.max(0, math.floor((45000 - (now - (tonumber(seenEntry.at) or 0))) / 1000))
                        extra = string.format(" | seen=%dx(cd=%ds)", tonumber(seenEntry.count) or 1, remSec)
                    elseif seenEntry ~= nil then
                        extra = " | seen=1x"
                    end
                    if constraints and type(constraints.WasResolved) == "function" and obj then
                        local oid = nil
                        if type(obj.getOnlineID) == "function" then
                            local okO, val = pcall(obj.getOnlineID, obj)
                            if okO then oid = val end
                        end
                        local zKey = "zombie:" .. tostring(oid or vid)
                        if constraints.WasResolved(rec, zKey, now, 60000) then
                            extra = extra .. " | hesit=COOLDOWN"
                        end
                    end
                end
                local wName = tostring(rec.name or rec.displayName or rec.id)
                lines[#lines + 1] = string.format("%s (%.1fm, %s, %s%s)",
                    wName, dist, tostring(bond.bondTier or "default"), status, extra)
            end
        end
    end
    return lines, readyCount
end

local function makeEntry(kind, key, obj, x, y, z, victim, extraFacts)
    CorpseTriggers.HandlesByKey[key] = obj
    local facts = {
        corpseTrigger = true,
        corpseTriggerKind = kind,
        nativeName = extraFacts.displayTitle,
        semanticName = extraFacts.semanticLabel,
        victimId = victim.id,
        victimName = victim.name,
        factionID = victim.factionID or "none",
        identitySource = extraFacts.identitySource or "ModData",
        triggerState = extraFacts.triggerState or "unknown",
        eligibleBeats = extraFacts.eligibleBeats or {},
        witnessSummary = extraFacts.witnessSummary or {},
        witnessCount = tonumber(extraFacts.witnessCount) or 0,
        blockerReason = extraFacts.blockerReason,
        reanimateCountdownSec = extraFacts.reanimateCountdownSec,
        corpseToken = extraFacts.corpseToken,
        usage = extraFacts.usage or { "Beat Trigger" },
        semanticKinds = { kind },
    }
    return {
        x = x,
        y = y,
        z = z,
        objectKey = key,
        targetID = key,
        resourceKey = "corpse_trigger:" .. tostring(victim.id),
        metadata = {
            objectName = kind,
            spriteName = extraFacts.spriteLabel or kind,
        },
        facts = facts,
        source = "corpse_trigger_debug",
    }
end

function CorpseTriggers.Collect(cell, originX, originY, originZ, radius)
    CorpseTriggers.HandlesByKey = {}
    if not cell or originX == nil or originY == nil then return {} end
    local r = math.max(1, math.min(24, math.floor(tonumber(radius) or 18)))
    local oz = math.floor(tonumber(originZ) or 0)
    local ox = math.floor(tonumber(originX) or 0)
    local oy = math.floor(tonumber(originY) or 0)
    local rSq = r * r
    local now = nowMs()
    local results = {}
    local seenKeys = {}

    -- 1. Scan loaded squares for named NPC corpses, infected pending-reanimation
    --    corpses, and fallen/re-killed reanimated zombie corpses.
    if type(cell.getGridSquare) == "function" then
        for dx = -r, r do
            for dy = -r, r do
                if (dx * dx + dy * dy) <= rSq then
                    local sq = cell:getGridSquare(ox + dx, oy + dy, oz)
                    local corpses = sq and sq.getDeadBodys and sq:getDeadBodys() or nil
                    local count = corpses and corpses.size and tonumber(corpses:size()) or 0
                    for idx = 0, count - 1 do
                        local corpse = corpses:get(idx)
                        local md = corpse and corpse.getModData and corpse:getModData() or nil
                        local reanimFrom = type(md) == "table" and md.PNC_ReanimatedFrom or nil
                        local markerId = type(md) == "table" and (md.PNC_DeathMarkerID or md.PNC_UUID) or nil
                        local idSource = "ModData"
                        local cardInfo = nil
                        if (not reanimFrom or tostring(reanimFrom) == "")
                            and (not markerId or tostring(markerId) == "")
                        then
                            cardInfo = inspectCardFallback(corpse)
                            if cardInfo then
                                markerId = cardInfo.id
                                idSource = "PNC_IDCard"
                            end
                        end
                        local isFallenTurned = reanimFrom ~= nil and tostring(reanimFrom) ~= ""
                        local vid = isFallenTurned and tostring(reanimFrom) or (markerId and tostring(markerId) or nil)
                        if vid and vid ~= "" then
                            local cx = (corpse.getX and tonumber(corpse:getX())) or (ox + dx + 0.5)
                            local cy = (corpse.getY and tonumber(corpse:getY())) or (oy + dy + 0.5)
                            local cz = (corpse.getZ and tonumber(corpse:getZ())) or oz
                            local marker = PNC.Registry and PNC.Registry.GetDeathMarker
                                and PNC.Registry.GetDeathMarker(vid) or nil
                            local mState = PNC.Registry and PNC.Registry.GetDeathMarkerRuntime
                                and PNC.Registry.GetDeathMarkerRuntime(vid) or nil
                            local infected = (marker and marker.infected == true)
                                or (type(md) == "table" and md.PNC_Infected == true)
                            local vName = tostring(
                                (type(md) == "table" and (md.PNC_ReanimatedName or md.PNC_DeathName))
                                or (marker and marker.name)
                                or (cardInfo and cardInfo.name)
                                or "Unknown NPC"
                            )
                            local victim = {
                                id = vid,
                                name = vName,
                                factionID = (type(md) == "table" and (md.PNC_ReanimatedFactionId or md.PNC_FactionID))
                                    or (marker and marker.factionID)
                                    or (cardInfo and cardInfo.factionID),
                                ownerOnlineID = (type(md) == "table" and (md.PNC_ReanimatedOwnerOnlineID or md.PNC_OwnerOnlineID))
                                    or (marker and marker.ownerOnlineID)
                                    or (cardInfo and cardInfo.ownerOnlineID),
                                ownerUsername = (type(md) == "table" and (md.PNC_ReanimatedOwnerUsername or md.PNC_OwnerUsername))
                                    or (marker and marker.ownerUsername)
                                    or (cardInfo and cardInfo.ownerUsername),
                                colonyOwned = (type(md) == "table" and (md.PNC_ReanimatedColonyOwned == true or md.PNC_ColonyOwned == true))
                                    or (marker and marker.colonyOwned == true)
                                    or (cardInfo and cardInfo.colonyOwned == true),
                            }
                            local kind = isFallenTurned and "reanimated_fallen"
                                or (infected and "corpse_infected" or "corpse_named")
                            local key = kind .. ":" .. vid .. ":" .. tostring(math.floor(cx)) .. ":" .. tostring(math.floor(cy))
                            if not seenKeys[key] then
                                seenKeys[key] = true
                                local witnesses, readyCount = summarizeWitnesses(victim, corpse, cx, cy, cz, now, isFallenTurned)
                                local reanimSec = nil
                                if infected and mState and tonumber(mState.reanimateAt) and tonumber(mState.reanimateAt) > 0 then
                                    reanimSec = math.max(0, (tonumber(mState.reanimateAt) - now) / 1000)
                                end
                                local beats = isFallenTurned
                                    and { "combat.ally_mercy_kill", "ambient.mourning_witness" }
                                    or (infected and { "combat.ally_death_witness", "combat.ally_reanimated", "ambient.mourning_witness" }
                                        or { "combat.ally_death_witness", "ambient.mourning_witness" })
                                local blocker = readyCount == 0 and "no_witness_in_18t" or nil
                                local stateStr = isFallenTurned and "FALLEN_REANIMATED"
                                    or (infected and (reanimSec and string.format("INFECTED (reanim in %.1fs)", reanimSec) or "INFECTED_PENDING")
                                        or "NAMED_CORPSE")
                                results[#results + 1] = makeEntry(kind, key, corpse, cx, cy, cz, victim, {
                                    displayTitle = isFallenTurned and ("Fallen Turned: " .. vName)
                                        or (infected and ("Infected Corpse: " .. vName) or ("Corpse: " .. vName)),
                                    semanticLabel = kind,
                                    identitySource = idSource,
                                    triggerState = stateStr,
                                    eligibleBeats = beats,
                                    witnessSummary = witnesses,
                                    witnessCount = readyCount,
                                    blockerReason = blocker,
                                    reanimateCountdownSec = reanimSec,
                                    corpseToken = type(md) == "table" and md.PNC_CorpseToken or (marker and marker.corpseToken),
                                    usage = isFallenTurned and { "Fallen Turned Zed" }
                                        or (infected and { "Reanimation Trigger" } or { "Death / Mourning Trigger" }),
                                })
                            end
                        end
                    end
                end
            end
        end
    end

    -- 2. Scan live zombies in cell for reanimated former NPCs (standing,
    --    walking, crawling, or floored).
    local zList = cell.getZombieList and cell:getZombieList() or nil
    local zCount = zList and zList.size and tonumber(zList:size()) or 0
    for idx = 0, zCount - 1 do
        local zObj = zList:get(idx)
        if zObj and (not zObj.isDead or zObj:isDead() ~= true) then
            local md = zObj.getModData and zObj:getModData() or nil
            if type(md) == "table" and md.PNC_NPC ~= true then
                local zx = zObj.getX and tonumber(zObj:getX()) or nil
                local zy = zObj.getY and tonumber(zObj:getY()) or nil
                local zz = zObj.getZ and tonumber(zObj:getZ()) or oz
                if zx and zy and math.abs(zz - oz) <= 1
                    and (((zx - ox) ^ 2) + ((zy - oy) ^ 2)) <= rSq
                then
                    local reanimFrom = md.PNC_ReanimatedFrom
                    local idSource = "ModData"
                    local cardInfo = nil
                    if not reanimFrom or tostring(reanimFrom) == "" then
                        cardInfo = inspectCardFallback(zObj)
                        if cardInfo then
                            reanimFrom = cardInfo.id
                            idSource = "PNC_IDCard"
                        end
                    end
                    if reanimFrom and tostring(reanimFrom) ~= "" then
                        local vid = tostring(reanimFrom)
                        local vName = tostring(md.PNC_ReanimatedName or (cardInfo and cardInfo.name) or "Unknown NPC")
                        local victim = {
                            id = vid,
                            name = vName,
                            factionID = md.PNC_ReanimatedFactionId or (cardInfo and cardInfo.factionID),
                            ownerOnlineID = md.PNC_ReanimatedOwnerOnlineID or (cardInfo and cardInfo.ownerOnlineID),
                            ownerUsername = md.PNC_ReanimatedOwnerUsername or (cardInfo and cardInfo.ownerUsername),
                            colonyOwned = md.PNC_ReanimatedColonyOwned == true or (cardInfo and cardInfo.colonyOwned == true),
                        }
                        local key = "reanimated_live:" .. vid
                        if not seenKeys[key] then
                            seenKeys[key] = true
                            local witnesses, readyCount = summarizeWitnesses(victim, zObj, zx, zy, zz, now, true)
                            local floored = (zObj.isOnFloor and zObj:isOnFloor() == true)
                                or (zObj.isCrawling and zObj:isCrawling() == true)
                            local posture = floored and "FLOORED/CRAWLING" or "ACTIVE_WALKER"
                            results[#results + 1] = makeEntry("reanimated_live", key, zObj, zx, zy, zz, victim, {
                                displayTitle = "Turned Zed: " .. vName,
                                semanticLabel = "reanimated_live",
                                identitySource = idSource,
                                triggerState = posture,
                                eligibleBeats = { "combat.ally_reanimated", "combat.ally_turned_hesitation", "combat.ally_mercy_kill" },
                                witnessSummary = witnesses,
                                witnessCount = readyCount,
                                blockerReason = readyCount == 0 and "no_witness_in_18t" or nil,
                                usage = { "Turned Ally Trigger" },
                            })
                        end
                    end
                end
            end
        end
    end

    return results
end

function CorpseTriggers.SyncOutlines(objects, settings, enabled)
    if not WorldOutline or type(WorldOutline.ClearOwner) ~= "function" then
        return 0
    end
    WorldOutline.ClearOwner("preview_hub", 0)
    if enabled ~= true or (type(settings) == "table" and settings.showCorpseTriggers == false) then
        return 0
    end
    local applied = 0
    for i = 1, #(objects or {}) do
        local obj = objects[i]
        local facts = obj and obj.facts or nil
        if facts and facts.corpseTrigger == true then
            local key = obj.objectKey or obj.id
            local engineObj = key and CorpseTriggers.HandlesByKey[key] or nil
            if engineObj then
                local color = CorpseTriggers.COLORS[tostring(facts.corpseTriggerKind or "")]
                    or CorpseTriggers.COLORS.corpse_named
                if WorldOutline.Set("preview_hub", 0, engineObj, color, 50) then
                    applied = applied + 1
                end
            end
        end
    end
    return applied
end

function CorpseTriggers.ClearOutlines()
    if WorldOutline and type(WorldOutline.ClearOwner) == "function" then
        WorldOutline.ClearOwner("preview_hub", 0)
    end
    CorpseTriggers.HandlesByKey = {}
end

return CorpseTriggers
