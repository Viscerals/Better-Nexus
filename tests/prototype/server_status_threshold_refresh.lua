-- The server HUD summary follows a change of the Intensity thresholds
-- (audits of test.9906). The scanner republished a summary only when its
-- signature changed, and the signature left the thresholds out: with the
-- same Intensity, level and maximum, new thresholds reached the scanner's own
-- summary but never the panel, which kept drawing the old marks.
-- Synthetic game data; no native HUD was observed.
local checks=0
local function check(v,msg) assert(v,msg);checks=checks+1 end
local F=dofile('tests/prototype/format5_support.lua')
local db=F.Database({});db.soulAshHudMode='nexus'
local H=F.Boot(db,function()
 CreateFrame('Frame','ProjectEbonholdPlayerRunFrame',UIParent)
 EbonholdIntensityData={intensity=275}
 ProjectEbonhold.Constants={MAX_INTENSITY=475,INTENSITY_LEVEL_1=75,INTENSITY_LEVEL_2=200,INTENSITY_LEVEL_3=275,
  INTENSITY_LEVEL_4=400,INTENSITY_LEVEL_5=475}
end)
H.Advance(2.5,.05)
local function Panel() return Nexus.Panel._lastModel.serverStatus end
local before=assert(Nexus.ServerStatus.GetSummary(),'SETUP: the scanner has a summary')
check(before.intensity==275 and before.intensityLevel==3 and before.intensityMax==475 and before.intensityThresholds[2]==200,
 'SETUP: Intensity 275, level 3 of a 475 maximum, second threshold 200')
check(Panel().intensityThresholds[2]==200,'SETUP: the panel shows the same thresholds')

-- 1. Only a threshold changes: the panel follows it.
ProjectEbonhold.Constants.INTENSITY_LEVEL_2=210
H.Advance(2.5,.05)
local after=Nexus.ServerStatus.GetSummary()
check(after.intensity==275 and after.intensityLevel==3 and after.intensityMax==475,'1: SETUP: Intensity, level and maximum are unchanged')
check(after.intensityThresholds[2]==210,'1: the scanner reads the new threshold')
check(Panel().intensityThresholds[2]==210,'1: the panel shows the new threshold: '..tostring(Panel().intensityThresholds[2]))

-- 2. Control: an unchanged summary is not published again.
local model=Nexus.Panel._lastModel.serverStatus
H.Advance(2.5,.05)
check(Nexus.Panel._lastModel.serverStatus.intensityThresholds[2]==210,'2: the thresholds stay as they are')
check(rawequal(Nexus.Panel._lastModel.serverStatus,model),'2: an unchanged summary gives the panel no new server status')
print('PASS server status threshold refresh: '..checks..' checks')
