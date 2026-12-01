local T = require "tests/support/test"
T.addPackagePaths({ { "ProjectHoomans", "shared" } })

local BODY_ROOT = T.path(
    "ProjectHoomans",
    "shared",
    "PNC/Core/Presence/PNC_BodyLifecycle/"
)

local function makeToken(npcId)
    local data = {
        PNC_LiveShellToken = true,
        PNC_LiveShellTokenVersion = 1,
        PNC_LiveShellTokenNPCId = npcId,
        PNC_LiveShellLifecycleOnly = true,
    }
    return {
        getFullType = function() return "Base.IDcard" end,
        getModData = function() return data end,
    }
end

local function makeLooseItem(fullType)
    local data = {}
    return {
        getFullType = function() return fullType or "Base.Apple" end,
        getModData = function() return data end,
    }
end

local function makeZombie(opts)
    opts = opts or {}
    local items = {}
    local itemList = {
        size = function() return #items end,
        get = function(_, idx) return items[idx + 1] end,
    }
    local container = {
        getItems = function() return itemList end,
        AddItem = function(_, item)
            items[#items + 1] = item
            return item
        end,
        Remove = function(_, item)
            for i = #items, 1, -1 do
                if items[i] == item then
                    table.remove(items, i)
                    return true
                end
            end
            return false
        end,
        removeAllItems = function()
            items = {}
        end,
    }
    local vars = {
        PNCActor = opts.pncActor == true,
        PNCLive = opts.pncLive == true,
    }
    local modData = opts.modData or {
        PNC_UUID = opts.npcId or "npc_pool_1",
        PNC_NPC = true,
        PNC_BodyLease = "lease_1",
        PNC_BodyKind = "live",
        PNC_Owner = "ProjectHoomans",
        unrelatedKey = "keep_non_pnc",
    }
    local z
    z = {
        current = opts.square or { x = 10, y = 20, z = 0 },
        outfitID = opts.outfitID or 6554006,
        useless = opts.useless == true,
        noTeeth = opts.noTeeth == true,
        blockRemoval = opts.blockRemoval == true,
        _items = function() return items end,
        getInventory = function() return container end,
        getModData = function() return modData end,
        getCurrentSquare = function(self) return self.current end,
        getPersistentOutfitID = function(self) return self.outfitID end,
        getX = function() return 10 end,
        getY = function() return 20 end,
        getZ = function() return 0 end,
        isDead = function() return false end,
        isUseless = function(self) return self.useless end,
        setUseless = function(self, value) self.useless = value == true end,
        setNoTeeth = function(self, value) self.noTeeth = value == true end,
        setRunning = function() end,
        setReanimate = function() end,
        setTarget = function() end,
        setAttackedBy = function() end,
        clearAggroList = function() end,
        getVariableBoolean = function(_, key) return vars[key] == true end,
        clearVariable = function(_, key) vars[key] = nil end,
        setVariable = function(_, key, val) vars[key] = val end,
        removeFromWorld = function(self)
            self.removedFromWorld = true
        end,
        removeFromSquare = function(self)
            self.removedFromSquare = true
            if not self.blockRemoval then
                self.current = nil
            end
        end,
    }
    if opts.withToken ~= false then
        container:AddItem(makeToken(opts.npcId or "npc_pool_1"))
    end
    if opts.withLoose ~= false then
        container:AddItem(makeLooseItem("Base.Apple"))
    end
    return z
end

Events = {
    OnZombieCreate = { Add = function() end, Remove = function() end },
    OnZombieUpdate = { Add = function() end, Remove = function() end },
}

IsoWorld = {
    getZombiesDisabled = function() return false end,
}

getGameTime = function()
    return {
        getWorldAgeHours = function() return 100 end,
    }
end

local registry = {
    Data = {
        npc_pool_1 = {
            id = "npc_pool_1",
            name = "Pool Victim",
            alive = true,
            presenceState = "abstract",
            x = 10,
            y = 20,
            z = 0,
            runtime = {},
        },
    },
    LiveByID = {},
}
registry.Get = function(id) return registry.Data[tostring(id)] end
registry.ForEach = function(fn)
    for _, rec in pairs(registry.Data) do
        fn(rec)
    end
end
registry.GetLiveZombie = function(id) return registry.LiveByID[tostring(id)] end

PNC = {
    Core = {
        Now = function() return 1000 end,
        IsAuthority = function() return true end,
        IsManagedNPCBody = function() return false end,
        LogWarn = function() end,
        LogInfo = function() end,
        LogDebug = function() end,
    },
    Const = {
        PRESENCE_LIVE = "live",
        PRESENCE_ABSTRACT = "abstract",
        PRESENCE_CORPSE = "corpse",
        HUSK_LEDGER_MATCH_RADIUS = 2.0,
        HUSK_REAP_MAX_ATTEMPTS = 2,
        HUSK_REAP_PUMP_INTERVAL_MS = 250,
        HUSK_REAP_SWEEP_INTERVAL_MS = 1000,
        HUSK_REAP_PENDING_MAX = 8,
    },
    BodyLifecycle = {
        Internal = {
            registry = function() return registry end,
        },
        IsShellCarrierID = function(id) return tonumber(id) == 6554006 end,
    },
    WorldCensus = {
        GetAll = function() return {} end,
    },
}

T.load(BODY_ROOT .. "PNC_BodyLifecycle_LiveShellToken.lua")
T.load(BODY_ROOT .. "PNC_BodyLifecycle_World.lua")
T.load(BODY_ROOT .. "PNC_BodyLifecycle_HuskReaper.lua")
T.load(BODY_ROOT .. "PNC_BodyLifecycle_Startup/PNC_BodyLifecycle_Startup_Identity.lua")

local Lifecycle = PNC.BodyLifecycle
local Internal = Lifecycle.Internal

-- Scenario 1: Internal.removeZombie sanitizes detached zombie before pool reuse.
local z1 = makeZombie({
    npcId = "npc_pool_1",
    pncActor = true,
    pncLive = true,
    useless = true,
    noTeeth = true,
    outfitID = 6554006,
})
T.equal(Lifecycle.GetLiveShellTokenNPCId(z1), "npc_pool_1", "token seeded")
T.truthy(Internal.removeZombie(z1), "removeZombie should detach z1")
T.equal(Lifecycle.GetLiveShellTokenNPCId(z1), nil,
    "detached zombie must not retain PNC_LiveShellToken")
T.equal(#z1._items(), 0, "detached zombie inventory must be cleared")
T.equal(z1:getModData().PNC_UUID, nil, "PNC_UUID must be cleared on detach")
T.equal(z1:getModData().PNC_BodyLease, nil, "PNC_BodyLease must be cleared on detach")
T.equal(z1:getModData().unrelatedKey, "keep_non_pnc",
    "non-PNC modData keys should not be broken")
T.equal(z1:getVariableBoolean("PNCActor"), false, "PNCActor cleared on detach")
T.equal(z1:getVariableBoolean("PNCLive"), false, "PNCLive cleared on detach")
T.equal(z1:isUseless(), false, "useless reset to false so pooled vanilla zombie can attack")
T.equal(z1.noTeeth, false, "noTeeth reset to false")

-- Re-attach that recycled instance as a freshly spawned vanilla zombie (No Outfit).
z1.current = { x = 50, y = 60, z = 0 }
z1.outfitID = 4456633
local foundId1, strong1, weak1 = Internal.GetLiveShellIdentity(z1)
T.equal(foundId1, nil, "recycled vanilla zombie must not resolve an NPC id")
T.equal(strong1, false, "recycled vanilla zombie must not have strong shell identity")
T.equal(weak1, false, "recycled vanilla zombie must not have weak useless flag")

-- Scenario 2: Failed removal keeps zombie harmless and retains token for retry.
local zBlocked = makeZombie({
    npcId = "npc_pool_1",
    pncActor = true,
    useless = false,
    blockRemoval = true,
})
T.falsy(Internal.removeZombie(zBlocked),
    "blocked removal must report false when square remains non-nil")
T.equal(zBlocked:isUseless(), true,
    "failed removal must keep attached shell useless/harmless")
T.equal(Lifecycle.GetLiveShellTokenNPCId(zBlocked), "npc_pool_1",
    "failed removal must retain token so retry sweep can clean it")

-- Scenario 3: Engine-virtualized pool zombie popped directly via OnZombieCreate
-- (simulating PZ calling resetForReuse which wiped modData but kept inventory + useless=true).
local zEngine = makeZombie({
    npcId = "npc_pool_1",
    outfitID = 4390983,
    useless = true,
    noTeeth = true,
    modData = {},
})
Lifecycle.HuskReaper.pending = {}
Lifecycle.OnZombieCreate(zEngine)
T.equal(Lifecycle.GetLiveShellTokenNPCId(zEngine), nil,
    "OnZombieCreate must strip stale live-shell tokens from pooled zombies")
T.equal(#zEngine._items(), 0,
    "OnZombieCreate must clear leftover pooled inventory when stale token was found")
T.equal(zEngine:isUseless(), false,
    "OnZombieCreate must restore useless=false on recycled pooled vanilla zombie")
T.equal(#Lifecycle.HuskReaper.pending, 0,
    "OnZombieCreate must not queue scrubbed vanilla zombie into HuskReaper")
local foundId3, strong3, weak3 = Internal.GetLiveShellIdentity(zEngine)
T.equal(foundId3, nil, "engine-recycled vanilla zombie has no NPC id")
T.equal(strong3, false, "engine-recycled vanilla zombie has no strong shell identity")
T.equal(weak3, false, "engine-recycled vanilla zombie is not marked useless")

-- Scenario 4: OnHuskZombieUpdate fallback call must NOT strip tokens from
-- chunk-loaded shells that legitimately need startup rehydration/identity.
local zChunk = makeZombie({
    npcId = "npc_pool_1",
    outfitID = 4390983,
    useless = false,
    modData = {},
})
Lifecycle.OnZombieCreate(zChunk, "husk_zombie_update")
T.equal(Lifecycle.GetLiveShellTokenNPCId(zChunk), "npc_pool_1",
    "husk_zombie_update source must preserve token on chunk-loaded shells")
