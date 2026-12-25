-- Compatibility and load-order hub for animation target projection.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
Model.Internal = Model.Internal or {}
do -- [folded from PNC_ChoreographyDebugModel_Targets_Catalog]
-- Animation target rows and assignable scene-target resolution.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
local State = Internal.State or Model.State
local actorDefinition = Internal.actorDefinition
local actorDiscoveryRadius = Internal.actorDiscoveryRadius
local findLiveActorRow = Internal.findLiveActorRow
local liveActorName = Internal.liveActorName
local LIVE_PLAYER_ID = Internal.LIVE_PLAYER_ID
local translatedLabel = Internal.translatedLabel

function Model.GetActorForCatalog(catalogName)
    local wanted = catalogName == "player"
        and "local_player" or "nearby_live_npc"
    local selected = State.selectedActorID
    if actorDefinition(selected)
        and Model.GetActorKind(selected) == wanted
    then
        return selected
    end
    local target = Model.GetAnimationTarget(catalogName)
    if target and target.previewOnly ~= true then
        local targetDefinition = actorDefinition(target.actorID)
        if targetDefinition and Model.GetActorKind(target.actorID) == wanted then
            return target.actorID
        end
    end
    return nil
end

-- Animation browsing has two kinds of target. A scene target can receive an
-- assignment; a live preview target only supplies a concrete local body.
-- They deliberately use different keys so a live NPC ID can never be
-- mistaken for a blueprint actor slot ID.
function Model.GetAnimationTargetRows(catalogName)
    local wanted = catalogName == "player"
        and "local_player" or "nearby_live_npc"
    local liveRows = Model.GetLiveActorRows(actorDiscoveryRadius())
    local sceneRows = Model.GetActorRows(Model.GetSnapshot())
    local result = {}
    local bound = {}
    for _, scene in ipairs(sceneRows) do
        if scene.kind == wanted then
            local liveID = scene.liveID
            if not liveID
                and tostring(scene.id) == tostring(State.selectedActorID or "")
                and State.pendingLiveActorID
            then
                local pending = findLiveActorRow(
                    State.pendingLiveActorID,
                    liveRows
                )
                if pending and pending.kind == wanted then
                    liveID = pending.id
                end
            end
            local live = findLiveActorRow(liveID, liveRows)
            local fallbackName = scene.liveName or (
                liveID and ("Unavailable [" .. tostring(liveID) .. "]")
                or "unbound")
            local name = liveActorName(live, fallbackName)
            result[#result + 1] = {
                key = "scene:" .. tostring(scene.id),
                actorID = tostring(scene.id),
                liveID = liveID,
                name = name,
                label = tostring(scene.label) .. " -> " .. name,
                previewOnly = false,
                body = live and live.body or nil,
                record = live and live.record or nil,
            }
            if liveID then bound[tostring(liveID)] = true end
        end
    end

    -- Keep the local player available for isolated player-animation preview,
    -- even when the draft has no player slot. If a slot exists, the explicit
    -- scene row above remains the assignable target.
    if catalogName == "player" then
        local player = findLiveActorRow(LIVE_PLAYER_ID, liveRows)
        if player then
            result[#result + 1] = {
                key = "live:" .. LIVE_PLAYER_ID,
                liveID = LIVE_PLAYER_ID,
                name = liveActorName(player, translatedLabel(
                    "UI_PNC_Choreography_LocalPlayer", "Local player")),
                label = liveActorName(player, translatedLabel(
                    "UI_PNC_Choreography_LocalPlayer", "Local player"))
                    .. " (preview only)",
                previewOnly = true,
                body = player.body,
                record = player.record,
            }
        end
    else
        -- Unbound live NPCs are preview targets. Bound NPCs are represented by
        -- their named scene rows, avoiding an ambiguous duplicate entry.
        for _, live in ipairs(liveRows) do
            if live.kind == wanted and not bound[tostring(live.id)] then
                result[#result + 1] = {
                    key = "live:" .. tostring(live.id),
                    liveID = tostring(live.id),
                    name = liveActorName(live, live.id),
                    label = liveActorName(live, live.id)
                        .. " [" .. tostring(live.id) .. "] (preview only)",
                    previewOnly = true,
                    body = live.body,
                    record = live.record,
                }
            end
        end
    end
    return result
end
end
do -- [folded from PNC_ChoreographyDebugModel_Targets_Selection]
-- Animation target selection and preview validation.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
local State = Internal.State or Model.State
local touch = Internal.touch
local actorDefinition = Internal.actorDefinition

function Model.GetAnimationTarget(catalogName)
    catalogName = catalogName == "player" and "player" or "npc"
    local requested = State.animationTargets[catalogName]
    local rows = Model.GetAnimationTargetRows(catalogName)
    if requested then
        for _, row in ipairs(rows) do
            if row.key == requested then return row end
        end
        -- A disappeared live body must not silently fall back to a different
        -- NPC or scene slot with a similar label.
        return nil
    end
    local selected = State.selectedActorID
    local definition = actorDefinition(selected)
    local wanted = catalogName == "player"
        and "local_player" or "nearby_live_npc"
    if definition and Model.GetActorKind(selected) == wanted then
        for _, row in ipairs(rows) do
            if row.actorID == tostring(selected) then return row end
        end
    end
    return nil
end

function Model.SetAnimationTarget(catalogName, key)
    catalogName = catalogName == "player" and "player" or "npc"
    key = key and tostring(key) or nil
    if not key or key == "" then
        State.animationTargets[catalogName] = nil
        touch()
        return true
    end
    local target
    for _, row in ipairs(Model.GetAnimationTargetRows(catalogName)) do
        if row.key == key then target = row break end
    end
    if not target then return false, "animation_target_not_found" end
    State.animationTargets[catalogName] = key
    if target.previewOnly == true then
        State.selectedActorID = nil
        State.pendingLiveActorID = target.liveID
        if catalogName == "npc" then
            State.selectedNPCID = target.liveID
        else
            State.selectedNPCID = nil
        end
    else
        State.selectedActorID = target.actorID
        State.pendingLiveActorID = nil
        if catalogName == "npc" then State.selectedNPCID = target.liveID end
    end
    touch()
    return true, key
end

function Model.GetPreviewTarget(catalogName)
    local target = Model.GetAnimationTarget(catalogName)
    if not target then return nil, "animation_target_required" end
    if catalogName == "npc" and (not target.body or not target.record) then
        return nil, "animation_target_npc_not_local"
    end
    return target
end
end
return Model
