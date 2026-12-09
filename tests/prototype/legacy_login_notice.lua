-- Older saved data that waits for the player's decision is announced at login.
-- A current profile beside a distinct, non-empty older WishlistRealizerDB
-- stops start-up until the player decides (/nexus legacy). The login was
-- silent: the sentence that says so was printed only as the reply to a Nexus
-- command. It is now printed once per session without one, and nothing is
-- read into, written to or decided about either saved table by it.
-- An ordinary profile prints no such line.
-- Real TOC boot, Store coordinator and lifecycle (legacy_recovery_support.lua).
local F=dofile('tests/prototype/format5_support.lua')
local S=dofile('tests/prototype/legacy_recovery_support.lua')
local checks=0;local function check(v,m) assert(v,m);checks=checks+1 end
local NOTE='Older saved data needs your decision. Type /nexus legacy to review it. Nothing is changed unless you confirm.'
local function Plain(text) return (tostring(text):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
local function Count(H)
 local n=0
 for _,line in ipairs(H.chat) do if Plain(line):find(NOTE,1,true) then n=n+1 end end
 return n
end
local legacy={settingsVersion=1,chars={LegacyAlt={note='legacy',
 loadoutWishlists={[1]={slot=1,name='Old plan',echoes={{spellId=300001,quality=2,stacks=1}}}}}},flag=false}
local legacyText=F.Serialize(legacy)
local H=F.Boot(S.Current(),function() WishlistRealizerDB=legacy end)
local s=Nexus.StartupStatus()
check(s.state=='failed' and s.reason=='LEGACY_DISPOSITION_REAUTH_REQUIRED','fixture: start-up stopped for the older-data decision: '..tostring(s.reason))
local saved=F.Serialize(NexusDB)
for _=1,200 do H.Advance(.05,.05) end
print('OBSERVED','lines at login without any command: '..Count(H))
check(Count(H)==1,'the login says once that older saved data needs a decision ('..Count(H)..')')
for _=1,400 do H.Advance(.05,.05) end
check(Count(H)==1,'and does not repeat it')
check(F.Serialize(NexusDB)==saved and F.Serialize(legacy)==legacyText and WishlistRealizerDB==legacy,'both saved tables are untouched by the notice')
-- The reply to a command still says it, as before.
local before=Count(H)
SlashCmdList.NEXUS('status')
check(Count(H)==before+1,'a Nexus command still answers with the same sentence')
-- An ordinary profile: no line.
Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
H=F.Boot(S.Current())
for _=1,400 do H.Advance(.05,.05) end
check(Nexus.StartupStatus().state~='failed','control: an ordinary profile starts')
check(Count(H)==0,'control: no such line on an ordinary profile')
print('PASS legacy_login_notice checks='..checks)
