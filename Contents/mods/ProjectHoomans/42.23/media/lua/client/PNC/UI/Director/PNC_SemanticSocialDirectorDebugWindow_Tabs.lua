-- PNC_SemanticSocialDirectorDebugWindow_Tabs.lua
-- Tab data-refresh methods for ISPNCSemanticSocialDirectorDebugWindow.

local ClientState = PNC.Network.ClientState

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

local function addKVTo(list, label, value)
    if not list then return end
    list:addItem(label, {
        label = label,
        value = value == nil and "-" or tostring(value),
    })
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
            label = "No live Dialogue resolution traces captured yet",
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
            label = "Select a detected Dialogue pool on the left",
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
        tostring(byOrigin.DialogueBeats or 0) .. " / " .. tostring(byOrigin.ConvoSession or 0)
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
