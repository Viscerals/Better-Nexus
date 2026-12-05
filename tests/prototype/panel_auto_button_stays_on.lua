-- The panel's Auto button stays wherever Auto is ON. With a complete
-- Wishlist and no offer shown the button was removed, at any level, while
-- Auto stayed ON and would act on the next offer: the panel then had no
-- control to turn it OFF. With Auto OFF the earlier rule is unchanged: the
-- button is not offered on a complete Wishlist with no offer.
-- Real TOC, slash command, warning window and panel button; synthetic harness.
local checks=0
local function check(v,m) checks=checks+1;assert(v,m) end
local function vis(r) local v=r.shown;local p=r.parent;while v and p do v=p.shown;p=p.parent end;return v and true or false end
local function World(level,complete)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil;NexusOverwriteWarning=nil
 local H=dofile('tests/prototype/harness.lua')
 H.playerLevel=level;H.pendingRolls=0
 H.AddEcho(410002,'Desired A',2,3,4101);H.AddEcho(410001,'Other',1,4,4100)
 H.granted=complete and {['Desired A']={{spellId=410002,quality=2}}} or {['Other']={{spellId=410001,quality=1}}}
 H.Boot()
 assert(Nexus.GameAdapter.SetFirstLoadoutWishlistIdentity('Plan',{{spellId=410002,quality=2,stacks=1}}))
 H.Notify();Nexus.GameAdapter.Poll();H.Advance(1)
 Nexus.Panel.Show();H.Advance(1)
 return H
end
local function On() return Nexus.RecomputeStats().autoEnabled==true end
local function TurnOn(H)
 SlashCmdList.NEXUS('auto on');H.Advance(1)
 local f=NexusOverwriteWarning
 for _=1,2 do if f and f:IsShown() then H.Advance(6);f.yes:Click();H.Advance(1) end end
 if not On() then SlashCmdList.NEXUS('auto on');H.Advance(1);if f and f:IsShown() then f.yes:Click() end end
 H.Advance(2)
end
for _,level in ipairs({80,40}) do
 local tag='level '..level..', complete Wishlist, no offer: '
 local H=World(level,true)
 check(not On() and not vis(NexusPanel._autoBtn),tag..'with Auto OFF no Auto button is offered (unchanged)')
 TurnOn(H)
 check(On(),tag..'fixture: Auto is ON')
 check(vis(NexusPanel._autoBtn),tag..'with Auto ON the Auto button is shown')
 local actions=#H.actions
 NexusPanel._autoBtn:Click();H.Advance(1)
 check(not On(),tag..'a click on it turns Auto OFF')
 check(not vis(NexusPanel._autoBtn),tag..'and with Auto OFF it is not offered again (unchanged)')
 check(#H.actions==actions,tag..'the click sends nothing')
 -- Control: an incomplete Wishlist keeps the button in both states, as before.
 H=World(level,false)
 check(vis(NexusPanel._autoBtn),'level '..level..', incomplete Wishlist: the button shows with Auto OFF (unchanged)')
 TurnOn(H)
 check(On() and vis(NexusPanel._autoBtn),'level '..level..', incomplete Wishlist: and with Auto ON (unchanged)')
end
print('PASS panel_auto_button_stays_on checks='..checks)
