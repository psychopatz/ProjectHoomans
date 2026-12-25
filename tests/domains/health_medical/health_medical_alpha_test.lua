-- Consolidated ProjectHoomans domain test suite: health_medical/health_medical_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("health_medical.health_medical_alpha", function()
    T.test("assisted_medical_care_and_dirty_bandage", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "common_lua" },
        })

        isServer = function() return true end
        isClient = function() return false end
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }

        local worldHours, nowMs = 200.0, 50000
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
                getWorldAgeDaysSinceBegin = function() return worldHours / 24 end,
                getMinutesPerDay = function() return 60 end,
            }
        end

        local records, bodies = {}, {}
        local tasks, leases = {}, {}
        local deliveredSpeech, appliedPlayerBandages, syncBodyPartCalls = {}, {}, {}
        local medicalRequests = {}
        local taskSeq, nextItemId = 0, 1

        syncBodyPart = function(part, mask)
            syncBodyPartCalls[#syncBodyPartCalls + 1] = { part = part, mask = mask }
        end

        local function makeBody(x, y, z)
            local b = { x = x, y = y, z = z, vars = {}, modData = {}, anim = nil }
            function b:getX() return self.x end
            function b:getY() return self.y end
            function b:getZ() return self.z end
            function b:setVariable(k, v) self.vars[k] = v end
            function b:getModData() return self.modData end
            function b:faceThisObject(t) self.facing = t end
            function b:getEmitter() return { playSound = function(_, s) self.lastSound = s end } end
            return b
        end

        local playerState = { x = 12, y = 10, z = 0, dead = false, parts = {}, partStates = {} }
        local playerObj = T.javaObject({
            getX = function() return playerState.x end,
            getY = function() return playerState.y end,
            getZ = function() return playerState.z end,
            isDead = function() return playerState.dead end,
            getOnlineID = function() return 11 end,
            getUsername = function() return "SurvivorOne" end,
            getDescriptor = function()
                return T.javaObject({ getForename = function() return "Morgan" end }, "SurvivorDesc")
            end,
            getBodyDamage = function()
                return T.javaObject({
                    getBodyParts = function()
                        return T.javaObject({
                            size = function() return #playerState.parts end,
                            get = function(_, i) return playerState.parts[i + 1] end,
                        }, "ArrayList")
                    end,
                    SetBandaged = function(_, idx, bandaged, life, sterile, bType)
                        local ps = playerState.partStates[idx + 1]
                        ps.bandaged = bandaged
                        ps.dirty = false
                        ps.life = life
                        ps.sterile = sterile
                        ps.bType = bType
                        appliedPlayerBandages[#appliedPlayerBandages + 1] = { idx = idx, life = life, bType = bType }
                    end,
                }, "BodyDamage")
            end,
        }, "IsoPlayer")

        PNC = {
            Const = {
                BANDAGE_RANGE = 3,
                BANDAGE_TYPES = { "Base.AlcoholBandage", "Base.Bandage", "Base.RippedSheets", "Base.BandageDirty", "Base.RippedSheetsDirty" },
                TACTICAL_CLASS_COLONIST = "colonist",
                TACTICAL_CLASS_HOSTILE = "hostile",
                PRESENCE_LIVE = "live",
                MEDICAL_CARE_COMPANION_MIN_FIRST_AID = 3,
            },
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                IsClientOnly = function() return false end,
                Clamp = function(v, lo, hi) v = tonumber(v) or lo; return math.max(lo, math.min(hi, v)) end,
                DeepCopy = function(v)
                    if type(v) ~= "table" then return v end
                    local o = {}; for k, c in pairs(v) do o[k] = PNC.Core.DeepCopy(c) end; return o
                end,
                DistanceSq = function(x1, y1, x2, y2) return (x1 - x2) ^ 2 + (y1 - y2) ^ 2 end,
                ForEachPlayer = function(cb) cb(playerObj) end,
            },
            PlayerCharacters = { GetEntityKey = function() return "player:local" end },
            Types = { IsColonist = function(r) return r and r.tacticalClass == "colonist" end },
            Skills = {
                GetLevel = function(r) return r and r.skills and tonumber(r.skills.FirstAid) or 0 end,
                AddXP = function(r, _, xp) r.xpGained = (r.xpGained or 0) + xp end,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                ForEach = function(cb) for _, r in pairs(records) do cb(r) end end,
                GetLiveZombie = function(id) return bodies[tostring(id)] end,
                MarkDirty = function() end,
            },
            Perception = { CanSeeWorldObject = function() return true end },
            Inventory = {
                EnsureRecordInventory = function(r)
                    r.inventory = r.inventory or { revision = 1, items = {} }
                    r.inventory.items = r.inventory.items or {}
                    return r.inventory
                end,
                AddItems = function(r, specs)
                    local ids = {}
                    r.inventory = r.inventory or { revision = 1, items = {} }
                    for _, sp in ipairs(specs or {}) do
                        local id = "itm-" .. tostring(nextItemId); nextItemId = nextItemId + 1
                        r.inventory.items[id] = { id = id, type = sp.type, stack = sp.stack or 1 }
                        ids[#ids + 1] = id
                    end
                    return true, "added", ids
                end,
                ApplyDelta = function(r, ops)
                    for _, op in ipairs(ops or {}) do
                        if op.op == "remove" then r.inventory.items[op.itemID] = nil
                        elseif op.op == "update" and r.inventory.items[op.itemID] then
                            r.inventory.items[op.itemID].stack = op.stack
                        end
                    end
                    return true
                end,
            },
            Network = {
                BroadcastRecord = function() end,
                SendConversationRelationshipForNPC = function(_, npcId, ev, payload)
                    deliveredSpeech[#deliveredSpeech + 1] = {
                        npcId = npcId, eventType = ev, text = payload.ambientFlavor and payload.ambientFlavor.text,
                        speechEventID = payload.ambientFlavor and payload.ambientFlavor.speechEventID,
                    }
                    return true
                end,
            },
            BehaviorCommon = {
                HaltMovement = function() end,
                MoveRecord = function(rec, b, tx, ty, tz)
                    b.x, b.y, b.z = tx, ty, tz; rec.x, rec.y, rec.z = tx, ty, tz
                    return true, "moved"
                end,
            },
            Animation = {
                PlayBump = function(b, _, bump) b.anim = bump; return true end,
                MaintainBump = function() end,
                FinishBump = function(b) b.animFinished = true end,
            },
            TaskLeaseService = { SetPhase = function(id, p) if leases[id] then leases[id].phase = p end end },
            Tasking = {
                Commands = {
                    RegisterProvider = function() return true end,
                    Complete = function(id) leases[id] = nil; return true end,
                    CancelForNPC = function(npcId) for k, l in pairs(leases) do if l.npcId == npcId then leases[k] = nil end end end,
                },
                Events = { Emit = function() end },
            },
            Health = {
                Ensure = function(r) r.health = r.health or { current = 100, max = 100, state = "normal" }; return r.health end,
                ApplyDamage = function(r, _, d) r.health.current = math.max(10, (r.health.current or 100) - (d.amount or 0)); return true, r.health.current end,
            },
        }

        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        require "PNC/ConvoEngine/SpeechRealization"
        require "PNC/ConvoEngine/Social/Reaction"
        require("tests.dialogue_test_loader").loadAll()
        require "PNC/ConvoEngine/PNC_SemanticSpeechTransport"

        local Wounds = require "PNC/Core/Health/PNC_NPCWounds"
        local Treatment = require "PNC/Core/Health/PNC_Treatment"
        local Status = {
            QUEUED = "QUEUED", WAITING_FOR_DOCTOR = "WAITING_FOR_DOCTOR", WAITING_FOR_SUPPLY = "WAITING_FOR_SUPPLY",
            CLAIMED = "CLAIMED", TRAVELING = "TRAVELING", AT_PATIENT = "AT_PATIENT", TREATING = "TREATING",
            COMPLETED = "COMPLETED", CANCELLED = "CANCELLED", FAILED = "FAILED", QUARANTINED = "QUARANTINED",
        }
        PNC.MedicalCareRepository = { STATUS = Status, TERMINAL = { COMPLETED = true, CANCELLED = true, FAILED = true, QUARANTINED = true } }
        PNC.MedicalCareService = {
            STATUS = Status,
            TERMINAL = PNC.MedicalCareRepository.TERMINAL,
            RequestNPC = function(r, opts)
                medicalRequests[#medicalRequests + 1] = { kind = "npc", id = r.id, source = opts and opts.source }
                return { id = "t-npc" }, "created"
            end,
            RequestPlayer = function(key, opts)
                taskSeq = taskSeq + 1
                local t = { id = "t-pl-" .. tostring(taskSeq), patientKind = "player", patientId = key, status = Status.WAITING_FOR_DOCTOR,
                    phase = Status.WAITING_FOR_DOCTOR, priority = 50, retryAt = 0, revision = 1, createdAt = nowMs,
                    lastProgressAt = nowMs, source = opts.source, policy = opts.policy }
                tasks[t.id] = t
                return t, "created"
            end,
            FindForPatient = function(kind, pid)
                for _, t in pairs(tasks) do if t.patientKind == kind and t.patientId == pid and not PNC.MedicalCareService.TERMINAL[t.status] then return t end end
            end,
            ResolveForPatient = function(kind, pid, rsn)
                local t = PNC.MedicalCareService.FindForPatient(kind, pid)
                if t then t.status, t.phase, t.completionReason = Status.COMPLETED, Status.COMPLETED, rsn; return true end
                return false
            end,
            Get = function(id) return tasks[tostring(id)] end,
            List = function() local o = {}; for _, t in pairs(tasks) do if not PNC.MedicalCareService.TERMINAL[t.status] then o[#o + 1] = t end end; return o end,
            SetPhase = function(id, ph, o) local t = tasks[id]; if t then t.status, t.phase = ph, ph; if o and o.actorId then t.actorId = o.actorId end; return true end end,
            MarkProgress = function() return true end,
            Complete = function(id, r) local t = tasks[id]; if t then t.status, t.phase, t.completionReason = Status.COMPLETED, Status.COMPLETED, r; return true end end,
            Cancel = function(id) local t = tasks[id]; if t then t.status, t.phase = Status.CANCELLED, Status.CANCELLED; return true end end,
            Requeue = function(id) local t = tasks[id]; if t then t.status, t.phase, t.actorId = Status.WAITING_FOR_DOCTOR, Status.WAITING_FOR_DOCTOR, nil; return true end end,
        }

        package.loaded["PNC/Core/Production/WorkDefinition/PNC_WorkPolicy"] = {
            IsEnabled = function() return true end,
            GetPriority = function() return 50 end,
        }
        PNC.MedicalCareExecutor = { Internal = {} }
        local Executor = require "PNC/Medical/PNC_MedicalCareExecutor"

        -- 1. Dirty bandage on splinted fracture is treatable, requests MedicalCare on dirty transition, and healed dressing can be removed.
        do
            local frac = { id = "npc-frac", name = "Evan", alive = true, x = 10, y = 10, z = 0, tacticalClass = "colonist",
                inventory = { items = { b1 = { id = "b1", type = "Base.Bandage", stack = 2 } } }, runtime = {} }
            Wounds.Ensure(frac)
            frac.health.body.wounds.LowerLeg_L = { partId = "LowerLeg_L", type = "fracture", fractured = true, splinted = true,
                bandaged = true, bandageDirty = true, damage = 20, severity = 20 }
            T.equal(select(1, Wounds.FindTreatableWound(frac)), "LowerLeg_L", "dirty bandage on splinted fracture is still treatable")

            local swap = { id = "npc-swap", name = "Dana", alive = true, x = 10, y = 10, z = 0, tacticalClass = "colonist",
                inventory = { items = { b1 = { id = "b1", type = "Base.Bandage", stack = 1 } } }, runtime = {} }
            Wounds.Ensure(swap)
            Wounds.ApplyCombatDamage(swap, nil, { amount = 10, partId = "ForeArm_L", woundType = "laceration", attackerKind = "npc" })
            Wounds.Bandage(swap, "ForeArm_L", nowMs, { bandageType = "Base.Bandage", dirtyAfterWorldHours = 1.0 })
            medicalRequests = {}
            worldHours = worldHours + 2.0
            Wounds.Update(swap, nil, nowMs + 2000)
            T.truthy(#medicalRequests >= 1 and medicalRequests[#medicalRequests].source == "bandage_dirty",
                "dirty bandage transition submits MedicalCare request")
            T.truthy(Treatment.TryNPCBandage(swap, "ForeArm_L"), "NPC replaces own dirty bandage")
            T.equal(swap.health.body.wounds.ForeArm_L.bandageDirty, false, "replaced bandage is clean")
            local hasDirtyReturned = false
            for _, it in pairs(swap.inventory.items) do if it.type == "Base.BandageDirty" then hasDirtyReturned = true end end
            T.truthy(hasDirtyReturned, "replaced dirty bandage is returned to NPC inventory")

            -- Healed dressing cleanup check
            swap.health.body.wounds.ForeArm_L.dressingHealed = true
            local hPart, _, hKind = Wounds.FindRemovableHealedDressing(swap)
            T.equal(hPart, "ForeArm_L", "finds healed dressing ready for removal")
            T.equal(hKind, "bandage", "identifies healed dressing kind")
        end

        -- 2. Eligibility policy: companion needs FirstAid >= 3; non-companion treats same-faction only (even at FA=0).
        do
            local lowComp = { id = "comp-fa2", alive = true, tacticalClass = "colonist", skills = { FirstAid = 2 },
                affiliation = { factionID = "colony" }, inventory = { items = { b = { id = "b", type = "Base.Bandage", stack = 1 } } } }
            local hiComp = { id = "comp-fa3", alive = true, tacticalClass = "colonist", skills = { FirstAid = 3 },
                affiliation = { factionID = "colony" }, inventory = { items = { b = { id = "b", type = "Base.Bandage", stack = 2 } } } }
            local colPatient = { id = "comp-pat", name = "Eli", alive = true, tacticalClass = "colonist",
                affiliation = { factionID = "colony" }, health = { body = { wounds = { Hand_R = { partId = "Hand_R", type = "laceration", damage = 12 } } } }, runtime = {} }
            local bandAid = { id = "band-0", alive = true, tacticalClass = "neutral", skills = { FirstAid = 0 },
                affiliation = { factionID = "raiders" }, inventory = { items = { b = { id = "b", type = "Base.Bandage", stack = 1 } } } }
            local raiderAlly = { id = "raider-2", name = "Vex", alive = true, tacticalClass = "neutral",
                affiliation = { factionID = "raiders" }, runtime = {} }
            local otherFaction = { id = "other-1", alive = true, tacticalClass = "neutral",
                affiliation = { factionID = "scavengers" }, runtime = {} }

            T.truthy(Executor.CanAssistPatient(lowComp, colPatient, "npc"), "same-group companion with FirstAid=2 can perform assisted care using First Aid efficiency")
            T.truthy(Executor.CanAssistPatient(hiComp, colPatient, "npc"), "companion with FirstAid=3 can perform assisted care")
            T.truthy(Executor.CanAssistPatient(bandAid, raiderAlly, "npc"), "non-companion with FirstAid=0 can treat same-faction NPC")
            T.falsy(Executor.CanAssistPatient(bandAid, otherFaction, "npc"), "non-companion cannot treat different-faction NPC")
            T.falsy(Executor.CanAssistPatient(bandAid, playerObj, "player"), "non-friendly NPC cannot treat player")
            T.truthy(Executor.CanAssistPatient(lowComp, playerObj, "player"), "friendly companion with FirstAid=2 can treat player")
            T.truthy(Executor.CanAssistPatient(hiComp, playerObj, "player"), "friendly companion with FirstAid>=3 can treat player")
            -- Higher First Aid yields higher vanilla bandage life and faster treatment.
            local Dressing = require "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Dressing"
            local profile = Dressing.Profile("Base.Bandage") or { power = 4 }
            T.truthy(Dressing.Life(profile, 6) > Dressing.Life(profile, 0), "higher First Aid produces higher bandage life")
            T.truthy(PNC.Treatment.GetNPCBandageDuration(hiComp) < PNC.Treatment.GetNPCBandageDuration(lowComp), "higher First Aid bandages faster")
        end

        -- 3. Player dirty/open wound detection + live walk + animation + SetBandaged + EN/TL speech.
        do
            local dirtyPartState = { bandaged = true, dirty = true }
            local dirtyPlayerPart = T.javaObject({
                getIndex = function() return 0 end,
                getType = function() return "ForeArm_L" end,
                bandaged = function() return dirtyPartState.bandaged == true end,
                isBandageDirty = function() return dirtyPartState.dirty ~= false end,
                getBandageType = function() return "Base.Bandage" end,
                bleeding = function() return false end,
                scratched = function() return false end,
                isCut = function() return false end,
                bitten = function() return false end,
                isDeepWounded = function() return false end,
                getBurnTime = function() return 0 end,
            }, "BodyPart")
            playerState.parts = { dirtyPlayerPart }
            playerState.partStates = { dirtyPartState }

            local medic = {
                id = "medic-fa3", name = "Claire", alive = true, tacticalClass = "colonist",
                skills = { FirstAid = 3 }, affiliation = { factionID = "colony" },
                x = 6, y = 10, z = 0, runtime = {},
                inventory = { items = { b = { id = "b", type = "Base.Bandage", stack = 2 } } },
            }
            records["medic-fa3"] = medic
            bodies["medic-fa3"] = makeBody(6, 10, 0)

            local polled = Executor.PollInjuredPlayers(nowMs)
            T.equal(polled, 1, "injured/dirty-bandaged player creates MedicalCare task via coarse poller")
            local cands = Executor.GetCandidates("medic-fa3")
            T.equal(#cands, 1, "FirstAid=3 companion discovers player MedicalCare candidate")
            local assigned = Executor.Assign(cands[1])
            T.truthy(assigned ~= nil, "medic claims player treatment task")
            local lease = { leaseId = "l-pl-1", npcId = "medic-fa3", sourceRef = cands[1].sourceRef }
            leases[lease.leaseId] = lease
            T.truthy(Executor.Start(lease), "medic starts player care lease")

            deliveredSpeech = {}
            -- Step 1: travel into range
            Executor.Tick(lease)
            -- Step 2: already in range -> begins treatment (plays animation, sound, start dialogue)
            nowMs = nowMs + 50
            Executor.Tick(lease)
            T.equal(bodies["medic-fa3"].anim, "Loot", "medic plays bedside Loot animation on player forearm")
            T.equal(bodies["medic-fa3"].lastSound, "FirstAidApplyBandage", "medic plays bandaging SFX")
            T.truthy(#deliveredSpeech >= 1, "medic speaks when beginning player dirty-bandage swap")
            T.truthy(deliveredSpeech[1].speechEventID == "hk_mca_scd"
                or string.find(tostring(deliveredSpeech[1].speechEventID), "start_change_dirty", 1, true),
                "selects start_change_dirty dialogue variant")

            -- Step 3: finish treatment after duration
            nowMs = nowMs + 10000
            Executor.Tick(lease)
            T.truthy(#appliedPlayerBandages == 1, "applies clean bandage via Build 42 SetBandaged")
            T.truthy(#syncBodyPartCalls == 1, "syncs player bodyPart in MP")
            T.equal(dirtyPartState.dirty, false, "player bandage is now clean")
            T.truthy(#deliveredSpeech >= 2, "medic speaks completion line for player dirty-bandage swap")
            T.truthy(deliveredSpeech[2].speechEventID == "hk_mca_ccd"
                or string.find(tostring(deliveredSpeech[2].speechEventID), "complete_change_dirty", 1, true),
                "selects complete_change_dirty variant")

            -- 4. Non-companion same-faction NPC patches another factionmate + patient thanks reply.
            local raiderDoc = {
                id = "raider-helper", name = "Brick", alive = true, tacticalClass = "neutral", skills = { FirstAid = 0 },
                affiliation = { factionID = "raiders" }, x = 10, y = 10, z = 0, runtime = {},
                inventory = { items = { b = { id = "b", type = "Base.Bandage", stack = 2 } } },
            }
            local raiderPat = {
                id = "raider-pat", name = "Nora", alive = true, tacticalClass = "neutral",
                affiliation = { factionID = "raiders" }, x = 11, y = 10, z = 0, runtime = {},
                health = { current = 80, max = 100, state = "injured", body = { wounds = { Hand_L = { partId = "Hand_L", type = "laceration", damage = 12, bleedingRate = 0.02 } } } },
            }
            Wounds.Ensure(raiderPat)
            raiderPat.health.body.wounds.Hand_L = { partId = "Hand_L", type = "laceration", damage = 12, bleedingRate = 0.02 }
            records["raider-helper"], records["raider-pat"] = raiderDoc, raiderPat
            bodies["raider-helper"], bodies["raider-pat"] = makeBody(10, 10, 0), makeBody(11, 10, 0)
            local npcTask = {
                id = "t-npc-raider", patientKind = "npc", patientId = "raider-pat",
                status = Status.WAITING_FOR_DOCTOR, phase = Status.WAITING_FOR_DOCTOR,
                priority = 50, retryAt = 0, revision = 1, createdAt = nowMs, lastProgressAt = nowMs,
                policy = { requireItem = true },
            }
            tasks[npcTask.id] = npcTask
            local npcLease = { leaseId = "l-npc-1", npcId = "raider-helper", sourceRef = npcTask.id }
            leases[npcLease.leaseId] = npcLease
            deliveredSpeech = {}
            nowMs = nowMs + 5000
            T.truthy(Executor.Assign({ npcId = "raider-helper", sourceRef = npcTask.id }), "same-faction non-companion assigns")
            T.truthy(Executor.Start(npcLease), "same-faction non-companion starts lease")
            Executor.Tick(npcLease)
            nowMs = nowMs + 10000
            Executor.Tick(npcLease)
            T.equal(raiderPat.health.body.wounds.Hand_L.bandaged, true, "same-faction helper bandages teammate wound")
            T.truthy(#deliveredSpeech >= 3, "emits start, completion, and patient_thanks speech for NPC patient")
            T.truthy(deliveredSpeech[3].speechEventID == "hk_mca_thx"
                or string.find(tostring(deliveredSpeech[3].speechEventID), "patient_thanks", 1, true),
                "patient NPC emits thank-you reply")
        end
    end)

    T.test("bandage_context_menu", function()
        -- uses shared kernel T
        local CLIENT_ROOT = T.path("ProjectHoomans", "client", "")

        local function newMenu()
            local menu = { options = {} }
            function menu:addOption(name, target, callback)
                local option = { name = name, target = target, callback = callback }
                self.options[#self.options + 1] = option
                return option
            end
            function menu:getNew()
                return newMenu()
            end
            function menu:addSubMenu(option, child)
                option.subMenu = child
            end
            return menu
        end

        local registeredProvider
        local selected = {}
        local bandageItem = {}
        local ragItem = {}
        local player = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }

        PNC = {
            Const = { BANDAGE_RANGE = 3 },
            ContextHub = {
                RegisterProvider = function(provider)
                    registeredProvider = provider
                end,
            },
            Network = {
                ClientState = {
                    snapshots = {},
                    characterPayloads = {},
                },
            },
            NPCWounds = {
                Parts = {
                    Hand_R = { label = "Right Hand" },
                },
            },
            Treatment = {
                ListBandages = function()
                    return {
                        {
                            fullType = "Base.Bandage",
                            name = "Bandage",
                            count = 2,
                            item = bandageItem,
                        },
                        {
                            fullType = "Base.RippedSheets",
                            name = "Rag",
                            count = 3,
                            item = ragItem,
                        },
                    }
                end,
            },
            Client = {
                CanUseDebug = function() return false end,
                SendBandage = function(npcId, partId, debugFree, bandageType)
                    selected[#selected + 1] = {
                        npcId = npcId,
                        partId = partId,
                        debugFree = debugFree,
                        bandageType = bandageType,
                    }
                end,
            },
        }

        getText = function(key) return key end
        ISContextMenu = {
            getNew = function()
                return newMenu()
            end,
        }

        T.load(CLIENT_ROOT .. "PNC/UI/Context/PNC_BandageMenu.lua")
        T.load(CLIENT_ROOT
            .. "PNC/UI/Context/Providers/PNC_ContextProvider_Bandage.lua")

        local entry = {
            id = "npc_bandage_menu",
            x = 11,
            y = 10,
            z = 0,
            snapshot = {
                bodyHealth = {
                    wounds = {
                        Hand_R = {
                            type = "laceration",
                            bandaged = false,
                        },
                    },
                },
            },
        }
        local menu = newMenu()

        T.equal(registeredProvider.id, "bandage", "bandage provider registered")
        T.equal(registeredProvider.isEnabled(entry), true, "open wound enables provider")
        registeredProvider.addOptions(menu, entry, player)

        local woundOption = menu.options[1]
        T.equal(woundOption.name, "Bandage Right Hand (laceration)",
            "world context keeps wound-specific root")
        T.equal(woundOption.subMenu.options[1].name, "Bandage (2)",
            "world context groups bandage count")
        T.equal(woundOption.subMenu.options[2].name, "Rag (3)",
            "world context groups rag count")
        T.equal(woundOption.subMenu.options[2].itemForTexture, ragItem,
            "world context uses representative material icon")

        woundOption.subMenu.options[2].callback()
        T.equal(selected[1].npcId, "npc_bandage_menu", "selected npc")
        T.equal(selected[1].partId, "Hand_R", "selected wound")
        T.equal(selected[1].debugFree, false, "selected material is consumed")
        T.equal(selected[1].bandageType, "Base.RippedSheets",
            "selected material type reaches timed action")

        entry.x = 20
        menu = newMenu()
        registeredProvider.addOptions(menu, entry, player)
        T.equal(menu.options[1].notAvailable, true,
            "out-of-range wound action unavailable")
        T.equal(menu.options[1].subMenu.options[1].notAvailable, true,
            "out-of-range material unavailable")
    end)

    T.test("bandage_timed_action", function()
        -- uses shared kernel T
        local ACTION_PATH =
            T.path("ProjectHoomans", "client", "PNC/Actions/PNC_BandageAction.lua")

        local Base = {}
        function Base:derive()
            local child = {}
            child.__index = child
            return setmetatable(child, { __index = self })
        end
        function Base.new(class, character)
            return setmetatable({ character = character }, class)
        end
        function Base:setActionAnim(value) self.startedAnimation = value end
        function Base:setOverrideHandModels() end
        function Base:getJobDelta() return 0.5 end
        function Base.stop(self) self.baseStopped = true end
        function Base.perform(self) self.basePerformed = true end

        package.preload["TimedActions/ISBaseTimedAction"] = function()
            ISBaseTimedAction = Base
            return Base
        end

        local queued
        package.preload["TimedActions/ISTimedActionQueue"] = function()
            ISTimedActionQueue = {
                add = function(action) queued = action end,
            }
            return ISTimedActionQueue
        end

        local completed = {}
        local item = {
            setJobType = function(self, value) self.jobType = value end,
            setJobDelta = function(self, value) self.jobDelta = value end,
            getContainer = function() return {} end,
        }
        local inventory = {
            containsRecursive = function(_, candidate) return candidate == item end,
        }
        local body = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            isOnFloor = function() return false end,
        }
        local emitter = { isPlaying = function() return true end }
        local playedSound
        local npcVoiceEvent
        local rangeAllowed = true
        local player = {
            getInventory = function() return inventory end,
            getPerkLevel = function() return 4 end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            isDead = function() return false end,
            faceThisObject = function() end,
            shouldBeTurning = function() return false end,
            reportEvent = function(self, event) self.reportedEvent = event end,
            SetVariable = function(self, key, value)
                self.animationVariable = key .. "=" .. value
            end,
            playSound = function(_, sound)
                playedSound = sound
                return 7
            end,
            getEmitter = function() return emitter end,
            stopOrTriggerSound = function() end,
        }

        Perks = { Doctor = "Doctor" }
        Metabolics = { LightDomestic = "LightDomestic" }
        getText = function() return "Bandage" end

        PNC = {
            Const = { BANDAGE_RANGE = 3 },
            NPCVoice = {
                Triggers = {
                    Emit = function(patient, eventID)
                        npcVoiceEvent = { patient, eventID }
                        return true
                    end,
                },
            },
            Registry = {
                Get = function()
                    return {
                        id = "npc_timed",
                        alive = true,
                        healthState = "normal",
                        x = 0,
                        y = 0,
                        z = 0,
                    }
                end,
                GetLiveZombie = function() return body end,
            },
            Network = { ClientState = { snapshots = {} } },
            Treatment = {
                FindBandage = function() return item end,
                IsPlayerInBandageRange = function() return rangeAllowed end,
            },
            Client = {
                CompleteBandage = function(npcId, partId, debugFree, bandageType)
                    completed = { npcId, partId, debugFree, bandageType }
                end,
            },
        }

        T.load(ACTION_PATH)

        local ok, reason = PNCBandageAction.Queue(
            player, "npc_timed", "Hand_R", false, "Base.Bandage"
        )
        T.equal(ok, true, "queue action")
        T.equal(reason, "queued", "queue reason")
        T.truthy(queued, "timed action was not queued")
        T.equal(#completed, 0, "bandage completed before timed action")
        T.equal(queued.maxTime, 104, "First Aid duration")
        T.equal(queued:isValid(), true, "queued action validity")

        queued:start()
        T.equal(queued.startedAnimation, "Loot", "other-character treatment animation")
        T.equal(player.animationVariable, "LootPosition=Mid", "mid treatment pose")
        T.equal(player.reportedEvent, "EventLootItem", "treatment interaction event")
        T.equal(playedSound, "FirstAidApplyBandage", "vanilla bandage SFX")
        T.equal(npcVoiceEvent[1], body, "patient body was not passed to voice trigger")
        T.equal(npcVoiceEvent[2], "action.bandage", "bandage voice event was not emitted")
        T.equal(queued.useProgressBar, true, "vanilla loading bar enabled")
        T.equal(item.jobType, "Bandage", "item progress label")

        queued:update()
        T.equal(item.jobDelta, 0.5, "item loading progress")
        queued:perform()
        T.equal(completed[1], "npc_timed", "authoritative completion npc")
        T.equal(completed[2], "Hand_R", "authoritative completion body part")
        T.equal(completed[4], "Base.Bandage", "authoritative completion item type")
        T.equal(item.jobDelta, 0, "item progress reset")
        T.equal(queued.basePerformed, true, "timed action completion")

        rangeAllowed = false
        ok, reason = PNCBandageAction.Queue(
            player, "npc_timed", "Hand_R", false, "Base.Bandage"
        )
        T.equal(ok, false, "out-of-range action rejected before queue")
        T.equal(reason, "out_of_range", "out-of-range queue reason")

        local completionBeforeBlocked = completed
        local blockedAction = PNCBandageAction:new(
            player,
            "npc_timed",
            "Hand_R",
            item,
            false,
            "Base.Bandage"
        )
        blockedAction:perform()
        T.equal(completed, completionBeforeBlocked,
            "out-of-range completion reached authority")
        T.equal(blockedAction.basePerformed, true,
            "blocked timed action did not leave the queue")

        T.equal(
            PNCBandageAction.ResolveLootPosition("npc_timed", "Head"),
            "High",
            "head treatment pose"
        )
        T.equal(
            PNCBandageAction.ResolveLootPosition("npc_timed", "LowerLeg_R"),
            "Low",
            "lower-leg treatment pose"
        )
        T.equal(
            PNCBandageAction.ResolveLootPosition("npc_timed", "Torso_Upper"),
            "Mid",
            "torso treatment pose"
        )

        PNC.Registry.Get = function()
            return {
                id = "npc_timed",
                alive = true,
                healthState = "incapacitated",
                x = 0,
                y = 0,
                z = 0,
            }
        end
        T.equal(
            PNCBandageAction.ResolveLootPosition("npc_timed", "Head"),
            "Low",
            "downed patient overrides wound height"
        )
    end)

    T.test("bandage_visuals", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local humanVisual = {}
        local visuals = {}
        local addCalls = {}
        local bodyParts = {}
        local BodyPartType = {}

        function humanVisual:hasBodyVisualFromItemType(fullType)
            return visuals[fullType] == true
        end

        function humanVisual:removeBodyVisualFromItemType(fullType)
            if not visuals[fullType] then
                return nil
            end
            visuals[fullType] = nil
            return {}
        end

        for _, name in ipairs({
            "Head", "Neck",
        }) do
            local model = name == "Head"
                and "Base.Bandage_Head" or "Base.Bandage_Neck"
            bodyParts[name] = {
                getBandageModel = function()
                    return model
                end,
            }
        end

        function BodyPartType.FromString(name)
            return bodyParts[name]
        end

        PNC = {
            ClientPresenceSync = { Internal = {} },
            NPCWounds = {
                Parts = {
                    Head = { engine = "Head" },
                    Neck = { engine = "Neck" },
                },
                PartOrder = { "Head", "Neck" },
            },
        }
        _G.BodyPartType = BodyPartType

        local zombie = {
            getHumanVisual = function()
                return humanVisual
            end,
            addVisualBandage = function(_, bodyPart, bloody)
                local fullType = bodyPart:getBandageModel()
                    .. (bloody and "_Blood" or "")
                visuals[fullType] = true
                addCalls[#addCalls + 1] = fullType
            end,
            resetModelNextFrame = function() end,
        }

        local Bandages = T.load("ProjectHoomans", "client",
            "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_Bandages.lua")

        local snapshot = {
            id = "npc-test",
            liveBodyLease = "lease-1",
            bodyHealth = {
                wounds = {
                    Head = { bandaged = true, bandageDirty = false },
                },
            },
        }

        -- A wrap that existed before Hoomans took ownership remains managed by the
        -- base game after the Hoomans wound is cleared.
        visuals["Base.Bandage_Neck_Blood"] = true

        local changed = Bandages.Internal.SyncBandageVisuals(zombie, snapshot)
        T.truthy(changed, "clean head bandage is applied")
        T.truthy(visuals["Base.Bandage_Head"],
            "clean head visual is present")
        T.falsy(visuals["Base.Bandage_Head_Blood"],
            "clean head does not use blood visual")
        snapshot.bodyHealth.wounds.Neck = {
            bandaged = true,
            bandageDirty = false,
        }
        changed = Bandages.Internal.SyncBandageVisuals(zombie, snapshot)
        T.truthy(changed, "managed neck bandage supersedes natural bloody wrap")
        T.truthy(visuals["Base.Bandage_Neck"],
            "clean neck visual is present")
        T.falsy(visuals["Base.Bandage_Neck_Blood"],
            "natural bloody neck visual is hidden while managed")

        snapshot.bodyHealth.wounds.Neck = nil
        changed = Bandages.Internal.SyncBandageVisuals(zombie, snapshot)
        T.truthy(changed, "natural neck wrap is restored after wound disappears")
        T.falsy(visuals["Base.Bandage_Neck"],
            "managed clean neck visual is removed")
        T.truthy(visuals["Base.Bandage_Neck_Blood"],
            "natural bloody neck visual is restored")

        snapshot.bodyHealth.wounds.Head.bandageDirty = true
        changed = Bandages.Internal.SyncBandageVisuals(zombie, snapshot)
        T.truthy(changed, "dirty transition changes the head visual")
        T.falsy(visuals["Base.Bandage_Head"],
            "clean head visual is removed on dirty transition")
        T.truthy(visuals["Base.Bandage_Head_Blood"],
            "bloody head visual is present after dirty transition")

        snapshot.bodyHealth = nil
        changed = Bandages.Internal.SyncBandageVisuals(zombie, snapshot)
        T.falsy(changed, "incomplete health data does not clear visible wraps")
        T.truthy(visuals["Base.Bandage_Head_Blood"],
            "visible wrap is retained until health data is authoritative")

        snapshot.bodyHealth = { wounds = {} }
        changed = Bandages.Internal.SyncBandageVisuals(zombie, snapshot)
        T.truthy(changed, "healed wound removes the managed visual")
        T.falsy(visuals["Base.Bandage_Head_Blood"],
            "head visual is removed after wound disappears")
        T.equal(#addCalls, 4, "reconciliation does not duplicate bandage visuals")
    end)

    T.test("body_lifecycle_corpse_transfer", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function list(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
                remove = function(_, index) table.remove(values, index + 1) end,
            }
        end

        local source = { bodies = {} }
        local destination = { bodies = {} }
        local carryDestination = { bodies = {} }
        source.x, source.y, source.z = 10, 20, 0
        destination.x, destination.y, destination.z = 11, 20, 0
        carryDestination.x, carryDestination.y, carryDestination.z = 12, 20, 0
        local corpse = {
            x = 10, y = 20, z = 0,
            data = { clothing = "preserved", PNC_CorpseHaulToken = "haul:one" },
        }
        corpse.square = source
        corpse.current = source
        local setCurrentCalls = 0
        function corpse:getSquare() return self.current or self.square end
        function corpse:getCurrentSquare() return self.current end
        function corpse:getX() return self.x end
        function corpse:getY() return self.y end
        function corpse:getZ() return self.z end
        function corpse:setX(value) self.x = value end
        function corpse:setY(value) self.y = value end
        function corpse:setZ(value) self.z = value end
        function corpse:setCurrent(square)
            setCurrentCalls = setCurrentCalls + 1
            self.current = square
        end
        function corpse:setSquare(square) self.square = square end
        function corpse:removeFromWorld() end
        function corpse:removeFromSquare()
            if self.square then
                for index = #self.square.bodies, 1, -1 do
                    if self.square.bodies[index] == self then
                        table.remove(self.square.bodies, index)
                    end
                end
            end
            self.current = nil
        end
        function corpse:getModData() return self.data end

        function source:getDeadBodys() return list(self.bodies) end
        function source:getStaticMovingObjects() return list(self.bodies) end
        function destination:getDeadBodys() return list(self.bodies) end
        function destination:getStaticMovingObjects() return list(self.bodies) end
        function source:removeCorpse(item)
            item:removeFromSquare()
        end
        function source:addCorpse(item)
            local present = false
            for index = 1, #self.bodies do
                if self.bodies[index] == item then present = true end
            end
            if not present then self.bodies[#self.bodies + 1] = item end
        end
        function destination:removeCorpse(item)
            item:removeFromSquare()
        end
        function destination:addCorpse(item)
            local present = false
            for index = 1, #self.bodies do
                if self.bodies[index] == item then present = true end
            end
            if not present then self.bodies[#self.bodies + 1] = item end
        end
        function carryDestination:getDeadBodys() return list(self.bodies) end
        function carryDestination:getStaticMovingObjects() return list(self.bodies) end
        function carryDestination:removeCorpse(item)
            item:removeFromSquare()
        end
        function carryDestination:addCorpse(item)
            local present = false
            for index = 1, #self.bodies do
                if self.bodies[index] == item then present = true end
            end
            if not present then self.bodies[#self.bodies + 1] = item end
        end

        source.bodies[1] = corpse

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    if x == source.x and y == source.y and z == source.z then
                        return source
                    end
                    if x == destination.x and y == destination.y
                        and z == destination.z
                    then
                        return destination
                    end
                    if (x == carryDestination.x or x == 13)
                        and y == carryDestination.y
                        and z == carryDestination.z
                    then
                        return carryDestination
                    end
                    return nil
                end,
            }
        end

        PNC = { BodyLifecycle = { Internal = {} } }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_World.lua")
        local Internal = PNC.BodyLifecycle.Internal

        local original = corpse
        local originalData = corpse.data
        local moved, reason = Internal.moveCorpse(corpse, destination, 30, 40, 0)
        T.truthy(moved, "corpse transfer succeeds through the world boundary: "
            .. tostring(reason))
        T.equal(corpse, original, "corpse transfer preserves the engine object")
        T.equal(corpse.data, originalData, "corpse transfer preserves corpse mod data")
        T.equal(corpse.data.clothing, "preserved",
            "corpse transfer preserves corpse contents")
        T.equal(corpse.square, destination,
            "corpse transfer attaches the object to the destination square")
        T.equal(corpse.current, destination,
            "corpse transfer synchronizes the moving square")
        T.equal(corpse.x, 30.5, "corpse transfer writes the destination x")
        T.equal(corpse.y, 40.5, "corpse transfer writes the destination y")
        T.equal(#source.bodies, 0, "corpse transfer removes the source membership")
        T.equal(#destination.bodies, 1,
            "corpse transfer creates one destination membership")

        local followed, followReason = Internal.followCorpse(
            corpse, 12.25, 20.75, 0)
        T.truthy(followed, "visible carry follows the corpse across a tile: "
            .. tostring(followReason))
        T.equal(corpse.square, carryDestination,
            "visible carry updates corpse square membership")
        T.equal(corpse.current, carryDestination,
            "visible carry synchronizes the moving square")
        T.equal(corpse.x, 12.25, "visible carry preserves fractional x position")
        T.equal(corpse.y, 20.75, "visible carry preserves fractional y position")
        T.equal(#source.bodies, 0, "visible carry removes old tile membership")
        T.equal(#destination.bodies, 0, "visible carry leaves the prior tile")
        T.equal(#carryDestination.bodies, 1,
            "visible carry creates one new tile membership")

        local followedInTile, inTileReason = Internal.followCorpse(
            corpse, 12.75, 20.25, 0)
        T.truthy(followedInTile, "visible carry follows within the current tile: "
            .. tostring(inTileReason))
        T.equal(corpse.square, carryDestination,
            "within-tile carry keeps the existing square membership")
        T.equal(corpse.current, carryDestination,
            "within-tile carry keeps moving square ownership synchronized")
        T.equal(corpse.x, 12.75, "within-tile carry updates fractional x")
        T.equal(corpse.y, 20.25, "within-tile carry updates fractional y")
        T.equal(#carryDestination.bodies, 1,
            "within-tile carry does not duplicate the corpse membership")

        local movedAgain, movedAgainReason = Internal.followCorpse(
            corpse, 13.25, 20.25, 0)
        T.truthy(movedAgain, "repeated visible carry remains attached: "
            .. tostring(movedAgainReason))
        T.equal(#source.bodies, 0, "repeated carry leaves the original tile empty")
        T.equal(#destination.bodies, 0, "repeated carry leaves the first tile empty")
        T.equal(#carryDestination.bodies, 1,
            "repeated visible carry keeps exactly one membership")
    end)

    T.test("body_lifecycle_startup_deadline", function()
        -- uses shared kernel T
        local now = 1000
        local warnings = 0

        PNC = {
            BodyLifecycle = {
                Internal = {},
                StartupCleanup = {
                    begun = false,
                    active = false,
                    complete = false,
                    passes = 0,
                    quietPasses = 0,
                    startedAt = 0,
                    removed = 0,
                    settleUntil = 0,
                    nextMaterializeAt = 0,
                },
            },
            Core = {
                Now = function() return now end,
                LogInfo = function() end,
                LogWarn = function() warnings = warnings + 1 end,
            },
            Const = {
                BODY_SHELL_STARTUP_PASSES = 3,
                BODY_SHELL_STARTUP_SETTLE_MS = 1500,
                BODY_SHELL_STARTUP_MAX_WAIT_MS = 10000,
                BODY_SHELL_MAINTENANCE_MS = 1000,
            },
        }
        Events = {}

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Startup/"
                .. "PNC_BodyLifecycle_Startup_Coordinator.lua"
        )

        PNC.BodyLifecycle.BeginStartupBodyCleanup(1000, true)
        T.falsy(
            PNC.BodyLifecycle.IsStartupBodyCleanupComplete(),
            "startup cleanup became ready before its deadline"
        )

        now = 11001
        T.truthy(
            PNC.BodyLifecycle.IsStartupBodyCleanupComplete(),
            "startup cleanup remained fail-closed after its deadline"
        )
        T.truthy(
            PNC.BodyLifecycle.StartupCleanup.failedOpen == true,
            "startup deadline did not record the fail-open transition"
        )
        T.equal(warnings, 1, "startup fail-open warning count")
    end)

    T.test("character_health_context", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "client", "PNC/UI/CharacterWindow/")
        local BANDAGE_MENU_FILE =
            T.path("ProjectHoomans", "client", "PNC/UI/Context/PNC_BandageMenu.lua")

        package.preload["ISUI/ISContextMenu"] = function() return {} end

        local function newMenu()
            local menu = { options = {} }
            function menu:addOption(name, target, callback)
                local option = { name = name, target = target, callback = callback }
                self.options[#self.options + 1] = option
                return option
            end
            function menu:getNew()
                return newMenu()
            end
            function menu:addSubMenu(option, child)
                option.subMenu = child
            end
            return menu
        end

        local rootMenu
        ISContextMenu = {
            get = function(_, x, y)
                rootMenu = newMenu()
                rootMenu.x = x
                rootMenu.y = y
                return rootMenu
            end,
        }

        local sent = {}
        local debugSent = {}
        local bandageItem = {}
        PNC = {
            CharacterWindowTabs = {},
            CharacterWindowShared = {
                GetSnapshot = function(snapshot, payload) return payload and payload.snapshot or snapshot or {} end,
                Text = function(_, fallback) return fallback end,
            },
            Treatment = {
                ListBandages = function()
                    return { { fullType = "Base.Bandage", name = "Bandage", count = 2, item = bandageItem } }
                end,
            },
            NPCWounds = {
                PartOrder = { "Head", "Hand_R" },
                Parts = {
                    Head = { label = "Head" },
                    Hand_R = { label = "Right Hand" },
                },
            },
            Client = {
                CanUseDebug = function() return true end,
                SendBandage = function(npcId, partId, debugFree, bandageType)
                    sent[#sent + 1] = { npcId, partId, debugFree, bandageType }
                end,
                SendDebug = function(action, payload)
                    debugSent[#debugSent + 1] = { action = action, payload = payload }
                end,
            },
        }

        getSpecificPlayer = function() return {} end
        getGameTime = function()
            return { getWorldAgeHours = function() return 100 end }
        end

        T.load(BANDAGE_MENU_FILE)
        T.load(ROOT .. "PNC_CharacterWindow_Health.lua")

        local view = {
            npcId = "npc_health_menu",
            snapshot = { bodyHealth = { wounds = { Head = { type = "bite", bandaged = false } } } },
            payload = {},
            healthHitRegions = { { x = 10, y = 10, width = 40, height = 20, partId = "Head" } },
            getAbsoluteX = function() return 100 end,
            getAbsoluteY = function() return 200 end,
        }

        T.equal(PNC.CharacterWindowTabs.OnHealthRightMouseUp(view, 20, 15), true, "health right-click handled")
        T.equal(rootMenu.x, 120, "context absolute x")
        T.equal(rootMenu.y, 215, "context absolute y")
        T.equal(rootMenu.options[1].name, "Bandage", "vanilla bandage option")
        T.equal(rootMenu.options[1].subMenu.options[1].name, "Bandage (2)",
            "character menu groups bandages by type and count")
        T.equal(rootMenu.options[1].subMenu.options[1].itemForTexture, bandageItem, "actual item icon")

        rootMenu.options[1].subMenu.options[1].callback()
        T.equal(sent[1][1], "npc_health_menu", "standard bandage npc")
        T.equal(sent[1][2], "Head", "standard bandage part")
        T.equal(sent[1][3], false, "standard bandage consumes")
        T.equal(sent[1][4], "Base.Bandage", "selected bandage type")

        rootMenu.options[2].callback()
        T.equal(sent[2][3], true, "debug bandage no-consume flag")

        T.equal(rootMenu.options[3].name, "Debug Injury", "debug injury option")
        local damageMenu = rootMenu.options[3].subMenu
        T.equal(damageMenu.options[1].name, "Random Body Part", "random injury option")
        T.equal(damageMenu.options[2].name, "Injure Head", "clicked body-part injury")
        T.equal(damageMenu.options[3].name, "Choose Body Part", "specific body-part submenu")
        damageMenu.options[1].callback()
        T.equal(debugSent[1].action, "damage_part", "random injury action")
        T.equal(debugSent[1].payload.partId, nil, "random injury omits body part")
        damageMenu.options[2].callback()
        T.equal(debugSent[2].payload.partId, "Head", "clicked injury part")
        damageMenu.options[3].subMenu.options[2].callback()
        T.equal(debugSent[3].payload.partId, "Hand_R", "chosen injury part")

        T.equal(rootMenu.options[4].name, "Debug Infection", "debug infection option")
        local infectionMenu = rootMenu.options[4].subMenu
        T.equal(infectionMenu.options[1].name, "Status: NOT INFECTED", "infection status")
        infectionMenu.options[2].callback()
        T.equal(debugSent[4].action, "infection", "force infection action")
        T.equal(debugSent[4].payload.partId, "Head", "force infection selected part")
        T.equal(debugSent[4].payload.stage, "incubating", "force infection initial stage")
        infectionMenu.options[3].callback()
        T.equal(debugSent[5].payload.stage, "fever", "advance infection fever")
        T.equal(infectionMenu.options[6].name, "Clear Knox Infection", "infection clear option")
        T.equal(infectionMenu.options[6].notAvailable, true, "healthy infection clear disabled")

        view.snapshot.bodyHealth.infection = { active = true, stage = "incubating" }
        T.equal(PNC.CharacterWindowTabs.OnHealthRightMouseUp(view, 20, 15), true,
            "infected health debug menu")
        infectionMenu = rootMenu.options[4].subMenu
        T.equal(infectionMenu.options[6].notAvailable, false, "infected clear enabled")
        infectionMenu.options[6].callback()
        T.equal(debugSent[6].action, "clear_infection", "clear infection action")
        T.equal(debugSent[6].payload.id, "npc_health_menu", "clear infection npc")

        view.snapshot.bodyHealth.wounds.Head = {
            type = "bite",
            bandaged = true,
            bandageDirty = false,
            dirtyAtWorldHour = 100.02,
            damage = 8,
            bandageInitialDamage = 12,
            bandageHealedPoints = 4,
            healRatePerWorldHour = 2,
        }
        T.equal(PNC.CharacterWindowTabs.OnHealthRightMouseUp(view, 20, 15), true,
            "bandaged health debug menu")
        T.equal(rootMenu.options[1].name, "Debug Bandage State", "bandage debug submenu")
        T.equal(rootMenu.options[1].subMenu.options[1].name,
            "Status: clean, 0.020 world h remaining", "bandage dirty timer status")
        rootMenu.options[1].subMenu.options[2].callback()
        T.equal(debugSent[7].action, "bandage_almost_dirty", "almost-dirty action")
        T.equal(debugSent[7].payload.partId, "Head", "almost-dirty selected part")

        view.snapshot.bodyHealth.wounds = {}
        view.healthHitRegions = {}
        T.equal(PNC.CharacterWindowTabs.OnHealthRightMouseUp(view, 70, 70), true, "blank health debug menu")
        T.equal(rootMenu.options[1].name, "Debug Injury", "blank health menu only offers debug injury")
        T.equal(rootMenu.options[2].name, "Debug Infection", "blank health menu offers infection debug")

        local healthUISource = T.read(
            "ProjectHoomans", "client", "PNC/UI/CharacterWindow/PNC_CharacterWindow_Health.lua"
        )
        T.truthy(string.find(healthUISource, "media/ui/BodyDamage/", 1, true), "vanilla body-damage textures are not used")
        T.truthy(string.find(healthUISource, '"_bandage_"', 1, true), "vanilla bandage overlays are not used")
        T.truthy(string.find(healthUISource, '"_bite_"', 1, true), "vanilla bite overlays are not used")
        T.truthy(not string.find(healthUISource, "bps_node_diamond", 1, true), "generic wound diamonds returned")
        T.truthy(not string.find(healthUISource, "HP %.1f / %.1f", 1, true),
            "numeric HP returned to the health panel")
        T.truthy(string.find(healthUISource, "DEBUG Dirty in:", 1, true),
            "bandage dirty timer diagnostics missing")
        T.truthy(string.find(healthUISource, "DEBUG Healed:", 1, true),
            "bandage healing-point diagnostics missing")
    end)

    T.test("character_health_render", function()
        -- uses shared kernel T
        package.preload["ISUI/ISContextMenu"] = function() return {} end

        PNC = {
            CharacterWindowTabs = {},
            CharacterWindowShared = {
                GetSnapshot = function(snapshot, payload)
                    return payload and payload.snapshot or snapshot or {}
                end,
                GetMedicalActivity = function(snapshot, payload)
                    local resolved = payload and payload.snapshot or snapshot or {}
                    local state = resolved.treatmentState
                    if not state or state.phase == "idle" then return nil end
                    return {
                        source = "self",
                        label = "Self-bandaging",
                        partId = state.partId,
                        bandageName = state.bandageName,
                    }
                end,
                Text = function(_, fallback) return fallback end,
                Clamp = function(value, minimum, maximum)
                    value = tonumber(value) or 0
                    return math.max(minimum, math.min(maximum, value))
                end,
            },
            NPCWounds = {
                PartOrder = { "Head" },
                Parts = {
                    Head = {
                        id = "Head", label = "Head", weight = 1,
                        x = 0.5, y = 0.08,
                    },
                },
                DescribeWoundHealing = function(wound)
                    local initial = tonumber(wound and wound.initialDamage) or 20
                    local rem = tonumber(wound and wound.damage) or 10
                    return {
                        status = "healing",
                        healed = math.max(0, initial - rem),
                        initial = initial,
                        remaining = rem,
                        ratePerHour = 1.5,
                        etaHours = rem / 1.5,
                    }
                end,
            },
            NeedsDefinitions = {
                CONSEQUENCES = { criticalThreshold = 0.84 },
                WHOLE_BODY_AILMENT_ORDER = {
                    "starvation", "dehydration", "knox_fever", "blood_loss",
                },
                WHOLE_BODY_AILMENTS = {
                    starvation = {
                        id = "starvation", needType = "hunger",
                        label = "Starvation", cause = "Hunger",
                        labelKey = "Starvation", causeKey = "Hunger",
                    },
                    dehydration = {
                        id = "dehydration", needType = "thirst",
                        label = "Dehydration", cause = "Thirst",
                        labelKey = "Dehydration", causeKey = "Thirst",
                    },
                    knox_fever = {
                        id = "knox_fever", label = "Fever",
                        labelKey = "Fever", severityProgression = "building",
                    },
                    blood_loss = {
                        id = "blood_loss", label = "Losing blood",
                        labelKey = "Losing blood", displayMode = "flavor",
                        cause = "Active bleeding", causeKey = "Active bleeding",
                    },
                },
                GetLevel = function(_, value)
                    return tonumber(value) >= 0.84 and "CRITICAL" or "NORMAL"
                end,
            },
            Client = { CanUseDebug = function() return true end },
        }
        UIFont = { Small = "Small" }
        PsychopatzCore = {
            UI = {
                Layout = {
                    Ellipsize = function(value) return value end,
                },
            },
        }
        getTexture = function() return nil end
        getTextManager = function()
            return { getFontHeight = function() return 14 end }
        end

        T.load(T.path("ProjectHoomans", "client", "PNC/UI/CharacterWindow/PNC_CharacterWindow_Health.lua"))

        local drawn = {}
        local drawCalls = {}
        local view = {
            width = 500,
            height = 500,
            healthHitRegions = {},
            drawText = function(_, value, x, y, r, g, b, a, font)
                drawn[#drawn + 1] = tostring(value)
                drawCalls[#drawCalls + 1] = {
                    x = x, y = y, r = r, g = g, b = b, a = a, font = font,
                }
            end,
            drawTextureScaled = function() end,
        }
        local itemIcons = {}
        PNC.Treatment = { GetBandageDisplayName = function(fullType) return fullType end }
        instanceItem = function(fullType)
            return { getTex = function() return fullType end }
        end
        view.drawTextureScaled = function(_, texture) itemIcons[texture] = true end

        local snapshot = {
            hpCurrent = 42,
            hpMax = 100,
            healthState = "normal",
            bodyHealth = {
                wounds = {
                    Head = {
                        type = "scratch",
                        damage = 2,
                        severity = 2,
                        bandaged = true,
                        bandageName = "Bandage",
                        bandageHealedPoints = 1,
                        bandageInitialDamage = 3,
                        healRatePerWorldHour = 1,
                        dirtyAtWorldHour = 1,
                    },
                },
                wholeBodyAilments = {
                    starvation = { severity = 0.75 },
                    dehydration = { severity = 1 },
                    knox_fever = { severity = 0.60 },
                    blood_loss = { active = true, flavorOnly = true },
                },
            },
            needs = { hunger = 0.90, thirst = 0.91, fatigue = 0 },
            treatmentState = {
                phase = "bandaging",
                partId = "Head",
                bandageName = "Bandage",
            },
        }

        PNC.CharacterWindowTabs.RenderHealth(view, snapshot, {}, 0)
        local wound = snapshot.bodyHealth.wounds.Head
        wound.bandageType = "Base.AlcoholRippedSheets"
        wound.splinted = true
        wound.splintItem = "Base.WoodenStick2"
        PNC.CharacterWindowTabs.RenderHealth(view, snapshot, {}, 0)
        T.truthy(itemIcons["Base.AlcoholRippedSheets"], "health window displays the applied item's icon")
        T.truthy(itemIcons["Base.WoodenStick2"], "health window displays the splint support icon")
        wound.bandageDirty = true
        wound.spentBandageType = "Base.RippedSheetsDirty"
        PNC.CharacterWindowTabs.RenderHealth(view, snapshot, {}, 0)
        T.truthy(itemIcons["Base.RippedSheetsDirty"], "health window switches to spent dressing icon")
        local text = table.concat(drawn, "\n")
        T.contains(text, "Whole Body", "health details identify the whole body")
        T.contains(text, "Starvation: 75% | Hunger: 90% (CRITICAL) - RECOVERING",
            "health details identify recovering starvation")
        T.contains(text, "Dehydration: 100% | Thirst: 91% (CRITICAL) - DAMAGE ACTIVE",
            "health details identify active dehydration damage")
        T.contains(text, "Fever: 60% - BUILDING",
            "health details identify Knox fever progression")
        T.contains(text, "Losing blood - Active bleeding",
            "health details show bleeding without a percentage")
        T.contains(text, "Medical Activity", "health details show medical activity")
        T.contains(text, "Self-bandaging | Head | Bandage: Bandage",
            "health details show self-treatment target")
        T.contains(text, "DEBUG Cure:",
            "health details render debug healing text")
        for i = 1, #drawCalls do
            T.equal(type(drawCalls[i].a), "number",
                "health drawText call " .. tostring(i) .. " has numeric alpha")
        T.equal(drawCalls[i].font, UIFont.Small,
                "health drawText call " .. tostring(i) .. " passes font after alpha")
        end
        PNC.Client.CanUseDebug = function() return false end
        local wholeBodyRegion
        for i = 1, #view.healthHitRegions do
            if view.healthHitRegions[i].partId == "WholeBody" then
                wholeBodyRegion = view.healthHitRegions[i]
                break
            end
        end
        T.truthy(wholeBodyRegion, "whole-body detail is a selectable health region")
        local region = wholeBodyRegion
        T.falsy(PNC.CharacterWindowTabs.OnHealthRightMouseUp(view,
            region.x + 1, region.y + 1),
            "whole-body ailment does not open a bandage menu")
    end)

    T.test("companion_mirror_sit_and_needs", function()
        -- Companion mirror-sitting, leader moodle detection + follow-through acknowledgment,
        -- and actor-agnostic follower-to-leader need requests with Yes/No branching smoke test.
        package.path = "./tests/?.lua;./tests/?/init.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/?.lua;" .. package.path

        -- uses shared kernel T

        local simNow = 200000
        local spoken = {}
        local spokenMeta = {}
        local relEffects = {}
        local startedScenes = {}
        local stoppedScenes = {}

        _G.MoodleType = {
            ENDURANCE = "ENDURANCE",
            TIRED = "TIRED",
            HUNGRY = "HUNGRY",
            THIRST = "THIRST",
            HEAVY_LOAD = "HEAVY_LOAD",
            PAIN = "PAIN",
            SICK = "SICK",
            FOOD_EATEN = "FOOD_EATEN",
        }

        local playerMoodles = {}
        local playerSitting = false
        local player = {
            x = 10, y = 10, z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getUsername = function() return "Rick" end,
            getDisplayName = function() return "Rick" end,
            getOnlineID = function() return 1 end,
            isDead = function() return false end,
            isSitting = function() return playerSitting end,
            getVehicle = function() return nil end,
            getMoodles = function()
                return {
                    getMoodleLevel = function(_, key) return playerMoodles[key] or 0 end,
                }
            end,
        }

        local followerA = {
            id = "npc_follower_1", name = "Daryl", alive = true, presenceState = "live",
            x = 11, y = 10, z = 0,
            orderSpec = { kind = "follow" },
            needs = { fatigue = 0.1, hunger = 0.1, thirst = 0.1, endurance = 0.9 },
            runtime = { followOrderActive = true },
        }
        local followerABody = { x = 11, y = 10, z = 0 }

        local npcLeader = {
            id = "npc_boss", name = "Negan", alive = true, presenceState = "live",
            x = 50, y = 50, z = 0,
            needs = { fatigue = 0.1, hunger = 0.1, thirst = 0.1 },
            runtime = {},
        }
        local npcSquadMember = {
            id = "npc_grunt", name = "Simon", alive = true, presenceState = "live",
            x = 51, y = 50, z = 0,
            leaderId = "npc_boss",
            needs = { fatigue = 0.80, hunger = 0.1, thirst = 0.1 },
            runtime = {},
        }
        local npcGruntBody = { x = 51, y = 50, z = 0 }

        local allRecords = { followerA, npcLeader, npcSquadMember }
        local bodies = {
            [followerA.id] = followerABody,
            [npcSquadMember.id] = npcGruntBody,
        }

        _G.PNC = {
            Core = {
                Now = function() return simNow end,
                NowWorldAgeHours = function() return 12.5 end,
            },
            Const = { PRESENCE_LIVE = "live", ORDER_FOLLOW = "follow" },
            SpatialIndex = {
                QueryNPCs = function() return allRecords end,
            },
            Registry = {
                Get = function(id)
                    for _, r in ipairs(allRecords) do
                        if tostring(r.id) == tostring(id) then return r end
                    end
                    return nil
                end,
                GetLiveZombie = function(id) return bodies[id] end,
                ForEach = function(fn)
                    for _, r in ipairs(allRecords) do fn(r) end
                end,
            },
            BehaviorCommon = {
                GetOwner = function(rec)
                    if rec and rec.id == followerA.id then return player end
                    return nil
                end,
                HaltMovement = function() end,
            },
            AnimationScenes = {
                Start = function(rec, _, sceneId)
                    rec.runtime = rec.runtime or {}
                    rec.runtime.animationScene = { id = sceneId }
                    startedScenes[#startedScenes + 1] = { id = rec.id, sceneId = sceneId }
                    return true
                end,
                Stop = function(rec, _, reason)
                    if rec.runtime then
                        rec.runtime.animationScene = nil
                        if rec.runtime.companionMirrorSit then
                            rec.runtime.companionMirrorSit.active = false
                        end
                    end
                    stoppedScenes[#stoppedScenes + 1] = { id = rec.id, reason = reason }
                    return true
                end,
            },
            LiveBodyControl = { Internal = { PRESENTATION_NATIVE_RESET_STATES = {} } },
            Relationships = {
                ApplyConversationEffect = function(actorId, targetKey, eff)
                    relEffects[#relEffects + 1] = { actorId = actorId, targetKey = targetKey, approval = eff.approval, memoryType = eff.memoryType }
                    return true
                end,
            },
            ConvoEngine = {
                DialogueBeats = {},
                ConversationDirector = {
                    RegisterTopicAxis = function() return true end,
                    SelectSuggestionForNPC = function(_, _, frontier)
                        -- Deterministic: pick YES (first entry)
                        return frontier[1], 20
                    end,
                    EvaluateStanceImpact = function(speaker, addressee, _, topic, act)
                        relEffects[#relEffects + 1] = { actorId = speaker.id, targetKey = "npc:" .. tostring(addressee.id), approval = act == "ACCEPT" and 2 or -2, memoryType = topic }
                        return {}
                    end,
                },
                SpeechTransport = {
                    ResolveLine = function(speaker, spec)
                        local urgency = spec.context and spec.context.needUrgency or ""
                        spokenMeta[#spokenMeta + 1] = {
                            speakerId = tostring(speaker.id),
                            poolID = tostring(spec.poolID),
                            role = tostring(spec.role),
                            needUrgency = tostring(urgency),
                            addressee = tostring(spec.tokens["listener.name"]),
                        }
                        return tostring(speaker.id) .. ":" .. tostring(spec.poolID) .. ":" .. tostring(spec.role) .. ":" .. tostring(spec.tokens["listener.name"]), { poolID = spec.poolID }
                    end,
                    Deliver = function(_, _, opts)
                        spoken[#spoken + 1] = opts.text
                        return 1
                    end,
                },
            },
        }

        require "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_State_Presentation"
        require "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_MirrorSit"
        require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_CompanionNeeds"

        local MirrorSit = PNC.BehaviorCompanion.Internal.MirrorSit
        local Beats = PNC.ConvoEngine.DialogueBeats

        -- 1) Leader moodle detection (player exhausted -> companion suggests sitting)
        playerMoodles = { ENDURANCE = 3 }
        playerSitting = false
        local acted1 = Beats.CheckCompanionNeeds(simNow)
        T.equal(acted1, true, "companion detects exhausted player moodle and suggests sitting")
        T.truthy(string.find(spoken[#spoken], "suggest_sit:Rick", 1, true) ~= nil, "spoke suggest_sit line to Rick")

        -- 2) Player sits down -> companion mirrors sit AND acknowledges follow-through!
        playerSitting = true
        MirrorSit.TryStart(followerA, followerABody, player, 1.5, { ownerMoving = false }, nil, false, nil, simNow + 500)
        T.truthy(string.find(spoken[#spoken], "ack_sit:Rick", 1, true) ~= nil, "companion acknowledges player sitting down after suggestion")
        T.truthy(#relEffects >= 1 and relEffects[#relEffects].memoryType == "companion_advice_followed", "positive relationship delta on advice followed")

        -- After reaction jitter, follower starts ambient.companion.sitGround and LiveBodyControl.IsSeated == true
        local sat = MirrorSit.TryStart(followerA, followerABody, player, 1.5, { ownerMoving = false }, nil, false, nil, simNow + 2500)
        T.equal(sat, true, "follower sits down to mirror seated player")
        T.equal(PNC.LiveBodyControl.IsSeated(followerA), true, "LiveBodyControl.IsSeated recognizes companion mirror sit")

        -- Player stands up -> OnSceneTick stands follower up immediately
        playerSitting = false
        local staySeated = MirrorSit.OnSceneTick(followerA, followerABody, followerA.runtime.animationScene, simNow + 3000)
        T.equal(staySeated, false, "follower stands up when player stands up")
        T.equal(PNC.LiveBodyControl.IsSeated(followerA), false, "LiveBodyControl.IsSeated clears when stood up")

        -- 3) Follower-to-player need request with Yes/No branching
        playerMoodles = {}
        followerA.needs.fatigue = 0.55
        simNow = simNow + 20000
        local acted2 = Beats.CheckCompanionNeeds(simNow)
        T.equal(acted2, true, "exhausted follower asks player for a break")
        T.truthy(string.find(spoken[#spoken], "request_sit:Rick", 1, true) ~= nil, "spoke request_sit to player")

        local choices = Beats.BuildPlayerNeedRequestChoices(player, followerA.id, simNow)
        T.truthy(type(choices) == "table" and #choices == 2, "exposes Yes and No branching choices for player")
        T.equal(choices[1].intent, "ACCEPT", "first choice is ACCEPT (Yes)")
        T.equal(choices[2].intent, "REFUSE", "second choice is REFUSE (No)")

        -- Player chooses YES -> follower takes break sit and replies gratefully
        local okYes, resYes = Beats.TryResolvePlayerNeedReply(player, followerA.id, "yes", simNow + 1000)
        T.equal(okYes, true, "player Yes reply resolves pending need request")
        T.equal(resYes.approved, true, "decision recorded as approved")
        T.truthy((followerA.runtime.companionBreakSitUntil or 0) > simNow + 1000, "follower granted break sit lease")
        T.truthy(string.find(spoken[#spoken], "requester_approved:Rick", 1, true) ~= nil, "follower thanks player")

        -- Player chooses NO on a hunger request -> follower reacts and relationship drops
        followerA.needs.fatigue = 0.10
        followerA.needs.hunger = 0.85
        followerA.runtime.companionBreakSitUntil = nil
        simNow = simNow + 20000
        Beats.CheckCompanionNeeds(simNow)
        T.truthy(string.find(spoken[#spoken], "request_eat:Rick", 1, true) ~= nil, "hungry follower asks player to eat")
        local okNo, resNo = Beats.TryResolvePlayerNeedReply(player, followerA.id, "no", simNow + 1000)
        T.equal(okNo, true, "player No reply resolves pending need request")
        T.equal(resNo.approved, false, "decision recorded as denied")
        T.truthy(string.find(spoken[#spoken], "requester_denied:Rick", 1, true) ~= nil, "follower reacts to denial")
        T.truthy(relEffects[#relEffects].approval < 0, "denying urgent need applies negative approval delta")

        -- 4) Actor-agnostic NPC-to-NPC group leader need request!
        followerA.needs.hunger = 0.1
        simNow = simNow + 20000
        local beforeCount = #spoken
        local acted3 = Beats.CheckCompanionNeeds(simNow)
        T.equal(acted3, true, "NPC squad member asks NPC group leader for rest")
        local sawReq, sawLeaderApprove, sawGruntApproved = false, false, false
        for i = beforeCount + 1, #spoken do
            if string.find(spoken[i], "npc_grunt:semantic.companion.need_request:request_sleep:Negan", 1, true) then sawReq = true end
            if string.find(spoken[i], "npc_boss:semantic.companion.need_request:leader_approve:Simon", 1, true) then sawLeaderApprove = true end
            if string.find(spoken[i], "npc_grunt:semantic.companion.need_request:requester_approved:Negan", 1, true) then sawGruntApproved = true end
        end
        T.equal(sawReq, true, "NPC follower asked NPC group leader")
        T.equal(sawLeaderApprove, true, "NPC group leader autonomously replied Yes")
        T.equal(sawGruntApproved, true, "NPC follower reacted to NPC leader approval")

        -- 5) Intensity classification (light / medium / critical)
        T.equal(Beats.ClassifyNeedIntensity("hunger", 0.30), "light", "hunger 0.30 classifies as light")
        T.equal(Beats.ClassifyNeedIntensity("hunger", 0.55), "medium", "hunger 0.55 classifies as medium")
        T.equal(Beats.ClassifyNeedIntensity("hunger", 1.00), "critical", "hunger 1.00 classifies as critical")
        T.equal(Beats.ClassifyNeedIntensity("hunger", 0.20, 0.50), "critical", "starvation ailment forces critical")
        T.equal(Beats.ClassifyNeedIntensity("cold", 0, 0.20), "light", "cold 0.20 classifies as light")
        T.equal(Beats.ClassifyNeedIntensity("cold", 0, 0.50), "medium", "cold 0.50 classifies as medium")
        T.equal(Beats.ClassifyNeedIntensity("cold", 0, 1.00), "critical", "cold 1.00 classifies as critical")

        -- 6) Standalone starving + injured colonist (no follow order, no leader) voices critical self_eat
        --    AND nearby calm NPC reassures them with reassure_eat!
        _G.getSpecificPlayer = function() return player end
        local starvingColonist = {
            id = "npc_sam", name = "Sam", alive = true, presenceState = "live",
            x = 12, y = 10, z = 0,
            health = {
                state = "injured",
                body = {
                    wholeBodyAilments = {
                        starvation = { severity = 1.0 },
                        cold = { severity = 1.0 },
                    },
                },
            },
            needs = { fatigue = 0.1, hunger = 1.0, thirst = 0.1 },
            runtime = {},
        }
        allRecords[#allRecords + 1] = starvingColonist
        npcSquadMember.needs.fatigue = 0.1
        simNow = simNow + 20000
        local beforeSam = #spokenMeta
        local acted4 = Beats.CheckCompanionNeeds(simNow)
        T.equal(acted4, true, "standalone starving+injured colonist voices self_eat need")
        T.equal(spokenMeta[beforeSam + 1].speakerId, "npc_sam", "Sam spoke his first-person need")
        T.equal(spokenMeta[beforeSam + 1].role, "self_eat", "standalone colonist uses self_eat role")
        T.equal(spokenMeta[beforeSam + 1].needUrgency, "critical", "100% starvation routes to critical intensity")
        T.truthy(spokenMeta[beforeSam + 2] ~= nil, "nearby NPC responded with reassurance")
        T.equal(spokenMeta[beforeSam + 2].speakerId, "npc_follower_1", "nearby teammate Daryl reassured Sam")
        T.equal(spokenMeta[beforeSam + 2].role, "reassure_eat", "reassurance uses reassure_eat role")
        T.equal(spokenMeta[beforeSam + 2].needUrgency, "critical", "reassurance matches critical intensity")
        T.equal(spokenMeta[beforeSam + 2].addressee, "Sam", "reassurance addresses Sam")

        -- 7) Escalation from light -> critical bypasses lower-tier cooldown
        local escalatingNpc = {
            id = "npc_esc", name = "Glenn", alive = true, presenceState = "live",
            x = 12, y = 11, z = 0,
            needs = { fatigue = 0.1, hunger = 0.30, thirst = 0.1 },
            runtime = {},
        }
        starvingColonist.needs.hunger = 0.0
        starvingColonist.health.body.wholeBodyAilments = {}
        allRecords[#allRecords + 1] = escalatingNpc
        simNow = simNow + 20000
        local beforeLight = #spokenMeta
        local actedLight = Beats.CheckCompanionNeeds(simNow)
        T.equal(actedLight, true, "light hunger triggers self_eat")
        T.equal(spokenMeta[beforeLight + 1].speakerId, "npc_esc", "Glenn spoke light hunger")
        T.equal(spokenMeta[beforeLight + 1].needUrgency, "light", "first trigger is light intensity")

        escalatingNpc.needs.hunger = 0.95
        simNow = simNow + 15000 -- still inside 150s light cooldown, but escalated to critical!
        local beforeCrit = #spokenMeta
        local actedCrit = Beats.CheckCompanionNeeds(simNow)
        T.equal(actedCrit, true, "escalation from light to critical bypasses lower-tier cooldown")
        T.equal(spokenMeta[beforeCrit + 1].speakerId, "npc_esc", "Glenn spoke critical hunger")
        T.equal(spokenMeta[beforeCrit + 1].needUrgency, "critical", "escalated trigger is critical intensity")

        -- 8) Third-person companion -> player (and NPC -> NPC) suggest_* still works with zero conflict
        escalatingNpc.needs.hunger = 0.0
        playerMoodles = { HUNGRY = 4 }
        simNow = simNow + 20000
        local beforePlayerSuggest = #spokenMeta
        local actedPlayerCrit = Beats.CheckCompanionNeeds(simNow)
        T.equal(actedPlayerCrit, true, "companion still performs third-person check on critically hungry player")
        T.equal(spokenMeta[beforePlayerSuggest + 1].poolID, "semantic.companion.moodle_suggest", "uses third-person moodle_suggest pool")
        T.equal(spokenMeta[beforePlayerSuggest + 1].role, "suggest_eat", "uses third-person suggest_eat role")
        T.equal(spokenMeta[beforePlayerSuggest + 1].needUrgency, "critical", "level-4 HUNGRY maps to critical third-person suggest")
        T.equal(spokenMeta[beforePlayerSuggest + 1].addressee, "Rick", "addresses player Rick")

        -- 9) Knox Virus staged progression, frequent sneeze/growl SFX+anim, teammate reaction, and 3-stance branching
        local performedFX = {}
        PNC.ConvoEngine.SpeechPerformance = {
            Perform = function(rec, spec)
                performedFX[#performedFX + 1] = { id = rec.id, anim = spec.anim, voice = spec.voice }
                return true
            end,
        }
        playerMoodles = {}
        simNow = simNow + 100000 -- expire prior player eat suggestion watch
        local knoxNpc = {
            id = "npc_jim", name = "Jim", alive = true, presenceState = "live",
            x = 12, y = 12, z = 0,
            health = {
                state = "injured",
                body = {
                    infection = { active = true, stage = "terminal", progress = 0.92 },
                    wholeBodyAilments = { knox_fever = { severity = 0.92 } },
                },
            },
            needs = { fatigue = 0.1, hunger = 0.1, thirst = 0.1 },
            runtime = {},
        }
        allRecords[#allRecords + 1] = knoxNpc
        simNow = simNow + 20000
        local beforeKnox = #spokenMeta
        local actedKnox = Beats.CheckCompanionNeeds(simNow)
        T.equal(actedKnox, true, "terminal Knox NPC triggers staged distress + reaction")
        T.truthy(#performedFX >= 1 and (performedFX[#performedFX].voice == "zombie_growl" or performedFX[#performedFX].voice == "zombie_snarl"),
            "terminal Knox plays zombie growl/snarl SFX + anim via SpeechPerformance")
        T.equal(spokenMeta[beforeKnox + 1].speakerId, "npc_jim", "Jim spoke critical Knox distress")
        T.equal(spokenMeta[beforeKnox + 1].role, "self_knox_critical", "terminal Knox uses self_knox_critical role")
        T.truthy(spokenMeta[beforeKnox + 2] ~= nil and spokenMeta[beforeKnox + 2].role == "react_knox_critical",
            "nearby NPC reacts to terminal Knox with react_knox_critical")

        local knoxChoices = Beats.BuildPlayerNeedRequestChoices(player, knoxNpc.id, simNow)
        T.truthy(type(knoxChoices) == "table" and #knoxChoices == 3, "exposes 3-stance Knox branching dialogue choices for player")
        T.equal(knoxChoices[1].stance, "stance_positive", "first Knox choice is positive/comfort")
        T.equal(knoxChoices[2].stance, "stance_neutral", "second Knox choice is neutral/distance")
        T.equal(knoxChoices[3].stance, "stance_negative", "third Knox choice is negative/confront")

        local okKnoxReply, resKnoxReply = Beats.TryResolvePlayerNeedReply(player, knoxNpc.id, "comfort", simNow + 1000)
        T.equal(okKnoxReply, true, "player comfort reply resolves pending Knox branch")
        T.equal(resKnoxReply.stance, "comfort", "resolved stance is comfort")
        T.equal(spokenMeta[#spokenMeta].role, "knox_reply_comfort", "infected NPC replies with knox_reply_comfort")
        T.truthy(relEffects[#relEffects].approval > 0, "comforting infected NPC applies positive approval delta")

        print("pnc_companion_mirror_sit_and_needs_smoke: OK")
    end)

    T.test("corpse_awareness", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
        )
        local now = 60000
        local indexedNPCs = {}
        local records = {}
        local actors = {}
        local memoryAdds = {}
        local speechEvents = {}
        local sentGreetings = {}
        local nearbyPlayer = {
            getX = function() return 1 end,
            getY = function() return 1 end,
            getZ = function() return 0 end,
            isDead = function() return false end,
        }
        local liveLookups = 0
        local visibilityChecks = 0
        local canSee = true

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                ForEachPlayer = function(callback)
                    callback(nearbyPlayer)
                end,
            },
            Const = {
                MODULE = "PNC",
                PRESENCE_CORPSE = "corpse",
                TACTICAL_CLASS_HOSTILE = "hostile",
            },
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                GetLiveZombie = function(id)
                    liveLookups = liveLookups + 1
                    return actors[tostring(id)]
                end,
            },
            SpatialIndex = {
                QueryNPCs = function() return indexedNPCs end,
            },
            Perception = {
                CanSeeWorldObject = function()
                    visibilityChecks = visibilityChecks + 1
                    return canSee
                end,
            },
            Factions = {
                GetRelation = function() return nil, "relation_not_found" end,
            },
            Network = {
                SendSocialGreeting = function(player, greeting)
                    local payload = {}
                    for key, value in pairs(greeting) do payload[key] = value end
                    sentGreetings[#sentGreetings + 1] = {
                        player = player,
                        payload = payload,
                    }
                    return true
                end,
            },
            SocialEventHooks = {
                WorldAgeHours = function() return 48 end,
            },
            Relationships = {
                Get = function(observerID, targetKey)
                    local observer = records[tostring(observerID)]
                    return observer and observer.social
                        and observer.social.relationships
                        and observer.social.relationships[targetKey] or nil
                end,
                AddMemory = function(observerID, targetKey, spec)
                    local observer = records[tostring(observerID)]
                    local relationships = observer.social.relationships
                    local relationship = relationships[targetKey]
                    if not relationship then
                        relationship = {
                            state = "unknown",
                            memories = {},
                        }
                        relationships[targetKey] = relationship
                    end
                    for _, memory in pairs(relationship.memories) do
                        if memory.id == spec.id then
                            return false, "duplicate_memory_id"
                        end
                    end
                    relationship.memories[#relationship.memories + 1] = spec
                    memoryAdds[#memoryAdds + 1] = {
                        observerID = tostring(observerID),
                        targetKey = targetKey,
                        spec = spec,
                    }
                    return true, "added"
                end,
            },
            Conversation = {
                Memory = {
                    SelectGossipTemplate = function(event, seed, token)
                        speechEvents[#speechEvents + 1] = event
                        return { event = event, seed = seed, token = token }
                    end,
                    BuildGossipPacket = function(template, args)
                        return {
                            c = #speechEvents + 3100,
                            a = { args.subject, args.faction },
                        }
                    end,
                },
            },
        }

        local function makeItem(fullType, metadata)
            return {
                getFullType = function() return fullType end,
                getModData = function() return metadata end,
            }
        end

        local function makeCorpse(id, token, name, factionID, factionName)
            local metadata = {
                PNC_DeathMarkerID = id,
                PNC_CorpseToken = token,
            }
            local card = makeItem("Base.IDcard", {
                PNC_IDCard = true,
                PNC_IDCardVersion = 1,
                PNC_IDCardNPCId = id,
                PNC_IDCardNPCName = name,
            })
            local items = { card }
            if factionID then
                items[#items + 1] = makeItem("Base.Necklace_DogTag", {
                    PNC_FactionDogTag = true,
                    PNC_FactionDogTagVersion = 1,
                    PNC_FactionDogTagNPCId = id,
                    PNC_FactionDogTagFactionId = factionID,
                    PNC_FactionDogTagFactionName = factionName,
                })
            end
            local container = { getItems = function() return items end }
            return {
                getModData = function() return metadata end,
                getContainer = function() return container end,
                getX = function() return 1 end,
                getY = function() return 1 end,
                getZ = function() return 0 end,
            }, metadata
        end

        local function addObserver(id, relation, factionID)
            local record = {
                id = id,
                alive = true,
                presenceState = "live",
                identitySeed = id,
                x = 1,
                y = 1,
                z = 0,
                affiliation = factionID and { factionID = factionID } or nil,
                social = { relationships = {} },
                runtime = {},
            }
            if relation then
                record.social.relationships["npc:dead_1"] = relation
            end
            records[id] = record
            local actor = {
                getX = function() return 1 end,
                getY = function() return 1 end,
                getZ = function() return 0 end,
                isDead = function() return false end,
                Say = function() error("IsoZombie:Say must not be used") end,
                getChatElement = function()
                    error("corpse reactions must use PNC social presentation")
                end,
            }
            actors[id] = actor
            return record
        end

        local dead = {
            id = "dead_1",
            name = "Avery Reed",
            alive = false,
            tacticalClass = "neutral",
            x = 1,
            y = 1,
            z = 0,
            corpseToken = "corpse_token_1",
            generation = {
                relationshipKind = "brother",
                playerCharacterUUID = "player_character_1",
            },
        }
        records[dead.id] = dead

        local relativeObserver = addObserver("relative", {
            state = "neutral",
            memories = {},
        })
        relativeObserver.generation = {
            relationshipKind = "sister",
            playerCharacterUUID = "player_character_1",
        }
        local friendObserver = addObserver("friend", { state = "friend", memories = {} })
        friendObserver.generation = {
            relationshipKind = "friend",
            playerCharacterUUID = "player_character_1",
        }
        addObserver("hostile", { state = "enemy", memories = {} })
        addObserver("comrade", { state = "neutral", memories = {} }, "faction_1")
        addObserver("neutral", { state = "neutral", memories = {} })
        indexedNPCs = {
            records.relative,
            records.friend,
            records.hostile,
            records.comrade,
            records.neutral,
        }

        require("tests.dialogue_test_loader").loadAll()
        T.load(ROOT .. "PNC_BodyLifecycle_CorpseAwareness.lua")

        local corpse, corpseData = makeCorpse(
            dead.id,
            dead.corpseToken,
            "Avery Reed",
            "faction_1",
            "North Watch"
        )
        local witnessCount = PNC.CorpseAwareness.ObserveCorpse(dead, corpse)
        T.equal(witnessCount, 5, "all visible nearby observers are recorded")
        T.equal(#memoryAdds, 5, "one permanent memory is added per observer")
        T.equal(#sentGreetings, 5,
            "nearby NPC reactions use the existing social greeting route")
        T.equal(corpseData.PNC_CorpseAwarenessWitnessCount, 5,
            "corpse witness count is bounded and recorded")

        local categories = {}
        for _, event in ipairs(speechEvents) do categories[event] = true end
        T.truthy(categories.corpse_seen_relative, "relative reply category")
        T.truthy(categories.corpse_seen_friend, "friend reply category")
        T.truthy(categories.corpse_seen_hostile, "hostile reply category")
        T.truthy(categories.corpse_seen_comrade, "faction comrade reply category")
        T.truthy(categories.corpse_seen_neutral, "neutral reply category")
        local comradeGreeting
        local neutralGreeting
        local hostileGreeting
        local friendGreeting
        for _, event in ipairs(sentGreetings) do
            if event.payload.speechEventID == "corpse_seen_comrade" then
                comradeGreeting = event.payload
            elseif event.payload.speechEventID == "corpse_seen_neutral" then
                neutralGreeting = event.payload
            elseif event.payload.speechEventID == "corpse_seen_hostile" then
                hostileGreeting = event.payload
            elseif event.payload.speechEventID == "corpse_seen_friend" then
                friendGreeting = event.payload
            end
        end
        T.truthy(comradeGreeting, "comrade reaction has a localized gossip packet")
        T.equal(comradeGreeting.gossipPacket.a[1], "Avery Reed",
            "ID card name is passed as the corpse subject for same-faction comrades")
        T.equal(comradeGreeting.gossipPacket.a[2], "North Watch",
            "dogtag faction name is passed to the reaction template for comrades")
        T.equal(comradeGreeting.subjectKnown, true,
            "comrade reaction marks subject as known")
        T.equal(friendGreeting.gossipPacket.a[1], "Avery Reed",
            "friend reaction uses the deceased NPC name")
        T.equal(friendGreeting.subjectKnown, true,
            "friend reaction marks subject as known")
        T.equal(neutralGreeting.gossipPacket.a[1], "someone",
            "unfamiliar neutral observer does not leak the dead NPC name")
        T.equal(neutralGreeting.corpseName, nil,
            "unfamiliar neutral payload omits true corpseName")
        T.equal(neutralGreeting.subjectKnown, false,
            "unfamiliar neutral observer marks subject as unknown")
        T.equal(hostileGreeting.gossipPacket.a[1], "a hostile",
            "unfamiliar hostile observer uses anonymous hostile subject")
        T.equal(hostileGreeting.corpseName, nil,
            "unfamiliar hostile payload omits true corpseName")
        T.equal(hostileGreeting.subjectKnown, false,
            "unfamiliar hostile observer marks subject as unknown")
        for _, entry in ipairs(memoryAdds) do
            T.equal(entry.spec.type, "death_witnessed", "long-term memory type")
            T.equal(entry.spec.permanent, true, "death memory does not decay")
            T.equal(entry.spec.knowledgeSource, "witnessed",
                "memory records direct observation")
            T.equal(entry.spec.approvalEffect, 0, "corpse sight does not alter approval")
            T.equal(entry.spec.moraleEffect, 0, "corpse sight does not alter morale")
        end
        T.equal(PNC.CorpseAwareness.ObserveCorpse(dead, corpse), 0,
            "same corpse scan is throttled")
        T.equal(#memoryAdds, 5, "repeat scan does not duplicate memories")
        T.equal(#sentGreetings, 5, "repeat scan does not repeat replies")

        now = now + 20000
        local lateObserver = addObserver("late_observer", nil)
        local acquaintedNeutral = addObserver("acquainted_neutral", {
            state = "neutral",
            familiarity = 20,
            memories = {},
        })
        indexedNPCs[#indexedNPCs + 1] = lateObserver
        indexedNPCs[#indexedNPCs + 1] = acquaintedNeutral
        T.equal(PNC.CorpseAwareness.ObserveCorpse(dead, corpse), 7,
            "later nearby NPCs can discover a still present corpse")
        T.equal(#memoryAdds, 7, "late discovery adds one new memory per observer")
        T.equal(#sentGreetings, 7, "late discovery can produce replies")
        local lateGreeting
        local acquaintedGreeting
        for _, event in ipairs(sentGreetings) do
            if event.payload.npcID == "late_observer" then
                lateGreeting = event.payload
            elseif event.payload.npcID == "acquainted_neutral" then
                acquaintedGreeting = event.payload
            end
        end
        T.equal(lateGreeting.gossipPacket.a[1], "someone",
            "observer with no relationship edge does not leak dead NPC name")
        T.equal(lateGreeting.subjectKnown, false,
            "observer with no relationship edge marks subject unknown")
        T.equal(acquaintedGreeting.gossipPacket.a[1], "Avery Reed",
            "familiar neutral acquaintance recognizes and names the dead NPC")
        T.equal(acquaintedGreeting.subjectKnown, true,
            "familiar neutral acquaintance marks subject known")

        local hiddenDead = {
            id = "dead_hidden",
            name = "Hidden Corpse",
            alive = false,
            tacticalClass = "neutral",
            x = 1,
            y = 1,
            z = 0,
            corpseToken = "corpse_hidden",
        }
        records[hiddenDead.id] = hiddenDead
        local hiddenCorpse = makeCorpse(
            hiddenDead.id,
            hiddenDead.corpseToken,
            hiddenDead.name
        )
        indexedNPCs = {}
        for index = 1, 100 do
            indexedNPCs[index] = addObserver("hidden_observer_" .. index, nil)
        end
        canSee = false
        visibilityChecks = 0
        liveLookups = 0
        local hiddenWitnesses = PNC.CorpseAwareness.ObserveCorpse(
            hiddenDead,
            hiddenCorpse
        )
        T.equal(hiddenWitnesses, 0, "blocked line of sight prevents reaction")
        T.equal(#memoryAdds, 7, "blocked line of sight does not add memories")
        T.equal(visibilityChecks, 12, "visibility checks have a hard cap per scan")
        T.equal(liveLookups, 64, "candidate scans have a hard cap per scan")

        local fullObserver = addObserver("memory_full", nil)
        local priorMemories = {}
        for index = 1, 24 do
            priorMemories[index] = { type = "death_witnessed" }
        end
        fullObserver.social.relationships["npc:prior"] = {
            state = "neutral",
            memories = priorMemories,
        }
        indexedNPCs = { fullObserver }
        canSee = true
        now = now + 20000
        local fullDead = {
            id = "dead_memory_full",
            name = "Another Corpse",
            alive = false,
            tacticalClass = "neutral",
            x = 1,
            y = 1,
            z = 0,
            corpseToken = "corpse_memory_full",
        }
        records[fullDead.id] = fullDead
        local fullCorpse = makeCorpse(
            fullDead.id,
            fullDead.corpseToken,
            fullDead.name
        )
        T.equal(PNC.CorpseAwareness.ObserveCorpse(fullDead, fullCorpse), 0,
            "per-NPC long-term memory cap blocks further additions")
        T.equal(#memoryAdds, 7, "memory cap prevents a flood of death records")

        local oversizedObserver = addObserver("oversized_history", nil)
        local oversizedMemories = {}
        for index = 1, 33 do
            oversizedMemories[index] = { type = "unrelated_memory" }
        end
        oversizedObserver.social.relationships["npc:unrelated_history"] = {
            state = "neutral",
            memories = oversizedMemories,
        }
        indexedNPCs = { oversizedObserver }
        now = now + 20000
        local oversizedDead = {
            id = "dead_oversized_history",
            name = "Oversized History Corpse",
            alive = false,
            tacticalClass = "neutral",
            x = 1,
            y = 1,
            z = 0,
            corpseToken = "corpse_oversized_history",
        }
        records[oversizedDead.id] = oversizedDead
        local oversizedCorpse = makeCorpse(
            oversizedDead.id,
            oversizedDead.corpseToken,
            oversizedDead.name
        )
        T.equal(PNC.CorpseAwareness.ObserveCorpse(
            oversizedDead,
            oversizedCorpse
        ), 0, "oversized relationship memory arrays fail closed")
        T.equal(#memoryAdds, 7,
            "oversized history scan does not exceed the memory budget")

        local networkObserver = addObserver("network_observer", nil)
        local networkDead = {
            id = "dead_network",
            name = "Network Corpse",
            alive = false,
            tacticalClass = "neutral",
            x = 1,
            y = 1,
            z = 0,
            corpseToken = "corpse_network",
        }
        records[networkDead.id] = networkDead
        indexedNPCs = { networkObserver }
        now = now + 20000
        local networkCorpse = makeCorpse(
            networkDead.id,
            networkDead.corpseToken,
            networkDead.name
        )
        local greetingsBeforeNetwork = #sentGreetings
        PNC.CorpseAwareness.ObserveCorpse(networkDead, networkCorpse)
        T.equal(#sentGreetings, greetingsBeforeNetwork + 1,
            "authority sends through the current PNC social greeting network method")
        T.equal(sentGreetings[#sentGreetings].payload.eventType, "corpse_reaction",
            "existing greeting command distinguishes corpse reactions")
        T.equal(sentGreetings[#sentGreetings].payload.npcID, "network_observer",
            "social greeting payload identifies the speaker")

        local speechStart = #sentGreetings
        local crowdDead = {
            id = "dead_crowd",
            name = "Crowd Corpse",
            alive = false,
            tacticalClass = "neutral",
            x = 1,
            y = 1,
            z = 0,
            corpseToken = "corpse_crowd",
        }
        records[crowdDead.id] = crowdDead
        local crowd = {}
        for index = 1, 20 do
            crowd[index] = addObserver("crowd_observer_" .. index, nil)
        end
        indexedNPCs = crowd
        local crowdCorpse = makeCorpse(
            crowdDead.id,
            crowdDead.corpseToken,
            crowdDead.name
        )
        now = now + 20000
        local crowdWitnesses = PNC.CorpseAwareness.ObserveCorpse(
            crowdDead,
            crowdCorpse
        )
        T.equal(crowdWitnesses, 8, "per-corpse reaction budget is enforced")
        T.equal(#sentGreetings - speechStart, 8,
            "per-scan reaction budget prevents a crowd from flooding replies")
    end)

    T.test("corpse_clothing", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
        local CORE_SHARED_ROOT =
            T.path("PsychopatzCore", "shared", "")
        local CORE_COMMON_ROOT =
            T.path("PsychopatzCore", "common", "")

        T.addPackagePaths()

        local function makeList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local inventoryValues = {}
        local container = {}
        function container:getItems()
            return makeList(inventoryValues)
        end
        function container:AddItem(item)
            local i
            for i = 1, #inventoryValues do
                if inventoryValues[i] == item then
                    item.container = self
                    return item
                end
            end
            inventoryValues[#inventoryValues + 1] = item
            item.container = self
            return item
        end

        local function makeWornItems()
            local entries = {}
            local worn = {}
            function worn:size() return #entries end
            function worn:get(index) return entries[index + 1] end
            function worn:clear() entries = {} end
            function worn:setItem(location, item)
                local i
                T.truthy(type(location) ~= "string", "Build 42 requires typed ItemBodyLocation")
                T.equal(item:getContainer(), container, "worn item container ordering")
                for i = #entries, 1, -1 do
                    if entries[i]:getLocation() == location then
                        table.remove(entries, i)
                    end
                end
                entries[#entries + 1] = {
                    getLocation = function() return location end,
                    getItem = function() return item end,
                }
            end
            function worn:addItemsToItemContainer(target)
                error("worn items were redundantly re-added to their existing container")
            end
            function worn:getItem(location)
                local i
                for i = 1, #entries do
                    if entries[i]:getLocation() == location then
                        return entries[i]:getItem()
                    end
                end
                return nil
            end
            return worn
        end

        local visualCopies = 0
        local shirtBodyLocation = setmetatable({}, {
            __tostring = function() return "Shirt" end,
        })
        local itemVisual = {
            copyFrom = function(_, source)
                T.truthy(source, "missing source clothing visual")
                visualCopies = visualCopies + 1
            end,
        }
        local shirt = {
            getFullType = function() return "Base.Shirt_FormalWhite" end,
            getBodyLocation = function() return shirtBodyLocation end,
            getContainer = function(self) return self.container end,
            getVisual = function() return itemVisual end,
        }
        local cardModData = {}
        local identityCardCreateCount = 0
        local identityCard = {
            getFullType = function() return "Base.IDcard" end,
            getContainer = function(self) return self.container end,
            setName = function(self, value) self.customName = value end,
            getModData = function() return cardModData end,
        }
        local liveVisual = {
            getItemType = function() return "Base.Shirt_FormalWhite" end,
        }
        local sourceWorn = makeWornItems()
        local corpseWorn = makeWornItems()
        local transmitCount = 0
        local directCorpseCount = 0
        local corpseAnnouncementCount = 0
        local bodyRemovalCount = 0
        local corpseModData = {}
        local corpse = {
            getContainer = function() return container end,
            getWornItems = function() return corpseWorn end,
            getModData = function() return corpseModData end,
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            setFakeDead = function() end,
            setReanimateTime = function() end,
            transmitCompleteItemToClients = function()
                T.equal(corpseWorn:getItem(shirtBodyLocation), shirt, "transmitted corpse worn shirt")
                T.equal(corpseModData.PNC_DeathMarkerID, "npc_corpse_clothes",
                    "transmitted death marker identity")
                transmitCount = transmitCount + 1
            end,
        }
        local sourceModData = { PNC_UUID = "npc_corpse_clothes", PNC_BodyLease = "lease" }
        local zombie = {
            getModData = function() return sourceModData end,
            getInventory = function() return container end,
            getWornItems = function() return sourceWorn end,
            getItemVisuals = function() return makeList({ liveVisual }) end,
            getPrimaryHandItem = function() return nil end,
            getSecondaryHandItem = function() return nil end,
            setWornItem = function(_, location, item)
                if tostring(location or "") == "Shirt" then location = shirtBodyLocation end
                sourceWorn:setItem(location, item)
            end,
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            getPersistentOutfitID = function() return 123 end,
            getOnlineID = function() return 42 end,
            setReanimate = function() end,
            setReanim = function() end,
            setUseless = function() end,
        }
        local record = {
            id = "npc_corpse_clothes",
            name = "Corpse Clothes",
            x = 10,
            y = 20,
            z = 0,
            alive = false,
            presenceState = "corpse",
            presenceRevision = 0,
            runtime = { bodyLease = "lease" },
            equipment = { worn = {}, attached = {} },
        }

        PNC = {
            Core = {
                Now = function() return 1000 end,
                GenerateID = function(prefix) return prefix .. "_test" end,
            },
            Const = {
                PRESENCE_CORPSE = "corpse",
                PRESENCE_ABSTRACT = "abstract",
                BODY_TAG_VERSION = 1,
            },
            Equipment = {
                CreateItem = function(fullType)
                    if fullType == "Base.Shirt_FormalWhite" then return shirt end
                    if fullType == "Base.IDcard" then
                        identityCardCreateCount = identityCardCreateCount + 1
                        return identityCard
                    end
                    error("unexpected corpse item type " .. tostring(fullType))
                end,
            },
            Identity = {
                RollAppearance = function()
                    return { outfitItems = { "Base.Shirt_FormalWhite" } }
                end,
            },
            Inventory = {
                EnsureRecordInventory = function()
                    return {
                        items = {
                            identity = {
                                type = "Base.IDcard",
                                customName = "ID Card: Corpse Clothes",
                                identityNPCId = record.id,
                                identityNPCName = "Corpse Clothes",
                            },
                        },
                    }
                end,
            },
            Visuals = { RefreshModel = function() end },
            Registry = {
                LiveByID = { [record.id] = zombie },
                GetDeathMarker = function(id)
                    return tostring(id) == record.id and record or nil
                end,
                MarkDirty = function() end,
            },
            Network = {
                BroadcastBodyRemoval = function(id, instanceID, onlineID, reason, bodyLease)
                    T.equal(id, record.id, "removed corpse source NPC identity")
                    T.equal(instanceID, "123", "removed corpse source instance identity")
                    T.equal(onlineID, 42, "removed corpse source online identity")
                    T.equal(reason, "test_death", "removed corpse source reason")
                    T.equal(bodyLease, "lease", "corpse retirement preserves pre-conversion incarnation")
                    bodyRemovalCount = bodyRemovalCount + 1
                end,
            },
        }

        IsoDeadBody = {
            new = function()
                directCorpseCount = directCorpseCount + 1
                sourceModData.PNC_BodyLease = nil -- engine conversion may clear source identity
                -- Reproduce an engine conversion that occasionally omits a source-body
                -- item. Finalization must restore the card on the returned corpse.
                local i
                for i = #inventoryValues, 1, -1 do
                    if inventoryValues[i] == identityCard then
                        table.remove(inventoryValues, i)
                    end
                end
                identityCard.container = nil
                return corpse
            end,
        }
        isServer = function() return true end
        sendCorpse = function(body)
            T.equal(body, corpse, "announced corpse instance")
            corpseAnnouncementCount = corpseAnnouncementCount + 1
        end
        getGameTime = function()
            return { getWorldAgeHours = function() return 5 end }
        end

        T.load(ROOT .. "Presence/PNC_BodyLifecycle.lua")

        local created, result = PNC.BodyLifecycle.CreateVanillaCorpse(record, zombie,
            "test_death")
        T.equal(created, true, "corpse creation")
        T.equal(result, corpse, "created corpse instance")
        T.equal(directCorpseCount, 1, "native engine corpse conversion count")
        T.equal(corpseAnnouncementCount, 1, "multiplayer corpse announcement count")
        T.equal(bodyRemovalCount, 1, "managed source body removal broadcast count")
        T.equal(#inventoryValues, 2, "corpse inventory count")
        T.equal(identityCard.customName, "ID Card: Corpse Clothes", "physical ID card name")
        T.equal(cardModData.PNC_IDCard, true, "physical ID card marker")
        T.equal(cardModData.PNC_IDCardVersion, 1, "physical ID card schema")
        T.equal(cardModData.PNC_IDCardNPCId, record.id, "physical ID card NPC UUID")
        T.equal(identityCardCreateCount, 2, "lost ID card recreated after corpse conversion")
        T.equal(sourceWorn:getItem(shirtBodyLocation), shirt, "source worn shirt")
        T.equal(corpseWorn:getItem(shirtBodyLocation), shirt, "corpse worn shirt")
        T.equal(visualCopies, 1, "live clothing visual copy count")
        T.equal(transmitCount, 0, "no duplicate AddItem corpse transmission")
        T.equal(corpseModData.PNC_NPC, nil, "corpse released from NPC ownership")
        T.equal(corpseModData.PNC_UUID, nil, "corpse released from NPC UUID")
        T.equal(corpseModData.PNC_DeathMarkerID, record.id, "corpse death marker id")
        T.equal(record.runtime.lifecycle.corpseState, "inert_loaded", "corpse lifecycle state")

        -- Singleplayer owns the body locally and must not attempt a network packet.
        isServer = function() return false end
        T.truthy(PNC.BodyLifecycle.Internal.announceCorpse(corpse),
            "singleplayer keeps the local corpse")
        T.equal(corpseAnnouncementCount, 1,
            "singleplayer emits no corpse network announcement")
        isServer = function() return true end

        -- Delayed finalization must apply the same guarantee using only the compact
        -- death marker after the full live record is retired.
        for index = #inventoryValues, 1, -1 do
            if inventoryValues[index] == identityCard then
                table.remove(inventoryValues, index)
            end
        end
        identityCard.container = nil
        local corpseSquare = {
            getDeadBodys = function() return makeList({ corpse }) end,
            getStaticMovingObjects = function() return makeList({}) end,
        }
        getCell = function()
            return {
                getGridSquare = function() return corpseSquare end,
            }
        end
        PNC.BodyLifecycle.PendingCorpses = {
            {
                npcId = record.id,
                x = 10,
                y = 20,
                z = 0,
                token = corpseModData.PNC_CorpseToken,
                attempts = 0,
                wornEntries = PNC.BodyLifecycle.Internal.captureWornEntries(sourceWorn),
            },
        }
        PNC.BodyLifecycle.Internal.pumpPendingCorpses()
        T.equal(#PNC.BodyLifecycle.PendingCorpses, 0, "delayed corpse finalized")
        T.equal(#inventoryValues, 2, "delayed corpse restored identity card")
        T.equal(identityCardCreateCount, 3, "delayed corpse recreated identity card")
        T.equal(corpseAnnouncementCount, 2, "delayed corpse single AddCorpse announcement")
    end)

    T.test("corpse_drop_durability", function()
        -- uses shared kernel T
        SandboxVars = {
            ProjectHoomans = {},
        }

        local function makeItem(kind, maxCond, cond)
            local obj = {
                _kind = kind,
                _max = maxCond,
                _cond = cond,
            }
            function obj:getCategory() return self._kind end
            function obj:IsWeapon() return self._kind == "Weapon" end
            function obj:IsClothing() return self._kind == "Clothing" end
            function obj:getConditionMax() return self._max end
            function obj:getCondition() return self._cond end
            function obj:setCondition(v) self._cond = v end
            return obj
        end

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Sandbox.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_CorpseItems_Durability.lua")

        local apply = PNC.BodyLifecycle.ApplyCorpseDropDurability

        -- 1. Default behavior: enabled = true, maxPct = 5 -> unowned NPC weapons & clothing drop at condition 1; food untouched.
        local wildRecord = { id = "npc_wild_1" }
        local rifle = makeItem("Weapon", 10, 10)
        local jacket = makeItem("Clothing", 10, 10)
        local brokenBat = makeItem("Weapon", 15, 0)
        local cannedFood = makeItem("Food", 10, 10)
        local adjusted = apply(wildRecord, { rifle, jacket, brokenBat, cannedFood })
        T.equal(adjusted, 3, "Only weapons and clothing should be adjusted")
        T.equal(rifle._cond, 1, "Default 5% cap on maxCond=10 weapon should drop at condition 1")
        T.equal(jacket._cond, 1, "Default 5% cap on maxCond=10 clothing should drop at condition 1")
        T.equal(brokenBat._cond, 0, "Already-broken weapon must never be repaired up to 1 on death")
        T.equal(cannedFood._cond, 10, "Food / non-gear items must remain untouched")

        -- 2. Recruited / player-owned NPCs are exempt: what they have is what they drop.
        local companion = { id = "npc_comp_1", recruited = true, ownerUsername = "player1" }
        local compShotgun = makeItem("Weapon", 12, 11)
        local compVest = makeItem("Clothing", 10, 9)
        local compAdjusted = apply(companion, { compShotgun, compVest })
        T.equal(compAdjusted, 0, "Recruited companion should be exempt from corpse durability cap")
        T.equal(compShotgun._cond, 11, "Companion weapon should retain exact condition")
        T.equal(compVest._cond, 9, "Companion clothing should retain exact condition")

        -- 3. Sandbox toggle OFF disables the policy for unowned NPCs too.
        SandboxVars.ProjectHoomans.NPCCorpseLowDurabilityLoot = false
        local axe = makeItem("Weapon", 15, 15)
        T.equal(apply(wildRecord, { axe }), 0, "Disabling sandbox toggle should skip durability reduction")
        T.equal(axe._cond, 15, "Weapon should remain full durability when disabled")

        -- 4. Max durability = 100 still rolls per item per death within [1, maxCond].
        SandboxVars.ProjectHoomans.NPCCorpseLowDurabilityLoot = true
        SandboxVars.ProjectHoomans.NPCCorpseLootMaxDurabilityPercent = 100
        local rolls = { 0, 5, 9 }
        local rollIdx = 0
        ZombRand = function(n)
            rollIdx = rollIdx + 1
            return rolls[rollIdx] % n
        end
        local w1 = makeItem("Weapon", 10, 10)
        local w2 = makeItem("Weapon", 10, 10)
        local w3 = makeItem("Weapon", 10, 10)
        apply(wildRecord, { w1, w2, w3 })
        T.equal(w1._cond, 1, "Roll 0 at 100% max should produce condition 1")
        T.equal(w2._cond, 6, "Roll 5 at 100% max should produce condition 6")
        T.equal(w3._cond, 10, "Roll 9 at 100% max should produce condition 10")

        -- 5. Mid-range cap (e.g., 50% of maxCond=10 -> cap 5) rolls within [1, 5].
        SandboxVars.ProjectHoomans.NPCCorpseLootMaxDurabilityPercent = 50
        ZombRand = function(n) return n - 1 end
        local crowbar = makeItem("Weapon", 10, 10)
        apply(wildRecord, { crowbar })
        T.equal(crowbar._cond, 5, "50% cap on maxCond=10 should cap highest roll at 5")

        -- 6. End-to-end PrepareCorpseItems: equipped/worn/attached gear gets capped to 1,
        --    while carried unequipped inventory / trader stock stays pristine (10/10).
        SandboxVars.ProjectHoomans.NPCCorpseLowDurabilityLoot = true
        SandboxVars.ProjectHoomans.NPCCorpseLootMaxDurabilityPercent = 5
        local createdByType = {}
        local function makeTypedItem(fullType, kind, maxCond, cond)
            local item = makeItem(kind, maxCond, cond)
            function item:getFullType() return fullType end
            return item
        end
        package.loaded["PsychopatzCore/Inventory/PsychopatzCorpseItems"] = {
            IsAuthority = function() return true end,
            ApplyState = function() end,
            AddExisting = function() end,
        }
        PNC.BodyLifecycle.Internal.itemFullType = function(it)
            return it and it.getFullType and it:getFullType() or ""
        end
        PNC.Equipment = {
            CreateItem = function(fullType)
                local kind = fullType:find("Jacket") and "Clothing" or "Weapon"
                local item = makeTypedItem(fullType, kind, 10, 10)
                createdByType[fullType] = createdByType[fullType] or {}
                createdByType[fullType][#createdByType[fullType] + 1] = item
                return item
            end,
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_CorpseItems_Materialize.lua")

        local traderRecord = {
            id = "npc_trader_1",
            inventory = {
                items = {
                    eq_gun = { type = "Base.Pistol", cond = 10, equipSlot = "primary" },
                    worn_jkt = { type = "Base.Jacket_ArmyCamo", cond = 10, wornSlot = "Jacket" },
                    holster_knife = { type = "Base.HuntingKnife", cond = 10, attachedSlot = "Belt Left" },
                    stock_rifle = { type = "Base.AssaultRifle", cond = 10 },
                    stock_jacket = { type = "Base.Jacket_Leather", cond = 10 },
                },
            },
        }
        local mockZombie = {
            getInventory = function() return { getItems = function() return { size = function() return 0 end } end } end,
            setWornItem = function() end,
            setPrimaryHandItem = function() end,
            setSecondaryHandItem = function() end,
        }
        local okMat = PNC.BodyLifecycle.PrepareCorpseItems(traderRecord, mockZombie)
        T.equal(okMat, true, "PrepareCorpseItems should succeed")
        T.equal(createdByType["Base.Pistol"][1]._cond, 1, "Equipped primary weapon should drop at condition 1")
        T.equal(createdByType["Base.Jacket_ArmyCamo"][1]._cond, 1, "Worn jacket should drop at condition 1")
        T.equal(createdByType["Base.HuntingKnife"][1]._cond, 1, "Attached/holstered weapon should drop at condition 1")
        T.equal(createdByType["Base.AssaultRifle"][1]._cond, 10, "Carried unequipped trader rifle should remain pristine")
        T.equal(createdByType["Base.Jacket_Leather"][1]._cond, 10, "Carried unequipped trader jacket should remain pristine")

        print("PASS: pnc_corpse_drop_durability_smoke")
    end)

    T.test("corpse_duplicate_audit", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local square = { bodies = {} }
        local removed = 0

        local function list(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
                remove = function(_, index) table.remove(values, index + 1) end,
            }
        end

        local function makeCorpse()
            local modData = {
                PNC_DeathMarkerID = "duplicate_npc",
                PNC_CorpseToken = "corpse_token",
            }
            local corpse = {
                square = square,
                current = square,
                x = 10,
                y = 20,
                z = 0,
                getModData = function(self) return modData end,
                getSquare = function(self) return self.current or self.square end,
                getCurrentSquare = function(self) return self.current end,
                setCurrent = function(self, value) self.current = value end,
                setSquare = function(self, value) self.square = value end,
                getX = function(self) return self.x end,
                getY = function(self) return self.y end,
                getZ = function(self) return self.z end,
                removeFromWorld = function() removed = removed + 1 end,
                removeFromSquare = function(self) self.current = nil end,
            }
            return corpse
        end

        local first = makeCorpse()
        local second = makeCorpse()
        square.bodies = { first, second }
        function square:getDeadBodys() return list(self.bodies) end
        function square:getStaticMovingObjects() return list(self.bodies) end
        function square:transmitRemoveItemFromSquare() end

        local record = {
            id = "duplicate_npc",
            alive = false,
            x = 10,
            y = 20,
            z = 0,
            corpseToken = "corpse_token",
            corpse = { token = "corpse_token" },
            runtime = {},
        }
        local state = {}

        PNC = {
            Core = {
                Now = function() return 1000 end,
                GenerateID = function(prefix) return prefix .. "_generated" end,
            },
            Const = {
                DEATH_MARKER_MISSING_GRACE_MS = 5000,
                PRESENCE_CORPSE = "corpse",
            },
            BodyLifecycle = { Internal = {} },
            Registry = {},
        }
        PNC.Registry.GetDeathMarkerRuntime = function() return state end
        PNC.Registry.Get = function() return record end
        PNC.BodyLifecycle.Internal.registry = function() return PNC.Registry end
        PNC.BodyLifecycle.Internal.ensureRuntime = function() return record.runtime end
        PNC.BodyLifecycle.Internal.mark = function() end
        PNC.Registry.RemoveDeathMarker = function() end

        getCell = function()
            return {
                getGridSquare = function() return square end,
            }
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_World.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_CorpseAudit.lua"
        )

        PNC.BodyLifecycle.Internal.auditCorpseRecord(record)
        T.equal(removed, 1, "corpse audit removes the duplicate engine body")
        T.equal(#square.bodies, 1, "corpse audit leaves one world membership")
        T.equal(state.corpseState, "inert_loaded",
            "corpse audit keeps the canonical corpse loaded")
    end)

    T.test("corpse_grab_animation", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local registered = {}
        local sequenceDefinitions = {}

        PNC = {
            AnimationScenes = {
                Register = function(id, definition)
                    registered[id] = definition
                    return true
                end,
            },
            WorkSequence = {
                Register = function(operation, definition)
                    sequenceDefinitions[operation] = definition
                    return true
                end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/PNC_WorkAnimationScenes.lua")

        local grab = registered["production.corpse_grab"]
        local drop = registered["production.corpse_drop"]
        local liftXml = T.read("ProjectHoomans", "common",
            "AnimSets/zombie/idle/PNC_CarryDrag_CarrierLift.xml")
        local walkXml = T.read("ProjectHoomans", "common",
            "AnimSets/zombie/walktoward/PNC_CarryDrag_CarrierWalk.xml")
        local idleXml = T.read("ProjectHoomans", "common",
            "AnimSets/zombie/idle/PNC_CarryDrag_CarrierIdle.xml")
        local lowerXml = T.read("ProjectHoomans", "common",
            "AnimSets/zombie/idle/PNC_CarryDrag_CarrierLower.xml")

        T.truthy(grab, "corpse grab scene is registered")
        T.equal(grab.route, "anim_vars",
            "corpse grab uses the anim_vars Back Drag route")
        T.equal(grab.animVars and grab.animVars.style, "carry_drag",
            "corpse grab uses carry_drag style")
        T.equal(grab.animVars and grab.animVars.role, "Carrier",
            "corpse grab uses Carrier role")
        T.equal(grab.animVars and grab.animVars.phase, "lift",
            "corpse grab uses lift phase")
        T.equal(grab.durationMs, 1100, "corpse grab keeps a one-shot duration")

        T.truthy(drop, "corpse drop scene remains registered")
        T.equal(drop.route, "anim_vars",
            "corpse drop uses the anim_vars Back Drag route")
        T.equal(drop.animVars and drop.animVars.style, "carry_drag",
            "corpse drop uses carry_drag style")
        T.equal(drop.animVars and drop.animVars.role, "Carrier",
            "corpse drop uses Carrier role")
        T.equal(drop.animVars and drop.animVars.phase, "lower",
            "corpse drop uses lower phase")
        T.equal(drop.durationMs, 900, "corpse drop keeps a one-shot duration")

        T.contains(liftXml, "<m_AnimName>PNC_CarryDragLift</m_AnimName>",
            "zombie carry drag lift XML node exists")
        T.contains(walkXml, "<m_AnimName>PNC_CarryDragWalk</m_AnimName>",
            "zombie carry drag walk XML node exists")
        T.contains(idleXml, "<m_AnimName>PNC_CarryDragIdle</m_AnimName>",
            "zombie carry drag idle XML node exists")
        T.contains(lowerXml, "<m_AnimName>PNC_CarryDragLower</m_AnimName>",
            "zombie carry drag lower XML node exists")

        local corpseActions = sequenceDefinitions.CORPSE_HAUL.actions
        T.equal(corpseActions.GRAB_PENDING.sceneId, "production.corpse_grab",
            "corpse work sequence points to the Back Drag lift grab scene")
        T.equal(corpseActions.DROP_PENDING.sceneId, "production.corpse_drop",
            "corpse work sequence points to the Back Drag lower drop scene")
    end)

    T.test("corpse_identity_cleanup", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local items = {}
        local function item(fullType, modData)
            return {
                getFullType = function() return fullType end,
                getModData = function() return modData end,
            }
        end

        local managedCard = item("Base.IDcard", {
            PNC_IDCard = true,
            PNC_IDCardNPCId = "npc:one",
        })
        local managedDogtag = item("Base.Necklace_DogTag", {
            PsychopatzCore_CorpseItemKey = "ProjectHoomans:faction-dogtag:npc:one",
        })
        local vanillaCard = item("Base.IDcard", {})
        items[1], items[2], items[3] = managedCard, managedDogtag, vanillaCard

        local container = {
            getItems = function() return javaList(items) end,
            Remove = function(_, target)
                for index = #items, 1, -1 do
                    if items[index] == target then table.remove(items, index) end
                end
            end,
        }

        package.preload["PsychopatzCore/Inventory/PsychopatzCorpseItems"] =
            function()
                return { INJECTION_KEY_FIELD = "PsychopatzCore_CorpseItemKey" }
            end

        PNC = {
            BodyLifecycle = {
                Internal = {
                    itemFullType = function(value)
                        return value and value.getFullType and value:getFullType() or ""
                    end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_CorpseItems_Identity.lua"
        )
        local Internal = PNC.BodyLifecycle.Internal
        local target = { getInventory = function() return container end }
        T.equal(Internal.removeManagedIdentityItems(target), 2,
            "managed identity artifacts are removed from the target")
        T.equal(#items, 1, "cleanup leaves one unrelated item")
        T.equal(items[1], vanillaCard, "vanilla ID card is preserved")
    end)

    T.test("corpse_lifecycle_boundary", function()
        -- uses shared kernel T
        local deathSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_Health/PNC_Health_Death.lua"
        )
        local auditSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Audit.lua"
        )
        local corpseSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Corpses.lua"
        )

        T.contains(deathSource, "PNC.BodyLifecycle.CreateVanillaCorpse",
            "death uses the canonical corpse conversion entry point")
        T.falsy(deathSource:find("CreateInertCorpse", 1, true),
            "death has no removed corpse compatibility alias")
        T.contains(auditSource, "Lifecycle.CreateVanillaCorpse",
            "body audit uses the canonical corpse conversion entry point")
        T.falsy(auditSource:find("CreateInertCorpse", 1, true),
            "body audit has no removed corpse compatibility alias")
        T.contains(corpseSource, "IsoDeadBody.new",
            "corpse conversion uses the Build 42 engine constructor")
        T.falsy(corpseSource:find("becomeCorpseSilently", 1, true),
            "corpse conversion does not call an unavailable engine method")
        T.contains(corpseSource, "Internal.announceCorpse(corpse)",
            "corpse conversion explicitly owns multiplayer corpse replication")
        T.falsy(corpseSource:find("CreateInertCorpse", 1, true),
            "body lifecycle exposes no removed compatibility alias")
    end)

    T.test("corpse_reaction_templates", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.path(
            "ProjectHoomans",
            "common_lua",
            "PNC/Conversation/Definitions/Memory/GossipTemplates/Death/CorpseReaction/"
        )
        local definitions = {}
        local ids = {}
        local codes = {}
        local events = {}

        PNC = {
            Conversation = {
                Memory = {
                    RegisterGossipTemplate = function(definition)
                        definitions[#definitions + 1] = definition
                        return true
                    end,
                },
            },
        }

        T.load(ROOT .. "Relative/01_PNC_GossipTemplate.lua")
        T.load(ROOT .. "Friend/01_PNC_GossipTemplate.lua")
        T.load(ROOT .. "Comrade/01_PNC_GossipTemplate.lua")
        T.load(ROOT .. "Hostile/01_PNC_GossipTemplate.lua")
        T.load(ROOT .. "Neutral/01_PNC_GossipTemplate.lua")

        T.equal(#definitions, 49, "corpse reactions include base and revenge variants")
        for _, definition in ipairs(definitions) do
            T.truthy(not ids[definition.id], "gossip IDs must be unique")
            T.truthy(not codes[definition.code], "gossip codes must be unique")
            ids[definition.id] = true
            codes[definition.code] = true
            events[definition.event] = (events[definition.event] or 0) + 1
            T.truthy(definition.textKey, "every reaction has a localized text key")
            local expectedArguments = string.find(definition.event, "revenge", 1, true)
                and 3 or 2
            T.equal(#definition.arguments, expectedArguments,
                "reaction arguments include corpse, faction, and revenge identity")
        end

        for _, event in ipairs({
            "corpse_seen_relative",
            "corpse_seen_friend",
            "corpse_seen_comrade",
            "corpse_seen_hostile",
            "corpse_seen_neutral",
        }) do
            T.equal(events[event], 5, "each relation has five distinct replies")
        end
    end)

    T.test("corpse_rip_and_medical_deadlock", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "common_lua" },
        })

        local function assertEq(actual, expected, msg)
            if actual ~= expected then
                error(string.format("%s (expected %s, got %s)", tostring(msg), tostring(expected), tostring(actual)), 2)
            end
        end

        local function assertTruthy(val, msg)
            if not val then
                error(tostring(msg or "expected truthy value"), 2)
            end
        end

        isServer = function() return true end
        isClient = function() return false end
        PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }

        local RipRules = require "PNC/WorldItems/PNC_WorldItemContext_RipRules"

        local corpseShirt = {
            isClothing = true,
            isEquipped = function() return true end,
            getFabricType = function() return "Cotton" end,
            getDirtyness = function() return 0.5 end,
            getBloodLevel = function() return 0.4 end,
        }

        -- 1) Equipped clothing is protected by default (live NPC's own clothes).
        assertEq(RipRules.InspectRippable(corpseShirt, "Base.Tshirt_DefaultTEXTURE_TINT", "clothing"), nil,
            "Equipped clothing must not be ripped outside corpse source")

        -- 2) Worn clothing on a dead zombie corpse IS rippable into Base.RippedSheets!
        local rip = RipRules.InspectRippable(corpseShirt, "Base.Tshirt_DefaultTEXTURE_TINT", "clothing", {
            sourceType = "corpse",
            allowEquipped = true,
        })
        assertTruthy(rip, "Corpse worn cotton shirt must be rippable")
        assertEq(rip.canRip, true, "Corpse shirt canRip should be true")
        assertEq(rip.outputType, "Base.RippedSheets", "Cotton shirt should rip into Base.RippedSheets")
        assertEq(rip.outputCount, 2, "Cotton shirt should yield 2 ripped sheets")
        assertEq(rip.requiresScissors, false, "Cotton shirt should not require scissors")

        -- 3) Unified dirty-rag disposal onto nearby corpse for garbage collection.
        local corpseAdded = {}
        local sentToContainer = {}
        local invAdded = {}
        sendAddItemToContainer = function(cont, item)
            sentToContainer[#sentToContainer + 1] = { cont = cont, item = item }
        end
        local corpseContainer = {
            AddItem = function(_, ft)
                local obj = { fullType = ft }
                corpseAdded[#corpseAdded + 1] = obj
                return obj
            end,
        }
        local nearbyCorpse = {
            isDeadBody = true,
            getContainer = function() return corpseContainer end,
        }
        local hasCorpse = true
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    if hasCorpse and x == 11 and y == 10 and z == 0 then
                        return {
                            getStaticMovingObjects = function() return { nearbyCorpse } end,
                            getObjects = function() return {} end,
                        }
                    end
                    return { getStaticMovingObjects = function() return {} end, getObjects = function() return {} end }
                end,
            }
        end

        PNC = {
            Treatment = { Internal = {} },
            Skills = {},
            Registry = {},
            Inventory = {
                AddItems = function(_, specs)
                    invAdded[#invAdded + 1] = specs[1].type
                    return true, "ok", { "item_1" }
                end,
            },
        }
        local Treatment = require "PNC/Core/Health/PNC_Treatment/PNC_Treatment_NPCActions"
        local actor = { id = "npc_doc", x = 10, y = 10, z = 0 }

        -- Dirty rag with nearby corpse -> goes onto corpse container (+ MP sync)
        local ok1, reason1 = Treatment.DisposeRemovedDressing(actor, "Base.RippedSheetsDirty")
        assertEq(ok1, true, "Dirty rag disposal should succeed")
        assertEq(reason1, "disposed_on_corpse", "Dirty rag should be placed onto nearby corpse")
        assertEq(#corpseAdded, 1, "Corpse container should receive 1 dirty rag")
        assertEq(corpseAdded[1].fullType, "Base.RippedSheetsDirty", "Exact dirty rag type should be placed on corpse")
        assertEq(#sentToContainer, 1, "MP server should replicate container addition")
        assertEq(#invAdded, 0, "NPC inventory should not be cluttered with disposed dirty rag")

        -- Clean reusable splint stick -> returned to NPC inventory even when corpse is nearby
        local ok2, reason2 = Treatment.DisposeRemovedDressing(actor, "Base.WoodenStick2")
        assertEq(ok2, true, "Clean item recovery should succeed")
        assertEq(reason2, "returned_to_inventory", "Clean splint stick should return to NPC inventory")
        assertEq(invAdded[1], "Base.WoodenStick2", "Clean splint stick should be added to inventory")

        -- Dirty rag with no nearby corpse -> falls back cleanly to NPC inventory
        hasCorpse = false
        local ok3, reason3 = Treatment.DisposeRemovedDressing(actor, "Base.BandageDirty")
        assertEq(ok3, true, "Fallback dirty bandage return should succeed")
        assertEq(reason3, "returned_to_inventory", "With no corpse nearby, dirty bandage falls back to inventory")

        -- 4. Verify player-parity clothing rip scene (Bob_IdleRipSheets + ClothesRipping)
        --    and ClientActionProps WorldStaticModel fallback for clothing hand props.
        local registeredScenes = {}
        PNC.AnimationScenes = {
            Register = function(id, def) registeredScenes[id] = def end,
        }
        package.loaded["PNC/Core/Scavenge/PNC_ScavengeAnimationScenes"] = nil
        require "PNC/Core/Scavenge/PNC_ScavengeAnimationScenes"
        local ripScene = registeredScenes["scavenge.rip"]
        assertEq(ripScene ~= nil, true, "scavenge.rip scene should register")
        assertEq(ripScene.steps[2].id, "rip_cloth", "step 2 should be rip_cloth")
        assertEq(ripScene.steps[2].bump, "RipSheets", "rip_cloth must play RipSheets (Bob_IdleRipSheets) for player parity")
        assertEq(ripScene.steps[2].props.fallbackSecondary, "Base.BurlapPiece", "rip_cloth fallback prop should match vanilla RipClothing prop2")

        local soundsPlayed = {}
        ripScene.onStart({}, { playSound = function(_, s) soundsPlayed[#soundsPlayed + 1] = s end }, {}, ripScene.steps[2])
        assertEq(soundsPlayed[1], "ClothesRipping", "rip_cloth step must play vanilla ClothesRipping sound")

        -- ClientActionProps binds WorldStaticModel -> modData.staticModel when a clothing item has no StaticModel
        local createdModData = {}
        local createdClothingItem = {
            getFullType = function() return "Base.Tshirt_DefaultTEXTURE" end,
            getStaticModel = function() return nil end,
            getWorldStaticItem = function() return "TShirt_Ground" end,
            getModData = function() return createdModData end,
        }
        PNC.Equipment = {
            CreateItem = function() return createdClothingItem end,
        }
        local attachedOverride = {}
        local fakeActions = {
            list = {},
            isEmpty = function(self) return #self.list == 0 end,
            get = function(self, idx) return self.list[idx + 1] end,
            removeElement = function(self, el)
                for i = #self.list, 1, -1 do
                    if self.list[i] == el then table.remove(self.list, i) end
                end
            end,
        }
        ISBaseTimedAction = {
            derive = function(self)
                local cls = {}
                cls.__index = cls
                return cls
            end,
            new = function(cls, character)
                return setmetatable({
                    character = character,
                    create = function(self)
                        self.action = {
                            setCustomRemoteTimedActionSync = function() end,
                            setOverrideHandModelsObject = function(_, p, s)
                                attachedOverride.primary = p
                                attachedOverride.secondary = s
                            end,
                            stopTimedActionAnim = function() end,
                        }
                    end,
                }, cls)
            end,
        }
        package.loaded["PNC/Core/Visuals/PNC_ActionProps"] = nil
        package.loaded["PNC/ActionProps/PNC_ClientActionProps"] = nil
        require "PNC/Core/Visuals/PNC_ActionProps"
        local ClientActionProps = dofile("Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/client/PNC/ActionProps/PNC_ClientActionProps.lua")
        PNC.Equipment = {
            CreateItem = function() return createdClothingItem end,
        }
        local mockNpcBody = {
            getCharacterActions = function() return fakeActions end,
            StartAction = function(_, a) fakeActions.list[1] = a end,
        }
        local attachOk, attachReason = ClientActionProps.Attach(mockNpcBody, {
            source = "visual_override",
            secondaryFullType = "Base.Tshirt_DefaultTEXTURE",
            hand = "secondary",
            sceneId = "scavenge.rip",
            revision = 1,
        })
        assertEq(attachOk, true, "ClientActionProps.Attach should succeed for clothing item: " .. tostring(attachReason))
        assertEq(attachedOverride.secondary, createdClothingItem, "clothing item should attach to secondary hand")
        assertEq(createdModData.staticModel, "TShirt_Ground", "clothing WorldStaticModel must bind to modData.staticModel so PZ renders it in hand")

        print("PASS: pnc_corpse_rip_and_medical_deadlock_smoke")
    end)
end)

return T.finish("health_medical.health_medical_alpha")
