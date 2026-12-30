-- Project Hoomans adopter bridge into PsychopatzCore's unified Actor UI shells:
--  1. Registers all 7 live PH CharacterWindow tabs (Info, Dossier, Interactions,
--     Skills, Health, Protection, Temperature) onto PsychopatzCore.CharacterWindow,
--     falling back seamlessly to Core defaults for non-PH abstract actors.
--  2. Registers PH data, actor-request, signature, and roster providers.
--  3. Registers PH domain actions into ActorMonitorUI & RelationshipDebugUI.
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

PNC = PNC or {}
PNC.CoreActorUIBridge = PNC.CoreActorUIBridge or {}

local Bridge = PNC.CoreActorUIBridge

local function canDebug()
    return PNC and PNC.Client and type(PNC.Client.CanUseDebug) == "function"
        and PNC.Client.CanUseDebug() == true
end

local function isPHActorContext(actorID, context)
    local id = tostring(actorID or "")
    if id == "" then return false end
    local state = PNC and PNC.Network and PNC.Network.ClientState or nil
    if state then
        if (state.snapshots and state.snapshots[id] ~= nil)
            or (state.characterPayloads and state.characterPayloads[id] ~= nil)
            or (state.npcKnowledge and state.npcKnowledge[id] ~= nil)
            or (state.conversationRelationships and state.conversationRelationships[id] ~= nil)
        then
            return true
        end
    end
    local sync = PNC and PNC.ClientPresenceSync or nil
    if sync and sync.BodyByID and sync.BodyByID[id] ~= nil then return true end
    local diary = PNC and PNC.Conversation and PNC.Conversation.Diary or nil
    if diary and type(diary.Get) == "function" and #(diary.Get(id) or {}) > 0 then
        return true
    end
    if type(context) == "table" then
        if context.snapshot ~= nil or context.payload ~= nil then return true end
        if context.dossierRows ~= nil or context.dossierSections ~= nil
            or context.socialState ~= nil or context.isCoreAbstract == true
        then
            return false
        end
    end
    return true
end

local function setTabControlsVisible(view, visible)
    if type(view) ~= "table" then return end
    if view.refreshDossierButton and view.refreshDossierButton.setVisible then
        view.refreshDossierButton:setVisible(visible)
    end
    if view.fullProfileButton and view.fullProfileButton.setVisible and not visible then
        view.fullProfileButton:setVisible(false)
    end
    if view.clearInteractionsButton and view.clearInteractionsButton.setVisible then
        view.clearInteractionsButton:setVisible(visible)
    end
end

local function makePHTabAdapter(id, labelKey, label, order, coreFallback)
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
            local state = PNC and PNC.Network and PNC.Network.ClientState or nil
            local npcId = view and (view.actorID or view.npcId) or nil
            local usePH = (not coreFallback) or isPHActorContext(npcId, context)
            view._usePHTab = usePH
            setTabControlsVisible(view, usePH)
            if not usePH then
                if coreFallback and type(coreFallback.setContext) == "function" then
                    coreFallback.setContext(view, context)
                end
                return
            end
            local tabs = PNC and PNC.CharacterWindowTabs or nil
            local hook = tabs and tabs["Set" .. id .. "Context"] or nil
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
            if coreFallback and view._usePHTab == false then
                if type(coreFallback.layout) == "function" then coreFallback.layout(view) end
                return
            end
            local tabs = PNC and PNC.CharacterWindowTabs or nil
            local hook = tabs and tabs["Layout" .. id] or nil
            if type(hook) == "function" then hook(view) end
        end,
        render = function(view, context, topY)
            if coreFallback and view._usePHTab == false then
                if type(coreFallback.render) == "function" then
                    return coreFallback.render(view, context, topY)
                end
                return topY
            end
            local tabs = PNC and PNC.CharacterWindowTabs or nil
            local hook = tabs and tabs["Render" .. id] or nil
            if type(hook) ~= "function" then
                if coreFallback and type(coreFallback.render) == "function" then
                    return coreFallback.render(view, context, topY)
                end
                return topY
            end
            return hook(view, view.snapshot or (context and context.snapshot) or {},
                view.payload or (context and context.payload) or {}, topY)
        end,
        onMouseMove = function(view, x, y)
            if coreFallback and view._usePHTab == false then return end
            local tabs = PNC and PNC.CharacterWindowTabs or nil
            local hook = tabs and tabs["On" .. id .. "MouseMove"] or nil
            if type(hook) == "function" then hook(view, x, y) end
        end,
        onMouseMoveOutside = function(view)
            if coreFallback and view._usePHTab == false then return end
            local tabs = PNC and PNC.CharacterWindowTabs or nil
            local hook = tabs and tabs["On" .. id .. "MouseMoveOutside"] or nil
            if type(hook) == "function" then hook(view) end
        end,
        onRightMouseUp = function(view, x, y)
            if coreFallback and view._usePHTab == false then return false end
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
        local coreInfo = cw.GetTab and cw.GetTab("Info") or nil
        local coreDossier = cw.GetTab and cw.GetTab("Dossier") or nil
        local coreInteractions = cw.GetTab and cw.GetTab("Interactions") or nil

        cw.RegisterTab(makePHTabAdapter("Info", "UI_PNC_Character_Tab_Info", "Info", 10, coreInfo))
        cw.RegisterTab(makePHTabAdapter("Dossier", "UI_PNC_Character_Tab_Profile", "Profile", 20, coreDossier))
        cw.RegisterTab(makePHTabAdapter("Interactions", "UI_PNC_Character_Tab_Interactions", "Interactions", 30, coreInteractions))
        cw.RegisterTab(makePHTabAdapter("Skills", "UI_PNC_Character_Tab_Skills", "Skills", 40))
        cw.RegisterTab(makePHTabAdapter("Health", "UI_PNC_Character_Tab_Health", "Health", 50))
        cw.RegisterTab(makePHTabAdapter("Protection", "UI_PNC_Character_Tab_Protection", "Protection", 60))
        cw.RegisterTab(makePHTabAdapter("Temperature", "UI_PNC_Character_Tab_Temperature", "Temperature", 70))

        if type(cw.RegisterDataProvider) == "function" then
            cw.RegisterDataProvider("ProjectHoomans", function(actorID, seed)
                if not isPHActorContext(actorID, seed) then return nil end
                local state = PNC and PNC.Network and PNC.Network.ClientState or nil
                local snapshot = state and state.snapshots and state.snapshots[actorID] or nil
                local payload = state and state.characterPayloads and state.characterPayloads[actorID] or nil
                local knowledge = state and state.npcKnowledge and state.npcKnowledge[actorID] or nil
                local idPres = PNC and PNC.NPCIdentityPresentation or nil
                local name = (idPres and type(idPres.GetName) == "function") and idPres.GetName(actorID) or nil
                local archetype = (idPres and type(idPres.GetArchetype) == "function") and idPres.GetArchetype(actorID) or nil
                local windowTitle = (name and archetype)
                    and (tostring(name) .. " - " .. tostring(archetype)) or nil
                return {
                    displayName = name,
                    role = archetype,
                    windowTitle = windowTitle,
                    snapshot = snapshot,
                    payload = payload,
                    knowledge = knowledge,
                    presenceState = snapshot and tostring(snapshot.presenceState or "live") or nil,
                }
            end)
        end

        if type(cw.RegisterActorHook) == "function" then
            cw.RegisterActorHook("ProjectHoomans", function(actorID, context)
                if not actorID or actorID == "" or not isPHActorContext(actorID, context) then return end
                local client = PNC and PNC.Client or nil
                if not client then return end
                if type(client.RequestCharacterPayload) == "function" then
                    client.RequestCharacterPayload(actorID)
                end
                if type(client.RequestNPCKnowledge) == "function" then
                    client.RequestNPCKnowledge(actorID)
                end
                if type(client.RequestConversationRelationship) == "function" then
                    client.RequestConversationRelationship(actorID)
                end
            end)
        end

        if type(cw.RegisterSignatureProvider) == "function" then
            cw.RegisterSignatureProvider("ProjectHoomans", function(actorID, context)
                if not actorID or actorID == "" or not isPHActorContext(actorID, context) then return nil end
                local state = PNC and PNC.Network and PNC.Network.ClientState or nil
                if not state then return nil end
                local snapshot = state.snapshots and state.snapshots[actorID] or nil
                local payload = state.characterPayloads and state.characterPayloads[actorID] or nil
                local shared = PNC and PNC.CharacterWindowShared or nil
                return table.concat({
                    tostring(snapshot and snapshot.presenceRevision or 0),
                    (shared and type(shared.BuildActivitySignature) == "function")
                        and shared.BuildActivitySignature(snapshot, payload) or "",
                    tostring(snapshot and snapshot.inventorySummary and snapshot.inventorySummary.revision or 0),
                    tostring(payload and payload.revision or 0),
                    tostring(payload and payload.inventory and payload.inventory.revision or 0),
                    tostring(state.npcKnowledge and state.npcKnowledge[actorID]
                        and state.npcKnowledge[actorID].revision or 0),
                    tostring(state.conversationRelationships and state.conversationRelationships[actorID]
                        and state.conversationRelationships[actorID].revision or 0),
                    tostring(state.conversationDiaryRevision or 0),
                }, ":")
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
            id = "pnc.fullMonitor", title = "PH Monitor", order = 10,
            action = function()
                if PNC.NPCMonitor and type(PNC.NPCMonitor.Toggle) == "function" then
                    PNC.NPCMonitor.Toggle()
                end
            end,
        })
        mui.RegisterAction({
            id = "pnc.forceLive", title = "Force Live", order = 20,
            action = function(item)
                if item and canDebug() and PNC.Client and PNC.Client.SendDebug then
                    PNC.Client.SendDebug("force_live", { id = item.id })
                end
            end,
        })
        mui.RegisterAction({
            id = "pnc.forceAbstract", title = "Force Abstract", order = 25,
            action = function(item)
                if item and canDebug() and PNC.Client and PNC.Client.SendDebug then
                    PNC.Client.SendDebug("force_abstract", { id = item.id })
                end
            end,
        })
        mui.RegisterAction({
            id = "pnc.heal", title = "Heal", order = 30, variant = "success",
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
            id = "pnc.openRelLab", title = "PH Graph Lab", order = 10,
            action = function(actorID)
                if PNC.RelationshipDebugUI and type(PNC.RelationshipDebugUI.Open) == "function" then
                    PNC.RelationshipDebugUI.Open(actorID)
                end
            end,
        })
    end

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
