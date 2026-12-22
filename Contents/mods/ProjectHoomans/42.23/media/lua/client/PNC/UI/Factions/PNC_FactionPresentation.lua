-- Build 42.23 unified presentation gateway for faction identities.
-- Shared between Map Hover Cards and Map Layers.

PNC = PNC or {}
PNC.FactionPresentation = PNC.FactionPresentation or {}

local FactionPresentation = PNC.FactionPresentation

local function sanitizeString(val)
    if val == nil then return nil end
    local str = tostring(val)
    if str == "" or str == "nil" or str == "NIL" then return nil end
    return str
end

local function getContext(target)
    if type(target) ~= "table" then return nil end
    if target.owner and target.owner.spec and target.owner.spec.context then
        return target.owner.spec.context
    end
    return target.spec and target.spec.context or target.context or target
end

function FactionPresentation.Resolve(targetOrEntry)
    if type(targetOrEntry) ~= "table" then return nil end

    local context = getContext(targetOrEntry)
    local entry = context and context.entry or targetOrEntry
    local Identity = PNC.NPCIdentityPresentation

    local name = Identity and Identity.GetName and Identity.GetName(entry) or nil
    -- `GetName` never returns nil: an identity fact without a usable value comes
    -- back as the placeholder. Treat that as unknown so the conversation context's
    -- already-resolved name can win, instead of painting a plate that reads
    -- "UNKNOWN SURVIVOR" over a name the player has actually been told.
    if name and Identity and Identity.IsPlaceholderName
        and Identity.IsPlaceholderName(tostring(name))
    then
        name = nil
    end
    if (not name or name == "") and context then
        name = sanitizeString(context.npcName)
        if name and Identity and Identity.IsPlaceholderName
            and Identity.IsPlaceholderName(name)
        then
            name = nil
        end
    end

    local isNameKnown = false
    if context and context.identityState == "known" then
        isNameKnown = true
    elseif context and (context.identityState == "unknown" or context.identityState == "loading") then
        isNameKnown = false
    elseif Identity and Identity.IsNameKnown then
        isNameKnown = Identity.IsNameKnown(entry)
    elseif name and string.upper(name) ~= "STRANGER" and string.upper(name) ~= "UNKNOWN SURVIVOR" then
        isNameKnown = true
    end

    local factionObj = nil
    if Identity and Identity.GetFaction then
        factionObj = Identity.GetFaction(entry)
    end
    if not factionObj and context and context.factionKnown ~= false then
        if type(context.factionBanner) == "table" or sanitizeString(context.factionName) then
            factionObj = {
                name = context.factionName,
                role = context.factionRole,
                id = context.factionID,
                banner = context.factionBanner,
            }
        end
    end

    if type(factionObj) ~= "table" then
        return {
            isKnown = false,
            isNameKnown = isNameKnown,
            npcName = name or "STRANGER",
            factionName = nil,
            factionRole = nil,
            subtitle = nil,
            banner = nil,
        }
    end

    local factionName = sanitizeString(factionObj.name or factionObj.factionName)
    local factionRole = sanitizeString(factionObj.role or factionObj.rank or factionObj.factionRole)
    local banner = type(factionObj.banner) == "table" and factionObj.banner or nil
    local factionID = sanitizeString(factionObj.id or factionObj.factionID)

    local subtitle = nil
    if factionName then
        subtitle = factionName
        if factionRole then
            subtitle = subtitle .. "  /  " .. factionRole
        end
    end

    return {
        isKnown = isNameKnown and (factionName ~= nil or banner ~= nil),
        isNameKnown = isNameKnown,
        npcName = name or "STRANGER",
        factionID = factionID,
        factionName = factionName,
        factionRole = factionRole,
        subtitle = subtitle,
        banner = banner,
    }
end

return FactionPresentation
