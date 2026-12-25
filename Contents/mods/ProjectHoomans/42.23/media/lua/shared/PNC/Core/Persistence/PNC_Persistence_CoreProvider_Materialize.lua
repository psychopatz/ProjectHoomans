-- Live body materialization, dematerialization, inventory hooks, and world reconciliation.

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Adapter = PNC.Persistence.CoreProvider
local Internal = Adapter.Internal
local Core = PNC.Core
local ActorInventoryBridge = Internal.ActorInventoryBridge
local actors = Internal.actors
local provider = Internal.provider
local owner = Internal.owner
local providerID = Internal.providerID
local position = Internal.position
local projectProviderLease = Internal.projectProviderLease
local buildRecord = Internal.buildRecord

local function bodyID(body, spec)
    local value = type(spec) == "table" and (spec.bodyID or spec.bodyId)
        or nil
    if value ~= nil and tostring(value) ~= "" and tostring(value) ~= "0" then
        return tostring(value)
    end
    if type(spec) == "table" and type(spec.bodyIDFor) == "function" then
        value = spec.bodyIDFor(body)
        if value ~= nil and tostring(value) ~= ""
            and tostring(value) ~= "0"
        then return tostring(value) end
    end
    if type(body) == "table" then
        value = body.bodyID or body.bodyId or body.id
        if value ~= nil and tostring(value) ~= "" then
            return tostring(value)
        end
        if type(body.getPersistentOutfitID) == "function" then
            value = body:getPersistentOutfitID()
            if value ~= nil and tostring(value) ~= "0" then
                return tostring(value)
            end
        end
        if type(body.getOnlineID) == "function" then
            value = body:getOnlineID()
            if value ~= nil and tonumber(value) and tonumber(value) >= 0 then
                return tostring(value)
            end
        end
    end
    return nil
end

-- Core-owned actors enter Project Hoomans through this adapter instead of the
-- normal Presence.Materialize path. Keep that provider handoff on the same
-- presentation contract as every other live NPC: the body factory only
-- creates a managed shell; animation, human visuals, inventory, equipment,
-- and the lifecycle token still have to be applied before registration.
local function configureMaterializedBody(record, body, lifecycle)
    local inventoryOK
    local inventoryReason
    local token
    local tokenReason
    if not record or not body then
        return nil, "materialized_body_configuration_input_required"
    end
    if body.DoZombieStats then body:DoZombieStats() end
    record.runtime = record.runtime or {}
    record.runtime.target = nil

    if PNC.Animation and PNC.Animation.ApplyLiveSetup then
        PNC.Animation.ApplyLiveSetup(body, record)
    end
    if PNC.Visuals and PNC.Visuals.ApplyHumanVisuals then
        PNC.Visuals.ApplyHumanVisuals(body, record)
    end

    if type(body.getInventory) == "function"
        and PNC.Inventory
        and type(PNC.Inventory.MaterializeLooseInventory) == "function"
    then
        inventoryOK, inventoryReason =
            PNC.Inventory.MaterializeLooseInventory(record, body)
        if not inventoryOK then
            return nil, inventoryReason
                or "physical_inventory_materialize_failed"
        end
    end

    if PNC.Equipment and PNC.Equipment.Apply then
        PNC.Equipment.Apply(body, record)
    end
    if lifecycle and lifecycle.EnsureLiveShellIdentityToken then
        token, _, tokenReason = lifecycle.EnsureLiveShellIdentityToken(
            record, body)
        if not token
            and tokenReason ~= "not_authority"
            and Core and Core.LogWarn
        then
            Core.LogWarn("PNC live shell token unavailable npc="
                .. tostring(record.id)
                .. " reason=" .. tostring(tokenReason or "unknown"))
        end
    end
    if PNC.LiveBodyControl
        and PNC.LiveBodyControl.SetManagedBodyUseless
    then
        PNC.LiveBodyControl.SetManagedBodyUseless(body, true)
    end
    return true
end

function Adapter.BuildRecord(actor, core, baseRecord)
    local service = provider(core)
    if not service or type(service.Project) ~= "function" then
        return nil, "core_provider_unavailable"
    end
    local projection, reason = service.Project(actor)
    if not projection then return nil, reason end
    return buildRecord(projection, baseRecord), projection
end

function Adapter.Project(actor, core)
    local service = provider(core)
    if not service or type(service.Project) ~= "function" then
        return nil, "core_provider_unavailable"
    end
    return service.Project(actor)
end

function Adapter.Acquire(actor, core, spec)
    local service = provider(core)
    if not service or type(service.Acquire) ~= "function" then
        return nil, "core_provider_unavailable"
    end
    spec = type(spec) == "table" and spec or {}
    spec.provider = providerID(spec)
    spec.owner = owner(spec)
    return service.Acquire(actor, spec)
end

function Adapter.Materialize(actor, core, spec)
    local service = provider(core)
    local record
    local projection
    local reason
    local lifecycle
    local factory
    local body
    local bodyReason
    local id
    local nextActor
    local rollback
    if not service or type(service.Project) ~= "function"
        or type(service.Materialize) ~= "function"
    then
        return nil, "core_provider_unavailable"
    end
    spec = type(spec) == "table" and spec or {}
    record, projection = Adapter.BuildRecord(actor, core, spec.record)
    if not record then return nil, projection end
    if projection.providerLease
        and projection.providerLease.state == "materialized"
    then
        return nil, "body_lease_active"
    end
    local hydratedInventory, hydrateReason =
        ActorInventoryBridge.HydrateRecord(record, projection)
    if not hydratedInventory then
        return nil, hydrateReason or "core_inventory_hydration_failed"
    end
    projectProviderLease(record, projection.providerLease.leaseID)
    lifecycle = spec.lifecycle or PNC.BodyLifecycle
    factory = spec.bodyFactory or spec.spawn
    if type(factory) ~= "function" and lifecycle
        and type(lifecycle.SpawnLiveBody) == "function"
    then
        factory = lifecycle.SpawnLiveBody
    end
    if type(factory) ~= "function" then return nil, "body_factory_required" end
    body, bodyReason = factory(
        record,
        spec.position or position(actor),
        spec.reason or "core_provider_materialize"
    )
    if not body then return nil, bodyReason or "body_spawn_failed" end
    id = bodyID(body, spec)
    if not id then
        rollback = spec.cleanup or spec.destroy
        if type(rollback) == "function" then rollback(body, record, spec) end
        return nil, "body_id_required"
    end
    local configured, configurationReason = configureMaterializedBody(
        record, body, lifecycle)
    if not configured then
        rollback = spec.cleanup or spec.destroy
        if type(rollback) == "function" then
            rollback(body, record, spec)
        end
        return nil, configurationReason
    end
    if type(spec.applyProjection) == "function" then
        local applied = spec.applyProjection(body, projection, record)
        if applied == false then
            rollback = spec.cleanup or spec.destroy
            if type(rollback) == "function" then rollback(body, record, spec) end
            return nil, "body_projection_rejected"
        end
    end

    nextActor, reason = service.Materialize(actor, {
        provider = providerID(spec),
        owner = owner(spec),
        bodyID = id,
        authority = spec.authority,
        now = spec.now,
    })
    if not nextActor then
        rollback = spec.cleanup or spec.destroy
        if type(rollback) == "function" then rollback(body, record, spec) end
        return nil, reason
    end
    projectProviderLease(record, nextActor.providerLease.leaseID)
    if lifecycle and type(lifecycle.StampLiveBody) == "function" then
        lifecycle.StampLiveBody(record, body)
    end
    if spec.registerBody == true and PNC.Registry
        and type(PNC.Registry.RegisterLiveZombie) == "function"
    then
        PNC.Registry.RegisterLiveZombie(record, body)
    end
    return {
        actor = nextActor,
        record = record,
        projection = service.Project(nextActor),
        body = body,
        bodyID = id,
        leaseID = nextActor.providerLease.leaseID,
    }
end

function Adapter.Dematerialize(actor, core, spec)
    local service = provider(core)
    local record
    local projection
    local reason
    local lifecycle
    local body
    local remover
    local removed
    local nextActor
    local capturedInventory
    local captureMode
    if not service or type(service.Project) ~= "function"
        or type(service.Dematerialize) ~= "function"
    then
        return nil, "core_provider_unavailable"
    end
    spec = type(spec) == "table" and spec or {}
    record, projection = Adapter.BuildRecord(actor, core, spec.record)
    if not record then return nil, projection end
    if type(record.inventory) ~= "table" then
        local hydratedInventory
        local hydrateReason
        hydratedInventory, hydrateReason =
            ActorInventoryBridge.HydrateRecord(record, projection)
        if not hydratedInventory then
            return nil, hydrateReason
                or "core_inventory_hydration_failed"
        end
    end
    body = spec.body
    if not body and PNC.Registry
        and type(PNC.Registry.GetLiveZombie) == "function"
    then
        body = PNC.Registry.GetLiveZombie(actor.actorId)
    end
    if not body then return nil, "body_required" end
    lifecycle = spec.lifecycle or PNC.BodyLifecycle
    remover = spec.removeBody or spec.destroy
    if type(remover) ~= "function" and lifecycle
        and type(lifecycle.RemoveLiveBody) == "function"
    then
        remover = lifecycle.RemoveLiveBody
    end
    if type(remover) ~= "function" then return nil, "body_remover_required" end

    if body and type(body.getInventory) == "function"
        and PNC.Inventory
        and type(PNC.Inventory.CaptureLooseInventory) == "function"
    then
        local inventoryOK
        inventoryOK, reason = PNC.Inventory.CaptureLooseInventory(
            record, body)
        if not inventoryOK then
            return nil, reason or "physical_inventory_capture_failed"
        end
    end

    capturedInventory, captureMode, reason =
        ActorInventoryBridge.CaptureRecord(record, actor)
    if not capturedInventory then
        return nil, reason or captureMode
            or "core_inventory_capture_failed"
    end

    removed = remover(record, body, spec.reason or "core_provider_dematerialize")
    if removed == false then return nil, "body_release_failed" end

    nextActor, reason = service.Dematerialize(actor, {
        provider = providerID(spec),
        owner = owner(spec),
        bodyID = spec.bodyID or projection.providerLease.bodyID,
        authority = spec.authority,
        now = spec.now,
    })
    if not nextActor then return nil, reason end
    nextActor.personalInventory = capturedInventory
    record.personalInventory = capturedInventory
    record.runtime.coreInventoryCapturedMode = captureMode
    record.runtime.bodyLease = nil
    record.runtime.coreProvider = providerID(spec)
    return {
        actor = nextActor,
        record = record,
        projection = service.Project(nextActor),
        body = body,
        bodyID = projection.providerLease.bodyID,
        leaseID = nextActor.providerLease.leaseID,
    }
end

function Adapter.HydrateInventory(actor, record)
    return ActorInventoryBridge.HydrateRecord(record, actor)
end

function Adapter.CaptureInventory(actor, record)
    return ActorInventoryBridge.CaptureRecord(record, actor)
end

function Adapter.Release(actor, core, spec)
    local service = provider(core)
    if not service or type(service.Release) ~= "function" then
        return nil, "core_provider_unavailable"
    end
    spec = type(spec) == "table" and spec or {}
    spec.provider = providerID(spec)
    spec.owner = owner(spec)
    return service.Release(actor, spec)
end

local function reconcileExistingWorld()
    if not PC_RuntimeRole.IsServer() then return end
    if PsychopatzCore then
        local worldAdapter = PNC.CoreSurvivorWorldAdapter
        if worldAdapter
            and type(worldAdapter.ReconcileExistingWorld) == "function"
        then
            local report, reason = worldAdapter.ReconcileExistingWorld()
            if not report then
                if PNC.Core and PNC.Core.LogWarn then
                    PNC.Core.LogWarn(
                        "PNC Core SurvivorWorld reconciliation deferred"
                            .. " reason=" .. tostring(reason or "unknown")
                    )
                end
            elseif #report.failures > 0
                and PNC.Core and PNC.Core.LogWarn
            then
                PNC.Core.LogWarn(
                    "PNC Core SurvivorWorld reconciliation partial"
                        .. " failures=" .. tostring(#report.failures)
                )
            end
        end
    end
end

if Events and Events.OnInitGlobalModData
    and type(Events.OnInitGlobalModData.Add) == "function"
    and not Adapter.ReconcileInitHookRegistered
then
    Adapter.ReconcileInitHookRegistered = true
    Events.OnInitGlobalModData.Add(reconcileExistingWorld)
end

if Events and Events.OnServerStarted
    and type(Events.OnServerStarted.Add) == "function"
    and not Adapter.ReconcileServerHookRegistered
then
    Adapter.ReconcileServerHookRegistered = true
    Events.OnServerStarted.Add(reconcileExistingWorld)
end
