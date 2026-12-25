-- Ordered mobile presentation modules.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.FactionDebugModel = PNC.FactionDebugModel or {}

local Model = PNC.FactionDebugModel
Model.Internal = Model.Internal or {}
do -- [folded from PNC_FactionDebugModel_MobileCatalog]
-- Mobile-group classification, filtering, and list projections.

PNC = PNC or {}
PNC.FactionDebugModel = PNC.FactionDebugModel or {}

local Model = PNC.FactionDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal
require "PNC/UI/Mobile/PNC_MobileGroupDebugModel"

local MobileModel = PNC.MobileGroupDebugModel
local MOBILE_POOL_ORDER = {
    staging = 1,
    en_route = 2,
    player_colony = 3,
    street_roaming = 4,
}

local MOBILE_POOL_MEANINGS = {
    staging = "Road-visible groups waiting for the daily departure roll.",
    en_route = "Abstract traversal toward an AI-owned settlement.",
    player_colony = "Abstract traversal toward a colony owned by your faction.",
    street_roaming = "Ambient street behavior; may shelter at night.",
}
Internal.MobilePoolMeanings = MOBILE_POOL_MEANINGS

local MOBILE_CATEGORY_ORDER = {
    staging = 1,
    ai_settlement = 2,
    player_colony = 3,
    street_roaming = 4,
}

local MOBILE_CATEGORY_LABELS = {
    staging = "WAITING ON ROAD",
    player_colony = "TRAVELING TO PLAYER COLONY",
    ai_settlement = "TRAVELING TO AI SETTLEMENT",
    street_roaming = "STREET ROAMING",
}

local MOBILE_CATEGORY_TONES = {
    staging = "success",
    player_colony = "danger",
    ai_settlement = "warning",
    street_roaming = "accent",
}

local MOBILE_FILTER_LABELS = {
    all = "ALL MOBILE GROUPS",
    staging = "WAITING ON ROAD",
    player_colony = "TO PLAYER COLONY",
    ai_settlement = "TO AI SETTLEMENT",
    street_roaming = "STREET ROAMING",
}

local MOBILE_FILTERS = {
    all = true,
    staging = true,
    player_colony = true,
    ai_settlement = true,
    street_roaming = true,
}

local function mobileFactionList(snapshot)
    if snapshot and snapshot.mobileGroups then
        return snapshot.mobileGroups
    end
    return snapshot and snapshot.factions or {}
end

local function mobileTargetsPlayerColony(mobile, playerFactionID)
    local target = MobileModel.Target(mobile)
    if not target then return false end
    if target.kind == "player_colony"
        or target.kind == "player_base"
    then
        return true
    end
    return playerFactionID ~= nil
        and target.factionID == playerFactionID
end

function Model.MobileCategory(mobile, playerFactionID)
    local pool = Model.MobilePool(mobile, playerFactionID)
    if pool == "staging" then return "staging" end
    if pool == "player_colony" then return "player_colony" end
    if pool == "en_route" then return "ai_settlement" end
    return "street_roaming"
end

function Model.MobileCategoryLabel(category)
    return MOBILE_CATEGORY_LABELS[category]
        or tostring(category or "UNKNOWN MOBILE STATE")
end

function Model.MobileCategoryTone(category)
    return MOBILE_CATEGORY_TONES[category] or "accent"
end

function Model.MobileFilterLabel(filter)
    return MOBILE_FILTER_LABELS[filter] or MOBILE_FILTER_LABELS.all
end

function Model.NormalizeMobileFilter(filter)
    filter = tostring(filter or "all")
    return MOBILE_FILTERS[filter] and filter or "all"
end

function Model.MobileFilterCount(counts, filter)
    counts = counts or {}
    filter = Model.NormalizeMobileFilter(filter)
    return tonumber(filter == "all" and counts.all
        or counts[filter]) or 0
end

function Model.MobilePool(mobile, playerFactionID)
    local state = MobileModel.State(mobile)
    if state == "road_roaming" then return "staging" end
    if state == "en_route" or state == "arrival_pending" then
        if mobileTargetsPlayerColony(mobile, playerFactionID) then
            return "player_colony"
        end
        return "en_route"
    end
    return "street_roaming"
end

function Model.BuildMobilePoolCounts(snapshot)
    local counts = {
        all = 0,
        staging = 0,
        en_route = 0,
        player_colony = 0,
        ai_settlement = 0,
        street_roaming = 0,
    }
    local playerFactionID = snapshot
        and snapshot.currentPlayerFactionID or nil
    for _, faction in ipairs(mobileFactionList(snapshot)) do
        if faction.mobile and faction.mobile.active == true then
            counts.all = counts.all + 1
            local pool = Model.MobilePool(
                faction.mobile, playerFactionID)
            local category = Model.MobileCategory(
                faction.mobile, playerFactionID)
            if pool == "staging" then
                counts.staging = counts.staging + 1
            elseif pool == "player_colony" then
                counts.player_colony = counts.player_colony + 1
                counts.en_route = counts.en_route + 1
            elseif pool == "en_route" then
                counts.en_route = counts.en_route + 1
            else
                counts.street_roaming = counts.street_roaming + 1
            end
            if category == "ai_settlement" then
                counts.ai_settlement = counts.ai_settlement + 1
            end
        end
    end
    return counts
end

local function _compareSort1(left, right)
    local leftOrder = MOBILE_CATEGORY_ORDER[left.category]
        or MOBILE_POOL_ORDER[left.pool] or 99
    local rightOrder = MOBILE_CATEGORY_ORDER[right.category]
        or MOBILE_POOL_ORDER[right.pool] or 99
    if leftOrder ~= rightOrder then
        return leftOrder < rightOrder
    end
    if left.label ~= right.label then
        return left.label < right.label
    end
    return tostring(left.id) < tostring(right.id)
end

function Model.BuildMobileItems(snapshot, requestedFilter)
    local output = {}
    local filter = Model.NormalizeMobileFilter(requestedFilter)
    local playerFactionID = snapshot
        and snapshot.currentPlayerFactionID or nil
    for _, faction in ipairs(mobileFactionList(snapshot)) do
        if faction.mobile and faction.mobile.active == true then
            local pool = Model.MobilePool(
                faction.mobile, playerFactionID)
            local category = Model.MobileCategory(
                faction.mobile, playerFactionID)
            if filter == "all" or filter == category then
                local destination = MobileModel.TargetText(
                    faction.mobile)
                output[#output + 1] = {
                    id = faction.id,
                    name = faction.name,
                    label = Model.MobileCategoryLabel(category)
                        .. " / " .. tostring(faction.name),
                    detail = MobileModel.StateText(faction.mobile)
                        .. " / " .. tostring(faction.archetypeID)
                        .. " / " .. tostring(faction.mobile.presence
                            or "unknown")
                        .. " / " .. destination,
                    listDetail = MobileModel.StateText(faction.mobile)
                        .. "  /  " .. tostring(faction.mobile.presence
                            or "unknown")
                        .. "  /  " .. destination,
                    faction = faction,
                    pool = pool,
                    category = category,
                    categoryLabel = Model.MobileCategoryLabel(category),
                    categoryTone = Model.MobileCategoryTone(category),
                }
            end
        end
    end
    PC_Util.sort(output, _compareSort1)
    return output
end
end
do -- [folded from PNC_FactionDebugModel_MobileRows]
-- Mobile-group tab row projection.

PNC = PNC or {}
PNC.FactionDebugModel = PNC.FactionDebugModel or {}

local Model = PNC.FactionDebugModel
local Internal = Model.Internal or {}
Model.Internal = Internal
require "PNC/UI/Mobile/PNC_MobileGroupDebugModel"

local MobileModel = PNC.MobileGroupDebugModel
local MOBILE_POOL_MEANINGS = Internal.MobilePoolMeanings

local function appendMobileSummaryRows(rows, snapshot, counts, departure)
    local playerBaseCount = math.max(
        0, math.floor(tonumber(departure.playerBaseCount) or 0)
    )
    local summaryRows = {
        Internal.Row("How to read this tab",
            "Choose a filter above. Every group belongs to one visible pool.",
            "success"),
        Internal.Row("Your current colony",
            snapshot.currentPlayerFactionID or "not detected",
            snapshot.currentPlayerFactionID and "success" or "warning"),
        Internal.Row("Player-colony gate",
            playerBaseCount > 0
                and ("OPEN / " .. tostring(playerBaseCount)
                    .. " registered player base(s)")
                or "LOCKED / no registered player base exists",
            playerBaseCount > 0 and "success" or "danger"),
        Internal.Row("ALL MOBILE GROUPS",
            tostring(counts.all)
                .. " group(s) / all active mobile factions",
            counts.all > 0 and "success" or "textMuted"),
        Internal.Row("WAITING ON ROAD",
            tostring(counts.staging)
                .. " group(s) / visible road lobby; not traveling yet",
            counts.staging > 0 and "success" or "textMuted"),
        Internal.Row("TRAVELING TO PLAYER COLONY",
            tostring(counts.player_colony)
                .. " group(s) / abstract traversal toward your colony",
            counts.player_colony > 0 and "danger" or "textMuted"),
        Internal.Row("TRAVELING TO AI SETTLEMENT",
            tostring(counts.ai_settlement)
                .. " group(s) / abstract traversal toward an AI settlement",
            counts.ai_settlement > 0 and "warning" or "textMuted"),
        Internal.Row("STREET ROAMING",
            tostring(counts.street_roaming)
                .. " group(s) / ambient behavior or shelter",
            counts.street_roaming > 0 and "warning" or "textMuted"),
        Internal.Row("Settlement travel total",
            tostring(counts.en_route)
                .. " group(s) / player + AI settlement destinations"),
        Internal.Row("Waiting on road means", MOBILE_POOL_MEANINGS.staging),
        Internal.Row("Player travel means", MOBILE_POOL_MEANINGS.player_colony),
        Internal.Row("AI travel means", MOBILE_POOL_MEANINGS.en_route),
        Internal.Row("Street roaming means", MOBILE_POOL_MEANINGS.street_roaming),
        Internal.Row("Quick test",
            "Select a road group, then use Force Settlement Departure."
                .. " It should move into a travel pool."),
        Internal.Row("Why groups may still be waiting",
            playerBaseCount > 0
                and "The daily roll is chance-based; force a departure to test immediately."
                or "Player-colony travel is disabled until the player creates a base; AI travel still needs an AI settlement."),
        Internal.Row("Daily departure rule",
            string.format(
                "daytime / every %.0f h / base %.0f%% / sandbox x%.2f / budget %d",
                tonumber(departure.intervalHours) or 24,
                (tonumber(departure.baseChance) or 0.10) * 100,
                tonumber(departure.sandboxMultiplier) or 1,
                tonumber(departure.budget) or 12
            )),
    }
    for _, row in ipairs(summaryRows) do
        rows[#rows + 1] = row
    end
end

local function appendSelectedMobileRows(rows, snapshot, reason)
    local selected = snapshot.selectedFaction
    local mobile = selected and selected.mobile or nil
    if mobile and mobile.active == true then
        local pool = Model.MobilePool(
            mobile, snapshot.currentPlayerFactionID)
        local site = mobile.site or {}
        local home = site.home or {}
        rows[#rows + 1] = Internal.Row(
            "Selected mobile group",
            tostring(selected.name) .. " / " .. tostring(selected.id),
            "success"
        )
        rows[#rows + 1] = Internal.Row(
            "Selected pool",
            Model.MobileCategoryLabel(Model.MobileCategory(
                mobile, snapshot.currentPlayerFactionID)),
            Model.MobileCategoryTone(Model.MobileCategory(
                mobile, snapshot.currentPlayerFactionID))
        )
        rows[#rows + 1] = Internal.Row(
            "Lifecycle / presence",
            MobileModel.StateText(mobile)
                .. " / " .. tostring(mobile.presence or "unknown")
        )
        rows[#rows + 1] = Internal.Row(
            "Activity",
            tostring(mobile.activity or "street_roaming")
        )
        rows[#rows + 1] = Internal.Row(
            "Destination",
            MobileModel.TargetText(mobile),
            pool == "player_colony" and "danger" or "text"
        )
        if mobile.travel then
            rows[#rows + 1] = Internal.Row(
                "Travel started",
                tostring(mobile.travel.startedAt or 0)
                    .. " h / departure day "
                    .. tostring(mobile.travel.departureDay or 0),
                "danger"
            )
        end
        rows[#rows + 1] = Internal.Row(
            "Staging site",
            tostring(site.id or "unknown") .. " @ "
                .. string.format(
                    "%.0f, %.0f, %.0f",
                    tonumber(home.x) or 0,
                    tonumber(home.y) or 0,
                    tonumber(home.z) or 0
                )
        )
    else
        rows[#rows + 1] = Internal.Row(
            "Selection",
            reason or "Select a mobile group from the list.",
            "textMuted"
        )
    end
end

function Model.BuildMobileRows(snapshot, authorized, reason)
    if authorized ~= true then
        return {
            Internal.Row("Access", "Admin/debug mode required", "danger"),
        }
    end
    snapshot = snapshot or {}
    local counts = Model.BuildMobilePoolCounts(snapshot)
    local departure = snapshot.mobileDeparture or {}
    local rows = {}
    appendMobileSummaryRows(rows, snapshot, counts, departure)
    appendSelectedMobileRows(rows, snapshot, reason)
    return rows
end
end
return Model
