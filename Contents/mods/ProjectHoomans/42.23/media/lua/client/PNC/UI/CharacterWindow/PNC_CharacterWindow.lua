-- ProjectHoomans Character Window entry point backed by PsychopatzCore.CharacterWindow.
-- All 7 live PH tabs, data/request hooks, and refresh signatures are registered
-- onto Core's single CharacterWindow shell by PNC_CoreActorUIBridge (zero
-- duplicate ISPanel/ISTabPanel window stack).

require "PNC/Knowledge/PNC_NPCIdentityPresentation"

PNC = PNC or {}
PNC.CharacterWindow = PNC.CharacterWindow or {}

local CharacterWindow = PNC.CharacterWindow

local function resolveCoreWindow()
    local cw = PsychopatzCore and PsychopatzCore.CharacterWindow or nil
    if not cw then
        local ok, loaded = pcall(require, "PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow")
        if ok and type(loaded) == "table" then cw = loaded end
    end
    local bridge = PNC.CoreActorUIBridge
    if not bridge then
        local okB, loadedB = pcall(require, "PNC/Integrations/PNC_CoreActorUIBridge")
        if okB and type(loadedB) == "table" then bridge = loadedB end
    end
    if bridge and type(bridge.Install) == "function" and not bridge._installed then
        bridge.Install()
    end
    return cw
end

function CharacterWindow.Reset()
    local cw = resolveCoreWindow()
    if cw and type(cw.Reset) == "function" then
        cw.Reset()
    end
    CharacterWindow.instance = nil
end

function CharacterWindow.Toggle(npcId)
    local cw = resolveCoreWindow()
    if not cw or type(cw.Open) ~= "function" then return nil end
    local win = cw.Open(npcId)
    CharacterWindow.instance = win
    return win
end

function CharacterWindow.OpenDossier(npcId)
    local cw = resolveCoreWindow()
    if not cw or type(cw.Open) ~= "function" then return nil end
    local win = cw.Open(npcId, "Dossier")
    CharacterWindow.instance = win
    return win
end

function CharacterWindow.ReceiveKnowledgeSnapshot(snapshot)
    local cw = resolveCoreWindow()
    local window = (cw and cw.instance) or CharacterWindow.instance
    local activeID = window and (window.actorID or window.npcId) or nil
    if window and snapshot and tostring(snapshot.npcID) == tostring(activeID) then
        if type(window.refreshViews) == "function" then window:refreshViews() end
    end
end

function CharacterWindow.ReceiveDebugProfile(requestID, snapshot)
    local cw = resolveCoreWindow()
    local window = (cw and cw.instance) or CharacterWindow.instance
    local view = window and window.tabViews and window.tabViews.Dossier
    if not view or view.debugProfileRequest ~= requestID then return end
    local viewID = view.npcId or view.actorID
    if snapshot and tostring(snapshot.npcID) ~= tostring(viewID) then return end
    view.debugProfilePending = false
    view.debugProfileSnapshot = snapshot
end

return CharacterWindow
