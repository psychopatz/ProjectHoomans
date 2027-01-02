-- Provider registration slice for PNC_ActorDepartureBridge:
--   * "ph.ambient_visit" (priority 50): player-invited visitors & mobile shelters
--   * "ph.settlement_visit" (priority 40): non-DT mobile faction settlement visits
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), <= 220 LOC).

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then
    return
end

local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"
local M = {}

function M.RegisterProviders(H)
    Departure.RegisterProvider("ph.ambient_visit", {
        owner = "ProjectHoomans",
        priority = 50,
        resolve = function(actorID, ctx, nowHours)
            local amb = PNC and PNC.AmbientVisitService or nil
            if not amb or type(amb.Get) ~= "function" then return nil end
            local lease = amb.Get(actorID)
            if type(lease) ~= "table" or lease.status ~= "active" then return nil end
            local rec = H.getRecord(actorID)
            if H.isColonistOrResident(rec) then return nil end
            local isPlayerVisitor = (lease.accessClass == "player_visitor")
            local exp = H.finite(lease.expiresAt, nowHours)
            local start = H.finite(lease.startedAt, nowHours)
            local extCount = tonumber(lease.extendedCount) or 0
            local held = H.hasActiveConversationLease(rec)
                or (type(ctx) == "table" and ctx.isConversationHeld == true)
            return {
                scheduleID = tostring(lease.id),
                actorID = tostring(actorID),
                groupKey = tostring(lease.npcID or actorID),
                leaderActorID = tostring(actorID),
                status = "parked",
                kind = "ambient_visit",
                startedAtHours = start,
                departAtHours = exp,
                totalHours = math.max(0.25, exp - start),
                remainingHours = exp - nowHours,
                reason = tostring(lease.purpose or "visiting"),
                turf = isPlayerVisitor and "player_turf" or "public_settlement",
                canExtend = extCount < 1,
                extendedCount = extCount,
                canForceLeave = isPlayerVisitor,
                isConversationHeld = held,
                siteKey = lease.baseID or (lease.site and lease.site.siteID) or "ambient",
                hazardKind = H.detectHazardKind(),
                dialogueDomain = "actor",
            }
        end,

        extend = function(actorID, addHours, _ctx, nowHours)
            local amb = PNC and PNC.AmbientVisitService or nil
            local lease = amb and type(amb.Get) == "function" and amb.Get(actorID) or nil
            if type(lease) ~= "table" or lease.status ~= "active" then
                return false, nil, "ambient_visit_missing"
            end
            if (tonumber(lease.extendedCount) or 0) >= 1 then
                return false, nil, "extension_cap_reached"
            end
            local maxDur = tonumber(amb.MAX_DURATION_HOURS) or 48
            local add = math.max(0.25, H.finite(addHours, 1.0))
            local nextExp = math.min(
                H.finite(lease.startedAt, nowHours) + maxDur,
                math.max(nowHours, H.finite(lease.expiresAt, nowHours)) + add
            )
            lease.expiresAt = nextExp
            lease.extendedCount = (tonumber(lease.extendedCount) or 0) + 1
            local rec = H.getRecord(actorID)
            if rec and rec.runtime and type(rec.runtime.ambientVisit) == "table" then
                rec.runtime.ambientVisit.expiresAt = nextExp
            end
            if rec and PNC.Registry and type(PNC.Registry.MarkDirty) == "function" then
                pcall(PNC.Registry.MarkDirty, rec, "ambient_visit_extended")
            end
            return true, nextExp, "extended"
        end,

        depart = function(actorID, reason, _ctx, nowHours)
            local amb = PNC and PNC.AmbientVisitService or nil
            if not amb or type(amb.Get) ~= "function" then return false, "ambient_visit_unavailable" end
            local lease = amb.Get(actorID)
            if type(lease) ~= "table" then return false, "ambient_visit_missing" end
            local rec = H.getRecord(actorID)
            local baseID = lease.baseID
            local wasPlayerVisitor = (lease.accessClass == "player_visitor")
            if reason == "forced_out" or reason == "social_walkaway" then
                H.endActiveConversation(rec, reason)
                if baseID and tostring(baseID) ~= "" then
                    local blockUntil = nowHours + (tonumber(Departure.REENTRY_BLOCK_HOURS) or 6.0)
                    Departure.SetReentryBlock(actorID, baseID, blockUntil)
                end
            end
            local ok, relReason = amb.Release(actorID, "departure_" .. tostring(reason), nowHours)
            if wasPlayerVisitor and baseID and (reason == "forced_out" or reason == "social_walkaway") then
                H.ejectFromPlayerBase(rec, baseID, reason)
            end
            return ok == true, relReason
        end,
    })

    Departure.RegisterProvider("ph.settlement_visit", {
        owner = "ProjectHoomans",
        priority = 40,
        resolve = function(actorID, ctx, nowHours)
            local fac, rec = H.findMobileVisitFactionForActor(actorID, ctx)
            if rec and H.isColonistOrResident(rec) then
                return {
                    scheduleID = "ph_resident:" .. tostring(actorID),
                    actorID = tostring(actorID),
                    status = "resident",
                    kind = "settlement_visit",
                    turf = "public_settlement",
                    canExtend = false,
                    canForceLeave = false,
                    dialogueDomain = "actor",
                }
            end
            if not fac then return nil end
            local visit = fac.mobile.visit
            local exp = H.finite(visit.expiresAt, nowHours)
            local start = H.finite(visit.startedAt, nowHours)
            local destFac = visit.settlementFactionID and PNC.Factions and PNC.Factions.Get
                and PNC.Factions.Get(visit.settlementFactionID) or nil
            local turf = H.isPlayerOwnedFaction(destFac) and "player_turf" or "public_settlement"
            local extCount = tonumber(visit.extendedCount) or 0
            local held = H.hasActiveConversationLease(rec)
                or (type(ctx) == "table" and ctx.isConversationHeld == true)
            return {
                scheduleID = tostring(visit.id or ("ph_sv:" .. tostring(fac.id))),
                actorID = tostring(actorID),
                groupKey = tostring(fac.id),
                leaderActorID = tostring(actorID),
                status = "parked",
                kind = "settlement_visit",
                startedAtHours = start,
                departAtHours = exp,
                totalHours = math.max(0.25, exp - start),
                remainingHours = exp - nowHours,
                reason = tostring(visit.intent or visit.kind or "visiting"),
                turf = turf,
                canExtend = extCount < 1,
                extendedCount = extCount,
                canForceLeave = (turf == "player_turf"),
                isConversationHeld = held,
                siteKey = tostring(visit.communityID or visit.siteID or fac.id),
                hazardKind = H.detectHazardKind(),
                dialogueDomain = "actor",
            }
        end,

        extend = function(actorID, addHours, ctx, nowHours)
            local fac = H.findMobileVisitFactionForActor(actorID, ctx)
            if not fac then return false, nil, "settlement_visit_missing" end
            local visit = fac.mobile.visit
            if (tonumber(visit.extendedCount) or 0) >= 1 then
                return false, nil, "extension_cap_reached"
            end
            local nextExp = math.max(nowHours, H.finite(visit.expiresAt, nowHours))
                + math.max(0.25, H.finite(addHours, 1.0))
            visit.expiresAt = nextExp
            visit.extendedCount = (tonumber(visit.extendedCount) or 0) + 1
            if PNC.Factions and type(PNC.Factions.UpdateMobileGroup) == "function" then
                pcall(PNC.Factions.UpdateMobileGroup, fac.id, { visit = visit }, "actor_departure_extend")
            end
            return true, nextExp, "extended"
        end,

        depart = function(actorID, reason, ctx, nowHours)
            local fac, rec = H.findMobileVisitFactionForActor(actorID, ctx)
            if not fac then return false, "settlement_visit_missing" end
            local visit = fac.mobile.visit
            local siteKey = tostring(visit.communityID or visit.siteID or "")
            if reason == "forced_out" or reason == "social_walkaway" then
                H.endActiveConversation(rec, reason)
                if siteKey ~= "" then
                    local blockUntil = nowHours + (tonumber(Departure.REENTRY_BLOCK_HOURS) or 6.0)
                    Departure.SetReentryBlock(fac.id, siteKey, blockUntil)
                    Departure.SetReentryBlock(actorID, siteKey, blockUntil)
                end
            end
            if PNC.Factions and type(PNC.Factions.SetMobileGroup) == "function" then
                local copy = (PNC.Core and type(PNC.Core.DeepCopy) == "function")
                    and PNC.Core.DeepCopy(fac.mobile) or fac.mobile
                copy.visit = nil
                pcall(PNC.Factions.SetMobileGroup, fac.id, copy, "actor_departure_" .. tostring(reason))
            elseif PNC.MobileSettlementVisitService and type(PNC.MobileSettlementVisitService.ExpireFaction) == "function" then
                visit.expiresAt = 0
                pcall(PNC.MobileSettlementVisitService.ExpireFaction, fac.id, nowHours + 1)
            end
            return true, { factionID = fac.id, reason = reason }
        end,
    })
end

return M
