-- Compatibility and load-order hub for Puppet Opera beat editing.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
Model.Internal = Model.Internal or {}

-- Helpers load first because Layout and Animation consume their contracts.
do -- [folded from PNC_ChoreographyDebugModel_Beats_Contracts]
-- Shared beat and track contracts consumed by model editing spokes.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
local State = Internal.State or Model.State
local currentDraft = Internal.currentDraft
local actorLabel = Internal.actorLabel
local actorDefinition = Internal.actorDefinition
local actorBinding = Internal.actorBinding
local findLiveActorRow = Internal.findLiveActorRow
local liveActorName = Internal.liveActorName
local actorDiscoveryRadius = Internal.actorDiscoveryRadius

local function trackForBeat(beat, actorID, actorKind)
    if not beat then return nil end
    actorID = tostring(actorID or "")
    local track
    if type(beat.tracks) == "table" and beat.tracks[actorID] then
        track = beat.tracks[actorID]
    else
        track = beat[actorID]
    end
    if type(track) == "table" and type(track.byKind) == "table" then
        return actorKind and track.byKind[tostring(actorKind)] or track
    end
    return track
end

local function _compareSort1(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

local function beatTrackSummary(beat)
    local ids = {}
    local tracks = beat and beat.tracks or nil
    if type(tracks) == "table" then
        for actorID in pairs(tracks) do ids[#ids + 1] = tostring(actorID) end
    else
        if beat and beat.player then ids[#ids + 1] = "player" end
        if beat and beat.npc then ids[#ids + 1] = "npc" end
    end
    PC_Util.sort(ids, _compareSort1)
    local parts = {}
    for _, actorID in ipairs(ids) do
        local definition = actorDefinition(actorID)
        local track = trackForBeat(
            beat,
            actorID,
            definition and definition.kind or nil
        )
        local identity = actorID
        if definition then
            identity = actorLabel(definition, actorID)
                .. " [slot=" .. tostring(actorID) .. "]"
            local binding = actorBinding(actorID, definition)
            if binding then
                local live = findLiveActorRow(
                    binding,
                    Model.GetLiveActorRows(actorDiscoveryRadius())
                )
                identity = identity .. " -> "
                    .. liveActorName(live, binding)
                    .. " [" .. tostring(binding) .. "]"
            end
        end
        local value
        if track and track.mode == "emote" then
            value = track.emote
        elseif track and track.action then
            value = track.action .. "/" .. tostring(track.anim or "-")
        else
            value = track and (track.bump or track.anim) or "-"
        end
        parts[#parts + 1] = identity .. "=" .. tostring(value or "-")
    end
    return table.concat(parts, " | ")
end

local function ensureTracks(beat)
    if not beat then return nil end
    beat.tracks = beat.tracks or {}
    if beat.tracks.player == nil and beat.player ~= nil then
        beat.tracks.player = beat.player
    end
    if beat.tracks.npc == nil and beat.npc ~= nil then
        beat.tracks.npc = beat.npc
    end
    return beat.tracks
end

local function uniqueID(prefix, values)
    local base = tostring(prefix or "actor")
    local candidate = base
    local serial = 2
    while values[candidate] do
        candidate = base .. "_" .. tostring(serial)
        serial = serial + 1
    end
    return candidate
end

local function beatAt(index)
    local draft = currentDraft()
    return draft and draft.beats and draft.beats[tonumber(index) or 1] or nil
end

Internal.trackForBeat = trackForBeat
Internal.beatTrackSummary = beatTrackSummary
Internal.ensureTracks = ensureTracks
Internal.uniqueID = uniqueID
Internal.beatAt = beatAt
end
do -- [folded from PNC_ChoreographyDebugModel_Beats_Catalog]
-- Beat selection and row projections for the Puppet Opera model.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
local State = Internal.State or Model.State
local currentDraft = Internal.currentDraft
local beatAt = Internal.beatAt
local beatTrackSummary = Internal.beatTrackSummary

function Model.SelectBeat(index)
    local value = tonumber(index) or 1
    local draft = currentDraft()
    if not draft or not draft.beats or not draft.beats[value] then
        return false, "beat_not_found"
    end
    State.selectedBeatIndex = value
    Internal.touch()
    return true
end

function Model.GetSelectedBeatIndex()
    return State.selectedBeatIndex
end

function Model.GetSelectedBeat()
    return beatAt(State.selectedBeatIndex)
end

function Model.GetBeatRows()
    local draft = currentDraft()
    local rows = {}
    for index, beat in ipairs(draft and draft.beats or {}) do
        rows[#rows + 1] = {
            index = index,
            id = beat.id or ("beat_" .. tostring(index)),
            durationMs = beat.durationMs,
            player = beat.player,
            npc = beat.npc,
            tracks = beat.tracks,
            summary = beatTrackSummary(beat),
            selected = index == State.selectedBeatIndex,
        }
    end
    return rows
end
end
do -- [folded from PNC_ChoreographyDebugModel_Beats_Mutations]
-- Beat duration and list mutations for the Puppet Opera model.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
local State = Internal.State or Model.State
local currentDraft = Internal.currentDraft
local copy = Internal.copy
local markChanged = Internal.markChanged
local beatAt = Internal.beatAt

function Model.SetBeatDuration(duration)
    local beat = Model.GetSelectedBeat()
    duration = tonumber(duration)
    if not beat then return false, "beat_not_found" end
    if not duration or duration ~= math.floor(duration)
        or duration < 100 or duration > 10000
    then
        return false, "duration_must_be_100_to_10000_ms"
    end
    beat.durationMs = duration
    markChanged()
    return true
end

function Model.AddBeat()
    local draft = currentDraft()
    if not draft then return false, "blueprint_not_found" end
    local source = beatAt(State.selectedBeatIndex) or draft.beats[1]
    if not source then return false, "beat_missing" end
    local beat = copy(source)
    local index = #draft.beats + 1
    beat.id = "beat_" .. tostring(index)
    draft.beats[index] = beat
    State.selectedBeatIndex = index
    markChanged()
    return true
end

function Model.DuplicateBeat()
    return Model.AddBeat()
end

function Model.RemoveBeat()
    local draft = currentDraft()
    if not draft or not draft.beats or #draft.beats <= 1 then
        return false, "at_least_one_beat_required"
    end
    table.remove(draft.beats, State.selectedBeatIndex)
    State.selectedBeatIndex = math.min(
        State.selectedBeatIndex,
        #draft.beats
    )
    markChanged()
    return true
end

function Model.MoveBeat(delta)
    local draft = currentDraft()
    local index = tonumber(State.selectedBeatIndex) or 1
    local nextIndex = index + (tonumber(delta) or 0)
    if not draft or not draft.beats or not draft.beats[nextIndex] then
        return false, "beat_move_out_of_range"
    end
    draft.beats[index], draft.beats[nextIndex] = draft.beats[nextIndex],
        draft.beats[index]
    State.selectedBeatIndex = nextIndex
    markChanged()
    return true
end
end
return Model
