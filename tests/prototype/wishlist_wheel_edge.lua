-- Nexus: tests/prototype/wishlist_wheel_edge.lua
-- The Wishlist editor redrew an unmoved list for each mouse-wheel notch past
-- its bottom (independent performance review of 9131, 2026-12-02: 20 such
-- notches on the catalog cost 1280 text writes, 580 width and 120 height
-- reads, like 20 notches that really moved; 20 plain refreshes cost 60
-- writes and no reads).
--
-- TRACE at d6792bde. The wheel handlers (ui/WishlistRenderer.lua, the
-- catalog and Selected areas and their rows) call Controller.AdjustScroll /
-- AdjustPick, which moved the offset 3 rows down with no bound and touched
-- the presentation revision; requestRefresh then ran the full RefreshView,
-- whose ClampScroll / ClampPick put the offset back and touched it again.
-- The wheel at the top (offset 0) was already free.
--
-- SETUP: real TOC boot (format5_support); the editor opened through its own
-- entry; its real wheel scripts; text writes and width/height reads counted
-- at the region methods (as the review's probe counted them).
-- EXPECT (fails at d6792bde): at the bottom of the catalog and of the
-- Selected list, 20 notches past the bottom set no more text and read no
-- more widths or heights than 20 plain refreshes, and leave the shown rows
-- as they were.
-- GUARD: a notch that really moves redraws the list and moves it, in both
-- directions and on both lists; a notch past the bottom still runs the
-- editor's refresh (its warm path; the refresh itself is unchanged); after
-- the Selected list shrinks, a notch past its bottom still shows a full
-- window. (A bound left stale by a change that skipped a refresh is not
-- reached through the editor's controls here; the controller clamp it falls
-- back to is covered by wishlist_scroll_clamp.)
-- Offline: counts of synthetic widget calls, not native frame time.
local F=dofile('tests/prototype/format5_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')

local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local counts,watch={},false
local H=F.Boot(F.Database({version=2}),function(h)
 h.playerLevel=60
 local m=G.RegionMethods()
 for _,k in ipairs({'SetText','GetStringWidth','GetStringHeight'}) do
  local fn=m[k];m[k]=function(...) if watch then counts[k]=(counts[k] or 0)+1 end;return fn(...) end
 end
end)
for _=1,200 do H.Advance(.05,.05) end

local function Measure(fn)
 counts={};watch=true;fn();watch=false
 return {text=counts.SetText or 0,width=counts.GetStringWidth or 0,height=counts.GetStringHeight or 0}
end
local function Show(m) return string.format('%d writes, %d width, %d height',m.text,m.width,m.height) end

local W=Nexus.WishlistEditor
W.Show()
local frame=assert(NexusEditorFrame,'SETUP: the editor frame')

-- The shown rows of a list area (their first font string's text, in order).
local function Shown(area)
 local out={}
 for _,row in ipairs(area.children or {}) do
  if row:IsShown() then
   for _,region in ipairs(row.regions or {}) do
    if region.kind=='FontString' and (region:GetText() or '')~='' then out[#out+1]=region:GetText();break end
   end
  end
 end
 return table.concat(out,'\n')
end

-- Fill the Selected list past one window: click catalog rows.
local function Catalog() return frame._leftArea end
local added=0
for _=1,6 do
 for _,row in ipairs(Catalog().children or {}) do
  if row:IsShown() and row.data and row.data.spellId and row:GetScript('OnClick') then row:GetScript('OnClick')(row,'LeftButton');added=added+1 end
 end
 local wheel=Catalog():GetScript('OnMouseWheel');for _=1,7 do wheel(Catalog(),-1) end
end
W.Refresh()
check(added>=25,'SETUP: rows were added to the Selected list',added)

for _,case in ipairs({{name='catalog',area=frame._leftArea},{name='Selected list',area=frame._pickArea}}) do
 local area=case.area
 local wheel=area:GetScript('OnMouseWheel')
 -- To the top, then to the bottom.
 for _=1,200 do wheel(area,1) end
 local top=Shown(area)
 for _=1,200 do wheel(area,-1) end
 W.Refresh()
 local bottom=Shown(area)
 check(top~=bottom,case.name..': fixture: the list is longer than its window')
 local refreshes=Measure(function() for _=1,20 do W.Refresh() end end)
 local outward=Measure(function() for _=1,20 do wheel(area,-1) end end)
 print('OBSERVED',case.name,'20 notches past the bottom:',Show(outward),'| 20 refreshes:',Show(refreshes))
 check(outward.text<=refreshes.text and outward.width<=refreshes.width and outward.height<=refreshes.height,
  case.name..': 20 notches past the bottom cost no more than 20 plain refreshes',Show(outward)..' vs '..Show(refreshes))
 check(Shown(area)==bottom,case.name..': the list stays at its bottom')
 -- A notch up really moves and redraws; a notch down comes back.
 local up=Measure(function() wheel(area,1) end)
 check(Shown(area)~=bottom and up.text>refreshes.text/20,case.name..': a notch up moves the list and redraws it',Show(up))
 wheel(area,-1)
 check(Shown(area)==bottom,case.name..': a notch down moves it back to the bottom')
 -- The wheel still runs the editor's refresh (its warm path).
 local pending=Measure(function() wheel(area,-1) end)
 check(pending.text>0,case.name..': a notch past the bottom still runs the editor refresh',Show(pending))
end

-- After the Selected list shrinks (its minus buttons, which refresh), a
-- notch past its bottom still shows a full window.
do
 local area=frame._pickArea
 local wheel=area:GetScript('OnMouseWheel')
 for _=1,200 do wheel(area,-1) end
 W.Refresh()
 local removed=0
 for _,row in ipairs(area.children or {}) do
  if removed<6 and row:IsShown() and row.minus and row.minus:GetScript('OnClick') then
   for _=1,10 do row.minus:GetScript('OnClick')(row.minus,'LeftButton') end
   removed=removed+1
  end
 end
 W.Refresh()
 wheel(area,-1)
 local shown,visible=0,0
 for _,row in ipairs(area.children or {}) do
  if row:IsShown() then shown=shown+1 end
 end
 check(removed>0,'shrink: fixture: Selected rows were removed',removed)
 check(shown>=8,'shrink: the Selected list still shows a full window after it shrank',shown)
end

if #failures>0 then
 for _,failure in ipairs(failures) do print('FAIL '..failure) end
 error('wishlist_wheel_edge: '..#failures..' failure(s)')
end
print('wishlist_wheel_edge: ok')
