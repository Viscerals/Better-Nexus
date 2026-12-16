-- Build Library, the Actions menu button under the list: its label and its
-- arrow each keep their own room (report: "the actions button yellow arrow
-- covers the word").
-- Cause: a button has no label region before its first SetText, so the
-- selector style's label anchors reached nothing and the label sat centred
-- across the whole button, under the arrow.
-- EXPECT (fails on 8e8935f1, where the button has no label region of its
-- own), in English, Russian and every other shipped language, at the four
-- font models (0.75 scale, default, 16 px face, 2.0 scale):
--  A1 the label region and the arrow are inside the button and the label
--     ends before the arrow begins;
--  A2 the label region holds its text at capital width (the models measure
--     mixed-case text; capitals are taken as 1.3 times that);
--  A3 the button overlaps no other control of the Sync strip and stays
--     inside the Library;
--  A4 a click opens the same menu: Sync mode, Share Build, the saved choice;
--  A5 the Sort selector and the filter chips are as before: no label region
--     of their own is added, the Sort arrow stays, a chip shows none.
-- Real TOC boot and renderer, synthetic saved rows. Host evidence only:
-- native pixels, glyph widths and truncation NOT RUN.
local T=dofile('tests/prototype/startup_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local checks,failed=0,0
local function check(v,m)
 checks=checks+1
 if not v then failed=failed+1;print('FAIL '..tostring(m)) end
end
local CAPITAL=1.3

local function Boot(db,model)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusFontNormal=nil
 NexusCommunityBuildsFrame,NexusLeaderboardFrame,NexusSharedStartupFrame,NexusPostPopup=nil,nil,nil,nil
 NexusBuildOptionsPanel,NexusBuildSortPanel,NexusPanel=nil,nil,nil
 local H=dofile('tests/prototype/harness.lua')
 NexusDB=db
 T.Load();H.Fire('ADDON_LOADED','Nexus');H.Fire('PLAYER_ENTERING_WORLD')
 T.Until(H,function()
  local s=Nexus.StartupStatus();assert(s.state~='failed',tostring(s.reason))
  return s.state=='ready'
 end)
 H.Advance(20,.05);H.AcknowledgeOverwriteWarnings()
 G.UseFont(model)
 return H
end

local seen={}
for _,language in ipairs({'enUS','ruRU','deDE','esES','plPL','ptBR'}) do
 for _,name in ipairs({'small','default','px16','double'}) do
  local model=G.MODELS[name]
  local tag=language..' '..model.name
  local db=T.Profile(40,0)
  if language~='enUS' then db.settings.uiLanguage=language end
  local H=Boot(db,model)
  check(language=='enUS' or Nexus.Localization.ActiveLanguage()==language,tag..': fixture: the language is active')
  Nexus.CommunityBuilds.Show();H.Advance(1,.05)
  local f=NexusCommunityBuildsFrame
  local b=f._optionsBtn
  local text=b:GetText()
  check(text==Nexus.Localization.Text('library.heading.actions') and b:IsVisible(),tag..': fixture: the Actions button is shown: '..tostring(text))
  seen[language]=text
  local label=b._label
  check(label~=nil,tag..': A1 the button has a label region of its own')
  if label then
   local button,room,arrow=G.Rect(b,f),G.Rect(label,f),G.Rect(b._arrow,f)
   check(b._arrow:IsShown() and G.Inside(arrow,button,0) and room[1]>=button[1],tag..': A1 the arrow and the label start inside the button: '..G.Text(arrow)..' in '..G.Text(button))
   check(room[3]<=arrow[1],string.format('%s: A1 the label ends before the arrow (%.0f, arrow from %.0f)',tag,room[3],arrow[1]))
   local need=G.Length(text)*model.char*CAPITAL
   check(need<=room[3]-room[1]+.5,string.format('%s: A2 the label room holds "%s" in capitals (%.0f of %.0f)',tag,text,need,room[3]-room[1]))
   for other,region in pairs({details=f._detailsBtn,sync=f._syncBtn}) do
    check(G.Apart(button,G.Rect(region,f)),tag..': A3 clear of the '..other..' button')
   end
   check(button[1]>=0 and button[3]<=G.Rect(f,f)[3]+.5,tag..': A3 inside the Library: '..G.Text(button))
  end
  b:Click()
  check(f._optionsPanel:IsShown() and f._modeBtn:IsVisible() and f._postBtn:IsVisible() and f._onRequestBtn:IsVisible(),tag..': A4 the click opens Sync mode, Share Build and the saved choice')
  b:Click()
  check(f._sortToggle._label==nil and f._sortToggle._arrow:IsShown(),tag..': A5 the Sort selector is as before')
  for chip,widget in pairs(f._filterChips) do
   check(widget._label==nil and not widget._arrow:IsShown(),tag..': A5 the '..chip..' chip is as before')
  end
  H.Fire('PLAYER_LOGOUT')
 end
end
check(seen.ruRU~=seen.enUS and seen.deDE~=seen.enUS,'fixture: the Russian and German labels are their own')
assert(failed==0,failed..' of '..checks..' checks failed')
print('PASS Build Library Actions button: label and arrow keep their own room checks='..checks)
