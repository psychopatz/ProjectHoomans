local Health = PNC.Health
local Core = PNC.Core
local Const = PNC.Const
local Registry = PNC.Registry

function Health.ApplyDamageToPlayer(player, amount)
    local current
    if not player or not player.getHealth or not player.setHealth then
        return false
    end
    current = tonumber(player:getHealth()) or 1
    player:setHealth(
        math.max(0, current - (tonumber(amount) or 0) / 100)
    )
    return true
end

local function releaseOwnedWork(record)
    if PNC.WorkService
        and PNC.WorkService.Commands
        and PNC.WorkService.Commands.ReleaseWorker
    then
        PNC.WorkService.Commands.ReleaseWorker(
            record.id,
            "worker_died"
        )
    end
    if PNC.CompanionVehicle and PNC.CompanionVehicle.Release then
        PNC.CompanionVehicle.Release(record, "npc_death")
    end
end

local function markDeadState(record, health, reason)
    if PNC.NPCWounds and PNC.NPCWounds.SetOverallHealth then
        PNC.NPCWounds.SetOverallHealth(record, 0)
    end
    health.current = 0
    health.state = "dead"
    health.reviveUntil = 0
    health.reviveProtectionUntil = 0
    health.recentDamageUntil =
        Core.Now() + Const.RECENT_DAMAGE_SHOW_MS
    record.alive = false
    record.presenceState = Const.PRESENCE_CORPSE
    record.followerAbandonment = nil
    record.runtime.forceLive = false
    record.runtime.target = nil
    record.runtime.attackAction = nil
    record.runtime.lastPathX = nil
    record.runtime.lastPathY = nil
    record.deathReason = reason or "unknown"
end

local function notifyDeathSystems(record)
    local at = PNC.SocialEventHooks and PNC.SocialEventHooks.WorldAgeHours
        and PNC.SocialEventHooks.WorldAgeHours() or Core.Now()
    if PNC.Factions and PNC.Factions.OnNPCDeath then
        PNC.Factions.OnNPCDeath(record.id)
    end
    if PNC.QuestService and type(PNC.QuestService.OnNPCDeath) == "function" then
        PNC.QuestService.OnNPCDeath(record.id, at)
    end
    if PNC.MedicalCareService
        and type(PNC.MedicalCareService.OnNPCDeath) == "function"
    then
        PNC.MedicalCareService.OnNPCDeath(record.id)
    end
    if PNC.BehaviorSuicide
        and type(PNC.BehaviorSuicide.OnBondedNPCDeath) == "function"
    then
        PNC.BehaviorSuicide.OnBondedNPCDeath(record, Core.Now())
    end
    if PNC.CombatMoraleService
        and type(PNC.CombatMoraleService.OnAllyDowned) == "function"
    then
        PNC.CombatMoraleService.OnAllyDowned(record, "killed", {
            now = Core.Now(),
            reason = record.deathReason,
        })
    end
    if not PNC.SocialEventHooks then return end
    if PNC.SocialEventHooks.DiscardRescueContributions then
        PNC.SocialEventHooks.DiscardRescueContributions(record)
    end
    if PNC.SocialEncounterTracker
        and PNC.SocialEncounterTracker.OnParticipantLeft
    then
        PNC.SocialEncounterTracker.OnParticipantLeft(
            PNC.EntityRef.ForNPC(record.id),
            PNC.SocialEventHooks.WorldAgeHours(),
            "death"
        )
    end
end

local function createCorpse(record, zombie, reason, deathContext)
    local create
    local converted
    local result
    if not zombie then
        if not record.corpse then
            record.corpse = {
                token = record.corpseToken,
                x = record.x,
                y = record.y,
                z = record.z,
                createdWorldHour = 0,
            }
        elseif not record.corpse.token then
            record.corpse.token = record.corpseToken
        end
        return
    end
    if zombie.setHealth then zombie:setHealth(0) end
    create = PNC.BodyLifecycle
        and PNC.BodyLifecycle.CreateVanillaCorpse or nil
    if create then
        converted, result = create(
            record,
            zombie,
            reason or "death",
            deathContext
        )
    else
        converted, result = false, "corpse_service_unavailable"
    end
    if converted ~= true and Core and Core.Log then
        Core.Log(
            "ERROR",
            "NPC corpse creation failed npc="
                .. tostring(record.id)
                .. " reason=" .. tostring(result or "unknown")
        )
    end
end

local function ensureCorpseToken(record)
    local corpse = type(record.corpse) == "table"
        and record.corpse or nil
    local token = corpse and corpse.token or record.corpseToken
    if token == nil or tostring(token) == "" then
        token = Core and Core.GenerateID
            and Core.GenerateID("corpse") or nil
    end
    if token == nil or tostring(token) == "" then return nil end
    token = tostring(token)
    record.corpseToken = token
    if corpse then corpse.token = token end
    return token
end

local function retireDeadRecord(record)
    local deathMarker
    local colonyOwned
    local terminalUnique = record.uniqueDefinitionId ~= nil
    local retired = false
    colonyOwned = Registry
        and Registry.IsColonyOwnedNPC
        and Registry.IsColonyOwnedNPC(record)
    if not terminalUnique and Registry and Registry.AddDeathMarker then
        -- AddDeathMarker owns the visibility policy. It returns a normal
        -- player-visible colony marker for colony NPCs, a lifecycle-only
        -- marker for infected unowned NPCs, and nil for ordinary unowned
        -- deaths. Keeping that decision there prevents UI policy from
        -- accidentally disabling Knox reanimation.
        deathMarker = Registry.AddDeathMarker(record)
    end
    if deathMarker and Registry and Registry.RemoveRecord then
        record.runtime.deathRetired = true
        if PNC.Network and PNC.Network.BroadcastRemoval then
            PNC.Network.BroadcastRemoval(record.id, "death")
        end
        Registry.RemoveRecord(record.id)
        retired = true
    elseif terminalUnique and Registry then
        record.runtime.deathRetired = true
        if PNC.Network and PNC.Network.BroadcastRemoval then
            PNC.Network.BroadcastRemoval(record.id, "unique_death")
        end
        if Registry.RemoveRecord then
            Registry.RemoveRecord(record.id)
            retired = true
        elseif Registry.MarkDirty then
            Registry.MarkDirty(record, "health")
        end
    elseif colonyOwned == false and Registry then
        -- Unowned world NPCs still need a removal event so clients do not
        -- retain their last roster snapshot, but they do not receive a
        -- persistent map marker or a corpse-audit record.
        record.runtime.deathRetired = true
        if PNC.Network and PNC.Network.BroadcastRemoval then
            PNC.Network.BroadcastRemoval(record.id, "death_untracked")
        end
        if Registry.RemoveRecord then
            Registry.RemoveRecord(record.id)
            retired = true
        elseif Registry.MarkDirty then
            Registry.MarkDirty(record, "health")
        end
    elseif Registry and Registry.MarkDirty then
        Registry.MarkDirty(record, "health")
    end
    local coreLifecycle = PNC.Persistence and PNC.Persistence.CoreLifecycle
    if coreLifecycle and type(coreLifecycle.RetireActor) == "function" then
        coreLifecycle.RetireActor(record, record.deathReason or "death", {
            deathMarker = deathMarker,
        })
    end
    return deathMarker, retired
end

local function promoteActiveInfectionOnDeath(record, reason, damageEvent)
    local wounds = PNC.NPCWounds
    if not wounds
        or type(wounds.HasActiveInfection) ~= "function"
        or type(wounds.PrepareInfectionDeath) ~= "function"
    then
        return false
    end
    if damageEvent and damageEvent.destroyedHead == true then
        return false
    end
    if tostring(reason or "") == "knox_suicide_headshot" then
        return false
    end
    if wounds.HasActiveInfection(record) ~= true then
        return false
    end
    return wounds.PrepareInfectionDeath(record) == true
end

function Health.Kill(record, zombie, reason, damageEvent)
    if not record then
        return false, nil
    end
    -- Death is an edge-trigger.  Repeated damage, infection ticks, or corpse
    -- audits must not re-run cleanup and corpse conversion for the same record.
    if record.alive == false
        or record.health and record.health.state == "dead"
    then
        return false, nil
    end
    local health = Health.Ensure(record)
    local deathMarker
    local retired
    local deathToken = ensureCorpseToken(record)
    local deathContext
    releaseOwnedWork(record)
    -- Promote any active Knox infection to fatal before corpse/marker
    -- retirement so bitten/infected NPCs killed by vital-part trauma (e.g.
    -- Neck/Torso/Groin), bleeding, or incapacitation finish still reanimate.
    promoteActiveInfectionOnDeath(record, reason, damageEvent)
    markDeadState(record, health, reason)
    if deathToken and PNC.CorpseAwareness
        and type(PNC.CorpseAwareness.ObserveDeath) == "function"
    then
        deathContext = PNC.CorpseAwareness.ObserveDeath(
            record,
            zombie,
            damageEvent,
            deathToken
        )
    end
    if PNC.UniqueNPCRegistry and PNC.UniqueNPCRegistry.MarkDead then
        PNC.UniqueNPCRegistry.MarkDead(record, reason, Core.Now())
    end
    notifyDeathSystems(record)
    createCorpse(record, zombie, reason, deathContext)
    deathMarker, retired = retireDeadRecord(record)
    return retired == true or deathMarker ~= nil, deathMarker
end
