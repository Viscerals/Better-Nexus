-- Mine in the Build Library lists the player's own Saved Builds and listings
-- whatever "Require both DPS records" says. The optional requirement narrows other players' builds; applied to Mine it left the view
-- empty until the character had both a Training Dummy and a Lich King record,
-- which is what a new player sees first. Its box is not shown under Mine and
-- keeps its saved value for All Shared, where the rule is unchanged.
-- Real TOC boot, catalog, projection and Library window; synthetic harness.
Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
local H=dofile('tests/prototype/harness.lua')
local L=dofile('tests/prototype/leaderboard_fixture_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('library_mine_ignores_dps_requirement')
local function rows(first,n) local t={};for i=0,n-1 do t[#t+1]={spellId=first+i,quality=(first+i-200000)%4,stacks=1} end;return t end
H.perks.serverBuildSlots={[1]={name='My Frost Build',verified=true,echoes=rows(200001,10)}}
H.perks.serverActiveSlot=1
H.Boot()
local fx=L.New({players={
 {name='Alba',class='MAGE',dps={lk=52000,dummy=41000}},
 {name='Brann',class='MAGE',dps={lk=48000}},
}})
fx:Inbound(H)
SlashCmdList.NEXUS('builds')
local frame=NexusCommunityBuildsFrame
local function Diag() return Nexus.CommunityBuilds.DiagnosticSnapshot() end
local function Settle(limit)
 for _=1,(limit or 6000) do
  local d=Diag()
  if d.projectionCurrent and not d.projectionPending and not Nexus.Sync.IsReceiving() then return true end
  H.Advance(.05,.05)
 end
 return false
end
-- The Saved Build's own import into the Library runs after login; wait for it.
for _=1,8000 do if #(L.CommunityIds(H,'mine') or {})>0 then break end;H.Advance(.05,.05) end
C.setup(Settle(),'fixture: the Library has published')
local function Scope(button) if button:IsEnabled() then button:Click() end;Settle() end

C.scenario('M1 Mine lists the own Saved Build with the requirement ticked',function()
 frame._qualifiedBtn:Click();Settle()
 Scope(frame._myBuildsBtn)
 local d=Diag()
 print('OBSERVED','M1 mine: qualifiedOnly='..tostring(d.filterQualifiedOnly)..' results='..tostring(d.resultCount)..' box shown='..tostring(frame._qualifiedBox:IsVisible()))
 C.setup(d.filterScope=='mine' and d.filterQualifiedOnly==true,'M1: fixture: Mine, with "Require both DPS records" enabled',tostring(d.filterScope))
 C.expect((tonumber(d.resultCount) or 0)>=1,'M1: the own Saved Build, which has no DPS record, is listed',d.resultCount)
 C.expect(not frame._qualifiedBox:IsVisible(),'M1: the DPS-records box is not shown under Mine')
end)

C.scenario('M2 All Shared still applies the requirement and shows its box',function()
 Scope(frame._scopeBtn)
 local d=Diag()
 local ticked=tonumber(d.resultCount) or -1
 C.guard(frame._qualifiedBox:IsVisible() and frame._qualifiedBtn:GetChecked()==true,'M2: the box is shown, still ticked')
 frame._qualifiedBtn:SetChecked(false);frame._qualifiedBtn:Click();Settle()
 local unticked=tonumber(Diag().resultCount) or -1
 print('OBSERVED','M2 all shared: ticked='..ticked..' unticked='..unticked)
 C.guard(ticked==1,'M2: ticked, only the build with both records is listed',ticked)
 C.guard(unticked>ticked,'M2: unticked, builds with one or no record are listed too',unticked)
 frame._qualifiedBtn:SetChecked(true);frame._qualifiedBtn:Click();Settle()
 C.guard((tonumber(Diag().resultCount) or -1)==ticked,'M2: ticked again, the rule applies again')
 Scope(frame._myBuildsBtn)
 C.guard((tonumber(Diag().resultCount) or 0)>=1 and not frame._qualifiedBox:IsVisible(),'M2: back in Mine the own build is listed and the box is hidden')
end)

C.finish('(Mine ignores the DPS-records requirement; synthetic harness, native NOT RUN)')
