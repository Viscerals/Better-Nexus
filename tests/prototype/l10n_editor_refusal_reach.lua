-- The refusals and notes of the Echo Journal chooser and the Wishlist editor on
-- their visible surfaces in a pseudo session.
-- journal_editor_refusal_languages owns the real triggers and the checks in
-- English and the six shipped languages. With L10N_PSEUDO_SESSION set it runs
-- once in that one session and returns its failures; this file sets it and
-- runs it, so that its checks are made on marked text and
-- tools/l10n_consumer_witness.py can observe what product code showed: the
-- chooser's three refusals and the two saved-format notes in chat, and the
-- save-result row's hover for the two reasons a real state gives there
-- (saved-format and identity).
-- One more real trigger is driven here, because that fixture reaches its line
-- only through a controller of its own with its own notify callback: the real
-- editor's Save of a server Wishlist that refuses some Echoes (the steps of
-- stale_server_slot_save.lua R1), which prints the "Not saved" notice in chat.
--
-- EXPECT: journal_editor_refusal_languages reports no failure in the pseudo
--   session; the real Save prints exactly the pack's "Not saved" line for slot
--   102 and uploads nothing.
-- GUARD: with a reason, a refusal and a note missing from the pack in turn the
--   fixture reports failures; with the "Not saved" entry missing the same Save
--   prints the whole English line.
-- No real trigger was found for these, which stay recorded and not counted:
--   editor.value.write_reason_database, _lifecycle and _migration_marker   the
--     Store reports each code for saved data of that kind (a root that is not a
--     table, an older saved variable that is not a table, a migration marker of
--     a later version), but Plan then lists no Echo, so nothing can be created
--     or saved and the save-result row with its hover never exists;
--   editor.value.write_reason_container and _row   saved data with a container
--     or a row that is not a table is answered by the saved-format check first
--     (container), or is not the row the Store reads (row);
--   editor.notify.apply_refused_entries   the adapter's own refusal of an
--     upload; for an opened Wishlist the controller's check of the same slot
--     refuses first with the "Not saved" notice. journal_editor_refusal_languages
--     reaches it only by replacing the adapter's upload call.
-- Synthetic offline evidence only: no fit, wrapping, glyph or native claim.
local S=dofile('tests/prototype/l10n_pseudo_support.lua')
local failures,checks={},0
local function check(ok,what,detail)
 checks=checks+1
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end
local realPrint=print

-- One run of journal_editor_refusal_languages in a pseudo session whose pack lacks `missing`.
local function RunFixture(missing)
 local entries=S.PseudoEntries()
 for _,key in ipairs(missing or {}) do
  assert(entries[key]~=nil,'a key of the catalog: '..key)
  entries[key]=nil
 end
 L10N_PSEUDO_SESSION={language='frFR',entries=entries,install=function() S.InstallBootHook(nil,entries) end}
 local ok,result=pcall(dofile,'tests/prototype/journal_editor_refusal_languages.lua')
 print=realPrint
 L10N_PSEUDO_SESSION=nil
 if not ok then return nil,result end
 return result
end
do
 local result,err=RunFixture()
 if check(type(result)=='table','journal_editor_refusal_languages: runs in the pseudo session and returns its failures',err) then
  check(#result==0,'journal_editor_refusal_languages: no failure in the pseudo session ('..#result..')',result[1])
 end
 for _,key in ipairs({'editor.value.write_reason_identity','editor.reason.wishlist_changed_refresh_and_try_again',
  'editor.notify.note_saved_format_invalid'}) do
  result,err=RunFixture({key})
  if check(type(result)=='table','without '..key..': the fixture runs and returns its failures',err) then
   check(#result>0,'without '..key..': the missing entry is reported')
  end
 end
end

-- The real editor's Save of a server Wishlist that refuses some Echoes.
local NOT_SAVED='editor.notify.server_slot_refused_entries'
local RED='|cffff6060Nexus:|r '
local NAME='REFUSED-PLAN'
local H,said
local function Boot(entries,saved,slots)
 print=realPrint
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonholdEchoJournal=nil
 NexusEditorFrame=nil;NexusWishlistNameInput=nil;NexusAssociatedWishlistDesignButton=nil;NexusPanel=nil
 S.InstallBootHook(nil,entries)
 local h=dofile('tests/prototype/harness.lua')
 h.playerLevel=1
 wipe(h.db)
 h.AddEcho(201172,'Arcane Bombardment',0,5)
 h.AddEcho(200767,'Arcane Bond',0,5)
 h.AddEcho(200768,'Arcane Blast',0,5)
 h.perks.serverActiveSlot=0
 h.perks.serverBuildSlots=slots or {}
 NexusDB=saved
 ProjectEbonhold.OrbService={IsStateKnown=function() return true end,GetCharges=function() return 0 end,
  IsOfferPending=function() return false end,RequestCharges=function() end,ConfirmSpend=function() error('must not spend') end}
 h.Boot()
 assert(Nexus.Localization.ActiveLanguage()=='frFR','pseudo session')
 said={}
 print=function(...)
  local parts={}
  for i=1,select('#',...) do parts[#parts+1]=tostring((select(i,...))) end
  said[#said+1]=table.concat(parts,' ')
 end
 H=h
 return h
end
-- A visible button by the seam's own label for one of `keys`.
local function Button(...)
 for _,key in ipairs({...}) do
  local label=Nexus.Localization.Text(key)
  for _,f in ipairs(H.frames) do
   if f.kind=='Button' and f:IsVisible() and f:IsEnabled() and f:GetText()==label then return f end
  end
 end
end
local function Catalog(id)
 for _,f in ipairs(H.frames) do
  if f.kind=='Button' and f:IsVisible() and f.status and f.data and f.data.spellId==id then return f end
 end
end
local function Selected(id)
 for _,f in ipairs(H.frames) do
  if f:IsVisible() and f.plus and f.data and f.data.spellId==id then return f end
 end
end
local function Journal()
 if not ProjectEbonholdEchoJournal then CreateFrame('Frame','ProjectEbonholdEchoJournal',UIParent) end
 ProjectEbonholdEchoJournal:Show();Nexus.JournalTab.RefreshAssociations()
end
local function Fill(template,values)
 return (tostring(template):gsub('{(%w+)}',function(slot) return values[slot] end))
end
-- A first-run plan made through the real editor, then the same plan on the
-- server with one refused Echo beside its wanted ones; its Save is pressed.
local function SaveRefused(entries)
 Boot(entries)
 Journal()
 local new=Button('editor.button.new_wishlist','journal.button.new_wishlist')
 if not check(new~=nil,'fixture: Plan has New Wishlist') then return nil end
 new:Click()
 local echo=Catalog(201172)
 if not check(echo~=nil,'fixture: the catalog lists the Echo') then return nil end
 echo:Click()
 _G.NexusWishlistNameInput:SetText(NAME)
 local create=Button('editor.button.create_and_assign','editor.button.create_unassigned')
 if not check(create~=nil,'fixture: Plan has its Create button') then return nil end
 create:Click()
 if H.popup then H.AcceptPopup() end
 local upload=H.actions[1]
 if not check(type(upload)=='table' and upload[1]=='upload','fixture: the plan was uploaded once',upload and upload[1]) then return nil end
 local rows=H.Clone(upload[4])
 H.perks.serverBuildSlots={[102]={name=NAME,verified=false,echoes=H.Clone(rows)}}
 H.Notify();Nexus.GameAdapter.Poll();H.Advance(4)
 local saved=H.Clone(NexusDB)
 local mixed={name=NAME,verified=false,echoes=H.Clone(rows)}
 mixed.echoes[#mixed.echoes+1]={spellId=200768,quality=0,stacks=1,locked=false,avoid=true}
 Boot(entries,saved,{[102]=mixed})
 Journal()
 local design=_G.NexusAssociatedWishlistDesignButton
 if not check(design~=nil and design:IsEnabled(),'fixture: the Wishlist with a refused Echo is listed and can be opened') then return nil end
 design:Click()
 local row=Selected(201172)
 if not check(row~=nil,'fixture: the editor shows the wanted Echo') then return nil end
 row.plus:Click()
 local before=#H.actions
 local save=Button('editor.button.save_and_assign','editor.button.save_changes')
 if not check(save~=nil,'fixture: Plan has its Save button') then return nil end
 said={}
 save:Click()
 if H.popup then H.AcceptPopup() end
 H.Advance(4)
 check(#H.actions==before,'the refused Save uploads nothing')
 local lines={}
 for i,line in ipairs(said) do lines[i]=line end
 print=realPrint
 return lines
end
local function Has(lines,line)
 for _,l in ipairs(lines or {}) do if l==line then return true end end
 return false
end
do
 local entries=S.PseudoEntries()
 local english=S.English()[NOT_SAVED]
 local lines=SaveRefused(entries)
 if lines then
  local line=RED..Fill(entries[NOT_SAVED],{slot='102'})
  check(Has(lines,line),'the real Save prints the pack\'s "Not saved" line for slot 102',table.concat(lines,' // '))
  check(S.LooksUntranslated(line,function(word) return word=='Nexus' end)==nil,'every word of that line passed the seam')
 end
 -- GUARD: without the entry the same Save prints the whole English line.
 local lacking=S.PseudoEntries();lacking[NOT_SAVED]=nil
 lines=SaveRefused(lacking)
 if lines then
  check(Has(lines,RED..Fill(english,{slot='102'})),'without the entry the same Save prints the whole English line',table.concat(lines,' // '))
  check(not Has(lines,RED..Fill(entries[NOT_SAVED],{slot='102'})),'and not the pack\'s line')
 end
end

print=realPrint
if #failures>0 then
 for _,f in ipairs(failures) do print('FAIL '..f) end
 print('l10n_editor_refusal_reach: '..#failures..' failure(s) of '..checks..' checks')
 os.exit(1)
end
print(('PASS l10n_editor_refusal_reach checks=%d (synthetic offline; native NOT_RUN)'):format(checks))
