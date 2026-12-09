-- The refusals and notes of the Echo Journal chooser, the Wishlist editor and
-- the log window that a translated session still showed in English (sweep of
-- 2026-11-30 at dc9f972e): the Journal's three assignment refusals, the two
-- "this server Wishlist refuses some Echoes" notices, the saved-format note
-- inside the locked-Echo slot automation line, the reason code inside the
-- save-result hover and the tab code inside the log window's loading line.
--
-- EXPECT (fails until the 14 meanings below are catalog keys with an entry in
-- every pack):
--   in each of the six languages each of those texts is the session pack's
--   own entry for its key, with the slot number, the format number and every
--   worded value inside it from the same pack, and is not the English.
-- GUARD (passes before and after):
--   an English session shows every one of those lines byte for byte as
--   before (restated here, never read from the code under test); where the
--   seam answers only the English base for a key, a whole sentence is the
--   whole English sentence, and a worded value inside another key's sentence
--   (the note, the apply reason, the reason code, the tab code) is exactly
--   what that session showed before this change; with the seam unable to
--   answer, every line is the producer's English; the reasons and codes the
--   adapter, the controller and the Store report are the English they were.
-- Synthetic; no game client: the fluency of the wording, wrapping, glyphs and
-- faces in the 3.3.5a client are native and human evidence this does not give.
local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

-- tests/prototype/l10n_editor_refusal_reach.lua runs this file once more in one
-- pseudo session: with L10N_PSEUDO_SESSION set ({language, entries, install}) every
-- boot below takes that session, the seven languages are not run, and the failures
-- are returned instead of ending the process.
local PSEUDO=L10N_PSEUDO_SESSION
local realPrint=print
local said={}
local function Capture()
 said={}
 print=function(...)
  local parts={}
  for i=1,select('#',...) do parts[#parts+1]=tostring((select(i,...))) end
  said[#said+1]=table.concat(parts,' ')
 end
end
local function Done() print=realPrint end
local function Said(line) for _,s in ipairs(said) do if s==line then return true end end return false end
local function All() return table.concat(said,' // ') end

-- The English these surfaces showed at dc9f972e, restated.
local RED,ORANGE='|cffff6060Nexus:|r ','|cffff9040Nexus:|r '
local EN={
 target_changed='That Saved Build changed or could not be read after you chose it. Nothing was assigned. Open the Wishlist list and choose again.',
 wishlist_changed='wishlist changed; refresh and try again',
 identity_ambiguous='wishlist identity is ambiguous; refresh and try again',
 not_saved='Not saved: server Wishlist slot {slot} refuses some Echoes. The Nexus editor shows only its wanted Echoes and cannot keep those refusals, so saving it from Nexus would remove those refusals. Nothing was uploaded or assigned, and your edits are kept. Change this Wishlist in the game\'s Echo Journal instead.',
 apply_failed='couldn\'t apply: {reason}',
 apply_refused='this server Wishlist refuses some Echoes, and saving it from Nexus would remove those refusals; nothing was saved -- change it in the game\'s Echo Journal instead',
 session_only='locked-Echo slot automation is {state} for this session only: {note}.',
 on='on',
 note_format='saved data format {number} is kept unchanged and read-only',
 note_invalid='the saved data format marker is not valid, so saved data is kept unchanged and read-only',
 hover='Saved data cannot be written right now ({reason}), so what this save stored on this character (its assignment and locked targets) lasts only until you reload or log out.',
 hover_tail='The plan itself was uploaded and is not uploaded again.',
 loading='Loading {tab} log...',
}
local K={
 target_changed='editor.reason.that_saved_build_changed_or_could_not_be_read',
 wishlist_changed='editor.reason.wishlist_changed_refresh_and_try_again',
 identity_ambiguous='editor.reason.wishlist_identity_is_ambiguous_refresh',
 not_saved='editor.notify.server_slot_refused_entries',
 apply_refused='editor.notify.apply_refused_entries',
 note_format='editor.notify.note_saved_format_read_only',
 note_invalid='editor.notify.note_saved_format_invalid',
 -- Existing keys these lines are built with.
 apply_failed='editor.notify.apply_failed',session_only='editor.notify.auto_lock_session_only',
 on='editor.notify.value_on',hover='editor.tooltip.result_session_only',
 hover_tail='editor.tooltip.result_not_uploaded_again',loading='log.status.loading_tab',
}
-- The reason codes of Store.StateWriteStatus and their keys; English shows the code.
local WRITE_REASONS={['saved-format']='editor.value.write_reason_saved_format',database='editor.value.write_reason_database',
 identity='editor.value.write_reason_identity',lifecycle='editor.value.write_reason_lifecycle',
 ['migration-marker']='editor.value.write_reason_migration_marker',container='editor.value.write_reason_container',
 row='editor.value.write_reason_row'}
-- The log window's tab codes and the existing keys of their shown labels.
local TABS={{'boards','log.tab.recent_choices'},{'mismatch','log.tab.manual_overrides'},{'wishlist','log.tab.wishlist'},
 {'locked','log.tab.locked_echoes'},{'state','log.tab.status'},{'sync','log.tab.sync'},{'dps','log.tab.dps'},
 {'autolock','log.tab.slot_actions'},{'perf','log.tab.performance'},{'trace','log.tab.roll_trace'},
 {'errors','log.tab.errors'},{'peer','log.tab.advanced_peer'}}
-- The 14 meanings this change gives keys, with their kinds and English.
local NEW={
 {K.target_changed,'block',EN.target_changed},{K.wishlist_changed,'text',EN.wishlist_changed},
 {K.identity_ambiguous,'text',EN.identity_ambiguous},{K.not_saved,'template',EN.not_saved},
 {K.apply_refused,'block',EN.apply_refused},{K.note_format,'template',EN.note_format},
 {K.note_invalid,'block',EN.note_invalid},
}
for code,key in pairs(WRITE_REASONS) do NEW[#NEW+1]={key,'text',code} end

local function Fill(template,values)
 if type(template)~='string' then return nil end
 for _,value in pairs(values) do if type(value)~='string' then return nil end end
 return (template:gsub('{(%w+)}',function(slot) return values[slot] end))
end
local function Up(fn,name)
 for i=1,200 do
  local n,v=debug.getupvalue(fn,i)
  if n==nil then return nil end
  if n==name then return v end
 end
end

-- Fixture A: the Echo Journal's Wishlist chooser (as ux_assignment_consent_routes.lua).
local BUILD_A,BUILD_B,PLAIN,PLAIN_SLOT='Saved Build A','Saved Build B','Plain Plan',102
local function Rows()
 return {[1]={name=BUILD_A,verified=true,echoes={{spellId=200086,quality=2,stacks=1}}},
  [2]={name=BUILD_B,verified=true,echoes={{spellId=200087,quality=3,stacks=1}}},
  [PLAIN_SLOT]={name=PLAIN,verified=false,echoes={{spellId=200089,quality=1,stacks=1},{spellId=200090,quality=2,stacks=1}}},
  [103]={name='Other Plan',verified=false,echoes={{spellId=200091,quality=3,stacks=1}}}}
end
local function Reset()
 print=realPrint
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 ProjectEbonholdEchoJournal=nil;EchoJournalMicroButton=nil
 NexusEditorFrame=nil;NexusWishlistNameInput=nil;NexusWishlistEditorSwitchButton=nil
 NexusActiveWishlistSelector=nil;NexusWishlistOnlyPicker=nil;NexusWishlistAssignNowButton=nil
 NexusWishlistEditorLoadoutMenu=nil;NexusWishlistSaveOnlyButton=nil;NexusPanel=nil
 NexusLoadoutAssociationPanel=nil;NexusLogViewer=nil;NexusWishlistEditorSwitchMenu=nil
 NexusWishlistEditorRarityButton=nil;NexusWishlistEditorRarityRow=nil
 NexusWishlistRolePicker=nil;NexusWishlistRoleConfirm=nil;NexusWishlistRoleUseOwned=nil;NexusWishlistRoleCancel=nil
end
local function OrbService()
 return {IsStateKnown=function() return true end,GetCharges=function() return 0 end,
  IsOfferPending=function() return false end,RequestCharges=function() end,ConfirmSpend=function() return false end}
end
local function BootJournal(language)
 Reset()
 local H=dofile('tests/prototype/harness.lua')
 H.playerLevel=80
 H.perks.serverBuildSlots=Rows()
 H.perks.serverActiveSlot=1
 ProjectEbonhold.OrbService=OrbService()
 if language then NexusDB={settings={uiLanguage=language}} end
 if PSEUDO then PSEUDO.install() end
 H.Boot()
 H.Notify();Nexus.GameAdapter.Poll();H.Advance(1)
 if NexusQuickStart and NexusQuickStart:IsShown() then NexusQuickStart:Hide() end
 return H
end
local function OpenPicker()
 local journal=_G.ProjectEbonholdEchoJournal or CreateFrame('Frame','ProjectEbonholdEchoJournal',UIParent)
 journal:Show();Nexus.JournalTab.RefreshAssociations()
 local selector=_G.NexusActiveWishlistSelector
 if selector and selector:IsVisible() and not (_G.NexusWishlistOnlyPicker and NexusWishlistOnlyPicker:IsShown()) then selector:Click() end
 return _G.NexusWishlistOnlyPicker~=nil and NexusWishlistOnlyPicker:IsShown()
end
local function PickerRow(name)
 local picker=_G.NexusWishlistOnlyPicker
 for _,row in ipairs(picker and picker.children or {}) do
  if row.nameButton and row:IsVisible() and tostring(row.nameButton.text:GetText() or ''):find(name,1,true) then return row end
 end
end
-- One chooser click after `change` altered the server's state. Returns the
-- reason the adapter gave the Journal (read by a pass-through around the two
-- assignment calls; their answers are returned untouched).
local function ChooserClick(language,tag,change)
 local H=BootJournal(language)
 local A=Nexus.GameAdapter
 if not check(OpenPicker(),tag..'fixture: the chooser is open') then return nil end
 local row=PickerRow(PLAIN)
 if not check(row~=nil,tag..'fixture: the chooser lists the Wishlist') then return nil end
 change(H)
 local raw
 local set,first=A.SetLoadoutWishlist,A.SetFirstRunWishlist
 A.SetLoadoutWishlist=function(...) local ok,err=set(...);raw=err;return ok,err end
 Capture()
 row.nameButton:Click()
 Done()
 A.SetLoadoutWishlist,A.SetFirstRunWishlist=set,first
 return raw
end

-- Fixture B: a real controller on the real adapter and Store, its chat lines
-- taken from its notify callback (as wishlist_loadout_selector_slots.lua).
local WANTED={{spellId=201172,quality=0,stacks=1,locked=false}}
local function BootController(language)
 Reset()
 local H=dofile('tests/prototype/harness.lua')
 H.playerLevel=40
 H.AddEcho(201172,'Probe Echo',0,5)
 H.AddEcho(200768,'Refused Echo',0,5)
 H.service.GetServerMaxSlots=function() return 10 end
 H.service.GetServerActiveDesign=function() return 0 end
 H.perks.serverActiveSlot=1
 H.perks.serverBuildSlots={[1]={name='Live',verified=true,echoes={}},
  [102]={name='Mixed Plan',verified=false,echoes={{spellId=201172,quality=0,stacks=1,locked=false},
   {spellId=200768,quality=0,stacks=1,locked=false,avoid=true}}}}
 if language then NexusDB={settings={uiLanguage=language}} end
 if PSEUDO then PSEUDO.install() end
 H.Boot()
 H.Advance(5)
 return H
end

-- Fixture C: a saved profile this version keeps read-only (format5_support.lua).
local F=dofile('tests/prototype/format5_support.lua')
local function BootReadOnly(language,version,mutate,host)
 Reset()
 local db=F.Database({version=version,mutate=mutate})
 if language then db.settings.uiLanguage=language end
 if PSEUDO then PSEUDO.install() end
 local H=F.Boot(db,function(h)
  F.OrbService(h)
  h.playerLevel=1
  wipe(h.db)
  h.AddEcho(201172,'Arcane Bombardment',0,5)
  h.AddEcho(200767,'Arcane Bond',0,5)
  h.perks.serverActiveSlot=0
  h.perks.serverBuildSlots={}
  if host then host(h) end
 end)
 for _=1,100 do H.Advance(.05,.05) end
 return H
end
local function AutoLockBox(H)
 for _,f in ipairs(H.frames) do if f.kind=='CheckButton' and f._nexusAnchorSlot==6 then return f end end
end
local function TickAutoLock(H,tag)
 if not check(Nexus.FullUIWorkspaces.ShowPlan()==true,tag..'fixture: Plan opens') then return false end
 local box=AutoLockBox(H)
 if not check(box~=nil,tag..'fixture: Plan has the locked-Echo slot automation box') then return false end
 Capture()
 box:SetChecked(true);box:GetScript('OnClick')(box)
 Done()
 return true
end

for _,language in ipairs(PSEUDO and {PSEUDO.language} or {false,'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 language=language or nil
 local tag=(language or 'English')..': '
 local pack

 -- 1. The Journal chooser: the Saved Build changed after it was shown.
 ChooserClick(language,tag,function(H) H.perks.serverBuildSlots[1].echoes={{spellId=200088,quality=0,stacks=1}} end)
 local Loc=Nexus.Localization
 check(Loc.ActiveLanguage()==(language or 'enUS'),tag..'fixture: the session language',tostring(Loc.ActiveLanguage()))
 pack=PSEUDO and PSEUDO.entries or (language and Nexus.LocalizationPacks[language].entries or nil)
 -- What a key is expected to show: the pack's own entry (nil while it has
 -- none), or the old English.
 local function Shown(key,english) if pack then return pack[key] end return english end
 -- 0. The catalog: every meaning is a key of its kind with the old English.
 for _,row in ipairs(NEW) do
  local key,kind,english=row[1],row[2],row[3]
  if pack then
   check(Loc.Has(key)==true and Loc.Kind(key)==kind,tag..'the meaning is a catalog key of its kind: '..key,tostring(Loc.Kind(key)))
   check(Nexus.LocalizationEnglish[key]==english,tag..'its English is the English its surface showed before: '..key,
    tostring(Nexus.LocalizationEnglish[key]))
   local entry=pack[key]
   check(type(entry)=='string' and not entry:find('[%c|]'),tag..'the pack holds a one-line entry without a bar: '..key,tostring(entry))
   -- A reason code may stay as it is only in English.
   check(type(entry)=='string' and entry~=english,tag..'the pack\'s entry is not the English: '..key,tostring(entry))
  end
 end
 check(Said(RED..tostring(Shown(K.target_changed,EN.target_changed))),tag..'chooser, Saved Build changed: the refusal',All())
 check(pack==nil or not Said(RED..EN.target_changed),tag..'chooser, Saved Build changed: not the English',All())

 -- 2. The server Wishlist in the clicked row's slot changed.
 local raw=ChooserClick(language,tag,function(H) H.perks.serverBuildSlots[PLAIN_SLOT].echoes={{spellId=200092,quality=0,stacks=1}} end)
 check(raw==EN.wishlist_changed,tag..'the adapter\'s reason is the English it was (wishlist changed)',tostring(raw))
 check(Said(RED..tostring(Shown(K.wishlist_changed,EN.wishlist_changed))),tag..'chooser, Wishlist changed: the refusal',All())
 check(pack==nil or not Said(RED..EN.wishlist_changed),tag..'chooser, Wishlist changed: not the English',All())

 -- 3. Its slot is gone and two other slots hold the same contents.
 raw=ChooserClick(language,tag,function(H)
  local echoes=H.perks.serverBuildSlots[PLAIN_SLOT].echoes
  H.perks.serverBuildSlots[PLAIN_SLOT]=nil
  H.perks.serverBuildSlots[104]={name=PLAIN,verified=false,echoes=H.Clone(echoes)}
  H.perks.serverBuildSlots[105]={name=PLAIN,verified=false,echoes=H.Clone(echoes)}
 end)
 check(raw==EN.identity_ambiguous,tag..'the adapter\'s reason is the English it was (identity ambiguous)',tostring(raw))
 check(Said(RED..tostring(Shown(K.identity_ambiguous,EN.identity_ambiguous))),tag..'chooser, identity ambiguous: the refusal',All())
 check(pack==nil or not Said(RED..EN.identity_ambiguous),tag..'chooser, identity ambiguous: not the English',All())

 -- Fallback of the three (same boot): the seam answering only the English
 -- base for the key, then no answer at all, shows the whole English.
 Loc=Nexus.Localization
 local text,format=Loc.Text,Loc.Format
 local function Without(keys)
  Loc.Text=function(key,p) if keys[key] then return text(key,{}) end return text(key,p) end
  Loc.Format=function(key,args,p) if keys[key] then return format(key,args,{}) end return format(key,args,p) end
 end
 local function Absent()
  Loc.Text=function() return Loc.UNAVAILABLE,'unavailable','test' end
  Loc.Format=function() return Loc.UNAVAILABLE,'unavailable','test' end
 end
 local function Restore() Loc.Text,Loc.Format=text,format end
 local function JournalLines()
  Capture();Nexus.JournalTab.SayTargetChanged();Done()
  return said[1],Nexus.UserText.Recognized(EN.wishlist_changed),Nexus.UserText.Recognized(EN.identity_ambiguous)
 end
 for _,mode in ipairs({'base','absent'}) do
  if mode=='base' then Without({[K.target_changed]=true,[K.wishlist_changed]=true,[K.identity_ambiguous]=true}) else Absent() end
  local a,b,c=JournalLines();Restore()
  check(a==RED..EN.target_changed and b==EN.wishlist_changed and c==EN.identity_ambiguous,
   tag..'the three Journal refusals are the whole English when the seam gives '..mode,tostring(a)..' / '..tostring(b)..' / '..tostring(c))
 end

 -- 4. Save of a server Wishlist that refuses some Echoes, and an upload the
 -- adapter refuses for the same reason.
 do
  local H=BootController(language)
  Loc=Nexus.Localization;text,format=Loc.Text,Loc.Format
  pack=PSEUDO and PSEUDO.entries or (language and Nexus.LocalizationPacks[language].entries or nil)
  local A=Nexus.GameAdapter
  local mirror=A.Slots().bySlot[102]
  check(type(mirror)=='table' and type(mirror.refused)=='table' and #mirror.refused==1,
   tag..'fixture: the adapter keeps the refusal of slot 102 apart')
  local messages={}
  local function New(store)
   local c=Nexus.WishlistInternals.Controller.New({model=Nexus.WishlistModel.New(),store=store,
    accountRoot=function() return {} end,notify=function(t) messages[#messages+1]=tostring(t) end})
   c.Initialize(A)
   return c
  end
  local function NotSaved()
   messages={}
   local c=New(Nexus.Store)
   local opened=c.BeginWishlist({slot=102,name='Mixed Plan',key=A.WishlistKey(WANTED),echoes=H.Clone(WANTED)},nil)
   local data,why=c.PrepareApply()
   return opened,data,why,messages[#messages]
  end
  local opened,data,why,line=NotSaved()
  check(opened==true and data==nil and why=='refused_entries',tag..'the save is refused with the reason code it had',tostring(opened)..' / '..tostring(why))
  local english=RED..Fill(EN.not_saved,{slot='102'})
  check(line==RED..tostring(Fill(Shown(K.not_saved,EN.not_saved),{slot='102'})),tag..'not saved, the Wishlist refuses Echoes: the notice',line)
  check(pack==nil or line~=english,tag..'not saved, the Wishlist refuses Echoes: not the English',line)
  check(Nexus.UserText.EnglishMessage(english)==english,tag..'the producer\'s line is the English it was (not saved)',Nexus.UserText.EnglishMessage(english))
  for _,mode in ipairs({'base','absent'}) do
   if mode=='base' then Without({[K.not_saved]=true}) else Absent() end
   local _,_,_,fallback=NotSaved();Restore()
   check(fallback==english,tag..'not saved: the whole English when the seam gives '..mode,fallback)
  end

  local function Apply()
   messages={}
   local backing={}
   local c=New({State=function() return backing end,Settings=function() return {} end})
   local imported=c.LoadImported({entries=H.Clone(WANTED),name='Plan R',class='MAGE'},'Plan R')
   local prepared=c.PrepareApply('Plan R',c.INTENT.SAVE_CHANGES)
   if not (imported==true and type(prepared)=='table') then return false end
   local upload=A.UploadWishlist
   A.UploadWishlist=function() return false,'refused_entries' end
   local mark=#messages
   local accepted,reason=c.AcceptApply(prepared)
   A.UploadWishlist=upload
   return accepted,reason,messages[mark+1]
  end
  local accepted,reason,shown=Apply()
  check(accepted==false and reason=='refused_entries',tag..'the upload refusal keeps its reason code',tostring(reason))
  local englishApply=RED..Fill(EN.apply_failed,{reason=EN.apply_refused})
  check(shown==RED..tostring(Fill(Shown(K.apply_failed,EN.apply_failed),{reason=Shown(K.apply_refused,EN.apply_refused)})),
   tag..'could not apply, the Wishlist refuses Echoes: the notice',shown)
  check(pack==nil or PSEUDO or (type(shown)=='string' and not shown:find(EN.apply_refused,1,true)),
   tag..'could not apply: the reason is not the English',shown)
  -- The reason alone answering its English base: what this session showed before.
  Without({[K.apply_refused]=true})
  local _,_,before=Apply();Restore()
  check(before==RED..Fill(pack and pack[K.apply_failed] or EN.apply_failed,{reason=EN.apply_refused}),
   tag..'could not apply: a reason the pack lacks is shown as this session showed it before',before)
  Without({[K.apply_refused]=true,[K.apply_failed]=true})
  local _,_,whole=Apply();Restore()
  check(whole==englishApply,tag..'could not apply: the whole English when the seam gives the base for both',whole)
  Absent()
  local _,_,none=Apply();Restore()
  check(none==englishApply,tag..'could not apply: the whole English when the seam gives nothing',none)
 end

 -- 5. A read-only saved profile (format 6): the save-result hover, the
 -- locked-Echo slot automation note and the log window's loading line.
 do
  local H=BootReadOnly(language,6)
  Loc=Nexus.Localization;text,format=Loc.Text,Loc.Format
  pack=PSEUDO and PSEUDO.entries or (language and Nexus.LocalizationPacks[language].entries or nil)
  check(Nexus.MainInternals.SavedRootReadOnlyV1()~=nil,tag..'fixture: the saved profile is read-only')
  local status=Nexus.Store.StateWriteStatus()
  check(status.mode=='unavailable' and status.reason=='saved-format',tag..'the Store\'s reason code is the code it was',tostring(status.reason))

  -- The locked-Echo slot automation box of Plan.
  local function Note(number)
   return ORANGE..tostring(Fill(Shown(K.session_only,EN.session_only),{state=Shown(K.on,EN.on),
    note=Fill(Shown(K.note_format,EN.note_format),{number=number})}))
  end
  local englishNote=ORANGE..Fill(EN.session_only,{state=EN.on,note=Fill(EN.note_format,{number='6'})})
  if TickAutoLock(H,tag) then
   check(Said(Note('6')),tag..'automation for this session only: the line with its note',All())
   check(pack==nil or PSEUDO or not All():find('saved data format 6 is kept unchanged',1,true),tag..'automation for this session only: the note is not the English',All())
   local owner=Nexus.MainInternals.StoreAuthorityOwner
   local result=owner.UpdateSettingsV1('autoLockEchoes',true)
   check(type(result)=='table' and result.mode=='session' and result.note==Fill(EN.note_format,{number='6'}),
    tag..'the Store\'s note is the English it was',type(result)=='table' and result.note)
   local controller
   for _,fn in pairs(Nexus.WishlistEditor) do
    if type(fn)=='function' then controller=controller or Up(fn,'wishlistController') end
   end
   if check(type(controller)=='table' and type(controller.SetAutoLockEnabled)=='function',tag..'fixture: the editor\'s controller') then
    local function Again() Capture();controller.SetAutoLockEnabled(true);Done();return said[1] end
    Without({[K.note_format]=true})
    local before=Again();Restore()
    check(before==ORANGE..Fill(pack and pack[K.session_only] or EN.session_only,{state=pack and pack[K.on] or EN.on,
     note=Fill(EN.note_format,{number='6'})}),tag..'automation: a note the pack lacks is shown as this session showed it before',before)
    Without({[K.note_format]=true,[K.session_only]=true,[K.on]=true})
    local whole=Again();Restore()
    check(whole==englishNote,tag..'automation: the whole English when the seam gives the base for every part',whole)
    Absent()
    local none=Again();Restore()
    check(none==englishNote,tag..'automation: the whole English when the seam gives nothing',none)
   end
  end

  -- The log window: the loading line names the tab.
  local show=Nexus.LogViewer.Show
  for _,tab in ipairs(TABS) do
   local code,labelKey=tab[1],tab[2]
   show(code)
   local box=Up(show,'editBox')
   local line=box and box:GetText()
   check(line==Fill(Shown(K.loading,EN.loading),{tab=pack and pack[labelKey] or code}),tag..'log window, loading line of tab '..code,line)
   check(pack==nil or (type(line)=='string' and line~=Fill(pack[K.loading],{tab=code})),tag..'log window: not the tab code, '..code,line)
   Without({[labelKey]=true})
   show(code)
   local before=box and box:GetText();Restore()
   check(before==Fill(Shown(K.loading,EN.loading),{tab=code}),tag..'log window: a label the pack lacks leaves the line as this session showed it before, '..code,before)
  end
  Without({[K.loading]=true,['log.tab.status']=true})
  show('state')
  local wholeLoading=Up(show,'editBox'):GetText();Restore()
  check(wholeLoading==Fill(EN.loading,{tab='state'}),tag..'log window: the whole English when the seam gives the base for both',wholeLoading)
  if _G.NexusLogViewer then NexusLogViewer:Hide() end

  -- A Wishlist created through the real editor, then the result row's hover
  -- (steps of stale_server_slot_save.lua; labels found through the seam).
  local function Button(...)
   for _,key in ipairs({...}) do
    local label=Loc.Text(key)
    for _,f in ipairs(H.frames) do
     if f.kind=='Button' and f:IsVisible() and f:GetText()==label then return f end
    end
   end
  end
  local function Catalog(id)
   for _,f in ipairs(H.frames) do
    if f.kind=='Button' and f:IsVisible() and f.status and f.data and f.data.spellId==id then return f end
   end
  end
  -- The row keeps the lines of its last render: render again, then hover.
  local renderer
  for _,fn in pairs(Nexus.WishlistEditor) do
   if type(fn)=='function' then renderer=renderer or Up(fn,'wishlistRenderer') end
  end
  local function Hover()
   if type(renderer)=='table' then renderer.RenderSaveResult() end
   local lines={}
   local add=GameTooltip.AddLine
   GameTooltip.AddLine=function(self,line,...) lines[#lines+1]=tostring(line);return add(self,line,...) end
   local found
   for _,r in ipairs(NexusEditorFrame.regions) do
    if r.kind=='FontString' and r:IsVisible() and tostring(r:GetText() or ''):find('RO-PLAN',1,true) then
     for _,f in ipairs(NexusEditorFrame.children) do
      local p=f.points and f.points[1]
      if f.kind=='Frame' and p and p[2]==r and f:GetScript('OnEnter') and f:IsVisible() then
       lines={}
       f:GetScript('OnEnter')(f)
       if #lines>0 then found=lines end
      end
     end
    end
   end
   GameTooltip.AddLine=add
   return found
  end
  local function HasLine(lines,line)
   for _,l in ipairs(lines or {}) do if l==line then return true end end
   return false
  end
  local function Create()
   Capture()
   if not ProjectEbonholdEchoJournal then CreateFrame('Frame','ProjectEbonholdEchoJournal',UIParent) end
   ProjectEbonholdEchoJournal:Show();Nexus.JournalTab.RefreshAssociations()
   local new=Button('editor.button.new_wishlist','journal.button.new_wishlist')
   if check(new~=nil,tag..'fixture: Plan has New Wishlist') then
    new:Click()
    local rowButton=Catalog(201172)
    if check(rowButton~=nil,tag..'fixture: the catalog lists the Echo') then rowButton:Click() end
    _G.NexusWishlistNameInput:SetText('RO-PLAN')
    local create
    for _,f in ipairs(H.frames) do
     if f.kind=='Button' and f:IsVisible() and f:IsEnabled() and (f:GetText()==Loc.Text('editor.button.create_and_assign')
      or f:GetText()==Loc.Text('editor.button.create_unassigned')) then create=f end
    end
    if check(create~=nil,tag..'fixture: Plan has its Create button') then
     create:Click()
     if H.popup then H.AcceptPopup() end
     H.Advance(4)
    end
   end
   Done()
  end
  Create()
  local englishHover=Fill(EN.hover,{reason='saved-format'})..' '..EN.hover_tail
  local function Sentence(reason)
   return tostring(Fill(Shown(K.hover,EN.hover),{reason=reason}))..' '..tostring(Shown(K.hover_tail,EN.hover_tail))
  end
  local lines=Hover()
  if check(type(lines)=='table',tag..'fixture: the save-result row has a hover') then
   check(HasLine(lines,Sentence(Shown(WRITE_REASONS['saved-format'],'saved-format'))),
    tag..'save-result hover: the session-only sentence with its reason',table.concat(lines,' // '))
   check(pack==nil or not table.concat(lines,' // '):find('(saved-format)',1,true),tag..'save-result hover: not the reason code',table.concat(lines,' // '))
   if not pack then check(HasLine(lines,englishHover),tag..'save-result hover: the English bytes it had',table.concat(lines,' // ')) end
   Without({[WRITE_REASONS['saved-format']]=true})
   local before=Hover();Restore()
   check(HasLine(before,Sentence('saved-format')),tag..'save-result hover: a reason the pack lacks is shown as this session showed it before',
    table.concat(before or {},' // '))
   Without({[WRITE_REASONS['saved-format']]=true,[K.hover]=true,[K.hover_tail]=true})
   local whole=Hover();Restore()
   check(HasLine(whole,englishHover),tag..'save-result hover: the whole English when the seam gives the base for every part',
    table.concat(whole or {},' // '))
   -- The Store's other reason codes, through the row's own line builder
   -- (their conditions are not driven here: the same result, another code).
   local controller
   for _,fn in pairs(Nexus.WishlistEditor) do
    if type(fn)=='function' then controller=controller or Up(fn,'wishlistController') end
   end
   local result=type(controller)=='table' and type(renderer)=='table' and controller.SaveResult(renderer.NameText()) or nil
   if check(type(result)=='table' and result.sessionOnly~=nil,tag..'fixture: the current save result') then
    for code,key in pairs(WRITE_REASONS) do
     result.writeReason=code
     local _,detail=renderer.SaveResultLines(result)
     check(HasLine(detail,Sentence(Shown(key,code))),tag..'save-result hover: the reason code '..code,
      table.concat(detail or {},' // '))
    end
    result.writeReason='some-later-code'
    local _,detail=renderer.SaveResultLines(result)
    check(HasLine(detail,Sentence('some-later-code')),tag..'save-result hover: a code without a key is shown as given',
     table.concat(detail or {},' // '))
   end
  end

  -- The same save while the game does not yet name the character: the Store
  -- reports `identity`, and the real hover says it in the session's words.
  H=BootReadOnly(language,nil,nil,function() UnitName=function() return 'Unknown' end end)
  Loc=Nexus.Localization;text,format=Loc.Text,Loc.Format
  status=Nexus.Store.StateWriteStatus()
  check(status.reason=='identity',tag..'fixture: the Store\'s reason code is identity',tostring(status.mode)..'/'..tostring(status.reason))
  renderer=nil
  for _,fn in pairs(Nexus.WishlistEditor) do
   if type(fn)=='function' then renderer=renderer or Up(fn,'wishlistRenderer') end
  end
  Create()
  lines=Hover()
  if check(type(lines)=='table',tag..'fixture: identity: the save-result row has a hover') then
   check(HasLine(lines,Sentence(Shown(WRITE_REASONS.identity,'identity'))),
    tag..'save-result hover, identity: the session-only sentence with its reason',table.concat(lines,' // '))
   check(pack==nil or not table.concat(lines,' // '):find('(identity)',1,true),tag..'save-result hover, identity: not the reason code',
    table.concat(lines,' // '))
   if not pack then
    check(HasLine(lines,Fill(EN.hover,{reason='identity'})..' '..EN.hover_tail),tag..'save-result hover, identity: the English bytes it had',
     table.concat(lines,' // '))
   end
  end
 end

 -- 6. A saved profile whose format marker is not valid: the other note.
 do
  local H=BootReadOnly(language,nil,function(db) db.settingsVersion='six' end)
  Loc=Nexus.Localization;text,format=Loc.Text,Loc.Format
  pack=PSEUDO and PSEUDO.entries or (language and Nexus.LocalizationPacks[language].entries or nil)
  local owner=Nexus.MainInternals.StoreAuthorityOwner
  local readOnly=Nexus.MainInternals.SavedRootReadOnlyV1()~=nil
  if check(readOnly,tag..'fixture: a profile with an invalid format marker is read-only') and TickAutoLock(H,tag) then
   local result=owner.UpdateSettingsV1('autoLockEchoes',true)
   check(type(result)=='table' and result.note==EN.note_invalid,tag..'the Store\'s note is the English it was (marker not valid)',
    type(result)=='table' and result.note)
   check(Said(ORANGE..tostring(Fill(Shown(K.session_only,EN.session_only),{state=Shown(K.on,EN.on),note=Shown(K.note_invalid,EN.note_invalid)}))),
    tag..'automation for this session only, marker not valid: the line with its note',All())
   check(pack==nil or PSEUDO or not All():find(EN.note_invalid,1,true),tag..'automation, marker not valid: the note is not the English',All())
  end
 end
 Done()
end

print=realPrint
if PSEUDO then return failures end
if #failures>0 then
 for _,f in ipairs(failures) do print('FAIL '..f) end
 print('journal_editor_refusal_languages: '..#failures..' failure(s)')
 os.exit(1)
end
print('journal_editor_refusal_languages: PASS')
