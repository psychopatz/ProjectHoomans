-- Message-pack namespace key only (no 69.0 MHz Open World Band preset).
-- All scannable world-discovery, SOS, and ambient chatter broadcasts now route
-- through PsychopatzCore.RadioEphemeralSignals on standard FM walkie bands.
PNC = PNC or {}
PNC.RadioDiscoveryChannel = PNC.RadioDiscoveryChannel or {
    ID = "projecthoomans.frequency_scan",
    GUID = "PNC-SCAN-EPHEMERAL",
    FREQUENCY = 69000,
}

return PNC.RadioDiscoveryChannel
