require "PsychopatzCore/UI/PsychopatzUI"

PNC = PNC or {}
PNC.SemanticSocialDirectorDebugUI =
    PNC.SemanticSocialDirectorDebugUI or {}

local DebugUI = PNC.SemanticSocialDirectorDebugUI
local ClientState = PNC.Network.ClientState
local UI = PsychopatzCore.UI
local Theme = UI.Theme
local Layout = UI.Layout

local function safeSort(list, cmp)
    if type(list) ~= "table" or #list < 2 then return list end
    if PNC.Core and type(PNC.Core.Sort) == "function" then
        return PNC.Core.Sort(list, cmp)
    end
    local pcUtil = PsychopatzCore and PsychopatzCore.Util or nil
    if pcUtil and type(pcUtil.sort) == "function" then
        return pcUtil.sort(list, cmp)
    end
    for i = 2, #list do
        local key = list[i]
        local j = i - 1
        while j >= 1 and cmp(key, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = key
    end
    return list
end

local function comparePoolID(a, b)
    return a.id < b.id
end

local function selected(list)
    local entry = list and list:getItem()
    return entry and entry.item or nil
end

local function score(value)
    value = tonumber(value)
    if value == nil then return "-" end
    return string.format("%.3f", value)
end

local function getCatalog()
    if PNC.ConvoEngine and PNC.ConvoEngine.ResponseCatalog then
        return PNC.ConvoEngine.ResponseCatalog
    end
    local ok, mod = pcall(require, "PNC/ConvoEngine/Dialogue/ResponseCatalog")
    return ok and type(mod) == "table" and mod or nil
end

local function drawTwoLineRow(list, y, entry, alternate)
    local item = entry.item or {}
    UI.DrawListSelection(
        list, y, list.itemheight,
        list.selected == entry.index, alternate
    )
    list:drawText(
        Layout.Ellipsize(tostring(item.label or ""), UIFont.Small, list:getWidth() - 14),
        7, y + 3,
        Theme.colors.text.r, Theme.colors.text.g,
        Theme.colors.text.b, Theme.colors.text.a, UIFont.Small
    )
    list:drawText(
        Layout.Ellipsize(tostring(item.detail or ""), UIFont.Small, list:getWidth() - 14),
        7, y + 20,
        Theme.colors.textMuted.r, Theme.colors.textMuted.g,
        Theme.colors.textMuted.b, Theme.colors.textMuted.a, UIFont.Small
    )
    return y + list.itemheight
end

local function drawEvent(list, y, entry, alternate)
    local item = entry.item or {}
    UI.DrawListSelection(
        list, y, list.itemheight,
        list.selected == entry.index, alternate
    )
    local title = "#" .. tostring(item.sequence or "?")
        .. " " .. string.upper(tostring(item.kind or "event"))
    if item.stage then
        title = title .. " / " .. string.upper(tostring(item.stage))
    end
    list:drawText(
        Layout.Ellipsize(title, UIFont.Small, list:getWidth() - 14),
        7, y + 4,
        Theme.colors.text.r, Theme.colors.text.g,
        Theme.colors.text.b, Theme.colors.text.a, UIFont.Small
    )
    local detail = item.reason or item.mode or ""
    if item.speakerID or item.currentSpeakerID then
        detail = tostring(item.speakerID or item.currentSpeakerID)
            .. " -> "
            .. tostring(item.recipientID or item.currentRecipientID or "?")
            .. (detail ~= "" and (" | " .. tostring(detail)) or "")
    end
    list:drawText(
        Layout.Ellipsize(detail, UIFont.Small, list:getWidth() - 14),
        7, y + 22,
        Theme.colors.textMuted.r, Theme.colors.textMuted.g,
        Theme.colors.textMuted.b, Theme.colors.textMuted.a, UIFont.Small
    )
    return y + list.itemheight
end

local function addKVTo(list, label, value)
    if not list then return end
    list:addItem(label, {
        label = label,
        value = value == nil and "-" or tostring(value),
    })
end

ISPNCSemanticSocialDirectorDebugWindow =
    PsychopatzWindow:derive("ISPNCSemanticSocialDirectorDebugWindow")

function ISPNCSemanticSocialDirectorDebugWindow:initialise()
    PsychopatzWindow.initialise(self)
end

function ISPNCSemanticSocialDirectorDebugWindow:createChildren()
    PsychopatzWindow.createChildren(self)
    self.activeTab = "convo"

    -- Top bar: tabs + actions
    self.tabButtons = {
        convo = UI.CreateButton(self, {
            id = "tab_convo", title = "CONVO DIALOGUES",
            target = self, onclick = function() self:setTab("convo") end,
            variant = "primary",
        }),
        brain = UI.CreateButton(self, {
            id = "tab_brain", title = "BEATS BRAIN",
            target = self, onclick = function() self:setTab("brain") end,
            variant = "quiet",
        }),
        scenes = UI.CreateButton(self, {
            id = "tab_scenes", title = "SOCIAL SCENES",
            target = self, onclick = function() self:setTab("scenes") end,
            variant = "quiet",
        }),
    }
    self.controls = {
        self.tabButtons.convo,
        self.tabButtons.brain,
        self.tabButtons.scenes,
    }
    for _, definition in ipairs({
        { "refresh", "REFRESH", "quiet" },
        { "enable", "ENABLE AUDIT", "success" },
        { "disable", "DISABLE AUDIT", "danger" },
        { "probe_local_beat", "PROBE LOCAL BEAT", "primary" },
        { "clear", "CLEAR", "quiet" },
    }) do
        self.controls[#self.controls + 1] = UI.CreateButton(self, {
            id = definition[1],
            title = definition[2],
            target = self,
            onclick = ISPNCSemanticSocialDirectorDebugWindow.onAction,
            variant = definition[3],
        })
    end

    -- Tab 1: CONVO DIALOGUES (all detected .convo pools + selected variants + live resolution trace)
    self.convoSearch = UI.CreateTextEntry(self, {
        x = 0, y = 0, width = 240, height = 24,
        tooltip = "Filter detected .convo dialogue pools...",
    })
    self.convoSearch.onTextChange = function() self:refreshConvoDialogues() end
    self.convoPoolsList = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })
    self.convoPoolDetails = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })
    self.convoTraceList = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })

    -- Tab 2: BEATS BRAIN (sandbox/funnel KV + 16-tile nearby NPC blockers + live director decisions)
    self.brainKV = UI.CreateKeyValueList(self, {
        itemHeight = 24,
        labelX = 8,
        labelY = 4,
        valueY = 4,
        valueX = 215,
        valueRightPadding = 8,
    })
    self.nearbyNPCList = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })
    self.decisionTraceList = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })

    -- Tab 3: SOCIAL SCENES (original Social Director scene capture)
    self.events = UI.CreateList(self, {
        itemHeight = 42,
        doDrawItem = drawEvent,
    })
    self.details = UI.CreateKeyValueList(self, {
        itemHeight = 25,
        labelX = 8,
        labelY = 5,
        valueY = 5,
        valueX = 180,
        valueRightPadding = 7,
    })

    self:applyTabVisibility()
    self:requestResponsiveLayout(true)
    self:refreshConvoDialogues()
    self:requestSnapshot()
end

function ISPNCSemanticSocialDirectorDebugWindow:setTab(tab)
    if tab == "brain" or tab == "scenes" then
        self.activeTab = tab
    else
        self.activeTab = "convo"
    end
    self:applyTabVisibility()
    if self.activeTab == "convo" then
        self:refreshConvoDialogues()
    elseif self.activeTab == "brain" then
        self:refreshBeatsBrain()
    else
        self:refreshDetails()
    end
end

function ISPNCSemanticSocialDirectorDebugWindow:applyTabVisibility()
    local isConvo = self.activeTab == "convo"
    local isBrain = self.activeTab == "brain"
    local isScenes = self.activeTab == "scenes"
    for _, w in ipairs({ self.convoSearch, self.convoPoolsList, self.convoPoolDetails, self.convoTraceList }) do
        if w and w.setVisible then w:setVisible(isConvo) end
    end
    for _, w in ipairs({ self.brainKV, self.nearbyNPCList, self.decisionTraceList }) do
        if w and w.setVisible then w:setVisible(isBrain) end
    end
    for _, w in ipairs({ self.events, self.details }) do
        if w and w.setVisible then w:setVisible(isScenes) end
    end
end

function ISPNCSemanticSocialDirectorDebugWindow:onResponsiveLayout()
    local rect = self:getContentRect({ top = 28, bottom = 12 })
    local flow = Layout.Flow(
        self.controls,
        { x = rect.x, y = rect.y, width = rect.width },
        { scale = self.uiScale, minWidth = 96 }
    )
    local top = flow.bottom + 24
    local gap = 8
    local height = math.max(200, rect.height - (top - rect.y))
    local leftW = math.max(300, math.floor(rect.width * 0.42))
    local rightX = rect.x + leftW + gap
    local rightW = math.max(260, rect.width - leftW - gap)
    local topHalfH = math.floor((height - 26) * 0.52)
    local botY = top + topHalfH + 26
    local botHalfH = math.max(80, height - topHalfH - 26)

    self.layout = {
        left = { x = rect.x, y = top, width = leftW, height = height },
        rightTop = { x = rightX, y = top, width = rightW, height = topHalfH },
        rightBot = { x = rightX, y = botY, width = rightW, height = botHalfH },
        events = { x = rect.x, y = top, width = leftW, height = height },
        details = { x = rightX, y = top, width = rightW, height = height },
    }

    -- Tab 1: CONVO DIALOGUES
    Layout.SetBounds(self.convoSearch, rect.x, top, leftW, 24)
    Layout.SetBounds(self.convoPoolsList, rect.x, top + 28, leftW, math.max(120, height - 28))
    Layout.SetBounds(self.convoPoolDetails, rightX, top, rightW, topHalfH)
    Layout.SetBounds(self.convoTraceList, rightX, botY, rightW, botHalfH)

    -- Tab 2: BEATS BRAIN
    Layout.SetBounds(self.brainKV, rect.x, top, leftW, height)
    Layout.SetBounds(self.nearbyNPCList, rightX, top, rightW, topHalfH)
    Layout.SetBounds(self.decisionTraceList, rightX, botY, rightW, botHalfH)

    -- Tab 3: SOCIAL SCENES
    Layout.SetBounds(self.events, rect.x, top, leftW, height)
    Layout.SetBounds(self.details, rightX, top, rightW, height)
end

function ISPNCSemanticSocialDirectorDebugWindow:requestSnapshot()
    if not PNC.Client or not PNC.Client.RequestSemanticSocialDebug then
        return false
    end
    local ok = PNC.Client.RequestSemanticSocialDebug()
    self.lastRequestAt = PNC.Core.Now()
    return ok
end

function ISPNCSemanticSocialDirectorDebugWindow:refreshConvoDialogues()
    local catalog = getCatalog()
    local pools = catalog and (catalog.POOLS or catalog.Pools or catalog.pools or (catalog.GetPools and catalog.GetPools())) or {}
    local needle = string.lower(tostring(self.convoSearch and self.convoSearch:getText() or ""))
    local snapshot = ClientState.semanticSocialDebug or {}
    local brain = snapshot.beatsBrain or {}
    local traces = type(brain.convoTraces) == "table" and brain.convoTraces or {}

    local hitsByPool = {}
    for i = 1, #traces do
        local pid = tostring(traces[i].poolID or "")
        if pid ~= "" then
            hitsByPool[pid] = (hitsByPool[pid] or 0) + 1
        end
    end

    local rows = {}
    local totalPools = 0
    for poolID, pool in pairs(pools) do
        totalPools = totalPools + 1
        local idStr = tostring(poolID)
        if needle == "" or string.find(string.lower(idStr), needle, 1, true) then
            local variants = type(pool) == "table" and (pool.variants or pool) or {}
            local vCount = type(variants) == "table" and #variants or 0
            local hits = hitsByPool[idStr] or 0
            rows[#rows + 1] = {
                id = idStr,
                pool = pool,
                label = idStr,
                detail = "variants=" .. tostring(vCount) .. " | liveTraces=" .. tostring(hits),
            }
        end
    end
    safeSort(rows, comparePoolID)
    self.detectedPoolCount = totalPools

    local old = selected(self.convoPoolsList)
    local oldID = old and old.id or nil
    self.convoPoolsList:clear()
    for i = 1, #rows do
        self.convoPoolsList:addItem(rows[i].id, rows[i])
        if oldID and rows[i].id == oldID then
            self.convoPoolsList.selected = i
        end
    end
    if (self.convoPoolsList.selected or 0) < 1 and #rows > 0 then
        self.convoPoolsList.selected = 1
    end
    self:refreshSelectedConvoPool()

    self.convoTraceList:clear()
    if #traces == 0 then
        self.convoTraceList:addItem("none", {
            label = "No live .convo resolution traces captured yet",
            detail = "Click ENABLE AUDIT, then wait or click PROBE LOCAL BEAT to see hits/misses.",
        })
    else
        for i = 1, #traces do
            local t = traces[i]
            local status = t.dropReason and ("DROP: " .. tostring(t.dropReason)) or ("MATCH: " .. tostring(t.matchedRuleOrNil or "ok"))
            self.convoTraceList:addItem(tostring(i), {
                label = tostring(t.eventType or "?") .. " -> " .. tostring(t.poolID or "nil") .. " [role=" .. tostring(t.role or "none") .. "]",
                detail = status .. (t.speakerId and (" | npc=" .. tostring(t.speakerId)) or ""),
            })
        end
    end
end

function ISPNCSemanticSocialDirectorDebugWindow:refreshSelectedConvoPool()
    self.convoPoolDetails:clear()
    local item = selected(self.convoPoolsList)
    if not item or type(item.pool) ~= "table" then
        self.convoPoolDetails:addItem("none", {
            label = "Select a detected .convo dialogue pool on the left",
            detail = "Total detected pools: " .. tostring(self.detectedPoolCount or 0),
        })
        return
    end
    local variants = item.pool.variants or item.pool
    if type(variants) ~= "table" or #variants == 0 then
        self.convoPoolDetails:addItem("empty", {
            label = item.id,
            detail = "Pool has 0 variants.",
        })
        return
    end
    for i = 1, math.min(#variants, 40) do
        local v = variants[i]
        if type(v) == "table" then
            local line = tostring(v.fallback or v.text or v.templateID or "(plan)")
            local idPart = tostring(v.id or v.templateID or ("variant#" .. tostring(i)))
            self.convoPoolDetails:addItem(idPart, {
                label = "#" .. tostring(i) .. " " .. idPart,
                detail = line,
            })
        else
            self.convoPoolDetails:addItem(tostring(i), {
                label = "#" .. tostring(i),
                detail = tostring(v),
            })
        end
    end
end

function ISPNCSemanticSocialDirectorDebugWindow:refreshBeatsBrain()
    local snapshot = ClientState.semanticSocialDebug or {}
    local brain = snapshot.beatsBrain or {}
    local tuning = brain.tuning or {}
    local funnel = brain.funnel or {}
    local monitor = brain.deliveryMonitor or {}
    local byOrigin = monitor.byOrigin or {}
    local banter = brain.banterState or {}

    self.brainKV:clear()
    addKVTo(self.brainKV, "Beats Audit Capture", brain.auditEnabled == true and "ON" or "OFF (click ENABLE AUDIT)")
    addKVTo(self.brainKV, "Sandbox ChatterDensity", tostring(tuning.rawValue or "?") .. " (" .. tostring(tuning.name or "?") .. ")")
    addKVTo(self.brainKV, "Ambient Chatter Enabled", tostring(tuning.ambientEnabled ~= false))
    addKVTo(self.brainKV, "Env Check / Floor Gap", tostring(tuning.envCheckIntervalMs or "?") .. "ms / " .. tostring(tuning.floorGapMs or "?") .. "ms")
    addKVTo(self.brainKV, "Cooldown / Threshold Scale", string.format("%.2fx / %.2fx", tonumber(tuning.cooldownScale) or 1, tonumber(tuning.thresholdScale) or 1))
    addKVTo(self.brainKV, "Client Ambient Cadence", tostring(tuning.clientAmbientCadenceMs or "?") .. "ms")
    addKVTo(self.brainKV, "Next Env Check In", tostring(brain.nextEnvCheckRemainingMs or 0) .. "ms")
    addKVTo(self.brainKV, "Global Banter Cooldown", tostring(banter.globalCooldownRemainingMs or 0) .. "ms")
    addKVTo(self.brainKV, "Active Threads / Pending", tostring(brain.activeThreads or 0) .. " / " .. tostring(brain.pendingCount or 0))
    addKVTo(self.brainKV, "Funnel (Sig/Pair/Adm/Convo)",
        tostring(funnel.signals or 0) .. " / " .. tostring(funnel.eligiblePairs or 0)
        .. " / " .. tostring(funnel.directorAdmitted or 0) .. " / " .. tostring(funnel.convoResolved or 0))
    addKVTo(self.brainKV, "Funnel (Hear/Sent/Shown)",
        tostring(funnel.acousticListeners or 0) .. " / " .. tostring(funnel.serverSent or 0)
        .. " / " .. tostring(funnel.clientDisplayed or 0))

    local topDrops = type(brain.topDrops) == "table" and brain.topDrops or {}
    if #topDrops > 0 then
        local parts = {}
        for i = 1, math.min(4, #topDrops) do
            parts[#parts + 1] = tostring(topDrops[i].code) .. "=" .. tostring(topDrops[i].count)
        end
        addKVTo(self.brainKV, "Top Drop Reasons", table.concat(parts, ", "))
    else
        addKVTo(self.brainKV, "Top Drop Reasons", "none")
    end

    addKVTo(self.brainKV, "Origins (Beats/Scene/Street)",
        tostring(byOrigin.DialogueBeats or 0) .. " / " .. tostring(byOrigin.SceneAdopters or 0)
        .. " / " .. tostring(byOrigin.StreetInteraction or 0))
    addKVTo(self.brainKV, "Origins (Convo/Combat/Bypass)",
        tostring(byOrigin.InteractiveConvo or 0) .. " / " .. tostring(byOrigin.Combat or 0)
        .. " / " .. tostring(byOrigin.BYPASS_DIRECT or 0))
    addKVTo(self.brainKV, "Empty / Duplicate Flags",
        tostring(monitor.emptyTextCount or 0) .. " / " .. tostring(monitor.duplicateCount or 0))

    if type(brain.lastProbe) == "table" then
        addKVTo(self.brainKV, "Last Local Probe",
            (brain.lastProbe.ok == true and "OK: " or "NONE: ")
            .. tostring(brain.lastProbe.threadID or brain.lastProbe.reason or "-"))
    end

    self.nearbyNPCList:clear()
    local bubble = type(brain.localBubble) == "table" and brain.localBubble or {}
    if #bubble == 0 then
        self.nearbyNPCList:addItem("none", {
            label = "No NPCs detected within 16 tiles of player",
            detail = "Walk near calm NPCs and click REFRESH or PROBE LOCAL BEAT.",
        })
    else
        for i = 1, #bubble do
            local n = bubble[i]
            local spoke = (tonumber(n.lastSpokeAgoMs) or -1) >= 0
                and (tostring(math.floor((n.lastSpokeAgoMs or 0) / 1000)) .. "s ago")
                or "never"
            self.nearbyNPCList:addItem(tostring(n.id or i), {
                label = tostring(n.name or n.id) .. " [faction=" .. tostring(n.faction or "none") .. " | group=" .. tostring(n.groupKey or "?") .. "]",
                detail = "job=" .. tostring(n.job or "idle")
                    .. " | " .. tostring(n.calmReason or (n.calm and "calm" or "busy"))
                    .. " | spoke=" .. spoke
                    .. " | blocker=" .. tostring(n.eligibilityBlocker or "eligible"),
            })
        end
    end

    self.decisionTraceList:clear()
    local decisions = type(brain.decisionTraces) == "table" and brain.decisionTraces or {}
    if #decisions == 0 then
        self.decisionTraceList:addItem("none", {
            label = "No live Beats Brain decisions captured yet",
            detail = "Click ENABLE AUDIT to record every director evaluation, cooldown, and drop.",
        })
    else
        for i = 1, #decisions do
            local t = decisions[i]
            local scorePart = t.score ~= nil and ("score=" .. tostring(t.score) .. "/" .. tostring(t.threshold or "?")) or ""
            local dropPart = t.dropReason ~= nil and (" | drop=" .. tostring(t.dropReason)) or ""
            self.decisionTraceList:addItem(tostring(i), {
                label = tostring(t.signal or "?") .. " -> " .. tostring(t.pool or "none") .. " [" .. tostring(t.turnState or "eval") .. "]",
                detail = (scorePart ~= "" and (scorePart .. " | ") or "")
                    .. "listeners=" .. tostring(t.acousticListeners or 0)
                    .. " | floorWait=" .. tostring(t.floorWaitMs or 0) .. "ms"
                    .. dropPart,
            })
        end
    end
end

function ISPNCSemanticSocialDirectorDebugWindow:refreshSnapshot()
    local snapshot = ClientState.semanticSocialDebug or {}
    local old = selected(self.events)
    local oldSequence = old and old.sequence
    self.events:clear()
    for _, row in ipairs(snapshot.rows or {}) do
        self.events:addItem(tostring(row.sequence or ""), row)
    end
    if oldSequence then
        for index, entry in ipairs(self.events.items or {}) do
            if entry.item and entry.item.sequence == oldSequence then
                self.events.selected = index
                break
            end
        end
    end
    if (self.events.selected or 0) < 1 and #self.events.items > 0 then
        self.events.selected = 1
    end
    self.lastReceiveAt = ClientState.lastSemanticSocialDebugReceiveAt
        or PNC.Core.Now()
    self:refreshConvoDialogues()
    self:refreshBeatsBrain()
    self:refreshDetails()
end

function ISPNCSemanticSocialDirectorDebugWindow:refreshDetails()
    local snapshot = ClientState.semanticSocialDebug or {}
    local row = selected(self.events)
    self.details:clear()

    addKVTo(self.details, "Capture", snapshot.enabled == true and "ON" or "OFF")
    addKVTo(self.details, "Captured", snapshot.eventCount or 0)
    addKVTo(self.details, "Dropped", snapshot.dropped or 0)
    addKVTo(self.details, "Capacity", snapshot.maxEvents or 0)

    local director = snapshot.director or {}
    local metrics = director.metrics or {}
    addKVTo(self.details, "Submitted", metrics.submitted or 0)
    addKVTo(self.details, "Admitted", metrics.admitted or 0)
    addKVTo(self.details, "Rejected", metrics.rejected or 0)
    addKVTo(self.details, "Silent", metrics.silent or 0)
    addKVTo(self.details, "Budget rejected", metrics.budgetRejected or 0)

    if not row then
        addKVTo(self.details, "Selected event", "None")
        return
    end

    addKVTo(self.details, "Sequence", row.sequence)
    addKVTo(self.details, "Source", row.source)
    addKVTo(self.details, "Kind", row.kind)
    addKVTo(self.details, "Stage", row.stage)
    addKVTo(self.details, "Accepted", row.accepted)
    addKVTo(self.details, "Scene", row.sceneID)
    addKVTo(self.details, "Motive", row.motive)
    addKVTo(self.details, "Relevance", score(row.relevance))
    addKVTo(self.details, "Priority", row.priority)
    addKVTo(self.details, "Topic", row.topic)
    addKVTo(self.details, "Event type", row.eventType)
    addKVTo(self.details, "Reason", row.reason)
    addKVTo(self.details, "Speaker", row.speakerID or row.currentSpeakerID)
    addKVTo(self.details, "Recipient", row.recipientID or row.currentRecipientID)
    addKVTo(self.details, "Turn mode", row.mode)
    addKVTo(self.details, "Chosen actor", row.selectedActorID)
    addKVTo(self.details, "Chosen target", row.selectedTargetID)
    addKVTo(self.details, "Chosen strategy", row.selectedStrategy)
    addKVTo(self.details, "Area key", row.areaKey)
    addKVTo(self.details, "Budget bypass", row.bypassBudget)

    if type(row.participantIDs) == "table" then
        addKVTo(self.details, "Participants", table.concat(row.participantIDs, ", "))
    end

    for choiceIndex, choice in ipairs(row.choices or {}) do
        local prefix = "Choice " .. tostring(choiceIndex)
            .. " [" .. tostring(choice.actorID or "?") .. "]"
        local summary = tostring(choice.selectedStrategy or "SILENCE")
            .. " score=" .. score(choice.selectedScore)
            .. " reason=" .. tostring(choice.reason or "-")
        addKVTo(self.details, prefix, summary)
        addKVTo(self.details, "  target", choice.targetID)
        addKVTo(self.details, "  frontier", choice.frontierCount)
    end
end

function ISPNCSemanticSocialDirectorDebugWindow:onAction(button)
    if button.internal == "refresh" then
        self:refreshConvoDialogues()
        self:requestSnapshot()
        return
    end
    if not PNC.Client or not PNC.Client.SendDebug then return end
    PNC.Client.SendDebug("semantic_social_debug_action", {
        socialDirectorAction = button.internal,
    })
end

function ISPNCSemanticSocialDirectorDebugWindow:prerender()
    local received = ClientState.lastSemanticSocialDebugReceiveAt or 0
    if received > (self.lastReceiveAt or 0) then
        self:refreshSnapshot()
    end

    local snapshot = ClientState.semanticSocialDebug or {}
    if snapshot.enabled == true
        and PNC.Core.Now() - (self.lastRequestAt or 0) > 1500
    then
        self:requestSnapshot()
    end

    if self.activeTab == "convo" then
        local poolRow = selected(self.convoPoolsList)
        local poolID = poolRow and poolRow.id or nil
        if poolID ~= self.lastSelectedPoolID then
            self.lastSelectedPoolID = poolID
            self:refreshSelectedConvoPool()
        end
    elseif self.activeTab == "scenes" then
        local row = selected(self.events)
        local sequence = row and row.sequence or nil
        if sequence ~= self.lastSelectedSequence then
            self.lastSelectedSequence = sequence
            self:refreshDetails()
        end
    end
    PsychopatzWindow.prerender(self)
end

function ISPNCSemanticSocialDirectorDebugWindow:render()
    PsychopatzWindow.render(self)
    if not self.layout then return end
    if self.activeTab == "convo" then
        UI.DrawSectionTitle(
            self, "DETECTED .CONVO DIALOGUES (" .. tostring(self.detectedPoolCount or 0) .. ")",
            self.layout.left.x, self.layout.left.y - 20, self.layout.left.width
        )
        UI.DrawSectionTitle(
            self, "SELECTED DIALOGUE VARIANTS",
            self.layout.rightTop.x, self.layout.rightTop.y - 20, self.layout.rightTop.width
        )
        UI.DrawSectionTitle(
            self, "LIVE .CONVO RESOLUTION TRACE",
            self.layout.rightBot.x, self.layout.rightBot.y - 20, self.layout.rightBot.width
        )
    elseif self.activeTab == "brain" then
        UI.DrawSectionTitle(
            self, "BEATS BRAIN — SANDBOX, FUNNEL & DROPS",
            self.layout.left.x, self.layout.left.y - 20, self.layout.left.width
        )
        UI.DrawSectionTitle(
            self, "NEARBY NPCs (16 TILES) — ELIGIBILITY & BLOCKERS",
            self.layout.rightTop.x, self.layout.rightTop.y - 20, self.layout.rightTop.width
        )
        UI.DrawSectionTitle(
            self, "LIVE DIRECTOR THINKING & DECISIONS",
            self.layout.rightBot.x, self.layout.rightBot.y - 20, self.layout.rightBot.width
        )
    else
        UI.DrawSectionTitle(
            self, "SOCIAL DIRECTOR SCENES",
            self.layout.events.x, self.layout.events.y - 20, self.layout.events.width
        )
        UI.DrawSectionTitle(
            self, "WHY THE DIRECTOR CHOSE IT",
            self.layout.details.x, self.layout.details.y - 20, self.layout.details.width
        )
    end
end

function ISPNCSemanticSocialDirectorDebugWindow:close()
    self:setVisible(false)
    self:removeFromUIManager()
    DebugUI.instance = nil
end

function ISPNCSemanticSocialDirectorDebugWindow:new(
    x, y, width, height, options
)
    local object = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(object, self)
    self.__index = self
    return object
end

function DebugUI.Open()
    if not PNC.Client or not PNC.Client.CanUseDebug
        or not PNC.Client.CanUseDebug()
    then
        return nil
    end
    local window = DebugUI.instance
    if not window then
        window = UI.NewWindow(ISPNCSemanticSocialDirectorDebugWindow, {
            title = "SOCIAL DIRECTOR & BEATS BRAIN AUDIT",
            resizable = true,
            persistenceKey = "PNC.SemanticSocialDirectorDebug",
            responsiveSpec = {
                width = 1140, height = 720,
                minWidth = 780, minHeight = 500,
                maxWidth = 1600, maxHeight = 1000,
            },
        })
        window:initialise()
        window:instantiate()
        DebugUI.instance = window
    end
    window:addToUIManager()
    window:setVisible(true)
    window:bringToTop()
    window:refreshConvoDialogues()
    window:requestSnapshot()
    return window
end

function DebugUI.Toggle()
    if DebugUI.instance and DebugUI.instance:getIsVisible() then
        DebugUI.instance:close()
        return false
    end
    return DebugUI.Open() ~= nil
end

function DebugUI.IsOpen()
    return DebugUI.instance
        and DebugUI.instance.getIsVisible
        and DebugUI.instance:getIsVisible() == true or false
end

return DebugUI
