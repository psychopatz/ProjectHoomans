-- Compatibility and load-order hub for animation catalog access.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
Model.Internal = Model.Internal or {}
do -- [folded from PNC_ChoreographyDebugModel_Catalogs_Contracts]
-- Shared catalog identity, search, and route contracts.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}

local function lower(value)
    return string.lower(tostring(value or ""))
end

local function trimXML(value)
    return string.gsub(tostring(value or ""), "%.xml$", "")
end

local function entryID(catalogName, entry)
    if not entry then return nil end
    local source = entry.source or entry.folder or "entry"
    local file = trimXML(entry.file or "entry")
    local node = entry.node or entry.state or "node"
    local value = tostring(catalogName or "catalog") .. "."
        .. tostring(source) .. "." .. tostring(file) .. "."
        .. tostring(node)
    return string.gsub(value, "[^%w%._%-]", "_")
end

local function searchText(entry)
    local values = {
        tostring(entry.state or ""),
        tostring(entry.source or ""),
        tostring(entry.sourceState or ""),
        tostring(entry.mode or ""),
        tostring(entry.route or ""),
        tostring(entry.folder or ""),
        tostring(entry.file or ""),
        tostring(entry.path or ""),
        tostring(entry.node or ""),
        tostring(entry.anim or ""),
        tostring(entry.action or ""),
        tostring(entry.emote or ""),
    }
    for _, condition in ipairs(entry.conditions or {}) do
        values[#values + 1] = tostring(condition.name or "")
        values[#values + 1] = tostring(condition.kind or "")
        values[#values + 1] = tostring(condition.value or "")
    end
    for _, event in ipairs(entry.events or {}) do
        values[#values + 1] = tostring(event.name or "")
        values[#values + 1] = tostring(event.parameter or "")
    end
    return lower(table.concat(values, " "))
end

local function bumpType(entry)
    for _, condition in ipairs(entry and entry.conditions or {}) do
        if condition.name == "BumpType"
            and condition.kind == "STRING"
            and condition.value
            and condition.value ~= ""
        then
            return tostring(condition.value)
        end
    end
    return nil
end

local function directNPCEntry(entry)
    local count = 0
    for _, condition in ipairs(entry and entry.conditions or {}) do
        if condition.name ~= "PNCActor" and condition.name ~= "BumpType" then
            count = count + 1
        end
    end
    return count == 0
end

Internal.lower = lower
Internal.entryID = entryID
Internal.searchText = searchText
Internal.bumpType = bumpType
Internal.directNPCEntry = directNPCEntry
end
do -- [folded from PNC_ChoreographyDebugModel_Catalogs_State]
-- Catalog filter state for the Puppet Opera model.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
local State = Internal.State or Model.State
local touch = Internal.touch

function Model.GetPlayerSource()
    return State.playerSource
end

function Model.SetPlayerSource(source)
    if source == "zombie" then source = "bridge" end
    if source ~= "player" and source ~= "bridge" then return false end
    State.playerSource = source
    touch()
    return true
end

function Model.GetPlayerQuery()
    return State.playerQuery
end

function Model.SetPlayerQuery(query)
    State.playerQuery = tostring(query or "")
end

function Model.GetNPCQuery()
    return State.npcQuery
end

function Model.SetNPCQuery(query)
    State.npcQuery = tostring(query or "")
end

function Model.GetNPCState()
    return State.npcState
end

function Model.SetNPCState(state)
    State.npcState = state and tostring(state) or nil
    touch()
end
end
do -- [folded from PNC_ChoreographyDebugModel_Catalogs_Entries]
-- Catalog filtering, capability metadata, and approval projections.

PNC = PNC or {}
PNC.ChoreographyDebugModel = PNC.ChoreographyDebugModel or {}

local Model = PNC.ChoreographyDebugModel
local Internal = Model.Internal or {}
local Capabilities = Internal.Capabilities
local PlayerCatalog = Internal.PlayerCatalog or {}
local NPCCatalog = Internal.NPCCatalog or {}
local lower = Internal.lower
local entryID = Internal.entryID
local searchText = Internal.searchText
local bumpType = Internal.bumpType
local directNPCEntry = Internal.directNPCEntry
local State = Internal.State or Model.State

function Model.GetPlayerCatalogEntries()
    local query = lower(State.playerQuery)
    local source = State.playerSource
    local result = {}
    for _, entry in ipairs(PlayerCatalog.entries or {}) do
        local inSource = source == "bridge"
            and entry.source == "zombie"
            and (entry.route == "player_bridge"
                or entry.route == "player_emote_bridge")
            or source == "player" and entry.source ~= "zombie"
        if inSource
            and entry.playable == true
            and (entry.mode == "action" or entry.mode == "emote")
            and (
                (entry.mode == "action" and entry.action
                    and entry.action ~= "")
                or (entry.mode == "emote" and entry.emote
                    and entry.emote ~= "")
            )
            and (query == "" or string.find(searchText(entry), query, 1, true))
        then
            entry.choreographyCapability = Capabilities.DescribeEntry(
                "player",
                entry
            )
            result[#result + 1] = entry
        end
    end
    return result
end

local function _compareSort1(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

function Model.GetNPCStates()
    local result = {}
    local seen = {}
    for state in pairs(NPCCatalog.stateCounts or {}) do
        result[#result + 1] = state
        seen[state] = true
    end
    PC_Util.sort(result, _compareSort1)
    if not seen.bumped then table.insert(result, 1, "bumped") end
    return result
end

function Model.GetNPCCatalogEntries()
    local query = lower(State.npcQuery)
    local state = State.npcState
    local result = {}
    for _, entry in ipairs(NPCCatalog.entries or {}) do
        local bump = bumpType(entry)
        if entry.playable == true
            and (not state or state == "all" or entry.state == state)
            and (query == "" or string.find(searchText(entry), query, 1, true))
        then
            entry.choreographyBump = bump
            entry.choreographyDirect = directNPCEntry(entry)
            entry.choreographyCapability = Capabilities.DescribeEntry(
                "npc",
                entry,
                bump
            )
            result[#result + 1] = entry
        end
    end
    return result
end

function Model.PlayerEntryID(entry)
    return entryID("player", entry)
end

function Model.NPCEntryID(entry)
    return entryID("npc", entry)
end

function Model.EntryBumpType(entry)
    return bumpType(entry)
end

function Model.IsPlayerEntryServerApproved(entry)
    if not entry then return false end
    local approved = Capabilities.IsSceneApproved("local_player", {
        mode = entry.mode,
        action = entry.action,
        emote = entry.emote,
    })
    return approved == true
end

function Model.IsNPCEntryServerApproved(entry)
    local bump = bumpType(entry)
    if not entry or not bump or not directNPCEntry(entry) then return false end
    local approved = Capabilities.IsSceneApproved("nearby_live_npc", {
        bump = bump,
        nonCombat = true,
    })
    return approved == true
end
end
return Model
