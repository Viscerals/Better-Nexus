-- Nexus: tests/prototype/native_copy_fit.lua
-- Three cases the native test of test.99076-64b24d72 showed, in English and
-- in Russian:
-- N1 Options > Auto: the page's note was one line high and cut after
--    "Opening this pa...", losing that opening the page starts no Auto and
--    spends no Orbs. It keeps every line it needs, above the rows after it.
-- N2 Build Library, no build selected: the card's body was one line, cut
--    with "...". It has the card's inner width and every line it needs,
--    inside the card.
-- N3 Require both DPS records: its explanation said Checked / Unchecked of a
--    filter that is taken off by a click and put back from the "+" menu. The
--    explanation says so, and the filter behaves so (unchanged).
--
-- Two more the matched native shots of test.99077-3e619b8f showed (Russian,
-- ElvUI on):
-- N4 Options > Auto: the client had wrapped the note onto two lines, yet the
--    note was given the three lines of the conservative model; an empty band
--    stood under it and the page's last row left the first view. A reading
--    the client wrapped is the note's height.
--    Native test.99078-9959e464 (English, default UI): that wrapped reading
--    stood and the note was cut after "Opening this pa..." again. Two
--    readings a client can give for it are restated: one a little short of
--    the lines it draws (N4: the label has a line to spare, the row has not),
--    and one too low for the text's own width (N6: the model's lines).
-- N5 Build Library, only the DPS-records filter emptied the list: the
--    filter's reworded explanation was longer than the list's fixed message
--    box and was cut with "...", beside a card that wrapped. The message is
--    as tall as its lines need, inside the list.
--
-- The harness's stock text measurement returns one line's height for any
-- text (the reading the native client gave), so N1 and N2 fail on 64b24d72.
-- The lines a text needs are restated here with the 16 px face model of
-- layout_geometry_support (7.0 px a character, 17 px a line), independent of
-- the product's own model. Synthetic: native pixels NOT RUN; the reworded
-- translations are drafts pending a fluent review.
local F=dofile('tests/prototype/format5_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local LF=dofile('tests/prototype/library_filter_support.lua')
local LB=dofile('tests/prototype/leaderboard_fixture_support.lua')
local C=V.Checker('native_copy_fit')
local MODEL=G.MODELS.px16

local function Boot(language)
 _G.NexusSettingsWindow,_G.NexusSettingsScroll=nil,nil
 local H=F.Boot(F.Database({mutate=function(db) if language then db.settings.uiLanguage=language end end}),
  function(h) h.playerLevel=60;F.OrbService(h) end)
 for _=1,400 do H.Advance(.05,.05) end
 UIParent:SetSize(1024,768)
 return H
end
-- The lines a label's text needs at the label's width, and their height.
local function Needed(label)
 local rows=G.Rows(label:GetText() or '',label:GetWidth(),MODEL.char)
 return rows,rows*MODEL.line
end

for _,language in ipairs({'enUS','ruRU'}) do
 local tag=language
 C.scenario(tag..' N1: the Auto page\'s note keeps every line',function()
  local H=Boot(language~='enUS' and language or nil)
  local L=Nexus.Localization
  if not C.setup(language=='enUS' or L.ActiveLanguage()==language,tag..' N1: fixture: the session language',L.ActiveLanguage()) then return end
  local sent,actions,saved=#H.sent,#H.actions,F.Serialize(NexusDB)
  Nexus.SettingsWindow.Show();Nexus.SettingsWindow.Select('auto')
  local text=L.Text('settings.note.category_automation')
  local note,after
  for _,line in ipairs(NexusSettingsScroll.scrollChild.children) do
   local label=rawget(line,'_nexusFullLabel')
   if line:IsShown() and label then
    if label:GetText()==text then note=line
    elseif note and not after and rawget(line,'_nexusCategory')=='automation' then after=line end
   end
  end
  if not C.setup(note~=nil and after~=nil,tag..' N1: fixture: the note and the first row after it') then return end
  local label=note._nexusFullLabel
  local rows,height=Needed(label)
  C.setup(rows>=2,tag..' N1: fixture: the note needs more than one line at the page\'s width',rows)
  C.expect(label:GetHeight()>=height and note:GetHeight()>=height,
   tag..' N1: the note is as tall as its '..rows..' lines need',label:GetHeight())
  C.expect(G.Rect(after,NexusSettingsScroll.scrollChild)[2]>=G.Rect(note,NexusSettingsScroll.scrollChild)[4],
   tag..' N1: the first row stands under the whole note')
  C.guard(label:GetText()==text and #H.sent==sent and #H.actions==actions and F.Serialize(NexusDB)==saved,
   tag..' N1: the note is the catalog text, and opening the page sent, acted and saved nothing')
  Nexus.SettingsWindow.Hide()
 end)

 C.scenario(tag..' N2 N3: the empty Build Library\'s card and the DPS-records filter',function()
  local H=Boot(language~='enUS' and language or nil)
  local L=Nexus.Localization
  if not C.setup(language=='enUS' or L.ActiveLanguage()==language,tag..' N2: fixture: the session language',L.ActiveLanguage()) then return end
  Nexus.CommunityBuilds.Show()
  for _=1,40 do H.Advance(.05,.05) end
  local frame=NexusCommunityBuildsFrame
  local status=frame and frame._detailPanel and frame._detailPanel._nexusStatus
  if not C.setup(status and status:IsShown() and status.kind=='none',tag..' N2: fixture: no build is selected') then return end
  local body=status.text
  C.guard(body:GetText()==L.Text('library.body.no_selection') and status.title:GetText()==L.Text('library.heading.no_selection'),
   tag..' N2: the card holds the language\'s own heading and body')
  local rows,height=Needed(body)
  C.setup(rows>=2,tag..' N2: fixture: the body needs more than one line in the card',rows)
  local card=frame._detailPanel
  C.expect(body:GetWidth()>120 and body:GetWidth()==card:GetWidth()-32,
   tag..' N2: the body has the card\'s inner width',body:GetWidth())
  C.expect(body:GetHeight()>=height,tag..' N2: the body is as tall as its '..rows..' lines need',body:GetHeight())
  C.expect(16+status.title:GetHeight()+10+body:GetHeight()<=card:GetHeight()-16,
   tag..' N2: the heading and the whole body fit the height of the card',card:GetHeight())

  -- N3: the explanation, then the interaction it describes.
  local tip=L.Text('library.tooltip.require_both_records')
  local stale=language=='enUS' and {'Checked','Unchecked','hecked:'} or {'\208\158\209\130\208\188\208\181\209\135\208\181\208\189\208\190','\208\158\209\130\208\188\208\181\209\135\208\181\208\189\208\190:'}
  local named=0
  for _,word in ipairs(stale) do if tip:find(word,1,true) then named=named+1 end end
  C.expect(named==0 and tip:find('+',1,true)~=nil,tag..' N3: the explanation names no check box and names the "+" menu',tip)
  LF.Set(frame,'qualified',true)
  C.setup(LF.InForce(frame,'qualified'),tag..' N3: fixture: the filter is on')
  C.guard(LF.Chip(frame,'qualified'):GetScript('OnEnter')~=nil,tag..' N3: the filter has its hover')
  LF.Chip(frame,'qualified'):Click()
  C.guard(not LF.InForce(frame,'qualified'),tag..' N3: a click takes the filter off')
  frame._addFilterBtn:Click()
  local row=LF.Row(frame,'qualified')
  C.guard(row:IsVisible() and row._label:GetText()==L.Text('library.label.require_both_records'),
   tag..' N3: the "+" menu lists it under its unchanged label')
  row:Click()
  C.guard(LF.InForce(frame,'qualified'),tag..' N3: the "+" menu puts the filter back')
 end)
end

-- A client that wraps: narrower glyphs and lower lines than the conservative
-- model (5 px a character, 12 px a line of the harness's 12 px font), as the
-- Russian ElvUI shots showed two lines where the model counts three.
-- `draw` is what such a client needs to draw a line: more than the 12 px a
-- line that its reading counts (native 99078: a two-line reading that stood,
-- one line drawn).
local CLIENT={char=5,line=12,draw=14}
local function ClientRows(text,width) return G.Rows(text or '',width,CLIENT.char) end
local function WithClient(height,run)
 local methods=G.RegionMethods()
 local stockHeight,stockWidth=methods.GetStringHeight,methods.GetStringWidth
 methods.GetStringHeight=height
 methods.GetStringWidth=function(self) return #((self.text or ''):gsub('[\128-\191]',''))*CLIENT.char end
 local ok,err=pcall(run)
 methods.GetStringHeight,methods.GetStringWidth=stockHeight,stockWidth
 if not ok then error(err,0) end
end
local function WithWrappingClient(run)
 WithClient(function(self) return ClientRows(self.text,tonumber(self.width) or 0)*CLIENT.line end,run)
end
local function AutoRows(text)
 local note,after,last
 for _,line in ipairs(NexusSettingsScroll.scrollChild.children) do
  local label=rawget(line,'_nexusFullLabel')
  if line:IsShown() and label then
   if label:GetText()==text then note=line
   elseif note and rawget(line,'_nexusCategory')=='automation' then after=after or line;last=line end
  end
 end
 return note,after,last
end
local function Bottom(row) return G.Rect(row,NexusSettingsScroll.scrollChild)[4] end

for _,language in ipairs({'enUS','ruRU'}) do
 local tag=language
 C.scenario(tag..' N4: a note the client wrapped reserves no more than its lines',function()
  local H=Boot(language~='enUS' and language or nil)
  local L=Nexus.Localization
  if not C.setup(language=='enUS' or L.ActiveLanguage()==language,tag..' N4: fixture: the session language',L.ActiveLanguage()) then return end
  local text=L.Text('settings.note.category_automation')
  local sent,actions,saved=#H.sent,#H.actions,F.Serialize(NexusDB)
  WithWrappingClient(function()
   Nexus.SettingsWindow.Show();Nexus.SettingsWindow.Select('auto')
   local note,after,last=AutoRows(text)
   if not C.setup(note~=nil and after~=nil and last~=nil,tag..' N4: fixture: the note, the row after it and the last row') then return end
   local label=note._nexusFullLabel
   local rows=ClientRows(text,label:GetWidth())
   local model=Needed(label)
   C.setup(rows>=2 and model*MODEL.line>rows*CLIENT.line,
    tag..' N4: fixture: the client wraps onto '..rows..' lines and the conservative model asks for more height',model)
   C.expect(note:GetHeight()==rows*CLIENT.line,
    tag..' N4: the note is as tall as the client\'s '..rows..' wrapped lines, with no band under them',note:GetHeight())
   C.expect(label:GetHeight()>=rows*CLIENT.draw,
    tag..' N4: the label has room for '..rows..' lines as that client draws them ('..rows*CLIENT.draw..' px)',label:GetHeight())
   C.expect(G.Rect(after,NexusSettingsScroll.scrollChild)[2]>=Bottom(note)+label:GetHeight()-note:GetHeight(),
    tag..' N4: the label\'s spare line stands in the space above the next row',label:GetHeight())
   C.expect(G.Rect(after,NexusSettingsScroll.scrollChild)[2]>=Bottom(note),tag..' N4: the first row stands under the whole note')
   C.guard(label:GetText()==text and #H.sent==sent and #H.actions==actions and F.Serialize(NexusDB)==saved,
    tag..' N4: the note is the catalog text, and opening the page sent, acted and saved nothing')
   Nexus.SettingsWindow.Hide()
  end)
 end)

 C.scenario(tag..' N6: a reading too low for the width of the text gives way to the model',function()
  local H=Boot(language~='enUS' and language or nil)
  local L=Nexus.Localization
  if not C.setup(language=='enUS' or L.ActiveLanguage()==language,tag..' N6: fixture: the session language',L.ActiveLanguage()) then return end
  local text=L.Text('settings.note.category_automation')
  -- One and a half lines of the 12 px font for any text: more than a line,
  -- less than the two the text's own width takes.
  WithClient(function() return 18 end,function()
   Nexus.SettingsWindow.Show();Nexus.SettingsWindow.Select('auto')
   local note,after=AutoRows(text)
   if not C.setup(note~=nil and after~=nil,tag..' N6: fixture: the note and the row after it') then return end
   local label=note._nexusFullLabel
   local rows,height=Needed(label)
   C.setup(rows>=2 and label:GetStringWidth()>label:GetWidth() and height>18,
    tag..' N6: fixture: the text is wider than the line and the reading is under two lines',rows)
   C.expect(label:GetHeight()>=height and note:GetHeight()>=height,
    tag..' N6: the note is as tall as its '..rows..' lines need',label:GetHeight())
   C.expect(G.Rect(after,NexusSettingsScroll.scrollChild)[2]>=Bottom(note),tag..' N6: the first row stands under the whole note')
   Nexus.SettingsWindow.Hide()
  end)
 end)

 C.scenario(tag..' N5: the list the DPS-records filter emptied shows its whole explanation',function()
  local fx=LB.New({players={
   {name='PrototypeTester',class='MAGE',isLocal=true,variant=30,ordinary=60},
   {name='Nodps',class='MAGE',variant=1},
  }})
  local H=F.Boot(fx:Install(F.Database({version=2,mutate=function(db) if language~='enUS' then db.settings.uiLanguage=language end end})),
   function(h) h.playerLevel=60 end)
  for _=1,400 do H.Advance(.05,.05) end
  UIParent:SetSize(1024,768)
  local L=Nexus.Localization
  if not C.setup(language=='enUS' or L.ActiveLanguage()==language,tag..' N5: fixture: the session language',L.ActiveLanguage()) then return end
  Nexus.CommunityBuilds.Show()
  local frame=NexusCommunityBuildsFrame
  LF.Set(frame,'class',false);LF.Set(frame,'mine',false);LF.Set(frame,'qualified',true)
  for _=1,4000 do
   local d=Nexus.CommunityBuilds.DiagnosticSnapshot()
   if d.projectionCurrent and not d.projectionPending and not d.projectionDirty then break end
   H.Advance(.05,.05)
  end
  local empty=frame._emptyState
  local want=L.Text('leaderboard.body.no_both_records')..'\n\n|cffffd200'..L.Text('library.label.require_both_records')..'|r\n'..L.Text('library.tooltip.require_both_records')
  if not C.setup(empty:IsShown() and empty:GetText()==want,tag..' N5: fixture: only the DPS-records filter emptied the list',empty:GetText()) then return end
  C.guard(LF.InForce(frame,'qualified') and not frame._emptyAction:IsShown(),tag..' N5: the filter is in force and the list offers no Sync Now')
  local rows,height=Needed(empty)
  C.setup(rows>=5,tag..' N5: fixture: the message needs several lines at the list\'s width',rows)
  C.expect(empty:GetHeight()>=height,tag..' N5: the message is as tall as its '..rows..' lines need',empty:GetHeight())
  local list,box=G.Rect(frame._listClip,frame),G.Rect(empty,frame)
  C.expect(box[2]>=list[2] and box[4]<=list[4] and box[1]>=list[1] and box[3]<=list[3],
   tag..' N5: the whole message stands inside the list',box[4]..' / '..list[4])
  -- The card beside it keeps its own fit (N2), and the filter its behavior.
  LF.Set(frame,'qualified',false)
  for _=1,4000 do
   local d=Nexus.CommunityBuilds.DiagnosticSnapshot()
   if d.projectionCurrent and not d.projectionPending and not d.projectionDirty then break end
   H.Advance(.05,.05)
  end
  C.guard(not empty:IsShown() and not LF.InForce(frame,'qualified'),tag..' N5: taking the filter off shows the build again')
 end)
end

C.finish('Auto note (unwrapped and wrapped readings), empty Build Library card, DPS-records explanation and the filter-emptied list in English and Russian; synthetic, native NOT RUN, translations drafts')
