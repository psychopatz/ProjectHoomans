require "PsychopatzCore/UI/PsychopatzUI"

PNC = PNC or {}
PNC.NPCMonitorSupport = PNC.NPCMonitorSupport or {}

local Support = PNC.NPCMonitorSupport

function Support.Tr(key, fallback)
    local value = getText and PNC.Translation.GetKey(key) or nil
    if not value or value == "" or value == key then return fallback end
    return value
end

function Support.NormalizePresenceState(item)
    local value = item and item.presenceState
    local runtime = item and item.runtime
    if value == nil or tostring(value) == "" then
        value = item and item.providerState
            or item and item.presenceMode
            or type(runtime) == "table" and runtime.presenceState
            or nil
    end
    value = string.lower(tostring(value or ""))
    if value == "live" or value == "materialized" or value == "physical" then
        return "live"
    end
    if value == "corpse" or item and item.alive == false then
        return "corpse"
    end
    -- A roster row without a state is an unloaded NPC, not a fourth user
    -- visible mode. Keep the monitor aligned with Core/map projection.
    return "abstract"
end

function Support.HasProblem(item)
    if not item then return false end
    if item.lastError then return true end
    local presenceState = Support.NormalizePresenceState(item)
    if presenceState == "live" then return item.bodyState ~= "bound" end
    if item.bodyState == "duplicate" or item.bodyState == "stale_cleaned" then return true end
    if item.lastCleanupState == "duplicate" or item.lastCleanupState == "stale_cleaned" then return true end
    return presenceState == "corpse"
        and item.corpseState ~= "inert_loaded"
        and item.corpseState ~= "unloaded"
end

function Support.MatchesFilter(item, filter)
    local presenceState = Support.NormalizePresenceState(item)
    if filter == "Live" then return presenceState == "live" end
    if filter == "Abstract" then return presenceState == "abstract" end
    if filter == "Corpse" then return presenceState == "corpse" end
    if filter == "Problems" then return Support.HasProblem(item) end
    return true
end

function Support.FindBody(item)
    local sync = PNC.ClientPresenceSync
    if not item or not sync then return nil end
    local body
    if item.bodyLease and sync.BodyByLease then
        body = sync.BodyByLease[tostring(item.id) .. ":" .. tostring(item.bodyLease)]
    end
    return body or (sync.BodyByID and sync.BodyByID[tostring(item.id)] or nil)
end

local okOutline, WorldOutline = pcall(require, "PsychopatzCore/Preview/PC_WorldOutline")
WorldOutline = okOutline and WorldOutline or (PsychopatzCore and PsychopatzCore.WorldOutline or nil)
local MONITOR_OUTLINE_COLOR = { r = 0.15, g = 0.85, b = 1.0, a = 1.0 }

function Support.SetOutlined(body, enabled)
    if not body then return end
    if WorldOutline and type(WorldOutline.Set) == "function" then
        if enabled == true then
            WorldOutline.Set("npc_monitor", 0, body, MONITOR_OUTLINE_COLOR, 70)
        else
            WorldOutline.Clear("npc_monitor", 0, body)
        end
        return
    end
    if body.setOutlineHighlightCol then
        pcall(body.setOutlineHighlightCol, body, 0, 0.15, 0.85, 1, 1)
    end
    if body.setOutlineHighlight then
        pcall(body.setOutlineHighlight, body, 0, enabled == true)
    end
end

function Support.PresenceColor(item)
    if Support.HasProblem(item) then return "danger" end
    local presenceState = Support.NormalizePresenceState(item)
    if presenceState == "live" then return "success" end
    if presenceState == "corpse" then return "warning" end
    return "accent"
end

function Support.IsRecording(item)
    return item and item.debugRecording == true or false
end

local function addDetail(list, label, value, tone)
    list:addItem(tostring(label), {
        label = tostring(label),
        value = tostring(value == nil and "-" or value),
        tone = tone,
    })
end

function Support.PopulateDetails(list, item, authorized, audit)
    list:clear()
    if not authorized then
        addDetail(list, "Status", Support.Tr("UI_PNC_MonitorUnauthorized", "Debug roster unavailable or not authorized."), "danger")
        return
    end
    if not item then
        addDetail(list, "Selection", Support.Tr("UI_PNC_MonitorSelectNPC", "Select an NPC to inspect its lifecycle."), "textMuted")
        return
    end

    audit = audit or {}
    local bite = item.bite or {}
    addDetail(list, "Name", item.name)
    addDetail(list, "UUID", item.id)
    addDetail(list, "Tactical class", item.tacticalClass)
    addDetail(list, "Presence", Support.NormalizePresenceState(item)
        .. " / " .. tostring(item.phase or "-"), Support.PresenceColor(item))
    addDetail(list, "Body", tostring(item.bodyState or "-") .. " / corpse " .. tostring(item.corpseState or "-"))
    if item.deathMarker == true then
        addDetail(list, "Metadata", "Lightweight death marker", "warning")
        addDetail(list, "Corpse token", item.corpseToken)
        addDetail(list, "Infected", item.infected == true and "Yes" or "No",
            item.infected == true and "danger" or "textMuted")
        addDetail(list, "Created world hour", item.createdWorldHour)
        addDetail(list, "Missing since", item.missingSinceAt)
        addDetail(list, "Reanimate at", item.reanimateAt)
    end
    addDetail(list, "Last cleanup", tostring(item.lastCleanupState or "-") .. " / " .. tostring(item.lastCleanupReason or "-"))
    addDetail(list, "Lease", item.bodyLease)
    addDetail(list, "Online / outfit", tostring(item.liveBodyOnlineID or "-") .. " / " .. tostring(item.liveBodyInstanceID or "-"))
    addDetail(list, "Position", string.format("%.2f, %.2f, %.0f", tonumber(item.x) or 0, tonumber(item.y) or 0, tonumber(item.z) or 0))
    addDetail(list, "AI", item.activeBehavior or item.activeJob or "Idle")
    addDetail(list, "Debug recording", Support.IsRecording(item) and "REC" or "Off",
        Support.IsRecording(item) and "danger" or "textMuted")
    addDetail(list, "Health", tostring(item.healthState or "-") .. "  " .. tostring(item.hpCurrent or 0) .. "/" .. tostring(item.hpMax or 0))
    addDetail(list, "Target", item.targetKind or "none")
    addDetail(list, "Combat block", item.combatBlockReason)
    addDetail(list, "Attack policy", tostring(item.attackType or "auto")
        .. " / zombies="
        .. tostring(not item.hostility
            or item.hostility.attackZombies ~= false))
    local equipment = item.equipment or {}
    addDetail(list, "Primary", equipment.primaryFullType or "-")
    addDetail(list, "Secondary", equipment.secondaryFullType or "-")
    addDetail(list, "Back", equipment.attached
        and equipment.attached.Back or "-")
    addDetail(list, "Body action", item.bodyActionState)
    addDetail(list, "Last transition", item.lastReason)
    addDetail(list, "Error", item.lastError, item.lastError and "danger" or nil)
    addDetail(list, "Bite", tostring(bite.phase or "-") .. " / " .. tostring(bite.actionState or "-"))
    addDetail(list, "Bite reason", bite.reason)
    addDetail(list, "Bite timing", tostring(bite.startedAt or "-") .. " / " .. tostring(bite.impactAt or "-") .. " / " .. tostring(bite.releaseAt or "-"))
    addDetail(list, "Last audit", "scanned " .. tostring(audit.scanned or 0)
        .. "  removed " .. tostring(audit.removed or 0)
        .. "  rebound " .. tostring(audit.rebound or 0)
        .. "  duplicates " .. tostring(audit.duplicates or 0))
end

return Support
