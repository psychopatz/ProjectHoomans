-- Calm-speaker discovery, group lookup, and player-bubble witness cache for DialogueBeats.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Speakers = {}

local PLAYER_BUBBLE_CACHE_TTL_MS = 1500

local function isFollowingPlayer(rec)
    if type(rec) ~= "table" then return false end
    local followOrder = tostring(PNC and PNC.Const and PNC.Const.ORDER_FOLLOW or "follow")
    local orderKind = type(rec.orderSpec) == "table" and tostring(rec.orderSpec.kind or "") or ""
    if orderKind == followOrder then return true end
    local rt = type(rec.runtime) == "table" and rec.runtime or nil
    if rt and rt.followOrderActive == true then return true end
    return false
end

local function calmRejectionReason(rec, teamKey, now)
    if type(rec) ~= "table" or rec.id == nil then return "invalid_record" end
    if rec.alive == false then return "not_alive" end
    local live = tostring(PNC and PNC.Const and PNC.Const.PRESENCE_LIVE or "live")
    if rec.presenceState ~= nil and tostring(rec.presenceState) ~= live then
        return "presence:" .. tostring(rec.presenceState)
    end
    if type(rec.runtime) == "table" then
        if rec.runtime.target ~= nil then return "has_target" end
        if rec.runtime.attackAction ~= nil then return "has_attack_action" end
    end
    local perc = PNC and PNC.Perception
    if teamKey and not isFollowingPlayer(rec)
        and perc and type(perc.GetActiveSkirmish) == "function"
        and perc.GetActiveSkirmish(teamKey, now) ~= nil
    then
        return "active_skirmish"
    end
    return nil
end

local function isCalmSquadmate(rec, teamKey, now)
    return calmRejectionReason(rec, teamKey, now) == nil
end

local function findNearestPlayerName(x, y)
    local core = PNC and PNC.Core
    if not core or type(core.ForEachPlayer) ~= "function" then return "friend" end
    local bestDistSq = math.huge
    local bestName = nil
    local px0, py0 = tonumber(x), tonumber(y)
    core.ForEachPlayer(function(p)
        if not p then return end
        local px = p.getX and tonumber(p:getX())
        local py = p.getY and tonumber(p:getY())
        local distSq = 0
        if px0 and py0 and px and py then
            local dx, dy = px - px0, py - py0
            distSq = dx * dx + dy * dy
        end
        if distSq <= bestDistSq then
            local desc = p.getDescriptor and p:getDescriptor() or nil
            local name = (desc and desc.getForename and desc:getForename())
                or (p.getDisplayName and p:getDisplayName())
                or (p.getUsername and p:getUsername())
                or nil
            if name and tostring(name) ~= "" then
                bestDistSq = distSq
                bestName = tostring(name)
            end
        end
    end)
    return bestName or "friend"
end

function Speakers.attach(Beats, nowMs)
    local playerBubbleCache = {
        at = -1,
        radius = 0,
        list = nil,
    }

    local function findCalmSpeakerNearPoint(x, y, radius, now)
        local perc, sp = PNC and PNC.Perception, PNC and PNC.SpatialIndex
        local audit = type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true
        if not sp or type(sp.QueryNPCs) ~= "function" then
            if audit then
                Beats.AuditLog("speaker_search", {
                    "x=" .. tostring(x),
                    "y=" .. tostring(y),
                    "radius=" .. tostring(radius or 12),
                    "reason=spatial_index_unavailable",
                })
            end
            return nil, nil
        end
        local list = sp.QueryNPCs(x, y, radius or 12) or {}
        local hasAllyCheck = perc and type(perc.AreWarningAllies) == "function"
        local firstCalm = nil
        local rejected = audit and {} or nil
        local calmCount = 0
        for i = 1, #list do
            local a = list[i]
            local tk = perc and perc.GetTeamKey and perc.GetTeamKey(a) or nil
            local rejA = calmRejectionReason(a, tk, now)
            if rejA == nil then
                calmCount = calmCount + 1
                if not firstCalm then firstCalm = a end
                for j = i + 1, #list do
                    local b = list[j]
                    if isCalmSquadmate(b, tk, now)
                        and (not hasAllyCheck or perc.AreWarningAllies(a, b) == true)
                    then
                        if audit then
                            Beats.AuditLog("speaker_search", {
                                "x=" .. tostring(math.floor(tonumber(x) or 0)),
                                "y=" .. tostring(math.floor(tonumber(y) or 0)),
                                "radius=" .. tostring(radius or 12),
                                "queried=" .. tostring(#list),
                                "anchor=" .. tostring(a.id or ""),
                                "partner=" .. tostring(b.id or ""),
                                "rejected=" .. (#rejected > 0 and table.concat(rejected, ",") or "none"),
                            })
                        end
                        return a, b
                    end
                end
            elseif rejected and #rejected < 8 then
                rejected[#rejected + 1] = tostring(a and a.id or "?") .. ":" .. rejA
            end
        end
        if audit then
            Beats.AuditLog("speaker_search", {
                "x=" .. tostring(math.floor(tonumber(x) or 0)),
                "y=" .. tostring(math.floor(tonumber(y) or 0)),
                "radius=" .. tostring(radius or 12),
                "queried=" .. tostring(#list),
                "calm=" .. tostring(calmCount),
                "anchor=" .. tostring(firstCalm and firstCalm.id or "nil"),
                "partner=nil",
                "rejected=" .. (#rejected > 0 and table.concat(rejected, ",") or "none"),
            })
        end
        return firstCalm, nil
    end

    local function findCalmPairNearPlayer(now)
        local core = PNC and PNC.Core
        if not core or type(core.ForEachPlayer) ~= "function" then return nil, nil end
        local anchor, partner = nil, nil
        core.ForEachPlayer(function(p)
            if anchor then return end
            local x = p and p.getX and tonumber(p:getX())
            local y = p and p.getY and tonumber(p:getY())
            if x and y then
                local a, b = findCalmSpeakerNearPoint(x, y, 12, now)
                if a and b then anchor, partner = a, b end
            end
        end)
        return anchor, partner
    end

    local function findCalmSpeakerNearPlayer(now)
        local core = PNC and PNC.Core
        if not core or type(core.ForEachPlayer) ~= "function" then return nil, nil end
        local fallbackAnchor = nil
        local anchor, partner = nil, nil
        core.ForEachPlayer(function(p)
            if anchor then return end
            local x = p and p.getX and tonumber(p:getX())
            local y = p and p.getY and tonumber(p:getY())
            if x and y then
                local a, b = findCalmSpeakerNearPoint(x, y, 12, now)
                if a and b then
                    anchor, partner = a, b
                elseif a and not fallbackAnchor then
                    fallbackAnchor = a
                end
            end
        end)
        if anchor then return anchor, partner end
        return fallbackAnchor, nil
    end

    local function findCalmGroupsNearPoint(x, y, radius, now, maxGroups, allowAlerted)
        local perc, sp = PNC and PNC.Perception, PNC and PNC.SpatialIndex
        local audit = type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true
        if not sp or type(sp.QueryNPCs) ~= "function" then
            if audit then
                Beats.AuditLog("speaker_search", {
                    "mode=groups",
                    "x=" .. tostring(x),
                    "y=" .. tostring(y),
                    "radius=" .. tostring(radius or 16),
                    "reason=spatial_index_unavailable",
                })
            end
            return {}
        end
        local list = sp.QueryNPCs(x, y, radius or 16) or {}
        local limit = math.max(1, tonumber(maxGroups) or 3)
        local byKey = {}
        local order = {}
        local rejected = audit and {} or nil
        for i = 1, #list do
            local rec = list[i]
            local tk = perc and perc.GetTeamKey and perc.GetTeamKey(rec) or nil
            local rej = calmRejectionReason(rec, tk, now)
            if allowAlerted == true and (rej == "has_target" or rej == "in_combat" or rej == "active_skirmish") then
                rej = nil
            end
            if rej == nil then
                local factionId = (type(rec.affiliation) == "table" and rec.affiliation.factionID) or rec.factionID
                local gKey = tostring(tk or factionId or ("solo:" .. tostring(rec.id)))
                local group = byKey[gKey]
                if not group then
                    if #order < limit then
                        group = { teamKey = gKey, members = {} }
                        byKey[gKey] = group
                        order[#order + 1] = group
                    end
                end
                if group and #group.members < 4 then
                    group.members[#group.members + 1] = rec
                end
            elseif rejected and #rejected < 8 then
                rejected[#rejected + 1] = tostring(rec and rec.id or "?") .. ":" .. rej
            end
        end
        if audit then
            Beats.AuditLog("speaker_search", {
                "mode=groups",
                "x=" .. tostring(math.floor(tonumber(x) or 0)),
                "y=" .. tostring(math.floor(tonumber(y) or 0)),
                "radius=" .. tostring(radius or 16),
                "queried=" .. tostring(#list),
                "groups=" .. tostring(#order),
                "rejected=" .. (#rejected > 0 and table.concat(rejected, ",") or "none"),
            })
        end
        return order
    end

    function Beats.InvalidatePlayerBubbleCache()
        playerBubbleCache.at = -1
        playerBubbleCache.radius = 0
        playerBubbleCache.list = nil
    end

    function Beats.IsNearAnyPlayer(x, y, maxRadius)
        local nx, ny = tonumber(x), tonumber(y)
        if not nx or not ny then return false end
        local core = PNC and PNC.Core
        if not core or type(core.ForEachPlayer) ~= "function" then return true end
        local r = tonumber(maxRadius) or 20
        local rSq = r * r
        local sawPlayer = false
        local near = false
        core.ForEachPlayer(function(p)
            if near or not p then return end
            local px = p.getX and tonumber(p:getX()) or tonumber(p.x)
            local py = p.getY and tonumber(p:getY()) or tonumber(p.y)
            if px and py then
                sawPlayer = true
                local dx, dy = px - nx, py - ny
                if (dx * dx + dy * dy) <= rSq then
                    near = true
                end
            end
        end)
        if not sawPlayer then return true end
        return near
    end

    function Beats.GetPlayerBubbleWitnesses(at, radius)
        local now = nowMs(at)
        local r = tonumber(radius) or 20
        if playerBubbleCache.list ~= nil
            and now >= playerBubbleCache.at
            and (now - playerBubbleCache.at) < PLAYER_BUBBLE_CACHE_TTL_MS
            and playerBubbleCache.radius >= r
        then
            return playerBubbleCache.list
        end
        local sp, core = PNC and PNC.SpatialIndex, PNC and PNC.Core
        if not sp or type(sp.QueryNPCs) ~= "function"
            or not core or type(core.ForEachPlayer) ~= "function"
        then
            return {}
        end
        local seen = {}
        local out = {}
        core.ForEachPlayer(function(p)
            if not p then return end
            local px = p.getX and tonumber(p:getX()) or tonumber(p.x)
            local py = p.getY and tonumber(p:getY()) or tonumber(p.y)
            if px and py then
                local near = sp.QueryNPCs(px, py, r) or {}
                for i = 1, #near do
                    local rec = near[i]
                    local id = type(rec) == "table" and rec.id ~= nil and tostring(rec.id) or nil
                    if id and not seen[id] and rec.alive ~= false then
                        seen[id] = true
                        out[#out + 1] = rec
                    end
                end
            end
        end)
        playerBubbleCache.at = now
        playerBubbleCache.radius = r
        playerBubbleCache.list = out
        return out
    end

    local function findCalmGroupsNearPlayer(now, maxGroups, radius, allowAlerted)
        local core = PNC and PNC.Core
        if not core or type(core.ForEachPlayer) ~= "function" then return {} end
        local groups = {}
        core.ForEachPlayer(function(p)
            if #groups > 0 or not p then return end
            local x = p.getX and tonumber(p:getX())
            local y = p.getY and tonumber(p:getY())
            if x and y then
                groups = findCalmGroupsNearPoint(x, y, radius or 20, now, maxGroups or 3, allowAlerted == true)
            end
        end)
        return groups
    end

    Beats.IsCalmSquadmate = isCalmSquadmate
    Beats.FindCalmPairNearPlayer = findCalmPairNearPlayer
    Beats.FindCalmSpeakerNearPoint = findCalmSpeakerNearPoint
    Beats.FindCalmSpeakerNearPlayer = findCalmSpeakerNearPlayer
    Beats.FindCalmGroupsNearPoint = findCalmGroupsNearPoint
    Beats.FindCalmGroupsNearPlayer = findCalmGroupsNearPlayer
    Beats.FindNearestPlayerName = findNearestPlayerName

    return {
        findCalmSpeakerNearPoint = findCalmSpeakerNearPoint,
        findCalmSpeakerNearPlayer = findCalmSpeakerNearPlayer,
        findCalmGroupsNearPlayer = findCalmGroupsNearPlayer,
        findNearestPlayerName = findNearestPlayerName,
    }
end

return Speakers
