local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
PNC = PNC or {}
PNC.Equipment = PNC.Equipment or {}
PNC.Equipment.Internal = PNC.Equipment.Internal or {}

local Equipment = PNC.Equipment
local Internal = Equipment.Internal
local Core = PNC.Core
local Visuals = PNC.Visuals
local Inventory = PNC.Inventory

function Equipment.Apply(zombie, record)
    local equipment
    local descriptor
    local ok = true
    local laneOk
    local handsReason
    local reasons = {}
    local workPresentation
    local workHeld
    local primaryFullType

    if not zombie or not record then
        return false, "missing_body_or_record"
    end
    if Internal.isClientOnlyGame() then
        return Equipment.ApplyReplicaVisuals(zombie, record)
    end

    equipment = Equipment.EnsureRecordEquipment(record)
    workPresentation = Equipment.ResolveWorkPresentation
        and Equipment.ResolveWorkPresentation(record) or nil
    workHeld = workPresentation and workPresentation.held == true
    primaryFullType = equipment.primaryFullType
    if not Internal.isAttackMode(record)
        and workHeld and workPresentation
        and workPresentation.fullType
    then
        primaryFullType = workPresentation.fullType
    end
    if PC_RuntimeRole.IsServer() then
        laneOk, reasons[#reasons + 1] =
            Internal.applyWornItems(zombie, equipment, record)
        if not laneOk then ok = false end
        laneOk, reasons[#reasons + 1] =
            Equipment.ApplyReplicaHands(zombie, record)
        if not laneOk then ok = false end
        -- Radio gear is additive and never clears the attachment map, so the
        -- server body can carry it without disturbing holstered weapons. A
        -- failure is contained here: the radio command gate reads the record's
        -- equipment data, not the body, so presentation can never break it.
        if Equipment.RadioGear and Equipment.RadioGear.ApplyToBody then
            Equipment.RadioGear.ApplyToBody(zombie, equipment)
        end
        Visuals.RefreshModel(zombie)
        return ok, table.concat(reasons, "|")
    end
    descriptor = Internal.buildWeaponDescriptor(primaryFullType, true)

    laneOk, reasons[#reasons + 1] = Internal.applyWornItems(zombie, equipment, record)
    if not laneOk then
        ok = false
    end

    laneOk, reasons[#reasons + 1], handsReason = Internal.applyCombatPresentation(
        zombie,
        record,
        equipment,
        descriptor,
        Internal.isAttackMode(record) or workHeld
    )
    reasons[#reasons + 1] = handsReason
    if not laneOk then
        ok = false
    end

    Visuals.RefreshModel(zombie)
    return ok, table.concat(reasons, "|")
end

function Equipment.ApplyHands(zombie, record)
    local equipment
    local descriptor
    local ok
    local reason
    local workPresentation
    local workHeld
    local primaryFullType

    if not zombie or not record then
        return false, "missing_body_or_record"
    end
    if Internal.isNetworkedGame() then
        return Equipment.ApplyReplicaHands(zombie, record)
    end

    equipment = Equipment.EnsureRecordEquipment(record)
    workPresentation = Equipment.ResolveWorkPresentation
        and Equipment.ResolveWorkPresentation(record) or nil
    workHeld = workPresentation and workPresentation.held == true
    primaryFullType = equipment.primaryFullType
    if not Internal.isAttackMode(record)
        and workHeld and workPresentation
        and workPresentation.fullType
    then
        primaryFullType = workPresentation.fullType
    end
    descriptor = Internal.buildWeaponDescriptor(primaryFullType, true)
    ok, _, reason = Internal.applyCombatPresentation(
        zombie,
        record,
        equipment,
        descriptor,
        Internal.isAttackMode(record) or workHeld
    )
    Visuals.RefreshModel(zombie)
    return ok, reason
end
