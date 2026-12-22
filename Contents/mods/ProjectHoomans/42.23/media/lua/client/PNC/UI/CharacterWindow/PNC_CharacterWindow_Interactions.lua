-- Conversation diary tab for the existing NPC character window.
-- It presents the player's exchanges and committed relationship deltas; it
-- does not mutate relationship state or replace the conversation transcript.

require "PNC/Conversation/PNC_ConversationDiary"

PNC = PNC or {}
PNC.CharacterWindowTabs = PNC.CharacterWindowTabs or {}

local Tabs = PNC.CharacterWindowTabs
local Diary = PNC.Conversation.Diary
local Layout = PsychopatzCore.UI.Layout
local Theme = PsychopatzCore.UI.Theme
local ClientState = PNC.Network.ClientState
local Shared = PNC.CharacterWindowShared
local Relationship = PNC.Conversation and PNC.Conversation.Relationship
local Graph = PNC.RelationshipGraph

local function translated(key, fallback)
    return Shared and Shared.Text and Shared.Text(key, fallback) or fallback
end

local function relationshipLabel(value)
    local text = tostring(value or "companion")
    return string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)
end

local function signed(value)
    return string.format("%+.1f", tonumber(value) or 0)
end

local function kindLabel(value)
    local text = tostring(value or "conversation")
    text = string.gsub(text, "_", " ")
    return string.upper(text)
end

local INTERACTION_TITLE_KEYS = {
    player_insulted = {
        key = "UI_PNC_Interaction_PlayerInsulted",
        fallback = "PLAYER INSULTED",
    },
    player_praised = {
        key = "UI_PNC_Interaction_PlayerPraised",
        fallback = "PLAYER PRAISED",
    },
    player_admired = {
        key = "UI_PNC_Interaction_PlayerAdmired",
        fallback = "PLAYER ADMIRED",
    },
    player_comforted = {
        key = "UI_PNC_Interaction_PlayerComforted",
        fallback = "PLAYER COMFORTED",
    },
    player_apologized = {
        key = "UI_PNC_Interaction_PlayerApologized",
        fallback = "PLAYER APOLOGIZED",
    },
    player_flirted = {
        key = "UI_PNC_Interaction_PlayerFlirted",
        fallback = "PLAYER FLIRTED",
    },
}

local REACTION_INTERACTION_TYPES = {
    insult = "player_insulted",
    praise = "player_praised",
    admire = "player_admired",
    comfort = "player_comforted",
    apologize = "player_apologized",
    flirt = "player_flirted",
}

local function interactionLabel(entry)
    entry = type(entry) == "table" and entry or {}
    local interactionType = tostring(entry.interactionType or "")
    local descriptor = INTERACTION_TITLE_KEYS[interactionType]
    if not descriptor and entry.kind == "llm_social_reaction" then
        local reaction = tostring(entry.reaction or entry.choiceID or "")
        local mappedType = REACTION_INTERACTION_TYPES[reaction]
        descriptor = mappedType and INTERACTION_TITLE_KEYS[mappedType] or nil
        if not descriptor and reaction ~= "" then
            return kindLabel("player_" .. reaction)
        end
    end
    if descriptor then
        return translated(descriptor.key, descriptor.fallback)
    end
    return kindLabel(entry.kind)
end

-- Kept public for focused UI tests and for callers that need the same
-- presentation label without duplicating the event-to-title mapping.
Tabs.FormatInteractionTitle = interactionLabel

local function text(value)
    value = tostring(value or "")
    return value ~= "" and value or "-"
end

function Tabs.CreateInteractionsChildren(view)
    view.clearInteractionsButton = PsychopatzCore
        and PsychopatzCore.UI.CreateButton
        and PsychopatzCore.UI.CreateButton(view, {
            id = "clear_interactions",
            title = "Clear",
            target = view,
            onclick = function(target)
                Diary.Clear(target.npcId)
                target.scrollY = 0
            end,
            variant = "quiet",
        }) or nil
end

function Tabs.SetInteractionsContext(view)
    view.interactionsRevision = tonumber(
        ClientState.conversationDiaryRevision
    ) or 0
end

function Tabs.LayoutInteractions(view)
    local pad = Layout.Pixels(12, view.uiScale)
    local height = Layout.Pixels(26, view.uiScale)
    local width = Layout.Pixels(70, view.uiScale)
    if view.clearInteractionsButton then
        Layout.SetBounds(
            view.clearInteractionsButton,
            view.width - pad - width,
            pad,
            width,
            height
        )
    end
end

local function renderEstablishedRelationship(view, y, pad, lineHeight, color, muted, established, current)
    local SocialBonds = PsychopatzCore
        and (PsychopatzCore.SocialBonds or (PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds))
        or nil
    local bond = type(current) == "table" and type(current.bond) == "table" and current.bond or nil
    local badge, desc = nil, nil
    if bond and SocialBonds and type(SocialBonds.FormatBadge) == "function" then
        badge, desc = SocialBonds.FormatBadge(bond, current)
    end
    if not established and (not badge or badge == "") then return y end

    view:drawText(translated(
        "UI_PNC_EstablishedRelationship",
        "ESTABLISHED BOND"
    ), pad, y, muted.r, muted.g, muted.b, muted.a, UIFont.Small)
    y = y + lineHeight + 4
    local label = (badge and badge ~= "") and relationshipLabel(string.lower(badge))
        or relationshipLabel(established and established.kind or "bond")
    local lr, lg, lb = color.r, color.g, color.b
    if desc then
        if desc.isEstranged or desc.bondClass == "enmity" then lr, lg, lb = 0.96, 0.38, 0.38
        elseif desc.bondClass == "lover" then lr, lg, lb = 0.98, 0.56, 0.78
        elseif desc.bondClass == "family" then lr, lg, lb = 0.42, 0.88, 0.96
        elseif desc.bondClass == "friend" then lr, lg, lb = 0.42, 0.92, 0.56 end
    end
    view:drawText(label, pad, y, lr, lg, lb, 1, UIFont.Small)
    y = y + lineHeight
    if established then
        view:drawText(translated(
            "UI_PNC_KnownBeforeOutbreak",
            "Known since before the outbreak - Lifelong familiarity"
        ), pad + Layout.Pixels(10, view.uiScale), y,
            muted.r, muted.g, muted.b, muted.a, UIFont.Small)
        y = y + lineHeight
    elseif bond and bond.source then
        local src = string.gsub(tostring(bond.source), "_", " ")
        view:drawText("Origin: " .. relationshipLabel(src),
            pad + Layout.Pixels(10, view.uiScale), y,
            muted.r, muted.g, muted.b, muted.a, UIFont.Small)
        y = y + lineHeight
    end
    return y + Layout.Pixels(10, view.uiScale)
end

local function renderCurrentRelationship(view, y, pad, lineHeight, color, muted, current)
    if not current then return y end
    local attitude = Graph and Graph.ResolveAttitude
        and Graph.ResolveAttitude(current.approval, current.respect)
        or current.state or "indifferent"
    view:drawText(translated(
        "UI_PNC_CurrentRelationship",
        "CURRENT RELATION"
    ), pad, y, muted.r, muted.g, muted.b, muted.a, UIFont.Small)
    y = y + lineHeight + 4
    view:drawText(relationshipLabel(attitude), pad, y,
        color.r, color.g, color.b, color.a, UIFont.Small)
    y = y + lineHeight
    view:drawText(
        translated("UI_PNC_RelationshipApproval", "Approval")
            .. " " .. signed(current.approval)
            .. "   "
            .. translated("UI_PNC_RelationshipRespect", "Respect")
            .. " " .. signed(current.respect),
        pad + Layout.Pixels(10, view.uiScale), y,
        muted.r, muted.g, muted.b, muted.a, UIFont.Small
    )
    y = y + lineHeight
    view:drawText(
        translated("UI_PNC_RelationshipFamiliarity", "Familiarity")
            .. " " .. signed(current.familiarity),
        pad + Layout.Pixels(10, view.uiScale), y,
        muted.r, muted.g, muted.b, muted.a, UIFont.Small
    )
    return y + lineHeight + Layout.Pixels(12, view.uiScale)
end

local function renderKeyMemories(view, y, pad, lineHeight, width, color, muted, current)
    local memories = type(current) == "table" and type(current.memories) == "table" and current.memories or nil
    if not memories or #memories == 0 then return y end
    view:drawText(translated("UI_PNC_KeyMemories", "KEY MEMORIES"),
        pad, y, muted.r, muted.g, muted.b, muted.a, UIFont.Small)
    y = y + lineHeight + 4
    local limit = math.min(8, #memories)
    for i = 1, limit do
        local m = memories[i]
        local app = tonumber(m.approvalEffect) or 0
        local resp = tonumber(m.respectEffect) or 0
        local tag = m.permanent == true and "Anchor"
            or relationshipLabel(tostring(m.sourceMode or "experienced"))
        local impact = ""
        if app ~= 0 or resp ~= 0 then
            impact = " (" .. signed(app) .. " App / " .. signed(resp) .. " Resp)"
        end
        local line = tostring(m.label or m.type or "Memory") .. " [" .. tag .. "]" .. impact
        local r, g, b = color.r, color.g, color.b
        if app > 0 or resp > 0 then r, g, b = 0.42, 0.90, 0.60
        elseif app < 0 or resp < 0 then r, g, b = 0.94, 0.44, 0.42 end
        view:drawText(Layout.Ellipsize(line, UIFont.Small, width),
            pad + Layout.Pixels(10, view.uiScale), y, r, g, b, 1, UIFont.Small)
        y = y + lineHeight
    end
    return y + Layout.Pixels(10, view.uiScale)
end

local function renderSocialCircle(view, y, pad, lineHeight, width, color, muted, current)
    local circle = type(current) == "table" and type(current.socialCircle) == "table" and current.socialCircle or nil
    if not circle or #circle == 0 then return y end
    view:drawText(translated("UI_PNC_SocialCircle", "SOCIAL CIRCLE"),
        pad, y, muted.r, muted.g, muted.b, muted.a, UIFont.Small)
    y = y + lineHeight + 4
    local limit = math.min(8, #circle)
    for i = 1, limit do
        local row = circle[i]
        local roleTag = (row.bondBadge and row.bondBadge ~= "") and relationshipLabel(string.lower(row.bondBadge))
            or "Acquaintance"
        local status = row.deceased == true and " (Deceased)" or (" - " .. relationshipLabel(row.attitude or "neutral"))
        local line = tostring(row.name or row.targetID) .. " : " .. roleTag .. status
        local r, g, b = color.r, color.g, color.b
        local cls = type(row.bond) == "table" and tostring(row.bond.class or "") or ""
        if cls == "family" then r, g, b = 0.42, 0.88, 0.96
        elseif cls == "lover" then r, g, b = 0.98, 0.56, 0.78
        elseif cls == "enmity" then r, g, b = 0.96, 0.38, 0.38
        elseif cls == "friend" then r, g, b = 0.42, 0.92, 0.56 end
        view:drawText(Layout.Ellipsize(line, UIFont.Small, width),
            pad + Layout.Pixels(10, view.uiScale), y, r, g, b, 1, UIFont.Small)
        y = y + lineHeight
    end
    return y + Layout.Pixels(10, view.uiScale)
end

local function renderEmptyInteractions(view, y, pad, lineHeight, color, muted)
    view:drawText(translated(
        "UI_PNC_NoPlayerInteractions",
        "NO RECENT CONVERSATION ENTRIES"
    ), pad, y,
        muted.r, muted.g, muted.b, muted.a, UIFont.Small)
    y = y + lineHeight + 2
    view:drawText(translated(
        "UI_PNC_InteractionHistoryHint",
        "Talk, share road news, give gifts, or resolve tensions to build history."
    ),
        pad + Layout.Pixels(10, view.uiScale), y, color.r, color.g, color.b, color.a, UIFont.Small)
    return y + lineHeight + pad
end

local function renderInteractionEntries(view, y, entries, pad, lineHeight, width, color, muted)
    view:drawText(translated(
        "UI_PNC_PlayerNPCInteractions",
        "PLAYER / NPC INTERACTIONS"
    ), pad, y,
        muted.r, muted.g, muted.b, muted.a, UIFont.Small)
    y = y + lineHeight + 4
    for index = #entries, 1, -1 do
        local entry = entries[index] or {}
        local delta = entry.delta or {}
        local deltaText = table.concat({
            "Approval " .. signed(delta.approval),
            "Respect " .. signed(delta.respect),
            "Familiarity " .. signed(delta.familiarity),
        }, "   ")
        local deltaPositive = (tonumber(delta.approval) or 0)
            + (tonumber(delta.respect) or 0)
            + (tonumber(delta.familiarity) or 0) >= 0
        local title = interactionLabel(entry)
        if entry.kind ~= "llm_social_reaction" and entry.choiceID then
            title = title .. "  " .. tostring(entry.choiceID)
        end
        view:drawRect(pad, y - 3, width, 1, 0.55, 0.45, 0.45, 0.45)
        view:drawText(title, pad, y,
            color.r, color.g, color.b, color.a, UIFont.Small)
        y = y + lineHeight
        if entry.playerText then
            view:drawText(
                Layout.Ellipsize("YOU: " .. text(entry.playerText), UIFont.Small, width),
                pad + Layout.Pixels(10, view.uiScale), y,
                0.35, 0.92, 0.72, 1, UIFont.Small
            )
            y = y + lineHeight
        end
        if entry.npcText then
            view:drawText(
                Layout.Ellipsize("NPC: " .. text(entry.npcText), UIFont.Small, width),
                pad + Layout.Pixels(10, view.uiScale), y,
                color.r, color.g, color.b, color.a, UIFont.Small
            )
            y = y + lineHeight
        end
        if entry.itemSummary then
            view:drawText(
                Layout.Ellipsize("Items: " .. text(entry.itemSummary), UIFont.Small, width),
                pad + Layout.Pixels(10, view.uiScale), y,
                muted.r, muted.g, muted.b, muted.a, UIFont.Small
            )
            y = y + lineHeight
        end
        view:drawText(
            Layout.Ellipsize("Reputation: " .. deltaText, UIFont.Small, width),
            pad + Layout.Pixels(10, view.uiScale), y,
            deltaPositive and 0.42 or 0.92,
            deltaPositive and 0.88 or 0.42,
            deltaPositive and 0.58 or 0.42,
            1, UIFont.Small
        )
        y = y + lineHeight + 8
    end
    return y + pad
end

function Tabs.RenderInteractions(view, _, _, topY)
    local entries = Diary.Get(view.npcId)
    local pad = Layout.Pixels(12, view.uiScale)
    local lineHeight = Layout.Pixels(18, view.uiScale)
    local width = math.max(100, view.width - pad * 2)
    local color = Theme.colors.text
    local muted = Theme.colors.textMuted
    local y = topY + Layout.Pixels(6, view.uiScale)
    local current = ClientState.conversationRelationships
        and ClientState.conversationRelationships[tostring(view.npcId)]
        or Relationship and Relationship.GetPresentation
        and Relationship.GetPresentation(view.npcId) or nil
    local established = view.snapshot and view.snapshot.startingRelationship
        or view.payload and view.payload.startingRelationship
    y = renderEstablishedRelationship(view, y, pad, lineHeight, color, muted, established, current)
    y = renderCurrentRelationship(view, y, pad, lineHeight, color, muted, current)
    y = renderKeyMemories(view, y, pad, lineHeight, width, color, muted, current)
    y = renderSocialCircle(view, y, pad, lineHeight, width, color, muted, current)
    if #entries == 0 then
        return renderEmptyInteractions(view, y, pad, lineHeight, color, muted)
    end
    return renderInteractionEntries(view, y, entries, pad, lineHeight, width, color, muted)
end

return Tabs
