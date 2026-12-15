-- #63: the Wishlist editor's two lists (catalog and Selected Echoes) never
-- scroll past their last full window. ClampScroll and ClampPick corrected
-- the offset only when it was at or beyond the row count, so a list that
-- shrank (a search, a filter, a removal) or a mouse wheel that moved 3 rows
-- at a time left a partly empty window. Both now clamp to
-- max(0, count - visible) whenever the offset is above it.
--
-- The real controller with an injected state store (the wishlist.lua shape).
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
local H=dofile('tests/prototype/harness.lua');H.Boot()
local A=Nexus.GameAdapter
local backing={};local settings={}
local store={State=function() return backing end,Settings=function() return settings end}
local adapter={};for k,v in pairs(A) do adapter[k]=v end
A.Init({},store)
local c=Nexus.WishlistInternals.Controller.New({model=Nexus.WishlistModel.New(),store=store,
 accountRoot=function()return {}end,notify=function() end})
c.Initialize(adapter)

for _,pair in ipairs({{'catalog list',c.SetScrollOffset,c.ClampScroll,c.AdjustScroll},
                      {'Selected Echoes',c.SetPickOffset,c.ClampPick,c.AdjustPick}}) do
 local name,Set,Clamp,Adjust=pair[1],pair[2],pair[3],pair[4]
 -- The reported case: 20 rows, 10 visible, offset 15.
 Set(15)
 check(Clamp(20,10)==10,name..': offset 15 of 20 rows with 10 visible clamps to 10: '..Clamp(20,10))
 -- An offset inside the last full window is kept.
 Set(7)
 check(Clamp(20,10)==7,name..': an offset with a full window is kept: '..Clamp(20,10))
 -- The list shrinks under a scrolled view (a search).
 Set(10)
 check(Clamp(12,10)==2,name..': a shrunk list clamps to its last full window: '..Clamp(12,10))
 -- Fewer rows than the window: the top.
 Set(3)
 check(Clamp(4,10)==0,name..': a list shorter than the window shows from the top: '..Clamp(4,10))
 -- The wheel moves 3 rows at a time; scrolling down many times stops at
 -- the last full window.
 Set(0)
 for _=1,20 do Adjust(-1);Clamp(20,10) end
 check(Clamp(20,10)==10,name..': the wheel stops at the last full window: '..Clamp(20,10))
 -- An empty list.
 Set(5)
 check(Clamp(0,10)==0,name..': an empty list is at the top: '..Clamp(0,10))
 -- The wheel with the last full window the list was drawn with (2026-12-02):
 -- a notch past it from an offset at it keeps the offset and touches
 -- nothing; below it the notch moves (at most to it); up always moves; with
 -- no bound the notch moves as before.
 local function Revision() return select(2,c.RefreshState()) end
 Set(10)
 local before=Revision()
 check(Adjust(-1,10)==10 and Revision()==before,name..': a notch past the drawn bottom keeps the offset and the revision')
 check(Adjust(-1,12)==12 and Revision()~=before,name..': a notch below the drawn bottom moves to it: '..tostring(Adjust(0,12)))
 Set(10)
 check(Adjust(1,10)==7,name..': a notch up moves 3 rows')
 Set(10)
 check(Adjust(-1)==13,name..': without a bound a notch moves 3 rows as before')
end

-- Renderer-level coverage for #63: the real catalog and Selected Echoes rows,
-- with exactly one extra row beyond each visible window. Search and class
-- filtering change the catalog count; removing a selected row changes the
-- pick count while its offset remains scrolled.
Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
H=dofile('tests/prototype/harness.lua')
for i=1,20 do
 local kind=i<=19 and 'Needle' or 'Other'
 H.AddEcho(310000+i,'Scroll '..kind..' '..string.format('%02d',i),0,5)
end
H.db[310001].classMask=0
H.Boot()
backing,settings,account={},{},{}
store={State=function()return backing end,Settings=function()return settings end}
A=Nexus.GameAdapter;A.Init({},store)
local model=Nexus.WishlistModel.New()
c=Nexus.WishlistInternals.Controller.New({model=model,store=store,
 accountRoot=function()return account end,notify=function()end})
c.Initialize(A);c.BeginNewWishlist()
local entries={}
for i=1,18 do entries[i]={spellId=310000+i,quality=0,stacks=1,locked=false} end
check(c.LoadPendingEchoes(entries),'renderer fixture: 18 selected entries')
c.SetClassOnly(false);c.SetSearch('Scroll')
local r=Nexus.WishlistInternals.Renderer.New({controller=c,family=model.Family,
 draftKey=model.DraftKey,echoListTotal=model.EchoListTotal,maskMatch=Nexus.Model.MaskMatch})
local frame=r.Prepare();r.ShowFrame();r.Refresh()
local catalogArea,pickArea,classCheck
for _,f in ipairs(frame.children)do
 if f.scripts.OnMouseWheel then
  if f.width==408 then catalogArea=f end
  if f.width==332 then pickArea=f end
 end
 if f.kind=='CheckButton' and f.points[1] and f.points[1][2]==NexusEditorSearch then classCheck=f end
end
check(catalogArea and pickArea and classCheck,'renderer fixture: both lists and the class filter exist')
local function visibleRows(area)
 local rows={}
 for _,row in ipairs(area.children)do
  if row.data and row:IsShown()then rows[#rows+1]=row end
 end
 return rows
end
local function rowIds(rows)
 local ids={}
 for i,row in ipairs(rows)do ids[i]=row.data.spellId end
 return table.concat(ids,',')
end
check(#visibleRows(catalogArea)==19,'renderer: catalog starts with one full 19-row window')
check(#visibleRows(pickArea)==17,'renderer: picks start with one full 17-row window')
c.SetScrollOffset(15);c.SetPickOffset(15);r.Refresh()
check(c.ScrollOffset()==1,'renderer: 20 catalog rows with 19 visible clamp to offset 1')
check(c.PickOffset()==1,'renderer: 18 picks with 17 visible clamp to offset 1')
local catalogRows,pickRows=visibleRows(catalogArea),visibleRows(pickArea)
check(#catalogRows==19 and catalogRows[19].data.spellId==310020,
 'renderer: catalog window-plus-one shows the final row without a blank tail')
check(#pickRows==17 and pickRows[17].data.spellId==310018,
 'renderer: pick window-plus-one shows the final row without a blank tail')

NexusEditorSearch:SetText('Needle')
catalogRows,pickRows=visibleRows(catalogArea),visibleRows(pickArea)
check(c.ScrollOffset()==0,'search: catalog offset resets for the filtered result')
check(#catalogRows==19,'search: exactly 19 matches fill the catalog window')
check(c.PickOffset()==1 and #pickRows==17,'search: filtered picks re-clamp and stay full')

-- 9907 playtest: a search hid the selected Echo and left its list empty
-- beside unchanged totals, which read as a lost selection. While the search
-- hides selected entries the list's title counts shown of all.
do
 local function title()
  return (NexusEditorFrame._pickTitle:GetText():gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r',''))
 end
 NexusEditorSearch:SetText('No such Echo')
 check(#visibleRows(pickArea)==0 and title()=='Selected Echoes  0/18',
  'search: a search that hides every selected Echo says 0 of 18 in the list title: '..title())
 NexusEditorSearch:SetText('')
 check(title()=='Selected Echoes','search cleared: the plain title is back: '..title())
end

NexusEditorSearch:SetText('Scroll')
check(visibleRows(catalogArea)[1].data.spellId==310001,
 'class filter fixture: the incompatible Echo is visible before filtering')
classCheck:SetChecked(true);classCheck:Click()
catalogRows=visibleRows(catalogArea)
check(c.ScrollOffset()==0,'class filter: catalog offset resets for the filtered result')
check(#catalogRows==19 and not rowIds(catalogRows):find('310001',1,true),
 'class filter: 19 compatible rows fill the window and the excluded row is absent')

c.SetPickOffset(15);r.Refresh()
local removeRow
for _,row in ipairs(visibleRows(pickArea))do
 if row.data.spellId==310018 then removeRow=row end
end
check(removeRow and removeRow.remove,'removal fixture: final visible pick has a remove control')
removeRow.remove:Click()
pickRows=visibleRows(pickArea)
check(c.PickOffset()==0,'removal: 17 picks with 17 visible clamp to offset 0')
check(#pickRows==17 and not rowIds(pickRows):find('310018',1,true),
 'removal: the exact final window is populated and the removed row is absent')

print('PASS wishlist_scroll_clamp checks='..checks)
