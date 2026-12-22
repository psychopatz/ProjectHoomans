-- ProjectHoomans provider for PsychopatzCore.ConvoInspector.
-- Supplies all ProjectHoomans Dialogue pools & stories, nearby NPCs with human faction names,
-- live Beats Brain / Director telemetry (SP + MP), and labeled live beat testing.

require "PsychopatzCore/Conversation/PsychopatzConvoInspector"
require "PNC/UI/ConvoEngine/PNC_BeatDebugModel"

PNC = PNC or {}
PNC.ConvoInspectorProvider = PNC.ConvoInspectorProvider or {}

local Inspector = PsychopatzCore and PsychopatzCore.ConvoInspector or nil
if not Inspector or type(Inspector.RegisterProvider) ~= "function" then return end

local function getCatalog()
    if PNC.ConvoEngine and PNC.ConvoEngine.ResponseCatalog then
        return PNC.ConvoEngine.ResponseCatalog
    end
    local ok, mod = pcall(require, "PNC/ConvoEngine/Dialogue/ResponseCatalog")
    return ok and type(mod) == "table" and mod or nil
end

local function getServerBrain()
    local clientState = PNC.Network and PNC.Network.ClientState or nil
    local snap = clientState and clientState.semanticSocialDebug or nil
    if type(snap) == "table" and type(snap.beatsBrain) == "table" then
        return snap.beatsBrain
    end
    -- Direct SP fallback if no snapshot has arrived yet
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    local dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    if not beats then return {} end
    local funnelSnap = type(beats.GetFunnelSnapshot) == "function" and beats.GetFunnelSnapshot(8) or { funnel = {}, topDrops = {} }
    return {
        auditEnabled = type(beats.IsAuditEnabled) == "function" and beats.IsAuditEnabled() == true or false,
        tuning = dir and type(dir.GetSandboxTuning) == "function" and dir.GetSandboxTuning() or nil,
        funnel = funnelSnap.funnel,
        topDrops = funnelSnap.topDrops,
        banterState = {
            globalCooldownRemainingMs = PNC.CoPresenceService
                and math.max(0, (tonumber(PNC.CoPresenceService.AmbientGlobalCooldownUntil) or 0)
                    - (PNC.Core and type(PNC.Core.Now) == "function" and (tonumber(PNC.Core.Now()) or 0) or 0))
                or 0,
        },
        pendingCount = tonumber(beats.PendingCount) or 0,
        localBubble = type(beats.InspectLocalBubble) == "function" and beats.InspectLocalBubble(16) or {},
        convoTraces = type(beats.GetConvoTraces) == "function" and beats.GetConvoTraces(32) or {},
        decisionTraces = type(beats.GetDecisionTraces) == "function" and beats.GetDecisionTraces(32) or {},
    }
end

local function listDialogues(needle)
    local model = PNC.BeatDebugModel
    local hitCounts = model and model.hitCounts or {}
    local brain = getServerBrain()
    local traceHits = {}
    for _, t in ipairs(type(brain.convoTraces) == "table" and brain.convoTraces or {}) do
        local pid = tostring(t.poolID or "")
        if pid ~= "" then traceHits[pid] = (traceHits[pid] or 0) + 1 end
    end
    local out = {}
    local seen = {}

    -- Unified DialogueStories
    local storiesMod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueStories or nil
    local stories = (storiesMod and type(storiesMod._stories) == "table" and storiesMod._stories) or {}
    for storyID, story in pairs(stories) do
        local idStr = tostring(storyID)
        if not seen[idStr] and (needle == "" or string.find(string.lower(idStr), needle, 1, true)) then
            seen[idStr] = true
            local preview = {}
            local opening = type(story) == "table" and story.opening or nil
            if type(opening) == "string" and opening ~= "" then
                preview[#preview + 1] = { id = "opening", text = opening }
            elseif type(opening) == "table" then
                for i = 1, math.min(#opening, 5) do
                    preview[#preview + 1] = { id = "opening#" .. tostring(i), text = tostring(opening[i]) }
                end
            end
            out[#out + 1] = {
                id = idStr,
                provider = "ProjectHoomans",
                providerLabel = "Project Hoomans",
                variantCount = #preview,
                hits = (hitCounts[idStr] or 0) + (traceHits[idStr] or 0),
                variants = preview,
            }
        end
    end

    -- Unified Dialogue pools
    local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
    local dlgPools = (dlg and type(dlg._pools) == "table" and dlg._pools) or {}
    for poolID, pool in pairs(dlgPools) do
        local idStr = tostring(poolID)
        if not seen[idStr] and (needle == "" or string.find(string.lower(idStr), needle, 1, true)) then
            seen[idStr] = true
            local rawVariants = type(pool) == "table" and (pool.variants or {}) or {}
            local preview = {}
            for i = 1, math.min(#rawVariants, 30) do
                local v = rawVariants[i]
                local line = type(v) == "table" and type(v.lines) == "table" and v.lines[1]
                    or (type(v) == "table" and (v.fallback or v.text))
                    or v
                preview[#preview + 1] = {
                    id = type(v) == "table" and tostring(v.id or ("line_" .. tostring(i))) or ("line_" .. tostring(i)),
                    text = tostring(line or ""),
                }
            end
            out[#out + 1] = {
                id = idStr,
                provider = "ProjectHoomans",
                providerLabel = "Project Hoomans",
                variantCount = #rawVariants,
                hits = (hitCounts[idStr] or 0) + (traceHits[idStr] or 0),
                variants = preview,
            }
        end
    end

    -- Any remaining ResponseCatalog pools
    local catalog = getCatalog()
    local pools = catalog and (catalog.POOLS or catalog.Pools or catalog.pools or (catalog.GetPools and catalog.GetPools())) or {}
    for poolID, pool in pairs(pools) do
        local idStr = tostring(poolID)
        if not seen[idStr] and (needle == "" or string.find(string.lower(idStr), needle, 1, true)) then
            seen[idStr] = true
            local rawVariants = type(pool) == "table" and (pool.variants or pool) or {}
            local preview = {}
            local vCount = type(rawVariants) == "table" and #rawVariants or 0
            if type(rawVariants) == "table" then
                for i = 1, math.min(#rawVariants, 30) do
                    local v = rawVariants[i]
                    if type(v) == "table" then
                        preview[#preview + 1] = {
                            id = tostring(v.id or v.templateID or ("line_" .. tostring(i))),
                            text = tostring(v.fallback or v.text or v.templateID or "(plan)"),
                        }
                    else
                        preview[#preview + 1] = { id = "line_" .. tostring(i), text = tostring(v) }
                    end
                end
            end
            out[#out + 1] = {
                id = idStr,
                provider = "ProjectHoomans",
                providerLabel = "Project Hoomans",
                variantCount = vCount,
                hits = (hitCounts[idStr] or 0) + (traceHits[idStr] or 0),
                variants = preview,
            }
        end
    end
    return out
end

local function listTestActors()
    local model = PNC.BeatDebugModel
    if not model or type(model.CollectAvailableActors) ~= "function" then return {} end
    local raw = model.CollectAvailableActors()
    local out = {}
    for i = 1, #raw do
        local a = raw[i]
        out[#out + 1] = {
            id = a.id,
            name = a.name,
            role = a.npcType,
            isPlayer = a.isPlayer == true,
            raw = a,
        }
    end
    return out
end

local function testDialogue(poolID, speakerActor, listenerActor, overrides)
    local model = PNC.BeatDebugModel
    if not model or type(model.ExecuteBeat) ~= "function" then
        return { ok = false, reason = "BeatDebugModel unavailable" }
    end
    local cast = {}
    if type(speakerActor) == "table" and speakerActor.raw then
        cast[#cast + 1] = speakerActor.raw
    end
    if type(listenerActor) == "table" and listenerActor.raw then
        cast[#cast + 1] = listenerActor.raw
    end
    if #cast == 0 then
        return { ok = false, reason = "Pick a Speaker first." }
    end
    return model.ExecuteBeat(cast, poolID, overrides)
end

local function getLiveFeed(limit)
    local brain = getServerBrain()
    local out = {}
    for _, t in ipairs(type(brain.convoTraces) == "table" and brain.convoTraces or {}) do
        local dropped = t.dropReason ~= nil
        out[#out + 1] = {
            seq = t.seq or 0,
            ts = t.ts or 0,
            provider = "Project Hoomans",
            status = dropped and "SKIPPED" or "SPOKE",
            speaker = tostring(t.speakerId or "NPC"),
            poolID = tostring(t.poolID or "nil"),
            summary = (dropped and "[NO LINE] " or "[LINE MATCH] ")
                .. tostring(t.eventType or "?") .. " -> " .. tostring(t.poolID or "nil"),
            detail = dropped and ("Drop: " .. tostring(t.dropReason)) or ("Rule: " .. tostring(t.matchedRuleOrNil or "ok")),
            reason = t.dropReason,
        }
    end
    for _, t in ipairs(type(brain.decisionTraces) == "table" and brain.decisionTraces or {}) do
        local stateStr = tostring(t.turnState or "eval")
        if stateStr ~= "speaker_search" and stateStr ~= "beats_health" and stateStr ~= "snapshot"
            and stateStr ~= "possible_beats" and stateStr ~= "env_state" and stateStr ~= "exposure_state"
            and stateStr ~= "alarm_state" and stateStr ~= "world_object_state" and stateStr ~= "director_state"
            and stateStr ~= "banter_state" and stateStr ~= "social_ambient_state" and stateStr ~= "watcher_state"
        then
            local dropped = t.dropReason ~= nil
            local isSpoke = (stateStr == "turn_delivered" and t.line ~= nil and tostring(t.line) ~= "")
            local isChoice = isSpoke and (tostring(t.signal or "") == "semantic_scene_choice" or tonumber(t.frontierCount) ~= nil)
            local choiceMeta = isChoice
                and (" | buttons=" .. tostring(t.frontierCount or 0) .. " | score=" .. tostring(t.score or 0))
                or ""
            out[#out + 1] = {
                seq = t.seq or 0,
                ts = t.ts or 0,
                provider = "Project Hoomans",
                status = isSpoke and "SPOKE" or (dropped and "SKIPPED" or "INFO"),
                speaker = tostring(t.speaker or t.signal or "Director"),
                poolID = tostring(t.pool or "none"),
                summary = isSpoke
                    and ((isChoice and "[CHOICE] " or "[SPOKE] ") .. tostring(t.speaker or "NPC") .. ": \"" .. tostring(t.line) .. "\"")
                    or ((dropped and "[SKIPPED] " or "[DIRECTOR] ") .. tostring(t.signal or "?") .. " (" .. stateStr .. ")"),
                detail = isSpoke
                    and ("pool=" .. tostring(t.pool or "none") .. choiceMeta .. " | heard by " .. tostring(t.acousticListeners or 0) .. " player(s)")
                    or ((t.dropReason and ("Reason: " .. tostring(t.dropReason) .. " | ") or "")
                        .. "listeners=" .. tostring(t.acousticListeners or 0)),
                text = isSpoke and tostring(t.line) or nil,
                reason = t.dropReason,
                scoreText = t.score ~= nil and (tostring(t.score) .. " / " .. tostring(t.threshold or "?")) or nil,
            }
        end
    end
    return out
end

local function getBrainSnapshot()
    local brain = getServerBrain()
    local tuning = brain.tuning or {}
    local funnel = brain.funnel or {}
    local banter = brain.banterState or {}
    local rows = {
        { label = "Sandbox Chatter Density", value = tostring(tuning.name or "cinematic") .. " (value=" .. tostring(tuning.rawValue or 2) .. ")" },
        { label = "Ambient Chatter", value = tuning.ambientEnabled ~= false and "Enabled" or "Silenced (Off)" },
        { label = "Env Check / Floor Gap", value = tostring(tuning.envCheckIntervalMs or 10000) .. "ms / " .. tostring(tuning.floorGapMs or 1650) .. "ms" },
        { label = "Cooldown / Threshold Scale", value = string.format("%.2fx / %.2fx", tonumber(tuning.cooldownScale) or 1, tonumber(tuning.thresholdScale) or 1) },
        { label = "Global Banter Cooldown", value = tostring(math.floor((tonumber(banter.globalCooldownRemainingMs) or 0) / 1000)) .. "s remaining" },
        { label = "Queued Beat Turns", value = tostring(tonumber(brain.pendingCount) or 0) },
        {
            label = "Pipeline (Sig->Pair->Adm->Line)",
            value = tostring(funnel.signals or 0) .. " -> " .. tostring(funnel.eligiblePairs or 0)
                .. " -> " .. tostring(funnel.directorAdmitted or 0) .. " -> " .. tostring(funnel.convoResolved or 0),
        },
        {
            label = "Delivery (Heard->Sent->Shown)",
            value = tostring(funnel.acousticListeners or 0) .. " -> " .. tostring(funnel.serverSent or 0)
                .. " -> " .. tostring(funnel.clientDisplayed or 0),
        },
    }
    local topDrops = type(brain.topDrops) == "table" and brain.topDrops or {}
    if #topDrops > 0 then
        local parts = {}
        for i = 1, math.min(4, #topDrops) do
            parts[#parts + 1] = tostring(topDrops[i].code) .. "=" .. tostring(topDrops[i].count)
        end
        rows[#rows + 1] = { label = "Top Skip Reasons", value = table.concat(parts, ", ") }
    else
        rows[#rows + 1] = { label = "Top Skip Reasons", value = "None yet" }
    end
    local nearby = {}
    for _, n in ipairs(type(brain.localBubble) == "table" and brain.localBubble or {}) do
        nearby[#nearby + 1] = {
            id = n.id,
            name = n.name,
            factionName = n.factionName or n.faction or "Independent",
            job = n.job or "Idle",
            lastSpokeAgoMs = n.lastSpokeAgoMs,
            blocker = n.eligibilityBlocker or "Ready",
        }
    end
    return {
        settingsRows = rows,
        nearbyActors = nearby,
        topDrops = topDrops,
    }
end

Inspector.RegisterProvider("ProjectHoomans", {
    label = "Project Hoomans",
    order = 10,
    listDialogues = listDialogues,
    listTestActors = listTestActors,
    testDialogue = testDialogue,
    getLiveFeed = getLiveFeed,
    getBrainSnapshot = getBrainSnapshot,
    setCaptureEnabled = function(enabled)
        if PNC.PerformanceScalingDiagnostics then
            PNC.PerformanceScalingDiagnostics.BeatsAuditEnabled = enabled == true
        end
        if PNC.Client and type(PNC.Client.SendDebug) == "function" then
            PNC.Client.SendDebug("semantic_social_debug_action", {
                socialDirectorAction = enabled == true and "enable" or "disable",
            })
        end
    end,
    clearCapture = function()
        if PNC.Client and type(PNC.Client.SendDebug) == "function" then
            PNC.Client.SendDebug("semantic_social_debug_action", {
                socialDirectorAction = "clear",
            })
        end
    end,
    requestRefresh = function()
        if PNC.Client and type(PNC.Client.RequestSemanticSocialDebug) == "function" then
            PNC.Client.RequestSemanticSocialDebug()
        end
    end,
    probeLocalChat = function()
        if PNC.Client and type(PNC.Client.SendDebug) == "function" then
            PNC.Client.SendDebug("semantic_social_debug_action", {
                socialDirectorAction = "probe_local_beat",
            })
            return { ok = true, summary = "Local beat probe sent to server." }
        end
        local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
        if beats and type(beats.ProbeLocalBeat) == "function" then
            local res = beats.ProbeLocalBeat()
            return { ok = res.ok == true, summary = tostring(res.threadID or res.reason or "probed") }
        end
        return { ok = false, summary = "DialogueBeats unavailable." }
    end,
})

return PNC.ConvoInspectorProvider
