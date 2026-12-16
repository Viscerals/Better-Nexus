-- Nexus: tests/prototype/help_explore_copy.lua
-- The Reference texts that send a player to the Build Library name the
-- controls the integrated Explore workspace has: its filters (each one shown
-- while in force and taken off by a click, put back from the "+" menu) and
-- the ACTIONS menu beside Sync Now, which holds Sync mode... . Before, four
-- texts named scope buttons, a class button, a checkbox and a Sync mode
-- button beside Sync Now, none of which the Builds view has any more.
--
-- In each shipped language: the real Builds view is opened and driven as the
-- texts say (H1), and each text holds that language's own label of every
-- control it names (H2). Real TOC boot, catalog and window; real clicks;
-- Sync Manual, so nothing is requested or sent. Synthetic harness: the
-- translations are drafts and are not language-reviewed here; native NOT RUN.
local F=dofile('tests/prototype/format5_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local LF=dofile('tests/prototype/library_filter_support.lua')
local C=V.Checker('help_explore_copy')

local LANGUAGES={'enUS','frFR','deDE','esES','plPL','ptBR','ruRU'}
-- Each reworded text and the labels (catalog keys) of the controls it names.
local NAMED={
 ['help.body.sharing_library_steps_1']={'library.button.scope_mine','library.button.scope_all'},
 ['help.body.sharing_library_steps_2']={'library.label.require_both_records'},
 ['help.body.sharing_sync_sends_1']={'library.heading.actions','library.button.sync_now','library.button.sync_mode'},
 ['help.body.faq_library_empty_answer']={'library.button.scope_all','library.button.scope_mine',
  'library.button.class_current','library.label.require_both_records'},
}
-- The English of the controls that are gone.
local GONE={'scope buttons','class button','checked','uncheck','Sync mode... beside Sync Now'}

local function Has(list,label)
 for _,v in ipairs(list) do if v==label then return true end end
 return false
end

for _,language in ipairs(LANGUAGES) do
 C.scenario(language..': the Build Library has the filters and the Actions menu the Reference names',function()
  local db=F.Database()
  if language~='enUS' then db.settings.uiLanguage=language end
  local H=F.Boot(db,function(h) h.playerLevel=60 end)
  for _=1,400 do H.Advance(.05,.05) end
  local L=Nexus.Localization
  local tag=language
  if not C.setup(language=='enUS' or L.ActiveLanguage()==language,tag..': fixture: the session language is the saved one',L.ActiveLanguage()) then return end
  local sent,actions=#H.sent,#H.actions
  Nexus.CommunityBuilds.Show()
  for _=1,40 do H.Advance(.05,.05) end
  local frame=NexusCommunityBuildsFrame
  if not C.setup(frame and frame:IsShown() and frame._filterChips and frame._addFilterBtn and frame._optionsBtn and frame._modeBtn,
   tag..': fixture: the Builds view with its filters and its Sync strip') then return end

  -- H1 filters: shown while in force, off by a click, back from the "+" menu.
  local class,both,mine=L.Text('library.button.class_current'),L.Text('library.label.require_both_records'),L.Text('library.button.scope_mine')
  C.setup(LF.Set(frame,'class',true)~=nil and LF.Set(frame,'mine',false)~=nil and LF.Set(frame,'qualified',true)~=nil,
   tag..': fixture: the class and DPS-record filters on, Mine off')
  local shown=LF.Labels(frame)
  C.expect(Has(shown,class) and Has(shown,both) and not Has(shown,mine),
   tag..': the filters in force are shown by the names the Reference uses',table.concat(shown,' | '))
  C.expect(frame._addFilterBtn:GetText()=='+' and frame._addFilterBtn:IsVisible(),tag..': the "+" menu is offered')
  LF.Chip(frame,'class'):Click()
  LF.Chip(frame,'qualified'):Click()
  C.expect(not LF.InForce(frame,'class') and not LF.InForce(frame,'qualified'),tag..': a click on a filter takes it off')
  frame._addFilterBtn:Click()
  C.expect(LF.Row(frame,'class'):IsVisible() and LF.Row(frame,'class')._label:GetText()==class
   and LF.Row(frame,'qualified'):IsVisible() and LF.Row(frame,'qualified')._label:GetText()==both
   and LF.Row(frame,'mine'):IsVisible() and LF.Row(frame,'mine')._label:GetText()==mine,
   tag..': the "+" menu lists the filters that are off, Mine among them')
  LF.Row(frame,'mine'):Click()
  C.expect(LF.InForce(frame,'mine') and Has(LF.Labels(frame),mine),tag..': Mine from the "+" menu is a filter in force')
  frame._addFilterBtn:Click()
  C.expect(LF.Row(frame,'all'):IsVisible() and LF.Row(frame,'all')._label:GetText()==L.Text('library.button.scope_all'),
   tag..': while Mine is on, the "+" menu names All Shared')
  LF.Chip(frame,'mine'):Click()
  C.expect(not LF.InForce(frame,'mine'),tag..': a click on Mine returns to All Shared')
  LF.Set(frame,'class',true);LF.Set(frame,'qualified',true)

  -- H1 Sync strip: Actions is a button of the window; Sync mode... is in it.
  local actionsLabel=L.Text('library.heading.actions')
  C.expect(frame._optionsBtn:IsVisible() and V.Plain(frame._optionsBtn:GetText() or '')==actionsLabel,
   tag..': the Sync strip has the Actions menu under the name the Reference uses',frame._optionsBtn:GetText())
  local syncNow
  for _,f in ipairs(H.frames) do
   if f.kind=='Button' and f:IsVisible() and f.GetText and f:GetText()==L.Text('library.button.sync_now') then syncNow=f end
  end
  C.expect(syncNow~=nil,tag..': Sync Now is a button of the window')
  C.expect(not frame._modeBtn:IsVisible(),tag..': Sync mode... is not a button beside Sync Now')
  frame._optionsBtn:Click()
  C.expect(frame._modeBtn:IsVisible() and frame._modeBtn._label:GetText()==L.Text('library.button.sync_mode'),
   tag..': the opened Actions menu holds Sync mode...',frame._modeBtn._label:GetText())
  frame._optionsBtn:Click()
  C.guard(#H.sent==sent and #H.actions==actions,tag..': looking sent and acted nothing')

  -- H2 the texts name those controls in the language's own words.
  for key,labels in pairs(NAMED) do
   local text=L.Text(key)
   for _,labelKey in ipairs(labels) do
    C.expect(text:find(L.Text(labelKey),1,true)~=nil,tag..': '..key..' names '..labelKey,L.Text(labelKey))
   end
   C.expect(text:find('+',1,true)~=nil or key=='help.body.sharing_sync_sends_1',tag..': '..key..' names the "+" menu')
   if language=='enUS' then
    for _,old in ipairs(GONE) do
     C.expect(text:find(old,1,true)==nil,tag..': '..key..' names no removed control ('..old..')')
    end
   end
  end
  local sync=L.Text('help.body.sharing_sync_sends_1')
  local a,m=sync:find(actionsLabel,1,true),sync:find(L.Text('library.button.sync_mode'),1,true)
  C.expect(a and m and a<m,tag..': Actions comes before Sync mode... in the text')
 end)
end

C.finish('Reference texts against the integrated Build Library in seven languages; synthetic, translations not language-reviewed, native NOT RUN')
