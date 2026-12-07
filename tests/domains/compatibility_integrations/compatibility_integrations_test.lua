-- Consolidated ProjectHoomans domain test suite: compatibility_integrations/compatibility_integrations (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("compatibility_integrations.compatibility_integrations", function()
    T.test("bandits_damage_command", function()
        -- uses shared kernel T
        local FILE = T.path(
            "ProjectHoomans",
            "server",
            "PNC/Networking/Handlers/PNC_ServerBanditsDamageCommandHandler.lua"
        )

        local applied
        local liveBody = {
            isAlive = function() return true end,
            getModData = function()
                return {
                    PNC_Owner = "ProjectHoomans",
                    PNC_UUID = "npc-1",
                }
            end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }
        local bandit = {
            x = 11,
            getX = function(self) return self.x end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getPersistentOutfitID = function() return 7 end,
        }
        local player = {
            getX = function() return 10 end,
            getY = function() return 10 end,
        }

        PNC = {
            Const = {
                CMD_BANDITS_INCOMING_DAMAGE = "BanditsIncomingDamage",
            },
            ServerCommandRouter = {
                Handlers = {},
                Register = function(command, handler)
                    PNC.ServerCommandRouter.Handlers[command] = handler
                    return true
                end,
            },
            Registry = {
                GetLiveZombie = function(id)
                    return id == "npc-1" and liveBody or nil
                end,
            },
            Compatibility = {
                ActorOwnership = {
                    IsHoomansOwned = function(body) return body == liveBody end,
                },
                Bandits = {
                    Internal = {
                        GetBody = function(id)
                            return id == "bandit-1" and bandit or nil
                        end,
                    },
                    IncomingBridge = {
                        ApplyAuthoritativeHit = function(
                                attacker, item, target, amount, metadata)
                            applied = {
                                attacker = attacker,
                                item = item,
                                target = target,
                                amount = amount,
                                metadata = metadata,
                            }
                            return true, "applied"
                        end,
                    },
                },
            },
        }

        T.load(FILE)
        local handler = PNC.ServerCommandRouter.Handlers.BanditsIncomingDamage
        T.truthy(handler, "Bandits damage command was not registered")

        handler(player, {
            npcID = "npc-1",
            attackerID = "bandit-1",
            attackerGeneration = 7,
            amount = 14,
            attackType = "ranged",
            attackKind = "bandits_firearm",
            woundType = "bullet",
            weaponFullType = "Base.Pistol",
            attackerX = 11,
            attackerY = 10,
            attackerZ = 0,
        })

        T.truthy(applied, "valid Bandits damage request was not applied")
        T.equal(applied.amount, 14,
            "Bandits server handler changed the bounded damage amount")
        T.equal(applied.metadata.attackType, "ranged",
            "Bandits server handler lost the attack type")
        T.equal(applied.metadata.weaponFullType, "Base.Pistol",
            "Bandits server handler lost weapon identity")
        T.equal(applied.metadata.attackerX, 11,
            "Bandits server handler did not use the resolved attacker position")

        applied = nil
        bandit.x = 100
        handler(player, {
            npcID = "npc-1",
            attackerID = "bandit-1",
            attackerGeneration = 7,
            amount = 14,
            attackerX = 100,
            attackerY = 100,
            attackerZ = 0,
        })
        T.falsy(applied, "out-of-range Bandits damage was accepted")
    end)

    T.test("bandits_incoming_bridge", function()
        -- uses shared kernel T
        local BRIDGE_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/Bandits/PNC_Bandits_IncomingBridge.lua"
        )
        local CONTEXT_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/Bandits/PNC_Bandits_IncomingContext.lua"
        )
        local DAMAGE_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/Bandits/PNC_Bandits_IncomingDamage.lua"
        )
        local HOOK_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/Bandits/PNC_Bandits_RuntimeHook.lua"
        )

        local captured
        local nativeCalls = 0
        local sent
        local flavorCalls = 0
        local target = {
            getModData = function()
                return {
                    PNC_Owner = "ProjectHoomans",
                    PNC_UUID = "npc-1",
                }
            end,
            isAlive = function() return true end,
            isDead = function() return false end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            setAttackedBy = function() end,
        }
        local shooter = {
            id = "bandit-1",
            getX = function() return 11 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getPersistentOutfitID = function() return 7 end,
        }
        local weapon = {
            isRanged = function() return true end,
            getFullType = function() return "Base.Pistol" end,
            getMaxDamage = function() return 9 end,
        }
        local foreign = {
            getModData = function() return {} end,
        }

        PNC = {
            Core = {
                IsAuthority = function() return true end,
            },
            Const = {
                MODULE = "PNC",
                CMD_BANDITS_INCOMING_DAMAGE = "BanditsIncomingDamage",
            },
            Registry = {
                Get = function(id)
                    return id == "npc-1" and {
                        id = "npc-1",
                        alive = true,
                        recruited = true,
                    } or nil
                end,
            },
            Compatibility = {
                DamageContext = T.load(T.path(
                    "ProjectHoomans",
                    "shared",
                    "PNC/Core/Compatibility/PNC_Compatibility_DamageContext.lua"
                )),
                ActorOwnership = {
                    IsHoomansOwned = function(body) return body == target end,
                },
                IncomingDamage = {
                    Apply = function(context)
                        captured = context
                        return true, { outcome = "wounded" }
                    end,
                },
                Bandits = {
                    Internal = {
                        ActorID = function(body) return body and body.id end,
                    },
                    Relationships = {
                        CanBanditAttackHooman = function()
                            return true, "bandit_hostile"
                        end,
                    },
                    SpeechBridge = {
                        Say = function()
                            flavorCalls = flavorCalls + 1
                            return true
                        end,
                    },
                },
            },
        }

        BanditUtils = {
            GetCharacterID = function(body) return body and body.id end,
            Hit = function()
                nativeCalls = nativeCalls + 1
                return "native"
            end,
        }

        T.load(BRIDGE_FILE)
        T.load(CONTEXT_FILE)
        T.load(DAMAGE_FILE)
        T.load(HOOK_FILE)
        T.truthy(PNC.Compatibility.Bandits.IncomingBridge,
            "Bandits inbound bridge did not initialize")

        local landed = BanditUtils.Hit(shooter, weapon, target, 1)
        T.truthy(landed, "Bandits managed-body hit was not handled")
        T.equal(nativeCalls, 0,
            "Bandits bridge fell through to native damage for a Hoomans body")
        T.equal(captured.attackType, "ranged",
            "Bandits firearm hit lost its ranged classification")
        T.equal(captured.attackKind, "bandits_firearm",
            "Bandits firearm hit lost its provider kind")
        T.equal(captured.woundType, "bullet",
            "Bandits firearm hit was not routed as a bullet wound")
        T.equal(captured.weaponFullType, "Base.Pistol",
            "Bandits weapon identity was not forwarded")
        T.equal(captured.attackerID, "bandit-1",
            "Bandits attacker identity was not forwarded")
        T.equal(flavorCalls, 1,
            "Bandits presentation hook was not called after routed damage")

        local nativeResult = BanditUtils.Hit(shooter, weapon, foreign, 1)
        T.equal(nativeResult, "native",
            "unmanaged Bandits targets changed the native hit lane")
        T.equal(nativeCalls, 1,
            "unmanaged Bandits target did not reach the native hit function")

        PNC.Core.IsAuthority = function() return false end
        isClient = function() return true end
        getPlayer = function() return { id = "player-1" } end
        sendClientCommand = function(player, module, command, args)
            sent = {
                player = player,
                module = module,
                command = command,
                args = args,
            }
        end

        local requested = BanditUtils.Hit(shooter, weapon, target, 1)
        T.truthy(requested, "Bandits client hit was not converted to a request")
        T.truthy(sent, "Bandits client hit did not submit an authority request")
        T.equal(sent.command, "BanditsIncomingDamage",
            "Bandits client request used the wrong command")
        T.equal(sent.args.attackType, "ranged",
            "Bandits client request lost its attack type")
        T.equal(sent.args.weaponFullType, "Base.Pistol",
            "Bandits client request lost weapon identity")
        T.equal(nativeCalls, 1,
            "Bandits client bridge called native damage")
    end)

    T.test("compatibility_adapter", function()
        -- uses shared kernel T
        local API_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/PNC_Compatibility_API.lua"
        )
        local REF_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/PNC_Compatibility_ActorRef.lua"
        )
        local OWNERSHIP_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/PNC_ActorOwnership.lua"
        )
        local TARGETING_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/PNC_Compatibility_Targeting.lua"
        )
        local BANDITS_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/Bandits/PNC_Bandits_Adapter.lua"
        )
        local ACTOR_SEARCH_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Perception/PNC_Perception/ActorSearch.lua"
        )

        local managed = {}
        local bodies = {}

        PNC = {
            Core = {
                IsManagedNPCBody = function(body)
                    return managed[body] == true
                end,
                Now = function() return 42 end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = (x1 or 0) - (x2 or 0)
                    local dy = (y1 or 0) - (y2 or 0)
                    return dx * dx + dy * dy
                end,
            },
            Const = { ZOMBIE_TARGET_RADIUS = 10 },
            SpatialIndex = {
                QueryNPCs = function() return {} end,
            },
            Identity = {
                Verifier = {
                    IsPlayerFaction = function(record)
                        return record and record.playerFaction == true
                    end,
                },
            },
            Perception = {
                Internal = {},
                CanSeeWorldObject = function()
                    return true, "open"
                end,
            },
        }

        local function body(id, brain)
            local value = {
                id = id,
                brain = brain,
                alive = true,
                health = 100,
                x = id,
                y = 0,
                z = 0,
            }
            value.getModData = function() return {} end
            value.getVariableBoolean = function(_, name)
                return name == "Bandit"
            end
            value.getX = function(self) return self.x end
            value.getY = function(self) return self.y end
            value.getZ = function(self) return self.z end
            value.isAlive = function(self) return self.alive end
            value.getHealth = function(self) return self.health end
            value.setHealth = function(self, health) self.health = health end
            value.getPersistentOutfitID = function(self) return self.id end
            bodies[id] = value
            return value
        end

        BanditBrain = {
            Get = function(value) return value and value.brain end,
        }
        BanditUtils = {
            GetCharacterID = function(value) return value and value.id end,
        }
        BanditZombie = {
            Cache = bodies,
            CacheLightB = {},
            GetAllB = function() return BanditZombie.CacheLightB end,
            GetInstanceById = function(id)
                return BanditZombie.Cache[id] or BanditZombie.Cache[tonumber(id)]
            end,
        }

        local hostile = body(3, { hostile = true })
        BanditZombie.CacheLightB[3] = {
            id = 3,
            x = 3,
            y = 0,
            z = 0,
        }

        T.load(API_FILE)
        T.load(REF_FILE)
        T.load(OWNERSHIP_FILE)
        T.load(BANDITS_FILE)
        T.load(TARGETING_FILE)
        PNC.Perception.Internal.PickNearest = function(first, second)
            return first or second
        end
        T.load(ACTOR_SEARCH_FILE)

        local spokenPhrase
        Bandit = {
            SoundTab = { HOOMANS_HIT = {} },
            Say = function(_, phrase)
                spokenPhrase = phrase
            end,
        }

        local adapter = PNC.Compatibility.API.GetAdapter("Bandits")
        T.truthy(adapter, "Bandits adapter was not registered")
        T.truthy(PNC.Compatibility.API.HasCapability("Bandits", "targeting"),
            "Bandits targeting capability was not registered")
        T.truthy(PNC.Compatibility.API.HasCapability("Bandits", "damage"),
            "Bandits damage capability was not registered")

        local source = {
            id = "hooman-1",
            x = 0,
            y = 0,
            z = 0,
            recruited = true,
        }
        local target = PNC.Compatibility.API.GetActorRef("Bandits", hostile)
        T.equal(target.provider, "Bandits", "foreign provider was not normalized")
        T.equal(target.actorId, "3", "foreign stable ID was not normalized")

        local allowed, reason = PNC.Compatibility.API.CanAttack(
            source,
            target,
            { source = source }
        )
        T.truthy(allowed, "hostile Bandit was not attackable")
        T.equal(reason, "bandit_hostile", "wrong hostile relationship reason")

        local nearest = PNC.Compatibility.Targeting.FindNearestEnemy(source, 10)
        T.truthy(nearest, "foreign target was not discovered")
        T.equal(nearest.kind, "foreign_npc", "foreign target kind was not preserved")
        T.equal(nearest.actorId, "3", "foreign target ID was lost during discovery")
        T.near(nearest.distSq, 9, 0.0001, "foreign target distance was wrong")

        local npcLaneNearest = PNC.Perception.FindNearestEnemyNPC(source, 10)
        T.truthy(npcLaneNearest,
            "NPC perception lane did not merge foreign targets")
        T.equal(npcLaneNearest.kind, "foreign_npc",
            "NPC perception lane returned the wrong foreign target kind")

        local applied, applyReason = PNC.Compatibility.API.ApplyDamage(target, {
            attackerBody = source,
            hit = { amount = 8 },
        })
        T.truthy(applied, "foreign damage bridge rejected a valid Bandit")
        T.equal(applyReason, "hit_bandit_health_fallback",
            "foreign damage bridge returned the wrong result")
        T.equal(hostile.health, 92, "foreign damage bridge did not apply damage")

        local handled = PNC.Compatibility.API.EmitEvent(
            "foreign_damage_applied",
            { target = target }
        )
        T.equal(handled, 1, "foreign combat event was not routed to Bandits")
        T.equal(spokenPhrase, "HOOMANS_HIT",
            "Bandits native flavor bridge received the wrong phrase")

        hostile.brain.hostile = false
        hostile.brain.hostileP = true
        source.recruited = false
        source.ownerOnlineID = nil
        source.playerFaction = false
        source.alive = true
        T.truthy(PNC.Compatibility.API.CanAttack(source, target, {}),
            "hostile-player Bandit did not attack a live Hooman variant")

        source.alive = false
        T.falsy(PNC.Compatibility.API.CanAttack(source, target, {}),
            "hostile-player Bandit attacked a dead Hooman")
    end)

    T.test("compatibility_damage_context", function()
        -- uses shared kernel T
        local FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/PNC_Compatibility_DamageContext.lua"
        )

        PNC = { Compatibility = {} }
        local context = T.load(FILE)

        local firearm = {
            isRanged = function() return true end,
            getFullType = function() return "Base.Pistol" end,
        }

        local normalized = context.Normalize({
            amount = "12.5",
            attackKind = "provider_firearm_hit",
            weaponItem = firearm,
        })

        T.equal(normalized.contractVersion, 1,
            "damage context did not declare its contract version")
        T.equal(normalized.amount, 12.5,
            "damage context did not normalize numeric damage")
        T.equal(normalized.attackType, "ranged",
            "firearm context did not become a ranged attack")
        T.equal(normalized.damageClass, "firearm",
            "firearm context did not preserve its damage class")
        T.equal(normalized.weaponFullType, "Base.Pistol",
            "weapon full type was not captured")
        T.truthy(context.IsRanged(nil, "Base.Pistol", nil, nil),
            "firearm full type was not recognized without a runtime item")

        local melee = context.Normalize({
            amount = 4,
            attackKind = "provider_melee_hit",
        })
        T.equal(melee.attackType, "melee",
            "melee provider context did not get a stable attack type")
        T.equal(melee.damageClass, "melee",
            "melee provider context did not get a stable damage class")

        local explosion = context.Normalize({
            amount = 4,
            damageClass = "explosion",
            woundType = "burn",
        })
        T.equal(explosion.woundType, "burn",
            "burn wound type was not preserved")

        local fireAlias = context.Normalize({
            amount = 4,
            damageClass = "explosion",
            woundType = "fire",
        })
        T.equal(fireAlias.woundType, "burn",
            "fire wound alias did not normalize to burn")
    end)

    T.test("compatibility_incoming_damage", function()
        -- uses shared kernel T
        local OWNERSHIP_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/PNC_ActorOwnership.lua"
        )
        local INCOMING_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/PNC_Compatibility_IncomingDamage.lua"
        )

        local record = {
            id = "hooman-1",
            alive = true,
            x = 10,
            y = 20,
            z = 0,
        }
        local appliedEvent
        local managedBody = {
            getModData = function()
                return {
                    PNC_Owner = "ProjectHoomans",
                    PNC_UUID = "hooman-1",
                }
            end,
            isDead = function() return false end,
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
        }
        local foreignBody = {
            getModData = function() return {} end,
            isDead = function() return false end,
        }
        local attacker = {
            getX = function() return 12 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
        }

        PNC = {
            Core = {
                IsManagedNPCBody = function(body)
                    return body == managedBody
                end,
            },
            Registry = {
                Get = function(id)
                    return id == "hooman-1" and record or nil
                end,
            },
            NPCWounds = {
                ApplyCombatDamage = function(_, body, event)
                    appliedEvent = {
                        body = body,
                        event = event,
                    }
                    return true, {
                        outcome = "wounded",
                        damage = event.amount,
                    }
                end,
            },
        }

        T.load(OWNERSHIP_FILE)
        local incoming = T.load(INCOMING_FILE)

        local applied, result = incoming.Apply({
            target = managedBody,
            attacker = attacker,
            amount = 12,
            type = "bandit_melee",
            woundType = "laceration",
            attackerKind = "foreign_npc",
            attackerProvider = "Bandits",
            attackerID = "bandit-7",
        })

        T.truthy(applied, "generic inbound damage bridge rejected a valid hit")
        T.equal(result.outcome, "wounded", "generic inbound damage returned wrong result")
        T.equal(appliedEvent.body, managedBody, "wound pipeline received wrong body")
        T.equal(appliedEvent.event.amount, 12, "damage amount was not forwarded")
        T.equal(appliedEvent.event.attackerKind, "foreign_npc",
            "foreign attacker kind was not forwarded")
        T.equal(appliedEvent.event.attackerProvider, "Bandits",
            "foreign provider was not forwarded")
        T.equal(appliedEvent.event.attackerID, "bandit-7",
            "foreign attacker ID was not forwarded")
        T.equal(appliedEvent.event.x, 12, "attacker X coordinate was not forwarded")

        local rejected, reason = incoming.Apply({
            target = foreignBody,
            attacker = attacker,
            amount = 12,
        })
        T.falsy(rejected, "inbound bridge accepted a non-Hoomans body")
        T.equal(reason, "incoming_target_not_hoomans_owned",
            "inbound bridge returned the wrong ownership rejection")

        PNC.Core.IsAuthority = function() return false end
        local clientRejected, clientReason = incoming.Apply({
            target = managedBody,
            attacker = attacker,
            amount = 12,
        })
        T.falsy(clientRejected,
            "inbound bridge mutated a managed body on a multiplayer client")
        T.equal(clientReason, "incoming_damage_not_authority",
            "inbound bridge returned the wrong client authority rejection")
    end)

    T.test("compatibility_necroa_damage_command", function()
        -- uses shared kernel T
        local HANDLER_FILE = T.path(
            "ProjectHoomans",
            "server",
            "PNC/Networking/Handlers/PNC_ServerNecroaDamageCommandHandler.lua"
        )

        local applied
        local liveBody = {
            getModData = function()
                return {
                    PNC_Owner = "ProjectHoomans",
                    PNC_UUID = "npc-1",
                }
            end,
            isAlive = function() return true end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }

        local player = {
            getX = function() return 10 end,
            getY = function() return 10 end,
        }

        PNC = {
            Const = {
                CMD_NECROA_INCOMING_DAMAGE = "NecroaIncomingDamage",
            },
            ServerCommandRouter = {
                Handlers = {},
                Register = function(command, handler)
                    PNC.ServerCommandRouter.Handlers[command] = handler
                    return true
                end,
            },
            Registry = {
                GetLiveZombie = function(id)
                    return id == "npc-1" and liveBody or nil
                end,
            },
            Compatibility = {
                ActorOwnership = {
                    IsHoomansOwned = function(body)
                        return body == liveBody
                    end,
                },
                IncomingDamage = {
                    Apply = function(context)
                        applied = context
                        return true, { outcome = "wounded" }
                    end,
                },
            },
        }

        T.load(HANDLER_FILE)

        local handler = PNC.ServerCommandRouter.Handlers.NecroaIncomingDamage
        T.truthy(handler, "Necroa damage command was not registered")

        handler(player, {
            npcID = "npc-1",
            amount = 12,
            type = "necroa_explosion",
            attackerX = 11,
            attackerY = 10,
            attackerZ = 0,
        })

        T.truthy(applied, "valid Necroa damage request was not applied")
        T.equal(applied.amount, 12, "Necroa damage amount was not preserved")
        T.equal(applied.attackerProvider, "Necroa",
            "Necroa provider was not preserved")
        T.equal(applied.attackerX, 11,
            "Necroa attacker position was not preserved")

        applied = nil
        handler(player, {
            npcID = "npc-1",
            amount = 12,
            attackerX = 100,
            attackerY = 100,
            attackerZ = 0,
        })
        T.falsy(applied, "out-of-range Necroa damage was accepted")
    end)

    T.test("compatibility_necroa_mask", function()
        -- uses shared kernel T
        local API_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/PNC_Compatibility_API.lua"
        )
        local MASK_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/Necroa/PNC_Necroa_Mask.lua"
        )
        local POLICY_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/Necroa/PNC_Necroa_Policy.lua"
        )
        local ADAPTER_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/Necroa/PNC_Necroa_Adapter.lua"
        )

        getActivatedMods = function()
            return {
                contains = function(_, value) return value == "Necroa" end,
            }
        end

        PNC = {
            Core = {},
            Compatibility = {},
            Equipment = {
                EnsureRecordEquipment = function(record)
                    record.equipment = record.equipment or { worn = {} }
                    record.equipment.worn = record.equipment.worn or {}
                    return record.equipment
                end,
                SetWorn = function(record, slot, fullType)
                    record.equipment.worn[slot] = fullType
                    return true
                end,
            },
            Inventory = {
                SyncFromEquipment = function(record)
                    record.runtimeSynced = true
                    return true
                end,
            },
        }

        T.load(API_FILE)
        local mask = T.load(MASK_FILE)
        local policy = T.load(POLICY_FILE)
        T.load(ADAPTER_FILE)

        T.truthy(policy.IsActive(), "Necroa activation was not detected")
        T.truthy(mask.IsMaskItem("Base.Hat_SurgicalMask"),
            "surgical mask was not recognized")
        T.truthy(mask.IsMaskItem("Base.Hat_GasMask"),
            "gas mask was not recognized")
        T.falsy(mask.IsMaskItem("Base.Tshirt"),
            "ordinary clothing was misidentified as a mask")

        local wornItem = {
            getFullType = function() return "Base.Hat_SurgicalMask" end,
        }
        local wornItems = {
            size = function() return 1 end,
            get = function(_, index) return index == 0 and wornItem or nil end,
        }
        local body = {
            getWornItems = function() return wornItems end,
            getWornItem = function() error("invalid string body-location overload") end,
        }
        T.truthy(mask.HasMask(body),
            "live mask detection did not use the safe worn-items collection")
        T.truthy(mask.HasRecordMask({
            equipment = { worn = { Mask = "Base.Hat_SurgicalMask" } },
        }), "logical equipment mask was not recognized")

        local record = { equipment = { worn = {} } }
        local emitted = PNC.Compatibility.API.EmitEvent("npc_spawn", {
            record = record,
        })
        T.equal(emitted, 1, "Necroa spawn adapter did not handle the spawn event")
        T.equal(record.equipment.worn.Mask, "Base.Hat_SurgicalMask",
            "Necroa did not equip the default surgical mask")
        T.truthy(record.runtimeSynced,
            "default mask was not synchronized into the logical inventory")
    end)

    T.test("compatibility_necroa", function()
        -- uses shared kernel T
        local OWNERSHIP_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/PNC_ActorOwnership.lua"
        )
        local POLICY_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/Necroa/PNC_Necroa_Policy.lua"
        )

        local managed = {}

        PNC = {
            Core = {
                IsManagedNPCBody = function(body)
                    return managed[body] == true
                end,
            },
        }

        local liveBody = {
            getModData = function()
                return {
                    PNC_Owner = "ProjectHoomans",
                    PNC_UUID = "npc-1",
                }
            end,
        }
        managed[liveBody] = true

        local corpse = {
            getModData = function()
                return {
                    PNC_DeathMarkerID = "npc-1",
                    PNC_CorpseToken = "corpse-1",
                }
            end,
        }

        local ordinaryZombie = {
            getModData = function() return {} end,
        }

        T.load(OWNERSHIP_FILE)
        local policy = T.load(POLICY_FILE)

        T.truthy(policy.IsHoomansOwned(liveBody),
            "Necroa policy did not recognize a live Hoomans body")
        T.truthy(policy.IsHoomansCorpse(corpse),
            "Necroa policy did not recognize a Hoomans corpse")
        T.falsy(policy.IsHoomansManagedObject(ordinaryZombie),
            "Necroa policy misidentified an ordinary zombie")

        T.truthy(policy.ShouldSkipFeature(liveBody, "speech"),
            "Necroa speech was not excluded for Hoomans")
        T.truthy(policy.ShouldSkipFeature(liveBody, "contact_infection"),
            "Necroa contact infection was not excluded for Hoomans")
        T.truthy(policy.ShouldSkipFeature(corpse, "corpse_reanimation"),
            "Necroa corpse reanimation was not excluded for Hoomans")
        T.truthy(policy.ShouldSkipFeature(corpse, "corpse_infection"),
            "Necroa corpse infection was not excluded for Hoomans")
        T.falsy(policy.ShouldSkipFeature(liveBody, "explosion_aoe"),
            "Necroa explosion was incorrectly discarded instead of routed")
        T.truthy(policy.ShouldRouteIncomingDamage(liveBody),
            "Necroa damage was not routed to Hoomans")
        T.falsy(policy.CanNecroaInfect(liveBody),
            "Necroa infection was allowed for a Hoomans body")
        T.truthy(policy.CanNecroaInfect(ordinaryZombie),
            "ordinary zombie infection policy was changed")
    end)

    T.test("compatibility_shape", function()
        -- Shape contract for every third-party compatibility provider.
        --
        -- This is a source-level guard, not a runtime test: it keeps the provider
        -- module shape described in PNC_Compatibility_API.lua from drifting as new
        -- integrations are added. It deliberately reads the files instead of loading
        -- them, so it needs no game or provider stubs.
        -- uses shared kernel T
        local MODS = "PNC/Core/Compatibility/Mods/"
        local MAX_HUB_LINES = 120

        -- provider folder name == the PascalCase segment used in every filename
        local PROVIDERS = {
            {
                folder = "Bandits",
                class = "foreign_actor",
                adapterID = "Bandits",
                version = "Bandits2-B42.20",
                spokes = {
                    "Access", "Targeting", "Relationships", "Combat", "SpeechBridge",
                    "IncomingBridge", "IncomingContext", "IncomingDamage",
                    "RuntimeHook",
                },
                -- Loaded from PNC/00_PNC_Init.lua so it patches PZ's animation file map
                -- before any other shared module reads it.
                unrooted = {
                    AnimPathCompat = "loaded from PNC/00_PNC_Init.lua",
                },
            },
            {
                folder = "CompanionDogs",
                class = "feature_integration",
                spokes = { "Access", "Presentation", "Feed", "Interaction", "Runtime" },
            },
            {
                folder = "Necroa",
                class = "policy_hook",
                adapterID = "Necroa",
                version = "Necroa2-B42.20",
                spokes = { "Mask", "Policy" },
            },
            {
                folder = "ProjectALife",
                class = "foreign_actor",
                adapterID = "ProjectALifeNPCs",
                version = "ProjectALifeNPCs-B42.20",
                spokes = {
                    "Access", "Policy", "Targeting", "Combat",
                    "DamageBridge", "ReverseBridge",
                },
            },
        }

        local function source(folder, role)
            return T.read(
                "ProjectHoomans",
                "shared",
                MODS .. folder .. "/PNC_" .. folder .. "_" .. role .. ".lua"
            )
        end

        local function lineCount(text)
            local count = 0
            for _ in text:gmatch("\n") do count = count + 1 end
            return count + 1
        end

        -- Occurrences of `require "…/Mods/<folder>/…"` that are not part of an
        -- `or require` guarded fallback.
        local function unguardedSiblingRequires(text, folder)
            local pattern = 'require%s*"PNC/Core/Compatibility/Mods/'
                .. folder .. '/[^"]+"'
            local found = {}
            local cursor = 1
            while true do
                local startAt, endAt = text:find(pattern, cursor)
                if not startAt then break end
                local prefix = text:sub(math.max(1, startAt - 24), startAt - 1)
                if not prefix:match("or%s*$") then
                    found[#found + 1] = text:sub(startAt, endAt)
                end
                cursor = endAt + 1
            end
            return found
        end

        for _, provider in ipairs(PROVIDERS) do
            local label = provider.folder
            local hub = source(provider.folder, "Adapter")

            T.truthy(lineCount(hub) <= MAX_HUB_LINES,
                label .. " adapter hub is no longer thin ("
                    .. tostring(lineCount(hub)) .. " lines)")

            for _, speak in ipairs(provider.spokes) do
                local text = source(provider.folder, speak)
                T.contains(hub,
                    "PNC/Core/Compatibility/Mods/" .. label .. "/PNC_"
                        .. label .. "_" .. speak,
                    label .. " hub does not load its " .. speak .. " spoke")
                local unguarded = unguardedSiblingRequires(text, label)
                T.equal(#unguarded, 0,
                    label .. " spoke " .. speak
                        .. " requires a sibling outside an `or require` fallback")
            end

            for role, reason in pairs(provider.unrooted or {}) do
                source(provider.folder, role)
                T.falsy(hub:find(
                    'require "PNC/Core/Compatibility/Mods/' .. label .. "/PNC_"
                        .. label .. "_" .. role .. '"', 1, true),
                    label .. " hub must not require " .. role
                        .. ": it is " .. reason)
            end

            -- The hub is a hub: no dynamic require, and it returns its namespace.
            T.equal(select(2, hub:gsub("require%s*%(", "")), 0,
                label .. " adapter hub uses a dynamic require")
            T.contains(hub, "return Bridge",
                label .. " adapter hub does not return its namespace")
            if provider.class == "feature_integration" then
                T.falsy(hub:find("RegisterAdapter", 1, true),
                    label .. " is a feature integration and must not register")
            else
                T.contains(hub, 'id = "' .. provider.adapterID .. '"',
                    label .. " adapter id was not declared")
                T.contains(hub, 'version = "' .. provider.version .. '"',
                    label .. " adapter version was not declared")
                T.contains(hub, "apiVersion = 1",
                    label .. " adapter apiVersion was not declared")
                T.contains(hub, "capabilities = {",
                    label .. " adapter capabilities were not declared")
                if provider.class == "foreign_actor" then
                    T.contains(hub, "detect = ",
                        label .. " foreign-actor adapter declares no detect predicate")
                else
                    T.falsy(hub:find("detect = ", 1, true),
                        label .. " policy-hook adapter must not declare detect")
                end
            end
        end
    end)

    T.test("core_provider_identity_reconcile", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        local Core = require "PsychopatzCore/Actors/PsychopatzActors"
        local Adapter = PNC.Persistence.CoreProvider

        local registry = Core.NewRegistry()
        local previousDefault = Core.DefaultRegistry
        Core.DefaultRegistry = registry
        PsychopatzCore.Actors = Core

        local actor, actorReason = registry:Create({
            actorId = "dt:legacy:member:1",
            identitySeed = "dt-legacy-member-seed",
            providerLease = {
                provider = "DTHoomans",
                owner = "DynamicTrading",
                state = "abstract",
            },
            world = { position = { x = 44, y = 55, z = 0 } },
        })
        T.truthy(actor, actorReason)

        local dirty = 0
        local previousMarkDirty = PNC.Registry.MarkDirty
        PNC.Registry.MarkDirty = function()
            dirty = dirty + 1
            return true
        end

        local record = {
            id = "npc:legacy:member:1",
            coreActorID = actor.actorId,
            runtime = {},
            factionID = "faction:legacy:trader",
            factionName = "Legacy Road Traders",
            factionArchetypeID = "trader",
            factionRole = "trader",
        }
        local reconciled, reason = Adapter.AnnotateExistingCoreRecord(
            record,
            PsychopatzCore
        )
        T.truthy(reconciled, reason)
        T.equal(record.coreActorID, actor.actorId,
            "reconcile changed the canonical Core actor ID")
        T.equal(record.runtime.coreActorID, actor.actorId,
            "reconcile did not persist the runtime Core actor reference")

        local updated = registry:Get(actor.actorId)
        local identity = updated.extensions
            and updated.extensions["PsychopatzCore.ActorIdentity"] or nil
        local affiliation = updated.extensions
            and updated.extensions["PsychopatzCore.SurvivorWorld"] or nil
        T.truthy(identity and identity.project == true,
            "reconcile did not add the Core projection hint")
        T.truthy(identity and identity.providerID == "DTHoomans",
            "reconcile did not preserve the provider identity")
        T.truthy(affiliation and affiliation.factionID == "faction:legacy:trader",
            "reconcile did not carry Hoomans faction affiliation to Core")
        T.equal(dirty, 1, "reconcile did not mark the durable Hoomans record dirty")

        PNC.Registry.MarkDirty = previousMarkDirty
        Core.DefaultRegistry = previousDefault
    end)

    T.test("core_provider_materialization_presentation", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        local Core = require "PsychopatzCore/Actors/PsychopatzActors"
        T.load("ProjectHoomans", "shared", "PNC/Core/Persistence/PNC_Persistence_CoreProvider.lua")

        local Adapter = PNC.Persistence.CoreProvider
        local registry = Core.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "npc:core-provider:presentation",
            identitySeed = "core-provider-presentation-seed",
            world = { position = { x = 20, y = 21, z = 0 } },
        })
        T.truthy(actor, actorReason)

        actor.providerLease = {
            leaseID = "lease:abstract",
            provider = "DTHoomans",
            state = "abstract",
        }

        local animationCalls = 0
        local visualCalls = 0
        local equipmentCalls = 0
        local inventoryCalls = 0

        PNC.Animation = PNC.Animation or {}
        PNC.Animation.ApplyLiveSetup = function(body, record)
            animationCalls = animationCalls + 1
            T.equal(body.bodyID, "body:core-provider:presentation")
            T.equal(record.id, actor.actorId)
        end

        PNC.Visuals = PNC.Visuals or {}
        PNC.Visuals.ApplyHumanVisuals = function(body, record)
            visualCalls = visualCalls + 1
            T.equal(body.bodyID, "body:core-provider:presentation")
            T.equal(record.id, actor.actorId)
        end

        PNC.Equipment = PNC.Equipment or {}
        PNC.Equipment.Apply = function(body, record)
            equipmentCalls = equipmentCalls + 1
            T.equal(body.bodyID, "body:core-provider:presentation")
            T.equal(record.id, actor.actorId)
            return true, "presentation_fixture"
        end

        PNC.Inventory = PNC.Inventory or {}
        PNC.Inventory.MaterializeLooseInventory = function(record, body)
            inventoryCalls = inventoryCalls + 1
            T.equal(body.bodyID, "body:core-provider:presentation")
            T.equal(record.id, actor.actorId)
            return true, "inventory_fixture"
        end

        local body = {
            bodyID = "body:core-provider:presentation",
            getInventory = function()
                return {}
            end,
        }

        local service = {}
        function service.Project(source)
            return source
        end
        function service.Materialize(source)
            local nextActor = {}
            for key, value in pairs(source) do
                nextActor[key] = value
            end
            nextActor.providerLease = {
                leaseID = "lease:materialized",
                provider = "DTHoomans",
                state = "materialized",
                bodyID = body.bodyID,
            }
            return nextActor
        end

        local result, reason = Adapter.Materialize(actor, {
            Actors = { Provider = service },
        }, {
            lifecycle = {
                SpawnLiveBody = function()
                    return body, "presentation_fixture"
                end,
                StampLiveBody = function() end,
            },
            applyProjection = function(spawned)
                return spawned == body
            end,
        })

        T.truthy(result, reason)
        T.equal(animationCalls, 1, "CoreProvider applies live animation setup")
        T.equal(visualCalls, 1, "CoreProvider applies canonical human visuals")
        T.equal(equipmentCalls, 1, "CoreProvider applies canonical equipment")
        T.equal(inventoryCalls, 1, "CoreProvider hydrates physical inventory once")
    end)

    T.test("identity_name_provider", function()
        -- Server truth provider for the identity name.
        --
        -- The knowledge pipeline only writes `identity.name` if the provider yields a
        -- value. This exercises the REAL registered provider (not a stub) against the
        -- record shape a runtime-spawned caravan trader has, including the case where
        -- its archetype id is not resolvable at spawn time.
        -- uses shared kernel T
        local SHARED = "PNC/Core/"

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        PNC = {
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
            },
        }

        T.load("ProjectHoomans", "shared", SHARED .. "Knowledge/PNC_KnowledgeRegistry.lua")
        T.load("ProjectHoomans", "shared", SHARED .. "Knowledge/PNC_KnowledgeBuiltins.lua")

        local Providers = PNC.KnowledgeProviders
        local Descriptors = PNC.KnowledgeDescriptors

        local nameDescriptor = Descriptors.Get("identity.name")
        T.truthy(nameDescriptor ~= nil, "identity.name descriptor is registered")
        T.equal(nameDescriptor.presentation.truthField, "displayName",
            "identity.name resolves the canonical display name")
        T.equal(nameDescriptor.discovery.minimumFamiliarity, 0,
            "a name introduction is not gated on familiarity")

        -- The record shape PH creates for a mobile caravan member.
        local caravanRecord = {
            id = "npcDeonByrd_ZUL8",
            archetypeID = "trader",
            identity = { displayName = "Deon Byrd", seed = 17 },
        }

        local value, reason = Providers.GetTruth(caravanRecord, nameDescriptor)
        T.equal(value, "Deon Byrd",
            "the registered provider yields the caravan trader's canonical name")
        T.equal(reason, nil, "resolving a real name reports no failure reason")

        -- The runtime-spawned failure shape: the identity is real but the archetype id
        -- cannot be resolved (helper module absent, unknown id). The name must not be
        -- collateral damage, because `identity.name` is the only fact a caravan member
        -- ever carries and the whole nameplate depends on it.
        local unresolvedRecord = {
            id = "npcDeonByrd_ZUL8",
            archetypeID = "not_a_registered_archetype",
            identity = { displayName = "Deon Byrd", seed = 17 },
        }
        value, reason = Providers.GetTruth(unresolvedRecord, nameDescriptor)
        T.equal(value, "Deon Byrd",
            "an unresolved archetype cannot suppress the canonical name")

        -- A record without an identity is still a clean, non-crashing failure.
        value, reason = Providers.GetTruth({ id = "npcNameless_0001" }, nameDescriptor)
        T.equal(value, nil, "a record without an identity yields no name")
        T.truthy(reason ~= nil, "missing truth reports an explicit reason")
    end)

    T.test("npc_foundation_core_provider", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        local Core = require "PsychopatzCore/Actors/PsychopatzActors"
        local ActorInventory = Core.Inventory
        local Adapter = PNC.Persistence.CoreProvider

        local function firstCoreInventoryItemID(payload)
            local ledger, reason = ActorInventory.Decode(payload)
            T.truthy(ledger, reason)
            local items = ledger:List()
            T.truthy(items[1], "Core inventory item required")
            return items[1].itemId
        end

        local function coreInventoryHas(payload, itemID)
            local ledger, reason = ActorInventory.Decode(payload)
            T.truthy(ledger, reason)
            return ledger:Get(itemID) ~= nil
        end

        local registry = Core.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "npc:p8:hoomans-provider",
            identitySeed = "p8-hoomans-provider-seed",
            persona = { backstory = { selections = {
                hometown = { id = "hometown.rosewood", version = 1 },
            } } },
            social = {
                relationships = {
                    ["player:user:alice"] = {
                        target = "player:user:alice",
                        approval = 31,
                        respect = 17,
                        familiarity = 9,
                    },
                },
            },
            world = { position = { x = 12, y = 13, z = 0 } },
        })
        T.truthy(actor, actorReason)
        T.truthy(Adapter, "Core provider adapter missing")
        T.truthy(actor.persona and actor.persona.backstory,
            "provider source persona")

        local leased, leaseReason = Adapter.Acquire(actor, PsychopatzCore, {
            owner = "ProjectHoomans:presence",
            now = 1,
        })
        T.truthy(leased, leaseReason)
        T.equal(leased.providerLease.provider, "ProjectHoomans",
            "Hoomans provider remains standalone when DTHoomans is absent")

        local body = { bodyID = "body:p8:hoomans" }
        local stamped = false
        local removed = false
        local applied = false
        local lifecycle = {
            SpawnLiveBody = function()
                return body, "fixture"
            end,
            StampLiveBody = function(record, spawned)
                stamped = record.runtime.bodyLease ~= nil and spawned == body
            end,
        }
        local materialized, materializeReason = Adapter.Materialize(
            leased, PsychopatzCore, {
                owner = "ProjectHoomans:presence",
                lifecycle = lifecycle,
                applyProjection = function(spawned, projection, record)
                    applied = spawned == body
                        and projection.identity.identitySeed
                            == record.identity.identitySeed
                        and projection.appearance.contract.policyHash
                            == record.appearance.contract.policyHash
                        and firstCoreInventoryItemID(projection.personalInventory)
                            == firstCoreInventoryItemID(record.personalInventory)
                        and record.inventory.items[
                            firstCoreInventoryItemID(projection.personalInventory)
                        ] ~= nil
                        and projection.social.relationships["player:user:alice"].approval
                            == record.social.relationships["player:user:alice"].approval
                    return applied
                end,
                now = 2,
            }
        )
        T.truthy(materialized, materializeReason)
        T.truthy(applied, "Core appearance, inventory, and social projection")
        T.equal(materialized.projection.persona.backstory.selections.hometown.id,
            "hometown.rosewood", "Core persona provider projection")
        T.equal(materialized.projection.knowledge.schemaVersion, 1,
            "Core Knowledge provider projection")
        T.truthy(stamped, "Hoomans body receives Core lease")
        T.equal(materialized.record.runtime.bodyLease,
            materialized.leaseID, "body and Core lease identity")

        local durableItemID = actor.actorId .. ":provider:bandage"
        local added, addReason = PNC.Inventory.AddItems(
            materialized.record,
            {
                {
                    id = durableItemID,
                    type = "Base.Bandage",
                    stack = 1,
                    origin = "world",
                },
            },
            "root",
            "core_provider_inventory_fixture"
        )
        T.truthy(added, addReason)

        local duplicateSpawnAttempts = 0
        local duplicateBody, duplicateReason = Adapter.Materialize(
            materialized.actor, PsychopatzCore, {
                owner = "ProjectHoomans:presence",
                lifecycle = {
                    SpawnLiveBody = function()
                        duplicateSpawnAttempts = duplicateSpawnAttempts + 1
                        return { bodyID = "body:p8:duplicate" }
                    end,
                },
                now = 2,
            }
        )
        T.equal(duplicateBody, nil, "duplicate Hoomans body rejected")
        T.equal(duplicateReason, "body_lease_active",
            "duplicate Hoomans body reason")
        T.equal(duplicateSpawnAttempts, 0,
            "duplicate Hoomans body is not spawned")

        local dematerialized, dematerializeReason = Adapter.Dematerialize(
            materialized.actor, PsychopatzCore, {
                owner = "ProjectHoomans:presence",
                body = body,
                record = materialized.record,
                removeBody = function(record, removedBody)
                    removed = record.runtime.bodyLease ~= nil and removedBody == body
                    return removed
                end,
                now = 3,
            }
        )
        T.truthy(dematerialized, dematerializeReason)
        T.truthy(removed, "Hoomans body release boundary")
        T.equal(dematerialized.actor.providerLease.state, "abstract",
            "Hoomans dematerializes through Core")
        T.equal(dematerialized.actor.appearance.contract.policyHash,
            actor.appearance.contract.policyHash, "appearance parity")
        T.truthy(coreInventoryHas(
            dematerialized.actor.personalInventory,
            firstCoreInventoryItemID(actor.personalInventory)
        ), "baseline inventory item survives physical delta capture")
        T.equal(dematerialized.actor.personalInventory.mode, "BASELINE_DELTA",
            "durable Hoomans inventory change returns as delta")
        T.truthy(coreInventoryHas(
            dematerialized.actor.personalInventory, durableItemID),
            "durable Hoomans item captured into Core actor inventory")
        T.equal(dematerialized.actor.social.relationships["player:user:alice"].respect,
            actor.social.relationships["player:user:alice"].respect, "social parity")

        local payload = registry:Save()
        T.truthy(payload, "provider source registry save")
        local fresh = Core.NewRegistry()
        T.truthy(fresh:Load(payload), "provider source registry reload")
        local restored = fresh:Get(actor.actorId)
        T.equal(restored.providerLease.state, "released",
            "original registry remains independent")
    end)

    T.test("projectalife_compat_policy", function()
        -- Locks the two cross-mod contracts that decide whether Project Hoomans and
        -- Project A-Life can fight each other at all:
        --   * a managed actor only engages an A-Life actor that is at war with its
        --     owner, or that already hurt it (neutral patrols stay neutral);
        --   * the directed faction stance must survive the committed-attack target
        --     re-resolution, otherwise damage is rejected after perception approved it.
        -- uses shared kernel T
        local ADAPTER = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/ProjectALife/PNC_ProjectALife_Adapter.lua"
        )

        local managed = {}
        local records = {}
        local actors = {}

        local function body(modData)
            return { getModData = function() return modData end }
        end

        local owner = { getUsername = function() return "Bob" end }

        PNC = {
            Compatibility = {
                ActorOwnership = {
                    IsHoomansOwned = function(candidate)
                        return managed[candidate] == true
                    end,
                    RegisterAdapter = function(specification) return specification end,
                },
            },
            Core = {
                IsAuthority = function() return true end,
                Now = function() return 0 end,
                ResolvePlayerByUsername = function(name)
                    return name == "Bob" and owner or nil
                end,
            },
            Registry = {
                Get = function(uuid) return records[uuid] end,
            },
            Factions = {
                GetFactionID = function(record)
                    return record and record.affiliation
                        and record.affiliation.factionID or nil
                end,
            },
        }

        ProjectALife = {
            ActorRegistry = {
                read = function(uid) return actors[uid] end,
                peek = function(uid) return actors[uid] end,
            },
            Relations = {
                hostileToPlayer = function() return false end,
            },
        }

        local Hub = T.load(ADAPTER)
        local Adapter = PNC.Compatibility.ProjectALifeAdapter
        local Policy = PNC.Compatibility.ProjectALifePolicy

        T.equal(Hub, Adapter,
            "the adapter hub did not return the provider namespace table")
        T.truthy(type(Adapter.CanHoomansAttack) == "function",
            "A-Life adapter did not expose canAttack")
        T.truthy(Adapter and Adapter.applyDamage,
            "A-Life adapter did not register a damage capability")

        local raiders = { uid = "alifeRaiders", generation = 1, factionId = "raiders" }
        local deputy = { uid = "alifeDeputy", generation = 1, factionId = "deputies" }
        actors[raiders.uid] = raiders
        actors[deputy.uid] = deputy

        local squad = {
            id = "npcSquad",
            affiliation = { factionID = "neutral" },
            ownerUsername = "Bob",
        }

        local deputyBody = body({ ProjectALifeUID = deputy.uid })
        local raiderBody = body({ ProjectALifeUID = raiders.uid })
        local managedBody = body({ PNC_UUID = "npcSquad", PNC_Owner = "ProjectHoomans" })
        records.npcSquad = squad
        managed[managedBody] = true

        -- 1. A neutral A-Life actor is not a target, even with a concrete faction id.
        T.falsy(Adapter.CanHoomansAttack({
            attacker = squad,
            target = {
                provider = "ProjectALifeNPCs",
                actorId = deputy.uid,
                factionId = deputy.factionId,
                worldObject = deputyBody,
            },
        }), "a neutral A-Life patrol must never be a managed actor target")

        -- 2. Direct self defence is always allowed.
        T.truthy(Adapter.CanHoomansAttack({
            attacker = squad,
            target = {
                provider = "ProjectALifeNPCs",
                actorId = deputy.uid,
                factionId = deputy.factionId,
                worldObject = deputyBody,
                immediateSelfDefense = true,
            },
        }), "self defence against an A-Life attacker was rejected")

        squad.runtime = {
            recentThreat = {
                kind = "foreign_npc",
                provider = "ProjectALifeNPCs",
                id = raiders.uid,
                expiresAt = 1000,
            },
        }
        T.truthy(Adapter.CanHoomansAttack({
            attacker = squad,
            target = {
                provider = "ProjectALifeNPCs",
                actorId = raiders.uid,
                factionId = raiders.factionId,
                worldObject = raiderBody,
            },
        }), "recorded recent threat was not treated as self defence")
        squad.runtime = nil

        -- 3. Owner-directed hostility opens the engagement, and the faction identity is
        --    recovered from the live body after the target ref dropped it.
        ProjectALife.Relations.hostileToPlayer = function(actor, player)
            return actor == raiders and player == owner
        end
        T.truthy(Adapter.CanHoomansAttack({
            attacker = squad,
            target = {
                provider = "ProjectALifeNPCs",
                actorId = raiders.uid,
                worldObject = raiderBody,
            },
        }), "an A-Life actor at war with the owner must be engageable")
        T.falsy(Adapter.CanHoomansAttack({
            attacker = squad,
            target = {
                provider = "ProjectALifeNPCs",
                actorId = deputy.uid,
                worldObject = deputyBody,
            },
        }), "a neutral A-Life actor must stay neutral for the same owner")
        ProjectALife.Relations.hostileToPlayer = function() return false end

        -- 4. The regression: a concrete directed stance must survive a re-resolved
        --    committed-attack target, which carries no factionId and no actor record.
        Policy.SetRelation("ProjectHoomans", "neutral",
            "ProjectALifeNPCs", raiders.factionId, "hostile")
        T.truthy(Adapter.CanHoomansAttack({
            attacker = squad,
            target = {
                provider = "ProjectALifeNPCs",
                actorId = raiders.uid,
                worldObject = raiderBody,
            },
        }), "a re-resolved target lost its A-Life faction and the hostile stance")

        local weapon = { getFullType = function() return "Base.Bat" end }
        local attackerBody = body({ PNC_UUID = "npcSquad" })
        local applied = {}
        ProjectALife.HumanDamage = {
            apply = function(hitAttacker, hitTarget, hitWeapon, scale)
                applied[#applied + 1] = {
                    attacker = hitAttacker,
                    target = hitTarget,
                    weapon = hitWeapon,
                    scale = scale,
                }
                return true, 9, "torso"
            end,
        }
        local damageOk, damageReason = Adapter.applyDamage({
            target = {
                provider = "ProjectALifeNPCs",
                actorId = raiders.uid,
                worldObject = raiderBody,
            },
            context = {
                attackerRecord = squad,
                attackerBody = attackerBody,
                hit = { amount = 9, weaponItem = weapon },
            },
        })
        T.truthy(damageOk, "managed damage into A-Life was rejected: "
            .. tostring(damageReason))
        T.equal(applied[1].target, raiderBody,
            "A-Life damage was applied to the wrong body")
        T.equal(applied[1].weapon, weapon,
            "A-Life damage lost the attacker weapon")
        T.equal(applied[1].scale, 1, "A-Life damage used an unexpected scale")

        -- 5. Damage with no weapon is the unarmed case and must still reach A-Life.
        applied = {}
        T.truthy(Adapter.applyDamage({
            target = {
                provider = "ProjectALifeNPCs",
                actorId = raiders.uid,
                worldObject = raiderBody,
            },
            context = {
                attackerRecord = squad,
                attackerBody = attackerBody,
                hit = { amount = 4 },
            },
        }), "unarmed managed damage into A-Life was rejected")
        T.equal(applied[1].weapon, nil,
            "unarmed damage should forward a nil weapon to A-Life")

        -- 6. The reverse direction: A-Life may only reach a managed body once the
        --    directed relation is hostile. The old gate required the *target* to be
        --    A-Life-owned, so this could never return true.
        T.falsy(Adapter.CanProjectALifeAttack(deputy, managedBody, {}),
            "a neutral managed actor must stay friendly to A-Life")
        T.truthy(Adapter.CanProjectALifeAttack(raiders, managedBody, {}),
            "A-Life could not damage a managed actor it is at war with")

        -- 7. One stray hit with an unknown faction must not create a wildcard stance
        --    that turns every managed actor hostile to every A-Life faction.
        local escalated, escalateReason = Policy.RecordConflict(
            "ProjectHoomans", nil, "ProjectALifeNPCs", deputy.factionId,
            { emitFlavor = false })
        T.falsy(escalated,
            "a hit with no Hoomans faction identity escalated to warfare")
        T.equal(escalateReason, "faction_identity_missing",
            "unexpected escalation rejection reason")
        T.equal(Policy.relations["ProjectHoomans:*->ProjectALifeNPCs:deputies"], nil,
            "a stray hit created a wildcard Hoomans stance")
        T.equal(Policy.relations["ProjectALifeNPCs:deputies->ProjectHoomans:*"], nil,
            "a stray hit created a wildcard A-Life stance")

        -- 8. A known directed pair still escalates both ways.
        T.truthy(Policy.RecordConflict(
            "ProjectHoomans", "neutral", "ProjectALifeNPCs", "scavengers",
            { emitFlavor = false }), "a concrete directed conflict did not escalate")
        T.equal(Policy.relations["ProjectHoomans:neutral->ProjectALifeNPCs:scavengers"],
            "hostile", "outgoing conflict stance was not recorded")
        T.equal(Policy.relations["ProjectALifeNPCs:scavengers->ProjectHoomans:neutral"],
            "hostile", "incoming conflict stance was not recorded")

        -- 9. A-Life's native body classification calls every unstamped body hostile.
        --    The reverse bridge must stop that for managed actors, otherwise they are
        --    valid line-of-fire bystanders and get a real attacker to retaliate against.
        local traders = { uid = "alifeTraders", generation = 1, factionId = "traders" }
        actors[traders.uid] = traders

        -- A managed body that the directed policy already allows A-Life to engage.
        local hostileManagedBody = body({
            PNC_UUID = "npcSquad",
            PNC_Owner = "ProjectHoomans",
            PNC_ProjectALifeRelation = "hostile",
        })
        managed[hostileManagedBody] = true

        local playerKeyCalls = {}
        ProjectALife.Perception = {
            -- Perceive a managed body with the kind A-Life itself derived for it.
            findThreat = function() return hostileManagedBody, 4, "zombie" end,
        }
        ProjectALife.Combat = {
            friendlyBody = function() return false, "native" end,
            hostileToActor = function() return true end,
        }
        ProjectALife.Speech = {
            playerKey = function(player)
                playerKeyCalls[#playerKeyCalls + 1] = player
                return "bob"
            end,
        }
        T.load(T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/ProjectALife/PNC_ProjectALife_ReverseBridge.lua"
        ))
        T.falsy(ProjectALife.Combat.hostileToActor(traders, managedBody, nil),
            "a neutral managed actor was still classified hostile by A-Life")
        T.truthy(ProjectALife.Combat.hostileToActor(
            traders, body({ ProjectALifeUID = "unrelatedZombie" }), nil),
            "the reverse bridge swallowed A-Life's native hostility for other bodies")

        -- An allowed managed target must keep A-Life's own kind. Labelling it "actor"
        -- routed it into actor-only logic (ActorRegistry lookup, actor grudge keys, and
        -- the Risk/speech path), none of which a managed body can satisfy.
        local threat, threatDistance, threatKind =
            ProjectALife.Perception.findThreat(traders, nil, nil)
        T.equal(threat, hostileManagedBody,
            "the reverse bridge dropped an allowed managed target")
        T.near(threatDistance, 4, 0.001,
            "the reverse bridge lost the perceived distance")
        T.equal(threatKind, "zombie",
            "the reverse bridge re-labelled a managed body as an A-Life actor")

        -- 10. A-Life's own pleading path calls Speech.playerKey with a non-player (it
        --     computes `isPlayer` and then passes `isPlayer and target or nil`), and
        --     playerKey indexes that argument without a nil guard. The guard must
        --     return what playerKey already returns on failure, and delegate anything
        --     that really is a player.
        T.equal(ProjectALife.Speech.playerKey(nil), nil,
            "playerKey(nil) must not reach the debugger as an error")
        T.equal(ProjectALife.Speech.playerKey(body({})), nil,
            "playerKey(non-player) must not reach the debugger as an error")
        local fakePlayer = { getUsername = function() return "Bob" end }
        T.equal(ProjectALife.Speech.playerKey(fakePlayer), "bob",
            "a real player argument must still reach A-Life's playerKey")
        T.equal(#playerKeyCalls, 1,
            "only the real player argument may reach A-Life's playerKey")
    end)

    T.test("projectalife_damage_bridge", function()
        -- uses shared kernel T
        local bridgeFile = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/ProjectALife/PNC_ProjectALife_DamageBridge.lua"
        )

        local incomingCalls = 0
        local incomingContext
        local playerCalls = 0
        local nativeFallbackCalls = 0
        local weapon = {
            getFullType = function() return "Base.Cudgel" end,
            getMaxDamage = function() return 1 end,
        }

        local shell = {
            getModData = function()
                return {
                    ProjectALifeUID = "alife-1",
                    ProjectALifeGeneration = 2,
                }
            end,
        }

        local hoomansBody = {
            kind = "hoomans",
            getModData = function()
                return { PNC_NPC = true, PNC_UUID = "npc-1" }
            end,
        }

        local player = { kind = "player" }
        local ordinaryZombie = { kind = "zombie" }

        instanceof = function(body, className)
            return className == "IsoPlayer" and body == player
        end

        PNC = {
            Core = {
                IsAuthority = function() return true end,
            },
            Compatibility = {
                ActorOwnership = {
                    IsHoomansOwned = function(body) return body == hoomansBody end,
                },
                ProjectALifeAdapter = {
                    CanProjectALifeAttack = function() return true end,
                },
                IncomingDamage = {
                    Apply = function(context)
                        incomingCalls = incomingCalls + 1
                        incomingContext = context
                        T.equal(context.target, hoomansBody,
                            "A-Life routed damage to the wrong Hoomans body")
                        return true
                    end,
                },
            },
            CombatResolution = {
                ApplyPlayerDamage = function(target, amount, attackType,
                        hitWeapon, hit)
                    playerCalls = playerCalls + 1
                    T.equal(target, player, "A-Life routed damage to the wrong player")
                    T.truthy(amount > 0, "player bridge passed empty damage")
                    T.equal(attackType, "melee", "player attack type was not preserved")
                    T.equal(hitWeapon, weapon, "player weapon was not preserved")
                    T.equal(hit.attackerID, "alife-1",
                        "player hit lost the A-Life attacker identity")
                    return true
                end,
            },
        }

        ProjectALife = {
            ActorRegistry = {
                read = function(uid)
                    return uid == "alife-1" and {
                        uid = uid,
                        factionId = "hostile",
                    } or nil
                end,
            },
            HumanDamage = {
                points = function() return 8, "torso" end,
            },
            LineOfFire = {
                resolve = function(_, _, _, applyCharacterHit)
                    applyCharacterHit(hoomansBody)
                    applyCharacterHit(player)
                    return true
                end,
            },
            ModuleGunner = {
                grazePlayer = function()
                    nativeFallbackCalls = nativeFallbackCalls + 1
                    return true
                end,
            },
            Combat = {
                adapters = {},
                settings = {},
                weaponFor = function() return weapon end,
                isRanged = function() return false end,
                resolveAttack = function(actor, actorShell, target)
                    if target == hoomansBody or target == player then
                        return ProjectALife.Combat.adapters.applyDamage(
                            actorShell, target, weapon)
                    end
                    nativeFallbackCalls = nativeFallbackCalls + 1
                    return true
                end,
            },
        }

        T.load(bridgeFile)

        local actor = { uid = "alife-1" }
        T.truthy(ProjectALife.Combat.resolveAttack(
            actor, shell, hoomansBody, false, "HeadLeft", false
        ), "Hoomans attack bridge rejected a valid hit")
        T.equal(incomingCalls, 1,
            "A-Life did not route a managed Hoomans target through wounds")
        T.equal(incomingContext.attackType, "melee",
            "A-Life inbound damage lost its attack type")
        T.equal(incomingContext.attackKind, "project_alife_combat_damage",
            "A-Life inbound damage lost its provider kind")
        T.equal(incomingContext.weaponItem, weapon,
            "A-Life inbound damage lost its weapon item")

        T.truthy(ProjectALife.Combat.resolveAttack(
            actor, shell, player, false, "HeadLeft", false
        ), "player attack bridge rejected a valid hit")
        T.equal(playerCalls, 1,
            "A-Life player damage did not use the safe Hoomans resolver")

        local beforeLineHoomans = incomingCalls
        local beforeLinePlayers = playerCalls
        T.truthy(ProjectALife.LineOfFire.resolve(
            shell, player, weapon, function()
                nativeFallbackCalls = nativeFallbackCalls + 1
            end
        ), "line-of-fire bridge rejected a valid hit")
        T.equal(incomingCalls, beforeLineHoomans + 1,
            "line-of-fire did not route Hoomans bodies through wounds")
        T.equal(playerCalls, beforeLinePlayers + 1,
            "line-of-fire did not route players through the safe resolver")

        T.truthy(ProjectALife.ModuleGunner.grazePlayer(
            shell, weapon, player
        ), "gunner bridge rejected a valid player hit")
        T.equal(nativeFallbackCalls, 0,
            "gunner bridge fell back to the raw BodyDamage path")

        T.truthy(ProjectALife.Combat.resolveAttack(
            actor, shell, ordinaryZombie, false, "HeadLeft", false
        ), "unmanaged target changed the native A-Life lane")
        T.equal(nativeFallbackCalls, 1,
            "unmanaged target was incorrectly captured by the compatibility bridge")

        PNC.Core.IsAuthority = function() return false end
        local nativeBeforeClientTarget = nativeFallbackCalls
        T.falsy(ProjectALife.Combat.resolveAttack(
            actor, shell, hoomansBody, false, "HeadLeft", false
        ), "A-Life client lane mutated a managed Hoomans body")
        T.equal(nativeFallbackCalls, nativeBeforeClientTarget,
            "A-Life client lane fell through to native managed-body damage")

        T.equal(PNC.Compatibility.ProjectALifeDamageBridge.metrics.hoomansRouted, 2,
            "Hoomans route metric was not recorded")
        T.equal(PNC.Compatibility.ProjectALifeDamageBridge.metrics.playerRouted, 3,
            "player route metric was not recorded")
    end)

    T.test("psychopatz_bridge_runtime_policy", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local _, StoreManager = T.installMemoryStorage()

        local BOOTSTRAP = "PsychopatzCore/Bridge/PsychopatzBridgeBootstrap"
        local RUNTIME = "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        local TRANSPORT = "PsychopatzCore/Bridge/PsychopatzBridgeFileTransport"
        local BRIDGE = "PsychopatzCore/Bridge/PsychopatzBridge"
        local PROFILER_BRIDGE = "PsychopatzCore/Profiler/PsychopatzProfilerBridge"
        local originalRequire = require

        local cases = {
            { name = "singleplayer", client = false, server = false,
                allowed = true, authority = "singleplayer" },
            { name = "pure_client", client = true, server = false,
                allowed = true, authority = "multiplayer_client" },
            { name = "listen_client", client = true, server = true,
                allowed = true, authority = "multiplayer_client" },
            { name = "dedicated_server", client = false, server = true,
                allowed = false, authority = nil },
        }

        local function installConfigReader()
            StoreManager.saveLocalJson("core", "bridge_config.json", {
                schemaVersion = 1,
                bridge_enabled = true,
            })
        end

        local function runCase(case)
            local initialized = false
            local options
            local bridge = {
                Initialize = function(value)
                    initialized = true
                    options = value
                    return true
                end,
            }
            local runtime = {
                GetRuntimeMetadata = function() return { id = case.name } end,
            }
            local transport = {}
            local profilerBridge = { Register = function() return true end }

            PsychopatzCore = {}
            isClient = function() return case.client end
            isServer = function() return case.server end
            getTimeInMillis = function() return 1000 end
            installConfigReader()

            local fakeModules = {
                [RUNTIME] = runtime,
                [TRANSPORT] = transport,
                [BRIDGE] = bridge,
                [PROFILER_BRIDGE] = profilerBridge,
            }
            require = function(name)
                return fakeModules[name] or originalRequire(name)
            end

            local Bootstrap = T.load(
                "PsychopatzCore", "shared",
                "PsychopatzCore/Bridge/PsychopatzBridgeBootstrap.lua"
            )
            T.equal(Bootstrap.Initialize(), case.allowed,
                case.name .. " bridge activation policy")
            T.equal(Bootstrap.IsEnabled(), case.allowed,
                case.name .. " bridge enabled state")
            T.equal(initialized, case.allowed,
                case.name .. " bridge backend initialization")
            if case.allowed then
                T.equal(options.authority, case.authority,
                    case.name .. " published bridge authority")
            else
                T.equal(initialized, false,
                    case.name .. " loaded the bridge backend")
            end
            require = originalRequire
        end

        for _, case in ipairs(cases) do runCase(case) end
    end)

    T.test("real_cross_adopter_hotplug_matrix", function()
        -- Real Cross-Adopter Production-Module Hot-Plug Integration Matrix
        --
        -- Exercises real production modules across PsychopatzCore, DynamicTrading, and ProjectHoomans:
        -- Sequence 1: DT-only save -> Save/Reload -> Add Hoomans -> Save/Reload -> Remove Hoomans -> DT Trade -> Re-add Hoomans.
        -- Sequence 2: Hoomans-only save -> Save/Reload -> Add DT -> Save/Reload -> Remove DT -> Hoomans Interaction -> Re-add DT.
        -- Sequence 3: Production Conversation Capability Isolation with real production packs.
        -- Sequence 4: Grounded DT Whereabouts, Road News, and Storytelling.
        -- Sequence 5: Pack unregister / re-register lifecycle residue check.
        -- Sequence 6: Repeated migration & sync idempotence.
        --
        -- Invariants verified:
        -- - Canonical actor IDs and player target keys remain stable across all transitions.
        -- - Real Hoomans PlayerCharacterService adopts Core-issued player UUID and canonical key.
        -- - Shared relationship scores (approval, respect, familiarity) converge to Core truth.
        -- - Foreign adopter extensions (DynamicTrading and ProjectHoomans) are preserved when the other is active, inactive, or re-added.
        -- - No duplicate relationships, no duplicate memories, no repeated migrations, no deleted extension payloads.
        -- - Conversation capability isolation prevents cross-adopter grammar leaks.
        -- - Trader whereabouts and road news ground in real world knowledge or state bounded uncertainty.
        -- uses shared kernel T
        T.addPackagePaths()
        T.load("tests/support/npc_foundation_fixture.lua")

        local CORE_ROOT = "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/"
        package.path = CORE_ROOT .. "?.lua;" .. package.path

        local DT_ROOT = "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/"
        package.path = DT_ROOT .. "?.lua;" .. package.path

        local HOOMANS_ROOT = "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/"
        package.path = HOOMANS_ROOT .. "?.lua;" .. package.path

        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "PNC/")

        -- Engine environment stubs for real PlayerCharacterService
        local globalModData = {}
        local worldHour = 100
        local randomCounter = 0

        ModData = {
            getOrCreate = function(key)
                globalModData[key] = globalModData[key] or {}
                return globalModData[key]
            end,
        }

        function getGameTime()
            return {
                getYear = function() return 1993 end,
                getMonth = function() return 8 end,
                getDay = function() return 1 end,
                getWorldAgeHours = function() return worldHour end,
            }
        end

        function getTimeInMillis()
            return math.floor(worldHour * 3600000)
        end

        function ZombRand(x)
            randomCounter = randomCounter + 1
            return randomCounter % (x or 1000)
        end

        local isServerMode = false
        local isClientMode = false
        function isServer() return isServerMode end
        function isClient() return isClientMode end

        -- Load Hoomans Player Character Service
        T.load(SHARED_ROOT .. "Base/PNC_Core.lua")
        T.load(SHARED_ROOT .. "Base/PNC_Constants.lua")
        T.load(SHARED_ROOT .. "Identity/PNC_PlayerCharacterConstants.lua")
        T.load(SHARED_ROOT .. "Identity/PNC_PlayerCharacterTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_EntityRef.lua")
        T.load(SERVER_ROOT .. "Player/PNC_PlayerCharacterDebug.lua")
        T.load(SERVER_ROOT .. "Player/PNC_PlayerCharacterService.lua")

        local function resetHoomansPlayerRegistry()
            globalModData["PNC.PlayerCharacters"] = nil
            PNC.PlayerCharacters.Registry = PNC.PlayerCharacterTypes.NewRegistry()
            PNC.PlayerCharacters.RuntimeByPlayer = setmetatable({}, { __mode = "k" })
            PNC.PlayerCharacters.RuntimeByUUID = {}
            PNC.PlayerCharacters.RuntimeContexts = setmetatable({}, { __mode = "k" })
            PNC.PlayerCharacters.Loaded = true
        end

        local function makePlayer(accountIdentity, modData, options)
            options = options or {}
            modData = modData or {}
            local player = {}
            player.getUsername = function() return accountIdentity end
            player.getOnlineID = function() return options.onlineID or -1 end
            player.getPlayerNum = function() return options.playerNum or 0 end
            player.getPlayerIndex = function() return options.playerNum or 0 end
            player.getModData = function() return modData end
            player.getDisplayName = function() return options.displayName or accountIdentity end
            player.getDescriptor = function()
                return {
                    getForename = function() return options.forename or "Test" end,
                    getSurname = function() return options.surname or "Survivor" end,
                }
            end
            player.getX = function() return 10 end
            player.getY = function() return 10 end
            player.getZ = function() return 0 end
            player.isDead = function() return false end
            return player, modData
        end

        -- Load Core Modules
        local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
        local PlayerIdentity = CoreActors.PlayerIdentity
        local Social = CoreActors.Social
        local Semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local PackRegistry = Semantics.PackRegistry
        local ActorConversationService = require "PsychopatzCore/Conversation/PsychopatzActorConversationService"

        -- Initialize DTCommon and Storage before loading DT modules
        DTCommon = DTCommon or {}
        DTCommon.Storage = DTCommon.Storage or {
            IsAuthority = function() return true end,
        }

        -- Load DT Modules
        T.load("../DynamicTrading/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/DTCommon/DTCommon_CoreActorPolicy.lua")
        T.load("../DynamicTrading/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/DTCommon/DTCommon_TraderService.lua")
        T.load("../DynamicTrading/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/DTCommon/DTCommon_SemanticPack.lua")
        T.load("../DynamicTrading/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/DTCommon/DTCommon_WorldKnowledge.lua")
        T.load("../DynamicTrading/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/DTCommon/DTCommon_PlacePresentation.lua")
        local DTPolicy = DTCommon.CoreActorPolicy

        -- Load Hoomans Modules
        T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipTypes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipConstants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Persistence/PNC_Persistence_CoreSocial.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Context.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Commit.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Queries.lua")
        T.load("ProjectHoomans", "shared", "PNC/Conversation/Blocks/PNC_ConversationSelector.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/PNC_CoreSemanticPack.lua")

        -- Helper to simulate disk save/reload serialization of Core Registry
        local function cloneTable(val)
            if type(val) ~= "table" then return val end
            local res = {}
            for k, v in pairs(val) do res[k] = cloneTable(v) end
            return res
        end

        local function simulateSaveAndReload(registry)
            local serialized = cloneTable(registry.records)
            local freshRegistry = CoreActors.NewRegistry()
            freshRegistry.records = serialized
            freshRegistry.revision = registry.revision
            PsychopatzCore.Actors.DefaultRegistry = freshRegistry
            return freshRegistry
        end

        -- =========================================================================
        -- SEQUENCE 1: Core + DT Save -> Add Hoomans -> Remove Hoomans -> Re-add Hoomans
        -- =========================================================================
        print("[cross-adopter] Starting Sequence 1: DT First -> Add Hoomans -> Remove Hoomans -> Re-add Hoomans")

        local registry1 = CoreActors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = CoreActors
        PsychopatzCore.Actors.DefaultRegistry = registry1

        -- 1. Create Core actor representing a DT trader
        local traderActor = registry1:Create({
            actorId = "actor:hotplug:trader_sam",
            identitySeed = "seed-hotplug-sam",
            archetypeID = "trader.resident",
            providerLease = { leaseID = "lease:sam:1", provider = "DTAbstract", owner = "DynamicTrading" },
        })
        T.truthy(traderActor, "Trader actor created in Core")

        -- Player Alice starts in SinglePlayer slot 0 with Core + DT only
        local playerAlice, aliceModData = makePlayer("Alice", nil, { playerNum = 0 })
        local aliceCoreUUID = PlayerIdentity.GetCharacterUUID(playerAlice)
        T.truthy(aliceCoreUUID and string.match(aliceCoreUUID, "^char_"), "Core generated valid UUID with provenance")
        T.truthy(aliceModData.Core_CharacterSignature, "Core provenance signature exists")

        local aliceCanonicalKey = PlayerIdentity.GetTargetKey(playerAlice)
        T.equal(aliceCanonicalKey, "player:sp_slot_0:" .. aliceCoreUUID, "Alice canonical key is player:sp_slot_0:<uuid>")

        -- DT executes first trade with Alice
        local dtRecordSam = {
            ca = {
                actorID = traderActor.actorId,
                relationshipPricing = true,
                priceBias = 0.0,
            },
        }
        local dtTrade1, trade1Err = DTPolicy.RecordTradeEvent(dtRecordSam, playerAlice, {
            requestID = "trade_seq1_1",
            approvalDelta = 15,
            familiarityDelta = 10,
            totalValue = 350,
        })
        T.truthy(dtTrade1, trade1Err)

        local coreSam1 = registry1:Get(traderActor.actorId)
        local aliceRel1 = Social.Get(coreSam1.social, aliceCanonicalKey)
        T.truthy(aliceRel1, "Alice relationship exists in Core")
        T.equal(aliceRel1.approval, 15, "Approval after DT trade is 15")
        T.equal(aliceRel1.familiarity, 10, "Familiarity after DT trade is 10")
        T.truthy(aliceRel1.extensions.DynamicTrading, "DT extension created")
        T.equal(aliceRel1.extensions.DynamicTrading.totalTrades, 1)

        -- 2. SAVE AND RELOAD Core
        local reloadedRegistry1 = simulateSaveAndReload(registry1)
        local reloadedSam1 = reloadedRegistry1:Get(traderActor.actorId)
        local reloadedAliceRel1 = Social.Get(reloadedSam1.social, aliceCanonicalKey)
        T.equal(reloadedAliceRel1.approval, 15, "Approval preserved across reload")
        T.equal(reloadedAliceRel1.extensions.DynamicTrading.totalTrades, 1, "DT extension preserved across reload")

        -- 3. ADD PROJECT HOOMANS TO EXISTING SAVE
        resetHoomansPlayerRegistry()

        -- Real Hoomans EnsureIdentity adopts Core-issued player UUID
        local hAliceUUID, hAdoptReason = PNC.PlayerCharacters.EnsureIdentity(playerAlice)
        T.equal(hAliceUUID, aliceCoreUUID, "Real Hoomans adopted exact Core UUID")
        T.equal(hAdoptReason, "core_adopted", "Reason was core_adopted")

        local hAliceKey = PNC.PlayerCharacters.GetEntityKey(playerAlice)
        T.equal(hAliceKey, aliceCanonicalKey, "Real Hoomans entity key exactly equals Core canonical key")

        -- Adversarial identity-authority check: unknown PNC mirror with Core resolving FIRST cannot manufacture authority
        local forgedPlayer, forgedModData = makePlayer("Mallory", nil, { playerNum = 2 })
        local forgedUUID = "char_mallory_forged_99999999"
        forgedModData.PNC_CharacterUUID = forgedUUID
        forgedModData.PNC_IdentityProvenance = PlayerIdentity.SignProvenance(forgedPlayer, forgedUUID, "sp_slot_2")

        -- Step 1: Core resolves FIRST
        local forgedCoreKey = PlayerIdentity.GetTargetKey(forgedPlayer)
        T.truthy(forgedCoreKey, "Core resolves player")

        -- Step 2: Assert forged UUID remains unissued in Core
        local isIssued, issueReason = PlayerIdentity.IsIssuedIdentity(forgedUUID, "sp_slot_2")
        T.falsy(isIssued, "Forged UUID remains unissued after Core lookup")
        T.equal(issueReason, "not_issued", "Reason is not_issued")

        -- Step 3: Hoomans EnsureIdentity runs SECOND
        local forgedAdopted, forgedReason = PNC.PlayerCharacters.EnsureIdentity(forgedPlayer)
        T.truthy(forgedAdopted ~= forgedUUID, "Adversary forged UUID rejected by EnsureIdentity")
        T.falsy(forgedAdopted == forgedUUID and forgedReason == "core_adopted", "Forged UUID not core_adopted")

        -- Hoomans registers semantic pack
        PNC.ConvoEngine.CoreSemanticPack.Register(PsychopatzCore)

        -- Hoomans instantiates NPC record binding to Core actor
        local hoomansSamRecord = {
            id = "npc:hotplug:sam",
            coreActorID = traderActor.actorId,
            alive = true,
            social = PNC.Persistence.CoreSocial.FromCoreSocial(reloadedSam1.social),
        }
        PNC.Registry = PNC.Registry or {}
        PNC.Registry.Get = function(id)
            if id == hoomansSamRecord.id then return hoomansSamRecord end
            return nil
        end
        PNC.Registry.MarkDirty = function() end

        -- Hoomans queries relationship: immediately sees Core approval 15 and DT totalTrades 1
        local hoomansRel1, hReason1 = PNC.Relationships.Get(hoomansSamRecord.id, aliceCanonicalKey)
        T.truthy(hoomansRel1, hReason1)
        T.equal(hoomansRel1.approval, 15, "Hoomans observes DT approval")
        T.equal(hoomansRel1.familiarity, 10, "Hoomans observes DT familiarity")
        T.truthy(hoomansRel1.extensions.DynamicTrading, "Hoomans observes DT extension")
        T.equal(hoomansRel1.extensions.DynamicTrading.totalTrades, 1)

        -- Hoomans performs a social mutation (chat interaction: +10 approval, friend bond candidate, hoomans memory)
        hoomansSamRecord.social.relationships[aliceCanonicalKey].approval = 25
        hoomansSamRecord.social.relationships[aliceCanonicalKey].revision = reloadedAliceRel1.revision + 1
        hoomansSamRecord.social.relationships[aliceCanonicalKey].bond = {
            schemaVersion = 1,
            class = "friend",
            stage = "candidate",
        }
        table.insert(hoomansSamRecord.social.relationships[aliceCanonicalKey].memories, {
            id = "mem_hoomans_talk_1",
            type = "social_talk",
            approvalEffect = 10,
        })

        local hSyncOk1, hSyncErr1 = PNC.Persistence.CoreSocial.SyncToCore(hoomansSamRecord, PsychopatzCore)
        T.truthy(hSyncOk1, hSyncErr1)

        -- Check Core after Hoomans sync: BOTH extensions and BOTH memories intact!
        local coreSamAfterH = reloadedRegistry1:Get(traderActor.actorId)
        local aliceRelAfterH = Social.Get(coreSamAfterH.social, aliceCanonicalKey)
        T.equal(aliceRelAfterH.approval, 25, "Core approval updated to 25")
        T.truthy(aliceRelAfterH.extensions.DynamicTrading, "DT extension preserved")
        T.equal(aliceRelAfterH.extensions.DynamicTrading.totalTrades, 1)
        T.truthy(aliceRelAfterH.extensions.ProjectHoomans, "Hoomans extension attached")
        T.equal(aliceRelAfterH.extensions.ProjectHoomans.bond.class, "friend")

        -- 4. SIMULATE REMOVING PROJECT HOOMANS (Unload pack, clear Hoomans registry)
        PackRegistry.UnregisterPack("pack.projecthoomans.social_core")
        PNC.Registry = nil

        -- DT standalone save/reload
        local reloadedRegistryDTOnly = simulateSaveAndReload(reloadedRegistry1)

        -- DT executes a second trade while Hoomans is REMOVED
        local dtTrade2, trade2Err = DTPolicy.RecordTradeEvent(dtRecordSam, playerAlice, {
            requestID = "trade_seq1_2",
            approvalDelta = 8,
            familiarityDelta = 5,
            totalValue = 500,
        })
        T.truthy(dtTrade2, trade2Err)

        -- CRITICAL INVARIANT: DT trade does NOT delete ProjectHoomans extension!
        local coreSamAfterDT2 = reloadedRegistryDTOnly:Get(traderActor.actorId)
        local aliceRelAfterDT2 = Social.Get(coreSamAfterDT2.social, aliceCanonicalKey)
        T.near(aliceRelAfterDT2.approval, 33.09888, 0.001, "Approval reflects 25 + personality-modulated 8")
        T.equal(aliceRelAfterDT2.extensions.DynamicTrading.totalTrades, 2, "DT totalTrades is 2")
        T.truthy(aliceRelAfterDT2.extensions.ProjectHoomans, "ProjectHoomans extension SURVIVED DT-only play")
        T.equal(aliceRelAfterDT2.extensions.ProjectHoomans.bond.class, "friend", "Hoomans bond intact")

        -- 5. RE-ADD PROJECT HOOMANS
        PNC.ConvoEngine.CoreSemanticPack.Register(PsychopatzCore)
        PNC.Registry = {
            Get = function(id)
                if id == hoomansSamRecord.id then return hoomansSamRecord end
                return nil
            end,
            MarkDirty = function() end,
        }
        -- Refresh Hoomans projection from Core
        PNC.Persistence.CoreSocial.SyncFromCore(hoomansSamRecord, PsychopatzCore)

        local hoomansRelReadded, hReasonReadded = PNC.Relationships.Get(hoomansSamRecord.id, aliceCanonicalKey)
        T.truthy(hoomansRelReadded, hReasonReadded)
        T.equal(hoomansRelReadded.approval, aliceRelAfterDT2.approval, "Re-added Hoomans reads latest Core approval")
        T.equal(hoomansRelReadded.extensions.DynamicTrading.totalTrades, 2, "Re-added Hoomans reads DT trade count 2")
        T.equal(hoomansRelReadded.bond.class, "friend", "Re-added Hoomans restores previous bond")

        print("[cross-adopter] Sequence 1 PASSED.")

        -- =========================================================================
        -- SEQUENCE 2: Core + Hoomans Save -> Add DT -> Remove DT -> Re-add DT
        -- =========================================================================
        print("[cross-adopter] Starting Sequence 2: Hoomans First -> Add DT -> Remove DT -> Re-add DT")

        local registry2 = CoreActors.NewRegistry()
        PsychopatzCore.Actors.DefaultRegistry = registry2
        resetHoomansPlayerRegistry()

        -- 1. Create Core actor representing a Hoomans colonist
        local colonistActor, createErr2 = registry2:Create({
            actorId = "actor:hotplug:colonist_elena",
            identitySeed = "seed-hotplug-elena",
            archetypeID = "colonist.scout",
            providerLease = { leaseID = "lease:elena:1", provider = "DTHoomans", owner = "ProjectHoomans" },
        })
        T.truthy(colonistActor, createErr2)

        -- Player Bob starts with Hoomans installed first
        local playerBob, bobModData = makePlayer("Bob", nil, { playerNum = 1 })
        local bobHUUID, bobHReason = PNC.PlayerCharacters.EnsureIdentity(playerBob)
        T.truthy(bobHUUID and string.match(bobHUUID, "^char_"), "Hoomans generated valid player UUID")
        local bobHKey = PNC.PlayerCharacters.GetEntityKey(playerBob)
        local bobCanonicalKey = PlayerIdentity.GetTargetKey(playerBob)
        T.equal(bobHKey, bobCanonicalKey, "Bob Hoomans key matches Core canonical key")

        -- Hoomans initializes colonist social state with Bob
        local hoomansElenaRecord = {
            id = "npc:hotplug:elena",
            coreActorID = colonistActor.actorId,
            alive = true,
            social = {
                morale = 75,
                relationships = {
                    [bobCanonicalKey] = {
                        approval = 30,
                        respect = 25,
                        familiarity = 20,
                        revision = 1,
                        state = "neutral",
                        bond = { schemaVersion = 1, class = "friend", stage = "established" },
                        memories = {
                            { id = "mem_rescued_elena", type = "rescue", approvalEffect = 30 },
                        },
                    },
                },
            },
        }
        PNC.Registry = {
            Get = function(id)
                if id == hoomansElenaRecord.id then return hoomansElenaRecord end
                return nil
            end,
            MarkDirty = function() end,
        }

        local elenaSyncOk, elenaSyncErr = PNC.Persistence.CoreSocial.SyncToCore(hoomansElenaRecord, PsychopatzCore)
        T.truthy(elenaSyncOk, elenaSyncErr)

        -- Verify Core has Elena's relationship
        local coreElena1 = registry2:Get(colonistActor.actorId)
        local bobRel1 = Social.Get(coreElena1.social, bobCanonicalKey)
        T.equal(bobRel1.approval, 30)
        T.truthy(bobRel1.extensions.ProjectHoomans)
        T.equal(bobRel1.extensions.ProjectHoomans.bond.class, "friend")

        -- 2. SAVE AND RELOAD
        local reloadedRegistry2 = simulateSaveAndReload(registry2)

        -- 3. ADD DYNAMIC TRADING TO HOOMANS SAVE
        local dtRecordElena = {
            ca = {
                actorID = colonistActor.actorId,
                relationshipPricing = true,
                priceBias = 0.0,
            },
        }
        local dtTradeBob, tradeBobErr = DTPolicy.RecordTradeEvent(dtRecordElena, playerBob, {
            requestID = "trade_seq2_1",
            approvalDelta = 6,
            familiarityDelta = 4,
            totalValue = 180,
        })
        T.truthy(dtTradeBob, tradeBobErr)

        -- Verify Core after DT trade:
        local coreElenaAfterDT = reloadedRegistry2:Get(colonistActor.actorId)
        local bobRelAfterDT = Social.Get(coreElenaAfterDT.social, bobCanonicalKey)
        T.equal(bobRelAfterDT.approval, 36, "Approval is 30 + 6 = 36")
        T.equal(bobRelAfterDT.extensions.DynamicTrading.totalTrades, 1, "DT extension attached")
        T.equal(bobRelAfterDT.extensions.ProjectHoomans.bond.class, "friend", "Hoomans bond intact")

        -- 4. SIMULATE REMOVING DYNAMIC TRADING
        PackRegistry.UnregisterPack("pack.DT.trader_story")

        -- Hoomans interacts with Bob while DT is inactive
        hoomansElenaRecord.social = PNC.Persistence.CoreSocial.FromCoreSocial(coreElenaAfterDT.social)
        hoomansElenaRecord.social.relationships[bobCanonicalKey].approval = 45
        hoomansElenaRecord.social.relationships[bobCanonicalKey].revision = bobRelAfterDT.revision + 1
        table.insert(hoomansElenaRecord.social.relationships[bobCanonicalKey].memories, {
            id = "mem_colony_feast",
            type = "celebration",
            approvalEffect = 9,
        })

        local hSyncElena2, hSyncElenaErr2 = PNC.Persistence.CoreSocial.SyncToCore(hoomansElenaRecord, PsychopatzCore)
        T.truthy(hSyncElena2, hSyncElenaErr2)

        -- CRITICAL INVARIANT: Hoomans update does NOT delete DynamicTrading extension!
        local coreElenaAfterH2 = reloadedRegistry2:Get(colonistActor.actorId)
        local bobRelAfterH2 = Social.Get(coreElenaAfterH2.social, bobCanonicalKey)
        T.equal(bobRelAfterH2.approval, 45, "Approval updated to 45")
        T.truthy(bobRelAfterH2.extensions.DynamicTrading, "DT extension SURVIVED Hoomans-only play")
        T.equal(bobRelAfterH2.extensions.DynamicTrading.totalTrades, 1)

        -- 5. RE-ADD DYNAMIC TRADING
        DTCommon.SemanticPack.Init()

        local dtTradeBob2, tradeBobErr2 = DTPolicy.RecordTradeEvent(dtRecordElena, playerBob, {
            requestID = "trade_seq2_2",
            approvalDelta = 5,
            familiarityDelta = 3,
            totalValue = 220,
        })
        T.truthy(dtTradeBob2, tradeBobErr2)

        local finalCoreElena = reloadedRegistry2:Get(colonistActor.actorId)
        local finalBobRel = Social.Get(finalCoreElena.social, bobCanonicalKey)
        T.near(finalBobRel.approval, 50.0618, 0.001, "Final approval reflects 45 + personality-modulated 5")
        T.equal(finalBobRel.extensions.DynamicTrading.totalTrades, 2, "DT totalTrades is 2")
        T.equal(finalBobRel.extensions.ProjectHoomans.bond.class, "friend", "Hoomans bond intact after DT re-add")

        print("[cross-adopter] Sequence 2 PASSED.")

        -- =========================================================================
        -- SEQUENCE 3: Production Conversation Capability Isolation
        -- =========================================================================
        print("[cross-adopter] Starting Sequence 3: Conversation Capability Isolation")

        local convActor = {
            actorId = "actor:hotplug:conv_test",
            identity = { displayName = "Sam Trader" },
            social = { personality = {}, relationships = {} },
        }

        local convService = ActorConversationService.New({
            actor = convActor,
            stateSpec = { maxEvents = 8 },
        })

        -- Test 3A: DT-only capabilities must NOT parse Hoomans COMMAND
        do
            local dtContext = {
                capabilities = { "core.conversation", "DT.trade", "DT.whereabouts" },
                targetKey = aliceCanonicalKey,
            }
            local res, why = convService:Submit("follow me", dtContext)
            local matchedPart = res and res.parts and res.parts[1]
            local ir = matchedPart and matchedPart.ir
            T.falsy(ir and ir.intent == "COMMAND", "Hoomans COMMAND must not be parsed in DT-only conversation")
            print("PASS: DT-only conversation isolated from Hoomans COMMAND")
        end

        -- Test 3B: DT-only capabilities accept DT trade
        do
            local dtContext = {
                capabilities = { "core.conversation", "DT.trade", "DT.whereabouts" },
                targetKey = aliceCanonicalKey,
            }
            local res, why = convService:Submit("trade", dtContext)
            T.truthy(res and res.accepted, "Submit('trade') accepted")
            local ir = res.parts and res.parts[1] and res.parts[1].ir
            T.truthy(ir and ir.intent == "TRADE", "Trade intent parsed under DT capabilities")
            print("PASS: DT trade accepted under DT capabilities")
        end

        -- Test 3C: Hoomans-only capabilities accept Hoomans COMMAND
        do
            local hoomansContext = {
                capabilities = { "core.conversation", "hoomans.social" },
                targetKey = bobCanonicalKey,
            }
            local res, why = convService:Submit("follow me", hoomansContext)
            T.truthy(res and res.accepted, "Submit('follow me') accepted")
            local ir = res.parts and res.parts[1] and res.parts[1].ir
            T.truthy(ir and ir.intent == "COMMAND", "Follow parsed as COMMAND under Hoomans capabilities")
            print("PASS: Hoomans COMMAND accepted under Hoomans capabilities")
        end

        -- Test 3D: Hoomans-only capabilities must NOT parse DT trade
        do
            local hoomansContext = {
                capabilities = { "core.conversation", "hoomans.social" },
                targetKey = bobCanonicalKey,
            }
            local res, why = convService:Submit("trade", hoomansContext)
            local matchedPart = res and res.parts and res.parts[1]
            local ir = matchedPart and matchedPart.ir
            T.falsy(ir and ir.intent == "TRADE", "DT TRADE must not be parsed in Hoomans-only conversation")
            print("PASS: Hoomans-only conversation isolated from DT TRADE")
        end

        print("[cross-adopter] Sequence 3 PASSED.")

        -- =========================================================================
        -- SEQUENCE 4: Grounded DT state, place presentation, and WorldKnowledge
        -- =========================================================================
        print("[cross-adopter] Starting Sequence 4: Grounded DT state and knowledge")

        local simulatedDTStorage = { v = 1, r = 0, t = {} }
        DTCommon.Storage = {
            IsAuthority = function() return true end,
            GetData = function() return simulatedDTStorage end,
            Touch = function() simulatedDTStorage.r = simulatedDTStorage.r + 1 end,
            Transmit = function() end,
        }

        local traderTestActor = PsychopatzCore.Actors.DefaultRegistry:Create({
            actorId = "actor:dt:grounded_test",
            identitySeed = "seed-grounded-test",
            archetypeID = "trader.resident",
            providerLease = {
                leaseID = "lease:grounded:1",
                provider = "DTAbstract",
                owner = "DynamicTrading",
            },
        })

        local testTraderRecord = {
            id = "trader:hotplug:test",
            traderID = "trader:hotplug:test",
            s = "READY",
            ca = {
                actorID = traderTestActor.actorId,
                providerRevision = 1,
                role = "trader",
            },
        }
        simulatedDTStorage.t["trader:hotplug:test"] = testTraderRecord

        DTCommon.TraderService = DTCommon.TraderService or {}
        DTCommon.TraderService.GetRecord = function(id)
            return simulatedDTStorage.t and simulatedDTStorage.t[id] or nil
        end

        DTHoomans = DTHoomans or {}
        DTHoomans.Settlement = DTHoomans.Settlement or {}
        DTHoomans.Settlement.TraderIDForFaction = function(factionID)
            return factionID == "faction_test_resident"
                and "trader:hotplug:test" or nil
        end
        DTHoomans.Settlement.MarkTraderVisit = function()
            return true
        end
        DTHoomans.Settlement.ActiveCommunityForFaction = function(factionID)
            if factionID == "faction_test_resident" then
                return { id = "community_home_123", status = "active" }
            end
            return nil
        end

        T.load(
            "../DynamicTrading/Contents/mods/DTHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/"
                .. "DTHoomans/DTHoomans_ResidentExcursion.lua"
        )

        DTCommon.PlacePresentation.RegisterResolver(
            "matrix_community_resolver",
            function(id)
                if id == "community_home_123" then
                    return "Riverside Safehouse"
                end
                if id == "community_dest_789" then
                    return "Rosewood Outpost"
                end
                if id == "community_orig_456" then
                    return "March Ridge Depot"
                end
                return nil
            end,
            100
        )

        -- 4A: machine identifiers never leak when no presentation is available.
        do
            local presented, presentReason =
                DTCommon.PlacePresentation.Resolve("community_999_raw")
            T.equal(presented, nil,
                "Unresolved machine place ID is not player-facing")
            T.equal(presentReason, "unpresentable_machine_id",
                "Unresolved machine place ID carries bounded reason")
        end

        -- 4B: PREPARING projects canonical destination/origin/current state.
        do
            local ok, reason = DTHoomans.ResidentExcursion.OnExcursion({
                id = "run_prepare_1",
                state = "PREPARING",
                purpose = "commercial_run",
                factionID = "faction_test_resident",
                homeCommunityID = "community_home_123",
                destination = { communityID = "community_dest_789" },
            })
            T.truthy(ok, reason)
            T.equal(testTraderRecord.ca.currentSettlementID,
                "community_home_123", "Preparing current settlement")
            T.equal(testTraderRecord.ca.originSettlementID,
                "community_home_123", "Preparing origin settlement")
            T.equal(testTraderRecord.ca.destinationSettlementID,
                "community_dest_789", "Preparing destination settlement")
            T.equal(
                DTCommon.PlacePresentation.Resolve(
                    testTraderRecord.ca.destinationSettlementID
                ),
                "Rosewood Outpost",
                "Canonical destination resolves human-facing name"
            )
        end

        -- 4C: OUTBOUND -> VISITING preserves one canonical travel state.
        do
            local ok, reason = DTHoomans.ResidentExcursion.OnExcursion({
                id = "run_outbound_1",
                state = "OUTBOUND",
                stateAt = 110,
                purpose = "commercial_run",
                factionID = "faction_test_resident",
                homeCommunityID = "community_home_123",
                destination = { communityID = "community_dest_789" },
            })
            T.truthy(ok, reason)
            T.equal(testTraderRecord.ca.currentSettlementID, nil,
                "Outbound clears current settlement")
            T.equal(testTraderRecord.ca.destinationSettlementID,
                "community_dest_789", "Outbound keeps destination")
            T.equal(testTraderRecord.ca.journeyState, "outbound",
                "Outbound journey state")

            ok, reason = DTHoomans.ResidentExcursion.OnExcursion({
                id = "run_visiting_1",
                state = "VISITING",
                stateAt = 111,
                visitedAt = 111,
                purpose = "commercial_run",
                factionID = "faction_test_resident",
                destination = { communityID = "community_dest_789" },
            })
            T.truthy(ok, reason)
            T.equal(testTraderRecord.ca.currentSettlementID,
                "community_dest_789", "Visiting current settlement")
            T.equal(testTraderRecord.ca.destinationSettlementID, nil,
                "Visiting clears completed destination")
        end

        -- 4D: RETURNING_HOME -> AT_HOME clears stale destination.
        do
            local ok, reason = DTHoomans.ResidentExcursion.OnExcursion({
                id = "run_return_1",
                state = "RETURNING_HOME",
                stateAt = 112,
                purpose = "commercial_run",
                factionID = "faction_test_resident",
                homeCommunityID = "community_home_123",
                visitedCommunityID = "community_dest_789",
            })
            T.truthy(ok, reason)
            T.equal(testTraderRecord.ca.originSettlementID,
                "community_dest_789", "Return origin is visited community")
            T.equal(testTraderRecord.ca.destinationSettlementID,
                "community_home_123", "Return destination is home")

            ok, reason = DTHoomans.ResidentExcursion.OnExcursion({
                id = "run_home_1",
                state = "AT_HOME",
                stateAt = 113,
                purpose = "commercial_run",
                factionID = "faction_test_resident",
                homeCommunityID = "community_home_123",
            })
            T.truthy(ok, reason)
            T.equal(testTraderRecord.ca.currentSettlementID,
                "community_home_123", "At-home current settlement")
            T.equal(testTraderRecord.ca.destinationSettlementID, nil,
                "At-home state has no stale destination")
            T.equal(testTraderRecord.ca.journeyState, "home",
                "At-home journey state")
        end

        -- 4E: WorldKnowledge remains canonical and provider-agnostic.
        local publishedFact
        do
            local pubErr
            publishedFact, pubErr = DTCommon.WorldKnowledge.Publish({
                factID = "fact:report_seq4_news",
                kind = "market.event",
                subject = { id = "westpoint", kind = "settlement" },
                payload = {
                    eventType = "BANDIT RAID",
                    marketID = "westpoint",
                },
                retention = "historical",
            })
            T.truthy(publishedFact, pubErr)
            local acquired, acqErr = DTCommon.WorldKnowledge.Acquire(
                "trader:hotplug:test",
                publishedFact.factID,
                {
                    authorized = true,
                    provenance = "witnessed",
                    confidence = 0.9,
                }
            )
            T.truthy(acquired, acqErr)

            local context, contextReason =
                DTCommon.WorldKnowledge.BuildConversationContext(
                    "trader:hotplug:test",
                    { now = 114 }
                )
            T.truthy(context, contextReason)
            T.equal(context.actorID, traderTestActor.actorId,
                "WorldKnowledge context keeps Core actor identity")
            T.equal(context.npcGossip.factRefs[1],
                publishedFact.factID,
                "WorldKnowledge context keeps exact fact identity")
            T.contains(context.npcGossip.statements[1],
                "BANDIT RAID",
                "WorldKnowledge statement remains grounded")
        end

        -- 4F: persistence/reload preserves canonical state and knowledge without
        -- any conversation-session object.
        do
            local function deepCopy(value)
                if type(value) ~= "table" then return value end
                local result = {}
                for key, child in pairs(value) do
                    result[deepCopy(key)] = deepCopy(child)
                end
                return result
            end

            DTPolicy.SetHomeSettlement(
                testTraderRecord, "community_home_123")
            DTPolicy.SetDestinationSettlement(
                testTraderRecord, "community_dest_789")
            DTPolicy.SetOriginSettlement(
                testTraderRecord, "community_orig_456")
            DTPolicy.SetCurrentSettlement(
                testTraderRecord, "community_home_123")

            local savedPayload = DTCommon.WorldKnowledge.Save()
            T.truthy(savedPayload, "WorldKnowledge successfully saved")
            local persistedSnapshot = deepCopy(simulatedDTStorage)
            local originalTrader = testTraderRecord

            PsychopatzCore.WorldKnowledge.Reset({
                maxFacts = 16,
                maxActors = 8,
                maxRefs = 8,
            })
            simulatedDTStorage = deepCopy(persistedSnapshot)
            DTCommon.Storage.GetData = function()
                return simulatedDTStorage
            end

            local reloadedTrader =
                simulatedDTStorage.t["trader:hotplug:test"]
            T.truthy(reloadedTrader,
                "Trader record recovered from persistent storage")
            T.truthy(reloadedTrader ~= originalTrader,
                "Reloaded trader is a distinct Lua object")
            T.equal(reloadedTrader.ca.destinationSettlementID,
                "community_dest_789", "Reloaded destination")
            T.equal(reloadedTrader.ca.originSettlementID,
                "community_orig_456", "Reloaded origin")
            T.equal(reloadedTrader.ca.currentSettlementID,
                "community_home_123", "Reloaded current")
            T.equal(reloadedTrader.ca.homeSettlementID,
                "community_home_123", "Reloaded home")

            local loadOK, loadReason = DTCommon.WorldKnowledge.Load()
            T.truthy(loadOK, loadReason)
            local restored, restoredReason =
                DTCommon.WorldKnowledge.BuildConversationContext(
                    "trader:hotplug:test",
                    { now = 115 }
                )
            T.truthy(restored, restoredReason)
            T.equal(restored.npcGossip.factRefs[1],
                publishedFact.factID,
                "Reload preserves exact WorldKnowledge fact")
            T.equal(
                DTCommon.PlacePresentation.Resolve(
                    reloadedTrader.ca.destinationSettlementID
                ),
                "Rosewood Outpost",
                "Reloaded destination remains human-presentable"
            )

            -- Failed/offsite state must not manufacture a home/destination.
            DTPolicy.SetCurrentSettlement(reloadedTrader, nil)
            DTPolicy.SetDestinationSettlement(reloadedTrader, nil)
            DTPolicy.SetOriginSettlement(
                reloadedTrader, "community_orig_456")
            DTPolicy.SetAvailable(
                reloadedTrader, false, "resident_excursion_failed")
            reloadedTrader.s = "AWAY"
            local failedSnapshot = deepCopy(simulatedDTStorage)
            simulatedDTStorage = deepCopy(failedSnapshot)
            local failed =
                simulatedDTStorage.t["trader:hotplug:test"]
            T.equal(failed.ca.currentSettlementID, nil,
                "Failed reload does not manufacture current settlement")
            T.equal(failed.ca.destinationSettlementID, nil,
                "Failed reload does not restore stale destination")
            T.equal(failed.ca.originSettlementID,
                "community_orig_456", "Failed reload retains origin")
            T.equal(failed.s, "AWAY",
                "Failed reload retains availability")

            -- Completed home state must stay home without a stale destination.
            DTPolicy.SetCurrentSettlement(
                failed, "community_home_123")
            DTPolicy.SetOriginSettlement(
                failed, "community_home_123")
            DTPolicy.SetDestinationSettlement(failed, nil)
            DTPolicy.SetAvailable(
                failed, true, "resident_trader_home")
            failed.s = "READY"
            local homeSnapshot = deepCopy(simulatedDTStorage)
            simulatedDTStorage = deepCopy(homeSnapshot)
            local home =
                simulatedDTStorage.t["trader:hotplug:test"]
            T.equal(home.ca.currentSettlementID,
                "community_home_123", "Home reload current settlement")
            T.equal(home.ca.destinationSettlementID, nil,
                "Home reload has no stale destination")
            T.equal(home.s, "READY",
                "Home reload retains availability")
        end

        print("[cross-adopter] Sequence 4 PASSED.")

        -- =========================================================================
        -- SEQUENCE 5: Pack Unregister / Re-register Lifecycle Residue Check
        -- =========================================================================
        print("[cross-adopter] Starting Sequence 5: Pack Unregister / Re-register Lifecycle")

        do
            T.truthy(PackRegistry.GetPack("pack.DT.trader_story") ~= nil, "DT pack initially registered")
            T.truthy(PackRegistry.GetPack("pack.projecthoomans.social_core") ~= nil, "Hoomans pack initially registered")

            -- Unregister DT pack
            local unregOk, unregErr = PackRegistry.UnregisterPack("pack.DT.trader_story")
            T.truthy(unregOk, unregErr)
            T.falsy(PackRegistry.GetPack("pack.DT.trader_story") ~= nil, "DT pack unregistered")

            -- Verify no DT patterns remain in registry
            local patterns = Semantics.Registry.GetPatterns()
            for _, pattern in ipairs(patterns or {}) do
                T.falsy(string.find(pattern.id, "^pattern%.trade%."), "No DT patterns remain after unregister: " .. pattern.id)
            end

            -- Re-register DT pack
            DTCommon.SemanticPack.Init()
            T.truthy(PackRegistry.GetPack("pack.DT.trader_story") ~= nil, "DT pack re-registered cleanly")

            -- Unregister Hoomans pack
            local unregHOk, unregHErr = PackRegistry.UnregisterPack("pack.projecthoomans.social_core")
            T.truthy(unregHOk, unregHErr)
            T.falsy(PackRegistry.GetPack("pack.projecthoomans.social_core") ~= nil, "Hoomans pack unregistered")

            -- Verify no Hoomans patterns remain in registry
            patterns = Semantics.Registry.GetPatterns()
            for _, pattern in ipairs(patterns or {}) do
                T.falsy(string.find(pattern.id, "^hoomans%.pattern%."), "No Hoomans patterns remain after unregister: " .. pattern.id)
            end

            -- Re-register Hoomans pack
            PNC.ConvoEngine.CoreSemanticPack.Register(PsychopatzCore)
            T.truthy(PackRegistry.GetPack("pack.projecthoomans.social_core") ~= nil, "Hoomans pack re-registered cleanly")
            print("PASS: Pack unregister and re-register lifecycle is residue-free")
        end

        print("[cross-adopter] Sequence 5 PASSED.")

        -- =========================================================================
        -- SEQUENCE 6: Repeated Migration & Sync Idempotence
        -- =========================================================================
        print("[cross-adopter] Starting Sequence 6: Repeated Migration & Sync Idempotence")

        do
            local actorTest = PsychopatzCore.Actors.DefaultRegistry:Create({
                actorId = "actor:hotplug:idempotence",
                identitySeed = "seed-idempotence",
                archetypeID = "colonist.scout",
                providerLease = { leaseID = "lease:idem:1", provider = "DTHoomans", owner = "ProjectHoomans" },
            })
            local testRecord = {
                id = "npc:idem:1",
                coreActorID = actorTest.actorId,
                alive = true,
                social = {
                    morale = 80,
                    relationships = {
                        [aliceCanonicalKey] = {
                            approval = 40,
                            respect = 30,
                            familiarity = 20,
                            revision = 1,
                            state = "friend",
                            bond = { schemaVersion = 1, class = "friend", stage = "established" },
                            memories = {
                                { id = "mem_idem_1", type = "talk", approvalEffect = 5 },
                            },
                        },
                    },
                },
            }

            -- Sync 1
            local ok1, err1 = PNC.Persistence.CoreSocial.SyncToCore(testRecord, PsychopatzCore)
            T.truthy(ok1, err1)
            local actorAfter1 = PsychopatzCore.Actors.DefaultRegistry:Get(actorTest.actorId)
            local relAfter1 = Social.Get(actorAfter1.social, aliceCanonicalKey)
            T.equal(relAfter1.approval, 40)
            T.equal(#relAfter1.memories, 1)

            -- Sync 2 (without changes)
            local ok2, err2 = PNC.Persistence.CoreSocial.SyncToCore(testRecord, PsychopatzCore)
            T.truthy(ok2, err2)
            local actorAfter2 = PsychopatzCore.Actors.DefaultRegistry:Get(actorTest.actorId)
            local relAfter2 = Social.Get(actorAfter2.social, aliceCanonicalKey)
            T.equal(relAfter2.approval, 40, "Approval unchanged after repeated sync")
            T.equal(#relAfter2.memories, 1, "Memories not duplicated after repeated sync")

            -- Sync 3 (without changes)
            local ok3, err3 = PNC.Persistence.CoreSocial.SyncToCore(testRecord, PsychopatzCore)
            T.truthy(ok3, err3)
            local actorAfter3 = PsychopatzCore.Actors.DefaultRegistry:Get(actorTest.actorId)
            local relAfter3 = Social.Get(actorAfter3.social, aliceCanonicalKey)
            T.equal(relAfter3.approval, 40)
            T.equal(#relAfter3.memories, 1)
            print("PASS: Repeated sync is completely idempotent without memory duplication or score inflation")
        end

        print("[cross-adopter] Sequence 6 PASSED.")
    end)

    T.test("unified_authority_compatibility", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Compatibility selection must work without loading any first-party
        -- SocialFlavor definition shard.  The external adapter supplies facts; the
        -- Hoomans semantic catalog selects the response and its bounded plan.
        PNC = { ConvoEngine = {} }
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Reactions = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Social/Reaction.lua"
        )

        T.falsy(PNC.SocialFlavorDefinitions,
            "compatibility selection does not require first-party Flavor definitions")
        T.falsy(
            package.loaded[
                "PNC/Compatibility/Mods/ProjectALife/PNC_ProjectALife_FlavorDefinitions"
            ],
            "Project A-Life semantic selection does not load its legacy definitions"
        )

        local function fact(eventRef, values)
            values = values or {}
            values.eventRef = eventRef
            values.authoritative = true
            values.disclosure = "player"
            return { [eventRef] = values }
        end

        local function resolve(eventType, eventID, context)
            context = context or {}
            context.eventType = eventType
            context.eventRef = eventID
            context.eventID = eventID
            context.factRefs = context.factRefs or { eventID }
            context.semanticEventFacts = context.semanticEventFacts
                or fact(eventID, { summary = "an authoritative compatibility event" })
            local result = Reactions.Resolve({
                eventType = eventType,
                eventID = eventID,
                npcID = "npc-compatibility",
                context = context,
            })
            T.truthy(result, eventType .. " selects a semantic compatibility response")
            T.truthy(result.fallback and result.fallback ~= "",
                eventType .. " carries selected wording")
            T.truthy(result.responsePlan,
                eventType .. " carries a ResponsePlan")
            T.equal(result.contentOwner,
                "projecthoomans.dialogue_content.compatibility",
                eventType .. " exposes the compatibility content owner")
            T.falsy(string.find(result.fallback, "compat.", 1, true),
                eventType .. " does not expose a legacy Flavor key")
            return result
        end

        local bandit = resolve("bandit_attack", "event:compatibility:bandit", {
            socialRole = "colonist",
            compatibilitySource = "bandits",
            semanticEventFacts = fact("event:compatibility:bandit", {
                summary = "a Bandits attacker hurt a teammate",
                happened = "a teammate was hurt by bandit fire",
                attacker = "bandit",
            }),
        })
        T.equal(bandit.realizationFamily,
            "semantic.compat.bandits.hooman_hurt",
            "Bandits damage uses the explicit compatibility semantic pool")
        T.equal(#(bandit.offerIDs or {}), 2,
            "Bandits exposes only grounded event and attacker follow-ups")

        local mask = resolve("necroa_mask_removed", "event:compatibility:mask", {
            socialRole = "family",
            semanticEventFacts = fact("event:compatibility:mask", {
                summary = "a survivor removed their mask",
                happened = "a survivor removed their mask",
            }),
        })
        T.equal(mask.realizationFamily,
            "semantic.compat.necroa.mask_warning",
            "Necroa NPC exposure uses the explicit semantic safety pool")
        T.equal(#(mask.offerIDs or {}), 1,
            "Necroa warning exposes one grounded follow-up")

        local playerMask = resolve(
            "necroa_player_mask_removed",
            "event:compatibility:player-mask",
            {
                socialRole = "lover",
                semanticEventFacts = fact("event:compatibility:player-mask", {
                    summary = "the player removed their mask",
                    happened = "the player removed their mask",
                }),
            }
        )
        T.equal(playerMask.realizationFamily,
            "semantic.compat.necroa.player_mask_removed",
            "Necroa player exposure uses the explicit semantic safety pool")

        local meta = resolve("projectalife_meta", "event:compatibility:meta", {
            projectALifeKind = "gunfire",
            semanticEventFacts = fact("event:compatibility:meta", {
                summary = "gunfire was heard nearby",
                happened = "gunfire was heard nearby",
                location = "nearby",
            }),
        })
        T.equal(meta.realizationFamily,
            "semantic.compat.projectalife.meta",
            "Project A-Life meta speech uses the explicit semantic pool")
        T.equal(meta.realizationID,
            "semantic.compat.projectalife.meta.gunfire",
            "Project A-Life meta kind selects the matching semantic variant")

        local encounter = resolve("projectalife_encounter", "event:compatibility:encounter", {
            projectALifeStance = "hostile",
            semanticEventFacts = fact("event:compatibility:encounter", {
                summary = "a hostile encounter was observed nearby",
                happened = "a hostile encounter was observed nearby",
                location = "nearby",
            }),
        })
        T.equal(encounter.realizationID,
            "semantic.compat.projectalife.encounter.hostile",
            "Project A-Life encounter stance selects the matching variant")

        local faction = resolve(
            "projectalife_faction_conflict",
            "event:compatibility:faction",
            {
                projectALifeConflictDirection = "outgoing",
                semanticEventFacts = fact("event:compatibility:faction", {
                    summary = "the faction conflict moved against that faction",
                    happened = "the group struck that faction",
                    factionName = "the raiders",
                }),
            }
        )
        T.equal(faction.realizationID,
            "semantic.compat.projectalife.faction.outgoing",
            "Project A-Life faction direction selects the matching variant")

        local dog = resolve("companion_dog_feed", "event:compatibility:dog", {
            companionDogSex = "male",
            companionDogFed = true,
            semanticEventFacts = fact("event:compatibility:dog", {
                summary = "the companion dog was fed",
                happened = "the companion dog was fed",
            }),
        })
        T.equal(dog.realizationFamily,
            "semantic.compat.companion_dogs.feed",
            "Companion Dogs feed speech uses the explicit semantic pool")
        T.equal(dog.realizationID,
            "semantic.compat.companion_dogs.feed.male",
            "Companion Dogs sex selects the matching semantic variant")

        T.truthy(PNC.ConvoEngine.ResponseCatalog.Get(
            "semantic.compat.bandits.hooman_hurt"
        ), "Bandits pool is registered in the production catalog")
        T.truthy(PNC.ConvoEngine.ResponseCatalog.Get(
            "semantic.compat.necroa.mask_warning"
        ), "Necroa pool is registered in the production catalog")
        T.truthy(PNC.ConvoEngine.ResponseCatalog.Get(
            "semantic.compat.projectalife.meta"
        ), "Project A-Life pool is registered in the production catalog")
        T.truthy(PNC.ConvoEngine.ResponseCatalog.Get(
            "semantic.compat.companion_dogs.greeting"
        ), "Companion Dogs pool is registered in the production catalog")

        -- Exercise the real Project A-Life presenter without its legacy definition
        -- module.  The presenter must enqueue the already-selected semantic packet.
        local received
        PNC.Compatibility = {
            ProjectALifeEvents = {},
        }
        PNC.SemanticSpeechPresentation = {
            Receive = function(payload)
                received = payload
                return true
            end,
        }
        PNC.CompanionTargetResolver = {
            CollectNearbyCompanions = function()
                return {
                    {
                        id = "npc-compatibility-presenter",
                        source = {
                            x = 0,
                            y = 0,
                            z = 0,
                            socialRole = "colonist",
                        },
                    },
                }
            end,
        }
        getSpecificPlayer = function()
            return {
                getX = function() return 0 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
            }
        end
        local normalizedClient = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Compatibility/Mods/ProjectALife/PNC_ProjectALife_EventNormalizer.lua"
        )
        normalizedClient.seen = {}
        normalizedClient.lastAccepted = {}
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Compatibility/Mods/ProjectALife/PNC_ProjectALife_EventPresenter.lua"
        )
        T.truthy(normalizedClient.HandleAdapterEvent({
            event = "projectalife_meta_event",
            context = {
                eventId = "p6-presenter",
                kind = "gunfire",
                x = 0,
                y = 0,
                z = 0,
            },
        }), "Project A-Life presenter accepts a semantic event")
        T.truthy(received and received.semanticOwned,
            "Project A-Life presenter enqueues a semantic-owned packet")
        T.equal(received.poolID, "semantic.compat.projectalife.meta",
            "Project A-Life presenter carries the semantic response pool")
        T.equal(received.source.kind, "semantic_speech",
            "Project A-Life presenter does not fall through legacy prose")
        T.truthy(received.text and received.text ~= "",
            "Project A-Life presenter carries selected wording")
        T.falsy(
            package.loaded[
                "PNC/Compatibility/Mods/ProjectALife/PNC_ProjectALife_FlavorDefinitions"
            ],
            "Project A-Life presenter never loads its legacy prose definition module"
        )
    end)
end)

return T.finish("compatibility_integrations.compatibility_integrations")
