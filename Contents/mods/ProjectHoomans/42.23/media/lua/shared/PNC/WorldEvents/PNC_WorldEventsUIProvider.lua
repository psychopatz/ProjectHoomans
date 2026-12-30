-- Project Hoomans UI Detail Provider for PsychopatzCore Unified World Events Window.
-- Contributes NPC demeanor shifts, raid threat delta, scavenge focus, and physical
-- spatial scene hint without coupling Core to Project Hoomans. Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Sync = require "PsychopatzCore/WorldEvents/PsychopatzWorldEventsSync"

PNC = PNC or {}
PNC.WorldEventsUIProvider = PNC.WorldEventsUIProvider or {}
local Provider = PNC.WorldEventsUIProvider

local AXIS_LABELS = {
    moraleHope = "Hope",
    scarcityAnxiety = "Scarcity Anxiety",
    vigilanceFear = "Vigilance/Fear",
    hostilityIrritability = "Irritability",
    griefStress = "Grief/Stress",
    confidencePressure = "Confidence Strain",
}

local function formatDemeanor(demeanor)
    if type(demeanor) ~= "table" then return nil end
    local keys, parts = {}, {}
    for k in pairs(demeanor) do keys[#keys + 1] = tostring(k) end
    PC_Util.sort(keys, PC_Util.compareStringAsc)
    for i = 1, #keys do
        local k = keys[i]
        local v = tonumber(demeanor[k])
        if v and v ~= 0 then
            parts[#parts + 1] = string.format("%s %s%d", AXIS_LABELS[k] or k, v > 0 and "+" or "", math.floor(v + 0.5))
        end
    end
    return #parts > 0 and table.concat(parts, ", ") or nil
end

function Provider.BuildDetailSection(ev, def)
    local phExt = type(def) == "table" and type(def.extensions) == "table" and def.extensions["ph.director"] or nil
    local meta = type(ev) == "table" and type(ev.metadata) == "table" and ev.metadata or {}
    local lines = {}
    if meta.boundLabel then
        local mc = tonumber(meta.boundMemberCount)
        lines[#lines + 1] = "Active World Force: " .. tostring(meta.boundLabel)
            .. (mc and mc > 0 and (" (" .. tostring(mc) .. " armed)") or "")
    end
    if type(phExt) == "table" then
        local moodLine = formatDemeanor(phExt.demeanor)
        if moodLine then lines[#lines + 1] = "Local Mood: " .. moodLine end
        local raidBonus = tonumber(phExt.raidWeightBonus)
        if raidBonus and raidBonus ~= 0 then
            local pct = math.floor(raidBonus * 100 + 0.5)
            lines[#lines + 1] = string.format("Raid Threat Shift: %s%d%%", pct > 0 and "+" or "", pct)
        end
        if type(phExt.scavengeBias) == "string" and phExt.scavengeBias ~= "" then
            lines[#lines + 1] = "Scavenger Priority: " .. phExt.scavengeBias
        end
    end
    if type(def) == "table" and type(def.spatial) == "table" and def.spatial.materializerKind then
        lines[#lines + 1] = "Active Field Scene: " .. tostring(def.spatial.materializerKind)
    end
    local rewards = type(def) == "table" and type(def.resolution) == "table" and def.resolution.rewards or nil
    if type(rewards) == "table" and (tonumber(rewards.standingDelta) or 0) > 0 then
        lines[#lines + 1] = string.format("Resolution Reward: +%d Settlement Standing", math.floor(rewards.standingDelta + 0.5))
    end
    if #lines == 0 then return nil end
    return { title = "Survivor Impact (Project Hoomans)", lines = lines }
end

function Provider.Install()
    if Sync and type(Sync.RegisterDetailProvider) == "function" then
        Sync.RegisterDetailProvider("ph.director", Provider.BuildDetailSection)
        Provider.installed = true
        return true
    end
    return false
end

Provider.Install()

return Provider
