-- @allow-fault-injection: isolated unit seam stubs for Phase R1 corpse hygiene, bitten reanimation, treatment alert gating, and reanimation beats
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("health_medical.corpse_hygiene_and_reanimation", function()
    local function makeList(backing)
        backing = backing or {}
        return {
            _items = backing,
            size = function(self) return #self._items end,
            get = function(self, idx) return self._items[idx + 1] end,
            add = function(self, v) self._items[#self._items + 1] = v end,
        }
    end

    local function makeItem(fullType, name, modData, nestedContainer)
        local item = {
            _fullType = fullType,
            _name = name or fullType,
            _modData = modData or {},
            _nested = nestedContainer,
            getFullType = function(self) return self._fullType end,
            getName = function(self) return self._name end,
            setName = function(self, n) self._name = n end,
            getModData = function(self) return self._modData end,
            setCondition = function() end,
        }
        if nestedContainer then
            item.getInventory = function(self) return self._nested end
        end
        return item
    end

    local function makeContainer(items)
        local list = makeList(items or {})
        local container = {
            _list = list,
            explored = false,
            getItems = function(self) return self._list end,
            setExplored = function(self, v) self.explored = v == true end,
            isExplored = function(self) return self.explored == true end,
            AddItem = function(self, item)
                for i = 1, #self._list._items do
                    if self._list._items[i] == item then return item end
                end
                self._list._items[#self._list._items + 1] = item
                return item
            end,
            Remove = function(self, item)
                for i = #self._list._items, 1, -1 do
                    if self._list._items[i] == item then
                        table.remove(self._list._items, i)
                        return true
                    end
                end
                return false
            end,
            contains = function(self, item)
                for i = 1, #self._list._items do
                    if self._list._items[i] == item then return true end
                end
                return false
            end,
        }
        return container
    end

    T.test("corpse conversion marks root and nested bags explored and strips unmanaged vanilla ID cards", function()
        local bagContainer = makeContainer({
            makeItem("Base.Bandage", "Bandage"),
        })
        local bagItem = makeItem("Base.Bag_DuffelBag", "Duffel Bag", {}, bagContainer)
        local foreignID = makeItem("Base.IDcard_Male", "ID Card: Angel Fairbanks", {})
        local staleToken = makeItem("Base.IDcard", "PNC Live Shell Token", {
            PNC_LiveShellToken = true,
            PNC_LiveShellTokenVersion = 1,
            PNC_LiveShellTokenNPCId = "npc_gilberto",
        })
        local liveContainer = makeContainer({ foreignID, staleToken, bagItem })
        local zombieModData = { PNC_UUID = "npc_gilberto", PNC_BodyLease = "lease_1" }
        local createdCorpse = nil

        local zombie = {
            getX = function() return 10744 end,
            getY = function() return 10079 end,
            getZ = function() return 0 end,
            getInventory = function() return liveContainer end,
            getModData = function() return zombieModData end,
            getWornItems = function() return makeList({}) end,
            getAttachedItems = function() return makeList({}) end,
            getItemVisuals = function() return makeList({}) end,
            setReanimate = function() end,
            setReanim = function() end,
            getPersistentOutfitID = function() return 12345 end,
        }

        _G.IsoDeadBody = {
            new = function(src)
                local corpseData = {}
                for k, v in pairs(src:getModData()) do corpseData[k] = v end
                createdCorpse = {
                    _container = src:getInventory(),
                    _modData = corpseData,
                    _fakeDead = true,
                    _reanimateTime = 0,
                    getX = function() return src:getX() end,
                    getY = function() return src:getY() end,
                    getZ = function() return src:getZ() end,
                    getContainer = function(self) return self._container end,
                    getInventory = function(self) return self._container end,
                    getModData = function(self) return self._modData end,
                    setFakeDead = function(self, v) self._fakeDead = v end,
                    setReanimateTime = function(self, t) self._reanimateTime = t end,
                }
                -- Mirror Build 42 IsoDeadBody constructor resetting explored=false for non-player IsoZombie.
                createdCorpse._container:setExplored(false)
                return createdCorpse
            end,
        }
        _G.getCell = function() return { getGridSquare = function() return nil end } end
        _G.isServer = function() return false end

        package.loaded["PsychopatzCore/Inventory/PsychopatzCorpseItems"] = {
            INJECTION_KEY_FIELD = "PsychopatzCore_CorpseItemKey",
            IsAuthority = function() return true end,
            AddExisting = function(c, item) c:AddItem(item); return item end,
            ApplyState = function(item, spec)
                if spec.customName and item.setName then item:setName(spec.customName) end
                if type(spec.modData) == "table" then
                    local md = item:getModData()
                    for k, v in pairs(spec.modData) do md[k] = v end
                end
            end,
            Find = function(c, spec)
                local items = c:getItems()
                for i = 0, items:size() - 1 do
                    local cand = items:get(i)
                    if spec.match and spec.match(cand) then return cand end
                end
                return nil
            end,
            Inject = function(c, spec)
                local existing = nil
                local items = c:getItems()
                for i = 0, items:size() - 1 do
                    local cand = items:get(i)
                    if spec.match and spec.match(cand) then existing = cand; break end
                end
                if existing then return existing, false, "existing" end
                local created = spec.create and spec.create() or makeItem(spec.fullType)
                if spec.customName then created:setName(spec.customName) end
                if type(spec.modData) == "table" then
                    local md = created:getModData()
                    for k, v in pairs(spec.modData) do md[k] = v end
                end
                c:AddItem(created)
                return created, true, "created"
            end,
        }
        package.loaded["PsychopatzCore/Inventory/PsychopatzContainerSync"] = {
            SyncRemovedItem = function() end,
        }

        PNC = {
            Core = {
                IsAuthority = function() return true end,
                GenerateID = function(prefix) return tostring(prefix) .. "_1" end,
                Now = function() return 1000 end,
            },
            Const = {
                PRESENCE_CORPSE = "corpse",
                BODY_TAG_VERSION = 1,
            },
            Equipment = {
                CreateItem = function(ft) return makeItem(ft) end,
            },
            BodyLifecycle = {
                PendingCorpses = {},
                Internal = {
                    worldHour = function() return 100 end,
                    itemFullType = function(item) return item and item.getFullType and item:getFullType() or "" end,
                    ensureRuntime = function(rec) rec.runtime = rec.runtime or {}; return rec.runtime end,
                    normalizeOnlineID = function() return nil end,
                    clearBodyCombat = function() end,
                    captureWornEntries = function() return {} end,
                    applyCorpseWornItems = function() end,
                    detachLiveBody = function() end,
                    mark = function() end,
                    announceCorpse = function() end,
                    removeZombie = function() end,
                    forEachCorpse = function() end,
                },
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_CorpseItems_Identity.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_CorpseItems_Materialize.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Corpses.lua")

        local record = {
            id = "npc_gilberto",
            name = "Gilberto patz",
            x = 10744, y = 10079, z = 0,
            inventory = { items = {} },
            runtime = {},
        }

        local ok, corpse = PNC.BodyLifecycle.CreateVanillaCorpse(record, zombie, "vital_part_Neck")
        T.truthy(ok, "corpse conversion succeeds")
        T.equal(corpse, createdCorpse, "returns created IsoDeadBody")
        T.equal(corpse:getContainer():isExplored(), true,
            "corpse container is marked explored so ItemPickerJava never injects vanilla loot")
        T.equal(bagContainer:isExplored(), true,
            "nested backpack container is marked explored so Zombie Bag rolls never fire")

        local idCards = {}
        local items = corpse:getContainer():getItems()
        for i = 0, items:size() - 1 do
            local it = items:get(i)
            local ft = it:getFullType()
            if string.find(ft, "IDcard", 1, true) then
                idCards[#idCards + 1] = it
            end
        end
        T.equal(#idCards, 1, "exactly one managed ID card remains on the corpse")
        T.equal(idCards[1]:getName(), "ID Card: Gilberto patz",
            "remaining ID card belongs to the dead NPC")
        T.equal(idCards[1]:getModData().PNC_IDCard, true,
            "remaining ID card carries canonical PNC_IDCard flag")
    end)

    T.test("bitten NPC killed by vital_part_Neck promotes infection to fatal and queues reanimation", function()
        local now = 10000
        local storageDir = { deathMarkers = {} }
        local savedMarker = nil

        package.loaded["PNC/Core/Persistence/PNC_NPCShardStore"] = {
            PruneDeathMarkers = function() return 0, 0 end,
        }

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                GenerateID = function(prefix) return tostring(prefix) .. "_tok" end,
                Clamp = function(v, lo, hi)
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
            },
            Const = {
                PRESENCE_CORPSE = "corpse",
                RECENT_DAMAGE_SHOW_MS = 5000,
            },
            Sandbox = {
                NPCZombieInfectionChance = function() return 100 end,
                NPCInfectionMortalityHours = function() return 48 end,
                NPCReanimationSeconds = function() return 3 end,
                ZombieMortalityMode = function() return 5 end,
            },
            Health = {
                Ensure = function(rec)
                    rec.health = rec.health or { current = 100, max = 100, state = "normal", body = {} }
                    return rec.health
                end,
            },
            NPCWounds = {
                Internal = {
                    WorldHour = function() return 50.0 end,
                    RandomPercent = function() return 0 end,
                    SetKnoxFever = function() end,
                },
                Ensure = function(rec)
                    rec.health = rec.health or { current = 100, max = 100, state = "normal" }
                    rec.health.body = rec.health.body or { wounds = {} }
                    return rec.health.body
                end,
                SetOverallHealth = function(rec, val) rec.health.current = val end,
            },
            Registry = {
                GetStorageDirectory = function() return storageDir end,
                RemoveRecord = function() end,
                MarkDirty = function() end,
            },
            BodyLifecycle = {
                Internal = {
                    worldHour = function() return 50.0 end,
                    ensureRuntime = function(rec) rec.runtime = rec.runtime or {}; return rec.runtime end,
                },
                CreateVanillaCorpse = function(rec)
                    rec.corpse = { token = "corpse_tok", x = rec.x, y = rec.y, z = rec.z, createdWorldHour = 50.0 }
                    return true, {}
                end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Infection_Progression.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Infection_Lifecycle.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Registry/PNC_DeathMarkers.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_Death.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Reanimation.lua")

        local gilberto = {
            id = "npc_gilberto_neck",
            name = "Gilberto patz",
            alive = true,
            colonyOwned = true,
            x = 10, y = 20, z = 0,
            health = { current = 65, max = 100, state = "normal", body = { wounds = {} } },
            runtime = {},
        }
        local infected = PNC.NPCWounds.ForceInfection(gilberto, "RightThigh", "bite")
        T.equal(infected, true, "bite applies active Knox infection")
        T.equal(gilberto.health.body.infection.active, true, "infection active before death")
        T.equal(gilberto.health.body.infection.fatal, false, "infection not yet fatal before death")

        local killed, marker = PNC.Health.Kill(gilberto, { setHealth = function() end }, "vital_part_Neck", {
            partId = "Neck",
            type = "zombie_laceration",
        })
        savedMarker = marker
        T.truthy(killed, "vital-part kill succeeds")
        T.equal(gilberto.health.body.infection.fatal, true,
            "Health.Kill promotes active Knox infection to fatal on vital-part death")
        T.truthy(savedMarker ~= nil and savedMarker.infected == true,
            "death marker records infected=true for reanimation")
        T.equal(PNC.BodyLifecycle.IsReanimationDue(savedMarker), false,
            "reanimation waits for NPCReanimationSeconds delay")

        now = now + 3500
        T.equal(PNC.BodyLifecycle.IsReanimationDue(savedMarker), true,
            "bitten NPC killed by vital_part_Neck becomes due for reanimation after delay")

        -- Headshot death must NOT promote active infection.
        local headshotVictim = {
            id = "npc_headshot",
            name = "Headshot Victim",
            alive = true,
            colonyOwned = true,
            x = 12, y = 22, z = 0,
            health = { current = 50, max = 100, state = "normal", body = { wounds = {} } },
            runtime = {},
        }
        PNC.NPCWounds.ForceInfection(headshotVictim, "Hand_L", "bite")
        local _, hsMarker = PNC.Health.Kill(headshotVictim, { setHealth = function() end }, "knox_suicide_headshot", {
            destroyedHead = true,
        })
        T.equal(headshotVictim.health.body.infection.fatal, false,
            "destroyed head does not promote infection to fatal")
        T.equal(hsMarker.infected, false, "headshot death marker is not infected")
    end)

    T.test("distant zombie groupAlert does not abort critical-HP self-bandaging", function()
        local now = 1000
        local consumed = 0
        local treatable = true
        local groupAlert = {
            kind = "zombie",
            zombieId = "z_far_yard",
            x = 7, y = 0, z = 0,
            distSq = 49,
            alertRadius = 12,
            groupAlert = true,
            visible = false,
            alertOnly = true,
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                TACTICAL_CLASS_HOSTILE = "hostile",
                NPC_ZOMBIE_DEFENSE_RADIUS = 2.2,
                SELF_BANDAGE_INTERRUPT_RADIUS = 7,
                NPC_GROUP_ALERT_RADIUS = 12,
                SELF_BANDAGE_RETRY_MS = 5000,
                ABSTRACT_SELF_BANDAGE_INTERVAL_MS = 30000,
            },
            Core = { Now = function() return now end },
            Perception = {
                ResolveRecentAttacker = function() return nil end,
                FindImmediateZombieThreat = function() return nil end,
                FindNPCGroupAlert = function() return groupAlert end,
                FindNearestEnemyNPC = function() return nil end,
                FindNearestEnemyZombie = function() return nil end,
                FindNearestEnemyPlayer = function() return nil end,
            },
            NPCWounds = {
                FindTreatableWound = function() return treatable and "LowerLeg_R" or nil end,
            },
            Treatment = {
                FindNPCBandage = function()
                    return { fullType = "Base.Bandage", displayName = "Bandage" }
                end,
                HasNPCBandage = function() return true end,
                GetNPCBandageDuration = function() return 1000 end,
                TryNPCBandage = function()
                    consumed = consumed + 1
                    treatable = false
                    return true, "Bandage"
                end,
            },
            Animation = {
                PlayBump = function() end,
                MaintainBump = function() end,
                FinishBump = function() end,
            },
            BehaviorMoveIntent = { Hold = function() end },
            CombatTactics = { ClearRetreatState = function() end },
            BehaviorCommon = {
                SetCombatTarget = function(rec, target) rec.runtime.target = target; return true end,
                ClearCombatTarget = function(rec) rec.runtime.target = nil end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Treatment.lua")

        local carroll = {
            id = "npc_carroll",
            alive = true,
            tacticalClass = "colonist",
            hostility = { attackNPCs = true, attackZombies = true },
            presenceState = "live",
            x = 0, y = 0, z = 0,
            health = { current = 15, max = 100, state = "normal" },
            runtime = {},
        }
        local body = {
            getModData = function() return {} end,
            getEmitter = function() return { playSound = function() end } end,
        }

        T.equal(PNC.BehaviorTreatment.Tick(carroll, body, now), true,
            "critical-HP NPC starts bandaging despite distant zombie groupAlert")
        T.equal(carroll.runtime.selfTreatment.phase, "bandaging",
            "entered bandaging phase instead of yielding to distant zombie alert")
        T.equal(carroll.runtime.target, nil,
            "distant zombie groupAlert was not jammed into runtime.target")

        now = now + 1100
        T.equal(PNC.BehaviorTreatment.Tick(carroll, body, now), true,
            "completes bandaging while distant zombie stays far away")
        T.equal(consumed, 1, "bandage applied cleanly")
    end)

    T.test("reanimation tragedy beat bypasses neutral stream cooldown and death/reanim pools define distinct reply rules", function()
        local capturedPlan = nil
        package.loaded["PNC/ConvoEngine/ActorDialogueProfile"] = {
            ResolveBond = function()
                return { bondScore = 80, bondTier = "squad", bondVocative = "Carroll", bondNoun = "Carroll" }
            end,
        }
        local registeredHooks = {}
        PNC = {
            Core = { Now = function() return 5000 end },
            ConvoEngine = {
                DialogueBeats = {
                    RegisterHook = function(name, def) registeredHooks[name] = def end,
                    BuildWorldThread = function(a, b, spec)
                        capturedPlan = { a = a, b = b, spec = spec }
                        return capturedPlan
                    end,
                },
            },
        }
        T.load("ProjectHoomans", "server", "PNC/ConvoEngine/Beats/PNC_SemanticBeats_TragedyAndReanimation.lua")
        local hook = registeredHooks["combat.ally_reanimated"]
        T.truthy(hook ~= nil, "combat.ally_reanimated hook registered")
        local plan = hook.evaluate({}, {
            anchor = { id = "npc_sara", alive = true },
            partner = { id = "npc_arturo", alive = true },
            victimID = "npc_carroll",
            victimName = "Carroll",
            bondTier = "squad",
        })
        T.equal(plan.spec.cooldownMs, 0, "reanimation beat bypasses stream cooldown")
        T.equal(plan.spec.familyCooldownMs, 0, "reanimation beat bypasses family cooldown")
        T.equal(plan.spec.interrupt, true, "reanimation beat interrupts prior death line")
        T.equal(plan.spec.streamKey, "tragedy_reanim:npc_sara", "dedicated reanimation stream key")

        local capturedPools = nil
        package.loaded["PsychopatzCore/ConvoEngine/Dialogue"] = {
            Define = function(def) capturedPools = def.pools end,
        }
        T.load("ProjectHoomans", "common_shared", "PNC/Dialogue/Social/conflict_and_reactions.lua")
        local hasDeathReply = false
        local hasReanimReply = false
        for _, rule in ipairs(capturedPools["semantic.corpse.death_witness"]) do
            if rule.when and rule.when.combatReactionRole == "reply" then hasDeathReply = true end
        end
        for _, rule in ipairs(capturedPools["semantic.corpse.reanimated"]) do
            if rule.when and rule.when.combatReactionRole == "reply" then hasReanimReply = true end
        end
        T.equal(hasDeathReply, true, "death_witness pool has distinct reply rules")
        T.equal(hasReanimReply, true, "reanimated pool has distinct reply rules")
    end)
end)

T.finish("health_medical.corpse_hygiene_and_reanimation")
