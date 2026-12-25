-- Companion needs speech delivery, Knox symptom FX, self-need hook, and pair relationship delta.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Speech = {}

function Speech.attach(Beats, deps)
    local KNOX_FX_COOLDOWN_MS = deps.KNOX_FX_COOLDOWN_MS
    local lruPut = deps.lruPut
    local knoxFxCooldowns, knoxFxOrder = {}, {}

    if type(Beats.RegisterHook) == "function" then
        Beats.RegisterHook("npc.self_need_distress", {
            eventTypes = { "npc.self_need_distress" },
            priority = 54,
            cooldownMs = 0,
            evaluate = function(_, payload)
                if type(Beats.BuildWorldThread) ~= "function" then return nil end
                local a = payload and payload.speaker or nil
                if type(a) ~= "table" or a.alive == false then return nil end
                local need = tostring(payload.need or "eat")
                local intensity = tostring(payload.intensity or "medium")
                local isKnox = need == "knox"
                local openRole = isKnox and ("self_knox_" .. intensity) or ("self_" .. need)
                local replyRole = isKnox and ("react_knox_" .. intensity) or ("reassure_" .. need)
                local b = payload.partner
                local c = intensity == "critical" and payload.third or nil
                return Beats.BuildWorldThread(a, b, {
                    refPrefix = "self_need:" .. need .. ":" .. intensity,
                    family = "npc_self_need_" .. need,
                    poolID = "semantic.companion.need_request",
                    eventType = isKnox and "npc_knox_distress_beat" or "npc_self_need_beat",
                    domain = isKnox and "medical" or "social",
                    channel = isKnox and "medical" or "social",
                    topic = isKnox and "knox_distress" or "companion_need_request",
                    openAct = "INFORM",
                    openRole = openRole,
                    replyAct = isKnox and "REACT" or "REASSURE",
                    replyRole = replyRole,
                    chimeAct = isKnox and "REACT" or "REASSURE",
                    chimeRole = isKnox and "react_knox_chime" or "reassure_chime",
                    third = c,
                    delayMs = 1350,
                    priority = intensity == "critical" and 64 or 52,
                    tokens = {
                        ["slot.need"] = need,
                    },
                    context = {
                        needType = payload.needType or need,
                        needUrgency = intensity,
                    },
                })
            end,
        })
    end

    local function pumpKnoxSymptomFX(record, intensity, now)
        if type(record) ~= "table" or record.id == nil or not intensity then return false end
        local Perf = PNC and PNC.ConvoEngine and PNC.ConvoEngine.SpeechPerformance or nil
        if not Perf or type(Perf.Perform) ~= "function" then return false end
        local cdMs = KNOX_FX_COOLDOWN_MS[intensity] or 25000
        local key = tostring(record.id)
        local nextAt = tonumber(knoxFxCooldowns[key]) or 0
        if now < nextAt then return false end
        local spec
        if intensity == "critical" then
            local useSnarl = (math.floor(now / 1000) % 2) == 1
            spec = {
                anim = useSnarl and "PNC_PainHead" or "PNC_Sneeze",
                animDurationMs = 2800,
                voice = useSnarl and "zombie_snarl" or "zombie_growl",
                reason = "knox_symptom_critical",
            }
        elseif intensity == "medium" then
            local useSneeze = (math.floor(now / 1000) % 2) == 0
            spec = {
                anim = useSneeze and "PNC_Sneeze" or "PNC_Cough",
                animDurationMs = 2400,
                voice = useSneeze and "sneeze_heavy" or "cough",
                reason = "knox_symptom_medium",
            }
        else
            spec = {
                anim = "PNC_Sneeze",
                animDurationMs = 2000,
                voice = "sneeze",
                reason = "knox_symptom_light",
            }
        end
        local ok = Perf.Perform(record, spec, now)
        if ok then
            lruPut(knoxFxCooldowns, knoxFxOrder, key, now + cdMs)
        end
        return ok == true
    end

    local function speakCompanionLine(speaker, addressee, poolID, role, act, topic, leaderName, now, opts)
        local Transport = PNC and PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
        if not Transport or type(Transport.ResolveLine) ~= "function" or type(Transport.Deliver) ~= "function" then
            return false, nil
        end
        opts = type(opts) == "table" and opts or {}
        local ref = tostring(opts.refPrefix or "comp_need") .. ":" .. tostring(speaker.id) .. ":" .. tostring(math.floor(now))
        local tokens = {
            ["listener.name"] = tostring(leaderName or "boss"),
            ["slot.need"] = tostring(opts.need or "rest"),
        }
        local ctx = {
            beatRole = role,
            companionNeedRole = role,
            topic = topic,
            inCombat = false,
            needType = opts.needType or opts.need,
            needUrgency = opts.intensity or opts.needUrgency,
        }
        local text, res = Transport.ResolveLine(speaker, {
            eventType = opts.eventType or "companion_need_beat",
            eventID = ref,
            act = act or "SUGGEST",
            topic = topic,
            poolID = poolID,
            role = role,
            tokens = tokens,
            context = ctx,
            inCombat = false,
        })
        if not text then return false, nil end
        local sent = Transport.Deliver(speaker, now, {
            eventType = opts.eventType or "companion_need_beat",
            speechEventID = res and res.realizationID or (poolID .. "." .. tostring(role)),
            act = act or "SUGGEST",
            domain = "social",
            topic = topic,
            channel = "social",
            family = opts.family or "companion_need",
            priority = tonumber(opts.priority) or 52,
            priorityHoldMs = 1200,
            cooldownMs = 1500,
            familyCooldownMs = 1500,
            ttlMs = 8000,
            clientCooldowns = { familyMs = 1200, speakerMs = 1500, ambientMs = 400, mergeWindowMs = 0 },
            responsePlanID = res and res.responsePlanID or nil,
            realizationID = res and res.realizationID or nil,
            poolID = res and res.poolID or poolID,
            lightweightBark = true,
            observerOnly = true,
            eventRef = ref,
            threadID = opts.threadID or ref,
            streamKey = "compneed:" .. tostring(speaker.id),
            text = text,
            presentationClass = res and res.presentationClass or "BARK",
            context = ctx,
            addressee = addressee,
        })
        return (tonumber(sent) or 0) > 0, text
    end

    local function applyPairRelationshipDelta(actorA, leader, approval, respect, memoryType, now)
        local relSvc = PNC and PNC.Relationships
        if not relSvc or type(relSvc.ApplyConversationEffect) ~= "function" then return false end
        local targetKey = leader.kind == "player" and leader.key or ("npc:" .. tostring(leader.id))
        local worldHours = PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function"
            and PNC.Core.NowWorldAgeHours() or 0
        local ok = pcall(relSvc.ApplyConversationEffect, tostring(actorA.id), targetKey, {
            approval = approval,
            respect = respect,
            familiarity = 1,
            memoryType = memoryType,
            interactionType = memoryType,
            tags = { companion = true, needs = true },
        }, {
            worldAgeHours = worldHours,
            sourceSystem = "companion_needs",
            eventID = memoryType .. ":" .. tostring(actorA.id) .. ":" .. tostring(math.floor(now)),
        })
        return ok == true
    end

    return {
        pumpKnoxSymptomFX = pumpKnoxSymptomFX,
        speakCompanionLine = speakCompanionLine,
        applyPairRelationshipDelta = applyPairRelationshipDelta,
        reset = function()
            knoxFxCooldowns, knoxFxOrder = {}, {}
        end,
    }
end

return Speech
