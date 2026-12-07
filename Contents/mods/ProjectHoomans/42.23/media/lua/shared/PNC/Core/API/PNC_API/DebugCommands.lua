PNC = PNC or {}
PNC.API = PNC.API or {}
PNC.API.Internal = PNC.API.Internal or {}

local API = PNC.API
local Internal = API.Internal
local Core = PNC.Core
local Registry = PNC.Registry
local Presence = PNC.Presence
local Equipment = PNC.Equipment
local Health = PNC.Health
local Inventory = PNC.Inventory
local Network = PNC.Network

local function handlePresence(record, npcId, command)
    if command == "force_live" then
        record.runtime.forceLive = true
        record.runtime.forceAbstract = false
        record.runtime.hardAbstract = false
        Presence.Materialize(record, "debug_force_live")
        return true, true
    end
    if command == "force_abstract" then
        record.runtime.forceAbstract = nil
        record.runtime.hardAbstract = true
        record.runtime.forceLive = false
        Presence.Abstract(record, "debug_force_abstract")
        return true, true
    end
    return false
end

local function handleHealth(record, npcId, command, args)
    local zombie
    if command == "heal" then
        zombie = Registry.GetLiveZombie(npcId)
        Health.Recover(record, zombie)
        Network.BroadcastRecord(record, "heal")
        return true, true
    end
    if command == "revive" then
        zombie = Registry.GetLiveZombie(npcId)
        if Health.CanRevive and not Health.CanRevive(record) then
            return true, false
        end
        Health.Revive(record, zombie)
        Network.BroadcastRecord(record, "bandaged_all")
        return true, true
    end
    if command == "damage" then
        return true, API.ApplyDamage(npcId, {
            amount = tonumber(args and args.amount or 10) or 10,
            type = "debug",
        })
    end
    if command == "damage_part" then
        return true, API.ApplyDebugWound(npcId, args or {})
    end
    if command == "infection" then
        return true, API.ApplyDebugInfection(npcId, args or {})
    end
    if command == "clear_infection" then
        return true, API.ClearKnoxInfection(
            npcId,
            "debug_infection_cleared"
        )
    end
    if command == "bandage_almost_dirty" then
        return true, API.DebugBandageAlmostDirty(
            npcId,
            args and args.partId
        )
    end
    if command == "debug_wound_state" then
        return true, API.ApplyDebugWoundState(npcId, args or {})
    end
    return false
end

local function runAnimationCommand(record, zombie, command, args)
    if command == "animation_scene_play" then
        record.runtime = record.runtime or {}
        local p1 = args and args.propPrimary and tostring(args.propPrimary) or nil
        local p2 = args and args.propSecondary and tostring(args.propSecondary) or nil
        if (p1 and p1 ~= "") or (p2 and p2 ~= "") then
            record.runtime.debugActionProps = {
                primary = (p1 and p1 ~= "") and p1 or nil,
                secondary = (p2 and p2 ~= "") and p2 or nil,
            }
        else
            record.runtime.debugActionProps = nil
        end
        return PNC.AnimationSceneDebug.Play(record, zombie, args and args.sceneId, {
            durationMs = args and args.durationMs,
            reason = "debug_scene_command",
        })
    end
    if command == "animation_scene_pool_step" then
        return PNC.AnimationSceneDebug.PlayPoolOnce(
            record,
            zombie,
            args and args.pool,
            { reason = "debug_scene_pool_step" }
        )
    end
    if command == "animation_scene_pool_start" then
        return PNC.AnimationSceneDebug.StartPoolCycle(
            record,
            zombie,
            args and args.pool,
            { gapMs = args and args.gapMs }
        )
    end
    if record and record.runtime then
        record.runtime.debugActionProps = nil
    end
    return PNC.AnimationSceneDebug.Stop(
        record,
        zombie,
        "debug_scene_command_stop"
    )
end

local function handleAnimation(record, npcId, command, args)
    local supported = command == "animation_scene_play"
        or command == "animation_scene_pool_step"
        or command == "animation_scene_pool_start"
        or command == "animation_scene_stop"
    local applied
    local reason
    if not supported then return false end
    applied, reason = runAnimationCommand(
        record,
        Registry.GetLiveZombie(npcId),
        command,
        args
    )
    Network.BroadcastRecord(record, "animation_scene_debug")
    return true, applied, reason
end

local function handleMap(record, npcId, command, args)
    if command == "set_map_presentation" then
        return true, API.MapPresentation.Set(npcId, args or {}) ~= nil
    end
    if command == "set_map_known" then
        return true, API.MapPresentation.SetKnown(
            npcId,
            args and args.playerKey,
            args and args.known == true
        ) ~= nil
    end
    return false
end

local function syncWeaponMode(record)
    record.weaponMode = record.equipment
        and record.equipment.primaryFullType
        and Equipment.ResolveWeaponMode(record.equipment.primaryFullType)
        or "melee"
end

local function syncAndApplyEquipment(record, reason, scope)
    if Inventory and Inventory.SyncFromEquipment then
        Inventory.SyncFromEquipment(record, reason)
    end
    syncWeaponMode(record)
    return Internal.ApplyLiveEquipment(record, "equipment", scope)
end

local function setEquipmentSlot(record, args)
    local slotKind = tostring(args and args.slotKind or "")
    local slotName = tostring(args and args.slotName or "")
    local itemType = args and args.fullType or nil
    if itemType ~= nil and tostring(itemType) == "" then itemType = nil end
    if slotKind == "primary" then
        Equipment.SetPrimary(record, itemType)
    elseif slotKind == "secondary" then
        Equipment.SetSecondary(record, itemType)
    elseif slotKind == "attached" and slotName ~= "" then
        Equipment.SetAttached(record, slotName, itemType)
    elseif slotKind == "worn" and slotName ~= "" then
        Equipment.SetWorn(record, slotName, itemType)
    else
        return false
    end
    return true
end

local function handleEquipment(record, npcId, command, args)
    local copied
    local reason
    local applied
    if command == "set_weapon_mode" then
        record.weaponMode = tostring(
            args and args.weaponMode or record.weaponMode or "melee"
        )
        Internal.RefreshEquipmentRuntime(record)
        Registry.MarkDirty(record, "equipment")
        Network.BroadcastRecord(record, "weapon_mode")
        return true, true
    end
    if command == "copy_held_weapon" then
        local fullType = args and args.weaponFullType or nil
        Core.LogRecordDebug(record, "NPC " .. tostring(npcId)
            .. " copy_held_weapon requested fullType=" .. tostring(fullType))
        Equipment.SetPrimary(record, fullType)
        syncAndApplyEquipment(record, "copy_held_weapon", "hands")
        return true, true
    end
    if command == "copy_player_loadout" then
        copied, reason = Equipment.CopyCharacterLoadout(
            record,
            args and args.sourcePlayer or nil
        )
        Core.LogRecordDebug(record, "NPC " .. tostring(npcId)
            .. " copy_player_loadout copied=" .. tostring(copied)
            .. " reason=" .. tostring(reason))
        if not copied then return true, false end
        applied = syncAndApplyEquipment(record, "copy_player_loadout")
        return true, applied ~= false
    end
    if command == "set_equipment_slot" then
        if not setEquipmentSlot(record, args) then return true, false end
        applied = syncAndApplyEquipment(record, "debug_equipment_slot")
        Registry.MarkDirty(record, "equipment")
        Network.BroadcastRecord(record, "equipment")
        return true, applied ~= false
    end
    if command == "clear_equipment" then
        applied = API.SetLoadout(npcId, { worn = {}, attached = {} })
        if applied then
            Registry.MarkDirty(record, "equipment")
            Network.BroadcastRecord(record, "equipment")
        end
        return true, applied
    end
    return false
end

local function handleDebugToggle(record, _, command)
    if command ~= "toggle_debug" then return false end
    record.runtime = record.runtime or {}
    record.runtime.debug = record.runtime.debug ~= true
    Core.LogInfo("record_debug npc=" .. tostring(record.id)
        .. " name=" .. tostring(record.name or "Unknown NPC")
        .. " enabled=" .. tostring(record.runtime.debug == true))
    Network.BroadcastRecord(record, "debug_toggle")
    return true, true
end

local function handleForceShareItem(record, _, command, args)
    if command ~= "force_share_item" then return false end
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if not beats or type(beats.ForceShareItemFromDonor) ~= "function" then
        return true, false, "item_share_unavailable"
    end
    local ok, res = beats.ForceShareItemFromDonor(record, args)
    return true, ok == true, res
end

local function handleForceRipClothing(record, _, command, args)
    if command ~= "force_rip_clothing" then return false end
    local service = PNC.WorldItemService
    if not service or type(service.RequestBandageRip) ~= "function" then
        return true, false, "world_item_service_unavailable"
    end
    local ok, reason, intent = service.RequestBandageRip(record, {
        urgent = true,
        force = true,
        allowRestrictedZones = true,
        radius = tonumber(type(args) == "table" and args.radius) or 14,
    })
    if Core and Core.LogInfo then
        local cand = intent and intent.candidate or nil
        local itemType = cand and cand.itemCtx and cand.itemCtx.fullType or ""
        Core.LogInfo("debug_force_rip_clothing npc=" .. tostring(record.id)
            .. " ok=" .. tostring(ok == true)
            .. " reason=" .. tostring(reason or "")
            .. " source=" .. tostring(cand and cand.sourceType or "")
            .. " item=" .. tostring(itemType))
    end
    return true, ok == true, reason
end

local function handleTriggerSuicide(record, npcId, command, args)
    if command ~= "trigger_suicide" then return false end
    local suicide = PNC.BehaviorSuicide
    if not suicide or type(suicide.TryTrigger) ~= "function" then
        return true, false, "suicide_behavior_unavailable"
    end
    local causeId = tostring((type(args) == "table" and args.cause) or "knox_critical")
    local zombie = Registry.GetLiveZombie and Registry.GetLiveZombie(npcId) or nil
    local ok, res = suicide.TryTrigger(record, zombie, causeId, {
        force = true,
    })
    if Core and Core.LogInfo then
        Core.LogInfo("debug_trigger_suicide npc=" .. tostring(record.id)
            .. " cause=" .. causeId
            .. " ok=" .. tostring(ok == true)
            .. " result=" .. tostring(type(res) == "table" and res.sceneId or res or "ok"))
    end
    return true, ok == true, res
end

local function handleForceSit(record, npcId, command)
    if command ~= "force_sit" then return false end
    local zombie = Registry.GetLiveZombie and Registry.GetLiveZombie(npcId) or nil
    local now = Core and Core.Now and Core.Now() or 0
    local execs = PNC.AutonomyExecutors or {}
    local facilitySeat = execs.FacilitySeat
    local roamingSeat = execs.RoamingSeat
    record.runtime = record.runtime or {}

    -- Release any existing conflicting seat/activity cleanly first
    if record.runtime.roamingSeat and roamingSeat and type(roamingSeat.Stop) == "function" then
        roamingSeat.Stop(record, zombie, "debug_force_sit_restart")
    end
    if record.runtime.facilityActivity and PNC.FacilityJobs and type(PNC.FacilityJobs.Stop) == "function" then
        PNC.FacilityJobs.Stop(record, "debug_force_sit_restart")
    end
    if PNC.BehaviorCommon and type(PNC.BehaviorCommon.ClearCombatTarget) == "function" then
        PNC.BehaviorCommon.ClearCombatTarget(record, "debug_force_sit", zombie)
    end

    local ok = false
    local lane = "none"
    local detail = "no_seat_found"

    -- 1. Colonists at home or camp use the canonical FacilitySeat pipeline
    if facilitySeat and type(facilitySeat.IsEligible) == "function"
        and type(facilitySeat.AcquireSeat) == "function"
        and type(facilitySeat.StartSeat) == "function"
    then
        local allowed, camp, base = facilitySeat.IsEligible(record)
        if allowed then
            local acquired = facilitySeat.AcquireSeat(record, zombie, camp, base)
            if acquired and acquired.target then
                ok = facilitySeat.StartSeat(record, acquired, camp, zombie) == true
                lane = camp and "camp_facility_seat" or "home_facility_seat"
                detail = ok and tostring(acquired.resourceKey or "started") or "facility_seat_start_failed"
            end
        end
    end

    -- 2. AI-owned NPCs (or any NPC outside a home/camp seat) use canonical RoamingSeat
    if not ok and zombie and roamingSeat
        and type(roamingSeat.FindCandidate) == "function"
        and type(roamingSeat.StartCandidate) == "function"
    then
        local candidate = roamingSeat.FindCandidate(record, zombie)
        if candidate and candidate.resource and candidate.target then
            ok = roamingSeat.StartCandidate(record, zombie, candidate, now, "roam", { debugForce = true }) == true
            lane = "roaming_seat"
            detail = ok and tostring(candidate.resource.resourceKey or "started") or "roaming_seat_start_failed"
        end
    end

    if Core and Core.LogInfo then
        Core.LogInfo("debug_force_sit npc=" .. tostring(record.id)
            .. " ok=" .. tostring(ok == true)
            .. " lane=" .. tostring(lane)
            .. " detail=" .. tostring(detail))
    end
    return true, ok == true, detail
end

local HANDLERS = {
    handlePresence,
    handleHealth,
    handleAnimation,
    handleMap,
    handleEquipment,
    handleDebugToggle,
    handleForceShareItem,
    handleForceRipClothing,
    handleForceSit,
    handleTriggerSuicide,
}

function API.DebugCommand(npcId, command, args)
    local record = Registry.Get(npcId)
    local handled
    local result
    local reason
    local i
    if not record then return false end
    for i = 1, #HANDLERS do
        handled, result, reason = HANDLERS[i](record, npcId, command, args)
        if handled then return result, reason end
    end
    return false
end
