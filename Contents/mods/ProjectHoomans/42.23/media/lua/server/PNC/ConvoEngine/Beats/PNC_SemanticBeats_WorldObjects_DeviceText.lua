-- OnDeviceText debouncing, position resolution, and speaker dispatch for world-object beats.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local DeviceText = {}

local DEVICE_TEXT_DEBOUNCE_MS = 8000
local DEVICE_TEXT_RADIUS = 12
local MAX_DEVICE_BUCKETS = 32

function DeviceText.attach(Beats, deps)
    local deviceHookList = deps.deviceHookList
    local deviceHookCooldowns = deps.deviceHookCooldowns
    local safeCall = deps.safeCall
    local safeSort = deps.safeSort
    local nowMs = deps.nowMs
    local buildContext = deps.buildContext
    local compareMemberChat = deps.compareMemberChat
    local setSortContext = deps.setSortContext

    local deviceTextBuckets = {}
    local deviceTextBucketCount = 0

    local function isDeviceBucketDebounced(x, y, now)
        local key = tostring(math.floor(x / 6)) .. ":" .. tostring(math.floor(y / 6))
        local last = deviceTextBuckets[key]
        return last ~= nil and now >= last and (now - last) < DEVICE_TEXT_DEBOUNCE_MS
    end

    local function markDeviceBucket(x, y, now)
        local key = tostring(math.floor(x / 6)) .. ":" .. tostring(math.floor(y / 6))
        local last = deviceTextBuckets[key]
        if last == nil then
            deviceTextBucketCount = deviceTextBucketCount + 1
            if deviceTextBucketCount > MAX_DEVICE_BUCKETS then
                deviceTextBuckets = {}
                deviceTextBucketCount = 1
            end
        end
        deviceTextBuckets[key] = now
        return true
    end

    local function resolveDevicePosition(x, y, z, device)
        local nx, ny, nz = tonumber(x), tonumber(y), tonumber(z) or 0
        if (not nx or not ny) or (nx == -1 and ny == -1) then
            local vx, vy, vz = nil, nil, nil
            if device then
                local veh = safeCall(device, "getVehicle")
                if veh then
                    vx = tonumber(safeCall(veh, "getX"))
                    vy = tonumber(safeCall(veh, "getY"))
                    vz = tonumber(safeCall(veh, "getZ")) or 0
                else
                    local dx = tonumber(safeCall(device, "getX"))
                    local dy = tonumber(safeCall(device, "getY"))
                    if dx and dy and not (dx == -1 and dy == -1) then
                        vx, vy, vz = dx, dy, tonumber(safeCall(device, "getZ")) or 0
                    end
                end
            end
            if not vx or not vy then
                local core = PNC and PNC.Core
                if core and type(core.ForEachPlayer) == "function" then
                    core.ForEachPlayer(function(p)
                        if vx or not p then return end
                        local px = p.getX and tonumber(p:getX())
                        local py = p.getY and tonumber(p:getY())
                        if px and py then
                            vx, vy = px, py
                            vz = p.getZ and tonumber(p:getZ()) or 0
                        end
                    end)
                end
            end
            nx, ny, nz = vx, vy, vz or 0
        end
        return nx, ny, nz
    end

    function Beats.OnDeviceTextEvent(guid, codes, x, y, z, line, device, now)
        local audit = type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true
        if #deviceHookList == 0 or device == nil then
            return false, "device_text_unhandled"
        end
        local text = tostring(line or "")
        if text == "" then
            return false, "device_text_empty"
        end
        local nx, ny, nz = resolveDevicePosition(x, y, z, device)
        if not nx or not ny then
            if audit then
                Beats.AuditLog("device_text", { "ok=false", "reason=device_text_position_missing" })
            end
            return false, "device_text_position_missing"
        end
        now = nowMs(now)
        if type(codes) == "string" and codes ~= ""
            and type(Beats.AwardNearbyCompanionMediaXP) == "function"
        then
            Beats.AwardNearbyCompanionMediaXP(guid, codes, nx, ny, nz, device, text)
        end
        if isDeviceBucketDebounced(nx, ny, now) then
            return false, "device_text_debounced"
        end
        if type(Beats.IsNearAnyPlayer) == "function"
            and not Beats.IsNearAnyPlayer(nx, ny, 18)
        then
            return false, "device_text_out_of_player_range"
        end

        local anchor, partner, third, fourth, teamKey = nil, nil, nil, nil, nil
        local Dir = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
        if type(Beats.FindCalmGroupsNearPoint) == "function" then
            local groups = Beats.FindCalmGroupsNearPoint(nx, ny, DEVICE_TEXT_RADIUS, now, 1)
            if type(groups) == "table" and groups[1] and type(groups[1].members) == "table" then
                local m = groups[1].members
                if Dir and type(Dir.ResolveVoiceProfile) == "function" and #m > 1 then
                    local sorted = {}
                    for mi = 1, #m do sorted[mi] = m[mi] end
                    setSortContext(Dir, now)
                    safeSort(sorted, compareMemberChat)
                    setSortContext(nil, 0)
                    m = sorted
                end
                teamKey = groups[1].teamKey
                anchor, partner, third, fourth = m[1], m[2], m[3], m[4]
            end
        end
        if not anchor and type(Beats.FindCalmSpeakerNearPoint) == "function" then
            anchor, partner = Beats.FindCalmSpeakerNearPoint(nx, ny, DEVICE_TEXT_RADIUS, now)
        end
        if not anchor and PNC and PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
            local nearList = PNC.SpatialIndex.QueryNPCs(nx, ny, DEVICE_TEXT_RADIUS) or {}
            local idle = {}
            for i = 1, #nearList do
                local r = nearList[i]
                local rt = type(r) == "table" and type(r.runtime) == "table" and r.runtime or nil
                if type(r) == "table" and r.alive ~= false and r.id ~= nil
                    and (not rt or (rt.target == nil and rt.attackAction == nil))
                then
                    idle[#idle + 1] = r
                end
            end
            if #idle > 0 then
                if Dir and type(Dir.ResolveVoiceProfile) == "function" and #idle > 1 then
                    setSortContext(Dir, now)
                    safeSort(idle, compareMemberChat)
                    setSortContext(nil, 0)
                end
                anchor, partner, third, fourth = idle[1], idle[2], idle[3], idle[4]
                local perc = PNC.Perception
                teamKey = tostring((perc and perc.GetTeamKey and perc.GetTeamKey(anchor)) or anchor.id)
            end
        end
        if not anchor then
            if audit then
                Beats.AuditLog("device_text", {
                    "x=" .. tostring(math.floor(nx)),
                    "y=" .. tostring(math.floor(ny)),
                    "ok=false",
                    "reason=no_calm_speaker",
                })
            end
            return false, "no_calm_speaker"
        end

        local ctx = buildContext(anchor, partner, now)
        ctx.third = third
        ctx.fourth = fourth
        ctx.teamKey = teamKey
        for i = 1, #deviceHookList do
            local h = deviceHookList[i]
            if now >= (tonumber(deviceHookCooldowns[h.id]) or 0) then
                local okM, matched = pcall(h.matches, device, text, nx, ny, nz, anchor, ctx, codes, guid)
                if okM and matched == true then
                    local okE, plan = pcall(h.evaluate, device, text, nx, ny, nz, anchor, partner, ctx, codes, guid)
                    if okE and type(plan) == "table" and (plan.opening or plan.replies) then
                        markDeviceBucket(nx, ny, now)
                        deviceHookCooldowns[h.id] = now + h.cooldownMs
                        local tid, openOk = Beats.StartThread(plan, now, ctx)
                        if audit then
                            Beats.AuditLog("device_text", {
                                "hook=" .. tostring(h.id),
                                "anchor=" .. tostring(anchor.id or ""),
                                "threadID=" .. tostring(tid or "nil"),
                                "openingDelivered=" .. tostring(openOk == true),
                                "ok=true",
                            })
                        end
                        return true, h.id
                    end
                end
            end
        end
        if audit then
            Beats.AuditLog("device_text", {
                "x=" .. tostring(math.floor(nx)),
                "y=" .. tostring(math.floor(ny)),
                "anchor=" .. tostring(anchor.id or ""),
                "ok=false",
                "reason=no_matching_device_hook",
            })
        end
        return false, "no_matching_device_hook"
    end

    return {
        reset = function()
            deviceTextBuckets = {}
            deviceTextBucketCount = 0
        end,
        getBucketCount = function()
            return deviceTextBucketCount
        end,
    }
end

return DeviceText
