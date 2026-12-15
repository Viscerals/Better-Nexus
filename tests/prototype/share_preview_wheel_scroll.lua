-- The Share Build form previews the Echoes of the chosen source in a list
-- 390 px high. A source with more rows than fit could not be scrolled: the
-- list had the mouse wheel enabled but no handler. The wheel now scrolls it,
-- one row a notch, between its first and last row; a list that fits does not
-- move. Real TOC boot and the form's own menu; nothing is shared or sent.
local F=dofile('tests/prototype/format5_support.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
local fx=L.New({players={
 {name='PrototypeTester',class='MAGE',isLocal=true,variant=1,ordinary=79,locked=6,dps={dummy=61000,lk=62000},title='Own build'},
}})
local db=F.Database({version=2})
fx:Install(db)
local H=F.Boot(db,function(h)
 h.playerLevel=60
 local long,short={},{}
 for i=1,40 do long[i]={spellId=200000+i,quality=(i%4),stacks=1} end
 for i=1,5 do short[i]={spellId=200000+i,quality=1,stacks=1} end
 h.perks.serverBuildSlots={[1]={name='Forty rows',verified=true,echoes=long},
  [2]={name='Five rows',verified=true,echoes=short}}
end)
for _=1,400 do H.Advance(.05,.05) end
Nexus.CommunityBuilds.Show()
for _=1,200 do H.Advance(.05,.05) end
Nexus.CommunityBuilds.ShowPostBuild()
local post=assert(NexusPostPopup,'Share form')
assert(post:IsShown(),'Share form shown')
local function Pick(name)
 post._postWishlistBtn:Click()
 local menu
 for _,c in ipairs(post.children) do if c._list and c:IsShown() then menu=c end end
 assert(menu,'source menu')
 for _,b in ipairs(menu._list.children) do
  if b.kind=='Button' and b:IsShown() then
   local fs=b.regions[1]
   if tostring(fs and fs:GetText() or ''):find(name,1,true) then b:Click();for _=1,10 do H.Advance(.05,.05) end;return true end
  end
 end
 return false
end
local function Shown()local n=0;for _,row in ipairs(post._previewRows)do if row:IsShown()then n=n+1 end end;return n end
local scroll,clip=post._previewScroll,post._previewClip
local function Wheel(delta,times)
 local handler=scroll:GetScript('OnMouseWheel')
 if not handler then return false end
 for _=1,times or 1 do handler(scroll,delta) end
 return true
end

check(Pick('Forty rows'),'the long source is chosen through the form menu')
check(Shown()==40,'all forty rows are laid out: '..Shown())
local range=40*22-clip:GetHeight()
check(range>0,'the rows do not fit the list: '..range..' px beyond it')
check(scroll:GetVerticalScroll()==0,'the list starts at its first row')
check(Wheel(-1),'the list answers the mouse wheel')
check(scroll:GetVerticalScroll()==22,'one notch down moves one row: '..scroll:GetVerticalScroll())
Wheel(-1,100)
check(scroll:GetVerticalScroll()==range,'the list stops at its last row: '..scroll:GetVerticalScroll()..' of '..range)
Wheel(1)
check(scroll:GetVerticalScroll()==range-22,'one notch up moves one row back')
Wheel(1,100)
check(scroll:GetVerticalScroll()==0,'the list stops at its first row')

-- A list that fits does not move, and choosing another source starts at the top.
Wheel(-1,3)
check(Pick('Five rows'),'the short source is chosen')
check(Shown()==5 and scroll:GetVerticalScroll()==0,'a newly chosen source starts at its first row')
Wheel(-1,5)
check(scroll:GetVerticalScroll()==0,'a list that fits does not scroll: '..scroll:GetVerticalScroll())
print('PASS share_preview_wheel_scroll: '..checks..' checks')
