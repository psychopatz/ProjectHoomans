-- Domain test suite: Mobile & Target-Agnostic Looter Tolls (Player + Neutral NPCs/Teams).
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

    PNC = {
        Const = {
            CMD_FACTION_TOLL = "FactionToll",
            PRESENCE_LIVE = "live",
            ATTACK_TYPE_NONE = "none",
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
        Semantics = {
            DialogueBeats = {
                Emit = function(id, payload)
                    beats[#beats + 1] = { id = id, role = payload.role, speaker = payload.speaker }
                end,
            },
        },
    }

    T.addPackagePaths({
        { "ProjectHoomans", "shared" },
        { "ProjectHoomans", "server" },
    })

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
    T.test("mobile_looter_demands_toll_before_attacking_player", function()
        local env = bootstrapTollEnv()
        env.addFaction({
            id = "fac_looters_mob",
            name = "Ash Raiders",
            archetypeID = "looter",
            status = "active",
            tags = { mobileToll = true },
            mobile = { activity = "roam" },
        })
        env.addNPC({
            id = "looter_1",
            alive = true,
            presenceState = "live",
            factionID = "fac_looters_mob",
            x = 100,
            y = 100,
            z = 0,
            health = { state = "normal" },
            runtime = {},
        })
        local player = {
            _username = "survivor_1",
            getX = function() return 105 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
        }
        env.addPlayer(player)

        local created = PNC.FactionTolls.Pump(6000)
        T.equal(created, 1, "mobile looter squad issued 1 toll demand to nearby player")
        T.equal(#env.sent, 1, "CMD_FACTION_TOLL packet sent to player")
        T.equal(env.sent[1].payload.kind, "demand", "packet is a toll demand")
        T.equal(env.sent[1].payload.factionID, "fac_looters_mob", "demand came from mobile looter faction")
        T.falsy(PNC.Factions.AreAtWar("fac_looters_mob", "fac_player"), "not at war before refusal")

        -- Refusing the mobile looter toll escalates to war.
        local ok, reason = PNC.FactionTolls.HandleResponse(player, {
            demandID = env.sent[1].payload.demandID,
            response = "refuse",
        })
        T.truthy(ok, "refusal handled")
        T.equal(reason, "toll_refused_war", "refusal escalated to war")
        T.truthy(PNC.Factions.AreAtWar("fac_looters_mob", "fac_player"), "mobile looter faction declared war on refusal")
    end)

    T.test("provoked_neutral_never_demands_looter_toll", function()
        local env = bootstrapTollEnv()
        env.addFaction({
            id = "fac_neutral",
            name = "River Watch",
            archetypeID = "community",
            status = "active",
        })
        local provokedNeutral = {
            id = "neutral_angry",
            alive = true,
            presenceState = "live",
            factionID = "fac_neutral",
            isHostile = true,
            hostility = { provokedByPlayer = true },
            x = 100,
            y = 100,
            z = 0,
            health = { state = "normal" },
            runtime = { factionSelfDefenseUntil = 99999 },
        }
        env.addNPC(provokedNeutral)

        T.falsy(PNC.FactionTolls.IsLooterRecord(provokedNeutral), "provoked neutral is never treated as a looter")
        local ok, reason = PNC.FactionTolls.ResolveNPCTollEncounter(provokedNeutral, PNC.Factions.Registry.byID.fac_neutral, {
            id = "bystander",
            alive = true,
            health = { state = "normal" },
            runtime = {},
        })
        T.falsy(ok, "provoked neutral cannot issue looter toll")
        T.equal(reason, "not_looter", "rejected with not_looter")
    end)

    T.test("target_agnostic_ai_vs_ai_pay_flee_and_refuse", function()
        local env = bootstrapTollEnv()
        local looterFac = {
            id = "fac_looters_1",
            name = "Crimson Crows",
            archetypeID = "looter",
            status = "active",
            tags = { mobileToll = true },
        }
        local traderFac = { id = "fac_traders", name = "Traders", archetypeID = "trader", status = "active" }
        local nomadFac = { id = "fac_nomads", name = "Nomads", archetypeID = "community", status = "active" }
        local militiaFac = { id = "fac_militia", name = "Militia", archetypeID = "militia", status = "active" }
        env.addFaction(looterFac)
        env.addFaction(traderFac)
        env.addFaction(nomadFac)
        env.addFaction(militiaFac)

        local looter = {
            id = "l_1",
            alive = true,
            presenceState = "live",
            factionID = "fac_looters_1",
            x = 100,
            y = 100,
            z = 0,
            health = { state = "normal" },
            runtime = {},
        }
        env.addNPC(looter)

        -- 1. Wealthy cautious trader pays -> 24h pacification + cash deducted + spoken beats.
        local trader = {
            id = "t_1",
            alive = true,
            presenceState = "live",
            factionID = "fac_traders",
            x = 104,
            y = 100,
            z = 0,
            cash = 50,
            armed = false,
            personality = { bravery = 0.4 },
            health = { state = "normal" },
            runtime = {},
        }
        env.addNPC(trader)
        local okPay, resPay = PNC.FactionTolls.ResolveNPCTollEncounter(looter, looterFac, trader, { now = 6000 })
        T.truthy(okPay, "trader encounter resolved")
        T.equal(resPay, "npc_toll_paid", "wealthy cautious trader paid toll")
        T.truthy(trader.cash < 50, "trader cash deducted")
        T.truthy(PNC.FactionTolls.IsTargetPacified("faction:fac_looters_1", "faction:fac_traders", 10.0), "trader faction pacified for 24h")

        -- 2. Poor unarmed nomad flees -> BehaviorFlee.StartFlee triggered.
        local nomad = {
            id = "n_1",
            alive = true,
            presenceState = "live",
            factionID = "fac_nomads",
            x = 103,
            y = 100,
            z = 0,
            cash = 0,
            armed = false,
            personality = { bravery = 0.15 },
            health = { state = "normal" },
            runtime = {},
        }
        env.addNPC(nomad)
        local okFlee, resFlee = PNC.FactionTolls.ResolveNPCTollEncounter(looter, looterFac, nomad, { now = 6000 })
        T.truthy(okFlee, "nomad encounter resolved")
        T.equal(resFlee, "npc_toll_fled", "poor unarmed nomad fled")
        T.truthy(nomad.fleeState and nomad.fleeState.active == true, "nomad entered BehaviorFlee")

        -- 3. Brave armed militia refuses -> war declared & hostility triggered.
        local militia = {
            id = "m_1",
            alive = true,
            presenceState = "live",
            factionID = "fac_militia",
            x = 102,
            y = 100,
            z = 0,
            cash = 100,
            armed = true,
            personality = { bravery = 0.95 },
            health = { state = "normal" },
            runtime = {},
        }
        env.addNPC(militia)
        local okRef, resRef = PNC.FactionTolls.ResolveNPCTollEncounter(looter, looterFac, militia, { now = 6000 })
        T.truthy(okRef, "militia encounter resolved")
        T.equal(resRef, "npc_toll_refused_combat", "brave armed militia refused toll")
        T.truthy(PNC.Factions.AreAtWar("fac_looters_1", "fac_militia"), "refusal declared war between looters and militia")
        T.truthy(#env.beats >= 6, "spoken dialogue beats emitted for all 3 witnessable encounters")
    end)
end)

T.finish()
