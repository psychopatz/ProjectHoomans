-- Consolidated ProjectHoomans domain test suite: inventory_equipment/inventory_equipment_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("inventory_equipment.inventory_equipment_alpha", function()
    T.test("actor_inventory_bridge", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")

        local Core = require "PsychopatzCore/Actors/PsychopatzActors"
        local ActorInventory = Core.Inventory
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local Bridge = PNC.Inventory.ActorInventoryBridge
            or require "PNC/Core/Inventory/PNC_Inventory/Persistence/PNC_Inventory_ActorBridge"

        local function itemIDs(payload)
            local ledger, reason = ActorInventory.Decode(payload)
            T.truthy(ledger, reason)
            local output = {}
            for _, entry in ipairs(ledger:List()) do
                output[#output + 1] = entry.itemId
            end
            table.sort(output, function(a, b) return a < b end)
            return output
        end

        local function hasID(values, expected)
            for _, value in ipairs(values) do
                if value == expected then return true end
            end
            return false
        end

        local registry = Core.NewRegistry()
        local actor, reason = registry:Create({
            actorId = "npc:actor-inventory-bridge",
            identitySeed = "actor-inventory-bridge-seed",
            archetypeID = "General",
        })
        T.truthy(actor, reason)
        T.equal(actor.personalInventory.mode, "SEED_ONLY",
            "fixture starts compact")

        local record = PNC.Types.NewRecord({
            id = actor.actorId,
            displayName = actor.identity.displayName,
            identitySeed = actor.identity.identitySeed,
            identity = actor.identity,
            appearance = actor.appearance,
            archetypeID = "General",
            x = 10, y = 20, z = 0,
            persist = true,
        })
        T.truthy(record, "Hoomans record fixture")

        local hydrated, sourceMode = Bridge.HydrateRecord(record, actor)
        T.truthy(hydrated, sourceMode)
        T.equal(sourceMode, "SEED_ONLY", "seed-only source hydrated")
        T.equal(record.runtime.coreInventoryHydrated, true,
            "Core inventory hydration marker")
        T.equal(PNC.Inventory.Internal.countMapEntries(record.inventory.items), 3,
            "deterministic Core baseline hydrated into Hoomans inventory")
        T.equal(record.equipment.worn.Tshirt, "Base.Tshirt_DefaultTEXTURE_TINT",
            "untouched generated NPC retains its starter shirt on canonical Tshirt slot")
        T.equal(record.equipment.worn.Torso_Upper, nil,
            "legacy Torso_Upper slot is no longer emitted by Core")

        local unchanged, unchangedMode, unchangedReason =
            Bridge.CaptureRecord(record, actor)
        T.truthy(unchanged, unchangedReason)
        T.equal(unchangedMode, "SEED_ONLY",
            "unchanged physical/logical inventory collapses to seed-only")

        local foundID = actor.actorId .. ":found:bandage"
        local added, addReason = PNC.Inventory.AddItems(record, {
            {
                id = foundID,
                type = "Base.Bandage",
                stack = 1,
                origin = "world",
            },
        }, "root", "actor_bridge_fixture_add")
        T.truthy(added, addReason)

        local changed, changedMode, changedReason =
            Bridge.CaptureRecord(record, actor)
        T.truthy(changed, changedReason)
        T.equal(changedMode, "BASELINE_DELTA",
            "durable physical change becomes baseline delta")
        T.truthy(hasID(itemIDs(changed), foundID),
            "durable added item captured by exact item ID")

        local changedActor = {}
        for key, value in pairs(actor) do changedActor[key] = value end
        changedActor.personalInventory = changed

        local rehydratedRecord = PNC.Types.NewRecord({
            id = actor.actorId,
            displayName = actor.identity.displayName,
            identitySeed = actor.identity.identitySeed,
            identity = actor.identity,
            appearance = actor.appearance,
            archetypeID = "General",
            x = 10, y = 20, z = 0,
            persist = true,
        })
        T.truthy(Bridge.HydrateRecord(rehydratedRecord, changedActor),
            "delta rehydrates")
        T.truthy(rehydratedRecord.inventory.items[foundID],
            "delta item restored into Hoomans logical inventory")

        local repeated, repeatedMode, repeatedReason =
            Bridge.CaptureRecord(rehydratedRecord, changedActor)
        T.truthy(repeated, repeatedReason)
        T.equal(repeatedMode, "BASELINE_DELTA",
            "repeated capture remains delta")
        T.truthy(hasID(itemIDs(repeated), foundID),
            "repeated capture preserves durable item")

        local firstBytes = #assert(Json.Encode(changed))
        local repeatedBytes = #assert(Json.Encode(repeated))
        T.truthy(repeatedBytes <= firstBytes + 64,
            "repeated capture does not accumulate historical delta bloat")

        local appearance = PNC.Identity.Appearance
        local exclusive = appearance.AreExclusive
        appearance.AreExclusive = function(first, second)
            return first == "SweaterHat" and second == "Hat"
        end
        local ledger = assert(ActorInventory.CreateBaselineFromPayload(actor.personalInventory))
        local hat = assert(ledger:Add({ itemId = "a:hat", fullType = "Base.Hat_BaseballCap" }))
        local hood = assert(ledger:Add({ itemId = "b:hood", fullType = "Base.HoodieUP_WhiteTINT" }))
        assert(ledger:SetEquipmentState({ worn = { Hat = hat.itemId, SweaterHat = hood.itemId } }))
        local conflictingActor = { personalInventory = assert(ledger:ToPayload("BASELINE_DELTA")) }
        local inventory = assert(Bridge.HydrateRecord(rehydratedRecord, conflictingActor))
        T.truthy(inventory.items[hat.itemId], "exclusive hat survives reload")
        T.equal(inventory.items[hat.itemId].wornSlot, nil, "hat is carried loose after reload")
        T.equal(inventory.worn.SweaterHat, hood.itemId, "hood stays worn")
        local revision = inventory.revision
        local worn, reason = PNC.Inventory.SetWorn(rehydratedRecord, hat.itemId, "Hat")
        T.falsy(worn, "a manual wear request respects the current outfit")
        T.equal(reason, "worn_slot_conflict")
        T.equal(inventory.revision, revision, "a conflicting action produces no inventory mutation")
        local repaired, mode = Bridge.CaptureRecord(rehydratedRecord, conflictingActor)
        T.equal(mode, "BASELINE_DELTA", "conflict resolution retains compact persistence")
        local restored = assert(ActorInventory.Decode(repaired))
        T.truthy(restored:Get(hat.itemId), "unequipped item is saved with its inventory ID")
        T.equal(restored.equipment.worn.Hat, nil, "unequipped item has no saved wear assignment")
        T.equal(restored.equipment.worn.SweaterHat, hood.itemId, "compatible outfit state is saved")
        appearance.AreExclusive = exclusive
    end)

    T.test("context_inventory_access", function()
        -- uses shared kernel T
        local CLIENT_ROOT = T.path("ProjectHoomans", "client", "")

        local function findOption(menu, name)
            for index = 1, #menu.options do
                if menu.options[index].name == name then return menu.options[index] end
            end
            return nil
        end

        local function newMenu()
            local menu = { options = {} }
            function menu:addOption(name, target, callback)
                local option = { name = name, target = target, callback = callback }
                self.options[#self.options + 1] = option
                return option
            end
            return menu
        end

        local debugAuthorized = false
        local registeredProvider
        local openedCharacter
        local openedInventory
        local player = {
            getUsername = function() return "alice" end,
            getOnlineID = function() return 7 end,
        }

        PNC = {
            Const = { INVENTORY_INTERACTION_RADIUS = 3 },
            Client = {
                CanUseDebug = function() return debugAuthorized end,
            },
            CompanionCommands = {
                IsCompanion = function(record)
                    return record and record.recruited == true
                end,
                IsOwnedByPlayer = function(record, targetPlayer)
                    return record and targetPlayer
                        and record.ownerUsername == targetPlayer:getUsername()
                end,
                CanPlayerCommand = function(record, targetPlayer)
                    return record and record.recruited == true
                        and record.ownerUsername == targetPlayer:getUsername()
                end,
            },
            ContextHub = {
                RegisterProvider = function(provider)
                    registeredProvider = provider
                end,
            },
            CharacterWindow = {
                Toggle = function(id) openedCharacter = id end,
            },
            InventoryWindow = {
                Open = function(id) openedInventory = id end,
            },
        }

        getText = function(key) return key end

        T.load(CLIENT_ROOT
            .. "PNC/UI/Context/Providers/PNC_ContextProvider_Inventory.lua")

        local owned = {
            id = "owned",
            snapshot = {
                recruited = true,
                ownerUsername = "alice",
            },
        }
        local neutral = {
            id = "neutral",
            snapshot = {
                recruited = false,
                tacticalClass = "neutral",
            },
        }

        T.equal(registeredProvider.isEnabled(owned, player), true,
            "owned companion access hidden outside debug")
        local menu = newMenu()
        registeredProvider.addOptions(menu, owned, player)
        local viewOption = findOption(menu, "View Character")
        local inventoryOption = findOption(menu, "Inventory")
        T.equal(viewOption ~= nil, true, "owned companion character option")
        T.equal(inventoryOption ~= nil, true, "owned companion inventory option")
        viewOption.callback()
        inventoryOption.callback()
        T.equal(openedCharacter, "owned", "owned character target")
        T.equal(openedInventory, "owned", "owned inventory target")

        T.equal(registeredProvider.isEnabled(neutral, player), false,
            "neutral inventory exposed without debug")
        debugAuthorized = true
        T.equal(registeredProvider.isEnabled(neutral, player), true,
            "debug neutral inventory access hidden")
        menu = newMenu()
        registeredProvider.addOptions(menu, neutral, player)
        viewOption = findOption(menu, "View Character")
        inventoryOption = findOption(menu, "Inventory")
        T.equal(viewOption ~= nil, true, "debug neutral character option")
        T.equal(inventoryOption ~= nil, true, "debug neutral inventory option")
        viewOption.callback()
        inventoryOption.callback()
        T.equal(openedCharacter, "neutral", "debug character target")
        T.equal(openedInventory, "neutral", "debug inventory target")
    end)

    T.test("dynamic_trading_canonical_slot", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local native = setmetatable({}, { __tostring = function() return 'base:shirt' end })
        PNC = { Inventory = { Internal = {} }, Identity = {}, Core = {} }
        local internal = PNC.Inventory.Internal
        internal.normalizeString = function(value) return value ~= nil and tostring(value) or nil end
        internal.createBaseInventory = function() return { items = {}, template = {} } end
        internal.createItem = function(_, inventory, spec) inventory.items[#inventory.items + 1] = spec; return spec end
        internal.calculateWeights = function() end
        PNC.Equipment = { CreateItem = function(id)
            if id == 'Base.Shirt' then return { { getBodyLocation = function() return native end } } end
            return { getBodyLocation = function() return nil end }
        end }
        T.load('ProjectHoomans', 'shared', 'PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Templates.lua')
        local record = { inventoryAuthority = 'canonical', weaponMode = 'mixed', startingItems = {
            { type = 'Base.Shirt', wornSlot = 'Torso_Upper', itemState = { visualTextureChoice = 6 } },
            { type = 'Mod.LegacyGarment', wornSlot = 'mod:custom' },
        } }
        local snapshot = internal.buildTemplateSnapshot(record)
        T.equal(snapshot.items[1].wornSlot, 'base:shirt', 'canonical clothing resolves compact aliases through native item metadata')
        T.equal(snapshot.items[1].itemState.visualTextureChoice, 6, 'native slot resolution preserves canonical item visuals')
        T.equal(snapshot.items[2].wornSlot, 'mod:custom', 'items without native metadata retain provider-owned slot identity')
        T.equal(snapshot.template.weaponMode, 'mixed', 'canonical provider combat policy remains authoritative')
        T.equal(record.startingItems[1].wornSlot, 'Torso_Upper', 'native projection never rewrites provider-owned source data')
    end)

    T.test("equipment_debug", function()
        -- uses shared kernel T
        local ROOT =
            T.path("ProjectHoomans", "root", "")

        local api = T.read(ROOT .. "shared/PNC/Core/API/PNC_API.lua")
            .. T.read(
                "ProjectHoomans",
                "shared",
                "PNC/Core/API/PNC_API/DebugCommands.lua"
            )
        local serverRoute = T.read(
            ROOT .. "server/PNC/Networking/Handlers/"
                .. "PNC_ServerDebugCommandHandler.lua"
        ) .. T.read(
            ROOT .. "server/PNC/Networking/Handlers/"
                .. "ServerDebugCommandHandler/"
                .. "PNC_ServerDebugCommandHandler_ApiActions.lua"
        )
        local monitor = T.read(ROOT .. "client/PNC/UI/PNC_NPCMonitor.lua")
        local view = T.read(
            ROOT .. "client/PNC/UI/NPCMonitor/PNC_NPCMonitorView.lua"
        )
        local diagnostics = T.read(
            ROOT
                .. "shared/PNC/Core/Presence/PNC_BodyLifecycle/"
                .. "PNC_BodyLifecycle_Diagnostics.lua"
        )

        T.contains(
            api,
            'command == "set_equipment_slot"',
            "server-authoritative slot mutation"
        )
        T.contains(
            api,
            "syncAndApplyEquipment(record, \"debug_equipment_slot\")",
            "inventory/equipment reconciliation"
        )
        T.contains(
            serverRoute,
            'set_equipment_slot = true',
            "MP debug routing"
        )
        T.contains(
            monitor,
            "function ISPNCNPCMonitor:onEquipment(button)",
            "equipment manager action"
        )
        T.contains(
            monitor,
            '"Back / bag"',
            "bag and back slot controls"
        )
        T.contains(
            view,
            '"equipment", "UI_PNC_MonitorEquipment"',
            "monitor equipment button"
        )
        T.contains(
            view,
            '"overlay_camp"',
            "monitor camp overlay button"
        )
        T.contains(
            diagnostics,
            "equipment = Core.DeepCopy(record.equipment or {})",
            "equipment diagnostics snapshot"
        )
    end)

    T.test("equipment_generation", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
        local COMMON_ROOT = T.path("ProjectHoomans", "common_lua", "")
        local CORE_ROOT = T.path("PsychopatzCore", "common", "")

        T.addPackagePaths()

        local function deepCopy(value)
            local output
            local key
            if type(value) ~= "table" then return value end
            output = {}
            for key, value in pairs(value) do output[key] = deepCopy(value) end
            return output
        end

        local rangedTypes = {
            ["Base.Pistol"] = true,
            ["Base.Revolver"] = true,
            ["Base.DoubleBarrelShotgun"] = true,
        }

        SandboxVars = {
            ProjectHoomans = {
                NPCMeleeWeaponSpawnChance = 70,
                NPCRangedWeaponSpawnChance = 20,
            },
        }

        PNC = {
            Const = {
                INVENTORY_OPLOG_MAX = 32,
                GENERATOR_VERSION = 2,
                INVENTORY_HARD_CAPACITY_MULTIPLIER = 3,
                STAMINA_MELEE_COST = 20,
                STAMINA_RANGED_COST = 10,
                STAMINA_DOWNED_SHOVE_COST = 8,
                STAMINA_ATTACK_MIN_RESERVE = 10,
                STAMINA_RECOVERY_IDLE = 7,
                STAMINA_RECOVERY_MOVING = 4.5,
                STAMINA_RECOVERY_COMBAT = 3,
                STAMINA_RECOVERY_DOWNED = 2.5,
                STAMINA_VISIBLE_MS = 4000,
                STAMINA_MOVE_DRAIN_WALK = 3,
                STAMINA_MOVE_DRAIN_RUN = 10,
                STAMINA_MOVE_DRAIN_SNEAK = 4,
                STAMINA_MOVE_DRAIN_CRAWL = 2.2,
                STAMINA_MOVE_DRAIN_RECOVERY_WALK = 1.4,
                STAMINA_MOVE_DRAIN_RECOVERY_SNEAK = 1.8,
                STAMINA_MOVE_EXHAUST_PAUSE = 0.25,
                STAMINA_MOVE_EXHAUST_RESUME = 0.4,
                STAMINA_MOVE_RECOVERY_PAUSE = 0.35,
                STAMINA_MOVE_RECOVERY_RESUME = 0.5,
                STAMINA_MOVE_CRAWL_PAUSE = 0.6,
                STAMINA_MOVE_CRAWL_RESUME = 0.75,
                STAMINA_SPRINT_BREATHER_MS = 900,
                ENCUMBRANCE_SEVERE_RATIO = 1.75,
                ENCUMBRANCE_DAMAGE_INTERVAL_MS = 5000,
                ENCUMBRANCE_DAMAGE_AMOUNT = 1,
                ENCUMBRANCE_DAMAGE_FLOOR_RATIO = 0.75,
            },
            Core = {
                DeepCopy = deepCopy,
                LogWarn = function() end,
                Now = function() return 0 end,
            },
            Sandbox = {},
            Identity = {
                NormalizeSeed = function(seed) return tonumber(seed) or 1 end,
                MixSeed = function(seed, salt)
                    local value = tonumber(seed) or 1
                    local text = tostring(salt)
                    local i
                    for i = 1, #text do
                        value = (value * 33 + string.byte(text, i)) % 2147483646
                    end
                    return math.max(1, value)
                end,
                Index = function(seed, salt, count)
                    return (PNC.Identity.MixSeed(seed, salt) % count) + 1
                end,
                Float = function(seed, salt)
                    return PNC.Identity.MixSeed(seed, salt) / 2147483646
                end,
                RollAppearance = function()
                    return { outfitItems = {} }
                end,
            },
            Archetypes = {
                Get = function(id)
                    return {
                        id = id or "General",
                        loadout = {
                            bagChoices = {},
                            supplies = {},
                        },
                    }
                end,
            },
            Equipment = {
                CreateItem = function(fullType)
                    local isBag = fullType == "Base.Bag_Test"
                    return {
                        IsWeapon = function() return not isBag end,
                        getActualWeight = function()
                            return fullType == "Base.HeavyLoad" and 1
                                or isBag and 2
                                or 1
                        end,
                        getMaxCapacity = isBag and function() return 10 end or nil,
                        getWeightReduction = isBag and function() return 80 end or nil,
                        canBeEquipped = isBag and function() return "base:back" end or nil,
                        getBodyLocation = function()
                            return fullType == "Base.Tshirt_DefaultTEXTURE_TINT"
                                and "Torso1" or nil
                        end,
                        fullType = fullType,
                    }
                end,
                ResolveWeaponMode = function(fullType)
                    return rangedTypes[fullType] and "ranged" or "melee"
                end,
                NormalizeLoadoutSpec = function(value)
                    value = value or {}
                    value.worn = value.worn or {}
                    value.attached = value.attached or {}
                    return value
                end,
            },
        }

        T.load(ROOT .. "Base/PNC_Sandbox.lua")
        T.load(ROOT .. "Inventory/PNC_Inventory.lua")

        T.equal(PNC.Inventory.GetDebugEquipmentSpawnMode("hostile_melee"), "melee",
            "debug melee override")
        T.equal(PNC.Inventory.GetDebugEquipmentSpawnMode("hostile_ranged"), "ranged",
            "debug ranged override")
        T.equal(PNC.Inventory.GetDebugEquipmentSpawnMode("neutral", "melee"), "melee",
            "neutral debug melee override")
        T.equal(PNC.Inventory.GetDebugEquipmentSpawnMode("colonist", "ranged"), "ranged",
            "companion debug ranged override")
        T.equal(PNC.Inventory.GetDebugEquipmentSpawnMode("neutral", "both"), "both",
            "neutral debug both override")
        T.equal(PNC.Inventory.GetDebugEquipmentSpawnMode("hostile"), nil,
            "generic debug hostile uses chances")
        T.equal(PNC.Inventory.GetDebugEquipmentSpawnMode("colonist"), nil,
            "generic debug colonist uses chances")

        local function makeRecord(id, seed, archetypeID, override)
            return {
                id = id,
                identitySeed = seed,
                archetypeID = archetypeID or "General",
                tacticalClass = "hostile",
                weaponMode = "mixed",
                equipmentSpawnMode = override,
                equipmentPoolID = "Default",
                equipment = { worn = {}, attached = {} },
                runtime = {},
            }
        end

        local explicit = makeRecord('npc:authored-firearm', 91, 'General', 'none')
        explicit.weaponMode = 'melee'
        explicit.startingItems = { { type = 'Base.Pistol', equipSlot = 'primary',
            itemState = { condition = 7, ammoCount = 4 } } }
        local explicitInventory = PNC.Inventory.CreateFromTemplate(explicit)
        T.equal(explicitInventory.items[explicitInventory.equipped.primary].type, 'Base.Pistol',
            'authored firearm owns the actual primary hand')
        T.equal(explicit.weaponMode, 'ranged',
            'suppressing generated weapons does not force an authored firearm into melee combat')
        T.equal(explicitInventory.template.weaponMode, 'ranged', 'resolved mode survives template metadata')
        explicit.startingItems = {}
        explicitInventory = PNC.Inventory.CreateFromTemplate(explicit)
        T.falsy(explicitInventory.equipped.primary, 'clearing an authored weapon cannot restore a generated weapon')
        T.equal(explicit.weaponMode, 'melee', 'unarmed fallback returns to melee policy')
        explicit.startingItems = { { type = 'Base.Axe', equipSlot = 'primary' } }
        explicit.weaponMode = 'ranged'
        PNC.Inventory.CreateFromTemplate(explicit)
        T.equal(explicit.weaponMode, 'melee', 'an explicit melee weapon replaces stale firearm policy')
        explicit.startingItems = { { type = 'Base.Pistol', equipSlot = 'primary' } }
        explicit.weaponMode = 'mixed'
        PNC.Inventory.CreateFromTemplate(explicit)
        T.equal(explicit.weaponMode, 'mixed', 'an explicitly configured mixed firearm policy stays available')

        local function itemByTemplateKey(inventory, templateKey)
            for _, item in pairs(inventory.items) do
                if item.templateKey == templateKey then return item end
            end
            return nil
        end

        local originalRollAppearance = PNC.Identity.RollAppearance
        PNC.Identity.RollAppearance = function()
            return { outfitItems = {
                "Base.Tshirt_DefaultTEXTURE_TINT",
                "Base.PNCInventoryTest_Hat",
            } }
        end
        local outfitRecord = makeRecord("outfit_projection", 9321)
        local outfitInventory = PNC.Inventory.CreateFromTemplate(outfitRecord)
        PNC.Identity.RollAppearance = originalRollAppearance
        local outfitShirt = itemByTemplateKey(
            outfitInventory,
            "tmpl:look:Base.Tshirt_DefaultTEXTURE_TINT:1"
        )
        local outfitHat = itemByTemplateKey(
            outfitInventory,
            "tmpl:look:Base.PNCInventoryTest_Hat:1"
        )
        T.truthy(outfitShirt, "appearance shirt missing from generated inventory")
        T.truthy(outfitHat, "appearance hat missing from generated inventory")
        T.equal(outfitShirt.wornSlot, "Torso1",
            "appearance item native body slot projection")
        T.equal(outfitInventory.worn.Torso1, outfitShirt.id,
            "appearance item body slot index")

        SandboxVars.ProjectHoomans.NPCMeleeWeaponSpawnChance = 100
        SandboxVars.ProjectHoomans.NPCRangedWeaponSpawnChance = 100
        local bothRecord = makeRecord("natural_both_1", 8142, "Scavenger")
        local bothInventory = PNC.Inventory.CreateFromTemplate(bothRecord)
        local primary = bothInventory.items[bothInventory.equipped.primary]
        local reserve = itemByTemplateKey(bothInventory, "tmpl:weapon:reserve")
        local identityCard = itemByTemplateKey(bothInventory, "tmpl:identity_card:0")
        T.truthy(primary, "both-weapon spawn has no primary")
        T.truthy(reserve, "both-weapon spawn has no reserve")
        T.equal(identityCard, nil,
            "live NPC identity card stays metadata-only")
        local identityPayload = PNC.Inventory.BuildFullPayload(bothRecord)
        T.equal(identityPayload.identityMetadata.npcId, bothRecord.id,
            "live NPC identity metadata carries the stable UUID")
        T.equal(identityPayload.identityMetadata.displayName, "Unknown NPC",
            "live NPC identity metadata carries the display name")
        T.equal(rangedTypes[primary.type], true, "ranged weapon is active when both spawn")
        T.equal(rangedTypes[reserve.type] == true, false, "melee weapon is reserve when both spawn")
        T.equal(bothRecord.weaponMode, "mixed", "both-weapon combat mode")
        T.equal(bothRecord.runtime.spawnEquipmentPool, "Default", "equipment pool runtime state")

        local ammoFound = false
        for _, item in pairs(bothInventory.items) do
            if item.templateKey
                and string.find(item.templateKey, "tmpl:equipment_grant:primary:", 1, true) == 1
            then
                ammoFound = true
            end
        end
        T.equal(ammoFound, true, "ranged equipment grant ammunition")

        local saved = PNC.Inventory.Serialize(bothRecord)
        T.equal(saved[4].equipmentPoolID, "Default", "persisted equipment pool")
        T.equal(saved[4].weaponMode, "mixed", "persisted generated weapon mode")

        local repeated = makeRecord("natural_both_2", 8142, "Doctor")
        local repeatedInventory = PNC.Inventory.CreateFromTemplate(repeated)
        local repeatedPrimary = repeatedInventory.items[repeatedInventory.equipped.primary]
        local repeatedReserve = itemByTemplateKey(repeatedInventory, "tmpl:weapon:reserve")
        T.equal(repeatedPrimary.type, primary.type, "same seed primary ignores NPC archetype")
        T.equal(repeatedReserve.type, reserve.type, "same seed reserve ignores NPC archetype")

        SandboxVars.ProjectHoomans.NPCMeleeWeaponSpawnChance = 0
        SandboxVars.ProjectHoomans.NPCRangedWeaponSpawnChance = 0
        local unarmedRecord = makeRecord("natural_unarmed", 42)
        local unarmedInventory = PNC.Inventory.CreateFromTemplate(unarmedRecord)
        T.equal(unarmedInventory.equipped.primary, nil, "zero chances remain unarmed")
        T.equal(itemByTemplateKey(unarmedInventory, "tmpl:weapon:reserve"), nil, "unarmed reserve")

        SandboxVars.ProjectHoomans.NPCMeleeWeaponSpawnChance = 0
        SandboxVars.ProjectHoomans.NPCRangedWeaponSpawnChance = 100
        local forcedMelee = makeRecord("debug_melee", 42, "Scavenger", "melee")
        local forcedMeleeInventory = PNC.Inventory.CreateFromTemplate(forcedMelee)
        local forcedMeleePrimary = forcedMeleeInventory.items[forcedMeleeInventory.equipped.primary]
        T.truthy(forcedMeleePrimary, "forced debug melee weapon")
        T.equal(rangedTypes[forcedMeleePrimary.type] == true, false, "forced debug melee bypass")
        T.equal(forcedMelee.weaponMode, "melee", "forced debug melee mode")

        SandboxVars.ProjectHoomans.NPCMeleeWeaponSpawnChance = 100
        SandboxVars.ProjectHoomans.NPCRangedWeaponSpawnChance = 0
        local forcedRanged = makeRecord("debug_ranged", 42, "Scavenger", "ranged")
        local forcedRangedInventory = PNC.Inventory.CreateFromTemplate(forcedRanged)
        local forcedRangedPrimary = forcedRangedInventory.items[forcedRangedInventory.equipped.primary]
        T.truthy(forcedRangedPrimary, "forced debug ranged weapon")
        T.equal(rangedTypes[forcedRangedPrimary.type], true, "forced debug ranged bypass")
        T.equal(forcedRanged.weaponMode, "ranged", "forced debug ranged mode")

        T.truthy(PNC.Inventory.RegisterEquipmentSpawnPool("MedicalTest", {
            categories = {
                medical = { "Base.Bandage" },
            },
        }), "generic equipment pool registration")
        T.truthy(PNC.Inventory.AddEquipmentSpawnEntry("MedicalTest", "medical", {
            type = "Base.AlcoholBandage",
            weight = 2,
        }), "generic equipment pool extension")
        T.equal(false, PNC.Inventory.RegisterEquipmentSpawnPool("InvalidCategories", {
            categories = "medical",
        }), "non-table pool categories are rejected")
        T.truthy(PNC.Inventory.RegisterEquipmentSpawnPool("MalformedGrantTest", {
            categories = {
                medical = {
                    { type = "Base.Bandage", grants = 1 },
                },
            },
        }), "malformed grant field does not reject a valid entry")
        local malformedGrant = PNC.Inventory.ChooseEquipmentSpawnEntry(
            "MalformedGrantTest",
            "medical",
            99,
            "test:malformed-grants"
        )
        T.truthy(
            malformedGrant and type(malformedGrant.grants) == "table"
                and #malformedGrant.grants == 0,
            "malformed grant entry remains selectable without invalid grants"
        )
        local medical = PNC.Inventory.ChooseEquipmentSpawnEntry(
            "MedicalTest",
            "medical",
            99,
            "test:medical"
        )
        T.truthy(medical and (
            medical.type == "Base.Bandage"
            or medical.type == "Base.AlcoholBandage"
        ), "generic equipment category selection")

        T.load(ROOT .. "Inventory/InventoryActions/PNC_InventoryActions.lua")
        local interactionRecord = makeRecord("inventory_interaction", 5150)
        interactionRecord.tacticalClass = "colonist"
        local interactionInventory = PNC.Inventory.CreateFromTemplate(interactionRecord)
        local added, addReason, addedIDs = PNC.Inventory.AddItems(interactionRecord, {
            {
                type = "Base.Tshirt_DefaultTEXTURE_TINT",
                stack = 1,
                itemState = { condition = 8, customName = "Travel Shirt" },
            },
        }, "root", "smoke_add")
        T.equal(added, true, "public inventory add")
        T.equal(addReason, "added", "public inventory add reason")
        T.equal(#addedIDs, 1, "public inventory add ID")
        local addedItem = interactionInventory.items[addedIDs[1]]
        T.equal(addedItem.itemState.condition, 8, "portable state retained")

        local worn, wornReason = PNC.InventoryActions.Execute(
            "wear", nil, interactionRecord, addedItem.id, {}
        )
        T.equal(worn, true, "modular wear action")
        T.equal(wornReason, "worn", "modular wear reason")
        T.equal(addedItem.wornSlot, "Torso1", "worn slot applied")

        local removedWorn = PNC.InventoryActions.Execute(
            "remove_worn", nil, interactionRecord, addedItem.id, {}
        )
        T.equal(removedWorn, true, "modular remove-worn action")
        T.equal(addedItem.wornSlot, nil, "worn slot cleared")

        local equipped = PNC.InventoryActions.Execute(
            "equip_primary", nil, interactionRecord, addedItem.id, {}
        )
        T.equal(equipped, true, "modular equip action")
        T.equal(interactionInventory.equipped.primary, addedItem.id, "primary equipped")
        T.equal(PNC.Inventory.SetEquipped(
            interactionRecord, "secondary", addedItem.id, "smoke_secondary"
        ), true, "move item to secondary")
        T.equal(interactionInventory.equipped.primary, nil, "old equip slot cleared")
        T.equal(interactionInventory.equipped.secondary, addedItem.id, "secondary equipped")
        T.equal(PNC.Inventory.SetEquipped(
            interactionRecord, "primary", addedItem.id, "smoke_primary"
        ), true, "move item back to primary")
        T.equal(interactionInventory.equipped.secondary, nil, "secondary slot cleared")
        T.equal(interactionInventory.equipped.primary, addedItem.id, "primary restored")
        T.equal(PNC.InventoryActions.Execute(
            "unequip", nil, interactionRecord, addedItem.id, {}
        ), true, "modular unequip action")
        T.equal(interactionInventory.equipped.primary, nil, "primary cleared")

        local favorited, favoriteReason = PNC.InventoryActions.Execute(
            "favorite", nil, interactionRecord, addedItem.id, {}
        )
        T.equal(favorited, true, "modular favorite action")
        T.equal(favoriteReason, "favorited", "modular favorite reason")
        T.equal(addedItem.fav, true, "favorite state applied")
        local payload = PNC.Inventory.BuildFullPayload(interactionRecord)
        T.equal(payload.items[addedItem.id].itemState.customName, "Travel Shirt",
            "portable state replicated")
        T.equal(payload.items[addedItem.id].fav, true, "favorite state replicated")
        T.equal(PNC.InventoryActions.Execute(
            "unfavorite", nil, interactionRecord, addedItem.id, {}
        ), true, "modular unfavorite action")
        T.equal(addedItem.fav, false, "favorite state cleared")
        T.equal(PNC.Inventory.RemoveItems(
            interactionRecord, { addedItem.id }, "smoke_remove"
        ), true, "public inventory remove")
        T.equal(interactionInventory.items[addedItem.id], nil, "item removed")

        local bagAdded, _, bagIDs = PNC.Inventory.AddItems(interactionRecord, {
            { type = "Base.Bag_Test", stack = 1 },
        }, "root", "smoke_bag_add", { autoEquipBags = false })
        T.equal(bagAdded, true, "wearable container add")
        local bagItem = interactionInventory.items[bagIDs[1]]
        T.equal(bagItem.wearableSlot, "base:back", "container equipment slot")
        T.equal(bagItem.weightReduction, 0.8, "container weight reduction")
        T.equal(bagItem.maxWeight, 10, "container capacity")

        T.equal(PNC.Inventory.AddItems(interactionRecord, {
            { type = "Base.Bandage", stack = 5 },
        }, bagItem.bagContainer, "smoke_bag_contents"), true, "bag contents add")
        local weightBeforeBagEquip = interactionInventory.cachedWeight
        T.equal(PNC.InventoryActions.Execute(
            "equip_container", nil, interactionRecord, bagItem.id, {}
        ), true, "modular bag equip action")
        T.equal(bagItem.wornSlot, "base:back", "bag worn slot")
        T.equal(interactionInventory.worn["base:back"], bagItem.id, "bag worn reference")
        local wornMult = PNC.Inventory.Internal.getWornEncumbranceMultiplier()
        local reducedBagSelfWeight =
            PNC.Inventory.Internal.getItemWeight("Base.Bag_Test") * (1 - wornMult)
        local reducedContentsWeight =
            PNC.Inventory.Internal.getItemWeight("Base.Bandage") * 5 * 0.8
        T.near(
            interactionInventory.cachedWeight,
            weightBeforeBagEquip - reducedContentsWeight - reducedBagSelfWeight,
            0.0001,
            "equipped bag reduces contents and worn bag weight"
        )
        local bagPayload = PNC.Inventory.BuildFullPayload(interactionRecord)
        T.equal(bagPayload.items[bagItem.id].weightReduction, 0.8,
            "bag reduction replicated")
        T.equal(bagPayload.items[bagItem.id].wearableSlot, "base:back",
            "bag equipment slot replicated")

        local baseCarry = interactionInventory.maxWeight
        local heavyUnitWeight = PNC.Inventory.Internal.getItemWeight("Base.HeavyLoad")
        local severeStack = math.ceil(
            ((baseCarry * 1.8) - interactionInventory.cachedWeight) / heavyUnitWeight
        )
        T.equal(PNC.Inventory.AddItems(interactionRecord, {
            { type = "Base.HeavyLoad", stack = severeStack },
        }, "root", "smoke_severe_load"), true, "severe load accepted below hard cap")
        local encumbrance = PNC.Inventory.GetEncumbranceState(interactionRecord)
        T.equal(encumbrance.level, "severe", "severe encumbrance threshold")

        local strainDamageCalls = 0
        PNC.Health = {
            ApplyStrainDamage = function(_, _, amount, floorRatio, reason)
                strainDamageCalls = strainDamageCalls + 1
                T.equal(amount, 1, "strain damage amount")
                T.equal(floorRatio, 0.75, "strain damage floor")
                T.equal(reason, "severe_encumbrance", "strain damage reason")
                return true
            end,
        }
        PNC.Registry = { MarkDirty = function() end }
        local staminaAverageReads = 0
        local staminaLevelReads = 0
        local staminaEncumbranceReads = 0
        local originalGetEncumbranceState = PNC.Inventory.GetEncumbranceState
        PNC.Inventory.GetEncumbranceState = function(record)
            staminaEncumbranceReads = staminaEncumbranceReads + 1
            return originalGetEncumbranceState(record)
        end
        PNC.Skills = {
            GetAverage = function()
                staminaAverageReads = staminaAverageReads + 1
                return 2
            end,
            GetLevel = function()
                staminaLevelReads = staminaLevelReads + 1
                return 2
            end,
        }
        T.load(ROOT .. "Stamina/PNC_Stamina.lua")
        local staminaSnapshot = PNC.Stamina.BuildSnapshot(interactionRecord)
        T.truthy(staminaSnapshot.max < staminaSnapshot.baseMax,
            "encumbrance lowers maximum stamina")
        T.equal(staminaSnapshot.encumbranceLevel, "severe",
            "stamina snapshot carries encumbrance")
        local snapshotAverageReads = staminaAverageReads
        local snapshotLevelReads = staminaLevelReads
        local snapshotEncumbranceReads = staminaEncumbranceReads
        PNC.Stamina.BuildSnapshot(interactionRecord)
        T.equal(staminaAverageReads, snapshotAverageReads,
            "stamina replication recalculated skills")
        T.equal(staminaLevelReads, snapshotLevelReads,
            "stamina replication recalculated skill levels")
        T.equal(staminaEncumbranceReads, snapshotEncumbranceReads,
            "stamina replication recalculated encumbrance")
        local averagesBeforeUpdate = staminaAverageReads
        local encumbranceBeforeUpdate = staminaEncumbranceReads
        PNC.Stamina.Update(interactionRecord, nil, 10000)
        T.equal(staminaAverageReads - averagesBeforeUpdate, 1,
            "stamina update recalculated its skill average more than once")
        T.equal(staminaEncumbranceReads - encumbranceBeforeUpdate, 1,
            "stamina update recalculated encumbrance more than once")
        PNC.Stamina.Update(interactionRecord, nil, 16000)
        T.equal(strainDamageCalls, 1, "severe load periodic strain damage")

        T.equal(PNC.InventoryActions.Execute(
            "unequip_container", nil, interactionRecord, bagItem.id, {}
        ), true, "modular bag unequip action")
        T.equal(bagItem.wornSlot, nil, "bag worn slot cleared")
    end)

    T.test("equipment_visual", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local refreshCount = 0
        local clothingVisuals = {}
        local clothingVisualStates = {}
        PNC = {
            Core = { LogWarn = function() end },
            Visuals = {
                ClearAttachedItems = function(zombie)
                    zombie.attached = {}
                end,
                RefreshModel = function()
                    refreshCount = refreshCount + 1
                end,
                AddClothingVisual = function(zombie, fullType, visualState)
                    clothingVisuals[#clothingVisuals + 1] = fullType
                    clothingVisualStates[#clothingVisualStates + 1] =
                        visualState
                    if zombie and zombie.visualTypes then
                        zombie.visualTypes[#zombie.visualTypes + 1] = {
                            getItemType = function()
                                return fullType
                            end,
                        }
                    end
                    return true, "visual_added"
                end,
            },
        }

        WeaponType = {
            FIREARM = {},
            HANDGUN = {},
            SPEAR = {},
            HEAVY = {},
            TWO_HANDED = {},
            ONE_HANDED = {},
        }
        WeaponType.getWeaponType = function()
            return WeaponType.ONE_HANDED
        end

        ISHotbarAttachDefinition = {
            Back = {
                type = "Back",
                attachments = { BigWeapon = "Back" },
            },
        }

        T.load(ROOT .. "Equipment/PNC_Equipment_Items.lua")
        T.load(ROOT .. "Equipment/PNC_Equipment_Slots.lua")
        T.load(ROOT .. "Equipment/PNC_Equipment.lua")

        local capturedColor = {
            getRedFloat = function() return 0.15 end,
            getGreenFloat = function() return 0.25 end,
            getBlueFloat = function() return 0.35 end,
        }
        local capturedVisual = {
            getBaseTexture = function() return 2 end,
            getTextureChoice = function() return 5 end,
            getDecal = function() return "SpiffoLogo" end,
            getTint = function() return capturedColor end,
        }
        local capturedItem = {
            getFullType = function() return "Base.Shirt_FormalWhite" end,
            getVisual = function() return capturedVisual end,
            getClothingItem = function() return {} end,
        }
        PNC.Registry = {
            GetLiveZombie = function()
                return {
                    getWornItems = function()
                        return {
                            size = function() return 1 end,
                            get = function()
                                return {
                                    getLocation = function() return "Shirt" end,
                                    getItem = function() return capturedItem end,
                                }
                            end,
                        }
                    end,
                }
            end,
        }
        local visualRecord = {
            id = "visual",
            equipment = {
                worn = {
                    Shirt = "Base.Shirt_FormalWhite",
                },
                attached = {},
            },
        }
        local capturedSummary =
            PNC.Equipment.BuildWornVisualSummary(visualRecord)
        T.equal(capturedSummary.Shirt.baseTexture, 2,
            "server inventory base texture capture")
        T.equal(capturedSummary.Shirt.textureChoice, 5,
            "server inventory texture choice capture")
        T.equal(capturedSummary.Shirt.decal, "SpiffoLogo",
            "server inventory decal capture")
        T.equal(capturedSummary.Shirt.tint.b, 0.35,
            "server inventory tint capture")
        T.equal(
            visualRecord.equipment.wornVisuals.Shirt.textureChoice,
            5,
            "captured visual was not retained by equipment"
        )

        local normalizedVisualEquipment =
            PNC.Equipment.NormalizeLoadoutSpec({
                worn = {
                    Shirt = "Base.Shirt_FormalWhite",
                },
                wornVisuals = {
                    Shirt = capturedSummary.Shirt,
                },
            })
        T.equal(
            normalizedVisualEquipment.wornVisuals.Shirt.baseTexture,
            2,
            "equipment normalization discarded visual state"
        )

        PNC.Inventory = {
            Internal = {
                normalizeLegacyBagSlot = function() end,
            },
        }
        T.load(ROOT
            .. "Inventory/PNC_Inventory/Equipment/"
            .. "PNC_Inventory_EquipmentSync.lua")
        local syncRecord = {
            equipment = normalizedVisualEquipment,
            inventory = {
                equipped = {},
                worn = { Shirt = "shirt_visual" },
                attached = {},
                items = {
                    shirt_visual = {
                        type = "Base.Shirt_FormalWhite",
                    },
                },
            },
        }
        PNC.Inventory.SyncEquipmentFromInventory(syncRecord)
        T.equal(
            syncRecord.equipment.wornVisuals.Shirt.textureChoice,
            5,
            "inventory synchronization discarded matching visual state"
        )
        T.equal(
            syncRecord.inventory.items.shirt_visual.itemState.visualTextureChoice,
            5,
            "slot visual was not migrated onto its inventory item"
        )
        T.equal(
            syncRecord.inventory.items.shirt_visual.itemState.visualDecal,
            "SpiffoLogo",
            "shirt decal was not migrated onto its inventory item"
        )
        syncRecord.inventory.items.shirt_visual.type =
            "Base.Tshirt_DefaultTEXTURE_TINT"
        PNC.Inventory.SyncEquipmentFromInventory(syncRecord)
        T.equal(
            syncRecord.equipment.wornVisuals.Shirt,
            nil,
            "inventory synchronization retained visual state for a new item"
        )

        local weapon = {
            modelIndex = 1,
            IsWeapon = function() return true end,
            isRequiresEquippedBothHands = function() return false end,
            getAttachmentType = function() return "BigWeapon" end,
            getModelIndex = function(self) return self.modelIndex end,
            setModelIndex = function(self, value) self.modelIndex = value end,
        }
        PNC.Equipment.CreateItem = function()
            return weapon, "test_item"
        end

        local primarySet = 0
        local handModelsReset = 0
        local equipmentVariables = {}
        local zombie = {
            attached = {},
            setVariable = function(_, key, value)
                equipmentVariables[key] = value
            end,
            setPrimaryHandItem = function(self, item)
                self.primary = item
                primarySet = primarySet + 1
            end,
            getPrimaryHandItem = function(self)
                return self.primary
            end,
            setSecondaryHandItem = function(self, item)
                self.secondary = item
            end,
            setAttachedItem = function(self, location, item)
                self.attached[location] = item
            end,
            resetEquippedHandsModels = function()
                handModelsReset = handModelsReset + 1
            end,
            getWornItems = function()
                error("hands-only refresh touched worn items")
            end,
            getItemVisuals = function()
                error("hands-only refresh touched clothing visuals")
            end,
        }
        local record = {
            equipment = {
                primaryFullType = "Base.Axe",
                worn = { Shirt = "Base.Shirt_FormalWhite" },
                attached = {},
            },
        }

        local applied = PNC.Equipment.ApplyHands(zombie, record)
        T.equal(applied, true, "idle equipment apply")
        T.equal(zombie.primary, nil, "idle primary hand cleared")
        T.equal(zombie.attached.Back, weapon, "idle primary implicitly holstered")
        T.equal(record.equipment.primaryVisual.modelIndex, 1,
            "primary weapon model variant was not captured")

        record.runtime = { target = { kind = "zombie" } }
        weapon.modelIndex = 0
        applied = PNC.Equipment.ApplyCombatState(zombie, record, true)
        T.equal(applied, true, "combat equipment apply")
        T.equal(zombie.primary, weapon, "combat primary hand")
        T.equal(weapon.modelIndex, 1,
            "new primary weapon ignored its persisted model variant")
        T.equal(zombie.attached.Back, nil, "combat holster cleared")

        zombie.primary = nil
        applied = PNC.Equipment.ApplyCombatState(zombie, record, true)
        T.equal(applied, true, "combat hand repair")
        T.equal(zombie.primary, weapon,
            "cached combat presentation did not restore a discarded weapon")

        record.runtime.target = nil
        applied = PNC.Equipment.ApplyCombatState(zombie, record, false)
        T.equal(applied, true, "idle combat-state equipment apply")
        T.equal(zombie.primary, nil, "idle primary leaves hand")
        T.equal(zombie.attached.Back, weapon, "idle primary returns to holster")
        T.truthy(primarySet >= 3, "primary hand state was not refreshed")
        T.truthy(handModelsReset > 0, "hand models were not refreshed")
        T.truthy(refreshCount > 0, "equipment presentation did not refresh the model")

        record.equipment.primaryFullType = "Base.ClawHammer"
        record.runtime = {
            workItems = {
                FISHING = {
                    operation = "FISHING",
                    owner = "work:FISHING",
                    itemID = "rod",
                    fullType = "Base.FishingRod",
                    state = "HELD",
                },
            },
        }
        zombie.primary = nil
        applied = PNC.Equipment.ApplyHands(zombie, record)
        T.equal(applied, true, "work lease equipment apply")
        T.equal(zombie.primary, weapon, "work lease forces the tool into the hand")
        T.equal(equipmentVariables.PNCPrimary, "Base.FishingRod",
            "work lease presentation uses the leased tool rather than the stale weapon")

        local appliedCondition
        local shirtBodyLocation = {}
        local liveBaseTexture = -1
        local liveTextureChoice = -1
        local liveTint
        local liveDecal
        ImmutableColor = {
            new = function(r, g, b)
                return {
                    getRedFloat = function() return r end,
                    getGreenFloat = function() return g end,
                    getBlueFloat = function() return b end,
                }
            end,
        }
        local liveHue
        local liveClothingVisual = {
            setHue = function(_, value) liveHue = value end,
            getHue = function() return liveHue end,
            setBaseTexture = function(_, value) liveBaseTexture = value end,
            getBaseTexture = function() return liveBaseTexture end,
            setTextureChoice = function(_, value) liveTextureChoice = value end,
            getTextureChoice = function() return liveTextureChoice end,
            setDecal = function(_, value) liveDecal = value end,
            getDecal = function() return liveDecal end,
            setTint = function(_, value) liveTint = value end,
            getTint = function() return liveTint end,
        }
        local clothing = {
            setCondition = function(_, value) appliedCondition = value end,
            getConditionMax = function() return 10 end,
            getBodyLocation = function() return shirtBodyLocation end,
            getFullType = function() return "Base.Shirt_FormalWhite" end,
            getVisual = function() return liveClothingVisual end,
            getClothingItem = function() return {} end,
        }
        PNC.Equipment.CreateItem = function()
            return clothing, "test_clothing"
        end
        local worn = { clear = function() end }
        local visuals = { clear = function() end }
        local dressedZombie = {
            attached = {},
            getWornItems = function() return worn end,
            getItemVisuals = function() return visuals end,
            setWornItem = function(_, location, item)
                T.equal(location, shirtBodyLocation, "typed worn item location")
                T.equal(item, clothing, "worn item instance")
            end,
            getAttachedItems = function()
                return { size = function() return 0 end }
            end,
            setVariable = function() end,
            setPrimaryHandItem = function() end,
            setSecondaryHandItem = function() end,
            resetEquippedHandsModels = function() end,
        }
        local dressedRecord = {
            equipment = { worn = { Shirt = "Base.Shirt_FormalWhite" }, attached = {} },
            inventory = {
                worn = { Shirt = "shirt_1" },
                items = { shirt_1 = {
                    id = "shirt_1",
                    type = "Base.Shirt_FormalWhite",
                    cond = 3,
                    itemState = {
                        visualFullType = "Base.Shirt_FormalWhite",
                        visualBaseTexture = 6,
                        visualTextureChoice = 8,
                        visualHue = -0.35,
                        visualDecal = "PizzaWhirled",
                        visualTintR = 0.9,
                        visualTintG = 0.8,
                        visualTintB = 0.1,
                    },
                } },
            },
            runtime = {},
        }
        local visualCountBeforeWear = #clothingVisuals
        applied = PNC.Equipment.Apply(dressedZombie, dressedRecord)
        T.equal(applied, true, "full clothing apply")
        T.equal(appliedCondition, 3, "virtual condition copied to live worn item")
        T.equal(liveBaseTexture, 6, "inventory item base texture was not restored")
        T.equal(liveTextureChoice, 8, "inventory item texture choice was not restored")
        T.equal(liveHue, -0.35, "inventory item hue was not restored")
        T.equal(liveDecal, "PizzaWhirled",
            "inventory item shirt decal was not restored")
        T.equal(liveTint:getGreenFloat(), 0.8,
            "inventory item tint was not restored")
        T.equal(#clothingVisuals, visualCountBeforeWear + 1,
            "single-player clothing did not create its required item visual")
        T.equal(clothingVisualStates[#clothingVisualStates].tint.r, 0.9,
            "single-player synthetic visual lost inventory tint")

        local bagLocation = {}
        local bag = {
            getBodyLocation = function() return nil end,
            canBeEquipped = function() return bagLocation end,
        }
        PNC.Equipment.CreateItem = function()
            return bag, "test_bag"
        end
        local bagZombie = {
            attached = {},
            getWornItems = function() return worn end,
            getItemVisuals = function() return visuals end,
            setWornItem = function(_, location, item)
                T.equal(location, bagLocation, "container canBeEquipped location")
                T.equal(item, bag, "worn container instance")
            end,
            getAttachedItems = function()
                return { size = function() return 0 end }
            end,
            setVariable = function() end,
            setPrimaryHandItem = function() end,
            setSecondaryHandItem = function() end,
            resetEquippedHandsModels = function() end,
        }
        local bagRecord = {
            equipment = { worn = { Back = "Base.Bag_Test" }, attached = {} },
            inventory = {
                worn = { ["base:back"] = "bag_1" },
                items = { bag_1 = { id = "bag_1", type = "Base.Bag_Test" } },
            },
            runtime = {},
        }
        T.equal(PNC.Equipment.Apply(bagZombie, bagRecord), true,
            "container equipment apply")

        local replicaVariables = {}
        local replicaVisualClears = 0
        local replicaWornClears = 0
        local replicaVisualTypes = {}
        local replicaModData = {}
        local replicaPrimarySets = 0
        local replicaSecondarySets = 0
        local replicaZombie = {
            visualTypes = replicaVisualTypes,
            setVariable = function(_, key, value)
                replicaVariables[key] = value
            end,
            setWornItem = function()
                error("replica touched worn-item packets")
            end,
            setAttachedItem = function(self, location, item)
                self.attached = self.attached or {}
                self.attached[location] = item
            end,
            setPrimaryHandItem = function(self, item)
                self.primary = item
                replicaPrimarySets = replicaPrimarySets + 1
            end,
            getPrimaryHandItem = function(self)
                return self.primary
            end,
            setSecondaryHandItem = function(self, item)
                self.secondary = item
                replicaSecondarySets = replicaSecondarySets + 1
            end,
            resetEquippedHandsModels = function() end,
            getItemVisuals = function()
                return {
                    clear = function()
                        replicaVisualClears = replicaVisualClears + 1
                        for index = #replicaVisualTypes, 1, -1 do
                            replicaVisualTypes[index] = nil
                        end
                    end,
                    size = function()
                        return #replicaVisualTypes
                    end,
                    get = function(_, index)
                        return replicaVisualTypes[index + 1]
                    end,
                }
            end,
            getWornItems = function()
                return {
                    clear = function()
                        replicaWornClears = replicaWornClears + 1
                    end,
                }
            end,
            getModData = function()
                return replicaModData
            end,
        }
        PNC.Equipment.CreateItem = function()
            return weapon, "test_replica_weapon"
        end
        local replicaRecord = {
            equipment = {
                primaryFullType = "Base.Axe",
                secondaryFullType = "Base.Torch",
                worn = { Shirt = "Base.Shirt_FormalWhite" },
                wornVisuals = {
                    Shirt = {
                        fullType = "Base.Shirt_FormalWhite",
                        baseTexture = 2,
                        textureChoice = 4,
                        decal = "SpiffoLogo",
                        tint = { r = 0.2, g = 0.3, b = 0.4 },
                    },
                },
                attached = { Back = "Base.Axe" },
            },
            runtime = { attackMode = true },
        }
        T.equal(
            PNC.Equipment.ApplyReplicaVisuals(
                replicaZombie,
                replicaRecord
            ),
            true,
            "replica visual equipment apply"
        )
        T.equal(
            PNC.Equipment.ApplyReplicaVisuals(
                replicaZombie,
                replicaRecord
            ),
            true,
            "matching replica visual integrity check"
        )
        T.equal(
            PNC.Equipment.ApplyReplicaHands(
                replicaZombie,
                replicaRecord
            ),
            true,
            "replica hand variables apply"
        )
        T.equal(
            replicaVariables.PNCPrimary,
            "Base.Axe",
            "replica primary animation variable"
        )
        T.equal(
            replicaVariables.PNCSecondary,
            "Base.Torch",
            "replica secondary animation variable"
        )
        T.equal(replicaZombie.primary, weapon,
            "client replica did not materialize its primary hand model")
        T.equal(replicaZombie.secondary, weapon,
            "client replica did not materialize its secondary hand model")
        T.equal(replicaPrimarySets, 2,
            "unchanged replica primary hand was rebuilt per update")
        T.equal(replicaSecondarySets, 2,
            "unchanged replica secondary hand was rebuilt per update")
        replicaZombie.primary = nil
        T.equal(
            PNC.Equipment.ApplyReplicaHands(
                replicaZombie,
                replicaRecord
            ),
            true,
            "discarded replica hand model repair"
        )
        T.equal(replicaZombie.primary, weapon,
            "replica hand latch did not repair an engine-discarded model")
        T.equal(replicaPrimarySets, 4,
            "replica hand repair did not perform exactly one rebuild")

        -- Work presentation is independent from combat stance. The client must keep
        -- a leased tool in the primary hand when the authority reports a work item.
        replicaRecord.runtime = {
            workPresentation = {
                held = true,
                operation = "FISHING",
                itemID = "rod_1",
                fullType = "Base.FishingRod",
            },
        }
        replicaRecord.equipment.primaryFullType = nil
        replicaZombie.primary = nil
        T.equal(
            PNC.Equipment.ApplyReplicaHands(replicaZombie, replicaRecord),
            true,
            "work-held replica hand apply"
        )
        T.equal(replicaZombie.primary, weapon,
            "work-held replica holstered the fishing tool")
        T.equal(replicaVariables.PNCPrimary, "Base.FishingRod",
            "work-held delta did not project its tool type")
        T.equal(replicaVisualClears, 1,
            "replica did not repair exactly one missing visual set")
        T.equal(replicaWornClears, 0,
            "replica cleared server-owned worn items")
        local appliedReplicaVisual =
            clothingVisualStates[#clothingVisualStates]
        T.equal(appliedReplicaVisual.baseTexture, 2,
            "replica lost persisted inventory base texture")
        T.equal(appliedReplicaVisual.textureChoice, 4,
            "replica lost persisted inventory texture choice")
        T.equal(appliedReplicaVisual.decal, "SpiffoLogo",
            "replica lost persisted shirt decal")
        T.equal(appliedReplicaVisual.tint.g, 0.3,
            "replica lost persisted inventory tint")
        replicaRecord.equipment.wornVisuals.Shirt.tint.g = 0.8
        T.equal(PNC.Equipment.ApplyReplicaVisuals(
            replicaZombie,
            replicaRecord
        ), true, "tint-only replica refresh")
        T.equal(replicaVisualClears, 2,
            "tint-only change did not invalidate replica visuals")
        T.equal(clothingVisualStates[#clothingVisualStates].tint.g, 0.8,
            "tint-only replica refresh used stale color")
        replicaRecord.equipment.wornVisuals.Shirt.decal = "PizzaWhirled"
        T.equal(PNC.Equipment.ApplyReplicaVisuals(
            replicaZombie,
            replicaRecord
        ), true, "decal-only replica refresh")
        T.equal(replicaVisualClears, 3,
            "decal-only change did not invalidate replica visuals")
        T.equal(clothingVisualStates[#clothingVisualStates].decal,
            "PizzaWhirled",
            "decal-only replica refresh used stale shirt design")
        replicaRecord.equipment.worn = {}
        replicaRecord.equipment.wornVisuals = {}
        T.equal(PNC.Equipment.ApplyReplicaVisuals(
            replicaZombie,
            replicaRecord
        ), true, "removed replica clothing refresh")
        T.equal(replicaVisualClears, 4,
            "removed garment left a stale replica visual")
        T.equal(#replicaVisualTypes, 0,
            "removed garment remained visible on replica")
        replicaRecord.equipment.worn = {
            Shirt = "Base.Shirt_FormalWhite",
        }
        replicaRecord.equipment.wornVisuals = {
            Shirt = appliedReplicaVisual,
        }
        isServer = function() return true end
        local serverWornSets = 0
        local serverBody = {
            setVariable = function() end,
            getItemVisuals = function()
                return { clear = function() end }
            end,
            getWornItems = function()
                return { clear = function() end }
            end,
            setWornItem = function()
                serverWornSets = serverWornSets + 1
            end,
            setAttachedItem = function()
                error("network server attached a live weapon")
            end,
            setPrimaryHandItem = function()
                error("network server equipped a live weapon")
            end,
            setSecondaryHandItem = function()
                error("network server equipped a secondary item")
            end,
        }
        T.equal(
            PNC.Equipment.Apply(serverBody, replicaRecord),
            true,
            "network authority routed through packet-safe equipment"
        )
        T.equal(serverWornSets, 1,
            "network authority lost mechanical worn clothing")
        T.equal(
            PNC.Equipment.ApplyCombatState(
                serverBody,
                replicaRecord,
                true,
                true
            ),
            true,
            "network combat routed through packet-safe equipment"
        )
        isServer = nil

        local calls = {
            appearance = 0,
            fullEquipment = 0,
            hands = 0,
            broadcast = 0,
        }
        local apiRecord = {
            id = "npc_visual",
            runtime = {},
            equipment = { worn = { Shirt = "Base.Shirt_FormalWhite" }, attached = {} },
        }
        PNC = {
            API = {},
            Core = {
                LogRecordDebug = function() end,
            },
            Types = {},
            Registry = {
                Get = function() return apiRecord end,
                GetLiveZombie = function() return {} end,
            },
            OrderSystem = {},
            Presence = {},
            Health = {},
            Visuals = {
                ApplyHumanVisuals = function()
                    calls.appearance = calls.appearance + 1
                end,
            },
            Equipment = {
                SetPrimary = function(target, fullType)
                    target.equipment.primaryFullType = fullType
                end,
                ResolveWeaponMode = function() return "melee" end,
                Apply = function()
                    calls.fullEquipment = calls.fullEquipment + 1
                    return true, "full"
                end,
                ApplyHands = function()
                    calls.hands = calls.hands + 1
                    return true, "hands"
                end,
                Describe = function()
                    return { combatModeResolved = "melee", weaponStatus = "melee_ready" }
                end,
            },
            Inventory = {
                SyncFromEquipment = function() end,
            },
            Network = {
                BroadcastRecord = function()
                    calls.broadcast = calls.broadcast + 1
                end,
            },
        }

        T.load(ROOT .. "API/PNC_API.lua")
        T.truthy(PNC.API.DebugCommand("npc_visual", "copy_held_weapon", {
            weaponFullType = "Base.Axe",
        }), "copy held weapon failed")
        T.equal(calls.hands, 1, "API hands-only apply count")
        T.equal(calls.appearance, 0, "API rebuilt appearance")
        T.equal(calls.fullEquipment, 0, "API rebuilt full equipment")
        T.equal(calls.broadcast, 1, "API equipment broadcast count")
    end)

    T.test("inventory_backpack_utilization", function()
        -- uses shared kernel T
        local CORE_DIR = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local CLIENT_DIR = T.path("ProjectHoomans", "client", "PNC/")

        T.addPackagePaths()

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local out = {}
            for k, v in pairs(value) do out[k] = deepCopy(v) end
            return out
        end

        SandboxVars = {
            ProjectHoomans = {
                NPCCarryCapacityMultiplier = 1.0,
            },
        }

        ZomboidGlobals = {
            EquippedOrWornEncumbranceMultiplier = 0.3,
        }

        PNC = {
            Const = {
                INVENTORY_OPLOG_MAX = 32,
                GENERATOR_VERSION = 2,
                INVENTORY_HARD_CAPACITY_MULTIPLIER = 3,
                INVENTORY_HARD_CAPACITY = 50,
            },
            Core = {
                DeepCopy = deepCopy,
                LogWarn = function() end,
                LogDebug = function() end,
                Now = function() return 1000 end,
            },
            Registry = {
                MarkDirty = function() end,
            },
            Skills = {
                GetLevel = function() return 2 end,
            },
            Visuals = {
                RefreshModel = function() end,
                ClearAttachedItems = function() end,
            },
        }

        local ITEM_DEFS = {
            ["Base.Shirt"] = { weight = 1.0, wearable = "Shirt" },
            ["Base.Bag_DuffelBag"] = { weight = 1.0, capacity = 18, reduction = 65, wearable = "Back" },
            ["Base.Bag_BigHikingBag"] = { weight = 1.5, capacity = 28, reduction = 85, wearable = "Back" },
            ["Base.Bag_FannyPackFront"] = { weight = 0.2, capacity = 4, reduction = 50, wearable = "FannyPackFront" },
            ["Base.Garbagebag"] = { weight = 0.2, capacity = 20, reduction = 25 },
            ["Base.Axe"] = { weight = 3.0, weapon = true, twoHand = true, minDmg = 1.0, maxDmg = 1.0 },
            ["Base.Hammer"] = { weight = 1.0, weapon = true, twoHand = false, minDmg = 1.0, maxDmg = 1.0 },
            ["Base.Shotgun"] = { weight = 4.0, weapon = true, twoHand = true, bothHands = true, minDmg = 2.0, maxDmg = 2.0 },
            ["Base.CannedBeans"] = { weight = 2.0 },
        }

        local function makeNativeItem(fullType)
            local def = ITEM_DEFS[fullType] or { weight = 1.0 }
            return {
                getFullType = function() return fullType end,
                getActualWeight = function() return def.weight or 1.0 end,
                getCapacity = function() return def.capacity or 0 end,
                getMaxCapacity = function() return -1 end,
                getWeightReduction = function() return def.reduction or 0 end,
                canBeEquipped = function() return def.wearable end,
                getBodyLocation = function() return def.wearable end,
                IsWeapon = function() return def.weapon == true end,
                isTwoHandWeapon = function() return def.twoHand == true end,
                isRequiresEquippedBothHands = function() return def.bothHands == true end,
                getMinDamage = function() return def.minDmg or 0.5 end,
                getMaxDamage = function() return def.maxDmg or 0.5 end,
            }
        end

        function instanceItem(fullType)
            return makeNativeItem(fullType)
        end

        T.load(CORE_DIR .. "Base/PNC_Sandbox.lua")
        T.load(CORE_DIR .. "Equipment/PNC_Equipment_Slots.lua")
        T.load(CORE_DIR .. "Equipment/PNC_Equipment.lua")
        PNC.Equipment.CreateItem = function(fullType)
            return makeNativeItem(fullType), "mock"
        end
        T.load(CORE_DIR .. "Inventory/PNC_Inventory.lua")
        T.load(CORE_DIR .. "Inventory/InventoryActions/PNC_InventoryActions.lua")

        local record = {
            id = "npc_bag_test_1",
            name = "Courier",
            archetypeID = "General",
            identitySeed = 42,
            inventory = PNC.Inventory.Internal.createBaseInventory({ id = "npc_bag_test_1" }),
        }
        PNC.Inventory.EnsureRecordInventory(record)

        -- 1. Worn clothing uses 0.3 encumbrance multiplier
        local okShirt, _, shirtIDs = PNC.Inventory.AddItems(record, {
            { type = "Base.Shirt", stack = 1 },
        }, "root", "test_shirt")
        T.equal(okShirt, true, "shirt added")
        T.equal(PNC.Inventory.SetWorn(record, shirtIDs[1], "Shirt", "wear_shirt"), true, "shirt worn")
        T.near(record.inventory.cachedWeight, 0.3, 0.0001, "worn shirt weighs 30%")

        -- 2. Auto-equip best backpack & fanny pack on AddItems
        local okDuffel, _, duffelIDs = PNC.Inventory.AddItems(record, {
            { type = "Base.Bag_DuffelBag", stack = 1 },
            { type = "Base.Bag_FannyPackFront", stack = 1 },
        }, "root", "test_bags")
        T.equal(okDuffel, true, "bags added")
        local duffel = record.inventory.items[duffelIDs[1]]
        local fanny = record.inventory.items[duffelIDs[2]]
        T.equal(duffel.wornSlot, "Back", "duffel auto-equipped on Back")
        T.equal(fanny.wornSlot, "FannyPackFront", "fanny pack auto-equipped simultaneously")
        T.near(record.inventory.equippedBagCapacity, 22, 0.0001, "equipped bag capacity sums backpack + fanny")

        -- 3. Default AddItems routes loose items into highest-reduction bag first, then spills to fanny pack
        local okBeans, _, beanIDs = PNC.Inventory.AddItems(record, {
            { type = "Base.CannedBeans", stack = 9 }, -- 18.0 fills duffel completely
            { type = "Base.CannedBeans", stack = 1 }, -- 2.0 spills into fanny pack
        }, "root", "test_autopack")
        T.equal(okBeans, true, "beans auto-packed")
        T.equal(record.inventory.items[beanIDs[1]].container, duffel.bagContainer, "first stack packed into duffel")
        T.equal(record.inventory.items[beanIDs[2]].container, fanny.bagContainer, "overflow packed into fanny pack")

        -- 4. Receiving a better backpack auto-upgrades and migrates contents
        local okBig, _, bigIDs = PNC.Inventory.AddItems(record, {
            { type = "Base.Bag_BigHikingBag", stack = 1 },
        }, "root", "test_upgrade")
        T.equal(okBig, true, "big hiking bag added")
        local bigBag = record.inventory.items[bigIDs[1]]
        T.equal(bigBag.wornSlot, "Back", "big hiking bag replaced duffel on Back")
        T.equal(duffel.wornSlot, nil, "duffel unequipped on upgrade")
        T.equal(record.inventory.items[beanIDs[1]].container, bigBag.bagContainer, "contents migrated to better bag")

        -- 5. Equipping an item that is inside a backpack transfers it to root (PZ parity)
        local okAxe, _, axeIDs = PNC.Inventory.AddItems(record, {
            { type = "Base.Axe", stack = 1 },
        }, "root", "test_axe")
        T.equal(okAxe, true, "axe added")
        local axe = record.inventory.items[axeIDs[1]]
        T.equal(axe.container, bigBag.bagContainer, "axe initially packed in backpack")
        T.equal(PNC.Inventory.SetEquipped(record, "primary", axe.id, "equip_axe"), true, "axe equipped primary")
        T.equal(axe.container, "root", "equipping primary moved axe from backpack to root")

        -- 6. Hand-held Garbage Bag in primary: reduces weight, renders in hand outside combat, blocks weapon swap (shove-only)
        local okTrash, _, trashIDs = PNC.Inventory.AddItems(record, {
            { type = "Base.Garbagebag", stack = 1 },
        }, "root", "test_garbagebag")
        T.equal(okTrash, true, "garbage bag added")
        local trashBag = record.inventory.items[trashIDs[1]]
        T.equal(
            PNC.InventoryActions.Execute("equip_primary", nil, record, trashBag.id, {}),
            true,
            "garbage bag equippable in primary"
        )
        T.equal(trashBag.equipSlot, "primary", "garbage bag equipped in primary")
        local heldPrimary = nil
        local fakeZombie = {
            setPrimaryHandItem = function(_, it) heldPrimary = it end,
            getPrimaryHandItem = function() return heldPrimary end,
            setSecondaryHandItem = function() end,
            getSecondaryHandItem = function() return nil end,
            resetEquippedHandsModels = function() end,
            setVariable = function() end,
        }
        PNC.Equipment.ApplyCombatState(fakeZombie, record, false, true)
        T.truthy(heldPrimary ~= nil and heldPrimary:getFullType() == "Base.Garbagebag", "garbage bag rendered in hand when idle")
        local fallbackOK, fallbackReason = PNC.Equipment.ActivateMeleeFallback(record, fakeZombie, "out_of_ammo")
        T.equal(fallbackOK, false, "combat fallback does not replace hand-held bag")
        T.equal(fallbackReason, "carrying_container_shove_only", "shove-only reason returned")

        -- 7. Optional bonus + Sandbox multiplier
        record.carryCapacityBonus = 10
        SandboxVars.ProjectHoomans.NPCCarryCapacityMultiplier = 2.0
        PNC.Inventory.RebuildCaches(record)
        -- base = 6 + 2 + 1 = 9; (9 + 10) * 2 = 38
        T.near(record.inventory.maxWeight, 38, 0.0001, "optional bonus + sandbox multiplier applied to maxWeight")
        T.near(record.inventory.totalCapacity, 38 + 28 + 4 + 20, 0.0001, "totalCapacity sums boosted root + all equipped bags")

        -- 8. UI Deposit All to Storage detects items inside bags even when root has no loose items
        PNC.InventoryWindow = PNC.InventoryWindow or {}
        ISPNCInventoryWindow = ISPNCInventoryWindow or {}
        PNC.InventoryTransferEndpoint = PNC.InventoryTransferEndpoint or {}
        T.load(CLIENT_DIR .. "UI/Inventory/InventoryWindow/_BulkTransfers.lua")
        T.equal(
            PNC.InventoryWindow.HasAnyNPCBulkTransferItems(record.inventory),
            true,
            "HasAnyNPCBulkTransferItems finds items inside equipped bags"
        )

        -- 9. Vanilla parity: one-handed vs two-handed weapon with secondary bag
        PNC.Const.STAMINA_MELEE_COST = 20
        PNC.Const.STAMINA_RANGED_COST = 10
        PNC.Const.STAMINA_DOWNED_SHOVE_COST = 8
        PNC.Const.STAMINA_ATTACK_MIN_RESERVE = 10
        PNC.CombatResolution = PNC.CombatResolution or {}
        PNC.CombatResolution.IsWeaponDamageEnabled = function() return true end
        T.load(CORE_DIR .. "Combat/CombatResolution/PNC_CombatResolution_Weapon.lua")
        T.load(CORE_DIR .. "Combat/CombatResolution/PNC_CombatResolution_MeleeOutcome.lua")
        T.load(CORE_DIR .. "Stamina/PNC_Stamina.lua")

        local okWeap, _, weapIDs = PNC.Inventory.AddItems(record, {
            { type = "Base.Hammer", stack = 1 },
            { type = "Base.Shotgun", stack = 1 },
        }, "root", "test_weapons")
        T.equal(okWeap, true, "test weapons added")
        local hammer = record.inventory.items[weapIDs[1]]
        local shotgun = record.inventory.items[weapIDs[2]]

        -- Secondary garbage bag + one-handed hammer: NO penalty
        T.equal(PNC.Inventory.SetEquipped(record, "secondary", trashBag.id, "sec_bag"), true, "bag in secondary")
        T.equal(PNC.Inventory.SetEquipped(record, "primary", hammer.id, "pri_hammer"), true, "hammer in primary")
        T.equal(PNC.Equipment.IsUsingTwoHandedOneHanded(record, makeNativeItem("Base.Hammer")), false, "one-handed weapon has no two-handed penalty")
        local hammerDmg = PNC.CombatResolution.GetAttackDamage(record, "melee", makeNativeItem("Base.Hammer"), 1, 2)
        local hammerCd = PNC.CombatResolution.GetMeleeCooldown(record, 1000, {}, {})
        local hammerDrain = PNC.Stamina.GetAttackDrain(record, "melee", "Strength")

        -- Secondary garbage bag + two-handed axe: usable, 0.5x damage, 1.25x cooldown, 1.75x stamina
        T.equal(PNC.Inventory.SetEquipped(record, "primary", axe.id, "pri_axe"), true, "axe in primary with secondary bag")
        T.equal(record.inventory.equipped.secondary, trashBag.id, "secondary bag kept with two-handed melee")
        T.equal(PNC.Equipment.IsUsingTwoHandedOneHanded(record, makeNativeItem("Base.Axe")), true, "two-handed axe used one-handed detected")
        local axeDmg = PNC.CombatResolution.GetAttackDamage(record, "melee", makeNativeItem("Base.Axe"), 1, 2)
        local axeCd = PNC.CombatResolution.GetMeleeCooldown(record, 1000, {}, {})
        local axeDrain = PNC.Stamina.GetAttackDrain(record, "melee", "Strength")
        T.near(axeDmg, hammerDmg * 0.5, 0.0001, "two-handed weapon with secondary bag deals 50% damage")
        T.near(axeCd, hammerCd * 1.25, 0.0001, "two-handed weapon with secondary bag has 1.25x cooldown")
        T.near(axeDrain, hammerDrain * 1.75, 0.0001, "two-handed weapon with secondary bag drains 1.75x stamina")

        -- Both-hands-required shotgun clears secondary bag (and vice-versa)
        T.equal(PNC.Inventory.SetEquipped(record, "primary", shotgun.id, "pri_shotgun"), true, "shotgun equipped")
        T.equal(record.inventory.equipped.secondary, nil, "both-hands-required weapon cleared secondary bag")
        T.equal(PNC.Inventory.SetEquipped(record, "secondary", trashBag.id, "sec_bag_again"), true, "bag re-equipped in secondary")
        T.equal(record.inventory.equipped.primary, nil, "secondary bag cleared both-hands-required primary")
    end)

    T.test("inventory_food_lifecycle", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Const = {
                INVENTORY_ITEM_STATE_MAX_STRING_LENGTH = 1024,
                INVENTORY_ITEM_STATE_MAX_MODDATA_KEYS = 64,
                INVENTORY_OPLOG_MAX = 16,
            },
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, entry in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(entry)
                    end
                    return output
                end,
                LogWarn = function() end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Model.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/Model/PNC_Inventory_FoodLifecycle.lua")

        local Inventory = PNC.Inventory
        local Internal = Inventory.Internal
        local Portable = require "PsychopatzCore/Inventory/PsychopatzPortableItemState"

        Inventory.EnsureRecordInventory = function(record)
            return record.inventory
        end
        Inventory.SyncEquipmentFromInventory = function() end
        Inventory.RebuildCaches = function() end
        Inventory.GetFoodProfile = function(fullType)
            if fullType == "Base.ReplacementFood" then
                return {
                    food = true, offAge = 10, offAgeMax = 20,
                    foodRotSpeed = 1,
                }
            end
            return {
                food = true, offAge = 1, offAgeMax = 2,
                foodRotSpeed = 1,
            }
        end

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Mutations/PNC_Inventory_Mutations_Delta.lua")
        T.load("ProjectHoomans", "server", "PNC/Supply/PNC_ItemUtility.lua")

        local function record(item)
            return {
                inventory = {
                    revision = 0, persistenceMode = "FULL",
                    equipped = { primary = nil, secondary = nil, bag = nil },
                    worn = {}, attached = {},
                    items = { [item.id] = item },
                    containers = { root = { items = { item.id } } },
                },
                runtime = { inventory = { nextItemSerial = 0, opLog = {} } },
            }
        end

        local stale = record({
            id = "stale", type = "Base.Apple", stack = 1,
            cond = 7, uses = 0.5, itemState = { age = 0, frozen = false },
        })
        T.truthy(Inventory.AdvanceFoodLifecycle(stale, 0,
            { foodRotSpeed = 1, removalDays = -1 }),
            "first food touch initializes checkpoint")
        T.equal(stale.inventory.items.stale.itemState.foodLastAgedHours, 0,
            "food checkpoint persisted")
        T.truthy(Inventory.AdvanceFoodLifecycle(stale, 24,
            { foodRotSpeed = 1, removalDays = -1 }),
            "food ages on demand")
        T.equal(stale.inventory.items.stale.itemState.age, 1,
            "food age advances in days")
        T.truthy(Inventory.AdvanceFoodLifecycle(stale, 48,
            { foodRotSpeed = 1, removalDays = -1 }),
            "food crosses rotten threshold")
        T.equal(Inventory.GetFoodProfile("Base.Apple").offAgeMax, 2,
            "food profile remains available")

        local frozen = record({
            id = "frozen", type = "Base.Apple", stack = 1,
            itemState = { age = 0.25, frozen = true },
        })
        T.truthy(Inventory.AdvanceFoodLifecycle(frozen, 0,
            { foodRotSpeed = 1, removalDays = -1 }),
            "frozen food initializes checkpoint")
        T.truthy(Inventory.AdvanceFoodLifecycle(frozen, 240,
            { foodRotSpeed = 1, removalDays = -1 }),
            "frozen food checkpoint advances")
        T.equal(frozen.inventory.items.frozen.itemState.age, 0.25,
            "frozen food does not rot")

        local fertilized = record({
            id = "fertilized", type = "Base.Apple", stack = 1,
            itemState = { age = 3, fertilized = true },
        })
        T.truthy(Inventory.AdvanceFoodLifecycle(fertilized, 0,
            { foodRotSpeed = 1, removalDays = -1 }),
            "fertilized food initializes checkpoint")
        T.equal(fertilized.inventory.items.fertilized.itemState.fertilized, true,
            "fertilized flag preserved")
        T.equal(Inventory.GetFoodProfile("Base.Apple").offAgeMax, 2,
            "fertilized test uses food profile")

        local replacement = record({
            id = "replacement", type = "Base.Apple", stack = 1,
            cond = 4, uses = 0.25,
            itemState = { age = 2, cooked = true, foodLastAgedHours = 0 },
        })
        Inventory.GetFoodProfile = function(fullType)
            if fullType == "Base.Apple" then
                return {
                    food = true, offAge = 1, offAgeMax = 2,
                    replaceOnRotten = "ReplacementFood", foodRotSpeed = 1,
                }
            end
            return { food = true, offAge = 10, offAgeMax = 20, foodRotSpeed = 1 }
        end
        T.truthy(Inventory.AdvanceFoodLifecycle(replacement, 0,
            { foodRotSpeed = 1, removalDays = -1 }),
            "rotten replacement applies")
        T.equal(replacement.inventory.items.replacement.type,
            "Base.ReplacementFood", "replaceOnRotten keeps item identity")
        T.equal(replacement.inventory.items.replacement.cond, 4,
            "replacement keeps condition")
        T.equal(replacement.inventory.items.replacement.uses, 0.25,
            "replacement keeps drain state")
        T.equal(replacement.inventory.items.replacement.itemState.cooked, true,
            "replacement keeps mutable food state")

        local removable = record({
            id = "removable", type = "Base.Apple", stack = 1,
            itemState = { age = 2, foodLastAgedHours = 0 },
        })
        Inventory.GetFoodProfile = function()
            return { food = true, offAge = 1, offAgeMax = 2, foodRotSpeed = 1 }
        end
        T.truthy(Inventory.AdvanceFoodLifecycle(removable, 24,
            { foodRotSpeed = 1, removalDays = 0 }),
            "rotten removal applies")
        T.equal(removable.inventory.items.removable, nil,
            "rotten food is removed after configured grace")

        local descriptor = PNC.ItemUtility.Internal.Describe({
            food = true, hunger = 1, thirst = 0.5, negativeThirst = 0,
            offAge = 1, offAgeMax = 2, useDelta = 0,
        }, { age = 0, hungChange = -0.25, thirstChange = -0.1 }, 1)
        T.equal(descriptor.hunger, 0.25,
            "half-eaten food uses mutable hunger state")
        T.equal(descriptor.thirst, 0.1,
            "mutable thirst state is preserved")

        local generated = { age = 0, foodCreatedAtHours = 12 }
        local generatedChanged = Portable.AdvanceFoodState(
            generated, { food = true, offAge = 10, offAgeMax = 20 }, 36,
            { foodRotSpeed = 1 }
        )
        T.truthy(generatedChanged, "generated food uses its creation anchor")
        T.equal(generated.age, 1, "generated food ages from creation time")
        T.equal(generated.foodCreatedAtHours, nil,
            "creation anchor is compacted after first aging")
        T.equal(generated.foodLastAgedHours, 36,
            "generated food stores the new aging checkpoint")
    end)

    T.test("inventory_hydration", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Const = {
                GENERATOR_VERSION = 4,
                INVENTORY_ITEM_STATE_MAX_STRING_LENGTH = 1024,
                INVENTORY_ITEM_STATE_MAX_MODDATA_KEYS = 64,
            },
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, entry in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(entry)
                    end
                    return output
                end,
                LogWarn = function() end,
            },
            Equipment = {
                CreateItem = function(fullType)
                    if fullType == "Base.WaterBottle" then
                        local primary = {
                            getFluidTypeString = function() return "Water" end,
                            getFluidType = function() return "Water" end,
                        }
                        local fluidContainer = {
                            getAmount = function() return 1 end,
                            getCapacity = function() return 1 end,
                            isInputLocked = function() return false end,
                            canPlayerEmpty = function() return true end,
                            getRainCatcher = function() return 0 end,
                            getPrimaryFluid = function() return primary end,
                            getSpecificFluidAmount = function() return 1 end,
                        }
                        return {
                            getConditionMax = function() return 10 end,
                            getUsedDelta = function() return 1 end,
                            getFluidContainer = function() return fluidContainer end,
                        }
                    end
                    return {}
                end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory.lua")
        local Inventory = PNC.Inventory
        T.equal(type(Inventory.Internal.normalizeHydrationItems), "function",
            "per-item hydration normalizer loads before record hydration")
        local lifecycleCalls = {}
        local dirtyReasons = {}

        PNC.Registry = {
            MarkDirty = function(_, reason)
                dirtyReasons[#dirtyReasons + 1] = reason
            end,
        }
        Inventory.SyncEquipmentFromInventory = function()
            lifecycleCalls[#lifecycleCalls + 1] = "sync_equipment"
        end
        Inventory.RebuildCaches = function()
            lifecycleCalls[#lifecycleCalls + 1] = "rebuild_caches"
        end
        Inventory.ReconcileWaterContainer = function()
            lifecycleCalls[#lifecycleCalls + 1] = "reconcile_water"
        end

        local function makeRecord(id, items, containers)
            return {
                id = id,
                inventory = {
                    revision = 4, cachedWeight = 1, maxWeight = 12,
                    rootMaxWeight = 12, equipped = {}, worn = {}, attached = {},
                    items = items, containers = containers,
                    template = { generatorVersion = 3 },
                },
                runtime = { inventory = { nextItemSerial = 0, opLog = {} } },
            }
        end
        local record = makeRecord("npc_inventory_hydration", {
            bottle_root = {
                id = "bottle_root", type = "Base.WaterBottle",
                stack = 1, container = "root",
            },
            bottle_crate = {
                id = "bottle_crate", type = "Base.WaterBottle",
                stack = 1, container = "crate",
            },
            invalid_value = "not-an-item",
            invalid_type = { id = "invalid_type", type = "", stack = 1, container = "root" },
        }, {
            root = { maxWeight = 12, items = { "ghost", "bottle_root", "bottle_root", "bottle_crate" } },
            crate = { maxWeight = 3, items = { "ghost", "bottle_crate", "bottle_crate" } },
            malformed = false,
            malformed_items = { maxWeight = "bad", items = "not-an-array" },
        })

        local hydrated = Inventory.EnsureRecordInventory(record, {
            reconcileWaterContainer = false,
        })
        T.equal(hydrated, record.inventory, "hydration returned the record inventory")
        T.equal(Inventory.Internal.countMapEntries(record.inventory.items), 2,
            "invalid item entries were removed without adding an identity item")
        T.equal(record.inventory.items.invalid_type, nil,
            "unsupported item type was removed")
        T.equal(#record.inventory.containers.root.items, 1,
            "root membership discarded stale and duplicate IDs")
        T.equal(record.inventory.containers.root.items[1], "bottle_root",
            "root item retained its correct container")
        T.equal(#record.inventory.containers.crate.items, 1,
            "crate membership discarded stale and duplicate IDs")
        T.equal(record.inventory.containers.crate.items[1], "bottle_crate",
            "crate item retained its correct container")
        T.equal(type(record.inventory.containers.malformed), "table",
            "malformed container record was repaired")
        T.equal(type(record.inventory.containers.malformed.items), "table",
            "malformed container membership was initialized")
        T.equal(type(record.inventory.containers.malformed_items.items), "table",
            "malformed membership list was repaired")
        T.equal(record.inventory.containers.crate.maxWeight, 3,
            "valid container capacity was preserved")
        T.equal(lifecycleCalls[1], "sync_equipment",
            "equipment synchronization follows item normalization")
        T.equal(lifecycleCalls[2], "rebuild_caches",
            "cache rebuild follows equipment synchronization")
        T.equal(lifecycleCalls[3], nil,
            "water reconciliation can be disabled")
        T.equal(dirtyReasons[1], "inventory_structure_normalized",
            "repaired inventory structure marks its record dirty")

        local dirtyCount = #dirtyReasons
        Inventory.EnsureRecordInventory(record, { reconcileWaterContainer = false })
        T.equal(#dirtyReasons, dirtyCount,
            "a normalized inventory does not repeatedly mark the record dirty")

        local orderedRecord = makeRecord("npc_inventory_order", {
            first = { id = "first", type = "Base.Apple", container = "root" },
            second = { id = "second", type = "Base.Apple", container = "root" },
        }, { root = { items = { "second", "first" } } })
        Inventory.EnsureRecordInventory(orderedRecord, {
            reconcileWaterContainer = false,
        })
        T.equal(orderedRecord.inventory.containers.root.items[1], "second",
            "hydration preserves existing valid container order")
        T.equal(orderedRecord.inventory.containers.root.items[2], "first",
            "hydration retains all valid ordered memberships")

        local auditEvents = {}
        PNC.PerformanceScalingDiagnostics = {
            InventoryAuditEnabled = true,
            LogInventoryAudit = function(eventName, fields)
                auditEvents[#auditEvents + 1] = {
                    eventName = eventName,
                    fields = fields,
                }
            end,
        }
        local auditRecord = makeRecord("npc_diag_smoke", {
            SENTINEL_ITEM_ID_DO_NOT_LOG = {
                id = "SENTINEL_ITEM_ID_DO_NOT_LOG", type = "Base.Apple",
                stack = 1, container = "root",
            },
        }, {
            root = { maxWeight = 12, items = { "stale_membership" } },
        })
        Inventory.EnsureRecordInventory(auditRecord, {
            reconcileWaterContainer = false,
        })
        T.equal(#auditEvents, 1,
            "enabled audit logs a repaired record")
        T.equal(auditEvents[1].eventName, "record_hydrated",
            "hydration audit uses its bounded event name")
        local auditFields = table.concat(auditEvents[1].fields, " ")
        T.contains(auditFields, "npc=npc_diag_smoke",
            "hydration audit identifies the NPC")
        T.contains(auditFields, "items_before=1",
            "hydration audit reports item count before normalization")
        T.contains(auditFields, "membership_changed=true",
            "hydration audit reports repaired membership")
        T.equal(string.find(auditFields, "SENTINEL_ITEM_ID_DO_NOT_LOG", 1, true), nil,
            "hydration audit omits raw item IDs")
        PNC.PerformanceScalingDiagnostics.InventoryAuditEnabled = false
        local disabledAuditRecord = makeRecord("npc_diag_disabled", {}, {
            root = { maxWeight = 12, items = { "stale_membership" } },
        })
        Inventory.EnsureRecordInventory(disabledAuditRecord, {
            reconcileWaterContainer = false,
        })
        T.equal(#auditEvents, 1,
            "disabled inventory audit does not emit repair events")

        local malformedContainers = { containers = { broken = false } }
        Inventory.Internal.removeItemFromAllContainers(malformedContainers, "missing")
        local repairedContainer = Inventory.Internal.ensureContainer(
            malformedContainers,
            "broken",
            2
        )
        T.equal(type(repairedContainer), "table",
            "container helpers repair malformed entries")
        T.equal(type(repairedContainer.items), "table",
            "repaired container has a membership list")
    end)

    T.test("inventory_identity_ui", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
        })

        local function probe(fullType)
            return {
                name = fullType,
                category = "Identity",
                texture = "texture:" .. fullType,
                weight = 1,
                conditionMax = nil,
            }
        end

        package.preload[
            "PNC/UI/Inventory/PNC_InventoryUI_Model/_Native"
        ] = function()
            return {
                probe = probe,
                isNPCDepositForbidden = function() return false end,
                tooltipModel = { StateSignature = function() return "state" end },
                tooltipOptions = { modelOptions = {} },
                rootInventoryTexture = "root",
                currency = nil,
                newCurrencyRow = function() end,
                addCurrencyValue = function() end,
            }
        end

        PNC = { InventoryUIModel = {} }
        PNC.InventoryUIModel.GroupRows = function(rows) return rows end

        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Inventory/PNC_InventoryUI_Model/_NPCRows.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Inventory/PNC_InventoryUI_Model/_Grouping.lua"
        )

        local rows = PNC.InventoryUIModel.BuildNPCRows({
            identityMetadata = {
                npcId = "npc:ui",
                displayName = "Curt patz",
                factionID = "faction:one",
                factionName = "Project Hoomans",
            },
            items = {},
            containers = { root = { items = {} } },
        }, "root", {})

        local byName = {}
        for _, row in ipairs(rows) do byName[row.name] = row end
        local card = byName["ID Card: Curt patz"]
        local dogtag = byName["Dog Tags: Project Hoomans"]
        T.truthy(card, "identity card is represented in the inventory UI")
        T.truthy(dogtag, "faction dogtag is represented in the inventory UI")
        T.truthy(card.virtual and card.restricted,
            "identity card row is virtual and non-transferable")
        T.truthy(dogtag.virtual and dogtag.restricted,
            "dogtag row is virtual and non-transferable")
        T.falsy(PNC.InventoryUIModel.BuildTransferSelection(card),
            "virtual identity row cannot create a transfer selection")
    end)

    T.test("inventory_open_perf", function()
        -- uses shared kernel T
        local CLIENT_ROOT = T.path("ProjectHoomans", "client", "")

        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local playerItems = { { id = "shirt", name = "Shirt" } }
        local playerItemList = javaList(playerItems)
        local playerInventory = {
            getItems = function() return playerItemList end,
        }
        local player = {
            getInventory = function() return playerInventory end,
        }
        local sentCommands = {}
        local fullCharacterPayloadCalls = 0
        local localInventoryPayloadCalls = 0
        local appliedPayloads = {}
        local clientOnly = false
        local helpers = {
            inventoryNow = function() return 1000 end,
            tr = function(_, fallback) return fallback end,
            INVENTORY_REFRESH_COOLDOWN_MS = 1000,
            INVENTORY_REFRESH_TIMEOUT_MS = 5000,
            INVENTORY_REFRESH_FEEDBACK_MS = 1000,
        }

        package.preload["PNC/UI/Inventory/InventoryWindow/_Helpers"] = function()
            return helpers
        end

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_REQUEST_CHARACTER = "RequestCharacterPayload",
                CMD_REQUEST_CHARACTER_INVENTORY = "RequestCharacterInventoryPayload",
            },
            Core = {
                IsClientOnly = function() return clientOnly end,
            },
            Network = {
                ClientState = {
                    characterPayloads = {},
                    snapshots = {},
                },
            },
            Client = {
                Internal = {
                    GetPlayer = function() return player end,
                    ApplyCharacterInventoryPayload = function(payload, source)
                        appliedPayloads[#appliedPayloads + 1] = {
                            payload = payload,
                            source = source,
                        }
                        return true
                    end,
                },
            },
            API = {
                GetCharacterPayload = function()
                    fullCharacterPayloadCalls = fullCharacterPayloadCalls + 1
                    return { snapshot = { id = "npc_test" }, details = { skills = {} } }
                end,
                GetCharacterInventoryPayload = function(npcID)
                    localInventoryPayloadCalls = localInventoryPayloadCalls + 1
                    return {
                        npcId = npcID,
                        inventory = { revision = 7, items = {} },
                        inventoryFull = true,
                    }
                end,
            },
            InventoryTransferEndpoint = {},
        }

        sendClientCommand = function(target, moduleName, command, args)
            sentCommands[#sentCommands + 1] = {
                target = target,
                module = moduleName,
                command = command,
                args = args,
            }
        end

        T.load(CLIENT_ROOT .. "PNC/Networking/ClientRequests/PNC_ClientRequests_Character.lua")
        package.preload["PNC/UI/Inventory/PNC_InventoryTransferEndpoint/_Common"] = function()
            return {
                Model = {},
                clientState = function() return PNC.Network.ClientState end,
            }
        end
        T.load(CLIENT_ROOT .. "PNC/UI/Inventory/PNC_InventoryTransferEndpoint/_NPC.lua")
        ISPNCInventoryWindow = {}
        T.load(CLIENT_ROOT .. "PNC/UI/Inventory/InventoryWindow/_Endpoint.lua")

        local function openNPCInventory()
            local window = setmetatable({
                updateInventoryRefreshButton = function() end,
                refreshInventory = function(self, force)
                    self.refreshCalls = (self.refreshCalls or 0) + 1
                    self.lastRefreshForced = force
                end,
            }, { __index = ISPNCInventoryWindow })
            window:setNPC("npc_test")
            return window
        end

        local singleplayerWindow = openNPCInventory()
        T.equal(singleplayerWindow.refreshCalls, 1,
            "singleplayer inventory open did not render its initial view")
        T.equal(singleplayerWindow.lastRefreshForced, true,
            "singleplayer inventory open did not force its initial view refresh")
        T.equal(localInventoryPayloadCalls, 1,
            "singleplayer inventory open skipped the inventory-only API")
        T.equal(fullCharacterPayloadCalls, 0,
            "singleplayer inventory open requested a full character payload")
        T.equal(#sentCommands, 0,
            "singleplayer inventory open sent a network command")
        T.equal(#appliedPayloads, 1,
            "singleplayer inventory payload was not applied locally")
        T.equal(appliedPayloads[1].source, "local_api",
            "singleplayer inventory payload source was not local")
        T.equal(appliedPayloads[1].payload.requestID, "1",
            "singleplayer inventory payload did not carry its request ID")

        clientOnly = true
        local multiplayerWindow = openNPCInventory()
        T.equal(multiplayerWindow.refreshCalls, 1,
            "multiplayer inventory open did not render its initial view")
        T.equal(localInventoryPayloadCalls, 1,
            "multiplayer client built an inventory payload locally")
        T.equal(fullCharacterPayloadCalls, 0,
            "multiplayer inventory open requested a full character payload")
        T.equal(#appliedPayloads, 1,
            "multiplayer client applied a local inventory payload")
        T.equal(#sentCommands, 1,
            "multiplayer inventory request was not sent exactly once")
        T.equal(sentCommands[1].command,
            PNC.Const.CMD_REQUEST_CHARACTER_INVENTORY,
            "multiplayer inventory open used the wrong command")
        T.equal(sentCommands[1].args.id, "npc_test",
            "multiplayer inventory request used the wrong NPC ID")
        T.equal(sentCommands[1].args.requestID, "2",
            "multiplayer inventory request did not include its request ID")

        local buildPlayerRowsCalls = 0
        local model = {}
        function model.FindContainer(containers, containerID)
            for _, entry in ipairs(containers or {}) do
                if tostring(entry.id) == tostring(containerID) then return entry end
            end
            return nil
        end
        function model.BuildPlayerContainers(currentPlayer)
            return {
                { id = "root", label = "Inventory", container = currentPlayer:getInventory() },
            }
        end
        function model.BuildPlayerRows(containerEntry)
            buildPlayerRowsCalls = buildPlayerRowsCalls + 1
            local items = containerEntry.container:getItems()
            local rows = {}
            for index = 0, items:size() - 1 do
                local item = items:get(index)
                rows[#rows + 1] = {
                    id = item.id,
                    name = item.name,
                    itemIDs = { item.id },
                }
            end
            return rows
        end
        PNC.InventoryUIModel = model
        PNC.InventoryWindow = {
            CollectBulkTransferIDs = function() return {} end,
        }

        local registeredEvents = {}
        Events = {
            OnContainerUpdate = {
                Add = function(callback) registeredEvents.OnContainerUpdate = callback end,
            },
        }
        PNC.NPCIdentityPresentation = {
            GetName = function(snapshot) return snapshot.name or "Test NPC" end,
        }
        T.load(CLIENT_ROOT .. "PNC/UI/Inventory/InventoryWindow/_Refresh.lua")

        getSpecificPlayer = function(index)
            T.equal(index, 0, "inventory refresh selected the wrong local player")
            return player
        end

        local refreshList = function()
            return {
                items = {},
                clear = function(self) self.items = {} end,
                addItem = function(self, label, item)
                    self.items[#self.items + 1] = { text = label, item = item }
                end,
            }
        end
        local npcRevision = 1
        local refreshEndpoint = {
            kind = "npc",
            id = "npc_test",
            revision = function() return npcRevision end,
            containers = function()
                return { { id = "root", label = "Inventory" } }
            end,
            rows = function() return {} end,
        }
        local refreshWindow = setmetatable({
            npcId = "npc_test",
            transferEndpoint = refreshEndpoint,
            selectedNPCContainer = "root",
            selectedPlayerContainer = "root",
            playerContainers = model.BuildPlayerContainers(player),
            expandedPlayerGroups = {},
            playerList = refreshList(),
            npcList = refreshList(),
            playerContainerList = refreshList(),
            npcContainerList = refreshList(),
            inventory = function()
                error("inventory window performed an unused inventory lookup")
            end,
            updateInventoryRefreshButton = function() end,
            payload = function() return { snapshot = { id = "npc_test", name = "Test NPC" } } end,
            setTitle = function(self, value) self.title = value end,
        }, { __index = ISPNCInventoryWindow })
        PNC.InventoryWindow.instance = refreshWindow

        refreshWindow:refreshInventory(true)
        T.equal(buildPlayerRowsCalls, 1,
            "initial inventory open did not build player rows exactly once")
        T.equal(refreshWindow.playerList.items[1].item.id, "shirt",
            "initial inventory open did not render the player item")
        refreshWindow:refreshInventory(false)
        refreshWindow:refreshInventory(false)
        T.equal(buildPlayerRowsCalls, 1,
            "stable render refreshes rebuilt player inventory rows")

        playerItems[1].name = "Clean Shirt"
        T.truthy(registeredEvents.OnContainerUpdate,
            "inventory invalidation event was not registered")
        registeredEvents.OnContainerUpdate()
        refreshWindow:refreshInventory(false)
        T.equal(buildPlayerRowsCalls, 2,
            "container update did not rebuild the cached player rows")
        T.equal(refreshWindow.playerList.items[1].text, "Clean Shirt",
            "container update did not render the changed player inventory")

        playerItems[#playerItems + 1] = { id = "water", name = "Water Bottle" }
        playerItemList = javaList(playerItems)
        refreshWindow:refreshInventory(false)
        T.equal(buildPlayerRowsCalls, 3,
            "player item count change did not rebuild the cached rows")
        T.equal(#refreshWindow.playerList.items, 2,
            "player item count change did not render the new item")
    end)

    T.test("inventory_server_audit", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local record = {
            id = "npc-audit",
            inventory = {
                revision = 7,
                items = {
                    ["npc-item"] = {
                        id = "npc-item",
                        type = "Base.HuntingKnife",
                        stack = 1,
                    },
                },
            },
            runtime = {},
        }
        local authorized = true
        local authorizationReason = "commandable"
        local fullSyncs = 0
        local deltaSyncs = 0
        local actionExecutions = 0
        local auditEvents = {}
        local commandResults = {}

        local function auditField(entry, name)
            local prefix = name .. "="
            for index = 1, #(entry and entry.fields or {}) do
                local field = entry.fields[index]
                if string.sub(field, 1, #prefix) == prefix then
                    return string.sub(field, #prefix + 1)
                end
            end
            return nil
        end

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_INVENTORY_TRANSFER = "InventoryTransfer",
                CMD_INVENTORY_ACTION = "InventoryAction",
                CMD_INVENTORY_RESULT = "InventoryResult",
                INVENTORY_INTERACTION_RADIUS = 3,
                INVENTORY_TRANSFER_MAX_ITEMS = 64,
                INVENTORY_TRANSFER_MAX_QUANTITY = 1024,
                TACTICAL_CLASS_HOSTILE = "hostile",
            },
            Core = {
                LogWarn = function() end,
            },
            Registry = {
                Get = function(id) return id == record.id and record or nil end,
                GetLiveZombie = function() return nil end,
            },
            CompanionCommands = {
                CanPlayerCommand = function()
                    return authorized, authorizationReason
                end,
            },
            Inventory = {
                EnsureRecordInventory = function(target) return target.inventory end,
                Internal = {},
            },
            InventoryActions = {
                Get = function() return { refreshEquipment = false } end,
                Execute = function(_, _, target)
                    actionExecutions = actionExecutions + 1
                    target.inventory.revision = target.inventory.revision + 1
                    return true, "equipped_primary"
                end,
            },
            Network = {
                SendCharacterPayload = function()
                    fullSyncs = fullSyncs + 1
                end,
                SendInventoryDelta = function()
                    deltaSyncs = deltaSyncs + 1
                    return true
                end,
            },
            PerformanceScalingDiagnostics = {
                InventoryAuditEnabled = true,
                LogInventoryAudit = function(event, fields)
                    auditEvents[#auditEvents + 1] = { event = event, fields = fields }
                end,
            },
        }
        PsychopatzCore = { Debug = { CanUse = function() return false end } }
        sendServerCommand = function(_, _, _, payload)
            commandResults[#commandResults + 1] = payload
        end

        package.preload["PNC/00_PNC_Init"] = function() return PNC end
        package.preload["PsychopatzCore/Inventory/PsychopatzItemTransfer"] = function()
            return {
                ResolvePlayerItems = function() return {} end,
                DescribeItem = function() return {} end,
                TakeFromPlayer = function() return false, "not_used" end,
                GiveToPlayerContainer = function() return false, "not_used" end,
                RemoveItem = function() return true end,
                DropToSquare = function() return false, "not_used" end,
            }
        end

        local Service = require "PNC/Server/PNC_ServerInventory"
        PNC.ServerInventory = Service
        local Router = require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerInventoryCommandHandler"

        local player = {}
        T.equal(Router.Handle(PNC.Const.CMD_INVENTORY_ACTION, player, {
            id = record.id,
            actionID = "equip_primary",
            itemID = "npc-item",
            inventoryRevision = 7,
            requestId = "action-commit",
        }), true, "action command routed to production service")
        T.equal(actionExecutions, 1, "authorized current action executed")
        T.equal(deltaSyncs, 1, "committed action sent its delta")
        T.equal(record.inventory.revision, 8, "committed action advanced revision")
        local committedAction = auditEvents[#auditEvents]
        T.equal(committedAction.event, "server_action", "action audit event")
        T.equal(auditField(committedAction, "stage"), "completed",
            "committed action audit stage")
        T.equal(auditField(committedAction, "route"), "action:equip_primary",
            "committed action audit route")
        T.equal(auditField(committedAction, "authority"), "allowed",
            "committed action audit authority")
        T.equal(auditField(committedAction, "adapter_result"), "committed",
            "committed action audit adapter result")
        T.equal(auditField(committedAction, "revision_before"), "7",
            "committed action audit starting revision")
        T.equal(auditField(committedAction, "revision_after"), "8",
            "committed action audit final revision")

        T.equal(Router.Handle(PNC.Const.CMD_INVENTORY_ACTION, player, {
            id = record.id,
            actionID = "equip_primary",
            itemID = "npc-item",
            inventoryRevision = 7,
            requestId = "action-stale",
        }), true, "stale action command routed")
        T.equal(fullSyncs, 1, "stale action receives current full payload")
        T.equal(actionExecutions, 1, "stale action stopped before gameplay adapter")
        T.equal(record.inventory.revision, 8, "stale action did not mutate revision")
        local staleAction = auditEvents[#auditEvents]
        T.equal(staleAction.event, "server_action", "stale action audit event")
        T.equal(auditField(staleAction, "stage"), "stale_revision",
            "stale action audit stage")
        T.equal(auditField(staleAction, "authority_reason"), "commandable",
            "stale action authority reason")
        T.equal(auditField(staleAction, "adapter_result"), "not_run",
            "stale action adapter was not run")
        T.equal(auditField(staleAction, "reason"), "revision_conflict",
            "stale action audit failure reason")
        T.equal(auditField(staleAction, "revision_expected"), "7",
            "stale action audit client revision")
        T.equal(auditField(staleAction, "revision_before"), "8",
            "stale action audit server revision")
        T.equal(auditField(staleAction, "revision_after"), "8",
            "stale action audit final revision")

        T.equal(Router.Handle(PNC.Const.CMD_INVENTORY_TRANSFER, player, {
            id = record.id,
            direction = "npc_to_player",
            itemIDs = { "npc-item" },
            playerContainer = "root",
            inventoryRevision = 7,
            requestId = "transfer-stale",
        }), true, "stale transfer command routed")
        T.equal(fullSyncs, 2, "stale transfer receives current full payload")
        local staleTransfer = auditEvents[#auditEvents]
        T.equal(staleTransfer.event, "server_transfer", "transfer audit event")
        T.equal(auditField(staleTransfer, "stage"), "stale_revision",
            "stale transfer audit stage")
        T.equal(auditField(staleTransfer, "route"), "npc_to_player",
            "stale transfer audit route")
        T.equal(auditField(staleTransfer, "adapter_result"), "not_run",
            "stale transfer adapter was not run")
        T.equal(auditField(staleTransfer, "revision_after"), "8",
            "stale transfer audit final revision")

        authorized = false
        authorizationReason = "not_owner"
        T.equal(Router.Handle(PNC.Const.CMD_INVENTORY_ACTION, player, {
            id = record.id,
            actionID = "equip_primary",
            itemID = "npc-item",
            inventoryRevision = 8,
            requestId = "action-denied",
        }), true, "denied action command routed")
        T.equal(actionExecutions, 1, "unauthorized action stopped before adapter")
        local deniedAction = auditEvents[#auditEvents]
        T.equal(auditField(deniedAction, "stage"), "rejected",
            "denied action audit stage")
        T.equal(auditField(deniedAction, "authority"), "denied",
            "denied action authority decision")
        T.equal(auditField(deniedAction, "authority_reason"), "not_owner",
            "denied action audit reason")
        T.equal(auditField(deniedAction, "adapter_result"), "not_run",
            "denied action adapter was not run")
    end)

    T.test("inventory_state_roundtrip", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Const = {
                INVENTORY_ITEM_STATE_MAX_STRING_LENGTH = 1024,
                INVENTORY_ITEM_STATE_MAX_MODDATA_KEYS = 64,
            },
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, entry in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(entry)
                    end
                    return output
                end,
                LogWarn = function() end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Model.lua")

        local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
        local StateCodec = T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/Persistence/PNC_Inventory_CoreStateCodec.lua")
        local ItemState = T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_InventoryItemState.lua")

        local raw = {
            condition = 0,
            usedDelta = 0,
            age = 2.5,
            cooked = true,
            hungChange = -0.15,
            fluidAmount = 1.0,
            fluidType = "Water",
            fluidPrimaryType = "Water",
            fluidCapacity = 2.0,
            fluidCanPlayerEmpty = false,
            fluidInputLocked = true,
            fluids = {
                { type = "Water", amount = 0.6 },
                { type = "Coffee", amount = 0.4 },
            },
            modData = { source = "state-test" },
        }
        local state = PNC.Inventory.SanitizeItemState(raw)
        T.equal(state.condition, 0, "zero condition preserved")
        T.equal(state.usedDelta, 0, "zero use state preserved")
        T.equal(state.fluidCanPlayerEmpty, false, "false fluid state preserved")
        T.equal(state.fluidInputLocked, true, "fluid lock state preserved")
        T.equal(#state.fluids, 2, "bounded mixture state preserved")
        T.equal(state.fluids[2].type, "Coffee", "mixture type preserved")

        local pseudo = StateCodec.pseudoItem({
            type = "Base.WaterBottle", cond = 0, uses = 0, itemState = state,
        })
        local secondPseudo = StateCodec.pseudoItem({ type = "Base.WaterBottle" })
        T.truthy(pseudo.fluidState, "pseudo item exposes fluid state")
        T.equal(pseudo.condition, 0, "pseudo item keeps zero condition")
        T.equal(pseudo.usedDelta, 0, "pseudo item keeps zero uses")
        T.equal(pseudo:getFullType(), "Base.WaterBottle",
            "pseudo item exposes its full type")
        T.equal(pseudo:getCondition(), 0, "pseudo item getter keeps zero condition")
        T.equal(pseudo:getUsedDelta(), 0, "pseudo item getter keeps zero uses")
        T.equal(pseudo:getHungChange(), -0.15, "pseudo item keeps food state")
        T.equal(pseudo.getAge, secondPseudo.getAge,
            "pseudo items reuse their read-only getter functions")

        local networkPayload = PNC.Inventory.Internal.itemToNetworkPayload({
            id = "water", type = "Base.WaterBottle", uses = 0, cond = 0,
            fav = false, itemState = state,
        })
        T.equal(networkPayload.itemState.condition, nil,
            "network state omits top-level condition duplicate")
        T.equal(networkPayload.itemState.usedDelta, nil,
            "network state omits top-level uses duplicate")
        T.equal(networkPayload.itemState.fluidType, nil,
            "network state omits legacy fluid alias")
        T.truthy(networkPayload.itemState.fluids,
            "network state keeps mixed-fluid components")
        T.equal(networkPayload.itemState.modData, nil,
            "network state omits arbitrary modData")

        local encodedFluid = {
            [C.FLAGS] = C.FLAG_FLUID,
            [C.STATE] = { {
                fluidAmount = 1.0,
                fluidType = "Water",
                fluids = { { type = "Water", amount = 1.0 } },
            } },
        }
        local spec = ItemState.Decode(encodedFluid)
        T.equal(spec.itemState.fluidType, "Water", "fluid delta state decoded")
        T.equal(spec.itemState.fluids[1].amount, 1.0,
            "fluid component delta state decoded")
        spec.itemState.fluids[1].amount = 0.25
        T.equal(encodedFluid[C.STATE][1].fluids[1].amount, 1.0,
            "public item-state query does not mutate the source record")

        PNC.Const.INVENTORY_OPLOG_MAX = 8
        PNC.Inventory.EnsureRecordInventory = function(record)
            return record.inventory
        end
        PNC.Inventory.SyncEquipmentFromInventory = function() end
        PNC.Inventory.RebuildCaches = function() end
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Mutations/PNC_Inventory_Mutations_Delta.lua")
        local mutationRecord = {
            inventory = {
                revision = 0, persistenceMode = "FULL", items = {
                    water = { id = "water", type = "Base.WaterBottle", stack = 1 },
                },
            },
            runtime = { inventory = { nextItemSerial = 0, opLog = {} } },
        }
        local applied, operations = PNC.Inventory.ApplyDelta(mutationRecord, {
            {
                op = "update", itemID = "water",
                itemState = {
                    fluidAmount = 0.5, fluidType = "Water",
                    fluids = { { type = "Water", amount = 0.5 } },
                },
            },
        }, "fluid_state_test")
        T.truthy(applied, "state-bearing inventory update applied")
        T.equal(operations[1].itemState.fluidPrimaryType, "Water",
            "state-bearing update emitted canonical fluid type")
        T.falsy(operations[1].itemState.fluidType,
            "state-bearing update omitted legacy fluid alias")
        T.falsy(operations[1].itemState.fluids,
            "single-fluid update omitted redundant component list")
        T.equal(mutationRecord.inventory.items.water.itemState.fluidAmount, 0.5,
            "state-bearing update stored fluid state")

        PNC.Const.CMD_CHARACTER_PAYLOAD = "CharacterPayload"
        PNC.Const.CMD_CHARACTER_INVENTORY_PAYLOAD = "CharacterInventoryPayload"
        PNC.Const.CMD_INVENTORY_DELTA = "InventoryDelta"
        PNC.Const.CMD_INVENTORY_RESULT = "InventoryResult"
        PNC.Network = { ClientState = { characterPayloads = {} } }
        PNC.Client = { Internal = {} }
        local clientHandlers = {}
        PNC.Client.Internal.RegisterServerCommand = function(command, handler)
            clientHandlers[command] = handler
        end
        PNC.Client.RequestCharacterPayload = function() end
        T.load("ProjectHoomans", "client",
            "PNC/Networking/PNC_ClientInventoryCommands.lua")
        PNC.Network.ClientState.characterPayloads.npc = {
            revision = 1,
            inventory = {
                revision = 1, summary = { revision = 1 },
                items = { water = { id = "water", type = "Base.WaterBottle" } },
                containers = { root = { items = { "water" } } },
            },
        }
        clientHandlers[PNC.Const.CMD_INVENTORY_DELTA]({
            npcId = "npc", fromRevision = 1, inventoryRevision = 2,
            ops = { {
                op = "update", itemID = "water",
                itemState = { fluidAmount = 0.5, fluidPrimaryType = "Water" },
            } },
            summary = { revision = 2 }, equipment = {},
        })
        T.equal(PNC.Network.ClientState.characterPayloads.npc.inventory.items.water
            .itemState.fluidAmount, 0.5,
            "client delta applied fluid state")
    end)

    T.test("inventory_summary_cache", function()
        -- uses shared kernel T
        local LUA_ROOT = T.path("ProjectHoomans", "shared", "")
        T.addPackagePaths()

        local FILE = LUA_ROOT
            .. "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Payloads.lua"

        local ensureCalls = 0
        local encumbranceCalls = 0

        local function copy(value, seen)
            local result
            local key
            local item
            if type(value) ~= "table" then return value end
            seen = seen or {}
            if seen[value] then return seen[value] end
            result = {}
            seen[value] = result
            for key, item in pairs(value) do
                result[copy(key, seen)] = copy(item, seen)
            end
            return result
        end

        PNC = {
            Const = { GENERATOR_VERSION = 1 },
            Core = { DeepCopy = copy },
            Inventory = {
                Internal = {
                    countMapEntries = function(values)
                        local count = 0
                        for _ in pairs(values or {}) do count = count + 1 end
                        return count
                    end,
                },
                EnsureRecordInventory = function(record)
                    ensureCalls = ensureCalls + 1
                    return record.inventory
                end,
                GetEncumbranceState = function()
                    encumbranceCalls = encumbranceCalls + 1
                    return {
                        ratio = 0,
                        level = "normal",
                    }
                end,
            },
        }

        T.load(FILE)

        local record = {
            id = "npc_cache",
            inventoryTemplateRef = "template-a",
            inventory = {
                revision = 7,
                cachedWeight = 2,
                maxWeight = 10,
                remainingWeight = 8,
                itemCount = 2,
                containerCount = 1,
                signature = "7:2:20",
            },
            runtime = {
                inventorySummaryCacheKey = "7|template-a",
                inventorySummaryCache = {
                    revision = 7,
                    itemCount = 2,
                },
            },
        }

        local cached = PNC.Inventory.BuildSummaryPayload(record)
        T.equal(cached.revision, 7, "cached summary returned")
        T.equal(ensureCalls, 0, "cache hit did not re-enter inventory hydration")
        T.equal(encumbranceCalls, 0, "cache hit did not recalculate encumbrance")
        T.truthy(cached ~= record.runtime.inventorySummaryCache,
            "cached summary is copied for callers")

        record.inventory.revision = 8
        local rebuilt = PNC.Inventory.BuildSummaryPayload(record)
        T.equal(ensureCalls, 1, "revision change re-entered inventory hydration")
        T.equal(encumbranceCalls, 1, "revision change rebuilt the summary")
        T.equal(rebuilt.revision, 8, "rebuilt summary uses current inventory revision")

        record.inventory.revision = 9
        record.runtime.inventorySummaryCacheKey = "9|template-a"
        record.runtime.inventorySummaryCache = {
            revision = 9,
            itemCount = 2,
        }
        record.persistedInventory = { pending = true }
        PNC.Inventory.BuildSummaryPayload(record)
        T.equal(ensureCalls, 2,
            "pending persisted inventory was not bypassed by the read cache")
    end)

    T.test("inventory_tooltip_capability", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })

        local Profiles = require
            "PsychopatzCore/Inventory/PsychopatzItemTypeProfile"
        local DisplayState = require
            "PsychopatzCore/Inventory/PsychopatzInventoryDisplayState"
        local Tooltip = require
            "PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltipModel"

        Profiles.Register("Base.WaterBottle", {
            fluid = true, condition = true, conditionWhenDamaged = true,
        })
        Profiles.Register("Base.Pistol", {
            weapon = true, ammo = true, condition = true, conditionAlways = true,
        })
        Profiles.Register("Base.Shirt", {
            clothing = true, condition = true, conditionAlways = true,
        })
        Profiles.Register("Base.Crisps", { food = true })

        local function hasLine(model, label)
            for index = 1, #model.lines do
                if model.lines[index].label == label then return true end
            end
            return false
        end

        local function hasSection(model, label)
            for index = 1, #model.lines do
                if model.lines[index].section and model.lines[index].label == label then
                    return true
                end
            end
            return false
        end

        local water = Tooltip.Build({
            fullType = "Base.WaterBottle", name = "Water Bottle", category = "Water",
            conditionMax = 10,
            compactItem = {
                type = "Base.WaterBottle",
                itemState = {
                    condition = 10, ammoCount = 0, wetness = 0, bloodLevel = 0,
                    dirtyness = 0, fluidAmount = 1, fluidCapacity = 1,
                    fluidPrimaryType = "Water",
                    fluids = { { type = "Water", amount = 1 } },
                },
            },
        })
        T.truthy(hasSection(water, "Liquids"),
            "fluid capability did not render the liquid section")
        T.falsy(hasLine(water, "Ammo"), "fluid item leaked the ammo section")
        T.falsy(hasSection(water, "Clothing"),
            "fluid item leaked the clothing section")
        T.falsy(hasLine(water, "Condition"),
            "full generic condition should remain hidden")

        local pistol = Tooltip.Build({
            fullType = "Base.Pistol", name = "Pistol", category = "Weapon",
            conditionMax = 10,
            compactItem = {
                type = "Base.Pistol",
                itemState = {
                    condition = 8, ammoCount = 0, wetness = 0, bloodLevel = 0,
                },
            },
        })
        T.truthy(hasLine(pistol, "Ammo"), "weapon ammo section missing")
        T.truthy(hasLine(pistol, "Condition"), "weapon condition missing")
        T.falsy(hasSection(pistol, "Clothing"),
            "weapon leaked the clothing section")

        local shirt = Tooltip.Build({
            fullType = "Base.Shirt", name = "Shirt", category = "Clothing",
            conditionMax = 10,
            compactItem = {
                type = "Base.Shirt",
                itemState = {
                    condition = 10, ammoCount = 0, wetness = 0, bloodLevel = 0,
                    dirtyness = 0,
                },
            },
        })
        T.truthy(hasSection(shirt, "Clothing"), "clothing section missing")
        T.truthy(hasLine(shirt, "Condition"), "clothing condition missing")
        T.falsy(hasLine(shirt, "Ammo"), "clothing leaked the ammo section")

        local food = Tooltip.Build({
            fullType = "Base.Crisps", name = "Crisps", category = "Food",
            compactItem = {
                type = "Base.Crisps",
                itemState = { age = 1, hungChange = -0.2 },
            },
        })
        T.truthy(hasSection(food, "Food"), "food section missing")
        T.falsy(hasLine(food, "Ammo"), "food leaked the ammo section")
        T.falsy(hasSection(food, "Clothing"),
            "food leaked the clothing section")

        instanceof = function(item, className)
            return item and item.className == className
        end
        local waterContainer = {
            getAmount = function() return 1 end,
            getCapacity = function() return 1 end,
        }
        local nativeWater = {
            className = "InventoryItem", fullType = "Base.WaterBottle",
            getFullType = function(self) return self.fullType end,
            getCondition = function() return 10 end,
            getConditionMax = function() return 10 end,
            getCurrentAmmoCount = function() return 0 end,
            isRoundChambered = function() return false end,
            isJammed = function() return false end,
            getWetness = function() return 0 end,
            getBloodlevel = function() return 0 end,
            getDirtiness = function() return 0 end,
            getFluidContainer = function() return waterContainer end,
        }
        local nativeState = DisplayState.StateForRow({ nativeItem = nativeWater }, nil, {
            fullFluid = false,
        })
        T.equal(nativeState.ammoCount, nil,
            "native neutral ammo getter leaked into fluid state")
        T.equal(nativeState.wetness, nil,
            "native neutral clothing getter leaked into fluid state")
        T.equal(nativeState.fluidCapacity, 1,
            "native fluid capability was not projected")
        local nativeTooltip = Tooltip.Build({
            fullType = "Base.WaterBottle", name = "Water Bottle", weight = 0.1,
            conditionMax = 10, nativeItem = nativeWater,
        })
        T.truthy(hasSection(nativeTooltip, "Liquids"),
            "native fluid tooltip did not render liquids")
        T.falsy(hasLine(nativeTooltip, "Ammo"),
            "native neutral ammo getter leaked into tooltip")
        T.falsy(hasSection(nativeTooltip, "Clothing"),
            "native neutral clothing getter leaked into tooltip")
        T.falsy(hasLine(nativeTooltip, "Condition"),
            "native full generic condition should remain hidden")
    end)

    T.test("inventory_trade", function()
        -- uses shared kernel T
        local CLIENT_ROOT = T.path("ProjectHoomans", "client", "")

        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "shared" },
        })

        PsychopatzCore = {
            UI = { Layout = {} },
        }
        PNC = {
            Core = { Now = function() return 1000 end },
            Equipment = {
                CreateItem = function(fullType)
                    return {
                        getDisplayName = function() return fullType end,
                        getDisplayCategory = function() return "Item" end,
                        getTex = function() return "texture:" .. fullType end,
                        getActualWeight = function() return 1 end,
                    }
                end,
            },
        }
        getTexture = function(path) return path end
        package.preload["PNC/00_PNC_Init"] = function() return PNC end

        T.load(CLIENT_ROOT .. "PNC/UI/Inventory/PNC_InventoryUI_Model.lua")
        local Model = PNC.InventoryUIModel

        local stockRows = Model.BuildTradeStockRows({
            { fullType = "Base.Bandage", quantity = 4, unitPrice = 12 },
            { fullType = "Base.Gun", quantity = 1, unitPrice = 200,
                guardEquipment = true },
            { fullType = "Base.Disabled", quantity = 1, unitPrice = 1,
                disabled = true },
        })
        T.equal(#stockRows, 1, "trade stock hides guard and disabled rows")
        T.equal(stockRows[1].tradeSide, "buy", "stock row is a buy row")
        T.equal(stockRows[1].availableQuantity, 4,
            "trade stock keeps available quantity")
        T.equal(stockRows[1].catalogCells.unitPrice, "$12",
            "trade stock exposes unit price")
        T.equal(Model.SetTradeRowQuantity(stockRows[1], 2), true,
            "trade row accepts a valid quantity")
        T.equal(stockRows[1].catalogCells.action, "-  2  +",
            "trade row updates its quantity control")
        T.equal(Model.SetTradeRowQuantity(stockRows[1], 8), false,
            "trade row rejects quantity above availability")

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local function item(id, fullType, favorite, equipped)
            return {
                getID = function() return id end,
                getFullType = function() return fullType end,
                getDisplayName = function() return fullType end,
                getDisplayCategory = function() return "Item" end,
                getTex = function() return "texture:" .. fullType end,
                getActualWeight = function() return 1 end,
                isFavorite = function() return favorite == true end,
                isEquipped = function() return equipped == true end,
                getModData = function() return {} end,
            }
        end

        local ordinary = item("ordinary", "Base.Crisps", false, false)
        local favorite = item("favorite", "Base.Bandage", true, false)
        local equipped = item("equipped", "Base.Knife", false, true)
        local stacked = item("stacked", "Base.Nails", false, false)
        stacked.getCount = function() return 5 end
        local player = {
            isEquipped = function() return false end,
            getPrimaryHandItem = function() return nil end,
            getSecondaryHandItem = function() return nil end,
            getWornItems = function() return javaList({}) end,
            getAttachedItems = function() return javaList({}) end,
        }
        local rows = Model.BuildTradePlayerRows({
            id = "root",
            container = {
                getItems = function()
                    return javaList({ ordinary, favorite, equipped })
                end,
            },
        }, player, {})
        T.equal(#rows, 1, "trade player rows hide favorite and equipped items")
        T.equal(rows[1].fullType, "Base.Crisps",
            "trade player rows retain ordinary items")
        T.equal(rows[1].tradeSide, "sell", "player row is a sell row")

        local stackedRows = Model.BuildTradePlayerRows({
            id = "root",
            container = {
                getItems = function() return javaList({ stacked }) end,
            },
        }, player, {})
        T.equal(#stackedRows, 0, "counted stacks are safely disabled for trade")

        PNC.InventoryTransferEndpoint = {}
        local Endpoint = T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Inventory/PNC_InventoryTransferEndpoint/_Trade.lua"
        )
        local endpoint = Endpoint.Trade("trader-kestrel", {
            snapshot = {
                items = {
                    { fullType = "Base.Bandage", quantity = 1,
                        unitPrice = 30, sellPrice = 15 },
                },
                sellRows = {
                    { fullType = "Base.Katana", quantity = 1,
                        itemIDs = { "katana-1" }, unitPrice = 225 },
                    { fullType = "Base.Katana", quantity = 1,
                        itemIDs = { "katana-2" }, unitPrice = 100 },
                },
            },
        })
        T.equal(endpoint:priceFor("Base.Katana", "SELL"), 225,
            "non-stocked sell row uses the authoritative quote")
        T.equal(endpoint:priceFor("Base.Katana", "SELL", { "katana-2" }), 100,
            "concrete sell row keeps its instance quote")
        T.equal(endpoint:priceFor("Base.Katana", "SELL", { "missing" }), 0,
            "unmatched concrete sell identity remains unavailable")
        T.equal(endpoint:priceFor("Base.Machete", "SELL"), 0,
            "unknown sell row remains unavailable")

        -- The window must transmit only the identities selected from an aggregate
        -- row, not every identity displayed in that row.
        PsychopatzCore = { UI = { Layout = {} } }
        package.preload["PNC/UI/Inventory/InventoryWindow/_Helpers"] = function()
            return { tr = function(_, fallback) return fallback end }
        end
        ISPNCInventoryWindow = {}
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Inventory/InventoryWindow/_Trade.lua"
        )
        local window = {
            tradeStockRows = {},
            tradePlayerRows = {
                {
                    fullType = "Base.Katana",
                    selectedQuantity = 1,
                    itemIDs = { "katana-1", "katana-2" },
                    itemIDQuantities = { 1, 1 },
                },
            },
        }
        local _, selectedSellRows = ISPNCInventoryWindow.tradeRequestRows(window)
        T.equal(#selectedSellRows, 1, "trade request retains one selected sell row")
        T.equal(#selectedSellRows[1].itemIDs, 1,
            "trade request sends only selected item identities")
        T.equal(selectedSellRows[1].itemIDs[1], "katana-1",
            "trade request keeps deterministic aggregate selection order")

        local totals = ISPNCInventoryWindow.getTradeTotals({
            tradePlayerRows = {
                { selectedQuantity = 1, unitPrice = 225 },
            },
            tradeStockRows = {
                { selectedQuantity = 2, unitPrice = 30 },
            },
        })
        T.equal(totals.buyTotal, 60, "trade totals calculate the buy side")
        T.equal(totals.sellTotal, 225, "trade totals calculate the sell side")
        T.equal(totals.netTotal, -165,
            "negative net clearly represents money paid to the player")

        local submitted = nil
        local acceptWindow = {
            tradeMode = true,
            tradePending = false,
            tradeStockRows = {},
            tradePlayerRows = {
                {
                    fullType = "Base.Katana",
                    selectedQuantity = 1,
                    itemIDs = { "katana-1" },
                    itemIDQuantities = { 1 },
                },
            },
            tradeRequestRows = ISPNCInventoryWindow.tradeRequestRows,
            tradeAcceptButton = {
                setEnable = function(self, enabled) self.enabled = enabled end,
            },
            transferEndpoint = {
                commit = function(_, buyRows, sellRows)
                    submitted = { buyRows = buyRows, sellRows = sellRows }
                    return true
                end,
            },
        }
        T.equal(ISPNCInventoryWindow.onTradeAccept(acceptWindow), true,
            "accept starts an asynchronous trade submission")
        T.equal(acceptWindow.tradePending, true,
            "accept keeps the button pending until the server result")
        T.equal(acceptWindow.statusText, "Submitting trade...",
            "accept exposes its pending status")
        T.equal(#submitted.sellRows, 1,
            "accept forwards the selected sell basket")

        local resultWindow = {
            tradeMode = true,
            tradePending = true,
            tradeDraft = { buy = {}, sell = {} },
            tradePlayerRows = {},
            tradeStockRows = {},
            transferEndpoint = {
                setSnapshot = function(self, snapshot) self.snapshot = snapshot end,
            },
            refreshTradeInventory = function(self, force) self.refreshed = force end,
        }
        T.equal(ISPNCInventoryWindow.applyTradeResult(resultWindow, {
            accepted = false,
            reason = "trader_budget_exhausted",
        }), false, "rejected trade remains rejected in the UI")
        T.equal(resultWindow.statusText,
            "Trade failed: trader budget exhausted",
            "server rejection is visible in the UI status")
        T.equal(resultWindow.tradePending, false,
            "rejected trade clears the pending state")

        local cacheWindow = {
            tradeMode = true,
            tradeInventoryDirty = false,
            tradeSnapshotRevision = 7,
            tradePlayerContainerID = "root",
            selectedPlayerContainer = "root",
            tradePlayerRows = {},
            tradeStockRows = {},
            transferEndpoint = {
                kind = "trade",
                revision = function() return 7 end,
            },
        }
        T.equal(ISPNCInventoryWindow.refreshTradeInventory(cacheWindow, false), nil,
            "clean trade refresh returns without rebuilding")
        T.equal(ISPNCInventoryWindow.markTradeInventoryDirty(cacheWindow), true,
            "trade inventory invalidation marks the window dirty")
        T.equal(cacheWindow.tradeInventoryDirty, true,
            "trade invalidation keeps the rebuild pending")

        local acceptedWindow = {
            tradeMode = true,
            tradePending = true,
            tradeDraft = { buy = {}, sell = {} },
            tradePlayerRows = {},
            tradeStockRows = {},
            transferEndpoint = {
                setSnapshot = function(self, snapshot) self.snapshot = snapshot end,
            },
            refreshTradeInventory = function(self, force) self.refreshed = force end,
        }
        T.equal(ISPNCInventoryWindow.applyTradeResult(acceptedWindow, {
            accepted = true,
            snapshot = { stockVersion = 8 },
        }), true, "accepted trade remains successful")
        T.equal(acceptedWindow.tradePlayerRowsReconcileRetries, 3,
            "accepted trade schedules bounded inventory reconciliation")

        local layout = PsychopatzCore.UI.Layout
        layout.SetBounds = function() end
        local layoutWindow = {
            width = 600,
            height = 360,
            playerList = {},
            npcList = {},
            titleBarHeight = function() return 20 end,
            resizeWidgetHeight = function() return 12 end,
            layoutCatalogHeaders = function() end,
        }
        ISPNCInventoryWindow.onTradeResponsiveLayout(layoutWindow)
        T.equal(layoutWindow.statusY - layoutWindow.footerY, 38,
            "trade layout reserves a separate status row")
        T.truthy(layoutWindow.statusY < layoutWindow.height,
            "trade status row stays inside the minimum window")

        layout.Ellipsize = function(text) return text end
        PsychopatzCore.UI.Window = { prerender = function() end }
        UIFont = { Small = "small" }
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Inventory/InventoryWindow/_TradePresentation.lua"
        )
        local footerDraws = {}
        local footerWindow = {
            width = 600,
            height = 360,
            playerPaneX = 8,
            npcPaneX = 308,
            paneWidth = 284,
            headingY = 28,
            footerY = 270,
            statusY = 308,
            contentSurfaceOpacity = 1,
            npcDisplayName = "Trader",
            tradeTotals = { buyTotal = 0, sellTotal = 1139, netTotal = -1139 },
            transferEndpoint = {
                snapshot = { budget = 0 },
                weight = function() return 24.8, 33.0 end,
            },
            statusText = "Trade failed: trader budget exhausted",
            tradeStatusKind = "failure",
            applyOpacityStyle = function() end,
            refreshInventory = function() end,
            drawRect = function() end,
            drawText = function(_, text, _, y)
                footerDraws[#footerDraws + 1] = { text = text, y = y }
            end,
            drawTextRight = function(_, text, _, y)
                footerDraws[#footerDraws + 1] = { text = text, y = y }
            end,
        }
        ISPNCInventoryWindow.prerenderTrade(footerWindow)
        local footerText = {}
        for _, draw in ipairs(footerDraws) do
            footerText[#footerText + 1] = tostring(draw.text)
        end
        local footerTextJoined = table.concat(footerText, " | ")
        T.truthy(string.find(footerTextJoined, "PLAYER RECEIVES: $1139", 1, true),
            "footer explains a negative net as money received")
        T.truthy(string.find(footerTextJoined, "BUDGET: $0", 1, true),
            "footer exposes the trader budget")
        T.truthy(string.find(footerTextJoined,
            "Trade failed: trader budget exhausted", 1, true),
            "footer exposes the server rejection")
    end)

    T.test("inventory_transactions", function()
        -- uses shared kernel T
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
        T.addPackagePaths()

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local record = {
            id = "npc-1",
            inventory = {
                revision = 3,
                items = {
                    ["npc-item"] = {
                        id = "npc-item",
                        type = "Base.Axe",
                        stack = 1,
                        cond = 7,
                        itemState = { customName = "Trusted Axe" },
                    },
                },
            },
        }
        local nativeFavorite = false
        local nativeEquipped = false
        local nativeItem = {
            getID = function() return 55 end,
            getFullType = function() return "Base.Bandage" end,
            isFavorite = function() return nativeFavorite end,
            isEquipped = function() return nativeEquipped end,
        }
        local nativeCreated = {
            getContainer = function() return {} end,
        }
        local sent = {}
        local deltaSince
        local fullSyncs = 0
        local addedSpecs
        local removedIDs
        local takenIDs
        local granted
        local actionExecuted
        local equipmentRefreshes = 0
        local canManage = true
        local materializedIDs = {}
        local conflictResult

        sendServerCommand = function(_, module, command, payload)
            sent[#sent + 1] = { module = module, command = command, payload = payload }
        end

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_INVENTORY_RESULT = "InventoryResult",
                INVENTORY_INTERACTION_RADIUS = 3,
                INVENTORY_TRANSFER_MAX_ITEMS = 64,
            },
            Registry = {
                Get = function(id) return id == record.id and record or nil end,
                GetLiveZombie = function()
                    return {
                        getSquare = function() return {} end,
                    }
                end,
            },
            CompanionCommands = {
                CanPlayerCommand = function()
                    return canManage, canManage and "commandable" or "not_owner"
                end,
            },
            Inventory = {
                EnsureRecordInventory = function(target) return target.inventory end,
                AddItems = function(_, specs)
                    addedSpecs = specs
                    record.inventory.revision = record.inventory.revision + 1
                    return true, "added", { "npc-new" }
                end,
                RemoveItems = function(_, itemIDs)
                    removedIDs = itemIDs
                    record.inventory.revision = record.inventory.revision + 1
                    return true, "removed"
                end,
                MaterializeItem = function(_, _, itemID)
                    materializedIDs[#materializedIDs + 1] = itemID
                    return true, "materialized", function() end
                end,
                ApplyDelta = function(_, ops)
                    for _, op in ipairs(ops or {}) do
                        if op.op == "update" and record.inventory.items[op.itemID] then
                            if op.stack ~= nil then
                                record.inventory.items[op.itemID].stack = op.stack
                            end
                        elseif op.op == "remove" then
                            record.inventory.items[op.itemID] = nil
                        end
                    end
                    record.inventory.revision = record.inventory.revision + 1
                    return true, "applied"
                end,
            },
            InventoryActions = {
                Execute = function(actionID)
                    actionExecuted = actionID
                    record.inventory.revision = record.inventory.revision + 1
                    return true, "equipped_primary"
                end,
            },
            Network = {
                SendInventoryDelta = function(_, _, since)
                    deltaSince = since
                    return true
                end,
                SendCharacterPayload = function()
                    fullSyncs = fullSyncs + 1
                end,
            },
            Equipment = {
                Apply = function()
                    equipmentRefreshes = equipmentRefreshes + 1
                    return true
                end,
            },
        }

        package.preload["PNC/00_PNC_Init"] = function() return PNC end
        package.preload["PsychopatzCore/Inventory/PsychopatzItemTransfer"] = function()
            return {
                ResolvePlayerItems = function(_, itemIDs)
                    T.equal(itemIDs[1], "55", "authoritative player ID")
                    return { nativeItem }
                end,
                DescribeItem = function()
                    return {
                        fullType = "Base.Bandage",
                        state = { condition = 4, favorite = true },
                    }
                end,
                TakeFromPlayer = function(_, itemIDs)
                    takenIDs = itemIDs
                    return { nativeItem }
                end,
                GiveToPlayerContainer = function(_, destination, fullType, count, state)
                    granted = {
                        destination = destination,
                        fullType = fullType,
                        count = count,
                        state = state,
                    }
                    return javaList({ nativeCreated })
                end,
                RemoveItem = function() return true end,
                DropToSquare = function() return { {} } end,
            }
        end

        local Service = require "PNC/Server/PNC_ServerInventory"
        local player = {}

        local transferResult
        local ok, reason
        ok, reason, transferResult = Service.Transfer(player, {
            id = record.id,
            direction = "player_to_npc",
            itemIDs = { "55" },
            npcContainer = "root",
            inventoryRevision = 3,
            requestId = "a",
        })
        T.equal(ok, true, "player-to-NPC success")
        T.equal(reason, "transferred_to_npc", "player-to-NPC reason")
        T.equal(transferResult.itemIDs[1], "npc-new",
            "player-to-NPC returns authoritative NPC item ID")
        T.equal(addedSpecs[1].type, "Base.Bandage", "compact item type")
        T.equal(addedSpecs[1].cond, 4, "compact condition")
        T.equal(addedSpecs[1].fav, true, "compact favorite state")
        T.equal(materializedIDs[1], "npc-new", "live NPC receives native projection")
        T.equal(takenIDs[1], "55", "native source removed")
        T.equal(deltaSince, 3, "delta starts at client revision")

        record.inventory.revision = 8
        record.inventory.items["npc-item"].fav = true
        record.inventory.items["npc-item"].wornSlot = "Shirt"
        record.equipment = {
            wornVisuals = {
                Shirt = {
                    fullType = "Base.Axe",
                    baseTexture = 2,
                    textureChoice = 7,
                    decal = "SpiffoLogo",
                    tint = { r = 0.9, g = 0.8, b = 0.1 },
                },
            },
        }
        ok, reason = Service.Transfer(player, {
            id = record.id,
            direction = "npc_to_player",
            itemIDs = { "npc-item" },
            playerContainer = "bag-9",
            inventoryRevision = 8,
            requestId = "b",
        })
        T.equal(ok, true, "NPC-to-player success")
        T.equal(reason, "transferred_to_player", "NPC-to-player reason")
        T.equal(granted.destination, "bag-9", "player bag destination")
        T.equal(granted.fullType, "Base.Axe", "native recreation type")
        T.equal(granted.state.condition, 7, "native recreation condition")
        T.equal(granted.state.customName, "Trusted Axe", "native recreation custom name")
        T.equal(granted.state.favorite, true, "explicit favorite transfer allowed")
        T.equal(granted.state.visualFullType, "Base.Axe",
            "native recreation lost visual item identity")
        T.equal(granted.state.visualTextureChoice, 7,
            "native recreation lost visual texture")
        T.equal(granted.state.visualDecal, "SpiffoLogo",
            "native recreation lost shirt decal")
        T.equal(granted.state.visualTintG, 0.8,
            "native recreation lost visual tint")
        T.equal(removedIDs[1], "npc-item", "compact source removed")
        record.inventory.items["npc-item"].wornSlot = nil

        record.inventory.revision = 10
        record.inventory.items["npc-item"].stack = 5
        record.inventory.items["npc-item"].fav = false
        ok, reason = Service.Transfer(player, {
            id = record.id,
            direction = "npc_to_player",
            itemIDs = { "npc-item" },
            playerContainer = "root",
            quantity = 2,
            inventoryRevision = 10,
            requestId = "partial",
        })
        T.equal(ok, true, "partial NPC stack transfer success")
        T.equal(reason, "transferred_to_player", "partial NPC stack reason")
        T.equal(granted.count, 2, "partial native quantity")
        T.equal(record.inventory.items["npc-item"].stack, 3,
            "partial compact stack remainder")

        record.inventory.revision = 11
        record.inventory.items["npc-item"].interactionLocked = true
        record.inventory.items["npc-item"].interactionLockReason = "quest_item"
        ok, reason = Service.Transfer(player, {
            id = record.id,
            direction = "npc_to_player",
            itemIDs = { "npc-item" },
            playerContainer = "root",
            quantity = 1,
            inventoryRevision = 11,
        })
        T.equal(ok, false, "off-limits NPC transfer rejected")
        T.equal(reason, "item_off_limits", "off-limits transfer reason")
        ok, reason = Service.Action(player, {
            id = record.id,
            actionID = "drop",
            itemID = "npc-item",
            inventoryRevision = 11,
        })
        T.equal(ok, false, "off-limits NPC action rejected")
        T.equal(reason, "item_off_limits", "off-limits action reason")
        ok, reason = Service.Transfer(player, {
            id = record.id,
            direction = "npc_to_player",
            itemIDs = { "npc-item" },
            playerContainer = "root",
            inventoryRevision = 11,
            bulk = true,
        })
        T.equal(ok, false, "off-limits NPC bulk transfer skipped")
        T.equal(reason, "no_transferable_items", "off-limits NPC bulk reason")
        record.inventory.items["npc-item"].interactionLocked = false
        record.inventory.items["npc-item"].interactionLockReason = nil

        record.inventory.revision = 12
        ok, reason = Service.Action(player, {
            id = record.id,
            actionID = "equip_primary",
            itemID = "npc-item",
            inventoryRevision = 12,
            requestId = "c",
        })
        T.equal(ok, true, "item action success")
        T.equal(reason, "equipped_primary", "item action reason")
        T.equal(actionExecuted, "equip_primary", "modular action routed")
        T.equal(equipmentRefreshes > 0, true, "live equipment refreshed")

        record.inventory.revision = 20
        ok, reason, conflictResult = Service.Transfer(player, {
            id = record.id,
            direction = "npc_to_player",
            itemIDs = { "npc-item" },
            inventoryRevision = 19,
        })
        T.equal(ok, false, "revision conflict rejected")
        T.equal(reason, "revision_conflict", "revision conflict reason")
        T.equal(fullSyncs, 1, "conflict sends full payload")
        T.equal(conflictResult.expectedInventoryRevision, 19,
            "conflict reports client revision")
        T.equal(conflictResult.currentInventoryRevision, 20,
            "conflict reports server revision")

        canManage = true
        nativeFavorite = true
        record.inventory.revision = 30
        ok, reason = Service.Transfer(player, {
            id = record.id,
            direction = "player_to_npc",
            itemIDs = { "55" },
            npcContainer = "root",
            inventoryRevision = 30,
            bulk = true,
        })
        T.equal(ok, false, "favorite player bulk transfer skipped")
        T.equal(reason, "no_transferable_items", "favorite player bulk reason")

        nativeFavorite = false
        nativeEquipped = false
        player.getWornItems = function()
            return javaList({
                { getItem = function() return nativeItem end },
            })
        end
        record.inventory.revision = 30
        ok, reason = Service.Transfer(player, {
            id = record.id,
            direction = "player_to_npc",
            itemIDs = { "55" },
            npcContainer = "root",
            inventoryRevision = 30,
            bulk = true,
        })
        T.equal(ok, false, "worn player bulk transfer skipped")
        T.equal(reason, "no_transferable_items", "worn player bulk reason")
        player.getWornItems = nil

        record.inventory.revision = 31
        record.inventory.items["npc-item"].fav = false
        record.inventory.items["npc-item"].equipSlot = "primary"
        ok, reason = Service.Transfer(player, {
            id = record.id,
            direction = "npc_to_player",
            itemIDs = { "npc-item" },
            playerContainer = "root",
            inventoryRevision = 31,
            bulk = true,
        })
        T.equal(ok, false, "equipped NPC bulk transfer skipped")
        T.equal(reason, "no_transferable_items", "equipped NPC bulk reason")

        canManage = false
        isServer = function() return true end
        player.getAccessLevel = function() return "admin" end
        record.inventory.revision = 40
        ok, reason = Service.Action(player, {
            id = record.id,
            actionID = "equip_primary",
            itemID = "npc-item",
            inventoryRevision = 40,
        })
        T.equal(ok, true, "admin debug inventory edit rejected")
        T.equal(reason, "equipped_primary", "admin debug inventory action reason")

        player.getAccessLevel = function() return "" end
        ok, reason = Service.Action(player, {
            id = record.id,
            actionID = "equip_primary",
            itemID = "npc-item",
            inventoryRevision = record.inventory.revision,
        })
        T.equal(ok, false, "non-owner rejected")
        T.equal(reason, "not_owner", "non-owner reason")
    end)

    T.test("inventory_transfer_rollback", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local record = {
            id = "npc-rollback",
            inventory = {
                revision = 4,
                items = {},
                containers = { root = { items = {} } },
            },
            runtime = {},
        }
        local nativePlayerItem = {
            getID = function() return 55 end,
            getFullType = function() return "Base.Bandage" end,
            isFavorite = function() return false end,
            isEquipped = function() return false end,
        }
        local describedType = "Base.Bandage"
        local nativeCreatedItem = {}
        local failCompactRemove = false
        local addedItemIDs = {}
        local removedItemIDs = {}
        local sourceRemovalCalls = 0
        local nativeRollbackCalls = 0
        local deltaSyncs = 0

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_INVENTORY_RESULT = "InventoryResult",
                INVENTORY_INTERACTION_RADIUS = 3,
                INVENTORY_TRANSFER_MAX_ITEMS = 64,
                INVENTORY_TRANSFER_MAX_QUANTITY = 1024,
                TACTICAL_CLASS_HOSTILE = "hostile",
            },
            Core = { LogWarn = function() end },
            Registry = {
                Get = function(id) return id == record.id and record or nil end,
                GetLiveZombie = function() return nil end,
            },
            CompanionCommands = {
                CanPlayerCommand = function() return true, "commandable" end,
            },
            Inventory = {
                EnsureRecordInventory = function(target) return target.inventory end,
                AddItems = function(_, specs)
                    local item = specs[1]
                    item.id = "npc-added"
                    record.inventory.items[item.id] = item
                    record.inventory.containers.root.items[1] = item.id
                    record.inventory.revision = record.inventory.revision + 1
                    addedItemIDs[1] = item.id
                    return true, "added", { item.id }
                end,
                RemoveItems = function(_, itemIDs)
                    if failCompactRemove then return false, "remove_failed" end
                    removedItemIDs = itemIDs
                    for _, itemID in ipairs(itemIDs) do
                        record.inventory.items[itemID] = nil
                        for index = #record.inventory.containers.root.items, 1, -1 do
                            if record.inventory.containers.root.items[index] == itemID then
                                table.remove(record.inventory.containers.root.items, index)
                            end
                        end
                    end
                    record.inventory.revision = record.inventory.revision + 1
                    return true, "removed"
                end,
            },
            Network = {
                SendInventoryDelta = function() deltaSyncs = deltaSyncs + 1 end,
                SendCharacterPayload = function() end,
            },
        }

        PsychopatzCore = {
            Debug = { CanUse = function() return false end },
            RuntimeRole = { AllowsServerCode = function() return true end },
        }
        sendServerCommand = function() end

        package.preload["PNC/00_PNC_Init"] = function() return PNC end
        package.preload["PsychopatzCore/Inventory/PsychopatzItemTransfer"] = function()
            return {
                ResolvePlayerItems = function() return { nativePlayerItem } end,
                DescribeItem = function()
                    return {
                        fullType = describedType,
                        state = { condition = 8 },
                    }
                end,
                TakeFromPlayer = function()
                    sourceRemovalCalls = sourceRemovalCalls + 1
                    return false, "source_remove_failed"
                end,
                GiveToPlayerContainer = function()
                    return javaList({ nativeCreatedItem })
                end,
                RemoveItem = function(item)
                    T.equal(item, nativeCreatedItem, "rollback removes created native item")
                    nativeRollbackCalls = nativeRollbackCalls + 1
                    return true
                end,
            }
        end

        local Service = require "PNC/Server/PNC_ServerInventory"
        local player = {}

        local ok, reason = Service.Transfer(player, {
            id = record.id,
            direction = "player_to_npc",
            itemIDs = { "55" },
            npcContainer = "root",
            inventoryRevision = 4,
            requestId = "source-removal-failure",
        })
        T.equal(ok, false, "player source-removal failure rejects transfer")
        T.equal(reason, "source_remove_failed", "player source-removal failure reason")
        T.equal(sourceRemovalCalls, 1, "player source removal was attempted")
        T.equal(addedItemIDs[1], "npc-added", "compact item was created before failure")
        T.equal(removedItemIDs[1], "npc-added", "rollback removes the added item ID")
        T.equal(record.inventory.items["npc-added"], nil,
            "compact item was removed by rollback")
        T.equal(#record.inventory.containers.root.items, 0,
            "container membership was restored after rollback")

        record.inventory.revision = 9
        record.inventory.items["npc-existing"] = {
            id = "npc-existing",
            type = "Base.Axe",
            stack = 1,
            container = "root",
        }
        record.inventory.containers.root.items[1] = "npc-existing"
        failCompactRemove = true
        ok, reason = Service.Transfer(player, {
            id = record.id,
            direction = "npc_to_player",
            itemIDs = { "npc-existing" },
            playerContainer = "root",
            inventoryRevision = 9,
            requestId = "compact-removal-failure",
        })
        T.equal(ok, false, "compact-removal failure rejects transfer")
        T.equal(reason, "remove_failed", "compact-removal failure reason")
        T.equal(nativeRollbackCalls, 1, "created native item was rolled back")
        T.equal(record.inventory.items["npc-existing"] ~= nil, true,
            "compact source remains after failed removal")
        T.equal(record.inventory.containers.root.items[1], "npc-existing",
            "compact source membership remains after failed removal")
        T.equal(deltaSyncs, 0, "failed transfers do not publish inventory deltas")

        describedType = "Base.IDcard"
        local sourceRemovalBeforeIdentity = sourceRemovalCalls
        ok, reason = Service.Transfer(player, {
            id = record.id,
            direction = "player_to_npc",
            itemIDs = { "55" },
            npcContainer = "root",
            inventoryRevision = 9,
            requestId = "identity-card-rejected",
        })
        T.equal(ok, false, "player identity cards are rejected server-side")
        T.equal(reason, "identity_card_protected",
            "player identity card rejection reason")
        T.equal(sourceRemovalCalls, sourceRemovalBeforeIdentity,
            "rejected identity cards never remove the player source item")

        record.inventory.items["npc-dogtag"] = {
            id = "npc-dogtag",
            type = "Base.Necklace_DogTag",
            templateKey = "tmpl:faction_dogtag:0",
            interactionLocked = true,
            interactionLockReason = "faction_dogtag",
            container = "root",
        }
        record.inventory.containers.root.items[1] = "npc-dogtag"
        ok, reason = Service.Transfer(player, {
            id = record.id,
            direction = "npc_to_player",
            itemIDs = { "npc-dogtag" },
            playerContainer = "root",
            inventoryRevision = 9,
            requestId = "identity-dogtag-rejected",
        })
        T.equal(ok, false, "NPC identity dogtags are rejected server-side")
        T.equal(reason, "faction_dogtag_protected",
            "NPC dogtag rejection reason")
        T.truthy(record.inventory.items["npc-dogtag"],
            "rejected NPC dogtags remain in the authoritative inventory")
    end)
end)

return T.finish("inventory_equipment.inventory_equipment_alpha")
