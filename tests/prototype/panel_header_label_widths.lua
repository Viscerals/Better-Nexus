-- The panel's Options, My Builds and Change buttons are wide enough for
-- their own labels on a client that reports a text narrower until it has
-- been drawn. Native finding (first-time-player walkthrough, stock English
-- UI, test.9901-7f69f943, and an earlier Russian capture): the header showed
-- "Optio..." / "Парамет..." and "My Buil...", so the one mouse route to the
-- setup guide, Options > Setup / Welcome, was a clipped button.
-- The panel already re-lays itself once after its first Show for exactly this
-- client behaviour (M.AfterFirstShow), but the width of a control's words is
-- kept per button (M.PrimaryWidth) and an early, narrower width was kept past
-- that Show. It is now read once more after the first Show.
-- Client model: every text reads 15% narrower until the panel is shown.
-- EXPECT (fails on the parent): each button is as wide as in a session whose
-- readings were right from the start, in English, Russian and German.
-- GUARD: a client whose readings never change lays out the same as before.
-- Synthetic text widths (6 units a byte): the real faces are not measured
-- here, and whether this is the whole native cause needs the client.
-- In this byte model the Russian Options label is held at three tenths of
-- the panel in both sessions, so its Options check cannot fail; the English
-- and German Options checks and all three My Builds checks are the ones
-- that fail on the parent.
local checks=0
local function check(v,m) checks=checks+1;assert(v,m) end
local function Methods()
 local index=getmetatable(UIParent).__index
 for i=1,20 do local n,v=debug.getupvalue(index,i);if not n then break end;if n=='regionMethods' then return v end end
 error('harness region methods not found')
end
local function Session(language,early)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 if language then NexusDB={settings={uiLanguage=language}} end
 local H=dofile('tests/prototype/harness.lua')
 H.perks.serverBuildSlots={[1]={name='Loadout 1',verified=true,echoes={{spellId=200001,quality=1,stacks=1}}}}
 H.perks.serverActiveSlot=1
 local methods=Methods()
 local real=methods.GetStringWidth
 if early then
  methods.GetStringWidth=function(self)
   local w=#tostring(self.text or '')*6
   if not (NexusPanel and NexusPanel:IsShown()) then return math.floor(w*0.85) end
   return w
  end
 end
 H.Boot()
 Nexus.Panel.Show();H.Advance(2)
 for _=1,4 do if Nexus.RequestRender then pcall(Nexus.RequestRender) end;H.Advance(.5) end
 local f=NexusPanel
 local out={options=f._menuBtn:GetWidth(),optionsText=tostring(f._menuBtn:GetText()),
  builds=f._switchBtn:GetWidth(),buildsText=tostring(f._switchBtn:GetText()),panel=f:GetWidth()}
 methods.GetStringWidth=real
 return out
end
for _,language in ipairs({false,'ruRU','deDE'}) do
 local tag=(language or 'enUS')..': '
 local right=Session(language,false)
 local early=Session(language,true)
 print('OBSERVED',tag..'Options "'..early.optionsText..'" '..early.options..' (right '..right.options..'), My Builds "'..early.buildsText..'" '..early.builds..' (right '..right.builds..')')
 if not language then check(right.options>=#right.optionsText*6 and right.builds>=#right.buildsText*6,tag..'fixture: with right readings each button holds its label') end
 check(early.options==right.options,tag..'Options is as wide as with right readings ('..early.options..' / '..right.options..')')
 check(early.builds==right.builds,tag..'My Builds and Change are as wide as with right readings ('..early.builds..' / '..right.builds..')')
 check(early.panel==right.panel,tag..'the panel is as wide as with right readings')
end
print('PASS panel_header_label_widths checks='..checks)
