-- Trigger orchestration, victim/witness tick state machine, and built-in suicide causes.

local Suicide = PNC.BehaviorSuicide
local Internal = Suicide.Internal
local C = Internal.Const
local EVAL_COOLDOWN_MS = C.EVAL_COOLDOWN_MS
local DELAY_INTERVENE_MS = C.DELAY_INTERVENE_MS
local DELAY_INSIST_MS = C.DELAY_INSIST_MS
local DELAY_COMPLY_MS = C.DELAY_COMPLY_MS
local DELAY_EXECUTE_AFTER_COMPLY_MS = C.DELAY_EXECUTE_AFTER_COMPLY_MS
local DELAY_EXECUTE_SOLO_MS = C.DELAY_EXECUTE_SOLO_MS
local DELAY_SHOT_HANDGUN_MS = C.DELAY_SHOT_HANDGUN_MS
local DELAY_SHOT_RIFLE_MS = C.DELAY_SHOT_RIFLE_MS
local RAGDOLL_MIN_SETTLE_MS = C.RAGDOLL_MIN_SETTLE_MS
local RAGDOLL_MAX_SETTLE_MS = C.RAGDOLL_MAX_SETTLE_MS
local DEFAULT_ROLES = C.DEFAULT_ROLES
local nowMs = Internal.NowMs
local safeCall = Internal.SafeCall
local clamp = Internal.Clamp
local distanceSq = Internal.DistanceSq
local isAuditEnabled = Internal.IsAuditEnabled
local logAudit = Internal.LogAudit
local liveBodyFor = Internal.LiveBodyFor
local isFemaleRecord = Internal.IsFemaleRecord
local buildSpeakerTokens = Internal.BuildSpeakerTokens
local isCalmNPC = Internal.IsCalmNPC
local haltActor = Internal.HaltActor
local findNearbyWitnesses = Internal.FindNearbyWitnesses
local hasUnlimitedAmmoReserve = Internal.HasUnlimitedAmmoReserve
local speakLine = Internal.SpeakLine
local pickSceneForFirearm = Internal.PickSceneForFirearm
local applyWitnessGrief = Internal.ApplyWitnessGrief
local resolveLivingNPC = Internal.ResolveLivingNPC
local releaseWitness = Internal.ReleaseWitness
local attachWitness = Internal.AttachWitness
local armWitnessMourning = Internal.ArmWitnessMourning
local finalizeKill = Internal.FinalizeKill
local drawWeaponViaCombatPipeline = Internal.DrawWeaponViaCombatPipeline
local executeShotAndKill = Internal.ExecuteShotAndKill
local abortSequence = Internal.AbortSequence
local defaultRoll = Internal.DefaultRoll
local releaseConflictingPosture = Internal.ReleaseConflictingPosture

function Suicide.TryTrigger(record, zombie, causeId, opts)
    if PNC.Core and type(PNC.Core.IsAuthority) == "function" and PNC.Core.IsAuthority() ~= true then
        return false, "not_authority"
    end
    opts = type(opts) == "table" and opts or {}
    local now = nowMs(opts.now)
    local cause = Suicide.Causes[tostring(causeId or "")]
    if not cause then return false, "unknown_cause" end
    if not isCalmNPC(record, now) then return false, "not_calm" end

    record.runtime = record.runtime or {}
    if record.runtime.suicideState ~= nil or record.runtime.suicideWitness ~= nil then
        return false, "already_in_suicide_sequence"
    end

    local body = zombie or liveBodyFor(record)
    local firearm = Suicide.FindFirearm(record, body)
    if not firearm then
        if isAuditEnabled() then
            logAudit("eval_skip", {
                "npc=" .. tostring(record.id),
                "cause=" .. tostring(cause.id),
                "reason=no_loaded_firearm",
                "unlimited=" .. tostring(hasUnlimitedAmmoReserve(record)),
                "primary=" .. tostring(record.equipment and record.equipment.primaryFullType or "none"),
            })
        end
        return false, "no_loaded_firearm"
    end

    local witness, secondWitness = findNearbyWitnesses(record, now)
    local chance = Suicide.ComputeChance(record, {
        baseChance = opts.baseChance or cause.baseChance,
        urgency = opts.urgency or 0,
        hasWitness = witness ~= nil,
    })
    if opts.force ~= true then
        local rollFn = type(opts.rollFn) == "function" and opts.rollFn or defaultRoll
        local roll = rollFn()
        if roll > chance then
            if isAuditEnabled() then
                logAudit("eval_skip", {
                    "npc=" .. tostring(record.id),
                    "cause=" .. tostring(cause.id),
                    "reason=roll_failed",
                    string.format("roll=%.3f", tonumber(roll) or 1),
                    string.format("chance=%.3f", tonumber(chance) or 0),
                    "weapon=" .. tostring(firearm.fullType),
                    "witness=" .. tostring(witness and witness.id or "none"),
                })
            end
            return false, "roll_failed"
        end
    end

    -- Lightweight victim snapshot preserved for witnesses after victim retires
    local victimSnapshot = {
        id = record.id,
        name = record.name,
        fullName = record.fullName,
        displayName = record.displayName,
        isFemale = isFemaleRecord(record, body),
        groupId = record.groupId,
        factionID = (record.affiliation and record.affiliation.factionID) or record.factionID,
        colonyOwned = record.colonyOwned,
        recruited = record.recruited,
        ownerUsername = record.ownerUsername,
        ownerOnlineID = record.ownerOnlineID,
        familyId = record.familyId,
    }

    local tokens = buildSpeakerTokens(record, witness, victimSnapshot, firearm.weaponLabel, opts.extraTokens)

    local sceneId, shotDelayMs = pickSceneForFirearm(firearm, now)
    local threadID = "suicide:" .. cause.id .. ":" .. tostring(record.id) .. ":" .. tostring(math.floor(now))

    local state = {
        victimId = record.id,
        victimSnapshot = victimSnapshot,
        causeId = cause.id,
        firearm = firearm,
        sceneId = sceneId,
        shotDelayMs = shotDelayMs,
        witnessId = witness and witness.id or nil,
        witnessRef = witness,
        secondWitnessId = secondWitness and secondWitness.id or nil,
        secondWitnessRef = secondWitness,
        tokens = tokens,
        extraTokens = opts.extraTokens,
        threadID = threadID,
        startedAt = now,
        phase = witness and "intervene" or "execute",
        nextAt = now + (witness and DELAY_INTERVENE_MS or DELAY_EXECUTE_SOLO_MS),
    }

    releaseConflictingPosture(record, body)
    record.runtime.suicideState = state
    if witness then attachWitness(witness, "primary", state, now) end
    if secondWitness then attachWitness(secondWitness, "secondary", state, now) end

    haltActor(record, body)
    drawWeaponViaCombatPipeline(record, body, now)
    speakLine(record, witness, cause, witness and "resolve" or "resolveSolo", "FAREWELL", tokens, now, threadID)
    if isAuditEnabled() then
        logAudit("trigger", {
            "npc=" .. tostring(record.id),
            "cause=" .. tostring(cause.id),
            "scene=" .. tostring(sceneId),
            "weapon=" .. tostring(firearm.fullType),
            "kind=" .. tostring(firearm.kind),
            string.format("chance=%.3f", tonumber(chance) or 0),
            "witness=" .. tostring(witness and witness.id or "none"),
            "secondWitness=" .. tostring(secondWitness and secondWitness.id or "none"),
        })
    end
    return true, state
end

local function tickVictimState(record, zombie, state, now)
    -- Ragdoll settle phase runs after the fatal shot; do not abort on combat/death
    if state.phase == "ragdoll_settle" then
        local body = zombie or liveBodyFor(record)
        local elapsed = now - (tonumber(state.ragdollStartedAt) or now)
        local stillRagdolling = body and safeCall(body, "isRagdollSimulationActive") == true
        if elapsed >= RAGDOLL_MAX_SETTLE_MS or (elapsed >= RAGDOLL_MIN_SETTLE_MS and not stillRagdolling) then
            finalizeKill(record, body, state, now)
        end
        return true
    end

    if not isCalmNPC(record, now) then
        abortSequence(record, state, "not_calm")
        return false
    end

    haltActor(record, zombie)
    drawWeaponViaCombatPipeline(record, zombie, now)
    record.activeJob = "Suicide"
    record.activeBehavior = "Suicide:" .. tostring(state.causeId)

    -- Keep AnimationScenes ticking while the suicide clip is playing
    if record.runtime and record.runtime.animationScene ~= nil
        and PNC.AnimationScenes and type(PNC.AnimationScenes.Tick) == "function"
    then
        PNC.AnimationScenes.Tick(record, zombie, now)
    end

    if now < (tonumber(state.nextAt) or 0) then
        return true
    end

    local cause = Suicide.Causes[state.causeId]
    local witness = resolveLivingNPC(state.witnessId, state.witnessRef)

    if state.phase == "intervene" then
        if witness and isCalmNPC(witness, now) then
            local wTokens = (witness.runtime and witness.runtime.suicideWitness and witness.runtime.suicideWitness.tokens)
                or buildSpeakerTokens(witness, state.victimSnapshot, state.victimSnapshot, state.firearm and state.firearm.weaponLabel, state.extraTokens)
            speakLine(witness, record, cause, "intervene", "STOP", wTokens, now, state.threadID)
            state.phase = "insist"
            state.nextAt = now + DELAY_INSIST_MS
        else
            state.phase = "execute"
            state.nextAt = now + 400
        end
        return true
    elseif state.phase == "insist" then
        if witness and isCalmNPC(witness, now) then
            speakLine(record, witness, cause, "insist", "INFORM", state.tokens, now, state.threadID)
            state.phase = "comply"
            state.nextAt = now + DELAY_COMPLY_MS
        else
            state.phase = "execute"
            state.nextAt = now + 400
        end
        return true
    elseif state.phase == "comply" then
        if witness and isCalmNPC(witness, now) then
            local wTokens = (witness.runtime and witness.runtime.suicideWitness and witness.runtime.suicideWitness.tokens)
                or buildSpeakerTokens(witness, state.victimSnapshot, state.victimSnapshot, state.firearm and state.firearm.weaponLabel, state.extraTokens)
            speakLine(witness, record, cause, "comply", "ACCEPT", wTokens, now, state.threadID)
            state.phase = "execute"
            state.nextAt = now + DELAY_EXECUTE_AFTER_COMPLY_MS
        else
            state.phase = "execute"
            state.nextAt = now + 400
        end
        return true
    elseif state.phase == "execute" then
        local body = zombie or liveBodyFor(record)
        if PNC.AnimationScenes and type(PNC.AnimationScenes.Request) == "function" then
            PNC.AnimationScenes.Request(record, body, state.sceneId, {
                reason = "suicide:" .. tostring(state.causeId),
                props = { primary = state.firearm.fullType },
            })
        end
        state.phase = "shot_kill"
        state.nextAt = now + state.shotDelayMs
        return true
    elseif state.phase == "shot_kill" then
        executeShotAndKill(record, zombie, state, now)
        return true
    end

    abortSequence(record, state)
    return false
end

local function tickWitnessState(record, zombie, wState, now)
    if not isCalmNPC(record, now) or now >= (tonumber(wState.expiresAt) or 0) then
        releaseWitness(record)
        return false
    end

    haltActor(record, zombie)
    record.activeJob = "SuicideWitness"
    record.activeBehavior = "SuicideWitness:" .. tostring(wState.phase)

    if wState.phase == "mourn_pending" and now >= (tonumber(wState.mournAt) or 0) then
        local cause = Suicide.Causes[wState.causeId]
        local roleKey = wState.roleKind == "secondary" and "mournChime" or "mourn"
        speakLine(record, nil, cause, roleKey, "INFORM", wState.tokens, now, wState.threadID)
        applyWitnessGrief(record)
        if isAuditEnabled() then
            logAudit("witness_mourn", {
                "npc=" .. tostring(record.id),
                "victim=" .. tostring(wState.victimId),
                "cause=" .. tostring(wState.causeId),
                "role=" .. tostring(roleKey),
                "pronoun=" .. tostring(wState.tokens and wState.tokens["target.he_she"] or "?"),
            })
        end
        releaseWitness(record)
        return true
    end

    return true
end

-- Native BehaviorSystem ownership tick (called per live NPC in TickOwnership).
-- O(1) fast-path when idle: one timestamp check, zero allocations.
function Suicide.Tick(record, zombie, now, opts)
    if type(record) ~= "table" or record.alive == false then return false end
    now = nowMs(now)
    local runtime = record.runtime

    if runtime then
        if runtime.suicideState ~= nil then
            return tickVictimState(record, zombie, runtime.suicideState, now)
        end
        if runtime.suicideWitness ~= nil then
            return tickWitnessState(record, zombie, runtime.suicideWitness, now)
        end
    end

    opts = type(opts) == "table" and opts or nil
    local nextEvalAt = runtime and tonumber(runtime.nextSuicideEvalAt) or 0
    if not (opts and opts.forceEval == true) and now < nextEvalAt then
        return false
    end

    if not isCalmNPC(record, now) then return false end

    -- Evaluate registered polling causes in priority order (O(1) cheap predicates)
    for i = 1, #Internal.SortedCauseIds do
        local cause = Suicide.Causes[Internal.SortedCauseIds[i]]
        if cause and cause.evaluate then
            local eligible, urgency, extraTokens = cause.evaluate(record, now)
            if eligible == true then
                record.runtime = record.runtime or {}
                record.runtime.nextSuicideEvalAt = now + EVAL_COOLDOWN_MS
                local ok = Suicide.TryTrigger(record, zombie, cause.id, {
                    now = now,
                    urgency = urgency,
                    extraTokens = extraTokens,
                    rollFn = opts and opts.rollFn or nil,
                    force = opts and opts.force == true or nil,
                })
                if ok then return true end
                return false
            end
        end
    end

    return false
end

-- Built-in cause #1: Critical Knox Virus (>= 90% lethal progression).
Suicide.RegisterCause("knox_critical", {
    priority = 100,
    baseChance = 0.25,
    poolID = "semantic.companion.need_request",
    topic = "knox_distress",
    deathReason = "knox_suicide",
    roles = DEFAULT_ROLES,
    evaluate = function(record)
        local body = record.health and record.health.body or record.bodyHealth or nil
        local inf = type(body) == "table" and type(body.infection) == "table" and body.infection or nil
        if not inf or inf.active ~= true or inf.nonLethalFever == true then
            return false, 0
        end
        local progress = tonumber(inf.progress) or 0
        if progress < 0.90 then return false, 0 end
        local urgency = clamp((progress - 0.90) / 0.10, 0, 1)
        return true, urgency
    end,
    onBeforeKill = function(record)
        -- Destroyed head prevents Knox reanimation
        if PNC.NPCWounds and type(PNC.NPCWounds.ClearInfection) == "function" then
            PNC.NPCWounds.ClearInfection(record, "knox_suicide_headshot")
        elseif record.health and record.health.body then
            record.health.body.infection = nil
        end
    end,
})

-- Built-in cause #2: Deeply bonded / family member loss (event-driven, no polling).
Suicide.RegisterCause("grief_loss", {
    priority = 85,
    baseChance = 0.15,
    poolID = "semantic.social.stranger.encounter",
    topic = "grief_loss",
    deathReason = "grief_suicide",
    roles = {
        resolve = "grief_suicide_resolve",
        resolveSolo = "grief_suicide_resolve_solo",
        intervene = "suicide_intervene",
        insist = "suicide_insist",
        comply = "suicide_comply",
        mourn = "suicide_mourn",
        mournChime = "suicide_mourn_chime",
    },
})

local function hasDeepBond(survivor, deceased)
    if type(survivor) ~= "table" or type(deceased) ~= "table" then return false end
    if survivor.familyId ~= nil and deceased.familyId ~= nil and survivor.familyId == deceased.familyId then
        return true
    end
    local relSvc = PNC.Relationships
    if relSvc and survivor.id ~= nil and deceased.id ~= nil then
        local targetKey = "npc:" .. tostring(deceased.id)
        if type(relSvc.GetDurableBond) == "function" then
            local ok, bond = pcall(relSvc.GetDurableBond, tostring(survivor.id), targetKey)
            if ok and bond ~= nil and bond ~= false then return true end
        end
        if type(relSvc.GetFamiliarity) == "function" and type(relSvc.GetApproval) == "function" then
            local okF, fam = pcall(relSvc.GetFamiliarity, tostring(survivor.id), targetKey)
            local okA, app = pcall(relSvc.GetApproval, tostring(survivor.id), targetKey)
            if okF and okA and (tonumber(fam) or 0) >= 40 and (tonumber(app) or 0) >= 35 then
                return true
            end
        end
    end
    return false
end

-- Event-driven death hook: checks nearby deeply bonded living NPCs (within 16 tiles)
-- for grief stress and optional grief_loss suicide trigger.
function Suicide.OnBondedNPCDeath(deceasedRecord, at, opts)
    if type(deceasedRecord) ~= "table" or deceasedRecord.id == nil then return false end
    if PNC.Core and type(PNC.Core.IsAuthority) == "function" and PNC.Core.IsAuthority() ~= true then
        return false
    end
    local reg = PNC.Registry
    if not reg or type(reg.ForEach) ~= "function" then return false end
    local now = nowMs(at)
    opts = type(opts) == "table" and opts or {}
    local dz = tonumber(deceasedRecord.z) or 0
    local ref = PNC.ActorReference or (PNC.ConvoEngine and PNC.ConvoEngine.ActorReference)
    local triggered = false

    reg.ForEach(function(other)
        if triggered then return end
        if type(other) ~= "table" or other.id == nil or tostring(other.id) == tostring(deceasedRecord.id) then
            return
        end
        if not isCalmNPC(other, now) then return end
        if math.abs((tonumber(other.z) or 0) - dz) >= 1 then return end
        if distanceSq(other.x, other.y, deceasedRecord.x, deceasedRecord.y) > (16 * 16) then return end
        if not hasDeepBond(other, deceasedRecord) then return end

        applyWitnessGrief(other)
        local lostName = (ref and type(ref.NameFor) == "function"
            and ref.NameFor(other, deceasedRecord, { role = "reference" }))
            or tostring(deceasedRecord.name or "them")
        local lostPronouns = (ref and type(ref.Pronouns) == "function" and ref.Pronouns(deceasedRecord))
            or { obj = "them", subj = "they", poss = "their" }

        local ok = Suicide.TryTrigger(other, liveBodyFor(other), "grief_loss", {
            now = now,
            urgency = 0.65,
            rollFn = opts.rollFn,
            force = opts.force,
            extraTokens = {
                ["target.name"] = lostName,
                ["target.him_her"] = lostPronouns.him_her,
                ["target.he_she"] = lostPronouns.he_she,
                ["target.his_her"] = lostPronouns.his_her,
            },
        })
        if ok then triggered = true end
    end)
    return triggered
end

