-- Owner: ProjectHoomans  Package: ProjectHoomans.AutonomyAd

PNC = PNC or {}
PNC.AutonomyAd = PNC.AutonomyAd or {}

local Registry = {
    schema = "psychopatz.autonomy-ad.runtime-plan.v1",
    version = 1,
    owner = "ProjectHoomans",
    package = "ProjectHoomans.AutonomyAd",
    fingerprint = "66846275f03d4c1d44f29c3b9f326751b632f5d56a5b659969cba95dbdccb5f2",
    ads = {},
    situations = {},
}

local dom = require "PNC/AutonomyAd/Ads/Colony"
for adID, spec in pairs(dom.ads or {}) do Registry.ads[adID] = spec end
for sitID, spec in pairs(dom.situations or {}) do Registry.situations[sitID] = spec end

function Registry.GetAd(adID)
    return Registry.ads[tostring(adID or '')]
end

function Registry.GetSituation(sitID)
    return Registry.situations[tostring(sitID or '')]
end

PNC.AutonomyAd.Registry = Registry
return Registry
