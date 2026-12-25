-- Stable director debug model entry. Summary, group-detail, and final row
-- composition providers retain the original public model path.
do -- [folded from PNC_DirectorDebugModel_Core]
require "PNC/UI/Mobile/PNC_MobileGroupDebugModel"

PNC = PNC or {}
PNC.DirectorDebugModel = PNC.DirectorDebugModel or {}

local Model = PNC.DirectorDebugModel
local MobileModel = PNC.MobileGroupDebugModel

local function row(label, value, tone)
    return { label = tostring(label or ""),
        value = tostring(value == nil and "" or value), tone = tone }
end

function Model.GroupItems(snapshot)
    local output = {}
    for _, group in ipairs(snapshot and snapshot.groups or {}) do
        local mobile = group.mobile
        local state = mobile and MobileModel.StateText(mobile, group)
            or nil
        output[#output + 1] = { id = group.id, value = group,
            label = (mobile and "MOBILE / " or "")
                .. group.groupType .. " / " .. group.id,
            detail = (state and state .. " / " or "")
                .. group.mission .. " + " .. group.state
                .. (mobile and " / " .. tostring(mobile.presence) or "") }
    end
    return output
end

function Model.LocationItems(snapshot)
    local output = {}
    for _, location in ipairs(snapshot and snapshot.locations or {}) do
        output[#output + 1] = { id = location.id, value = location,
            label = location.type .. " / " .. location.id,
            detail = string.format("%.0f, %.0f | groups %d",
                location.x or 0, location.y or 0,
                #(location.occupantGroupIds or {})) }
    end
    return output
end

function Model.SectorItems(snapshot)
    local output = {}
    for _, sector in ipairs(snapshot and snapshot.population
        and snapshot.population.sectors or {}) do
        output[#output + 1] = { id = sector.id, value = sector,
            label = (sector.active and "ACTIVE / " or "SECTOR / ") .. sector.id,
            detail = string.format("G %d/%d  S %d/%d  sites %d",
                sector.groupCount or 0, sector.desiredGroups or 0,
                sector.settlementCount or 0, sector.desiredSettlements or 0,
                sector.candidatePool or 0) }
    end
    return output
end




Model.Internal = Model.Internal or {}
Model.Internal.row = row
end
do -- [folded from PNC_DirectorDebugModel_Summary]
-- Director and population summary rows.
PNC = PNC or {}
PNC.DirectorDebugModel = PNC.DirectorDebugModel or {}

local Model = PNC.DirectorDebugModel
local row = (Model.Internal or {}).row

local function appendDirectorRows(rows, snapshot, metrics)
    rows[#rows + 1] = row('Director', metrics.paused and 'PAUSED' or 'RUNNING',
        metrics.paused and 'warning' or 'success')
    rows[#rows + 1] = row('Registry', 'revision ' .. tostring(metrics.registryRevision or 0)
        .. (metrics.dirty and ' / dirty' or ' / saved'))
    rows[#rows + 1] = row('Population', string.format(
        'groups=%d traveling=%d active=%d actions=%d engaged=%d', metrics.groups or 0,
        metrics.traveling or 0, metrics.materialized or 0,
        metrics.activeActions or 0, metrics.engaged or 0))
    local mobileCounts = snapshot and snapshot.mobileCounts or {}
    rows[#rows + 1] = row('Mobile groups', string.format(
        'road=%d street=%d en_route=%d pending=%d',
        mobileCounts.road_roaming or 0,
        mobileCounts.street_roaming or 0,
        mobileCounts.en_route or 0,
        mobileCounts.arrival_pending or 0))
    rows[#rows + 1] = row('World', string.format(
        'locations=%d encounters=%d jobs=%d', metrics.locations or 0,
        metrics.encounters or 0, metrics.scheduledJobs or 0))
    rows[#rows + 1] = row('Director work', string.format(
        'actions=%d/%d queue=%d resolved=%d combat=%d retreat=%d casualty=%d invalidations=%d avgEncounter=%.2fms',
        metrics.actionsCompleted or 0, metrics.actionsStarted or 0,
        metrics.encountersQueued or 0, metrics.encountersResolved or 0,
        metrics.abstractCombats or 0, metrics.abstractRetreats or 0,
        metrics.casualties or 0, metrics.profileInvalidations or 0,
        metrics.averageEncounterProcessingMS or 0))
    local cg = snapshot and snapshot.corridorGraph or nil
    if type(cg) == 'table' then
        rows[#rows + 1] = row('Corridor graph', string.format(
            'seed=%s sectors=%d nodes=%d (hubs=%d poi=%d wild=%d) edges=%d heat=%d',
            tostring(cg.worldSeed or 0), cg.sectorCount or 0,
            cg.nodeCount or 0, cg.settlementNodeCount or 0,
            cg.poiNodeCount or 0, cg.wildNodeCount or 0,
            cg.edgeCount or 0, cg.trafficHeatCount or 0))
    end
    local sl = snapshot and snapshot.scavengeLedger or nil
    if type(sl) == 'table' then
        rows[#rows + 1] = row('Scavenge ledger', string.format(
            'tracked=%d/%d exhausted=%d regen=%dh rev=%d',
            sl.count or 0, sl.maxEntries or 64,
            sl.exhaustedCount or 0, sl.regenHours or 168, sl.revision or 1))
    end
    local em = snapshot and snapshot.eventMaterializer or nil
    if type(em) == 'table' then
        rows[#rows + 1] = row('Event materializer', string.format(
            'handlers=%d materialized=%d cleaned=%d errors=%d',
            em.handlerCount or 0, em.materialized or 0,
            em.cleanedUp or 0, em.errors or 0))
    end
    local sh = snapshot and snapshot.npcShares or nil
    if type(sh) == 'table' then
        rows[#rows + 1] = row('World NPC shares', string.format(
            'Looter=%.0f%% Scav=%.0f%% Refugee=%.0f%% Trader=%.0f%%',
            (sh.LOOTER or 0) * 100, (sh.SCAVENGER or 0) * 100,
            (sh.REFUGEE or 0) * 100, (sh.TRADER or 0) * 100))
    end
    local hz = snapshot and snapshot.hazardResolver or nil
    if type(hz) == 'table' then
        rows[#rows + 1] = row('Off-camera hazards', string.format(
            'providers=%d recentEvents=%d',
            hz.threatProviderCount or 0, #(hz.recentEvents or {})))
    end
    local af = snapshot and snapshot.aftermath or nil
    if type(af) == 'table' then
        rows[#rows + 1] = row('Aftermath & radio', string.format(
            'activeSites=%d broadcasts=%d',
            #(af.sites or {}), #(af.recentBroadcasts or {})))
    end
end

local function appendPopulationSummaryRows(rows, population)
    local pm = population.metrics or {}
    local resolved = population.resolved or {}
    local starter = population.starter or pm.starter or {}
    rows[#rows + 1] = row('POPULATION DIRECTOR',
        (pm.enabled and 'ENABLED' or 'DISABLED') .. ' / '
            .. (pm.paused and 'PAUSED' or 'RUNNING') .. ' / bootstrap='
            .. tostring(pm.bootstrapPhase or 'UNKNOWN'),
        pm.enabled and not pm.paused and 'success' or 'warning')
    rows[#rows + 1] = row('Population footprint', string.format(
        'players=%d activeSectors=%d', pm.players or 0, pm.activeSectors or 0))
    rows[#rows + 1] = row('Starter population', string.format(
        '%s attempts=%d settlement=%s completedAt=%.3f',
        starter.completed and 'READY' or 'PENDING',
        starter.attempts or 0, tostring(starter.settlementId or 'none'),
        starter.completedAt or 0), starter.completed and 'success' or 'warning')
    rows[#rows + 1] = row('World / population seed', tostring(
        starter.worldSeed or 'unavailable') .. ' / '
        .. tostring(starter.populationSeed or 'unavailable'))
    local starterRun = starter.lastRun or {}
    rows[#rows + 1] = row('Starter last attempt', string.format(
        'at=%.3f queried=%d discovered=%d sector=%s queued=%s reason=%s',
        starterRun.at or 0, starterRun.sectorsQueried or 0,
        starterRun.discovered or 0,
        tostring(starterRun.selectedSectorId or 'none'),
        tostring(starterRun.queued == true),
        tostring(starterRun.reason or 'none')))
    rows[#rows + 1] = row('Population groups', string.format(
        'desired=%d current=%d deficit=%d pending=%d',
        pm.desiredGroups or 0, pm.currentGroups or 0,
        pm.groupDeficit or 0, pm.pendingGroups or 0))
    rows[#rows + 1] = row('Population settlements', string.format(
        'desired=%d current=%d deficit=%d pending=%d',
        pm.desiredSettlements or 0, pm.currentSettlements or 0,
        pm.settlementDeficit or 0, pm.pendingSettlements or 0))
    rows[#rows + 1] = row('Population generation', string.format(
        'groups=%d/%d/%d settlements=%d/%d/%d npc=%d candidates=%d avg/max=%.2f/%.2fms',
        pm.groupSuccesses or 0, pm.groupAttempts or 0, pm.groupFailures or 0,
        pm.settlementSuccesses or 0, pm.settlementAttempts or 0,
        pm.settlementFailures or 0, pm.npcRecordsCreated or 0,
        pm.candidateEvaluations or 0, pm.averageProcessingMS or 0,
        pm.maxProcessingMS or 0))
    rows[#rows + 1] = row('Resolved density', string.format(
        'population=%.2f groups=%.2f settlements=%.2f recovery=%.2f/%.2f mp=%.2f',
        resolved.populationMultiplier or 0, resolved.roamingGroupMultiplier or 0,
        resolved.settlementMultiplier or 0,
        resolved.groupRegenerationMultiplier or 0,
        resolved.settlementRegenerationMultiplier or 0,
        resolved.multiplayerScaling or 0))
    rows[#rows + 1] = row('Generation bands', string.format(
        'exclude=%.0f restricted=%.0f preferred=%.0f',
        resolved.minPlayerGenerationDistance or 0,
        resolved.restrictedPlayerGenerationDistance or 0,
        resolved.preferredPlayerGenerationDistance or 0))
    local candidateMetrics = population.candidateMetrics or {}
    rows[#rows + 1] = row('Candidate discovery', string.format(
        'discovered=%d evaluated=%d rejected=%d metaQueries=%d matched=%d inspected=%d meta=%d starter=%d',
        candidateMetrics.discovered or 0,
        candidateMetrics.evaluated or 0, candidateMetrics.rejected or 0,
        candidateMetrics.metaQueries or 0, candidateMetrics.metaMatched or 0,
        candidateMetrics.metaInspected or 0,
        candidateMetrics.metaDiscovered or 0,
        candidateMetrics.starterDiscovered or 0))
    local discovery = population.selectedDiscovery or {}
    rows[#rows + 1] = row('Selected-sector discovery', string.format(
        'purpose=%s reason=%s matched=%d inspected=%d found=%d residential=%d seed=%s',
        tostring(discovery.purpose or 'not_run'),
        tostring(discovery.reason or 'not_run'), discovery.matched or 0,
        discovery.inspected or 0, discovery.found or 0,
        discovery.residential or 0, tostring(discovery.seed or 'none')))
    local store = population.store or {}
    rows[#rows + 1] = row('Population persistence', string.format(
        'revision=%d %s last=%s', store.revision or 0,
        store.dirty and 'DIRTY' or 'SAVED',
        tostring(store.lastMutationReason or 'none')))
end


Model.Internal = Model.Internal or {}
Model.Internal.appendDirectorRows = appendDirectorRows
Model.Internal.appendPopulationSummaryRows = appendPopulationSummaryRows
end
require "PNC/UI/Director/PNC_DirectorDebugModel_Groups"
do -- [folded from PNC_DirectorDebugModel_Detail]
-- Final detail composition for the director debug surface.
PNC = PNC or {}
PNC.DirectorDebugModel = PNC.DirectorDebugModel or {}

local Model = PNC.DirectorDebugModel
local Internal = Model.Internal or {}
local row = Internal.row
local appendDirectorRows = Internal.appendDirectorRows
local appendPopulationSummaryRows = Internal.appendPopulationSummaryRows
local appendSelectedSectorRows = Internal.appendSelectedSectorRows
local appendPopulationDetailRows = Internal.appendPopulationDetailRows
local appendGroupRows = Internal.appendGroupRows

local function appendLocationRows(rows, location)
    if not location then return end
    rows[#rows + 1] = row('LOCATION', location.id)
    rows[#rows + 1] = row('Type / position', location.type .. ' / '
        .. string.format('%.0f, %.0f, %.0f', location.x or 0,
            location.y or 0, location.z or 0))
    rows[#rows + 1] = row('Danger / scavenged',
        tostring(location.danger) .. ' / ' .. tostring(location.scavengedLevel))
    rows[#rows + 1] = row('Occupants',
        table.concat(location.occupantGroupIds or {}, ', '))
end

local function appendJobRows(rows, snapshot)
    for _, job in ipairs(snapshot and snapshot.jobs or {}) do
        rows[#rows + 1] = row('JOB ' .. job.name,
            string.format('every %.3fh / next %.3f / runs %d / errors %d',
                job.interval or 0, job.nextRun or 0, job.runs or 0, job.errors or 0),
            (job.errors or 0) > 0 and 'danger' or 'textMuted')
    end
end

local function appendEncounterRows(rows, snapshot)
    local encounters = snapshot and snapshot.recentEncounters or {}
    local first = math.max(1, #encounters - 7)
    for index = first, #encounters do
        local report = encounters[index]
        rows[#rows + 1] = row('ENCOUNTER ' .. tostring(report.id),
            tostring(report.outcome) .. ' / ' .. tostring(report.locationId)
                .. ' / seed ' .. tostring(report.seed)
                .. ' / ' .. table.concat(report.participants or {}, ' vs '),
            report.outcome == 'MATERIALIZATION_REQUIRED'
                and 'warning' or 'textMuted')
        for groupID, intent in pairs(report.intentScores or {}) do
            local scoreText = {}
            for _, name in ipairs({ 'IGNORE', 'AVOID', 'FLEE', 'NEGOTIATE',
                'EXTORT', 'ROB', 'ATTACK' }) do
                scoreText[#scoreText + 1] = name .. '='
                    .. string.format('%.1f', intent.scores and intent.scores[name] or 0)
            end
            rows[#rows + 1] = row('INTENT ' .. groupID,
                tostring(intent.selected) .. ' | ' .. table.concat(scoreText, ' '))
        end
        for _, roundReport in ipairs(report.combatResult
            and report.combatResult.roundReports or {}) do
            rows[#rows + 1] = row('COMBAT ROUND ' .. tostring(roundReport.round),
                'aggregate pressure/casualties available in report')
        end
    end
end

function Model.DetailRows(snapshot, group, location, sector, authorized, reason)
    if authorized ~= true then
        return { row('Authorization', reason, 'danger') }
    end
    local rows = {}
    local metrics = snapshot and snapshot.metrics or {}
    local population = snapshot and snapshot.population or {}
    appendDirectorRows(rows, snapshot, metrics)
    appendPopulationSummaryRows(rows, population)
    appendSelectedSectorRows(rows, sector)
    appendPopulationDetailRows(rows, population)
    if snapshot and snapshot.action then
        rows[#rows + 1] = row('Last action',
            tostring(snapshot.action.action) .. ': ' .. tostring(snapshot.action.reason),
            snapshot.action.ok and 'success' or 'danger')
    end
    if group then appendGroupRows(rows, group, snapshot) end
    appendLocationRows(rows, location)
    appendJobRows(rows, snapshot)
    appendEncounterRows(rows, snapshot)
    return rows
end
end
return PNC.DirectorDebugModel
