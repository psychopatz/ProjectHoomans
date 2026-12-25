-- Compatibility and load-order hub for Puppet Opera draft responsibilities.
--
-- Keep this existing model spoke path stable. The draft catalog, construction,
-- persistence, and validation contracts are loaded in explicit order while
-- continuing to attach the same public methods to the shared Model table.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
Model.Internal = Model.Internal or {}
do -- [folded from PNC_ChoreographyDebugModel_Drafts_Catalog]
-- Blueprint catalog, selection, and draft-state access for Puppet Opera.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
local State = Internal.State or Model.State
local Blueprints = Internal.Blueprints
local loadPersistentBlueprints = Internal.loadPersistentBlueprints
local touch = Internal.touch
local currentDraft = Internal.currentDraft
local blueprintLabel = Internal.blueprintLabel

local function _compareSort1(left, right)
    return tostring(left.id) < tostring(right.id)
end

function Model.GetBlueprints()
    loadPersistentBlueprints()
    local result = {}
    local seen = {}
    for _, blueprint in ipairs(Blueprints and Blueprints.List() or {}) do
        local id = tostring(blueprint.id)
        if blueprint.hiddenFromPicker ~= true then
            seen[id] = true
            result[#result + 1] = {
                id = id,
                label = blueprintLabel(blueprint),
                description = blueprint.description or "",
                sceneType = blueprint.sceneType,
                dirty = State.dirtyByID[id] == true,
            }
        end
    end
    for id, draft in pairs(State.drafts) do
        if not seen[tostring(id)] and draft and draft.hiddenFromPicker ~= true then
            result[#result + 1] = {
                id = tostring(id),
                label = blueprintLabel(draft),
                description = draft.description or "",
                sceneType = draft.sceneType,
                dirty = true,
            }
        end
    end
    PC_Util.sort(result, _compareSort1)
    return result
end

function Model.GetBlueprintID()
    return tostring(State.blueprintID)
end

function Model.IsDirty(id)
    return State.dirtyByID[tostring(id or State.blueprintID)] == true
end

function Model.SetBlueprintID(id)
    loadPersistentBlueprints()
    id = tostring(id or "")
    if id == "" or (
        not (Blueprints and Blueprints.Get(id))
        and not State.drafts[id]
    )
    then
        return false, "blueprint_not_found"
    end
    State.blueprintID = id
    currentDraft()
    State.selectedActorID = nil
    State.selectedBeatIndex = 1
    State.pendingLiveActorID = nil
    State.animationTargets = {}
    State.actorBindings[id] = {}
    State.editorError = nil
    touch()
    return true
end

function Model.GetDraft()
    return currentDraft()
end

function Model.ClearActorBindings()
    State.actorBindings[tostring(State.blueprintID or "")] = {}
    State.selectedActorID = nil
    State.selectedNPCID = nil
    State.pendingLiveActorID = nil
    State.animationTargets = {}
    touch()
end
end
do -- [folded from PNC_ChoreographyDebugModel_Drafts_Creation]
-- New and duplicate draft construction for Puppet Opera.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
local State = Internal.State or Model.State
local Blueprints = Internal.Blueprints
local loadPersistentBlueprints = Internal.loadPersistentBlueprints
local copy = Internal.copy
local markChanged = Internal.markChanged
local currentDraft = Internal.currentDraft

function Model.DuplicateBlueprint()
    local source = currentDraft()
    if not source then return false, "blueprint_not_found" end
    local base = tostring(source.id) .. "_copy"
    local id = base
    local serial = 2
    while (Blueprints and Blueprints.Get(id)) or State.drafts[id] do
        id = base .. tostring(serial)
        serial = serial + 1
    end
    local draft = copy(source)
    draft.id = id
    draft.label = tostring(source.label or id) .. " (copy)"
    draft.hiddenFromPicker = nil
    State.drafts[id] = draft
    State.bases[id] = copy(draft)
    State.dirtyByID[id] = true
    State.blueprintID = id
    State.selectedActorID = nil
    State.selectedBeatIndex = 1
    State.pendingLiveActorID = nil
    State.animationTargets = {}
    State.actorBindings[id] = {}
    markChanged()
    return true, draft
end

function Model.CreateNew()
    loadPersistentBlueprints()
    local base = "opera.new_scene"
    local id = base
    local serial = 2
    while (Blueprints and Blueprints.Get(id)) or State.drafts[id] do
        id = base .. "_" .. tostring(serial)
        serial = serial + 1
    end
    local draft = {
        id = id,
        version = 1,
        definitionType = "opera",
        sceneType = "custom",
        label = "New Opera Scene",
        description = "Author a multi-actor scene from explicit actor slots.",
        actors = {},
        anchorFrame = {
            origin = "server_player_relative",
            orientation = "player_facing",
            tolerance = 0.75,
            anchors = {},
        },
        beats = {
            {
                id = "beat_1",
                durationMs = 900,
                synchronization = "arrival_and_start_barrier",
                tracks = {},
            },
        },
        playback = {
            defaultMode = "once",
            allowLoop = true,
            gapMs = 250,
        },
    }
    State.drafts[id] = draft
    State.bases[id] = copy(draft)
    State.dirtyByID[id] = true
    State.blueprintID = id
    State.selectedActorID = nil
    State.selectedBeatIndex = 1
    State.pendingLiveActorID = nil
    State.actorBindings[id] = {}
    State.animationTargets = {}
    markChanged()
    return true, draft
end
end
do -- [folded from PNC_ChoreographyDebugModel_Drafts_Persistence]
-- Save and rollback operations for Puppet Opera drafts.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
local State = Internal.State or Model.State
local Blueprints = Internal.Blueprints
local copy = Internal.copy
local touch = Internal.touch
local currentDraft = Internal.currentDraft

function Model.SaveDraft()
    local draft = currentDraft()
    if not draft or not Blueprints then return false, "blueprint_not_found" end
    local normalized, reason = Blueprints.Normalize(draft.id, draft)
    if not normalized then
        State.editorError = reason
        return false, reason
    end
    local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
    if Backend.isAvailable() then
        local storage = require "PNC/Choreography/PNC_ChoreographyStorage"
        local stored, storeReason, storedDefinition = storage.Save(normalized)
        if not stored then
            State.editorError = storeReason
            return false, storeReason
        end
        normalized = storedDefinition or normalized
    end
    local registered, registeredValue = Blueprints.Register(
        normalized.id,
        normalized
    )
    if registered ~= true then
        State.editorError = registeredValue
        return false, registeredValue
    end
    State.drafts[normalized.id] = registeredValue
    State.bases[normalized.id] = copy(registeredValue)
    State.blueprintID = normalized.id
    State.editorError = nil
    State.dirtyByID[normalized.id] = false
    touch()
    return true, registeredValue
end

function Model.ResetDraft()
    local id = tostring(State.blueprintID)
    local base = State.bases[id] or (Blueprints and Blueprints.Get(id))
    if not base then return false, "blueprint_not_found" end
    State.drafts[id] = copy(base)
    State.editorError = nil
    State.selectedActorID = nil
    State.selectedBeatIndex = 1
    State.pendingLiveActorID = nil
    State.animationTargets = {}
    State.actorBindings[id] = {}
    State.dirtyByID[id] = false
    touch()
    return true
end
end
do -- [folded from PNC_ChoreographyDebugModel_Drafts_Validation]
-- Schema and runtime validation projection for Puppet Opera drafts.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
local Blueprints = Internal.Blueprints
local currentDraft = Internal.currentDraft

function Model.GetValidation()
    local draft = currentDraft()
    if not draft or not Blueprints then return false, "blueprint_not_found" end
    local normalized, reason = Blueprints.Normalize(draft.id, draft)
    if not normalized then return false, reason end
    local runtimeOK, runtimeReason = Blueprints.ValidateRuntime(normalized)
    return true, runtimeOK and nil or runtimeReason, normalized
end
end
return Model
