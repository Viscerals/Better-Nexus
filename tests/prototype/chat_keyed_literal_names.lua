-- /nexus status, /nexus wishlist and /nexus dps print lines the localization
-- seam has already worded, with a player's Wishlist name, Saved Build name or
-- build title in a slot. Where the text was the English one (an English
-- session, or a translated session whose pack has no entry for the key) the
-- line then went through UserText.Message, the rewrite for a producer's raw
-- English, which matched its phrases inside the name: "UNARMED monk" was
-- shown as "No guaranteed offer observed monk", and a Wishlist named "no net
-- gain" turned the whole line into "Not saved: no additional matching
-- Wishlist copies were confirmed." A translated text was printed untouched.
--
-- EXPECT: a line the seam worded is shown as the seam worded it, the English
--   text as the translated one, in an English session and in a translated
--   one, so the name keeps the player's own bytes. The same holds, in either
--   session, for the exact English line kept when a slot value is above the
--   seam's bound (that line took the rewrite in a translation too).
-- GUARD: a line with no key keeps its rewrite in English: a producer's raw
--   line (TARGET: becomes WISHLIST:, the owned line becomes "Rolled Echoes
--   this run") and the two lines of Echo names (/nexus wishlist, /nexus
--   missing). UserText.Message itself is unchanged, an ordinary name prints
--   the bytes it printed before, the translated line stays marked with the
--   name inside it, and the commands send nothing and take no action.
-- Synthetic offline evidence only: no native chat, font or layout claim.
local S=dofile('tests/prototype/l10n_pseudo_support.lua')
local checks=0
local function check(v,m)assert(v,m);checks=checks+1 end
local PREFIX='|cff7fd5ffNexus:|r '

local H
-- pseudo: true for the whole pseudo pack, or the pack entries to install.
local function Boot(wishlistName,slotName,verified,pseudo)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;EchoOptimizer=nil
 if pseudo then S.InstallBootHook(nil,pseudo~=true and pseudo or nil) end
 H=dofile('tests/prototype/harness.lua')
 H.perks.serverActiveSlot=1
 H.perks.serverBuildSlots={[1]={name=slotName,verified=verified,
  echoes={{spellId=200001,quality=1,stacks=1},{spellId=200002,quality=2,stacks=1}}}}
 H.Boot()
 assert(Nexus.GameAdapter.SetLoadoutWishlistIdentity(1,wishlistName,{{spellId=200001,quality=1,stacks=2}}))
 H.Advance(2,.05)
end
local function Run(cmd)
 local first,sent,actions=#H.chat+1,#H.sent,#H.actions
 SlashCmdList.NEXUS(cmd)
 check(#H.sent==sent and #H.actions==actions,'/nexus '..cmd..' sends nothing and takes no action')
 local out={}
 for i=first,#H.chat do out[#out+1]=H.chat[i] end
 return out
end
-- The command's chat lines, and every text UserText.Message was given while
-- it ran (Print looks the function up at call time).
local function Rewritten(cmd)
 local T=Nexus.UserText
 local Message,seen=T.Message,{}
 T.Message=function(value) seen[#seen+1]=tostring(value);return Message(value) end
 local out=Run(cmd)
 T.Message=Message
 return out,seen
end
local function Has(lines,want) for _,l in ipairs(lines) do if l==want then return true end end return false end
local function Joined(lines) return table.concat(lines,'\n') end
local function Reading(name)
 local L=Nexus.Localization
 return L.Format('command.chat.wishlist_reading',{name="|cff7fff7f'"..name.."'|r",
  source=L.Text('command.value.wishlist_source_other'),echoes=L.Count(1),families=L.Count(1)})
end
local function Active(name,verified)
 local L=Nexus.Localization
 return L.Format(verified and 'command.chat.status_active_saved_build' or 'command.chat.status_active_desired_plan',
  {slot='1',name=name,count=L.Count(2)})
end

-- Names holding a phrase the rewrite changes in place, then names holding a
-- phrase for which it replaces the whole line.
local NAMES={'UNARMED monk','ARMED and ready','tight horizon','bracket fishing','TARGET: boss (synced)',
 'no net gain','payload changed','preview is stale','coverage lost: none','waiting for the server mirror',
 'locked roles remain unknown'}
for index,name in ipairs(NAMES) do
 local verified=index%2==1
 Boot(name,name,verified)
 check(Nexus.Localization.ActiveLanguage()=='enUS','English session')
 local reading,source=Reading(name)
 check(source=='base' and reading:find(name,1,true),'the seam words the reading line with the name in it: '..reading)
 local wishlist=Run('wishlist')
 check(wishlist[1]==PREFIX..reading,'/nexus wishlist shows the Wishlist name as given ('..name..'): '..tostring(wishlist[1]))
 local status=Run('status')
 check(Has(status,PREFIX..Active(name,verified)),
  '/nexus status shows the Saved Build name as given ('..name..'): '..Joined(status))
end

-- The last DPS note carries a build title. Under the seam's bound it is a
-- slot value; above it, SayFormat keeps the exact English line.
Boot('Plain name','Plain name',true)
Nexus.lastDpsNote='dummy: 1234 DPS (UNARMED monk)'
check(Has(Run('dps'),PREFIX..'Last session: dummy: 1234 DPS (UNARMED monk)'),'/nexus dps shows the build title in the note as given')
local long='dummy: 1234 DPS (UNARMED '..string.rep('n',1500)..')'
Nexus.lastDpsNote=long
check(Nexus.Localization.Format('command.chat.dps_last_session',{note=long})==Nexus.Localization.UNAVAILABLE,
 'the long note is above the bound of a text slot')
check(Has(Run('dps'),PREFIX..'Last session: '..long),'above the bound: the exact English line, with the title as given')
Nexus.lastDpsNote=nil

-- GUARD: an ordinary name prints the bytes it printed before, and the raw
-- producer lines of the same command keep their rewrite.
local wishlist=Run('wishlist')
check(wishlist[1]==PREFIX.."reading |cff7fff7f'Plain name'|r (from your wishlist) -- 1 echoes, 1 families",
 'ordinary name: the reading line is unchanged: '..tostring(wishlist[1]))
local status=Run('status')
check(Has(status,PREFIX.."ACTIVE slot 1 'Plain name': Saved Build with confirmed saved-run behavior, 2 echoes"),
 'ordinary name: the ACTIVE line is unchanged: '..Joined(status))
check(Has(status,PREFIX.."WISHLIST: |cff7fff7f'Plain name'|r (your wishlist) -- 1 echoes"),
 'the raw TARGET: line still reads WISHLIST: '..Joined(status))
check(Has(status,PREFIX..'Rolled Echoes this run: 0 echoes (server confirmed).'),
 'the raw owned line still reads Rolled Echoes this run: '..Joined(status))
-- GUARD: the lines with no key still pass through UserText.Message in
-- English; the lines the seam worded do not.
local seen
wishlist,seen=Rewritten('wishlist')
check(#wishlist==2 and #seen==1 and seen[1]:sub(1,2)=='  ' and wishlist[2]==PREFIX..seen[1],
 'of /nexus wishlist the Echo-name line takes the rewrite and the reading line does not: '..Joined(wishlist))
local missing
missing,seen=Rewritten('missing')
check(#missing==2 and #seen==1 and seen[1]:sub(1,2)=='  ' and missing[2]==PREFIX..seen[1],
 'of /nexus missing the Echo-name line takes the rewrite and the progress line does not: '..Joined(missing))
status,seen=Rewritten('status')
check(Has(seen,"TARGET: |cff7fff7f'Plain name'|r (your wishlist) -- 1 echoes"),'the raw TARGET: line still takes the rewrite')
check(not Has(seen,"ACTIVE slot 1 'Plain name': Saved Build with confirmed saved-run behavior, 2 echoes"),
 'the ACTIVE line the seam worded does not take it')
for _,cmd in ipairs{'dps','update'} do
 local out
 out,seen=Rewritten(cmd)
 check(#out>0 and #seen==0,'no line of /nexus '..cmd..' takes the rewrite: '..Joined(seen))
end
local T=Nexus.UserText
check(T.Message('save refused: no net gain over the saved build')=='Not saved: no additional matching Wishlist copies were confirmed.',
 'UserText.Message still says a raw refusal in its sentence')
check(T.Message('state UNARMED now')=='state No guaranteed offer observed now' and T.Message('tome lever 3')=='Echo-availability control #3',
 'UserText.Message still rewrites raw producer words')

-- GUARD: a translated text was shown untouched before and still is.
Boot('UNARMED monk','no net gain',true,true)
check(Nexus.Localization.ActiveLanguage()=='frFR','pseudo translation active')
local reading,source=Reading('UNARMED monk')
check(source=='candidate' and S.IsPseudo(reading) and reading:find("'UNARMED monk'",1,true),'the translated line is marked and holds the name: '..reading)
check(Run('wishlist')[1]==PREFIX..reading,'translated: /nexus wishlist shows the Wishlist name as given')
check(Has(Run('status'),PREFIX..Active('no net gain',true)),'translated: /nexus status shows the Saved Build name as given')
-- EXPECT: above the bound, the exact English line is shown as given here too.
Nexus.lastDpsNote=long
check(Has(Run('dps'),PREFIX..'Last session: '..long),'translated, above the bound: the exact English line, with the title as given')

-- EXPECT: where the pack has no entry for the key, the seam gives its English
-- (base) text in the translated session, and the name is shown as given.
local entries=S.PseudoEntries()
check(entries['command.chat.wishlist_reading']~=nil and entries['command.chat.status_active_saved_build']~=nil,
 'SETUP the pseudo pack holds both entries')
entries['command.chat.wishlist_reading']=nil
entries['command.chat.status_active_saved_build']=nil
Boot('UNARMED monk','no net gain',true,entries)
check(Nexus.Localization.ActiveLanguage()=='frFR','pseudo translation active, two entries absent')
reading,source=Reading('UNARMED monk')
check(source=='base' and reading:find("'UNARMED monk'",1,true),'the seam gives the English reading line: '..reading)
check(Run('wishlist')[1]==PREFIX..reading,'translated, no pack entry: /nexus wishlist shows the Wishlist name as given')
check(Has(Run('status'),PREFIX..Active('no net gain',true)),'translated, no pack entry: /nexus status shows the Saved Build name as given')

print('PASS chat_keyed_literal_names: '..checks..' checks')
