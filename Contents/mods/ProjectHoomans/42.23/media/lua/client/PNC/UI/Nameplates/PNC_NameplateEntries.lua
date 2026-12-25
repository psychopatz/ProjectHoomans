PNC = PNC or {}
PNC.NameplateEntries = PNC.NameplateEntries or {}

require "PNC/Knowledge/PNC_NPCIdentityPresentation"
require "PNC/UI/Nameplates/PNC_NameplateSpeech"
require "PNC/UI/Nameplates/PNC_NameplateScopes"
require "PNC/UI/Nameplates/PNC_NameplateToolFeedback"
require "PNC/UI/Nameplates/PNC_NameplateEntries_Debug"
do -- [folded from PNC_NameplateEntries_Metrics]
local Entries = PNC.NameplateEntries
local Debug = PNC.NameplateDebug
local Presentation = PNC.NameplatePresentation
local Identity = PNC.NPCIdentityPresentation
local Speech = PNC.NameplateSpeech
local Scopes = PNC.NameplateScopes
local ToolFeedback = PNC.NameplateToolFeedback
local nameplateFont = Entries._NameplateFont
local factionDebugLines = Entries.BuildFactionDebugLines
local communityDebugLines = Entries.BuildCommunityDebugLines

local function buildDebugTexts(snapshot, zombie, settings, showDebug)
    local debugText = showDebug
        and Debug.BuildText(snapshot, zombie ~= nil, settings) or ""
    if showDebug and settings.debugShowAnimation ~= false then
        local animationText = Debug.AnimationText(zombie, snapshot)
        debugText = debugText ~= "" and (debugText .. " | " .. animationText) or animationText
    end
    local animationDebugText = settings
        and settings.showAnimationDebug == true
        and Debug.AnimationTrackText(zombie)
        or ""
    local sceneDebugText = ""
    local sceneTrackDebugText = ""
    if settings
        and settings.showAnimationSceneDebug == true
        and Debug.AnimationSceneText
    then
        sceneDebugText, sceneTrackDebugText =
            Debug.AnimationSceneText(zombie, snapshot)
    end
    local infectionDebugText = showDebug
        and Debug.InfectionText(snapshot, settings) or ""
    return debugText, animationDebugText, sceneDebugText, sceneTrackDebugText, infectionDebugText
end

local function buildFeedbackTexts(snapshot, speech)
    local actionText, actionColor = Presentation.ActionStatus(snapshot)
    local recoveryText, recoveryColor, recoveryActive =
        Presentation.RecoveryStatus(snapshot)
    speech = speech or (Speech and Speech.Get(snapshot and snapshot.id) or nil)
    local speechText = Speech and Speech.GetDisplayText(speech) or ""
    local toolFeedback = ToolFeedback and ToolFeedback.Get
        and ToolFeedback.Get(snapshot and snapshot.id) or nil
    local toolFeedbackText = ToolFeedback and ToolFeedback.GetDisplayText
        and ToolFeedback.GetDisplayText(toolFeedback) or ""
    return actionText, actionColor, recoveryText, recoveryColor, recoveryActive, speechText, toolFeedback, toolFeedbackText
end

local function populateFactionDebug(entry, snapshot, settings)
    local factionLine1
    local factionLine2
    local factionLine3
    local relationshipDebugLine
    local relationshipChangeLine
    local communityDebugLine1
    local communityDebugLine2
    factionLine1,
    factionLine2,
    factionLine3,
    relationshipDebugLine,
    relationshipChangeLine,
    entry.factionDebugTone,
    entry.relationshipDebugTone,
    entry.relationshipChangeTone =
        factionDebugLines(snapshot, settings)
    communityDebugLine1,
    communityDebugLine2,
    entry.communityDebugTone =
        communityDebugLines(snapshot, settings)
    return factionLine1, factionLine2, factionLine3, relationshipDebugLine, relationshipChangeLine, communityDebugLine1, communityDebugLine2
end

local function cachePrimaryMetrics(entry, nameFont, fonts, name, debugText, animationDebugText, sceneDebugText, sceneTrackDebugText, infectionDebugText, actionText, recoveryText)
    Presentation.CacheTextMetric(entry, "name", name, nameFont)
    Presentation.CacheTextMetric(entry, "debugText", debugText, fonts.debug)
    Presentation.CacheTextMetric(
        entry,
        "animationDebugText",
        animationDebugText,
        fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "sceneDebugText",
        sceneDebugText,
        fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "sceneTrackDebugText",
        sceneTrackDebugText,
        fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "infectionDebugText",
        infectionDebugText,
        fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "actionText",
        actionText,
        fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "recoveryText",
        recoveryText,
        fonts.debug
    )
end

local function cacheSecondaryMetrics(entry, fonts, speechText, toolFeedbackText, factionLine1, factionLine2, factionLine3, relationshipDebugLine, relationshipChangeLine, communityDebugLine1, communityDebugLine2)
    Presentation.CacheTextMetric(
        entry,
        "speechText",
        speechText,
        fonts.speech or fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "toolFeedbackText",
        toolFeedbackText,
        fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "factionDebugLine1",
        factionLine1,
        fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "factionDebugLine2",
        factionLine2,
        fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "factionDebugLine3",
        factionLine3,
        fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "relationshipDebugLine",
        relationshipDebugLine,
        fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "relationshipChangeLine",
        relationshipChangeLine,
        fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "communityDebugLine1",
        communityDebugLine1,
        fonts.debug
    )
    Presentation.CacheTextMetric(
        entry,
        "communityDebugLine2",
        communityDebugLine2,
        fonts.debug
    )
end

local function cacheMetrics(entry, snapshot, zombie, settings, speech, scopes)
    local fonts = Presentation.Fonts
    local nameFont = nameplateFont()
    local showNameplateDebug = settings and (
        settings.showNameplateDebug == true
            or settings.showAIDebug == true
    )
    local showDebug = settings and (
        showNameplateDebug or settings.showCampDebug == true
    )
    local name = Identity.GetName(snapshot)
    local debugText, animationDebugText, sceneDebugText, sceneTrackDebugText, infectionDebugText =
        buildDebugTexts(snapshot, zombie, settings, showDebug)
    local actionText, actionColor, recoveryText, recoveryColor, recoveryActive, speechText, toolFeedback, toolFeedbackText =
        buildFeedbackTexts(snapshot, speech)
    local factionLine1, factionLine2, factionLine3, relationshipDebugLine, relationshipChangeLine, communityDebugLine1, communityDebugLine2 =
        populateFactionDebug(entry, snapshot, settings)
    entry.actionColor = actionColor
    entry.recoveryColor = recoveryColor
    entry.scopes = scopes or {}
    entry.identityVisible = entry.scopes[Scopes.IDENTITY] == true
    entry.debugVisible = entry.scopes[Scopes.DEBUG] == true
    entry.conversationVisible = entry.scopes[Scopes.CONVERSATION] == true
    entry.toolFeedback = toolFeedback
    entry.toolFeedbackVisible = entry.scopes[Scopes.TOOL_FEEDBACK] == true
        and toolFeedbackText ~= ""
    entry.actionVisible = entry.identityVisible and actionText ~= ""
    entry.recoveryVisible = entry.identityVisible and recoveryActive
    entry.speech = speech
    entry.speechVisible = entry.conversationVisible and speechText ~= ""
    cachePrimaryMetrics(entry, nameFont, fonts, name, debugText, animationDebugText, sceneDebugText, sceneTrackDebugText, infectionDebugText, actionText, recoveryText)
    cacheSecondaryMetrics(entry, fonts, speechText, toolFeedbackText, factionLine1, factionLine2, factionLine3, relationshipDebugLine, relationshipChangeLine, communityDebugLine1, communityDebugLine2)
end
Entries._CacheMetrics = cacheMetrics
end
do -- [folded from PNC_NameplateEntries_Refresh]
local Entries = PNC.NameplateEntries
local Bodies = PNC.NameplateBodies
local Presentation = PNC.NameplatePresentation
local Const = PNC.Const
local ClientState = PNC.Network.ClientState
local Speech = PNC.NameplateSpeech
local Scopes = PNC.NameplateScopes
local Diagnostics = PNC.PerformanceScalingDiagnostics
local cacheMetrics = Entries._CacheMetrics

local UPDATE_RATE = 6

local function populateLiveEntry(
    entry,
    snapshot,
    zombie,
    currentTime,
    settings,
    speech,
    scopes
)
    if Diagnostics then
        Diagnostics.Increment("UI.NameplateEntryBuilds")
    end
    entry.snapshot = snapshot
    entry.zombie = zombie
    entry.debugOnly = false
    entry.healthRatio = Presentation.HealthRatio(snapshot)
    entry.nameColor = Presentation.NameColor(snapshot)
    entry.healthVisible = scopes[Scopes.IDENTITY]
        and Presentation.ShouldShowHealth(snapshot, currentTime) or false
    entry.staminaVisible = scopes[Scopes.IDENTITY]
        and Presentation.ShouldShowStamina(snapshot, currentTime) or false
    entry.staminaRatio = Presentation.StaminaRatio(snapshot)
    entry.staminaColor = Presentation.StaminaColor(entry.staminaRatio)
    entry.barColor = snapshot.healthState == "incapacitated"
        and Presentation.IncapacitatedColor(currentTime)
        or Presentation.HealthColor(entry.healthRatio)
    cacheMetrics(entry, snapshot, zombie, settings, speech, scopes)
end

local function populateDebugEntry(entry, snapshot, settings, speech, scopes)
    if Diagnostics then
        Diagnostics.Increment("UI.NameplateEntryBuilds")
    end
    entry.snapshot = snapshot
    entry.zombie = nil
    entry.debugOnly = true
    entry.worldX = tonumber(snapshot.x) or 0
    entry.worldY = tonumber(snapshot.y) or 0
    entry.worldZ = tonumber(snapshot.z) or 0
    entry.nameColor = Presentation.NameColor(snapshot)
    cacheMetrics(entry, snapshot, nil, settings, speech, scopes)
end

function Entries.Refresh(manager, settings)
    if Diagnostics then
        Diagnostics.Increment("UI.NameplateUpdateCalls")
    end
    if settings.showFactionDebug == true
        and PNC.FactionDebugOverlay
        and PNC.FactionDebugOverlay.Update
    then
        PNC.FactionDebugOverlay.Update()
    end
    if settings.showCommunityDebug == true
        and PNC.CommunityDebugOverlay
        and PNC.CommunityDebugOverlay.Update
    then
        PNC.CommunityDebugOverlay.Update()
    end
    manager:setX(getPlayerScreenLeft(manager.playerIndex))
    manager:setY(getPlayerScreenTop(manager.playerIndex))
    manager.renderWidth = getPlayerScreenWidth(manager.playerIndex)
    manager.renderHeight = getPlayerScreenHeight(manager.playerIndex)
    manager:setWidth(manager.renderWidth)
    manager:setHeight(manager.renderHeight)

    manager.player = getSpecificPlayer(manager.playerIndex)
    local player = manager.player
    if not player or not settings.enabled or not getCell then
        manager.entries = {}
        if Diagnostics then
            Diagnostics.SetGauge("UI.NameplateVisibleEntries", 0)
        end
        return
    end

    manager.updateCounter = (manager.updateCounter or 0) + 1
    if manager.updateCounter < UPDATE_RATE then return end
    manager.updateCounter = 0
    if Diagnostics then
        Diagnostics.Increment("UI.NameplateRefreshes")
    end

    local bodyIndex = nil
    local scannedFallback = false
    local function resolveFallback(uuid, snapshot)
        if not scannedFallback then
            scannedFallback = true
            local cell = getCell()
            local zombieList = cell and cell.getZombieList and cell:getZombieList() or nil
            if zombieList then
                if Diagnostics then
                    Diagnostics.Increment("UI.LoadedZombieScans")
                    Diagnostics.Increment("UI.LoadedZombiesScanned", zombieList:size())
                end
                bodyIndex = Bodies.Index(zombieList)
            end
        end
        return bodyIndex and Bodies.Resolve(bodyIndex, uuid, snapshot) or nil
    end
    local currentTime = getTimeInMillis()
    local visible = {}
    for uuid, snapshot in pairs(ClientState.snapshots or {}) do
        local alive = snapshot and snapshot.alive ~= false
            and snapshot.presenceState == Const.PRESENCE_LIVE
        local zombie = alive and Bodies.ResolveIncremental
            and Bodies.ResolveIncremental(uuid, snapshot) or nil
        if not zombie and alive then
            zombie = resolveFallback(uuid, snapshot)
        end
        local speech = Speech and Speech.Get(uuid) or nil
        local scopes = Scopes.Build(
            player,
            snapshot,
            zombie,
            settings,
            speech
        )
        if zombie and alive and Scopes.IsLiveVisible(player, zombie)
            and Scopes.HasRenderableScope(scopes)
        then
            Bodies.Tag(zombie, uuid, snapshot)
            local entry = manager.entries[uuid] or { uuid = uuid }
            populateLiveEntry(
                entry,
                snapshot,
                zombie,
                currentTime,
                settings,
                speech,
                scopes
            )
            manager.entries[uuid] = entry
            visible[uuid] = true
        elseif snapshot and Scopes.HasRenderableScope(scopes) then
            local entry = manager.entries[uuid] or { uuid = uuid }
            populateDebugEntry(entry, snapshot, settings, speech, scopes)
            manager.entries[uuid] = entry
            visible[uuid] = true
        end
    end

    for uuid, _ in pairs(manager.entries) do
        if not visible[uuid] then manager.entries[uuid] = nil end
    end
    if Diagnostics then
        local visibleCount = 0
        for _, _ in pairs(visible) do visibleCount = visibleCount + 1 end
        Diagnostics.SetGauge("UI.NameplateVisibleEntries", visibleCount)
    end
end
end
return PNC.NameplateEntries
