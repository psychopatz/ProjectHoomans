-- End-to-end tests for actor-agnostic paired blueprints (Player<->NPC and NPC<->NPC),
-- synchronized solo player+NPC conversation emotions, and DialogueStories -> Puppet Opera actions.

local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function stubTimedActions()
    _G.ISBaseTimedAction = _G.ISBaseTimedAction or {
        derive = function(self, name)
            local cls = { Type = name }
            cls.__index = cls
            setmetatable(cls, { __index = self })
            return cls
        end,
        new = function(self, character)
            return setmetatable({ character = character }, self)
        end,
        stop = function() end,
        perform = function() end,
    }
    _G.ISTimedActionQueue = _G.ISTimedActionQueue or {
        getTimedActionQueue = function() return { queue = {} } end,
        add = function() end,
    }
end

local function makeMockBody(id, x, y)
    local vars = {}
    return {
        id = id,
        vars = vars,
        isDead = function() return false end,
        isMoving = function() return false end,
        getVehicle = function() return nil end,
        isSeatedInVehicle = function() return false end,
        getActionStateName = function() return "idle" end,
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return 0 end,
        getForwardDirectionX = function() return 1 end,
        getForwardDirectionY = function() return 0 end,
        getForwardDirection = function()
            return { getX = function() return 1 end, getY = function() return 0 end }
        end,
        getModData = function() return {} end,
        setVariable = function(_, k, v) vars[k] = v end,
        clearVariable = function(_, k) vars[k] = nil end,
        getVariableString = function(_, k) return tostring(vars[k] or "") end,
        getVariableBoolean = function(_, k) return vars[k] == true end,
        setUseless = function() end,
        setCollidable = function() end,
        setSolid = function() end,
        setAvoidDamage = function() end,
        setPath2 = function() end,
        setMoving = function() end,
    }
end

T.suite("animation_choreography.emotive_agnostic_convo", function()
    T.test("actor_agnostic_blueprints_run_both_player_npc_and_npc_npc", function()
        T.addPackagePaths()
        stubTimedActions()
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        local Registry = require("PNC/Core/Registry/PNC_Registry")
        require("PNC/Core/Relationships/PNC_EntityRef")
        require("PNC/Core/Relationships/PNC_RelationshipConstants")
        require("PNC/Social/PNC_RelationshipService")
        require("PNC/Core/Pathing/PNC_PathService")
        require("PNC/Core/Choreography/PNC_Choreography")
        local Blueprints = require("PNC/Core/Choreography/PNC_Choreography_Blueprints")
        local Authority = require("PNC/Choreography/PNC_Choreography_Authority")

        -- Zero duplicated carry_npc.* or *_player_npc / *_npc_npc blueprints exist
        local allBps = Blueprints.List()
        for i = 1, #allBps do
            local id = tostring(allBps[i].id)
            T.equal(string.find(id, "^carry_npc%."), nil, "no carry_npc.* blueprint: " .. id)
            T.equal(string.find(id, "_player_npc$"), nil, "no *_player_npc blueprint: " .. id)
            T.equal(string.find(id, "_npc_npc$"), nil, "no *_npc_npc blueprint: " .. id)
        end

        local npcA = {
            id = "npc_ag_a",
            alive = true,
            presenceState = "live",
            health = { state = "normal" },
            social = { relationships = { ["player:local_tester:1"] = { approval = 80, bond = { class = "lover", kind = "spouse" } } } },
            runtime = {},
        }
        local npcB = {
            id = "npc_ag_b",
            alive = true,
            presenceState = "live",
            health = { state = "incapacitated" },
            social = { relationships = { ["player:local_tester:1"] = { approval = 80, bond = { class = "lover", kind = "spouse" } } } },
            runtime = {},
        }
        local bodyA = makeMockBody("npc_ag_a", 50.0, 50.0)
        local bodyB = makeMockBody("npc_ag_b", 50.6, 50.0)
        local fakePlayer = {
            getUsername = function() return "local_tester" end,
            getOnlineID = function() return 1 end,
            isLocalPlayer = function() return true end,
            isDead = function() return false end,
            getVehicle = function() return nil end,
            isSeatedInVehicle = function() return false end,
            getX = function() return 49.5 end,
            getY = function() return 50.0 end,
            getZ = function() return 0 end,
            getForwardDirectionX = function() return 1 end,
            getForwardDirectionY = function() return 0 end,
            getForwardDirection = function()
                return { getX = function() return 1 end, getY = function() return 0 end }
            end,
        }
        Registry.Data = Registry.Data or {}
        Registry.LiveByID = Registry.LiveByID or {}
        Registry.Loaded = true
        Registry.Data["npc_ag_a"] = npcA
        Registry.LiveByID["npc_ag_a"] = bodyA
        Registry.Data["npc_ag_b"] = npcB
        Registry.LiveByID["npc_ag_b"] = bodyB

        -- 1. social.kiss: Player<->NPC AND NPC<->NPC on the exact same blueprint (lover bond)
        local okP1, sessP1 = Authority.HandleRequest(fakePlayer, {
            action = "start",
            blueprintId = "social.kiss",
            actors = { actor_1 = "__local_player__", actor_2 = "npc_ag_a" },
            gameplayOwned = true,
            bondClass = "lover",
        })
        T.equal(okP1, true, "social.kiss admitted for Player<->NPC")
        Authority.AbortSession(sessP1, "user_stop")

        npcB.health.state = "normal"
        local okN1, sessN1 = Authority.StartAutonomousSession({
            blueprintId = "social.kiss",
            actors = { actor_1 = "npc_ag_a", actor_2 = "npc_ag_b" },
            bondClass = "lover",
        })
        T.equal(okN1, true, "social.kiss admitted for NPC<->NPC")
        Authority.AbortSession(sessN1, "user_stop")

        -- 2. social.hug: Player<->NPC AND NPC<->NPC
        local okP2, sessP2 = Authority.HandleRequest(fakePlayer, {
            action = "start",
            blueprintId = "social.hug",
            actors = { actor_1 = "__local_player__", actor_2 = "npc_ag_a" },
            gameplayOwned = true,
        })
        T.equal(okP2, true, "social.hug admitted for Player<->NPC")
        Authority.AbortSession(sessP2, "user_stop")

        local okN2, sessN2 = Authority.StartAutonomousSession({
            blueprintId = "social.hug",
            actors = { actor_1 = "npc_ag_a", actor_2 = "npc_ag_b" },
        })
        T.equal(okN2, true, "social.hug admitted for NPC<->NPC")
        Authority.AbortSession(sessN2, "user_stop")

        -- 3. carry.princess: Player<->NPC AND NPC<->NPC
        npcB.health.state = "incapacitated"
        local okP3, sessP3 = Authority.StartGameplaySession(fakePlayer, {
            blueprintId = "carry.princess",
            actors = { actor_1 = "__local_player__", actor_2 = "npc_ag_b" },
        })
        T.equal(okP3, true, "carry.princess admitted for Player<->NPC")
        Authority.AbortSession(sessP3, "user_stop")

        local okN3, sessN3 = Authority.StartAutonomousSession({
            blueprintId = "carry.princess",
            actors = { actor_1 = "npc_ag_a", actor_2 = "npc_ag_b" },
        })
        T.equal(okN3, true, "carry.princess admitted for NPC<->NPC")
        Authority.AbortSession(sessN3, "user_stop")

        if Authority.Reset then Authority.Reset() end
        Registry.Data["npc_ag_a"] = nil
        Registry.LiveByID["npc_ag_a"] = nil
        Registry.Data["npc_ag_b"] = nil
        Registry.LiveByID["npc_ag_b"] = nil
    end)

    T.test("story_social_hug_and_kiss_actions_and_radio_block", function()
        T.addPackagePaths()
        stubTimedActions()
        local Stories = require("PsychopatzCore/ConvoEngine/DialogueStories")
        require("PNC/Core/Choreography/PNC_Choreography")
        require("PNC/Core/Choreography/PNC_Choreography_Blueprints")
        local Bridge = require("PNC/Choreography/PNC_Choreography_ConversationBridge")

        T.equal(Stories.ALLOWED_ACTIONS["social_hug"], true, "social_hug registered as DialogueStories action")
        T.equal(Stories.ALLOWED_ACTIONS["social_kiss"], true, "social_kiss registered as DialogueStories action")

        local started = {}
        local fakePlayer = {
            isDead = function() return false end,
            getVehicle = function() return nil end,
            isAttacking = function() return false end,
            getX = function() return 10 end,
            getY = function() return 10 end,
        }
        local fakeBody = makeMockBody("npc_st_1", 10.5, 10)

        -- Radio channel is blocked
        local okRad, radReason = Stories.ExecuteAction("social_hug", "npc_st_1", "player:local", {
            channelMedium = "radio",
            player = fakePlayer,
            body = fakeBody,
            affinity = 60,
            startChoreography = function(bpId)
                started[#started + 1] = bpId
                return true
            end,
        })
        T.equal(okRad, false, "social_hug blocked over radio")
        T.equal(radReason, "no_physical_contact")
        T.equal(#started, 0)

        -- In-person executes social.hug and social.kiss cleanly
        local okHug, bpHug = Stories.ExecuteAction("social_hug", "npc_st_1", "player:local", {
            channelMedium = "in_person",
            player = fakePlayer,
            body = fakeBody,
            affinity = 60,
            startChoreography = function(bpId)
                started[#started + 1] = bpId
                return true
            end,
        })
        T.equal(okHug, true, "social_hug executed in-person: " .. tostring(bpHug))
        T.equal(bpHug, "social.hug")

        Bridge.Reset()
        local okKiss, bpKiss = Stories.ExecuteAction("social_kiss", "npc_st_1", "player:local", {
            channelMedium = "in_person",
            player = fakePlayer,
            body = fakeBody,
            affinity = 75,
            bond = { class = "lover" },
            startChoreography = function(bpId)
                started[#started + 1] = bpId
                return true
            end,
        })
        T.equal(okKiss, true, "social_kiss executed in-person: " .. tostring(bpKiss))
        T.equal(bpKiss, "social.kiss_long")
        Bridge.Reset()
    end)
end)

T.finish()
