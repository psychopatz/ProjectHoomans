-- Owner: ProjectHoomans  Package: ProjectHoomans.WorkScenario

PNC = PNC or {}
PNC.WorkScenario = PNC.WorkScenario or {}

local Registry = {
    schema = "psychopatz.work-scenario.runtime-plan.v1",
    version = 1,
    owner = "ProjectHoomans",
    package = "ProjectHoomans.WorkScenario",
    fingerprint = "a6691e604cf11a745b2c0a075affef78fd2ab6aaeea6052fd674ddc2870def1f",
    workDefs = {},
    scenarios = {},
}

local dom = require "PNC/WorkScenario/Defs/Colony"
for k, v in pairs(dom.workDefs or {}) do Registry.workDefs[k] = v end
for k, v in pairs(dom.scenarios or {}) do Registry.scenarios[k] = v end

function Registry.GetWorkDef(workDefID)
    return Registry.workDefs[tostring(workDefID or '')]
end

function Registry.GetScenario(scenarioID)
    return Registry.scenarios[tostring(scenarioID or '')]
end

PNC.WorkScenario.Registry = Registry
return Registry
