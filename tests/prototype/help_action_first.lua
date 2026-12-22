-- Action-first Help and player guide (BN-OWNER-HELP-ACTION-FIRST-001).
-- Reads the real Help pages through their real entry points and the packaged
-- guide. Checks meaning, not wording alone: warnings stand before the action
-- they qualify; Max, retries, DPS records, unknown locked roles and the
-- reporting route are described as the product behaves; every quoted control
-- label exists in the UI source; reading changes nothing. Native text fit is
-- not established here (conservative token-width model only).
local H=dofile('tests/prototype/harness.lua');H.Boot()
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
local function has(text,s) return type(text)=='string' and text:find(s,1,true)~=nil end
local function before(text,a,b,label)
 local i,j=text:find(a,1,true),text:find(b,1,true)
 check(i and j and i<j,label..' ("'..a..'" before "'..b..'")')
end
local actions,sent=#H.actions,#H.sent
local auto=Nexus.RecomputeStats().autoEnabled

-- Pages and ids are the existing ones (entry points open a page by its id);
-- issue #169 added Questions (FAQ). The Reference's short topics (2026-12-15)
-- list Questions before About, the approved order.
local ids={}
for _,p in ipairs(Nexus.Help.Pages) do ids[#ids+1]=p.id end
check(table.concat(ids,',')=='start,wishlists,rolling,sharing,orbs,troubleshooting,faq,about','page ids, in the approved order: '..table.concat(ids,','))
-- A page opens as its short article; its complete text is shown in place by
-- the topic's Show details button. Page(id) is that complete text as the
-- player reaches it (V.HelpExpand: the Show details click; V.HelpDocument: the
-- shown detail parts in pool order, joined at part boundaries by a line break).
local V=dofile('tests/prototype/view_regression_support.lua')
local function Page(id)
 Nexus.Help.Show(id)
 return V.HelpDocument(V.HelpExpand(NexusHelpWindow))
end
local start,wishlists,rolling,sharing,orbs,trouble=Page('start'),Page('wishlists'),Page('rolling'),Page('sharing'),Page('orbs'),Page('troubleshooting')
local file=assert(io.open('README-PROTOTYPE.md','rb'));local guide=file:read('*a');file:close()
guide=guide:gsub('%s+',' ')

-- 1. The active Saved Build warning stands before the step that turns Auto ON.
before(start,'With Auto ON, Nexus may replace that active Saved Build','Click Auto OFF','Help start: warning before the Auto step')
before(start,'With Auto ON, Nexus may replace that active Saved Build','Click Create & assign','Help start: warning before Create & assign')
check(has(start,'Click Create & assign for a new or imported plan. It saves the plan and makes it the target of the loadout shown in the editor.'),'Create & assign saves and targets (it is not a blank-plan button)')
check(has(start,'For an existing Wishlist, click Save changes.'),'Save changes is for an existing Wishlist')
before(rolling,'Automatic save is separate from Take, Banish, Reroll and Freeze.','1. Click Auto OFF','Help rolling: warning before the Auto step')
before(guide,'### Automatic save and your Saved Build','Click **Auto OFF**','guide: automatic-save section before the Auto step')
check(has(rolling,'Auto OFF does not turn Nexus off'),'Auto is not addon enablement')
check(has(trouble,'Hide Nexus Panel') and has(trouble,'only hides the panel'),'hiding the panel is not disabling Nexus')
check(has(trouble,'only when no action is active or pending: log out to character selection, click AddOns'),'turning Nexus off: guarded, client path')
check(has(guide,'only when no action is active or pending: log out to character selection'),'guide: turning Nexus off guarded')
check(has(trouble,'UNVERIFIED hint') and has(guide,'UNVERIFIED hint'),'peer update reports are unverified hints')

-- 2. Start/Stop (2026-11-19, user/coordinator-approved wording): there is no
-- maximum, Max or budget to describe; Start begins a run, Stop ends it.
check(has(orbs,'There is no maximum to set') and has(orbs,'and Help spend nothing') and not has(orbs,'Max returns'),'no maximum to set; opening and Help spend nothing')
check(not has(orbs,'up to 1000') and not has(orbs,'Typing an amount'),'no balance-following maximum is described')
check(not has(orbs,'approved maximum'),'no approved maximum is described')
check(not has(orbs,'whole number from 1 to 10,000'),'no maximum to type is described')
check(has(orbs,'A maximum saved by an earlier version is kept but not used'),'legacy saved values kept, and not used')
check(has(orbs,'After a run ends, click Start to begin a new one') and not has(orbs,'Confirm new run'),'a new run is a new Start')
for _,text in ipairs({orbs,guide}) do
 check(not text:find('Max starts',1,true) and not text:find('Max approves',1,true) and not text:find('Max changes',1,true),'Max never described as starting or approving')
end
check(has(orbs,'Closing the window does not stop a run. Use Stop'),'closing is not stopping')
check(has(orbs,'A run has no Advanced exclusions or Recheck'),'no Recheck or Advanced control is described')
check(has(orbs,'do not clear it') or has(orbs,'does not clear it') or has(orbs,'do not clear'),'unresolved receipt is not cleared by relog or controls')
before(orbs,'if that action\'s offer is still open','choose in that window','narrow manual case: prerequisite before the action')

-- 3. No retry advice for an unconfirmed action; the empty state is not completion.
check(has(rolling,'Waiting for the game to confirm the last Echo action.') and has(rolling,'Do not choose again or reload; wait.'),'unconfirmed action: wait, do not choose again')
check(has(rolling,'No Echo choice is showing.') and has(rolling,'It does not mean the run is finished, and it is not a reason to retry.'),'empty state is not completion or a retry reason')
for _,text in ipairs({rolling,orbs,guide}) do
 check(not text:lower():find('choose again if',1,true) and not text:lower():find('try again',1,true),'no retry advice')
end

-- 4. DPS records and locked roles.
check(has(sharing,'Require both DPS records') and has(sharing,'It is not build quality, outside verification, or finished Sync.'),'both-DPS is availability, not verification')
check(has(sharing,'Nexus treats its locked targets as unknown, not as none'),'unknown locked roles are not zero')
check(has(guide,'unknown, not as none'),'guide: unknown locked roles are not zero')
check(has(sharing,'Owner identity not established.') and has(sharing,'It is not proof of identity.'),'readable names are not identity')

-- 5. Reporting: route, session-only evidence, private file, failure exception.
for label,text in pairs({Help=trouble,guide=guide}) do
 check(has(text,'/nexus report'),label..': report command')
 check(has(text,'before any reload'),label..': capture before reloading')
 check(has(text,'Copy Discord summary') and has(text,'click in the text') and has(text,'Ctrl+C'),label..': copy the Discord summary, with the click as the fallback')
 check(has(text,'Prepare private report file') and has(text,'only when no action is active or pending'),label..': report file after no pending action')
 check(has(text,'WTF/Account/<ACCOUNT>/SavedVariables/NexusSupport.lua'),label..': report file path')
 check(has(text,'privately; never post it publicly'),label..': private file, never public')
 check(has(text,'Both Nexus and NexusSupport must be installed and enabled.'),label..': both addons required')
 check(has(text,'If reporting fails') and has(text,'You are not asked for logs that a broken reporting feature cannot create.'),label..': reporting-failure exception kept')
 check(has(text,'Do not clear logs or reset saved data'),label..': no clearing to recreate')
 check(not text:find('post it in a public',1,true) and not text:find('public issue',1,true),label..': no public posting of the file')
end
before(trouble,'Its incidents are kept for this session only.','/reload only when','session-only warning before any reload advice')

-- 6. Every quoted control label is a real label in the UI source.
local sources={}
for _,path in ipairs({'ui/Panel.lua','ui/OrbPanel.lua','ui/SupportReport.lua','ui/CommunityRenderer.lua','ui/Leaderboard.lua',
 'ui/WishlistRenderer.lua','ui/WishlistEditor.lua','ui/JournalTab.lua','ui/LogViewer.lua','core/UserText.lua','logic/OrbGuidance.lua'}) do
 local f=assert(io.open(path,'rb'));sources[#sources+1]=f:read('*a');f:close()
end
local all=table.concat(sources,'\n')
-- Issues #143/#148: EXTRA COPIES moved from a ui/Panel.lua literal to the
-- stable reviewed key panel.heading.extra_copies. Its evidence is the actual
-- consumer call that binds that key to the same widget (shedLabel, the
-- extra-copies heading) plus the exact English the real seam gives the key
-- in this English session. A data string alone, or a key no consumer binds,
-- never counts; every other label below is a source literal or a key bound
-- the same way (see the generic rule below).
local KEYED={['EXTRA COPIES']={key='panel.heading.extra_copies',
 bind='shedLabel:SetText((Nexus.Localization.Text("panel.heading.extra_copies")))'}}
local panelFile=assert(io.open('ui/Panel.lua','rb'));local panelSource=panelFile:read('*a');panelFile:close()
for _,label in ipairs({'Wishlist Editor','Create & assign','Create unassigned','Import','Save changes','Save & assign','Assign Wishlist','Unassign Wishlist',
 'Confirm locked targets & edit','Build Library','All Shared','Require both DPS records','Updating results...','Copy into Editor',
 'Share Build','Stop Sharing','Sync Now','Training Dummy','Lich King','Both records','Open Orbs...','Orbs / Lost Memories',
 'Max','Start','Pause','Resume','Stop','Start new run','Confirm new run','Advanced','Recheck','Hide Nexus Panel',
 'Copy Discord summary','Copy folder path','Prepare private report file','Prepare paged log export','Select this page','EXTRA COPIES','Different quality from target',
 'Needed','Target already met','Not on Wishlist','Auto ON','Auto OFF','Automation settings'}) do
 -- A string literal or a colour-coded span in the source, not any substring.
 local esc=label:gsub('%p','%%%0')
 if KEYED[label] then
  -- Keyed (see KEYED): its actual Panel binding and exact English, not a literal.
  local keyed=KEYED[label]
  local text,source,why=Nexus.Localization.Text(keyed.key)
  local english,base,reason=Nexus.Localization.Resolve(keyed.key)
  check(Nexus.Localization.ActiveLanguage()=='enUS' and Nexus.Localization.Kind(keyed.key)=='text'
   and text==label and source=='base' and why==nil and english==label and base=='base' and reason==nil
   and panelSource:find(keyed.bind,1,true)~=nil,'real label: '..label..' (key '..keyed.key..' bound by ui/Panel.lua, exact English)')
 else
  -- A source literal, or (full-UI localization) a reviewed static key whose
  -- exact English in this English session is the label and that one of
  -- these UI sources binds through a seam lookup. A data string alone, or a
  -- key no consumer looks up, never counts.
  local literal=all:find('"'..esc) or all:find(esc..'"') or all:find('|c%x%x%x%x%x%x%x%x'..esc) or all:find(esc..'|r')
  local bound
  if not literal then
   for _,key in ipairs(Nexus.Localization.Keys()) do
    local english,base,reason=Nexus.Localization.Resolve(key)
    if english==label and base=='base' and reason==nil and Nexus.Localization.Kind(key)=='text'
     and (all:find('Text("'..key..'")',1,true) or all:find('T("'..key..'")',1,true)) then bound=key;break end
   end
  end
  check(literal or (Nexus.Localization.ActiveLanguage()=='enUS' and bound),'real label: '..label)
 end
end

-- Quoted status lines exist as shown (colour codes aside): in a source
-- literal, or (full-UI localization) inside the exact English of a reviewed
-- key that one of these UI sources looks up through the seam.
local function keyedShows(line)
 for _,key in ipairs(Nexus.Localization.Keys()) do
  local kind=Nexus.Localization.Kind(key)
  local english,base,reason
  if kind=='text' or kind=='block' then english,base,reason=Nexus.Localization.Resolve(key)
  elseif kind=='template' then
   -- A template's literal English (its placeholders are code-filled), bound
   -- where a UI source names the key.
   english,base=Nexus.LocalizationEnglish[key],'base'
  end
  if english and base=='base' and reason==nil and has(english,line)
   and (all:find('Text("'..key..'")',1,true) or all:find('T("'..key..'")',1,true)
    or (kind=='template' and all:find('Format("'..key..'"',1,true))) then return key end
 end
end
for _,line in ipairs({'Waiting for the game to confirm the last Echo action.','No Echo choice is showing.','Auto ON — paused',
 'Owner identity not established.','Not prepared','Updating results...','Status: '}) do
 check(has(all,line) or (Nexus.Localization.ActiveLanguage()=='enUS' and keyedShows(line)),'real status text: '..line)
end

-- 7. Conservative fit: no unbreakable token wider than the Help body
-- (585 px) at 7 px per character.
for _,p in ipairs(Nexus.Help.Pages) do
 for token in p.text:gmatch('%S+') do check(#token*7<=585,'page '..p.id..': token fits the body width: '..token) end
end

-- 8. Reading every page, through every entry point, changes nothing.
-- /nexus reference reopens the reference pages on the page last shown; the
-- first topic list entry returns to Getting started. /nexus help opens the
-- guided setup coach instead (help.lua).
SlashCmdList.NEXUS('reference');check(NexusHelpWindow:IsShown(),'/nexus reference opens the reference pages')
local startEntry=NexusHelpWindow.tabs[1]
check(startEntry:GetText()=='Start' and #NexusHelpWindow.tabs==8,'the topic list leads with Start and lists eight pages')
startEntry:Click()
check(not startEntry:IsEnabled() and NexusHelpWindow.title:GetText()=='Nexus Reference - Getting started','the first topic returns to Getting started')
-- Each page has its short article and, under Show details, its complete text.
for i=1,#ids do
 check(#V.HelpShort(NexusHelpWindow)>60 and #V.HelpDocument(V.HelpExpand(NexusHelpWindow))>300,'page '..i..' has its short article and its text')
 Nexus.Help.Show(ids[i])
end
check(#H.actions==actions and #H.sent==sent and Nexus.RecomputeStats().autoEnabled==auto,'reading Help sends, acts and changes nothing')

-- 9. /nexus anchor (B-04): only an exact positive integer is set. Any other
-- argument keeps the previous preference and says the command's usage through
-- the existing usage line; explicit off and the bare command still clear. No
-- spell-ID upper bound is assumed. Nothing acts, sends or changes Auto.
local settings=Nexus.Store.Settings()
local ANCHOR_USAGE='/nexus anchor <spell ID>|off'
local usage,usageSource=Nexus.Localization.Format('command.chat.usage',{usage=ANCHOR_USAGE})
check(usageSource~='unavailable' and has(usage,ANCHOR_USAGE),'the anchor usage resolves through command.chat.usage: '..tostring(usage))
for _,value in ipairs({'abc','1.5','-1','0','1e309','-1e309','nan','inf'}) do
 settings.anchorSpellId=200001
 local mark=#H.chat+1
 SlashCmdList.NEXUS('anchor '..value)
 local said=table.concat(H.chat,'\n',mark)
 check(settings.anchorSpellId==200001,'anchor '..value..' keeps the previous anchor: '..tostring(settings.anchorSpellId))
 check(has(said,ANCHOR_USAGE) and not has(said,'preference set to'),'anchor '..value..' says the usage, not a new value: '..said)
end
for _,line in ipairs({'anchorr','anchor off now','anchor 200002 extra'}) do
 settings.anchorSpellId=200001
 SlashCmdList.NEXUS(line)
 check(settings.anchorSpellId==200001,line..' preserves the previous anchor')
end
settings.anchorSpellId=200001
local anchorMark=#H.chat+1
SlashCmdList.NEXUS('anchor 200002')
check(settings.anchorSpellId==200002 and has(table.concat(H.chat,'\n',anchorMark),'preference set to 200002'),'an exact positive integer is set and reported')
SlashCmdList.NEXUS('anchor off');check(settings.anchorSpellId==nil,'explicit off clears the anchor')
settings.anchorSpellId=200001
SlashCmdList.NEXUS('anchor');check(settings.anchorSpellId==nil,'the bare command still clears the anchor')
check(#H.actions==actions and #H.sent==sent and Nexus.RecomputeStats().autoEnabled==auto,'anchor commands act, send and change Auto nothing')

-- 10. Help before start-up completes (B-13). /nexus help, tutorial and guide
-- still open the guide while the Store has not admitted the saved root, and a
-- following world boundary writes no diagnostic key (diagnosticMeta,
-- rollTraceLog or any other) into that root. PLAYER_LOGOUT, already clean
-- with Auto OFF, stays a control. Fresh real runtimes; ADDON_LOADED starts
-- the real coordinator and no frame advance completes it.
local function Fresh()
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 NexusPanel=nil;NexusGuidedSetup=nil;NexusHelpWindow=nil
 return dofile('tests/prototype/harness.lua'),dofile('tests/prototype/startup_support.lua')
end
local function Ready() return Nexus.StartupStatus().coreReady==true end
local function CountAppends()
 local counts={all=0,early=0};local append=Nexus.DiagnosticLogs.Append
 Nexus.DiagnosticLogs.Append=function(...)
  counts.all=counts.all+1;if not Ready() then counts.early=counts.early+1 end
  return append(...)
 end
 return counts
end
for _,command in ipairs({'help','tutorial','guide'}) do
 for _,event in ipairs({'PLAYER_ENTERING_WORLD','PLAYER_LEAVING_WORLD','PLAYER_LOGOUT'}) do
  local label=command..'/'..event
  local P,T=Fresh()
  NexusDB=T.Profile(0,0);local raw=NexusDB
  T.Load();P.Fire('ADDON_LOADED','Nexus')
  check(not Ready(),label..': fixture start-up still pending')
  local before=P.Clone(raw);local acts,sends=#P.actions,#P.sent
  local appends=CountAppends()
  SlashCmdList.NEXUS(command)
  check(NexusGuidedSetup and NexusGuidedSetup:IsShown(),label..': the guide opens before start-up completes')
  check(T.Equal(before,raw),label..': the command alone changes no saved key')
  P.Fire(event)
  local added={};for k in pairs(raw) do if before[k]==nil then added[#added+1]=k end end;table.sort(added)
  check(not Ready() and NexusDB==raw,label..': still pending on the same raw root')
  check(#added==0 and raw.diagnosticMeta==nil and raw.rollTraceLog==nil,label..': no saved key added before readiness: '..table.concat(added,','))
  check(appends.early==0,label..': no diagnostic append before readiness: '..appends.early)
  check(T.Equal(before,raw),label..': the raw root is unchanged')
  check(#P.actions==acts and #P.sent==sends,label..': no action or send')
 end
end
-- Ready control: after start-up the same guide and world boundary still
-- record the roll-record boundary, never before readiness.
do
 local P=Fresh();P.Boot()
 check(Ready(),'ready control: start-up completed')
 SlashCmdList.NEXUS('help');check(NexusGuidedSetup and NexusGuidedSetup:IsShown(),'ready control: the guide opens')
 local appends=CountAppends();local acts=#P.actions
 P.Fire('PLAYER_ENTERING_WORLD')
 check(appends.all>0 and appends.early==0,'ready control: the ready world boundary still records: '..appends.all)
 check(#P.actions==acts,'ready control: no action')
end
print('PASS help_action_first checks='..checks)
