--[[
    PNC Client Presence Visuals
    Ordered entry point for snapshot-to-body presentation.
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}
do -- [folded from PNC_ClientPresenceVisuals_RecordView]
--[[
    PNC Client Presence Visuals: snapshot record views
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}

local Sync = PNC.ClientPresenceSync
local Internal = Sync.Internal
local Const = PNC.Const
local Equipment = PNC.Equipment

local function buildRecordView(snapshot)
    local visualState = snapshot and snapshot.visualState or {}
    local equipmentSummary = snapshot and snapshot.equipmentSummary or {}
    local workPresentation = snapshot and snapshot.workPresentation
        or equipmentSummary.workPresentation
    local primaryFullType = equipmentSummary.primaryFullType
        or workPresentation and workPresentation.fullType
    local moving = visualState.moving == true
    local specialActive = visualState.specialActive == true
    return {
        id = snapshot and snapshot.id or nil,
        activeBehavior = snapshot and snapshot.activeBehavior or snapshot and snapshot.aiState or "Idle",
        activeJob = snapshot and snapshot.activeJob or snapshot and snapshot.aiState or "Idle",
        orderSpec = {
            kind = snapshot and snapshot.orderKind or "none",
        },
        presenceState = snapshot and snapshot.presenceState or Const.PRESENCE_ABSTRACT,
        weaponMode = snapshot and snapshot.weaponMode or "melee",
        isFemale = snapshot and snapshot.isFemale == true or false,
        identitySeed = snapshot and snapshot.identitySeed or 1,
        archetypeID = snapshot and snapshot.archetypeID or nil,
        archetypeLabel = snapshot and snapshot.archetypeLabel or nil,
        health = {
            state = snapshot and snapshot.healthState or "normal",
        },
        outfit = snapshot and snapshot.appearance and snapshot.appearance.outfit or nil,
        identity = snapshot and snapshot.identity or nil,
        appearance = snapshot and snapshot.appearance or nil,
        equipment = {
            primaryFullType = primaryFullType,
            primaryVisual = equipmentSummary.primaryVisual,
            secondaryFullType = equipmentSummary.secondaryFullType,
            worn = equipmentSummary.worn or {},
            wornVisuals = equipmentSummary.wornVisuals or {},
            attached = equipmentSummary.attached or {},
            workPresentation = workPresentation,
        },
        runtime = {
            attackMode = snapshot and snapshot.attackMode == true or false,
            -- Fighting mode mirrored from the authority.  Equipment presentation
            -- reads this so a body that is fighting holds its weapon in hand
            -- even on a frame with no attack action in flight.
            combatStance = snapshot and snapshot.combatStance == true or false,
            backingOutUntil = visualState.backingOut == true and (math.huge) or nil,
            workPresentation = workPresentation,
            debug = snapshot and snapshot.debugState and snapshot.debugState.debugEnabled == true or false,
            localNavigation = {
                provider = visualState.nativeMoveActive == true
                    and "engine_path" or nil,
                nativeActive = visualState.nativeMoveActive == true,
                clientDelegated = visualState.nativeMoveActive == true,
            },
            pathing = {
                phase = moving and "active" or "idle",
                ownerMode = moving and "fake_locomotion" or "idle",
                animSpeed = tonumber(visualState.animSpeed) or 1.0,
                mode = visualState.mode or "walk",
                resolvedMode = visualState.mode or "walk",
                moveAnim = visualState.moveAnim or visualState.anim or "Idle",
                walkType = visualState.walkType or "",
                engineWalkType = visualState.engineWalkType or visualState.walkType or "",
                profileKey = visualState.profileKey or visualState.mode or "walk",
                isRunning = visualState.isRunning == true,
                isCrawling = visualState.isCrawling == true,
                speed = tonumber(visualState.animSpeed) or 1.0,
                specialAnim = specialActive and visualState.specialAnim or nil,
                specialMoveUntil = specialActive and (tonumber(visualState.specialFinishAt) or 0) or 0,
                motionProfile = {
                    animSpeed = tonumber(visualState.animSpeed) or 1.0,
                    moveAnim = visualState.moveAnim or visualState.anim or "Idle",
                    walkType = visualState.walkType or "",
                    engineWalkType = visualState.engineWalkType or visualState.walkType or "",
                    isRunning = visualState.isRunning == true,
                    isCrawling = visualState.isCrawling == true,
                    profileKey = visualState.profileKey or visualState.mode or "walk",
                },
            },
        },
    }
end

local function ensureReplicaClothingSnapshot(snapshot, zombie)
    if not snapshot or not zombie
        or not Equipment
        or not Equipment.EnsureReplicaVisuals
    then
        return false
    end
    return Equipment.EnsureReplicaVisuals(
        zombie,
        buildRecordView(snapshot)
    )
end

Internal.EnsureReplicaClothingSnapshot =
    ensureReplicaClothingSnapshot


Internal.BuildRecordView = buildRecordView
end
require "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_Keys"
require "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_Bandages"
require "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_Attack"
require "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_Treatment"
require "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_Scene"
do -- [folded from PNC_ClientPresenceVisuals_DrinkSound]
--[[
    PNC Client Presence Visuals: resolve and synchronize drink sounds.
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}

local Internal = PNC.ClientPresenceSync.Internal

local function resolveDrinkSound(snapshot)
    local action = snapshot and snapshot.actionInformation or nil
    local visual = snapshot and snapshot.visualState or nil
    local capability = tostring(action and action.capability or "")
    local resourceKind = tostring(action and action.resourceKind or "")
    local fullType = string.lower(tostring(
        action and action.activityItemFullType or ""))
    local waterFill = capability == "survival.fill.water"
        or resourceKind == "water_refill"
    local inventoryDrink = capability == "survival.drink.inventory"
        or resourceKind == "personal_drink"
    local worldDrink = capability == "survival.drink.world"
        or resourceKind == "world_water"
    if not visual or visual.sceneActive ~= true then
        return nil
    end
    if waterFill then
        if tostring(visual.sceneStepId or "") ~= "fill" then
            return nil
        end
        return "GetWaterFromTap"
    end
    if tostring(visual.sceneStepId or "") ~= "drink"
        or not (inventoryDrink or worldDrink)
    then return nil end
    if string.find(fullType, "bottleglass", 1, true)
        or string.find(fullType, "glass", 1, true)
    then return "DrinkingFromBottleGlass" end
    if string.find(fullType, "bottle", 1, true) then
        return "DrinkingFromBottlePlastic"
    end
    if string.find(fullType, "can", 1, true) then
        return "DrinkingFromCan"
    end
    if string.find(fullType, "carton", 1, true) then
        return "DrinkingFromCarton"
    end
    if string.find(fullType, "mug", 1, true) then
        return "DrinkingFromMug"
    end
    if inventoryDrink then return "DrinkingFromGeneric" end
    if resourceKind == "faucet" or fullType == "" then
        return "DrinkingFromTap"
    end
    return "DrinkingFromRiver"
end

local function syncDrinkSound(zombie, snapshot, modData)
    local visual = snapshot and snapshot.visualState or nil
    local sound = resolveDrinkSound(snapshot)
    local key
    local emitter
    local handle
    local stopped
    if not modData then return end
    local function stopCurrentDrinkSound()
        local currentHandle = modData.PNC_ClientDrinkSoundHandle
        local currentSound = modData.PNC_ClientDrinkSoundName
        local currentEmitter = zombie and zombie.getEmitter
            and zombie:getEmitter() or nil
        local ok
        if currentEmitter and currentHandle
            and currentEmitter.stopSoundLocal
        then
            ok = pcall(currentEmitter.stopSoundLocal, currentEmitter,
                currentHandle)
            stopped = ok == true
        end
        if not stopped and currentEmitter and currentSound
            and currentEmitter.stopSoundByName
        then
            pcall(currentEmitter.stopSoundByName, currentEmitter, currentSound)
        end
        if not stopped and zombie and currentHandle
            and zombie.stopOrTriggerSound
        then
            pcall(zombie.stopOrTriggerSound, zombie, currentHandle)
        end
        modData.PNC_ClientDrinkSoundHandle = nil
        modData.PNC_ClientDrinkSoundName = nil
        modData.PNC_ClientDrinkSoundKey = nil
    end
    if not sound then
        stopCurrentDrinkSound()
        return
    end
    key = tostring(visual.sceneId or "") .. ":"
        .. tostring(visual.sceneRevision or 0) .. ":"
        .. tostring(visual.scenePlaybackRevision or 0) .. ":"
        .. tostring(visual.sceneStepStartedAt or 0)
    if modData.PNC_ClientDrinkSoundKey == key then return end
    if modData.PNC_ClientDrinkSoundKey ~= nil then
        stopCurrentDrinkSound()
    end
    emitter = zombie and zombie.getEmitter and zombie:getEmitter() or nil
    if emitter and emitter.playSound then
        local ok
        ok, handle = pcall(emitter.playSound, emitter, sound)
        if not ok then handle = nil end
        modData.PNC_ClientDrinkSoundKey = key
        modData.PNC_ClientDrinkSoundHandle = handle
        modData.PNC_ClientDrinkSoundName = sound
    elseif zombie and zombie.playSound then
        local ok
        ok, handle = pcall(zombie.playSound, zombie, sound)
        if not ok then handle = nil end
        modData.PNC_ClientDrinkSoundKey = key
        modData.PNC_ClientDrinkSoundHandle = handle
        modData.PNC_ClientDrinkSoundName = sound
    end
end

Internal.ResolveDrinkSound = resolveDrinkSound
Internal.SyncDrinkSound = syncDrinkSound
end
require "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_BodyPresentation"
require "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_ActionMotion"
do -- [folded from PNC_ClientPresenceVisuals_Locomotion]
--[[
    PNC Client Presence Visuals: special and locomotion presentation
]]

PNC = PNC or {}
PNC.ClientPresenceSync = PNC.ClientPresenceSync or {}
PNC.ClientPresenceSync.Internal =
    PNC.ClientPresenceSync.Internal or {}

local Sync = PNC.ClientPresenceSync
local Internal = Sync.Internal
local Animation = PNC.Animation
local logClientMotionDebug = Internal.LogClientMotionDebug
local LOCOMOTION_MAINTAIN_MS = 500

local function applyLocomotion(
    snapshot,
    zombie,
    remoteReplica,
    state
)
    local visualState = state.visualState
    local modData = state.modData
    local recordView = state.recordView
    local motionKey = state.motionKey
    local now = state.now
    local specialKey
    local desiredAnim
    local motionChanged
    specialKey = visualState.specialActive and visualState.specialAnim
        and (tostring(visualState.specialAnim) .. ":" .. tostring(visualState.specialFinishAt or 0))
        or nil
    if specialKey and modData and modData.PNC_ClientSpecialKey ~= specialKey then
        if remoteReplica and Animation and Animation.PlayBump then
            Animation.PlayBump(zombie, recordView, visualState.specialAnim)
        end
        modData.PNC_ClientSpecialKey = specialKey
        modData.PNC_ClientMotionKey = motionKey
        return
    end
    if modData and not specialKey and modData.PNC_ClientSpecialKey ~= nil then
        if remoteReplica and Animation and Animation.FinishBump then
            Animation.FinishBump(zombie, true)
        end
        modData.PNC_ClientSpecialKey = nil
        return
    end
    if specialKey then
        return
    end

    if remoteReplica
        and visualState.nativeMoveActive == true
    then
        -- The nearest client submits the PathFindState request. Only its
        -- walk/run presentation style is ours; movement and action-state
        -- variables remain exclusively engine-owned.
        if Animation and Animation.SyncNativeLocomotionStyle then
            Animation.SyncNativeLocomotionStyle(zombie, recordView)
        end
        if modData then
            modData.PNC_ClientMotionKey = motionKey
            modData.PNC_ClientLocomotionMaintainAt = nil
        end
        return
    end

    desiredAnim = visualState.anim or "Idle"
    motionChanged = not modData
        or modData.PNC_ClientMotionKey ~= motionKey
    if remoteReplica and Animation and Animation.Apply
        and motionChanged
    then
        Animation.Apply(zombie, recordView, desiredAnim, recordView.runtime.pathing.motionProfile, visualState.moving == true)
        if modData then
            modData.PNC_ClientMotionKey = motionKey
        end
    end
    if remoteReplica and visualState.moving == true
        and Animation and Animation.SyncLocomotion
        and (
            motionChanged
            or not modData
            or now >= (
                tonumber(modData.PNC_ClientLocomotionMaintainAt)
                    or 0
            )
        )
    then
        Animation.SyncLocomotion(zombie, recordView)
        if modData then
            modData.PNC_ClientLocomotionMaintainAt =
                now + LOCOMOTION_MAINTAIN_MS
        end
        logClientMotionDebug(snapshot, snapshot and snapshot.id or nil, "locomotion_resync", "mode=" .. tostring(visualState.mode or "walk") .. " walkType=" .. tostring(visualState.walkType or ""))
    elseif modData and visualState.moving ~= true then
        modData.PNC_ClientLocomotionMaintainAt = nil
    end
end

Internal.ApplyLocomotion = applyLocomotion
end
require "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_Apply"

return PNC.ClientPresenceSync
