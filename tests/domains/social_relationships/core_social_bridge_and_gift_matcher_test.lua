local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function makeList(items)
    return {
        size = function() return #items end,
        get = function(_, idx) return items[idx + 1] end,
    }
end

local function makeItem(spec)
    local fc = nil
    if spec.fluid then
        fc = {
            getAmount = function() return 1.0 end,
            getPrimaryFluid = function()
                return { getFluidTypeString = function() return spec.fluid end }
            end,
        }
    end
    return {
        getID = function() return spec.id end,
        getFullType = function() return spec.fullType end,
        getDisplayName = function() return spec.displayName or "Item" end,
        getName = function() return spec.displayName or "Item" end,
        getFluidContainer = function() return fc end,
        getInventory = function() return nil end,
        isFavorite = function() return spec.favorite == true end,
        isEquipped = function() return spec.equipped == true end,
        isRotten = function() return spec.rotten == true end,
        getDisplayCategory = function() return "Food" end,
        getType = function() return "Normal" end,
        hasTag = function() return false end,
    }
end

local function setupEnv()
    T.addPackagePaths()
    _G.isServer = function() return false end
    _G.isClient = function() return false end
    _G.getText = function(s) return s end
    _G.getGameTime = function()
        return { getWorldAgeHours = function() return 24.0 end }
    end
    _G.Events = _G.Events or setmetatable({}, {
        __index = function(t, k)
            local h = { Add = function() end, Remove = function() end }
            rawset(t, k, h)
            return h
        end,
    })
end

T.suite("social_relationships.core_social_bridge_and_gift_matcher", function()
    T.test("semantic_gift_selection_delegates_to_core_item_matcher", function()
        setupEnv()
        require "PsychopatzCore/00_PsychopatzCore_Init"
        require "PNC/00_PNC_Init"

        local Selection = require "PNC/ConvoEngine/PNC_SemanticGiftSelection"
        local cran = makeItem({ id = 901, fullType = "Base.WaterBottleFull", displayName = "Bottle", fluid = "CranberryJuice" })
        local apple = makeItem({ id = 902, fullType = "Base.Apple", displayName = "Apple" })
        local player = {
            getInventory = function()
                return { getItems = function() return makeList({ cran, apple }) end }
            end,
            isEquipped = function() return false end,
            isEquippedClothing = function() return false end,
        }

        local found, err = Selection.Find(player, { query = "cranberry juice" })
        T.equal(err, nil, "Selection.Find resolves B42 FluidContainer via Core ItemMatcher")
        T.equal(found.itemIDs[1], "901", "returns exact Cranberry Juice itemID")

        local fuzzy, ferr = Selection.Find(player, { query = "cranbery" })
        T.equal(ferr, nil, "Selection.Find fuzzy matches via Core ItemMatcher.EditDistance")
        T.equal(fuzzy.itemIDs[1], "901", "fuzzy match resolves exact itemID")
    end)

    T.test("core_social_bridge_installs_hooks_and_syncs_enemy_and_kin_guard", function()
        setupEnv()
        require "PsychopatzCore/00_PsychopatzCore_Init"
        require "PNC/00_PNC_Init"
        require "PNC/Composition/PNC_ServerComposition"

        local SocialServer = require "PsychopatzCore/Actors/PsychopatzActorSocialServer"
        local SocialActRegistry = require "PsychopatzCore/ConvoEngine/Social/SocialActRegistry"
        local Bridge = require "PNC/Social/PNC_CoreSocialBridge"

        T.truthy(SocialServer.GiftHandlers["projecthoomans.gifts"] ~= nil,
            "projecthoomans.gifts handler registered on Core ActorSocialServer")
        T.equal(SocialServer.GiftHandlers["projecthoomans.gifts"].priority, 80,
            "projecthoomans.gifts priority is 80")
        T.truthy(type(Bridge.OnCoreSocialActApplied) == "function",
            "Bridge.OnCoreSocialActApplied exported")

        -- Register a real NPC record in PNC.Registry and verify real PNC.Relationships sync
        local npcId = "npc:ph_sync_real_1"
        PNC.Registry.AddRecord({
            id = npcId,
            alive = true,
            x = 10000,
            y = 10000,
            z = 0,
            social = { relationships = {} },
        })
        local targetKey = "player:user:p1"
        -- Push approval down below STATE_ENEMY through Bridge.OnCoreSocialActApplied
        Bridge.OnCoreSocialActApplied({
            requestID = "req_sync_1",
            actorID = npcId,
            targetKey = targetKey,
            actID = "THREATEN",
            appliedDelta = { approval = -60, respect = -30, familiarity = 15 },
        })
        local relAfter = PNC.Relationships.Get(npcId, targetKey)
        T.truthy(type(relAfter) == "table", "relationship created in real PNC.Relationships")
        T.equal(relAfter.state, "enemy", "crossing threshold transitions to STATE_ENEMY")

        -- Unforgivable kin-harm guard blocks positive reconciliation
        local rec = PNC.Registry.Get(npcId)
        rec.social.relationships["npc:kin_1"] = {
            bond = { class = "family", kind = "sister", meta = { killedBy = targetKey } },
        }
        local appBefore = relAfter.approval
        Bridge.OnCoreSocialActApplied({
            requestID = "req_sync_2",
            actorID = npcId,
            targetKey = targetKey,
            actID = "APOLOGIZE",
            appliedDelta = { approval = 20, respect = 10, familiarity = 0 },
        })
        local relBlocked = PNC.Relationships.Get(npcId, targetKey)
        T.equal(relBlocked.approval, appBefore, "unforgivable kin harm blocks positive reconciliation")
        T.truthy(SocialActRegistry ~= nil, "SocialActRegistry active")
    end)
end)

return T.finish("social_relationships.core_social_bridge_and_gift_matcher")
