-- Scene dialogue, witness attachment, gunshot/ragdoll execution, and abort helpers.

local Suicide = PNC.BehaviorSuicide
local Internal = Suicide.Internal
local C = Internal.Const
local HANDGUN_SCENES = C.HANDGUN_SCENES
local DEFAULT_ROLES = C.DEFAULT_ROLES
local DELAY_MOURN_MS = C.DELAY_MOURN_MS
local DELAY_MOURN_CHIME_MS = C.DELAY_MOURN_CHIME_MS
local DELAY_SHOT_HANDGUN_MS = C.DELAY_SHOT_HANDGUN_MS
local DELAY_SHOT_RIFLE_MS = C.DELAY_SHOT_RIFLE_MS
local RAGDOLL_MIN_SETTLE_MS = C.RAGDOLL_MIN_SETTLE_MS
local RAGDOLL_MAX_SETTLE_MS = C.RAGDOLL_MAX_SETTLE_MS
local WITNESS_HARD_TIMEOUT_MS = C.WITNESS_HARD_TIMEOUT_MS
local safeCall = Internal.SafeCall
local clamp = Internal.Clamp
local isAuditEnabled = Internal.IsAuditEnabled
local logAudit = Internal.LogAudit
local liveBodyFor = Internal.LiveBodyFor
local buildSpeakerTokens = Internal.BuildSpeakerTokens
local haltActor = Internal.HaltActor
local consumeOneLooseRound = Internal.ConsumeOneLooseRound
local usesInventoryAmmo = Internal.UsesInventoryAmmo
local isLiveHandWeapon = Internal.IsLiveHandWeapon

local function speakLine(speaker, addressee, cause, roleKey, act, tokens, now, threadID)
    local Transport = PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
    if not Transport or type(Transport.ResolveLine) ~= "function" or type(Transport.Deliver) ~= "function" then
        return false, nil
    end
    if type(speaker) ~= "table" or speaker.id == nil then return false, nil end
    local role = (cause and cause.roles and cause.roles[roleKey]) or DEFAULT_ROLES[roleKey] or roleKey
    local poolID = (cause and cause.poolID) or "semantic.companion.need_request"
    local topic = (cause and cause.topic) or "knox_distress"
    local ref = "suicide:" .. tostring(cause and cause.id or "generic") .. ":" .. tostring(role)
        .. ":" .. tostring(speaker.id) .. ":" .. tostring(math.floor(now))
    local ctx = {
        beatRole = role,
        topic = topic,
        inCombat = false,
        suicideCause = cause and cause.id or nil,
        needType = cause and cause.id == "knox_critical" and "knox" or nil,
        needUrgency = "critical",
    }
    local text, res = Transport.ResolveLine(speaker, {
        eventType = "npc_suicide_beat",
        eventID = ref,
        act = act or "INFORM",
        topic = topic,
        poolID = poolID,
        role = role,
        tokens = tokens,
        context = ctx,
        inCombat = false,
    })
    if not text then return false, nil end
    local sent = Transport.Deliver(speaker, now, {
        eventType = "npc_suicide_beat",
        speechEventID = res and res.realizationID or (poolID .. "." .. tostring(role)),
        act = act or "INFORM",
        domain = "social",
        topic = topic,
        channel = "social",
        family = "npc_suicide",
        priority = 88,
        priorityHoldMs = 2000,
        cooldownMs = 500,
        familyCooldownMs = 500,
        ttlMs = 8000,
        clientCooldowns = { familyMs = 400, speakerMs = 400, ambientMs = 200, mergeWindowMs = 0 },
        responsePlanID = res and res.responsePlanID or nil,
        realizationID = res and res.realizationID or nil,
        poolID = res and res.poolID or poolID,
        lightweightBark = true,
        observerOnly = true,
        eventRef = ref,
        threadID = threadID or ref,
        streamKey = "suicide:" .. tostring(speaker.id),
        text = text,
        presentationClass = res and res.presentationClass or "BARK",
        context = ctx,
        addressee = addressee,
    })
    local Perf = PNC.ConvoEngine and PNC.ConvoEngine.SpeechPerformance or nil
    if Perf and type(Perf.ResolveCue) == "function" and type(Perf.Perform) == "function" then
        local cue = Perf.ResolveCue({ poolID = poolID, role = role, act = act })
        if cue then
            Perf.Perform(speaker, cue, now)
        end
    end
    return (tonumber(sent) or 0) > 0, text
end

local function pickSceneForFirearm(firearm, now)
    if firearm and firearm.kind == "rifle" then
        return "suicide.rifle", DELAY_SHOT_RIFLE_MS
    end
    local idx = (math.floor(now) % #HANDGUN_SCENES) + 1
    return HANDGUN_SCENES[idx], DELAY_SHOT_HANDGUN_MS
end

local function applyWitnessGrief(witness)
    if type(witness) ~= "table" or witness.alive == false then return end
    if PNC.IndividualNeeds and type(PNC.IndividualNeeds.Adjust) == "function" then
        pcall(PNC.IndividualNeeds.Adjust, witness, "stress", 0.25)
    elseif type(witness.needs) == "table" then
        witness.needs.stress = clamp((tonumber(witness.needs.stress) or 0) + 0.25, 0, 1)
    end
end

local function resolveLivingNPC(id, fallback)
    if id == nil then return nil end
    local reg = PNC.Registry
    local rec = (reg and type(reg.Get) == "function" and reg.Get(id)) or fallback
    if type(rec) == "table" and rec.alive ~= false then return rec end
    return nil
end

local function releaseWitness(witness)
    if type(witness) == "table" and type(witness.runtime) == "table" then
        witness.runtime.suicideWitness = nil
    end
end

local function attachWitness(witness, roleKind, state, now)
    if type(witness) ~= "table" or witness.alive == false then return end
    witness.runtime = witness.runtime or {}
    -- Build tokens from THIS witness's epistemic perspective so they only use
    -- the victim's proper name if they actually know them!
    local witnessTokens = buildSpeakerTokens(
        witness,
        state.victimSnapshot,
        state.victimSnapshot,
        state.firearm and state.firearm.weaponLabel or "gun",
        state.extraTokens
    )
    witness.runtime.suicideWitness = {
        victimId = state.victimId,
        causeId = state.causeId,
        roleKind = roleKind, -- "primary" or "secondary"
        phase = "watching",
        mournAt = 0,
        expiresAt = now + WITNESS_HARD_TIMEOUT_MS,
        tokens = witnessTokens,
        threadID = state.threadID,
    }
end

local function armWitnessMourning(witness, delayMs, now)
    if type(witness) ~= "table" or witness.alive == false then return end
    local wState = witness.runtime and witness.runtime.suicideWitness or nil
    if not wState then return end
    wState.phase = "mourn_pending"
    wState.mournAt = now + delayMs
    wState.expiresAt = now + delayMs + 6000
end

local function finalizeKill(record, body, state, now)
    local cause = Suicide.Causes[state.causeId]
    local firearm = state.firearm or {}

    -- Arm nearby witnesses to mourn on their own behavior ticks after victim retires
    local w1 = resolveLivingNPC(state.witnessId, state.witnessRef)
    local w2 = resolveLivingNPC(state.secondWitnessId, state.secondWitnessRef)
    if w1 then armWitnessMourning(w1, DELAY_MOURN_MS, now) end
    if w2 then armWitnessMourning(w2, DELAY_MOURN_CHIME_MS, now) end

    if record.runtime then record.runtime.suicideState = nil end

    local deathReason = (cause and cause.deathReason) or "suicide"
    if PNC.Health and type(PNC.Health.Kill) == "function" then
        PNC.Health.Kill(record, body, deathReason)
    else
        record.alive = false
        record.deathReason = deathReason
    end

    if isAuditEnabled() then
        logAudit("executed", {
            "npc=" .. tostring(record.id),
            "cause=" .. tostring(state.causeId),
            "scene=" .. tostring(state.sceneId),
            "weapon=" .. tostring(firearm.fullType or "unknown"),
            "deathReason=" .. tostring(deathReason),
            "ragdoll=" .. tostring(state.ragdollStarted == true),
            "witness=" .. tostring(state.witnessId or "none"),
        })
    end
    return true
end

local function drawWeaponViaCombatPipeline(record, body, now)
    -- Use the exact same CombatStance + Equipment presentation pipeline as
    -- combat so the weapon unholsters into hand in both SP and MP.
    if PNC.CombatStance and type(PNC.CombatStance.Maintain) == "function" then
        pcall(PNC.CombatStance.Maintain, record, now)
    end
    if body and PNC.Equipment and type(PNC.Equipment.Apply) == "function" then
        pcall(PNC.Equipment.Apply, body, record)
    end
end

local function triggerGunshotRagdoll(record, body, liveWeapon)
    if not body then return false end
    -- Release the suicide bump animation so the engine can enter ragdoll/falldown
    if PNC.AnimationScenes and type(PNC.AnimationScenes.Stop) == "function" then
        pcall(PNC.AnimationScenes.Stop, record, body, "suicide_shot")
    end
    safeCall(body, "setBumpType", "")
    safeCall(body, "setUseless", false)
    safeCall(body, "setHitReaction", "ShotHead")
    safeCall(body, "setHitForce", 1.0)
    safeCall(body, "setHitFromBehind", false)

    -- Replicate gunshot reaction to MP clients through the canonical combat lane
    if PNC.Network and type(PNC.Network.BroadcastZombieReaction) == "function" then
        pcall(PNC.Network.BroadcastZombieReaction, body, body, {
            kind = "ranged",
            hitReaction = "ShotHead",
            hitForce = 1.0,
            stagger = false,
        })
    end

    local fakeAttacker = (getCell and safeCall(getCell(), "getFakeZombieForHit")) or body
    local hitApplied = false
    local usableWeapon = (isLiveHandWeapon(liveWeapon) and liveWeapon)
        or (type(liveWeapon) == "table" and body.Hit and liveWeapon)
        or nil
    if usableWeapon and body.Hit then
        safeCall(body, "setHealth", 0.01)
        hitApplied = pcall(function()
            body:Hit(usableWeapon, fakeAttacker, 50, false, 1, false)
        end)
    end
    local ragdollActive = safeCall(body, "isRagdollSimulationActive") == true
    return hitApplied and (ragdollActive or safeCall(body, "isDead") == true)
end

local function executeShotAndKill(record, zombie, state, now)
    local body = zombie or liveBodyFor(record)
    local firearm = state.firearm or {}
    local weapon = firearm.item
    local primaryHand = body and safeCall(body, "getPrimaryHandItem") or nil
    local liveWeapon = (isLiveHandWeapon(primaryHand) and primaryHand)
        or (isLiveHandWeapon(weapon) and weapon)
        or (type(primaryHand) == "table" and primaryHand)
        or nil
    local cause = Suicide.Causes[state.causeId]

    -- 1. Emit full weapon fire effects (muzzle flash, gunshot audio, shell drop, world noise)
    local fxEmitted = false
    if body and PNC.FirearmEffects and type(PNC.FirearmEffects.Emit) == "function" then
        local selfTarget = {
            kind = "npc",
            id = record.id,
            x = safeCall(body, "getX") or record.x,
            y = safeCall(body, "getY") or record.y,
            z = safeCall(body, "getZ") or record.z,
            worldObject = body,
        }
        local ok, emitted = pcall(PNC.FirearmEffects.Emit, record, body, selfTarget, liveWeapon)
        fxEmitted = ok and emitted == true
    end

    if body then
        if not fxEmitted then
            local soundName = firearm.shotSound
                or (liveWeapon and safeCall(liveWeapon, "getSwingSound"))
                or (weapon and safeCall(weapon, "getSwingSound"))
                or (firearm.kind == "rifle" and "MSR788Shoot" or "M9Shoot")
            if soundName and soundName ~= "" then
                safeCall(body, "playSound", soundName)
            end
            local radius = tonumber(firearm.soundRadius)
                or tonumber(liveWeapon and safeCall(liveWeapon, "getSoundRadius"))
                or tonumber(weapon and safeCall(weapon, "getSoundRadius"))
                or (firearm.kind == "rifle" and 70 or 45)
            local volume = tonumber(firearm.soundVolume)
                or tonumber(liveWeapon and safeCall(liveWeapon, "getSoundVolume"))
                or tonumber(weapon and safeCall(weapon, "getSoundVolume"))
                or 80
            if body.addWorldSoundUnlessInvisible then
                safeCall(body, "addWorldSoundUnlessInvisible", radius, volume, true)
            elseif addSound then
                pcall(addSound, body, math.floor(tonumber(record.x) or 0), math.floor(tonumber(record.y) or 0),
                    math.floor(tonumber(record.z) or 0), radius, volume)
            end
        end
        safeCall(body, "splatBloodFloorBig")
    end

    -- 2. Consume 1 round through canonical PNC.Firearms.PrepareShot
    local ammoConsumed = false
    local firearms = PNC.Firearms
    if firearms and type(firearms.PrepareShot) == "function" then
        local ok, shotOk, shotReason, shotMag = pcall(firearms.PrepareShot, record, liveWeapon)
        if ok and shotOk == true then
            ammoConsumed = true
        elseif ok and shotReason == "reload_required" and usesInventoryAmmo(record) and type(shotMag) == "table" then
            ammoConsumed = consumeOneLooseRound(record, shotMag.ammoType, shotMag.itemID)
        end
    end
    if not ammoConsumed and (liveWeapon or weapon) then
        local w = liveWeapon or weapon
        local chambered = safeCall(w, "isRoundChambered")
        if chambered == true and w.setRoundChambered then
            safeCall(w, "setRoundChambered", false)
        else
            local curAmmo = tonumber(safeCall(w, "getCurrentAmmoCount"))
            if curAmmo and curAmmo > 0 and w.setCurrentAmmoCount then
                safeCall(w, "setCurrentAmmoCount", curAmmo - 1)
            end
        end
    end

    -- 3. Cause-specific pre-kill hook (e.g., Knox headshot clears infection to prevent reanimation)
    if cause and type(cause.onBeforeKill) == "function" then
        pcall(cause.onBeforeKill, record, body, state)
    end

    -- 4. Apply Build 42 gun ragdoll physics if supported by the live body;
    -- wait briefly for ragdoll physics to settle before finalizing IsoDeadBody.
    if triggerGunshotRagdoll(record, body, liveWeapon) then
        state.ragdollStarted = true
        state.ragdollStartedAt = now
        state.phase = "ragdoll_settle"
        state.nextAt = now + RAGDOLL_MAX_SETTLE_MS
        if isAuditEnabled() then
            logAudit("ragdoll_started", {
                "npc=" .. tostring(record.id),
                "cause=" .. tostring(state.causeId),
                "fxEmitted=" .. tostring(fxEmitted),
            })
        end
        return true
    end

    return finalizeKill(record, body, state, now)
end

local function abortSequence(record, state, reason)
    if isAuditEnabled() then
        logAudit("abort", {
            "npc=" .. tostring(record and record.id or "unknown"),
            "cause=" .. tostring(state and state.causeId or "unknown"),
            "phase=" .. tostring(state and state.phase or "unknown"),
            "reason=" .. tostring(reason or "interrupted"),
        })
    end
    if record and record.runtime then
        record.runtime.suicideState = nil
    end
    if PNC.CombatStance and type(PNC.CombatStance.Clear) == "function" then
        pcall(PNC.CombatStance.Clear, record)
    end
    if state then
        releaseWitness(resolveLivingNPC(state.witnessId, state.witnessRef))
        releaseWitness(resolveLivingNPC(state.secondWitnessId, state.secondWitnessRef))
    end
end

local function defaultRoll()
    if ZombRand then
        return (tonumber(ZombRand(10000)) or 0) / 10000
    end
    return math.random()
end

local function releaseConflictingPosture(record, body)
    local rt = type(record) == "table" and record.runtime or nil
    if not rt then return end
    local executors = PNC.AutonomyExecutors
    if rt.roamingSeat ~= nil then
        if executors and executors.RoamingSeat and type(executors.RoamingSeat.Stop) == "function" then
            pcall(executors.RoamingSeat.Stop, record, body, "suicide_behavior")
        else
            rt.roamingSeat = nil
        end
    end
    if rt.roamAmbient ~= nil then
        if executors and executors.RoamAmbient and type(executors.RoamAmbient.Stop) == "function" then
            pcall(executors.RoamAmbient.Stop, record, body, "suicide_behavior", "movement")
        else
            rt.roamAmbient = nil
        end
    end
    if rt.animationScene ~= nil and PNC.AnimationScenes and type(PNC.AnimationScenes.Stop) == "function" then
        pcall(PNC.AnimationScenes.Stop, record, body, "suicide_behavior")
    end
end

-- Event-driven entry point for any cause (e.g., Knox 90%, family member death, etc.).

Internal.SpeakLine = speakLine
Internal.PickSceneForFirearm = pickSceneForFirearm
Internal.ApplyWitnessGrief = applyWitnessGrief
Internal.ResolveLivingNPC = resolveLivingNPC
Internal.ReleaseWitness = releaseWitness
Internal.AttachWitness = attachWitness
Internal.ArmWitnessMourning = armWitnessMourning
Internal.FinalizeKill = finalizeKill
Internal.DrawWeaponViaCombatPipeline = drawWeaponViaCombatPipeline
Internal.ExecuteShotAndKill = executeShotAndKill
Internal.AbortSequence = abortSequence
Internal.DefaultRoll = defaultRoll
Internal.ReleaseConflictingPosture = releaseConflictingPosture
