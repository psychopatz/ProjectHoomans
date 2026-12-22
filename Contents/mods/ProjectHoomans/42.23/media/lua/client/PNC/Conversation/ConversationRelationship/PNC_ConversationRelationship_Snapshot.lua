-- Project complete relationship summaries into bounded client snapshots.
local Previews = require "PNC/Conversation/ConversationRelationship/PNC_ConversationRelationship_Previews"
local Snapshot = {}

local function copyMemories(list)
    if type(list) ~= "table" then return {} end
    local out = {}
    for i = 1, math.min(12, #list) do
        local m = list[i]
        if type(m) == "table" then
            out[#out + 1] = {
                id = m.id,
                type = m.type,
                label = m.label,
                approvalEffect = tonumber(m.approvalEffect) or 0,
                respectEffect = tonumber(m.respectEffect) or 0,
                createdAt = tonumber(m.createdAt) or 0,
                permanent = m.permanent == true,
                sourceMode = m.sourceMode,
            }
        end
    end
    return out
end

local function copySocialCircle(list)
    if type(list) ~= "table" then return {} end
    local out = {}
    for i = 1, math.min(8, #list) do
        local c = list[i]
        if type(c) == "table" then
            out[#out + 1] = {
                targetID = c.targetID,
                name = c.name,
                bond = type(c.bond) == "table" and { class = c.bond.class, kind = c.bond.kind } or nil,
                bondBadge = c.bondBadge,
                attitude = c.attitude,
                approval = tonumber(c.approval) or 0,
                respect = tonumber(c.respect) or 0,
                familiarity = tonumber(c.familiarity) or 0,
                deceased = c.deceased == true,
            }
        end
    end
    return out
end

function Snapshot.Copy(summary)
    return {
        npcID = tostring(summary.npcID or ""),
        exists = summary.exists == true,
        approval = tonumber(summary.approval) or 0,
        respect = tonumber(summary.respect) or 0,
        familiarity = tonumber(summary.familiarity) or 0,
        state = summary.state,
        previousState = summary.previousState,
        bond = type(summary.bond) == "table" and {
            schemaVersion = summary.bond.schemaVersion,
            class = summary.bond.class,
            kind = summary.bond.kind,
            establishedAt = summary.bond.establishedAt,
            source = summary.bond.source,
        } or nil,
        topAnchorType = summary.topAnchorType,
        topAnchorTarget = summary.topAnchorTarget,
        memories = copyMemories(summary.memories),
        socialCircle = copySocialCircle(summary.socialCircle),
        revision = tonumber(summary.revision) or 0,
        interactionRevision = tonumber(summary.interactionRevision) or 0,
        socialRevision = tonumber(summary.socialRevision) or 0,
        identityKey = summary.identityKey,
        relationshipLookup = summary.relationshipLookup,
        recruitmentPreview = Previews.CopyRecruitmentPreview(
            summary.recruitmentPreview
        ),
        departurePreview = Previews.CopyDeparturePreview(summary.departurePreview),
        settlementVisit = summary.settlementVisit and {
            active = summary.settlementVisit.active == true,
            kind = summary.settlementVisit.kind,
            visitID = summary.settlementVisit.visitID,
            communityID = summary.settlementVisit.communityID,
            settlementFactionID = summary.settlementVisit.settlementFactionID,
            startedAt = tonumber(summary.settlementVisit.startedAt) or 0,
            expiresAt = tonumber(summary.settlementVisit.expiresAt) or 0,
            revision = tonumber(summary.settlementVisit.revision) or 0,
        } or nil,
        ambientVisitPreview = Previews.CopyAmbientVisitPreview(
            summary.ambientVisitPreview
        ),
    }
end

function Snapshot.Same(left, right)
    if type(left) ~= "table" or type(right) ~= "table" then
        return false
    end
    return (tonumber(left.revision) or 0) == (tonumber(right.revision) or 0)
        and (tonumber(left.approval) or 0) == (tonumber(right.approval) or 0)
        and (tonumber(left.respect) or 0) == (tonumber(right.respect) or 0)
        and (tonumber(left.familiarity) or 0)
            == (tonumber(right.familiarity) or 0)
        and tostring(left.state or "") == tostring(right.state or "")
        and tostring(left.previousState or "")
            == tostring(right.previousState or "")
        and tostring(type(left.bond) == "table" and left.bond.class or "")
            == tostring(type(right.bond) == "table" and right.bond.class or "")
        and tostring(type(left.bond) == "table" and left.bond.kind or "")
            == tostring(type(right.bond) == "table" and right.bond.kind or "")
        and (tonumber(left.interactionRevision) or 0)
            == (tonumber(right.interactionRevision) or 0)
        and (tonumber(left.socialRevision) or 0)
            == (tonumber(right.socialRevision) or 0)
        and #(left.memories or {}) == #(right.memories or {})
        and #(left.socialCircle or {}) == #(right.socialCircle or {})
        and Previews.SameRecruitmentPreview(left, right)
        and Previews.SameDeparturePreview(left, right)
        and Previews.SameSettlementVisit(left, right)
        and Previews.SameAmbientVisitPreview(left, right)
end

Snapshot.SameSettlementVisit = Previews.SameSettlementVisit
Snapshot.SameAmbientVisitPreview = Previews.SameAmbientVisitPreview

return Snapshot
