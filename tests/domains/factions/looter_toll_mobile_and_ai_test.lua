-- Domain test suite: Staged Actor-Agnostic  Dialogue Looter Tolls (Player + Companion Hold-Fire
-- + Neutral NPCs/Teams + MarketSense Tribute + Timeout & Flee Aggro Escalation).
-- @allow-fault-injection: isolated faction toll harness stubs
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function bootstrapTollEnv()
    for k in pairs(package.loaded) do
        if type(k) == "string" and string.sub(k, 1, 4) == "PNC/" then
            package.loaded[k] = nil
        end
    end

    local nowVal = 5000
    local worldAge = 10.0
    local sent = {}
    local beats = {}
    local wars = {}
    local pacifications = {}
    local records = {}
    local players = {}

    PsychopatzCore = {
        RuntimeRole = {
            AllowsServerCode = function() return true end,
            HasServerAuthority = function() return true end,
        },
    }

    getGameTime = function()
        return { getWorldAgeHours = function() return worldAge end }
    end

    MarketSense = {
        GetPriceDetails = function(fullType)
            if fullType == "Base.Jacket_Leather" then return { finalPrice = 85 } end
            if fullType == "Base.AssaultRifle" then return { finalPrice = 150 } end
            return { finalPrice = 15 }
        end,
    }

    PNC = {
        Const = {
            MODULE = "PNC",
            CMD_FACTION_TOLL = "FactionToll",
            CMD_FACTION_TOLL_RESPONSE = "FactionTollResponse",
            PRESENCE_LIVE = "live",
            ATTACK_TYPE_NONE = "none",
            TACTICAL_CLASS_HOSTILE = "hostile",
            TACTICAL_CLASS_NEUTRAL = "neutral",
            TACTICAL_CLASS_COLONIST = "colonist",
        },
        Types = {
            ResolveTacticalClass = function(r) return r and r.tacticalClass or "neutral" end,
        },
        Core = {
            Now = function() return nowVal end,
            ForEachPlayer = function(fn)
                for i = 1, #players do fn(players[i]) end
            end,
        },
        Network = {
            SendToPlayer = function(player, cmd, payload)
                sent[#sent + 1] = { player = player, cmd = cmd, payload = payload }
                return true
            end,
        },
        PlayerCharacters = {
            GetEntityKey = function(p) return "player:" .. tostring(p._username or "hero") end,
        },
        Registry = {
            Data = records,
            Get = function(id) return records[tostring(id)] end,
            ForEachLive = function(fn)
                for _, r in pairs(records) do
                    if r.presenceState == "live" then fn(r) end
                end
            end,
        },
        Communities = {
            List = function() return {} end,
        },
        Factions = {
            Registry = { byID = {} },
            GetFactionID = function(rec) return rec and rec.factionID or nil end,
            GetDiplomacyFactionForPlayerKey = function() return { id = "fac_player", name = "Player" } end,
            IsTerritorialTollFaction = function(f)
                return type(f) == "table" and f.archetypeID == "looter"
                    and type(f.tags) == "table" and f.tags.territorialToll == true
            end,
            IsMobileTollFaction = function(f)
                return type(f) == "table" and f.archetypeID == "looter"
                    and (type(f.tags) == "table" and f.tags.mobileToll == true or type(f.mobile) == "table")
            end,
            IsLooterTollFaction = function(f)
                return PNC.Factions.IsTerritorialTollFaction(f) or PNC.Factions.IsMobileTollFaction(f)
            end,
            AreAtWar = function(a, b) return wars[tostring(a) .. "|" .. tostring(b)] == true end,
            AreAllied = function() return false end,
            GetPlayerPacification = function(fid, pkey, at)
                local untilH = pacifications[tostring(fid) .. "|" .. tostring(pkey)]
                return (untilH and untilH > at) and { untilWorldAgeHours = untilH } or nil
            end,
            PacifyForPlayer = function(fid, pkey, opts)
                pacifications[tostring(fid) .. "|" .. tostring(pkey)] = (opts.worldAgeHours or worldAge) + (opts.durationHours or 24)
                return true
            end,
            DeclareWar = function(a, b)
                wars[tostring(a) .. "|" .. tostring(b)] = true
                wars[tostring(b) .. "|" .. tostring(a)] = true
                return true
            end,
        },
        ConvoEngine = {
            DialogueBeats = {
                Emit = function(id, payload)
                    beats[#beats + 1] = {
                        id = id,
                        role = payload.role,
                        poolID = payload.poolID,
                        speaker = payload.speaker,
                        tokens = payload.tokens,
                    }
                end,
            },
        },
    }

    T.addPackagePaths({
        { "ProjectHoomans", "shared" },
        { "ProjectHoomans", "server" },
        { "ProjectHoomans", "client" },
    })

    T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_Relationships.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Flee.lua")
    T.load("ProjectHoomans", "server", "PNC/Social/PNC_CeasefireService.lua")
    T.load("ProjectHoomans", "server", "PNC/Factions/PNC_FactionTollService.lua")

    return {
        setNow = function(v) nowVal = v end,
        addPlayer = function(p) players[#players + 1] = p end,
        addFaction = function(f) PNC.Factions.Registry.byID[f.id] = f end,
        addNPC = function(r) records[tostring(r.id)] = r end,
        sent = sent,
        beats = beats,
        wars = wars,
    }
end

T.suite("factions.looter_toll_mobile_and_ai", function()
    T.test("companion_holds_fire_and_player_receives_mobile_looter_toll", function()
        local env = bootstrapTollEnv()
        env.addFaction({
            id = "fac_looters_mob",
            name = "Ash Raiders",
            archetypeID = "looter",
            status = "active",
            tags = { mobileToll = true },
            mobile = { activity = "roam" },
        })
        local looter = {
            id = "looter_1",
            name = "Jud Ochoa",
            alive = true,
            presenceState = "live",
            tacticalClass = "hostile",
            factionID = "fac_looters_mob",
            x = 100,
            y = 100,
            z = 0,
            health = { state = "normal" },
            runtime = {},
        }
        local companion = {
            id = "comp_alli",
            name = "Alli DeMoss",
            alive = true,
            presenceState = "live",
            tacticalClass = "colonist",
            recruited = true,
            ownerUsername = "survivor_1",
            x = 104,
            y = 100,
            z = 0,
            armed = true,
            personality = { bravery = 0.95 },
            health = { state = "normal" },
            runtime = {},
        }
        env.addNPC(looter)
        env.addNPC(companion)

        local player = {
            _username = "survivor_1",
            _x = 105,
            _y = 100,
            getX = function(self) return self._x end,
            getY = function(self) return self._y end,
            getZ = function() return 0 end,
        }
        env.addPlayer(player)

        -- Companion must NOT treat peaceful toll-first looter as enemy on sight.
        T.falsy(PNC.Relationships.AreNPCsEnemies(companion, looter), "companion holds fire on toll-first looter")

        local created = PNC.FactionTolls.Pump(6000)
        T.equal(created, 1, "only player received toll (companion was NOT separately tolled)")
        T.equal(#env.sent, 1, "CMD_FACTION_TOLL packet sent to player")
        T.equal(env.sent[1].payload.leaderNPCID, "looter_1", "leaderNPCID included for client conversation")
        T.falsy(PNC.Factions.AreAtWar("fac_looters_mob", "fac_player"), "not at war during active standoff")
        T.truthy(PNC.FactionTolls.IsStandoffActive(companion, looter), "standoff gate active during player demand")

        -- Verify client TollConvo opens headless InlineChat (with entry table) and NOT legacy popup.
        local openedLegacyUI = false
        local openedInlineEntry = nil
        PNC.FactionTollUI = { Open = function() openedLegacyUI = true end }
        PNC.Conversation = { InlineChat = { OpenForTarget = function(entry) openedInlineEntry = entry end } }
        T.load("ProjectHoomans", "client", "PNC/Conversation/PNC_FactionTollConversation.lua")
        PNC.FactionTollConversation.HandleServerMessage(env.sent[1].payload)
        T.falsy(openedLegacyUI, "legacy ISPNCFactionTollWindow must NOT open")
        T.truthy(type(openedInlineEntry) == "table" and openedInlineEntry.id == "looter_1", "headless InlineChat opened on looter speaker entry")
        local quickChoices = PNC.FactionTollConversation.BuildChoices(PNC.FactionTollConversation.ActiveDemand)
        T.equal(#quickChoices, 3, "mobile looter ambush exposes 3 quick-reply buttons (pay, intimidate, refuse — no leave)")
        T.equal(quickChoices[1].id, "pay", "first quick-reply chip is pay")
        T.falsy(quickChoices[1].enabled, "pay chip disabled when player has $0")
        T.truthy(quickChoices[1].tooltip ~= nil, "disabled pay chip explains unaffordable cost")
        T.equal(quickChoices[2].id, "intimidate", "second quick-reply chip is intimidate")
        T.equal(quickChoices[3].id, "refuse", "third quick-reply chip is refuse")
        local settledChoices = PNC.FactionTollConversation.BuildChoices({ amount = 25, allowLeave = true })
        T.equal(#settledChoices, 4, "settled territory toll still includes leave chip")
        T.equal(settledChoices[2].id, "leave", "settled toll second chip is leave")
    end)

    T.test("respects_perception_los_hiding_and_never_demands_zero_dollars", function()
        local env = bootstrapTollEnv()
        env.addFaction({ id = "fac_l_vis", name = "Iron Hounds", archetypeID = "looter", status = "active", tags = { mobileToll = true } })
        env.addFaction({ id = "fac_n_vis", name = "Travelers", archetypeID = "community", status = "active" })
        local looter = { id = "l_vis", name = "Cliff", alive = true, presenceState = "live", factionID = "fac_l_vis", x = 100, y = 100, z = 0, health = { state = "normal" }, runtime = {} }
        local neutral = { id = "n_vis", name = "Elena", alive = true, presenceState = "live", factionID = "fac_n_vis", x = 106, y = 100, z = 0, cash = 30, armed = false, personality = { bravery = 0.3 }, health = { state = "normal" }, runtime = {} }
        env.addNPC(looter)
        env.addNPC(neutral)

        -- Player is closer (3 tiles) but hiding behind a wall (LOS blocked), wearing only clothes + ID Card.
        local wornShirt = {
            getFullType = function() return "Base.Tshirt_LongSleeve" end,
            getDisplayName = function() return "Long Sleeve T-Shirt" end,
            isEquipped = function() return true end,
            getActualWeight = function() return 0.5 end,
        }
        local idCard = {
            getFullType = function() return "Base.IDCard" end,
            getDisplayName = function() return "ID Card" end,
            isEquipped = function() return false end,
            getActualWeight = function() return 0.1 end,
        }
        local hiddenPlayer = {
            _username = "hidden_p",
            getX = function() return 103 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
            getInventory = function()
                return {
                    getItemsFromType = function() return { size = function() return 0 end } end,
                    getItems = function()
                        local arr = { wornShirt, idCard }
                        return { size = function() return #arr end, get = function(_, idx) return arr[idx + 1] end }
                    end,
                }
            end,
        }
        env.addPlayer(hiddenPlayer)

        -- LOS blocked to player (x=103), clear to neutral NPC (x=106).
        PNC.Perception = {
            CheckTileLOS = function(x1, y1, z1, x2, y2, z2)
                if math.floor(x2) == 103 then return false, "blocked" end
                return true, "clear"
            end,
        }

        local created = PNC.FactionTolls.Pump(6000)
        T.equal(created, 1, "looter engaged visible neutral NPC instead of hidden player")
        T.equal(#env.sent, 0, "hidden player behind wall received NO toll demand")
        T.truthy(PNC.FactionTolls.IsStandoffActive(looter, neutral), "looter started standoff with visible neutral NPC")

        -- Verify InspectTargetTribute skips worn clothes/IDCard and never asks $0.
        local tribute = PNC.FactionTollServiceInternal.InspectTargetTribute(hiddenPlayer, 12)
        T.equal(tribute.mode, "cash_only", "worn clothes and IDCard skipped")
        T.truthy((tonumber(tribute.cashAmount) or 0) >= 10, "cash demand is never $0")
    end)

    T.test("player_timeout_and_player_flee_escalate_to_aggro", function()
        -- 1. Timeout escalation + squadmate banter + leader countdowns
        local env1 = bootstrapTollEnv()
        env1.addFaction({ id = "fac_l1", name = "Jackals", archetypeID = "looter", status = "active", tags = { mobileToll = true } })
        env1.addNPC({ id = "l_1", alive = true, presenceState = "live", factionID = "fac_l1", x = 100, y = 100, z = 0, health = { state = "normal" }, runtime = {} })
        env1.addNPC({ id = "l_1_mate", alive = true, presenceState = "live", factionID = "fac_l1", x = 101, y = 101, z = 0, health = { state = "normal" }, runtime = {} })
        local p1 = { _username = "p1", _x = 104, _y = 100, getX = function(self) return self._x end, getY = function(self) return self._y end, getZ = function() return 0 end }
        env1.addPlayer(p1)
        PNC.FactionTolls.Pump(6000)
        T.falsy(PNC.Factions.AreAtWar("fac_l1", "fac_player"), "peaceful before timeout")

        -- 2-minute standoff pacing: ~22s banter #1, ~52s mid-countdown, ~110s final countdown, 120s timeout!
        env1.setNow(28000)
        PNC.FactionTolls.Pump(28000)
        env1.setNow(58000)
        PNC.FactionTolls.Pump(58000)
        env1.setNow(115000)
        PNC.FactionTolls.Pump(115000)
        local sawBanter, sawMid, sawFinal = false, false, false
        for _, b in ipairs(env1.beats) do
            if b.role == "toll_banter_broke" then sawBanter = true end
            if b.role == "toll_countdown_mid" then sawMid = true end
            if b.role == "toll_countdown_final" then sawFinal = true end
        end
        T.truthy(sawBanter, "squadmate chimed in with broke banter during 2m standoff")
        T.truthy(sawMid, "leader spoke mid-countdown warning")
        T.truthy(sawFinal, "leader spoke final countdown warning")
        T.falsy(PNC.Factions.AreAtWar("fac_l1", "fac_player"), "still peaceful before 2m timeout")

        -- Advance past 120s timeout -> looters bark toll_timeout_open and declare war!
        env1.setNow(130000)
        PNC.FactionTolls.Pump(130000)
        T.truthy(PNC.Factions.AreAtWar("fac_l1", "fac_player"), "2m timeout escalated to war")
        T.equal(env1.beats[#env1.beats].role, "toll_timeout_open", "timeout spoke toll_timeout_open from  Dialogue")

        -- 2. Flee escalation
        local env2 = bootstrapTollEnv()
        env2.addFaction({ id = "fac_l2", name = "Ravens", archetypeID = "looter", status = "active", tags = { mobileToll = true } })
        env2.addNPC({ id = "l_2", alive = true, presenceState = "live", factionID = "fac_l2", x = 100, y = 100, z = 0, health = { state = "normal" }, runtime = {} })
        local p2 = { _username = "p2", _x = 104, _y = 100, getX = function(self) return self._x end, getY = function(self) return self._y end, getZ = function() return 0 end }
        env2.addPlayer(p2)
        PNC.FactionTolls.Pump(6000)
        -- Player bolts 25 tiles away without paying -> looters bark toll_flee_chase_open and turn aggro!
        p2._x = 130
        env2.setNow(9000)
        PNC.FactionTolls.Pump(9000)
        T.truthy(PNC.Factions.AreAtWar("fac_l2", "fac_player"), "fleeing escalated to war/aggro")
        T.equal(env2.beats[#env2.beats].role, "toll_flee_chase_open", "flee spoke toll_flee_chase_open from  Dialogue")
    end)

    T.test("staged_convo_ai_vs_ai_marketsense_pay_flee_and_refuse", function()
        local env = bootstrapTollEnv()
        local looterFac = { id = "fac_looters_1", name = "Crimson Crows", archetypeID = "looter", status = "active", tags = { mobileToll = true } }
        local traderFac = { id = "fac_traders", name = "Traders", archetypeID = "trader", status = "active" }
        local nomadFac = { id = "fac_nomads", name = "Nomads", archetypeID = "community", status = "active" }
        local militiaFac = { id = "fac_militia", name = "Militia", archetypeID = "militia", status = "active" }
        env.addFaction(looterFac)
        env.addFaction(traderFac)
        env.addFaction(nomadFac)
        env.addFaction(militiaFac)

        local looter = { id = "l_1", name = "Viper", alive = true, presenceState = "live", factionID = "fac_looters_1", x = 100, y = 100, z = 0, health = { state = "normal" }, runtime = {} }
        env.addNPC(looter)

        -- 1. Staged conversation with wealthy trader carrying a MarketSense-valued Leather Jacket ($85):
        local trader = {
            id = "t_1",
            name = "Margo",
            alive = true,
            presenceState = "live",
            factionID = "fac_traders",
            x = 104,
            y = 100,
            z = 0,
            cash = 50,
            inventory = { items = { { fullType = "Base.Jacket_Leather", name = "Leather Jacket" } } },
            armed = false,
            personality = { bravery = 0.35, greed = 0.2 },
            health = { state = "normal" },
            runtime = {},
        }
        env.addNPC(trader)

        local okStart, state = PNC.FactionTolls.ResolveNPCTollEncounter(looter, looterFac, trader, { now = 6000 })
        T.truthy(okStart, "staged standoff started")
        T.equal(state, "standoff_started", "does not fight instantly; starts visible standoff")
        T.truthy(PNC.FactionTolls.IsStandoffActive(looter, trader), "hold-fire standoff active")
        T.equal(env.beats[1].poolID, "semantic.world.toll.demand", "used world_looter_toll Dialogue pool")
        T.equal(env.beats[1].role, "toll_demand_item_cash_open", "MarketSense picked Leather Jacket + cash demand")
        T.equal(env.beats[1].tokens["slot.item"], "Leather Jacket", "MarketSense item name in slot token")

        -- Step 2 (~3s later): trader speaks reply, still holding fire.
        PNC.FactionTolls.PumpActiveStandoffs(9000, 10.0)
        T.equal(env.beats[2].role, "toll_paid_reply", "trader spoke compliance reply")

        -- Step 3 (~1.5s later): tribute transferred, looter speaks paid line, 24h truce!
        PNC.FactionTolls.PumpActiveStandoffs(11000, 10.0)
        T.equal(env.beats[3].role, "toll_paid_open", "looter accepted payment")
        T.equal(#trader.inventory.items, 0, "demanded Leather Jacket handed over")
        T.truthy(PNC.FactionTolls.IsTargetPacified("faction:fac_looters_1", "faction:fac_traders", 10.0), "24h truce granted")

        -- 2. Poor unarmed nomad flees -> looters bark chase line and turn aggro!
        local nomad = { id = "n_1", name = "Pip", alive = true, presenceState = "live", factionID = "fac_nomads", x = 103, y = 100, z = 0, cash = 0, armed = false, personality = { bravery = 0.15 }, health = { state = "normal" }, runtime = {} }
        env.addNPC(nomad)
        local okFlee, resFlee = PNC.FactionTolls.ResolveNPCTollEncounter(looter, looterFac, nomad, { now = 12000, immediate = true })
        T.truthy(okFlee and resFlee == "npc_toll_fled", "poor unarmed nomad fled")
        T.truthy(nomad.fleeState and nomad.fleeState.active == true, "nomad entered BehaviorFlee")
        T.truthy(PNC.Factions.AreAtWar("fac_looters_1", "fac_nomads"), "fleeing nomad turned looters aggro to pursue")

        -- 3. Brave armed militia refuses -> defiance reply + looter aggro line + war!
        local militia = { id = "m_1", name = "Sarge", alive = true, presenceState = "live", factionID = "fac_militia", x = 102, y = 100, z = 0, cash = 100, armed = true, personality = { bravery = 0.95 }, health = { state = "normal" }, runtime = {} }
        env.addNPC(militia)
        local okRef, resRef = PNC.FactionTolls.ResolveNPCTollEncounter(looter, looterFac, militia, { now = 13000, immediate = true })
        T.truthy(okRef and resRef == "npc_toll_refused_combat", "brave armed militia refused")
        T.truthy(PNC.Factions.AreAtWar("fac_looters_1", "fac_militia"), "refusal escalated to war")
    end)

    T.test("settled_community_toll_respects_perception_los_when_guards_present", function()
        local env = bootstrapTollEnv()
        env.addFaction({ id = "fac_settled_l", name = "Gatekeepers", archetypeID = "looter", status = "active", tags = { territorialToll = true } })
        local settledComm = { id = "comm_gate", factionID = "fac_settled_l", leaderId = "guard_settled_1", x = 100, y = 100, radius = 20 }
        PNC.Communities = {
            List = function() return { settledComm } end,
        }
        PNC.FactionTollServiceInternal.Inside = function(comm, p)
            local dx = (p:getX() or 0) - comm.x
            local dy = (p:getY() or 0) - comm.y
            return (dx * dx + dy * dy) <= (comm.radius * comm.radius)
        end
        local guard = {
            id = "guard_settled_1",
            name = "Mace",
            alive = true,
            presenceState = "live",
            factionID = "fac_settled_l",
            x = 100, y = 100, z = 0,
            health = { state = "normal" },
            runtime = {},
        }
        env.addNPC(guard)
        local player = {
            _username = "sneak_p",
            getX = function() return 105 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
            isSneaking = function() return false end,
        }
        env.addPlayer(player)

        local losClear = false
        PNC.Perception = {
            CheckTileLOS = function() return losClear, losClear and "clear" or "blocked" end,
        }

        local createdHidden = PNC.FactionTolls.Pump(6000)
        T.equal(createdHidden, 0, "settled looter community does NOT toll player hidden behind walls")
        T.equal(#env.sent, 0, "no toll packet sent while hidden")

        losClear = true
        local createdVisible = PNC.FactionTolls.Pump(8000)
        T.equal(createdVisible, 1, "settled looter community tolls player once guard has LOS")
        T.equal(#env.sent, 1, "toll packet sent once spotted")

        -- Intimidate success backs looters down into flee + 24h truce!
        local okIntim, intimReason = PNC.FactionTolls.HandleResponse(player, {
            demandID = env.sent[1].payload.demandID,
            response = "intimidate",
            forceIntimidate = true,
        })
        T.truthy(okIntim, "intimidate response succeeded")
        T.equal(intimReason, "toll_intimidated", "looters backed down on intimidation")
        T.truthy(guard.fleeState and guard.fleeState.active == true, "intimidated looter entered BehaviorFlee")
    end)

    T.test("post_robbery_gender_gloat_linger_escalation_and_safe_flee_threshold", function()
        local env = bootstrapTollEnv()
        env.addFaction({ id = "fac_gloat", name = "Road Rats", archetypeID = "looter", status = "active", tags = { mobileToll = true } })
        env.addFaction({ id = "fac_player_g", name = "Player", archetypeID = "community", status = "active", tags = { playerDiplomacy = true }, playerKey = "player_g" })
        local leader = { id = "l_lead", name = "Sarge", alive = true, presenceState = "live", factionID = "fac_gloat", x = 100, y = 100, z = 0, health = { state = "normal" }, runtime = {} }
        local mate = { id = "l_mate", name = "Biff", alive = true, presenceState = "live", factionID = "fac_gloat", x = 102, y = 100, z = 0, health = { state = "normal" }, runtime = {} }
        env.addNPC(leader)
        env.addNPC(mate)

        -- Player starts at 13 tiles from leader (11 from mate) -> outside 10-tile player mobile hold-up range
        local px, py = 113, 100
        local player = {
            _username = "player_g",
            getX = function() return px end,
            getY = function() return py end,
            getZ = function() return 0 end,
            isFemale = function() return true end,
            getInventory = function() return { getItems = function() return { size = function() return 0 end } end } end,
        }
        env.addPlayer(player)
        T.equal(PNC.FactionTolls.Pump(6000), 0, "looter does NOT shout off-camera at 12 tiles")

        -- Move within 8 tiles -> hold-up triggers cleanly
        px = 108
        env.setNow(8000)
        T.equal(PNC.FactionTolls.Pump(8000), 1, "looter triggers hold-up within 10-tile on-screen range")
        local pKey, demand = nil, nil
        for k, v in pairs(PNC.FactionTolls.PendingByPlayerKey) do
            pKey, demand = k, v
            break
        end
        T.truthy(demand ~= nil, "pending demand created")
        T.falsy(demand.allowLeave, "mobile looter ambush disallows leave")

        -- Standing still (or stepping 2 tiles) must NOT mistrigger flee
        px = 110
        PNC.FactionTolls.Pump(10500)
        T.truthy(PNC.FactionTolls.PendingByPlayerKey[pKey] ~= nil, "stepping 2 tiles must NOT falsely trigger flee")

        -- Paying triggers gender-aware gloating ('her') and lingering escalation
        demand.amount = 0
        demand.itemFullType = nil
        env.setNow(11000)
        local okPay, payReason = PNC.FactionTolls.HandleResponse(player, { demandID = demand.id, response = "pay" })
        T.truthy(okPay and payReason == "toll_paid", "player paid demand")

        -- Load TokenFormatter so EmitTollConvoBeat attaches canonical addressee.* pronouns
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/TokenFormatter_Grammar.lua")

        -- +4s -> leader gloats with canonical feminine pronoun ('listener.his_her' == 'her')
        PNC.FactionTolls.Pump(15000)
        local sawGloatLeader = false
        for i = 1, #env.beats do
            if env.beats[i].role == "toll_gloat_leader" then
                sawGloatLeader = true
                T.equal(env.beats[i].tokens["listener.his_her"], "her", "female victim gets canonical 'listener.his_her' == 'her'")
                T.equal(env.beats[i].tokens["listener.him_her"], "her", "female victim gets canonical 'listener.him_her' == 'her'")
                T.equal(env.beats[i].tokens["listener.he_she"], "she", "female victim gets canonical 'listener.he_she' == 'she'")
            end
        end
        T.truthy(sawGloatLeader, "leader emitted post-robbery gloat")

        -- +7s -> squadmate chimes in
        PNC.FactionTolls.Pump(18000)
        local sawGloatMate = false
        for i = 1, #env.beats do
            if env.beats[i].role == "toll_gloat_mate" then sawGloatMate = true end
        end
        T.truthy(sawGloatMate, "squadmate emitted post-robbery gloat")

        -- Still lingering at +15s -> linger mock warning, then +26s -> hostility!
        PNC.FactionTolls.Pump(20000) -- starts linger timer
        PNC.FactionTolls.Pump(26500) -- +6.5s linger -> mock
        local sawLingerMock = false
        for i = 1, #env.beats do
            if env.beats[i].role == "toll_linger_mock_open" then sawLingerMock = true end
        end
        T.truthy(sawLingerMock, "lingering player triggers mocking warning")

        PNC.FactionTolls.Pump(36500) -- +16.5s linger -> hostile escalation
        T.truthy(PNC.Factions.AreAtWar("fac_gloat", "fac_player") or PNC.Factions.AreAtWar("fac_gloat", "fac_player_g"), "lingering past mock triggers hostility/war")
        T.truthy(leader.isHostile == true, "lingering past mock activates squad aggro")
    end)

    T.test("bystander_ambush_hold_fire_and_intimidate_nerve_check", function()
        local env = bootstrapTollEnv()
        local ConflictPolicy = require("PNC/Core/Combat/PNC_ConflictPolicy")
        local looterFac = { id = "fac_looter_ambush", name = "Iron Dogs", archetypeID = "looter", status = "active", tags = { mobileToll = true } }
        env.addFaction(looterFac)

        local neutral = { id = "npc_neutral_1", name = "Sam", alive = true, x = 102, y = 100, z = 0, runtime = {} }
        local looter = {
            id = "npc_looter_1",
            name = "Viper",
            alive = true,
            factionID = "fac_looter_ambush",
            x = 100,
            y = 100,
            z = 0,
            hostility = { attackPlayers = true, attackNPCs = true },
            runtime = {
                combatTarget = neutral,
                attackAction = { kind = "firearm" },
                factionSelfDefenseUntil = 999999,
            },
        }
        local bystanderPlayer = {
            isPlayer = true,
            getUsername = function() return "bystander_p1" end,
            getOnlineID = function() return 1 end,
            getPrimaryHandItem = function() return nil end,
        }
        -- Unprovoked bystander player must NOT be short-circuit attacked while looter fights neutral NPC.
        local stance1 = ConflictPolicy.EvaluateRelation(looter, bystanderPlayer)
        T.equal(stance1, "standoff_toll", "looter fighting neutral NPC holds fire on unprovoked bystander player")

        -- Once player provokes looter (e.g., chooses help_neutral), looter becomes hostile to player.
        looter.hostility.provokedByPlayer = true
        local stance2 = ConflictPolicy.EvaluateRelation(looter, bystanderPlayer)
        T.equal(stance2, "hostile", "provoked looter engages player")

        -- Intimidate nerve check: unarmed solo player fails against 2 healthy looters
        local looter2 = { id = "npc_looter_2", alive = true, health = { current = 100 } }
        local passWeak = PNC.FactionTollServiceInternal.EvaluateAmbushIntimidateNerve(bystanderPlayer, {}, { looter, looter2 })
        T.equal(passWeak, false, "unarmed solo player fails nerve check against 2 healthy looters")

        -- Armed player with firearm + 1 companion passes against 2 looters
        local armedPlayer = {
            getPrimaryHandItem = function()
                return { isRanged = function() return true end, IsWeapon = function() return true end }
            end,
        }
        local passStrong = PNC.FactionTollServiceInternal.EvaluateAmbushIntimidateNerve(armedPlayer, { { id = "comp_1" } }, { looter, looter2 })
        T.equal(passStrong, true, "firearm-armed player + companion passes intimidate nerve check against 2 looters")
    end)
end)

T.finish()
