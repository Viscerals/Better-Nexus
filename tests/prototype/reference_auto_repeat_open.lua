-- Reference > Auto: work repeated when the page opens again (field report on
-- private test 9122: a brief stutter when the Reference window opens on its
-- Auto page; not while rolling and not after login).
--
-- TRACE. Options > "Auto explained (full details)" (ui/Panel.lua
-- MoreMenuItems) closes the menu and opens the Auto page (Help.Show("rolling")
-- then; Help.ShowDetails("rolling") since 2026-12-15); the window's
-- own page tabs and /nexus reference run the same refresh (ui/Help.lua). At
-- 44b0f1fa every refresh resolved every text block of the page through the
-- Localization seam again (a translated block is validated byte by byte on
-- each lookup), formatted and split the document again, gave text to every
-- FontString of the part pool (the parts the page uses, and "" to each of the
-- thirty-odd it does not) and measured every shown part again (height 0, a
-- height read, a new height, then a settle pass on the next frames). It did
-- all of that also when the window opened again on the page it still showed.
-- The Auto page is the largest document (about 10 KB in English, about 20 KB
-- in Russian), so it repeated the most.
--
-- SETUP: real TOC boots (format5_support), English and Russian (the saved
-- interface language), and a third, Russian one whose Reference is first
-- shown before start-up has set the session language. The entry points are
-- the product's own: the Options row's func, the window's page tabs and Close
-- button, /nexus reference, and hiding the window as Escape does. Stand-ins,
-- installed on the harness before any module loads: the document FontStrings
-- (the children of the window's content frame) count the text and the heights
-- they are given and the height and font reads they answer, and answer a
-- wrapped height from a stated glyph model (a model, not the client's wrap)
-- with that model's font; inside a height they were given they answer only
-- the rows that fit it, as this addon's own measuring rule assumes of the
-- client (ui/LayoutMetrics.lua WrapHeight and Overflows measure at height 0);
-- the content frame answers a stated scale; the seam's Text and Format count
-- their lookups by key and answer unchanged.
-- The frames the harness runs also let the real panel commit its own model,
-- which changes the Auto page's "Auto right now" lines; every expected
-- document is therefore restated at the moment of the open it is compared
-- with.
--
-- EXPECT (fails at 44b0f1fa):
--  * an open gives text only to parts the old or the new document uses (the
--    first open of a session: only to the parts its document uses);
--  * a page whose text was resolved before resolves none of its blocks again,
--    also when its "Auto right now" lines changed;
--  * the window opened again on the unchanged page it still shows gives no
--    document FontString text or a height and reads no height, and the frames
--    after it read no height (no settle pass starts again);
--  * the same for another page (About) as a control, in both languages.
-- 2026-12-15 (Reference short topics): a topic opens as its short article,
-- and its complete text (the document these counts are about) is shown in
-- place by its Show details button; the same topic opened again keeps it
-- shown, another topic opens as its short article. The Options row promises
-- the full details and opens the Auto topic with them shown (review ordinal
-- 15), so its opens need no Show details click: the first open gives text to
-- the short article's and the details' parts in one render, and S2 states the
-- repeat-open guarantees for that whole document. A topic reached by a page
-- tab opens as its short article; there the scenarios click Show details as
-- the player does (Details below, counted like every other action). S4 also
-- states the guarantees for the short article alone (an unchanged short
-- article opened again by /nexus reference repeats no text, height or lookup
-- work) and that the row then shows the details of that page. The Show
-- details row stands under the short article inside the scroll child (40
-- units).
-- GUARD (holds before and after):
--  * after every open the document under Show details is exactly the page's reference text
--    under its title, with the Auto page's "Auto right now" lines as
--    Panel.AutoDetailLines gives them at that moment, restated here from the
--    seam; the shown parts are a prefix of the pool and no hidden part keeps
--    text;
--  * a changed permission, a changed committed Auto state and their return
--    are each shown by the next open;
--  * once the frames have run, no shown part is shorter than its wrapped text
--    or reserves more than a row below it, and the scroll child holds the
--    parts: on a first open, an unchanged reopen, a page switch, a reopen
--    before the heights settled, and a reopen after the glyph model changed
--    while the window was closed (the layout follows the new heights), also
--    when the parts' readings inside their heights do not show the change:
--    another face with the same rows and wider glyphs, another scale that
--    moves the wrap, and another display size (DISPLAY_SIZE_CHANGED) that
--    moves it with the font and the scale as they were;
--  * a document whose heights never settled (no two readings in a row agreed)
--    is measured again by the next open, and so is one whose parts' face
--    changed while its heights were settling;
--  * the scroll offset stays within the document's range; hiding the window
--    keeps it, the Close button and a page tab start from the top;
--  * a window first shown before start-up set the session language shows the
--    session's language on the next open;
--  * no open, page switch or close changes saved data or takes an action.
-- Synthetic; no game client. These are counts of calls into stand-in widgets
-- and of seam lookups. What the 3.3.5a client spends on SetText, a height
-- read or drawing the text, and any frame time, is native evidence this does
-- not give.
local F=dofile('tests/prototype/format5_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local C=V.Checker('reference_auto_repeat_open')

-- The glyph model the document parts answer with: characters per row from the
-- part's width, `row` units a row, and the font (file, size) the parts report
-- for it. The conservative text model of ui/LayoutMetrics.lua is wider (7 / 17).
-- WIDE is a larger size of the first face (taller rows). BROAD is another face
-- at the same size: the same rows, wider glyphs. MOVED is the first font
-- drawn at another pixel size (another scale, or another display size): the
-- same rows, the wrap moved.
local FACE,OTHER_FACE='Fonts\\FRIZQT__.TTF','Fonts\\ARIALN.TTF'
local NARROW={char=3.5,row=14,face=FACE,size=12}
local WIDE={char=5.5,row=16,face=FACE,size=14}
local BROAD={char=5.0,row=14,face=OTHER_FACE,size=12}
local MOVED={char=3.8,row=14,face=FACE,size=12}
-- `unsteady`: every other height read answers one row more, so no two
-- readings in a row agree: of every part (true) or of the one part named.
local glyph,scale,unsteady=NARROW,1,false
-- The Show details row under the short article, inside the scroll child.
local DETAILS_ROW=40
local function NewCounts() return {text=0,bytes=0,height=0,reads=0,fonts=0} end
local counts=NewCounts()
local lookups={}

local function Visible(s)
 s=tostring(s or ''):gsub('||','\1'):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')
 return (s:gsub('\1','|'))
end
local function Wrapped(text,width)
 local per=math.max(1,math.floor((tonumber(width) or 585)/glyph.char))
 local rows=0
 for line in (Visible(text)..'\n'):gmatch('(.-)\n') do rows=rows+math.max(1,math.ceil(#line/per)) end
 return rows*glyph.row
end
-- A FontString of the shown document: a child of the Reference's content frame.
local function Part(o)
 local w=rawget(_G,'NexusHelpWindow')
 return w~=nil and o.kind=='FontString' and o:GetParent()==w.content
end
local function InstallWidgets()
 local m=G.RegionMethods()
 local setText,setHeight,readHeight,readFont,readScale=m.SetText,m.SetHeight,m.GetStringHeight,m.GetFont,m.GetEffectiveScale
 m.SetText=function(self,v)
  if Part(self) then counts.text=counts.text+1;counts.bytes=counts.bytes+#tostring(v or '') end
  return setText(self,v)
 end
 m.SetHeight=function(self,v)
  if Part(self) then counts.height=counts.height+1 end
  return setHeight(self,v)
 end
 -- The wrapped height at height 0 (no height given); inside a height the
 -- part was given, only the rows that fit it.
 m.GetStringHeight=function(self)
  if not Part(self) then return readHeight(self) end
  counts.reads=counts.reads+1
  local full=Wrapped(self:GetText(),self:GetWidth())
  if unsteady==true or unsteady==self then
   self._unsteady=not self._unsteady
   if self._unsteady then full=full+glyph.row end
  end
  local box=tonumber(self:GetHeight()) or 0
  if box>0 and full>box then return math.floor(box/glyph.row)*glyph.row end
  return full
 end
 -- The model's font, whatever face the session gave the part when it was made.
 m.GetFont=function(self)
  if not Part(self) then return readFont(self) end
  counts.fonts=counts.fonts+1
  return glyph.face,glyph.size,''
 end
 m.GetEffectiveScale=function(self)
  local w=rawget(_G,'NexusHelpWindow')
  if w~=nil and self==w.content then return scale end
  return readScale(self)
 end
end
local function InstallSeam()
 local L=Nexus.Localization
 local text,format=L.Text,L.Format
 L.Text=function(key,pack) lookups[key]=(lookups[key] or 0)+1;return text(key,pack) end
 L.Format=function(key,arguments,pack) lookups[key]=(lookups[key] or 0)+1;return format(key,arguments,pack) end
end
-- What one action asks of the document parts and of the seam: the counts of
-- that action alone (what follows it is counted apart).
local function Measure(fn)
 counts=NewCounts()
 lookups={}
 fn()
 local seen,keys=counts,lookups
 counts=NewCounts()
 lookups={}
 return seen,keys
end

local function Model(o)
 o=o or {}
 return {status='ready',level=40,auto=o.auto==true,paused=o.paused,effective=o.effective,cards={},recommendation='',
  progress={wishlistName='Auto plan',total=6,owned=2,missing={'Hollow Bell'},shed={},toLock={},unknownTomes={}}}
end
local function Database(language)
 local db=F.Database()
 if language~='enUS' then db.settings.uiLanguage=language end
 return db
end
-- The page's reference text, restated from the seam block by block, under its
-- title; the Auto page with the lines the panel gives now.
local function Reference(id)
 local L,Help=Nexus.Localization,Nexus.Help
 local page
 for _,p in ipairs(Help.Pages) do if p.id==id then page=p end end
 local out={}
 for _,b in ipairs(Help.PageBlocks[id]) do
  local text
  if b[3] then text=L.Format(b[1],b[3]) else text=L.Text(b[1]) end
  out[#out+1]=text
  if b[2] then out[#out+1]=b[2] end
 end
 return V.HelpReferenceExpected((L.Text(page.titleKey)),table.concat(out))
end
local function AutoDocument()
 local L=Nexus.Localization
 local lines=Nexus.Panel.AutoDetailLines()
 local text=Reference('rolling')
 if #lines>0 then text=text..'\n\n'..(L.Text('help.heading.auto_now'))..'\n'..table.concat(lines,'\n') end
 return text
end
local function AutoRow()
 local want=V.Plain((Nexus.Localization.Text('panel.menu.auto_explained')))
 for _,item in ipairs(Nexus.Panel.MoreMenuItems(NexusPanel._menuBtn)) do
  if type(item.text)=='string' and V.Plain(item.text)==want then return item end
 end
end

local function Session(language)
 local tag=language
 _G.NexusHelpWindow,_G.NexusHelpScroll=nil,nil
 glyph,scale,unsteady=NARROW,1,false
 local H=F.Boot(Database(language),function() InstallWidgets() end)
 InstallSeam()
 local L,Help,P=Nexus.Localization,Nexus.Help,Nexus.Panel
 local active,initialized=L.ActiveLanguage()
 C.setup(Nexus.StartupStatus().coreReady==true,tag..' fixture: local start-up is ready')
 C.setup(active==language and initialized==true,tag..' fixture: the session language',tostring(active))
 C.setup(_G.NexusHelpWindow==nil,tag..' fixture: the Reference has not been shown in this session')
 Nexus.DisableOrdinaryAutomation()
 P.Show()
 P.Render(Model())
 -- An explicit starting value, so that the change below and its return leave
 -- the saved settings exactly as they are here.
 SlashCmdList.NEXUS('reroll on')
 local function Effects()
  return table.concat({'actions='..#H.actions,'sent='..#H.sent,'saved='..F.Serialize(NexusDB),
   'auto='..tostring(Nexus.RecomputeStats().autoEnabled==true)},' ')
 end
 -- An open, a page switch or a close through the product's own entry point:
 -- measured, and compared for saved data and actions (no frame runs in it).
 local impure=0
 local function Act(fn)
  local before=Effects()
  local seen,keys=Measure(fn)
  if Effects()~=before then impure=impure+1 end
  return seen,keys
 end
 local function Frames() return Measure(function() H.Advance(0.5) end) end
 local row=AutoRow()
 if not C.setup(row~=nil and type(row.func)=='function',tag..' fixture: Options offers Auto explained') then return end
 local function OpenAuto() return Act(function() row.func(row) end) end

 -- The first open of the session, through Options > Auto explained: it
 -- builds the window on the Auto page.
 local wantFirst=AutoDocument()
 local first=OpenAuto()
 local w=_G.NexusHelpWindow
 if not C.setup(w~=nil and w:IsShown() and type(w.parts)=='table' and w.content~=nil and w.scroll~=nil,
  tag..' fixture: Options > Auto explained built and showed the Reference window') then return end

 local function BlockLookups(id,seen)
  local n=0
  for _,b in ipairs(Help.PageBlocks[id]) do n=n+(seen[b[1]] or 0) end
  return n
 end
 -- What the row's first open showed, read before any click: the details are
 -- open, under the one button, which reads Hide details.
 local firstShown=#assert(V.HelpParts(w))
 local firstExpanded=w.detailsOpen==true and firstShown>w.document.shortCount and w.details:IsShown()
  and w.details:GetText()==(L.Text('help.button.details_hide'))
 -- The player's Show details click on a topic a page tab opened as its short
 -- article: measured, and compared for saved data and actions. It must not be
 -- called while the details are shown.
 local function Details()
  assert(not w.detailsOpen,'Details: the details are already shown')
  return Act(function() w.details:Click() end)
 end
 -- The page's complete text under Show details. It only reads (V.HelpDocument
 -- raises while the topic shows only its short article).
 local function Shown() return V.HelpDocument(w) end
 local function Parts() return #assert(V.HelpParts(w)) end
 local function Stale()
  local n=0
  for _,fs in ipairs(w.parts) do if not fs:IsShown() and (fs:GetText() or '')~='' then n=n+1 end end
  return n
 end
 local function Offset() return tonumber(w.scroll:GetVerticalScroll()) or 0 end
 -- The settled layout contract (as help_layout v29 F states it).
 local function Fits(label)
  local parts=assert(V.HelpParts(w))
  local sum,clipped,loose=0,0,0
  for _,fs in ipairs(parts) do
   local h=tonumber(fs:GetHeight()) or 0
   local need=Wrapped(fs:GetText(),fs:GetWidth())
   sum=sum+h
   if h<need then clipped=clipped+1 end
   if h>need+glyph.row+1 then loose=loose+1 end
  end
  local content,view=tonumber(w.content:GetHeight()) or 0,tonumber(w.scroll:GetHeight()) or 0
  C.guard(clipped==0 and loose==0 and content>=sum and content<=math.max(view,sum+24+DETAILS_ROW),
   label..': every shown part holds its wrapped text without spare rows and the scroll child holds the parts',
   clipped..' short, '..loose..' loose, parts '..sum..', content '..content..', viewport '..view)
  C.guard(Offset()>=0 and Offset()<=math.max(0,content-view),label..': the scroll offset is within the document',Offset())
 end
 local closeButton=V.Button(H,w,(L.Text('help.button.close')))
 if not C.setup(closeButton~=nil,tag..' fixture: the window has its Close button') then return end
 local function Close()
  Act(function() closeButton:Click() end)
  return not w:IsShown()
 end
 local function Tab(id)
  for i,p in ipairs(Help.Pages) do if p.id==id then return w.tabs[i] end end
 end
 -- The Auto page, shown and settled, with the lines the panel gives now and
 -- will still give at the next open (the frames let the panel commit its own
 -- model, which can change them once).
 local function AutoSettled(label)
  for _=1,4 do
   OpenAuto()
   Frames()
   if Shown()==AutoDocument() then return true end
  end
  return C.setup(false,label..' fixture: the Auto page is shown with the lines the panel gives now')
 end
 local observed={}

 C.scenario(tag..' S1 the first open of the session',function()
  C.expect(firstExpanded,tag..' S1: the row opens the Auto page with its details shown, under Hide details, without a click',
   tostring(w.detailsOpen)..' '..tostring(w.details:GetText()))
  C.guard(Shown()==wantFirst,tag..' S1: it shows the Auto page with the lines the panel gave',#Shown()..' of '..#wantFirst)
  C.expect(first.text==firstShown and firstShown==Parts(),
   tag..' S1: the first open gives text only to the parts the short article and the details use, once each',
   first.text..' for '..firstShown..' of a pool of '..#w.parts)
  C.guard(Stale()==0,tag..' S1: no hidden part keeps text',Stale())
  observed.firstText,observed.parts,observed.pool,observed.bytes=first.text,Parts(),#w.parts,#wantFirst
  observed.firstReads,observed.firstBlocks=first.reads,BlockLookups('rolling',select(2,Measure(function() end)))
  Frames()
  Fits(tag..' S1 first open')
 end)

 C.scenario(tag..' S2 the unchanged Auto page opens again',function()
  if not AutoSettled(tag..' S2') then return end
  local before=Shown()
  C.guard(Close(),tag..' S2: Close hides the window')
  local seen,keys=OpenAuto()
  C.guard(w:IsShown() and w.detailsOpen==true and Shown()==before and Shown()==AutoDocument(),
   tag..' S2: the same document is shown, its details still open')
  C.expect(seen.text==0,tag..' S2: no document FontString is given its text again',seen.text)
  C.expect(seen.height==0,tag..' S2: no part is given a height again',seen.height)
  C.expect(BlockLookups('rolling',keys)==0,tag..' S2: no block of the page is resolved again',BlockLookups('rolling',keys))
  C.expect(seen.reads==0,tag..' S2: no part\'s height is read again',seen.reads)
  C.guard(seen.fonts<=Parts(),tag..' S2: each shown part answers at most one font read',seen.fonts)
  observed.repeatText,observed.repeatHeight,observed.repeatLookups,observed.repeatReads=seen.text,seen.height,BlockLookups('rolling',keys),seen.reads
  observed.repeatFonts=seen.fonts
  local after=Frames()
  C.expect(after.reads==0,tag..' S2: the frames after it read no height (no settle pass starts again)',after.reads)
  C.guard(after.text==0,tag..' S2: and give no part text',after.text)
  observed.repeatSettleReads=after.reads
  Fits(tag..' S2 unchanged reopen')
 end)

 C.scenario(tag..' S3 the Auto page shows what Auto may do now',function()
  -- No frame runs between these opens, so the committed model stays the one
  -- rendered here.
  Close()
  P.Render(Model())
  local start=AutoDocument()
  OpenAuto()
  C.guard(Shown()==start,tag..' S3: the page shows the committed state and the saved permissions')
  Close()
  SlashCmdList.NEXUS('reroll off')
  local changed=AutoDocument()
  local old=Parts()
  local seen,keys=OpenAuto()
  C.guard(changed~=start and Shown()==changed,tag..' S3: a changed permission is shown by the next open')
  C.expect(BlockLookups('rolling',keys)==0,tag..' S3: the page blocks are not resolved again for it',BlockLookups('rolling',keys))
  C.expect(seen.text<=old+Parts(),tag..' S3: only parts the old or the new document uses are given text',seen.text)
  C.guard(seen.text>=1 and Stale()==0,tag..' S3: the changed text reaches the parts and no hidden part keeps text',seen.text)
  observed.changedText,observed.changedLookups=seen.text,BlockLookups('rolling',keys)
  Close()
  P.Render(Model({auto=true,paused='user acting',effective={state='paused',hold=true,reason='user acting'}}))
  local held=AutoDocument()
  OpenAuto()
  C.guard(held~=changed and Shown()==held,tag..' S3: a changed committed Auto state is shown by the next open')
  Close()
  P.Render(Model())
  SlashCmdList.NEXUS('reroll on')
  OpenAuto()
  C.guard(Shown()==start and Shown()==AutoDocument(),tag..' S3: the earlier values are shown again once they are back')
  Frames()
  Fits(tag..' S3 after the changes')
 end)

 C.scenario(tag..' S4 another page and back, with About as the control',function()
  if not AutoSettled(tag..' S4') then return end
  local autoParts=Parts()
  local aboutTab,autoTab=Tab('about'),Tab('rolling')
  if not C.setup(aboutTab~=nil and autoTab~=nil and aboutTab:IsEnabled(),tag..' S4 fixture: the page tabs') then return end
  local about=Reference('about')
  local seen=Act(function() aboutTab:Click() end)
  local aboutShort=Parts()
  C.guard(not w.detailsOpen and aboutShort==w.document.shortCount and Stale()==0,
   tag..' S4: the About tab opens About as its short article and no hidden part keeps text',Stale())
  C.expect(seen.text<=autoParts+aboutShort,tag..' S4: the switch gives text only to parts either document uses',seen.text..' for '..autoParts..'+'..aboutShort)
  local opened=Details()
  local aboutParts=Parts()
  C.guard(Shown()==about and Stale()==0,tag..' S4: Show details gives exactly About\'s own document and no hidden part keeps text',Stale())
  C.expect(opened.text<=aboutShort+aboutParts,tag..' S4: Show details gives text only to parts either document uses',opened.text..' for '..aboutShort..'+'..aboutParts)
  observed.about,observed.aboutBytes,observed.aboutFirstText=aboutParts,#about,seen.text
  Frames()
  Fits(tag..' S4 About')
  w.scroll:SetVerticalScroll(1)
  local want=AutoDocument()
  local back=Act(function() autoTab:Click() end)
  local autoShort=Parts()
  C.guard(not w.detailsOpen and autoShort==w.document.shortCount and Stale()==0 and Offset()==0,
   tag..' S4: the Auto tab opens Auto as its short article again, from its top',Offset())
  C.expect(back.text<=aboutParts+autoShort,tag..' S4: coming back gives text only to parts either document uses',back.text)
  -- The unchanged short article opened again: settled, closed, opened by
  -- /nexus reference, which keeps the page as it was.
  Frames()
  Fits(tag..' S4 Auto again, its short article')
  C.guard(Close(),tag..' S4: Close hides the window on the short article')
  local brief,briefKeys=Act(function() SlashCmdList.NEXUS('reference') end)
  C.expect(w:IsShown() and V.HelpOpenPage(w)=='rolling' and not w.detailsOpen and Parts()==autoShort
   and brief.text==0 and brief.height==0 and brief.reads==0 and BlockLookups('rolling',briefKeys)==0,
   tag..' S4: the unchanged short article is given no text or height, has no height read and resolves no block',
   brief.text..' / '..brief.height..' / '..brief.reads..' / '..BlockLookups('rolling',briefKeys))
  C.expect(Frames().reads==0,tag..' S4: and the frames after it read no height')
  -- The Options row on the page that shows its short article: the details
  -- open in place, without a Show details click.
  local details,keys=OpenAuto()
  C.guard(w.detailsOpen==true and w.details:GetText()==(L.Text('help.button.details_hide')) and Shown()==want and Stale()==0,
   tag..' S4: the row shows the details of the Auto page again',Stale())
  C.expect(BlockLookups('rolling',keys)==0,tag..' S4: the Auto page resolves none of its blocks again',BlockLookups('rolling',keys))
  C.expect(details.text<=autoShort+Parts(),tag..' S4: and gives text only to parts either document uses',details.text)
  observed.backText,observed.backLookups,observed.backReads=details.text,BlockLookups('rolling',keys),details.reads
  Frames()
  Fits(tag..' S4 Auto again')
  local again=Act(function() aboutTab:Click() end)
  C.expect(again.text<=autoParts+aboutShort,tag..' S4: About again gets text only in parts either document uses',again.text)
  local _,aboutKeys=Details()
  C.guard(Shown()==about,tag..' S4: About shows its document again')
  C.expect(BlockLookups('about',aboutKeys)==0,tag..' S4: About resolves none of its blocks again',BlockLookups('about',aboutKeys))
  Frames()
  Fits(tag..' S4 About again')
  -- The control page opened again unchanged (/nexus reference keeps the page).
  C.guard(Close(),tag..' S4: Close hides the window')
  local same,sameKeys=Act(function() SlashCmdList.NEXUS('reference') end)
  C.guard(w:IsShown() and Shown()==about,tag..' S4: /nexus reference shows the About page it still held')
  C.expect(same.text==0 and same.height==0 and same.reads==0 and BlockLookups('about',sameKeys)==0,
   tag..' S4: the unchanged About page is given no text or height, has no height read and resolves no block again',
   same.text..' / '..same.height..' / '..same.reads..' / '..BlockLookups('about',sameKeys))
  observed.aboutRepeatText=same.text
  local after=Frames()
  C.expect(after.reads==0,tag..' S4: the frames after it read no height',after.reads)
  Fits(tag..' S4 About unchanged reopen')
 end)

 C.scenario(tag..' S5 the layout follows heights that changed while the window was closed',function()
  if not AutoSettled(tag..' S5') then return end
  local document=Shown()
  Fits(tag..' S5 before')
  Close()
  glyph=WIDE
  OpenAuto()
  C.guard(Shown()==document,tag..' S5: the same document is shown')
  Frames()
  Fits(tag..' S5 wider glyphs')
  -- The reader is near the end of the document (forty units above it: at the
  -- very end a reopen at 44b0f1fa moved the offset by the parts' padding).
  local content,view=tonumber(w.content:GetHeight()) or 0,tonumber(w.scroll:GetHeight()) or 0
  w.scroll:SetVerticalScroll(math.max(0,content-view-40))
  local bottom=Offset()
  C.setup(bottom>0,tag..' S5 fixture: the document is longer than the viewport',bottom)
  -- Hidden as Escape hides it (the window is in UISpecialFrames), then opened
  -- again on the same document: the offset is kept.
  Act(function() w:Hide() end)
  OpenAuto()
  C.guard(Shown()==document and Offset()==bottom,tag..' S5: an unchanged reopen keeps the scroll offset',Offset()..' of '..bottom)
  Frames()
  Fits(tag..' S5 unchanged reopen at the end')
  -- The heights shrink while it is hidden: the offset comes back in range.
  Act(function() w:Hide() end)
  glyph=NARROW
  OpenAuto()
  Frames()
  Fits(tag..' S5 narrower glyphs')
  -- The Close button starts the next reading from the top.
  w.scroll:SetVerticalScroll(1)
  Close()
  OpenAuto()
  C.guard(Offset()==0,tag..' S5: after Close the page opens from its top',Offset())
 end)

 C.scenario(tag..' S6 a reopen before the heights settled',function()
  local aboutTab,autoTab=Tab('about'),Tab('rolling')
  Act(function() aboutTab:Click() end)
  Act(function() autoTab:Click() end)
  Details()
  -- No frame has run: the settle pass of this page has not finished.
  Close()
  local want=AutoDocument()
  OpenAuto()
  C.guard(Shown()==want,tag..' S6: the Auto document is shown')
  Frames()
  Fits(tag..' S6 reopened before settling')
  Close()
 end)

 -- The window is hidden as Escape hides it, `change` alters what the parts
 -- answer, and the same document opens again. With `unseen`, the change is
 -- one the parts' readings inside their heights do not show.
 local function ChangedWhileHidden(label,change,unseen)
  if not AutoSettled(label) then return end
  local document=Shown()
  Act(function() w:Hide() end)
  local parts=assert(V.HelpParts(w))
  local before={}
  for i,fs in ipairs(parts) do before[i]=fs:GetStringHeight() end
  change()
  local same,more,less=true,0,0
  for i,fs in ipairs(parts) do
   if fs:GetStringHeight()~=before[i] then same=false end
   local need,h=Wrapped(fs:GetText(),fs:GetWidth()),tonumber(fs:GetHeight()) or 0
   if need>h then more=more+1 end
   if need+glyph.row+1<h then less=less+1 end
  end
  if unseen then
   C.setup(same and more>0,label..' fixture: parts need more room and no reading inside their heights shows it',more..' of '..#parts)
  else
   C.setup(not same and less>0,label..' fixture: parts need fewer rows and their readings show it',less..' of '..#parts)
  end
  OpenAuto()
  C.guard(Shown()==document,label..': the same document is shown')
  Frames()
  Fits(label)
 end
 C.scenario(tag..' S7 the layout follows a font, a scale or a display size that changed while the window was closed',function()
  ChangedWhileHidden(tag..' S7 another face, the same rows and wider glyphs',function() glyph=BROAD end,true)
  ChangedWhileHidden(tag..' S7 the first face again',function() glyph=NARROW end,false)
  ChangedWhileHidden(tag..' S7 another scale, the wrap moved',function() glyph,scale=MOVED,0.9 end,true)
  ChangedWhileHidden(tag..' S7 the first scale again',function() glyph,scale=NARROW,1 end,false)
  -- The client reports another display size; the parts' font and the scale
  -- are as they were, and the text is drawn at another pixel size.
  ChangedWhileHidden(tag..' S7 another display size, the wrap moved',function() glyph=MOVED;H.Fire('DISPLAY_SIZE_CHANGED') end,true)
  ChangedWhileHidden(tag..' S7 the first display size again',function() glyph=NARROW;H.Fire('DISPLAY_SIZE_CHANGED') end,false)
  Close()
 end)

 C.scenario(tag..' S8 heights that never settled are measured again by the next open',function()
  if not AutoSettled(tag..' S8') then return end
  local aboutTab,autoTab=Tab('about'),Tab('rolling')
  -- A new layout of the Auto page whose readings never agree: its settle pass
  -- ends after its ten frames with the model heights.
  unsteady=true
  Act(function() aboutTab:Click() end)
  Act(function() autoTab:Click() end)
  Details()
  local document=Shown()
  local pass=Frames()
  local idle=Frames()
  Act(function() w:Hide() end)
  local seen=OpenAuto()
  C.setup(Shown()==document and pass.reads>=2*Parts() and idle.reads==0,
   tag..' S8 fixture: the same document opens again after a settle pass that ended without agreeing readings',pass.reads..' / '..idle.reads)
  C.guard(seen.height>0 and seen.reads>0,tag..' S8: its parts are measured again',seen.height..' / '..seen.reads)
  unsteady=false
  Act(function() w:Hide() end)
  OpenAuto()
  Frames()
  Fits(tag..' S8 steady readings again')
  Close()
 end)

 C.scenario(tag..' S9 a font that changed while the heights were settling',function()
  if not AutoSettled(tag..' S9') then return end
  local aboutTab,autoTab=Tab('about'),Tab('rolling')
  Act(function() aboutTab:Click() end)
  Act(function() autoTab:Click() end)
  Details()
  local parts=assert(V.HelpParts(w))
  local document=Shown()
  -- A new layout of the Auto page. Its last part's readings do not agree for
  -- three frames, in which every other part settles; then the face changes
  -- and the last part settles under the new one.
  unsteady=parts[#parts]
  Measure(function() H.Advance(0.15) end)
  glyph,unsteady=BROAD,false
  local rest=Frames()
  local idle=Frames()
  local short=0
  for _,fs in ipairs(parts) do
   if (tonumber(fs:GetHeight()) or 0)<Wrapped(fs:GetText(),fs:GetWidth()) then short=short+1 end
  end
  Act(function() w:Hide() end)
  OpenAuto()
  C.setup(#parts>=2 and Shown()==document and rest.reads>=2 and idle.reads==0 and short>0,
   tag..' S9 fixture: the pass ended with parts measured under the earlier face, and the same document opens again',
   short..' of '..#parts..' short, '..rest.reads..' / '..idle.reads)
  Frames()
  Fits(tag..' S9 measured again under the new face')
  ChangedWhileHidden(tag..' S9 the first face again',function() glyph=NARROW end,false)
  Close()
 end)

 C.guard(impure==0,tag..': no open, page switch or close changed saved data or took an action',impure)
 print(string.format('OBSERVED\t%s\tfirst open: text=%s for %s parts (pool %s) reads=%s\tAuto: parts=%s bytes=%s\tAbout: parts=%s bytes=%s\t'
  ..'unchanged Auto reopen: text=%s height=%s blocks=%s reads=%s fonts=%s settle reads=%s\tchanged lines: text=%s blocks=%s\t'
  ..'back from About: text=%s blocks=%s reads=%s\tAbout: switch text=%s unchanged reopen text=%s',
  tag,tostring(observed.firstText),tostring(observed.parts),tostring(observed.pool),tostring(observed.firstReads),
  tostring(observed.parts),tostring(observed.bytes),tostring(observed.about),tostring(observed.aboutBytes),
  tostring(observed.repeatText),tostring(observed.repeatHeight),tostring(observed.repeatLookups),tostring(observed.repeatReads),
  tostring(observed.repeatFonts),
  tostring(observed.repeatSettleReads),tostring(observed.changedText),tostring(observed.changedLookups),
  tostring(observed.backText),tostring(observed.backLookups),tostring(observed.backReads),
  tostring(observed.aboutFirstText),tostring(observed.aboutRepeatText)))
end

-- A Russian session whose Reference is first shown before start-up has set
-- the session language (/nexus reference answers during loading, in English
-- until then): the next open shows the session's language.
local function LanguageSetAfterTheFirstShow()
 local tag='ruRU early'
 local early={}
 _G.NexusHelpWindow,_G.NexusHelpScroll=nil,nil
 glyph,scale,unsteady=NARROW,1,false
 F.Boot(Database('ruRU'),function() InstallWidgets() end,function()
  -- Before any scheduler turn (core/MainCommands.lua answers "reference").
  InstallSeam()
  early.language,early.initialized=Nexus.Localization.ActiveLanguage()
  SlashCmdList.NEXUS('reference')
  local w=_G.NexusHelpWindow
  early.shown=w~=nil and w:IsShown()
  Nexus.Help.Show('rolling')
  early.auto=w~=nil and V.HelpDocument(V.HelpExpand(w)) or nil
  early.reference=Reference('rolling')
  Nexus.Help.Show('about')
  early.about=w~=nil and V.HelpDocument(V.HelpExpand(w)) or nil
  Nexus.Help.Hide()
 end)
 local L,P=Nexus.Localization,Nexus.Panel
 local active,initialized=L.ActiveLanguage()
 C.setup(early.language=='enUS' and early.initialized==false and early.shown==true
  and type(early.auto)=='string' and type(early.about)=='string',
  tag..' fixture: the Reference answered in English before start-up set the session language',tostring(early.language))
 C.setup(active=='ruRU' and initialized==true,tag..' fixture: the session language is Russian now',tostring(active))
 C.setup(early.auto:sub(1,#early.reference)==early.reference,tag..' fixture: the early Auto page was the English reference text')
 Nexus.DisableOrdinaryAutomation()
 P.Show()
 P.Render(Model())
 local w=_G.NexusHelpWindow
 local row=AutoRow()
 if not C.setup(w~=nil and row~=nil and type(row.func)=='function',tag..' fixture: the window and the Options row') then return end
 C.scenario(tag..' S10 the session language after an early first show',function()
  local want=AutoDocument()
  row.func(row)
  C.guard(want~=early.auto and want:sub(1,#early.reference)~=early.reference and V.HelpDocument(w)==want,
   tag..' S10: the Auto page shows the session language, not the text resolved before it was set')
  Nexus.Help.Show('about')
  C.guard(V.HelpDocument(V.HelpExpand(w))==Reference('about') and V.HelpDocument(w)~=early.about,
   tag..' S10: and so does the About page')
  Nexus.Help.Hide()
 end)
end

Session('enUS')
Session('ruRU')
LanguageSetAfterTheFirstShow()
C.finish('(Reference pages opened again: no repeated text, block lookups or height work; live Auto lines, page switches and layout kept; synthetic counts, native NOT_RUN)')
