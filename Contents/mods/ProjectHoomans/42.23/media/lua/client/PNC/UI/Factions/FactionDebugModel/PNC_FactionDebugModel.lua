-- Ordered entry point for the faction debug presentation model.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.FactionDebugModel = PNC.FactionDebugModel or {}

local Model = PNC.FactionDebugModel
Model.Internal = Model.Internal or {}

require "PNC/UI/Mobile/PNC_MobileGroupDebugModel"
do -- [folded from PNC_FactionDebugModel_Shared]
-- Shared, engine-free presentation helpers for the faction debug model.

PNC = PNC or {}
PNC.FactionDebugModel = PNC.FactionDebugModel or {}

local Model = PNC.FactionDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal

function Model.ShortenID(value, maximum)
    value = tostring(value or "")
    maximum = math.max(12, tonumber(maximum) or 36)
    if #value <= maximum then return value end
    local side = math.floor((maximum - 3) / 2)
    return string.sub(value, 1, side) .. "..."
        .. string.sub(value, -side)
end

function Internal.Row(label, value, tone)
    return {
        label = tostring(label or ""),
        value = tostring(value == nil and "" or value),
        tone = tone or "text",
    }
end

local function _compareSort1(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

function Internal.EnabledKeys(values)
    local keys = {}
    for key, value in pairs(values or {}) do
        if value == true then
            keys[#keys + 1] = tostring(key)
        elseif type(value) == "string" then
            keys[#keys + 1] = tostring(key)
                .. "=" .. value
        end
    end
    PC_Util.sort(keys, _compareSort1)
    return #keys > 0 and table.concat(keys, ", ") or "(none)"
end

function Internal.BannerText(banner)
    if type(banner) ~= "table" then return "(generated on load)" end
    local layers = {}
    local index
    for index = 1, #(banner.layers or {}) do
        local layer = banner.layers[index]
        layers[#layers + 1] = tostring(layer.symbolID)
            .. "/" .. tostring(layer.colorID)
    end
    return tostring(banner.backgroundColorID or "unknown")
        .. " | " .. (
            #layers > 0 and table.concat(layers, " + ")
                or "(no layers)"
        )
end
end
do -- [folded from PNC_FactionDebugModel_Items]
-- List-item projections for factions, targets, and NPC records.

PNC = PNC or {}
PNC.FactionDebugModel = PNC.FactionDebugModel or {}

local Model = PNC.FactionDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal
require "PNC/UI/Mobile/PNC_MobileGroupDebugModel"

local MobileModel = PNC.MobileGroupDebugModel
function Model.BuildFactionItems(snapshot)
    local output = {}
    for _, faction in ipairs(
        snapshot and snapshot.factions or {}
    ) do
        local mobile = faction.mobile
        local detail = faction.archetypeLabel
            .. " / " .. faction.status
            .. (faction.ownerPlayerKey
                and " / player-owned" or "")
        if mobile and mobile.active == true then
            detail = detail .. " | " .. MobileModel.StateText(mobile)
        end
        output[#output + 1] = {
            id = faction.id,
            label = faction.name,
            detail = detail,
            faction = faction,
        }
    end
    return output
end

function Model.BuildTargetFactionItems(snapshot)
    local output = Model.BuildFactionItems(snapshot)
    local provisional = snapshot
        and snapshot.currentPlayerDiplomacyFaction or nil
    if provisional then
        output[#output + 1] = {
            id = provisional.id,
            label = provisional.name,
            detail = "Player diplomacy identity / provisional",
            faction = provisional,
        }
    end
    return output
end

function Model.BuildNPCItems(snapshot)
    local output = {}
    for _, npc in ipairs(snapshot and snapshot.roster or {}) do
        local affiliation = npc.affiliation or {}
        output[#output + 1] = {
            id = npc.id,
            label = npc.name,
            detail = affiliation.factionID
                or "unaffiliated",
            npc = npc,
        }
    end
    return output
end
end
require "PNC/UI/Factions/FactionDebugModel/PNC_FactionDebugModel_Mobile"
do -- [folded from PNC_FactionDebugModel_SnapshotRows]
-- Snapshot row composition and compatibility API.

PNC = PNC or {}
PNC.FactionDebugModel = PNC.FactionDebugModel or {}

local Model = PNC.FactionDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal

require "PNC/UI/Factions/FactionDebugModel/PNC_FactionDebugModel_SnapshotFactionRows"
require "PNC/UI/Factions/FactionDebugModel/PNC_FactionDebugModel_SnapshotDiplomacyRows"
require "PNC/UI/Factions/FactionDebugModel/PNC_FactionDebugModel_SnapshotDiagnosticsRows"

function Model.BuildRows(snapshot, authorized, reason)
    if authorized ~= true then
        return {
            Internal.Row("Access", "Admin/debug mode required", "danger"),
        }
    end
    if not snapshot then
        return {
            Internal.Row("Status", reason or "Select a faction",
                reason and "warning" or "textMuted"),
        }
    end
    local rows = {}
    Internal.AppendSnapshotFactionRows(rows, snapshot)
    Internal.AppendSnapshotDiplomacyRows(rows, snapshot)
    Internal.AppendSnapshotDiagnosticsRows(rows, snapshot)
    return rows
end
end
do -- [folded from PNC_FactionDebugModel_Dashboard]
-- Compact, engine-free dashboard projection used by the overlay.

PNC = PNC or {}
PNC.FactionDebugModel = PNC.FactionDebugModel or {}

local Model = PNC.FactionDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal

local function selectedNPC(snapshot)
    local selectedID = snapshot and snapshot.selectedNPCID
    if not selectedID then return nil end
    for _, npc in ipairs(snapshot.roster or {}) do
        if npc.id == selectedID then return npc end
    end
    return nil
end

local function relationDashboard(relation)
    local value = relation or {}
    return {
        exists = relation ~= nil,
        state = tostring(value.state or "unknown"),
        previousState = tostring(value.previousState or "unknown"),
        standing = tonumber(value.standing) or 0,
        trust = tonumber(value.trust) or 0,
        fear = tonumber(value.fear) or 0,
        grievance = tonumber(value.grievance) or 0,
        atWar = value.atWar == true,
        allied = value.allied == true,
        truceUntil = tonumber(value.truceUntil) or 0,
        revision = tonumber(value.revision) or 0,
        incidents = value.incidents or {},
    }
end

-- Compact, read-only presentation state used by the graphical inspector and
-- overlay. It intentionally contains no engine objects and never changes the
-- server snapshot.
function Model.BuildDashboard(snapshot, authorized, reason)
    if authorized ~= true then
        return {
            authorized = false,
            status = tostring(reason or "not_authorized"),
        }
    end
    if not snapshot then
        return {
            authorized = true,
            status = tostring(reason or "waiting_for_snapshot"),
        }
    end
    local source = snapshot.selectedFaction
    local target = snapshot.selectedTargetFaction
    local npc = selectedNPC(snapshot)
    local intent = snapshot.intentPreview or {}
    local trace = snapshot.intentTrace or {}
    local telemetry = snapshot.telemetry or {}
    local validation = snapshot.validationResult
    local scenario = snapshot.scenarioResult
    return {
        authorized = true,
        status = source and "ready" or "select_faction",
        generatedAt = tonumber(snapshot.generatedAt) or 0,
        registryRevision =
            tonumber(snapshot.registryRevision) or 0,
        source = source and {
            id = source.id,
            name = source.name,
            archetypeID = source.archetypeID,
            archetypeLabel = source.archetypeLabel,
            status = source.status,
            revision = tonumber(source.revision) or 0,
            memberCount = tonumber(source.memberCount) or 0,
            playerMemberCount =
                tonumber(source.playerMemberCount) or 0,
            communityCount =
                tonumber(source.communityCount) or 0,
            communityNames = source.communityNames or {},
            communityPopulation =
                tonumber(source.communityPopulation) or 0,
            communitySupplies =
                source.communitySupplies or {},
            mobile = source.mobile,
        } or nil,
        target = target and {
            id = target.id,
            name = target.name,
            archetypeID = target.archetypeID,
            archetypeLabel = target.archetypeLabel,
            status = target.status,
            revision = tonumber(target.revision) or 0,
        } or nil,
        forward = relationDashboard(snapshot.relationForward),
        reverse = relationDashboard(snapshot.relationReverse),
        intent = {
            value = tostring(intent.intent or "none"),
            reason = tostring(intent.reason or "no_target"),
            attackAllowed = intent.attackAllowed == true,
            pursueAllowed = intent.pursueAllowed == true,
            commandable = intent.commandable == true,
            rule = tostring(trace.selectedRule or "none"),
            fallback = trace.fallback == nil
                and "none" or tostring(trace.fallback),
        },
        npc = npc and {
            id = npc.id,
            name = npc.name,
            factionID = npc.factionID
                or npc.affiliation
                    and npc.affiliation.factionID or nil,
            tacticalClass = npc.tacticalClass,
            colonyOwned = npc.colonyOwned == true
                or npc.identity and npc.identity.colonyOwned == true,
            recruited = npc.recruited == true
                or npc.identity and npc.identity.recruited == true,
            identity = npc.identity,
            identityVerification = npc.identityVerification,
            recordRevision =
                tonumber(npc.recordRevision) or 0,
            presenceRevision =
                tonumber(npc.presenceRevision) or 0,
            affiliation = npc.affiliation or {},
        } or nil,
        activeEpisodeCount =
            #(snapshot.activeAggregationEpisodes or {}),
        activeEpisode =
            (snapshot.activeAggregationEpisodes or {})[1],
        reconciliationJobCount =
            #(snapshot.reconciliationJobs or {}),
        reconciliationJob =
            (snapshot.reconciliationJobs or {})[1],
        telemetry = {
            enabled = telemetry.enabled == true,
            count = tonumber(telemetry.count) or 0,
            maximum = tonumber(telemetry.maximum) or 0,
            entries = telemetry.entries or {},
        },
        validation = validation and {
            ok = validation.ok == true,
            checks = tonumber(validation.checks) or 0,
            errorCount = #(validation.errors or {}),
            warningCount = #(validation.warnings or {}),
        } or nil,
        scenario = scenario and {
            name = scenario.name,
            state = scenario.finalDiplomaticState,
        } or nil,
        action = snapshot.actionResult,
    }
end
end
do -- [folded from PNC_FactionDebugModel_ViewRows]
-- GUI view dispatcher for the faction debug inspector.

PNC = PNC or {}
PNC.FactionDebugModel = PNC.FactionDebugModel or {}

local Model = PNC.FactionDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal

require "PNC/UI/Factions/FactionDebugModel/PNC_FactionDebugModel_OverviewRows"
require "PNC/UI/Factions/FactionDebugModel/PNC_FactionDebugModel_DiplomacyRows"
require "PNC/UI/Factions/FactionDebugModel/PNC_FactionDebugModel_MembersRows"
require "PNC/UI/Factions/FactionDebugModel/PNC_FactionDebugModel_DiagnosticsRows"

Model.Views = {
    overview = true,
    diplomacy = true,
    members = true,
    diagnostics = true,
    mobile = true,
}

function Model.BuildGUIRows(
    snapshot,
    authorized,
    reason,
    requestedView
)
    local dashboard =
        Model.BuildDashboard(snapshot, authorized, reason)
    local view = Model.Views[requestedView]
        and requestedView or "overview"
    local rows = {}
    if dashboard.authorized ~= true then
        return {
            Internal.Row("Access", "Admin/debug mode required", "danger"),
        }
    end
    if view == "mobile" then
        return Model.BuildMobileRows(snapshot, authorized, reason)
    end
    if dashboard.status ~= "ready" then
        local population = snapshot and snapshot.populationDirector or {}
        local starter = population.starter or {}
        return {
            Internal.Row("Status", dashboard.status, "warning"),
            Internal.Row("Population starter", starter.completed and "READY" or "PENDING",
                starter.completed and "success" or "warning"),
            Internal.Row("Generated population", string.format(
                "settlements=%d groups=%d pending=%d/%d",
                population.currentSettlements or 0,
                population.currentGroups or 0,
                population.pendingSettlements or 0,
                population.pendingGroups or 0)),
            Internal.Row("Bootstrap phase", tostring(
                population.bootstrapPhase or "initializing")),
        }
    end
    if view == "overview" then
        Internal.AppendOverviewRows(rows, snapshot, dashboard)
    elseif view == "diplomacy" then
        Internal.AppendDiplomacyRows(rows, snapshot, dashboard)
    elseif view == "members" then
        Internal.AppendMembersRows(rows, snapshot, dashboard)
    else
        Internal.AppendDiagnosticsRows(rows, snapshot, dashboard)
    end
    return rows
end
end
return Model

