if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Service = PNC and PNC.AmbientVisitService
if not Service then return end
local Internal = Service.Internal or {}
local number = Internal.number
local recordID = Internal.recordID
local resolveRecord = Internal.resolveRecord
local relationshipState = Internal.relationshipState
local activePlayerBase = Internal.activePlayerBase
local baseZone = Internal.baseZone
local pointInBase = Internal.pointInBase
local sitePoint = Internal.sitePoint
local liveBody = Internal.liveBody

local function resolveInvitationSite(record, player, baseContext, options)
    local resolver = PNC.ConvoEngine and PNC.ConvoEngine.CampSiteResolver
    local zombie = liveBody(record)
    local targets = {
        {
            kind = "camp_site",
            scope = "room",
            radius = 32,
        },
        {
            kind = "camp_site",
            scope = "campfire",
            radius = 32,
        },
    }
    local context
    local site
    local reason
    local x
    local y
    if not resolver or type(resolver.Resolve) ~= "function" then
        return nil, "camp_site_resolver_unavailable"
    end
    context = {
        origin = player,
        selectionOrigin = player,
        player = player,
        body = zombie,
        record = record,
        npcID = recordID(record),
        requestID = "ambient_visit_invite:"
            .. tostring(options and options.requestID or "direct"),
        baseID = baseContext and baseContext.base
            and baseContext.base.id or nil,
    }
    for _, target in ipairs(targets) do
        site, reason = resolver.Resolve(target, context)
        x, y = sitePoint(site)
        if site and pointInBase(baseContext, x, y) then
            return site, nil
        end
        if site then reason = "visitor_site_outside_base" end
    end
    -- Fallback for open/painted player bases without a separate room/campfire match:
    -- invite the visitor directly to a walkable point inside the Base Zone.
    local px = player and player.getX and number(player:getX(), nil) or nil
    local py = player and player.getY and number(player:getY(), nil) or nil
    local pz = player and player.getZ and number(player:getZ(), 0) or 0
    if px and py and pointInBase(baseContext, px, py) then
        local ix, iy, iz = math.floor(px), math.floor(py), math.floor(pz)
        return {
            x = ix + 0.5, y = iy + 0.5, z = iz,
            movementX = ix + 0.5, movementY = iy + 0.5, movementZ = iz,
            radius = 5,
            scope = "base_interior",
            siteScope = "base_interior",
            siteID = "player_base:" .. tostring(baseContext.base and baseContext.base.id or ""),
            label = tostring(baseContext.base and baseContext.base.name or "Base"),
        }, nil
    end
    local b = baseContext and baseContext.zone and baseContext.zone.cachedBounds or nil
    if type(b) == "table" then
        local cx = math.floor((number(b.minX, 0) + number(b.maxX, 0)) / 2)
        local cy = math.floor((number(b.minY, 0) + number(b.maxY, 0)) / 2)
        local cz = math.floor(number(b.minZ, 0))
        if pointInBase(baseContext, cx, cy) then
            return {
                x = cx + 0.5, y = cy + 0.5, z = cz,
                movementX = cx + 0.5, movementY = cy + 0.5, movementZ = cz,
                radius = 5,
                scope = "base_interior",
                siteScope = "base_interior",
                siteID = "player_base:" .. tostring(baseContext.base and baseContext.base.id or ""),
                label = tostring(baseContext.base and baseContext.base.name or "Base"),
            }, nil
        end
    end
    return nil, reason or "visitor_site_unavailable"
end

-- Authoritative invitation entry point. The conversation authority supplies
-- the validated conversation token and relationship; this service still
-- rechecks the base and resolves the site on the server. The client never
-- submits an object, room, or campfire identity.
function Service.Invite(recordOrID, player, relationship, options)
    local record = resolveRecord(recordOrID)
    local preview
    local base
    local reason
    local baseContext
    local site
    local started
    local result
    options = type(options) == "table" and options or {}
    if options.authorized ~= true then
        return false, "ambient_visit_authorization_required"
    end
    preview = Service.GetInvitationPreview(record, player, relationship)
    if not preview.eligible then return false, preview.reason end
    base, reason = activePlayerBase(player)
    if not base then return false, reason end
    local dep = PsychopatzCore and PsychopatzCore.ActorDeparture or nil
    if dep and type(dep.IsReentryBlocked) == "function"
        and dep.IsReentryBlocked(recordID(record), tostring(base.id or ""), options.at) == true
    then
        return false, "visitor_reentry_blocked"
    end
    baseContext, reason = baseZone(base)
    if not baseContext then return false, reason end
    site, reason = resolveInvitationSite(
        record,
        player,
        baseContext,
        options
    )
    if not site then return false, reason end
    local defaultDur = type(Service.GetDefaultDurationHours) == "function"
        and Service.GetDefaultDurationHours() or Service.DEFAULT_DURATION_HOURS
    started, reason, result = Service.Begin(record, site, {
        authorized = true,
        allowGuard = true,
        accessClass = "player_visitor",
        purpose = "invited_visit",
        baseID = tostring(base.id or ""),
        sourceID = "conversation_invite:" .. tostring(base.id or ""),
        durationHours = options.durationHours or defaultDur,
        at = options.at,
    })
    if not started then return false, reason end
    result = result or {}
    result.baseID = tostring(base.id or "")
    result.siteLabel = site.label
    return true, reason or "ambient_visit_started", result
end

return Service
