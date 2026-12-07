-- Static & runtime guard: enforces the zero-shim ConvoDSL token & filter
-- standard across all .convo files and validates PsychopatzCore.ConvoEngine
-- TextFilters (|duration, |ordinal, |possessive) and SceneLock diagnostics.
-- @allow-fault-injection: toggles BeatsAuditEnabled for unresolved token leak test
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function addCoreAndHoomansPaths()
    T.addPackagePaths({
        { "ProjectHoomans", "shared" },
        { "ProjectHoomans", "server" },
        { "ProjectHoomans", "client" },
        { "PsychopatzCore", "shared" },
    })
end

local BANNED_PREFIXES = {
    "addressee%.",
    "victim%.",
    "thief%.",
    "lost%.",
    "delegate%.",
    "^slot%.victim%.name$",
    "^slot%.item%.name$",
    "^slot%.loot%.name$",
    "^location%.phrase$",
    "^slot%.gossip_location$",
    "^place%.name$",
    "^target%.pronoun$",
    "_pronoun$",
}

T.test("all_convo_files_conform_to_canonical_token_and_filter_standard", function()
    addCoreAndHoomansPaths()
    local TextFilters = require("PsychopatzCore/ConvoEngine/TextFilters")
    local allowedFilters = TextFilters.LangFilters.EN

    local root = "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks"
    local pipe = io.popen('find "' .. root .. '" -type f -name "*.convo" | sort')
    T.truthy(pipe ~= nil, "find command available for ConvoBlocks scan")
    local files = {}
    for line in pipe:lines() do
        if line ~= "" then files[#files + 1] = line end
    end
    pipe:close()
    T.truthy(#files > 10, "expected to scan ConvoBlocks .convo files")

    local violations = {}
    for i = 1, #files do
        local path = files[i]
        local fh = io.open(path, "r")
        if fh then
            local content = fh:read("*a") or ""
            fh:close()
            for raw in string.gmatch(content, "{([a-zA-Z0-9_?.:|-]+)}") do
                local expr = raw
                if string.sub(expr, 1, 1) == "?" then
                    expr = string.sub(expr, 2)
                end
                local base, rest = string.match(expr, "^([^|]+)|?(.*)$")
                base = base or expr
                for j = 1, #BANNED_PREFIXES do
                    if string.find(base, BANNED_PREFIXES[j]) then
                        violations[#violations + 1] = path .. ": banned token {" .. raw .. "}"
                        break
                    end
                end
                if rest and rest ~= "" then
                    for spec in string.gmatch(rest, "[^|]+") do
                        local fname = string.match(spec, "^([^:]+)")
                        if fname and allowedFilters[fname] == nil then
                            violations[#violations + 1] = path .. ": unknown filter '|" .. fname .. "' in {" .. raw .. "}"
                        end
                    end
                end
            end
        end
    end
    T.equal(#violations, 0, "ConvoDSL token/filter violations:\n" .. table.concat(violations, "\n"))
end)

T.test("core_text_filters_duration_ordinal_possessive_and_scenelock_diagnostics", function()
    addCoreAndHoomansPaths()
    local TextFilters = require("PsychopatzCore/ConvoEngine/TextFilters")
    local SceneLock = require("PsychopatzCore/ConvoEngine/SceneLock")
    local Formatter = require("PNC/ConvoEngine/TokenFormatter")

    -- Smart duration, ordinal, possessive filters
    T.equal(TextFilters.Apply(0.5, "duration"), "half an hour", "0.5h duration")
    T.equal(TextFilters.Apply(1, "duration"), "an hour", "1h duration")
    T.equal(TextFilters.Apply(5, "duration"), "a few hours", "5h duration")
    T.equal(TextFilters.Apply(24, "duration"), "a day", "24h duration")
    T.equal(TextFilters.Apply(72, "duration"), "3 days", "72h duration")

    T.equal(TextFilters.Apply(1, "ordinal"), "first", "1 -> first")
    T.equal(TextFilters.Apply(2, "ordinal"), "second", "2 -> second")
    T.equal(TextFilters.Apply(3, "ordinal"), "third", "3 -> third")
    T.equal(TextFilters.Apply(21, "ordinal"), "21st", "21 -> 21st")

    T.equal(TextFilters.Apply("Elena", "possessive"), "Elena's", "Elena -> Elena's")
    T.equal(TextFilters.Apply("Marcus", "possessive"), "Marcus'", "Marcus -> Marcus'")

    -- SceneLock.Extend, ListActive, and blockedCount tracking
    SceneLock.Reset()
    SceneLock.Acquire("scene:test:1", { "npc_1", "npc_2" }, {
        ownerFamily = "world_looter_toll",
        minPriority = 95,
        ttlMs = 5000,
        now = 1000,
    })
    local allowed = SceneLock.AllowsDelivery("npc_1", { family = "world_loot", priority = 40 }, 2000)
    T.falsy(allowed, "unrelated loot beat blocked")
    T.truthy(SceneLock.Extend("scene:test:1", 8000, 2000), "Extend succeeds")
    local active = SceneLock.ListActive(3000)
    T.equal(#active, 1, "one active lock listed")
    T.equal(active[1].blockedCount, 1, "blockedCount increments on dropped beat")
    T.equal(active[1].remainingMs, 7000, "extended TTL reflected in remainingMs")
    SceneLock.Release("scene:test:1")
    T.equal(#SceneLock.ListActive(3000), 0, "released lock removed from ListActive")

    -- Opt-in unresolved token leak tracking when BeatsAuditEnabled == true
    PNC = PNC or {}
    PNC.PerformanceScalingDiagnostics = { BeatsAuditEnabled = true }
    Formatter.UnresolvedTokenCount = 0
    Formatter.RecentUnresolvedTokens = {}
    Formatter.Format("Hello {missing.tok}!", {})
    T.equal(Formatter.UnresolvedTokenCount, 1, "unresolved non-optional token recorded under BeatsAudit")
    T.equal(Formatter.RecentUnresolvedTokens[1], "missing.tok", "leaked token name captured")
    PNC.PerformanceScalingDiagnostics = nil
end)

T.finish()
