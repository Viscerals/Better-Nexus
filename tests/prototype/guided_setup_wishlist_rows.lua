-- Guided setup, Wishlist step: every listed Wishlist can be chosen. The step
-- showed the first eight rows and the note "More Wishlists are listed in the
-- Wishlist Editor."; a player with more could not choose the ninth in the
-- guide, and a choice made in the editor is not the guide's. The step's body
-- scrolls, so it now lists them all (up to VIEW.WISHLIST_ROWS, a bound that
-- only keeps the list finite, with the same note beyond it).
-- EXPECT fails on the parent; GUARD holds on both. Real TOC, real coach
-- window and its own rows by click; synthetic harness. How the scrolling
-- body draws twelve rows in the client is not run.
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('guided_setup_wishlist_rows')
local H,A,G
local NAMES={'ProjectEbonholdEchoJournal','EchoJournalMicroButton','NexusEditorFrame','NexusWishlistNameInput',
 'NexusActiveWishlistSelector','NexusWishlistOnlyPicker','NexusLoadoutAssociationPanel','NexusGuidedSetup',
 'NexusQuickStart','NexusQuickStartEscape','NexusPanel','NexusWishlistRolePicker','NexusWishlistRoleConfirm',
 'NexusWishlistRoleUseOwned','NexusWishlistRoleCancel','NexusWishlistSaveOnlyButton','NexusWishlistAssignNowButton'}
local MORE='More Wishlists are listed in the Wishlist Editor.'
local function Boot(count)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 for _,n in ipairs(NAMES) do _G[n]=nil end
 H=dofile('tests/prototype/harness.lua');H.playerLevel=80;wipe(H.db)
 local slots={[1]={name='One',verified=true,echoes={{spellId=201001,quality=0,stacks=1}}}}
 H.AddEcho(201001,'Echo Base',0,5)
 for i=1,count do
  H.AddEcho(202000+i,'Echo '..i,0,5)
  slots[100+i]={name=string.format('Plan %02d',i),verified=false,echoes={{spellId=202000+i,quality=0,stacks=1}}}
 end
 H.service.GetServerMaxSlots=function() return 6 end
 H.perks.serverBuildSlots=slots;H.perks.serverActiveSlot=1
 H.Boot();A=Nexus.GameAdapter;H.Notify();A.Poll();H.Advance(1)
 if NexusQuickStart and NexusQuickStart:IsShown() then NexusQuickStart:Hide() end
 if NexusGuidedSetup and NexusGuidedSetup:IsShown() then NexusGuidedSetup:Hide() end
 G=Nexus.GuidedSetup
 G.Replay();G.SetPath('new');G.Next()
 return Nexus.GuidedSetupUI.Show()==true and G.StepId()=='wishlist'
end
local function Row(label)
 for _,c in ipairs(_G.NexusGuidedSetup.children) do
  if c.kind=='Button' and c:IsShown() and V.Plain(c:GetText() or '')==label then return c end
 end
end
local function Text() return V.Plain(Nexus.GuidedSetupUI.VisibleText() or '') end

C.scenario('L1 twelve Wishlists: each has a row and the eleventh can be chosen',function()
 C.setup(Boot(12),'L1: fixture: the coach shows the Wishlist step')
 C.setup(#(G.WishlistOptions() or {})==12,'L1: fixture: twelve Wishlists are listed',#(G.WishlistOptions() or {}))
 local shown=0
 for i=1,12 do if Row(string.format('Plan %02d',i)) then shown=shown+1 end end
 print('OBSERVED','L1 rows shown='..shown..' note='..tostring(Text():find(MORE,1,true)~=nil))
 C.guard(Row('Plan 01')~=nil and Row('Plan 08')~=nil,'L1: the first eight have rows, as before')
 C.expect(shown==12,'L1: all twelve have a row',shown)
 C.expect(not Text():find(MORE,1,true),'L1: nothing sends the player to the editor for the rest')
 C.guard(Row('Start an empty Wishlist')~=nil,'L1: the import and create rows still follow the list')
 local row=Row('Plan 11')
 if C.expect(row~=nil,'L1: Plan 11 has a row') then
  local actions,sent=#H.actions,#H.sent
  row:Click()
  local w=G.State().wishlist
  C.expect(w~=nil and w.name=='Plan 11' and w.slot==111 and w.source=='existing','L1: a click on it makes Plan 11 the guide\'s Wishlist',w and w.name)
  C.guard(#H.actions==actions and #H.sent==sent,'L1: the choice writes and sends nothing')
  C.guard(G.CanNext(),'L1: Continue is available')
 end
end)

C.scenario('L2 five Wishlists: unchanged',function()
 C.setup(Boot(5),'L2: fixture: the coach shows the Wishlist step')
 local shown=0
 for i=1,5 do if Row(string.format('Plan %02d',i)) then shown=shown+1 end end
 C.guard(shown==5 and not Text():find(MORE,1,true),'L2: five rows and no note',shown)
end)

C.scenario('L3 past the bound the note still says where the rest are',function()
 C.setup(Boot(12),'L3: fixture: the coach shows the Wishlist step')
 local ui=Nexus.GuidedSetupUI
 local view=ui.VIEW
 if C.setup(type(view)=='table' and type(view.WISHLIST_ROWS)=='number','L3: fixture: the row bound is readable') then
  local bound=view.WISHLIST_ROWS
  view.WISHLIST_ROWS=10
  ui.Show()
  local shown=0
  for i=1,12 do if Row(string.format('Plan %02d',i)) then shown=shown+1 end end
  view.WISHLIST_ROWS=bound
  C.guard(shown==10 and Text():find(MORE,1,true)~=nil,'L3: ten rows and the note',shown)
 end
end)

C.scenario('L4 on a bounded screen the list scrolls and the page button skips no row',function()
 -- A row is drawn only when it is wholly inside the view, so a page step
 -- must keep a whole row in common with the page before. Several screen
 -- heights and list lengths, since which row meets a page edge depends on both.
 local skipped,runs,scrolled={},0,0
 for _,count in ipairs({12,20,33}) do
  for height=600,760,20 do
   C.setup(Boot(count),'L4: fixture: the coach shows the Wishlist step ('..count..' Wishlists)')
   UIParent:SetSize(1000,height)
   local ui=Nexus.GuidedSetupUI
   ui.Show()
   local g=_G.NexusGuidedSetup
   local seen={}
   local function Mark() for i=1,count do if Row(string.format('Plan %02d',i)) then seen[i]=true end end end
   Mark()
   if g.scrollDown and g.scrollDown:IsShown() then
    scrolled=scrolled+1
    for _=1,60 do
     g.scrollDown:Click();Mark()
     if not ui.ScrollBy(1) then break end
     ui.ScrollBy(-1)
    end
    -- At the end of the list the rows below it are in view and usable.
    if not Row('Start an empty Wishlist') then skipped[#skipped+1]=count..'@'..height..':create' end
   end
   runs=runs+1
   for i=1,count do if not seen[i] then skipped[#skipped+1]=count..'@'..height..':'..i end end
  end
 end
 print('OBSERVED','L4 runs='..runs..' scrolling='..scrolled..' rows never drawn='..table.concat(skipped,' '))
 C.setup(scrolled>=20,'L4: fixture: the body scrolls in these sizes',scrolled)
 C.expect(#skipped==0,'L4: paging down draws every row at some stop, at every size',table.concat(skipped,' '))
 -- The last Wishlist can be chosen at the end of the list.
 local row=Row(string.format('Plan %02d',33))
 if C.guard(row~=nil,'L4: the last Wishlist is in view at the end') then
  row:Click()
  local w=Nexus.GuidedSetup.State().wishlist
  C.guard(w~=nil and w.name=='Plan 33','L4: and can be chosen there',w and w.name)
 end
 UIParent:SetSize(1280,720)
end)

C.finish('(guided setup lists every Wishlist; native scrolling NOT RUN)')
