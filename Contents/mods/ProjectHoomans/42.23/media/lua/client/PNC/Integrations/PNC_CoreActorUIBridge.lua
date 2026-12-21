-- Project Hoomans adopter bridge into PsychopatzCore's unified Actor UI shells:
--  1. Overrides Core's 4 disclaimer stubs (Skills, Health, Protection, Temperature)
--     in PsychopatzCore.CharacterWindow with PH's live tab implementations.
--  2. Registers PH data/roster providers into CharacterWindow & ActorDebugClient.
--  3. Registers PH domain actions into ActorMonitorUI & RelationshipDebugUI.
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

PNC = PNC or {}
PNC.CoreActorUIBridge = PNC.CoreActorUIBridge or {}

local Bridge = PNC.CoreActorUIBridge

local function canDebug()
    return PNC and PNC.Client and type(PNC.Client.CanUseDebug) == "function"
        and PNC.Client.CanUseDebug() == true
end

local function makePHTabAdapter(id, labelKey, label, order)
    return {
        id = id,
        labelKey = labelKey,
        label = label,
        order = order,
        isPlaceholder = false,
        requiresMod = nil,
        create = function(view)
            local tabs = PNC and PNC.CharacterWindowTabs or nil
            local hook = tabs and tabs["Create" .. id .. "Children"] or nil
            if type(hook) == "function" then hook(view) end
        end,
        setContext = function(view, context)
            local tabs = PNC and PNC.CharacterWindowTabs or nil
            local hook = tabs and tabs["Set" .. id .. "Context"] or nil
            local state = PNC and PNC.Network and PNC.Network.ClientState or nil
            local npcId = view and (view.actorID or view.npcId) or nil
            local snapshot = (context and context.snapshot)
                or (state and state.snapshots and npcId and state.snapshots[npcId]) or {}
            local payload = (context and context.payload)
                or (state and state.characterPayloads and npcId and state.characterPayloads[npcId]) or {}
            view.npcId = npcId
            view.snapshot = snapshot
            view.payload = payload
            if type(hook) == "function" then hook(view, snapshot, payload) end
        end,
        layout = function(view)
            local tabs = PNC and PNC.CharacterWindowTabs or nil
            local hook = tabs and tabs["Layout" .. id] or nil
            if type(hook) == "function" then hook(view) end
        end,
        render = function(view, context, topY)
            local tabs = PNC and PNC.CharacterWindowTabs or nil
            local hook = tabs and tabs["Render" .. id] or nil
            if type(hook) ~= "function" then return topY end
            return hook(view, view.snapshot or (context and context.snapshot) or {},
                view.payload or (context and context.payload) or {}, topY)
        end,
        onMouseMove = function(view, x, y)
            local tabs = PNC and PNC.CharacterWindowTabs or nil
            local hook = tabs and tabs["On" .. id .. "MouseMove"] or nil
            if type(hook) == "function" then hook(view, x, y) end
        end,
        onMouseMoveOutside = function(view)
            local tabs = PNC and PNC.CharacterWindowTabs or nil
            local hook = tabs and tabs["On" .. id .. "MouseMoveOutside"] or nil
            if type(hook) == "function" then hook(view) end
        end,
        onRightMouseUp = function(view, x, y)
            local tabs = PNC and PNC.CharacterWindowTabs or nil
            local hook = tabs and tabs["On" .. id .. "RightMouseUp"] or nil
            if type(hook) == "function" then return hook(view, x, y) == true end
            return false
        end,
    }
end

function Bridge.Install()
    if Bridge._installed then return true end
    local core = PsychopatzCore
    if not core then return false end

    local cw = core.CharacterWindow
    if not cw then
        local ok, loaded = pcall(require, "PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow")
        if ok then cw = loaded end
    end
    if cw and type(cw.RegisterTab) == "function" then
        -- Replace Core's 4 PH-required disclaimer stubs with live PH implementations
        cw.RegisterTab(makePHTabAdapter("Skills", "UI_PNC_Character_Tab_Skills", "Skills", 40))
        cw.RegisterTab(makePHTabAdapter("Health", "UI_PNC_Character_Tab_Health", "Health", 50))
        cw.RegisterTab(makePHTabAdapter("Protection", "UI_PNC_Character_Tab_Protection", "Protection", 60))
        cw.RegisterTab(makePHTabAdapter("Temperature", "UI_PNC_Character_Tab_Temperature", "Temperature", 70))

        if type(cw.RegisterDataProvider) == "function" then
            cw.RegisterDataProvider("ProjectHoomans", function(actorID)
                local state = PNC and PNC.Network and PNC.Network.ClientState or nil
                local snapshot = state and state.snapshots and state.snapshots[actorID] or nil
                local payload = state and state.characterPayloads and state.characterPayloads[actorID] or nil
                local knowledge = state and state.npcKnowledge and state.npcKnowledge[actorID] or nil
                local idPres = PNC and PNC.NPCIdentityPresentation or nil
                local name = (idPres and type(idPres.GetName) == "function") and idPres.GetName(actorID) or nil
                local archetype = (idPres and type(idPres.GetArchetype) == "function") and idPres.GetArchetype(actorID) or nil
                return {
                    displayName = name,
                    role = archetype,
                    snapshot = snapshot,
                    payload = payload,
                    knowledge = knowledge,
                    presenceState = snapshot and tostring(snapshot.presenceState or "live") or nil,
                }
            end)
        end
    end

    local debugClient = core.ActorDebugClient
    if not debugClient then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActorDebugClient")
        if ok then debugClient = loaded end
    end
    if debugClient and type(debugClient.RegisterRosterProvider) == "function" then
        debugClient.RegisterRosterProvider("ProjectHoomans", function()
            local state = PNC and PNC.Network and PNC.Network.ClientState or nil
            local roster = state and state.debugRoster or nil
            if type(roster) ~= "table" then return {} end
            local out = {}
            for i = 1, #roster do
                local item = roster[i]
                if type(item) == "table" and item.id and item.deathMarker ~= true then
                    out[#out + 1] = {
                        id = tostring(item.id),
                        name = tostring(item.name or item.displayName or item.id),
                        role = tostring(item.tacticalClass or item.archetype or ""),
                        provider = "ProjectHoomans",
                        presenceState = tostring(item.bodyState or "live"),
                        approval = tonumber(item.approval) or 0,
                        respect = tonumber(item.respect) or 0,
                        hostilityCount = tonumber(item.hostilityCount) or 0,
                    }
                end
            end
            return out
        end)
    end

    local mui = core.ActorMonitorUI
    if not mui then
        local ok, loaded = pcall(require, "PsychopatzCore/UI/ActorMonitor/PsychopatzActorMonitorWindow")
        if ok then mui = loaded end
    end
    if mui and type(mui.RegisterAction) == "function" then
        mui.RegisterAction({
            id = "pnc.fullMonitor",
            title = "PH Monitor",
            order = 10,
            action = function()
                if PNC.NPCMonitor and type(PNC.NPCMonitor.Toggle) == "function" then
                    PNC.NPCMonitor.Toggle()
                end
            end,
        })
        mui.RegisterAction({
            id = "pnc.forceLive",
            title = "Force Live",
            order = 20,
            action = function(item)
                if item and canDebug() and PNC.Client and PNC.Client.SendDebug then
                    PNC.Client.SendDebug("force_live", { id = item.id })
                end
            end,
        })
        mui.RegisterAction({
            id = "pnc.forceAbstract",
            title = "Force Abstract",
            order = 25,
            action = function(item)
                if item and canDebug() and PNC.Client and PNC.Client.SendDebug then
                    PNC.Client.SendDebug("force_abstract", { id = item.id })
                end
            end,
        })
        mui.RegisterAction({
            id = "pnc.heal",
            title = "Heal",
            order = 30,
            variant = "success",
            action = function(item)
                if item and canDebug() and PNC.Client and PNC.Client.SendDebug then
                    PNC.Client.SendDebug("heal", { id = item.id })
                end
            end,
        })
    end

    local rui = core.RelationshipDebugUI
    if not rui then
        local ok, loaded = pcall(require, "PsychopatzCore/UI/Relationships/PsychopatzRelationshipDebugWindow")
        if ok then rui = loaded end
    end
    if rui and type(rui.RegisterAction) == "function" then
        rui.RegisterAction({
            id = "pnc.openRelLab",
            title = "PH Graph Lab",
            order = 10,
            action = function(actorID)
                if PNC.RelationshipDebugUI and type(PNC.RelationshipDebugUI.Open) == "function" then
                    PNC.RelationshipDebugUI.Open(actorID)
                end
            end,
        })
    end

    -- Wire DynamicTrading SquadStage "Talk" button into PH's live-NPC Talk
    -- pipeline whenever the selected member is materialized in-world.
    local dtConvo = DTCommon and DTCommon.TraderConversation or nil
    if dtConvo and type(dtConvo.SetExternalTalkMemberHandler) == "function" then
        dtConvo.SetExternalTalkMemberHandler(function(targetActorID)
            local sync = PNC and PNC.ClientPresenceSync or nil
            local body = sync and sync.BodyByID and sync.BodyByID[tostring(targetActorID or "")] or nil
            if not body then return false end
            local player = (getSpecificPlayer and getSpecificPlayer(0)) or (getPlayer and getPlayer()) or nil
            if PNC.Conversation and type(PNC.Conversation.Open) == "function" then
                local view = PNC.Conversation.Open({ id = tostring(targetActorID), zombie = body }, player)
                return view ~= nil
            end
            return false
        end)
    end

    Bridge._installed = true
    return true
end

Bridge.Install()

return Bridge
