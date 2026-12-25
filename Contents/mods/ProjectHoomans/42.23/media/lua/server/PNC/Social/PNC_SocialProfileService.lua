-- Stable server-authoritative social-profile entry point.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.SocialProfiles = PNC.SocialProfiles or {}
PNC.SocialProfiles.Internal = PNC.SocialProfiles.Internal or {}

local SocialProfiles = PNC.SocialProfiles
SocialProfiles.RuntimePlayers = SocialProfiles.RuntimePlayers
    or setmetatable({}, { __mode = "k" })

require "PNC/Social/SocialProfileService/PNC_SocialProfileService_Core"
require "PNC/Social/SocialProfileService/PNC_SocialProfileService_Players"
require "PNC/Social/SocialProfileService/PNC_SocialProfileService_NPCs"
-- [folded from PNC_SocialProfileService_Math.lua]
do
local SocialProfiles = PNC.SocialProfiles
local ProfileMath = PNC.SocialProfileMath

function SocialProfiles.IsGenderCompatible(...)
    return ProfileMath.IsGenderCompatible(...)
end

function SocialProfiles.AreMutuallyOrientationCompatible(...)
    return ProfileMath.AreMutuallyOrientationCompatible(...)
end

function SocialProfiles.ModifySocialEvent(...)
    return ProfileMath.ModifySocialEvent(...)
end
end

return SocialProfiles
