-- /nexus status says when saved data is read-only. On a saved profile this
-- build may not write (a newer format), every change lasts for the session
-- only and the saved profile is kept as it is; nothing announced it, and the
-- player found out when a change was gone after a reload. The reply now adds
-- the existing sentence "This session only: saved data is kept unchanged and
-- read-only." On an ordinary profile it is not printed.
-- Real Store read-only policy (tests/prototype/format5_support.lua).
local F=dofile('tests/prototype/format5_support.lua')
local checks=0;local function check(v,m) assert(v,m);checks=checks+1 end
local NOTE='This session only: saved data is kept unchanged and read-only.'
local function Status(H)
 local from=#H.chat
 SlashCmdList.NEXUS('status')
 local out={}
 for i=from+1,#H.chat do out[#out+1]=(tostring(H.chat[i]):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
 return table.concat(out,'\n')
end
-- A saved profile of a newer format: read-only.
local db=F.Database({version=6})
local input=F.Serialize(db)
local H=F.Boot(db)
for _=1,100 do H.Advance(.05,.05) end
check(Nexus.MainInternals.SavedRootReadOnlyV1()~=nil,'fixture: the saved profile is read-only')
local reply=Status(H)
local _,count=reply:gsub(NOTE:gsub('%p','%%%0'),'')
print('OBSERVED','read-only status lines containing the note: '..count)
check(count==1,'/nexus status says once that saved data is read-only for this session: '..reply)
check(F.Serialize(NexusDB)==input,'the saved profile is byte-identical after the reply')
-- An ordinary profile: no such line.
Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
H=F.Boot(F.Database({}))
for _=1,100 do H.Advance(.05,.05) end
check(Nexus.MainInternals.SavedRootReadOnlyV1()==nil,'control: an ordinary profile is writable')
check(not Status(H):find(NOTE,1,true),'control: /nexus status does not print the note')
print('PASS readonly_status_notice checks='..checks)
