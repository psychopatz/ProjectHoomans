PNC = PNC or {}
PNC.Perception = PNC.Perception or {}
PNC.Perception.Internal = PNC.Perception.Internal or {}

local Perception = PNC.Perception
local Internal = Perception.Internal
local Const = PNC.Const
local Core = PNC.Core
local Spatial = PNC.SpatialIndex
local Registry = PNC.Registry
local Diagnostics = PNC.PerformanceScalingDiagnostics

local function isAuthority()
    return not Core
        or type(Core.IsAuthority) ~= "function"
        or Core.IsAuthority() == true
end

local groupAlertNPCScratch = {}
local BUDGETED_LOS_OPTS = { budgeted = true }

local function alertId(zombie)
    local modData = zombie and zombie.getModData
        and zombie:getModData() or nil
    return modData and modData.PNC_ZombieID or nil
end

local function ownerFieldOf(record, field)
    if type(record) ~= "table" then return nil end
    local v = record[field]
    if v ~= nil and tostring(v) ~= "" then return v end
    local order = record.orderSpec
    if type(order) == "table" and tostring(order.kind or "") == tostring((Const and Const.ORDER_FOLLOW) or "follow") then
        local ov = order[field]
        if ov ~= nil and tostring(ov) ~= "" then return ov end
    end
    return nil
end

local function factionIdOf(record)
    if type(record) ~= "table" then return nil end
    if PNC.Factions and type(PNC.Factions.GetFactionID) == "function" then
        local fid = PNC.Factions.GetFactionID(record)
        if fid ~= nil and tostring(fid) ~= "" then return tostring(fid) end
    end
    local aff = record.affiliation
    local raw = (type(aff) == "table" and aff.factionID) or record.factionID
    if raw ~= nil and tostring(raw) ~= "" then return tostring(raw) end
    return nil
end

-- Enforce the single canonical ally-eligibility boundary so zombie group alerts
-- never bleed across unrelated factions (e.g. neutral roamers -> colonists).
local function isSameTeamRecipient(sourceRecord, candidate)
    if type(sourceRecord) ~= "table" or type(candidate) ~= "table" then
        return false
    end
    if candidate == sourceRecord then return false end
    if sourceRecord.id ~= nil and candidate.id ~= nil
        and tostring(sourceRecord.id) == tostring(candidate.id)
    then
        return false
    end
    if type(Perception.AreWarningAllies) == "function" then
        return Perception.AreWarningAllies(sourceRecord, candidate) == true
    end
    if candidate.alive == false then return false end
    local so, co = ownerFieldOf(sourceRecord, "ownerOnlineID"), ownerFieldOf(candidate, "ownerOnlineID")
    if so ~= nil and co ~= nil and tostring(so) == tostring(co) then return true end
    local su, cu = ownerFieldOf(sourceRecord, "ownerUsername"), ownerFieldOf(candidate, "ownerUsername")
    if su ~= nil and cu ~= nil and tostring(su) == tostring(cu) then return true end
    local sf, cf = factionIdOf(sourceRecord), factionIdOf(candidate)
    if sf ~= nil and cf ~= nil and sf == cf then return true end
    if sf == nil and cf == nil
        and tostring(sourceRecord.tacticalClass or "") == "hostile"
        and tostring(candidate.tacticalClass or "") == "hostile"
    then
        return true
    end
    return false
end

local function publishGroupAlert(record, zombie, now, radius)
    local zombieId
    local publishState
    local candidates
    local candidate
    local body
    local runtime
    local alert
    local distanceSq
    local limitSq
    local sequence
    local recipients = 0
    if not isAuthority() or not Spatial or not Spatial.QueryNPCs
        or not record or not zombie
    then
        return false
    end
    Perception.ZombieAlertPublishAt = Perception.ZombieAlertPublishAt
        or setmetatable({}, { __mode = "k" })
    publishState = Perception.ZombieAlertPublishAt[zombie]
    if publishState and now < (tonumber(publishState.nextAt) or 0) then
        if Diagnostics and Diagnostics.Increment then
            Diagnostics.Increment("NPCThreat.GroupAlert.Throttled")
        end
        return false
    end
    if not Perception.IsActualZombieBody(zombie) then
        return false
    end
    zombieId = alertId(zombie)
    if not zombieId then return false end
    local teamKey = Perception.GetTeamKey and Perception.GetTeamKey(record)
        or record.factionID or record.ownerUsername or record.id
    local teamAlertKey = tostring(teamKey or "") .. ":" .. tostring(zombieId)
    Perception.TeamZombieAlertPublishAt = Perception.TeamZombieAlertPublishAt or {}
    local teamNextAt = tonumber(Perception.TeamZombieAlertPublishAt[teamAlertKey]) or 0
    if now < teamNextAt then
        if Diagnostics and Diagnostics.Increment then
            Diagnostics.Increment("NPCThreat.GroupAlert.Throttled")
        end
        return false
    end
    Perception.ZombieAlertSequence =
        (tonumber(Perception.ZombieAlertSequence) or 0) + 1
    sequence = Perception.ZombieAlertSequence
    radius = tonumber(radius)
        or tonumber(Const.ZOMBIE_GROUP_ALERT_RADIUS)
        or 8
    limitSq = radius * radius
    candidates = Spatial.QueryNPCs(zombie:getX(), zombie:getY(), radius, groupAlertNPCScratch)
    for i = 1, #candidates do
        candidate = candidates[i]
        body = candidate and Registry and Registry.GetLiveZombie
            and Registry.GetLiveZombie(candidate.id) or nil
        if candidate and body and candidate.alive ~= false
            and candidate.presenceState == Const.PRESENCE_LIVE
            and isSameTeamRecipient(record, candidate)
            and math.abs(body:getZ() - zombie:getZ()) < 1
        then
            distanceSq = Core.DistanceSq(
                body:getX(), body:getY(), zombie:getX(), zombie:getY()
            )
            if distanceSq <= limitSq then
                runtime = candidate.runtime or {}
                candidate.runtime = runtime
                alert = runtime.zombieAlert
                if type(alert) ~= "table"
                    or tostring(alert.zombieId or "") ~= tostring(zombieId)
                then
                    alert = {}
                    runtime.zombieAlert = alert
                end
                if tonumber(alert.sequence) ~= sequence then
                    runtime.zombieAlertCheckAt = 0
                end
                -- Reuse the per-NPC alert object while the same zombie owns
                -- the alert. This avoids a table allocation per recipient on
                -- every refresh.
                alert.zombieId = zombieId
                alert.x = zombie:getX()
                alert.y = zombie:getY()
                alert.z = zombie:getZ()
                alert.observedAt = now
                alert.expiresAt = now + (
                    tonumber(Const.ZOMBIE_ALERT_TTL_MS) or 1800
                )
                alert.sequence = sequence
                alert.sourceId = record.id
                alert.distSq = distanceSq
                recipients = recipients + 1
            end
        end
    end
    local republishDelay = tonumber(Const.ZOMBIE_ALERT_REPUBLISH_MS) or 1000
    Perception.TeamZombieAlertPublishAt[teamAlertKey] = now + math.max(1500, republishDelay)
    if publishState then
        publishState.nextAt = now + republishDelay
        publishState.sequence = sequence
    else
        Perception.ZombieAlertPublishAt[zombie] = {
            nextAt = now + republishDelay,
            sequence = sequence,
        }
    end
    if Diagnostics and Diagnostics.Increment then
        Diagnostics.Increment("NPCThreat.GroupAlert.Published")
        Diagnostics.Increment("NPCThreat.GroupAlert.Recipients", recipients)
    end
    if Diagnostics and Diagnostics.NPCThreatAuditEnabled == true
        and Diagnostics.LogNPCThreatAudit
    then
        Diagnostics.LogNPCThreatAudit("group_alert_published", {
            "sourceNpc=" .. tostring(record.id or ""),
            "zombieId=" .. tostring(zombieId),
            "sequence=" .. tostring(sequence),
            "recipients=" .. tostring(recipients),
            "radius=" .. tostring(radius),
        })
    end
    return true
end

-- Keep group-alert publication behind one shared authority-aware boundary so
-- existing immediate-threat paths can refresh nearby NPCs even when the
-- source NPC already has an active zombie target and therefore does not enter
-- FindProximityZombieAlert on this tick.
function Perception.PublishZombieGroupAlert(record, zombie, now, radius)
    if not record or not zombie then return false end
    return publishGroupAlert(
        record,
        zombie,
        tonumber(now) or (Core and Core.Now and Core.Now() or 0),
        radius
    )
end

local function isCombatCapable(record)
    if not record then return false end
    return tostring(record.attackType or (Const and Const.ATTACK_TYPE_AUTO) or "auto")
        ~= tostring((Const and Const.ATTACK_TYPE_NONE) or "none")
end

local function buildAlertOnlyTarget(record, alert, resolvedZombie)
    local now = Core and Core.Now and Core.Now() or tonumber(alert.observedAt) or 0
    if alert.sourceId ~= nil and record then
        if record.id ~= nil and tostring(alert.sourceId) == tostring(record.id) then
            if record.runtime and record.runtime.zombieAlert == alert then
                record.runtime.zombieAlert = nil
            end
            return nil
        end
        if Registry and type(Registry.Get) == "function" then
            local sourceRecord = Registry.Get(alert.sourceId)
            if sourceRecord and not isSameTeamRecipient(sourceRecord, record) then
                if record.runtime and record.runtime.zombieAlert == alert then
                    record.runtime.zombieAlert = nil
                end
                return nil
            end
        end
    end
    if Perception.IsAssistTargetSuppressed
        and Perception.IsAssistTargetSuppressed(record, "zombie", alert.zombieId, now)
    then
        return nil
    end
    local zombie = resolvedZombie
    if zombie == nil and Perception.FindZombieByID then
        zombie = Perception.FindZombieByID(alert.zombieId)
    end
    if zombie and not Perception.IsActualZombieBody(zombie) then
        return nil
    end
    local aliveZombie = zombie ~= nil and not (zombie.isDead and zombie:isDead())
    local tx = aliveZombie and zombie.getX and zombie:getX() or tonumber(alert.x) or 0
    local ty = aliveZombie and zombie.getY and zombie:getY() or tonumber(alert.y) or 0
    local tz = aliveZombie and zombie.getZ and zombie:getZ() or tonumber(alert.z) or 0
    local rz = record and tonumber(record.z) or tz
    local dSq = tonumber(alert.distSq) or math.huge
    if record and record.x ~= nil and record.y ~= nil and Core and Core.DistanceSq then
        dSq = Core.DistanceSq(record.x, record.y, tx, ty)
    end
    local assistRange = tonumber(Const and Const.INDOOR_ASSIST_RANGE) or 12
    local assistRangeSq = assistRange * assistRange
    local confirmedGroupAlert = alert.sourceId ~= nil and aliveZombie
    local sameFloor = math.abs(tz - rz) < 1
    local canIndoorAssist = isCombatCapable(record)
        and confirmedGroupAlert
        and sameFloor
        and dSq <= assistRangeSq
    return {
        kind = "zombie",
        zombieId = alert.zombieId,
        x = tx,
        y = ty,
        z = tz,
        distSq = dSq,
        visible = false,
        visibilityKind = canIndoorAssist and "group_indoor_assist" or "group_alert",
        lastSeenAt = canIndoorAssist and now or (tonumber(alert.observedAt) or 0),
        proximityAlert = true,
        groupAlert = true,
        alertRadius = canIndoorAssist and assistRange or nil,
        indoorAssist = canIndoorAssist == true,
        alertOnly = not canIndoorAssist,
        alertSequence = alert.sequence,
    }
end

-- A proximity alert wakes nearby NPCs even when the zombie is using Hoomans'
-- multiplayer coordinate pursuit and therefore has no native engine target.
-- The local observer still has to pass LOS before the target becomes an attack
-- target. Group recipients receive an alert-only target and remain stationary
-- until they can confirm the threat themselves.
function Perception.FindProximityZombieAlert(record, radius)
    local now
    local runtime
    local alert
    local zombie
    local visible
    local visibilityKind
    local entries
    local entry
    local target
    local limit
    local nextAlertCheckAt
    local nextProximityScanAt
    if not record
        or not Perception.GetVisibleZombieEntries
    then
        return nil
    end
    if Core and type(Core.IsAuthority) == "function"
        and Core.IsAuthority() ~= true
    then
        return nil
    end
    now = Core and Core.Now and Core.Now() or 0
    runtime = record.runtime or {}
    record.runtime = runtime
    alert = runtime.zombieAlert
    if alert and now < (tonumber(alert.expiresAt) or 0) then
        nextAlertCheckAt = tonumber(runtime.zombieAlertCheckAt) or 0
        if now < nextAlertCheckAt then
            return buildAlertOnlyTarget(record, alert)
        end
        runtime.zombieAlertCheckAt = now + (
            tonumber(Const.ZOMBIE_ALERT_LOS_RECHECK_MS) or 250
        )
        zombie = Perception.FindZombieByID
            and Perception.FindZombieByID(alert.zombieId) or nil
        if zombie and not zombie:isDead() then
            visible, visibilityKind = Perception.CanSeeWorldObject(
                record, zombie
            )
            if visible then
                target = Internal.BuildZombieTarget(
                    record,
                    zombie,
                    Core.DistanceSq(record.x, record.y, zombie:getX(), zombie:getY()),
                    visibilityKind or "group_alert",
                    alert.zombieId
                )
                if target then
                    target.proximityAlert = true
                    target.alertSequence = alert.sequence
                    return target
                end
            end
            return buildAlertOnlyTarget(record, alert, zombie)
        end
        runtime.zombieAlert = nil
    elseif alert then
        runtime.zombieAlert = nil
    end
    nextProximityScanAt = tonumber(runtime.zombieProximityScanAt) or 0
    if now < nextProximityScanAt then return nil end
    runtime.zombieProximityScanAt = now + (
        tonumber(Const.ZOMBIE_ALERT_PROXIMITY_SCAN_MS) or 500
    )
    limit = tonumber(radius)
        or tonumber(Const.ZOMBIE_PROXIMITY_ALERT_RADIUS)
        or tonumber(Const.TARGET_IMMEDIATE_THREAT_RADIUS)
        or 6
    entries = Perception.GetVisibleZombieEntries(record, limit)
    for i = 1, #(entries or {}) do
        entry = entries[i]
        if entry and entry.zombie then
            target = Internal.BuildZombieTarget(
                record,
                entry.zombie,
                entry.distSq,
                entry.visibilityKind or "proximity"
            )
            if target then
                target.proximityAlert = true
                publishGroupAlert(record, entry.zombie, now)
                if Diagnostics and Diagnostics.Increment then
                    Diagnostics.Increment("NPCThreat.ProximityAlert.Hit")
                end
                return target
            end
        end
    end
    return nil
end

-- Immediate proximity does not override walls. Treating every nearby spatial
-- candidate as actionable made NPCs stare at zombies in the next room while
-- scripted bite damage continued through the shared wall.
function Perception.FindImmediateEnemyZombie(record, radius)
    local frame
    local entries
    local entry
    local visible
    local visibilityKind
    local i
    local limit = tonumber(radius)
        or tonumber(Const.TARGET_IMMEDIATE_THREAT_RADIUS)
        or 4
    local limitSq = limit * limit
    if not record
        or not Perception.GetZombieFrame
    then
        return nil
    end
    local maxProbes = math.max(1, math.floor(
        tonumber(Const and Const.PERCEPTION_LOS_MAX_CANDIDATES) or 6
    ))
    local probes = 0
    frame = Perception.GetZombieFrame(record, limit)
    entries = frame and frame.entries or nil
    for i = 1, #(entries or {}) do
        entry = entries[i]
        if entry and entry.zombie and entry.distSq <= limitSq then
            if probes >= maxProbes then
                break
            end
            probes = probes + 1
            visible, visibilityKind =
                Perception.CanSeeWorldObject(
                    record,
                    entry.zombie,
                    BUDGETED_LOS_OPTS
                )
            if visibilityKind == "los_budget_deferred" then
                break
            end
            if visible then
                return Internal.BuildZombieTarget(
                    record,
                    entry.zombie,
                    entry.distSq,
                    visibilityKind or "proximity"
                )
            end
        end
    end
    return nil
end
