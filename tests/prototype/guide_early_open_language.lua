-- The setup guide opened before the saved language is ready shows that
-- language once it is. Native finding (Russian selected, /nexus guide typed
-- while start-up validation was still running): the coach was built in
-- English, then showed mixed English and Russian, and stayed mixed after
-- start-up finished and after reopening through Reference and /nexus guide.
-- Cause: the guide keeps the shown text of each word it has drawn, and
-- dropped those only when the localization table itself was replaced, not
-- when its active language was set later in the same session.
-- EXPECT (fails before the fix): after an early open, every text of the guide
-- at each step equals the text of a session where the guide was first opened
-- after start-up, and none of the early English words remains.
-- GUARD: the early open itself is in English (the language is not ready yet)
-- and writes or sends nothing; an English session is unchanged.
-- Real TOC boot in stages (format5_support), real slash command and coach.
local F=dofile('tests/prototype/format5_support.lua')
local V=dofile('tests/prototype/view_regression_support.lua')
local C=V.Checker('guide_early_open_language')
local function Texts()
 local out,seen={},{}
 local function vis(r) local v=r.shown;local p=r.parent;while v and p do v=p.shown;p=p.parent end;return v end
 local function walk(f)
  if not f or seen[f] then return end;seen[f]=true
  for _,r in ipairs(f.regions or {}) do
   if r.kind=='FontString' and r.text and r.text~='' and vis(r) then out[#out+1]=V.Plain(tostring(r.text)) end
  end
  for _,c in ipairs(f.children or {}) do
   if c.kind=='Button' and vis(c) and c.GetText and (c:GetText() or '')~='' then out[#out+1]=V.Plain(tostring(c:GetText())) end
   walk(c)
  end
 end
 walk(_G.NexusGuidedSetup)
 table.sort(out)
 return out
end
-- The guide's texts at each of its first steps, opened through /nexus guide.
local function Walk(H)
 local steps={}
 local G=Nexus.GuidedSetup
 G.Replay()
 SlashCmdList.NEXUS('guide');H.Advance(.2,.05)
 steps[#steps+1]=Texts()
 G.SetPath('new');G.Next();Nexus.GuidedSetupUI.Show();H.Advance(.2,.05)
 steps[#steps+1]=Texts()
 G.GoTo('manual');Nexus.GuidedSetupUI.Show();H.Advance(.2,.05)
 steps[#steps+1]=Texts()
 G.GoTo('summary');Nexus.GuidedSetupUI.Show();H.Advance(.2,.05)
 steps[#steps+1]=Texts()
 return steps
end
local function Database(language)
 return F.Database({mutate=function(db) db.settings=db.settings or {};db.settings.uiLanguage=language end})
end
local function Session(language,early)
 _G.NexusGuidedSetup=nil;_G.NexusHelpWindow=nil;_G.NexusQuickStart=nil
 local earlyTexts,earlyLanguage,sent
 local H=F.Boot(Database(language),nil,early and function(h)
  sent=#h.sent
  SlashCmdList.NEXUS('guide')
  earlyLanguage=Nexus.Localization.ActiveLanguage()
  earlyTexts=_G.NexusGuidedSetup and Texts() or {}
  sent=#h.sent-sent
 end or nil)
 for _=1,200 do H.Advance(.05,.05) end
 -- A guide opened early is still open: what it shows by itself, untouched.
 local stillOpen=early and _G.NexusGuidedSetup and _G.NexusGuidedSetup:IsShown() and Texts() or nil
 return H,Walk(H),earlyTexts,earlyLanguage,sent,stillOpen
end
local function Join(t) return table.concat(t,' || ') end

for _,language in ipairs({'ruRU','deDE'}) do
 C.scenario(language..': the guide opened during start-up shows the saved language afterwards',function()
  local _,late=Session(language,false)
  C.setup(Nexus.Localization.ActiveLanguage()==language,language..': fixture: the session language is the saved one')
  local H,after,early,earlyLanguage,sent,stillOpen=Session(language,true)
  C.setup(Nexus.Localization.ActiveLanguage()==language,language..': fixture: the saved language is active after start-up')
  print('OBSERVED',language..' early open: language='..tostring(earlyLanguage)..' texts='..#early..' first=['..tostring(early[1])..']')
  C.setup(#early>0,language..': fixture: the guide opened before start-up finished',#early)
  C.guard(sent==0,language..': the early open sends nothing',sent)
  local differing,leftover=0,{}
  local english={}
  for _,t in ipairs(early) do english[t]=true end
  for i=1,#late do
   if Join(after[i])~=Join(late[i]) then differing=differing+1 end
   local lateSet={}
   for _,t in ipairs(late[i]) do lateSet[t]=true end
   for _,t in ipairs(after[i]) do if english[t] and not lateSet[t] then leftover[#leftover+1]=t end end
  end
  print('OBSERVED',language..' steps differing from a late-opened session: '..differing..' of '..#late..'; early English left: '..Join(leftover):sub(1,300))
  C.expect(#leftover==0,language..': no word drawn in English during start-up is still shown',Join(leftover):sub(1,300))
  C.expect(differing==0,language..': every step reads exactly as in a session where the guide opened after start-up',differing)
  -- Left open and untouched through start-up, it redraws in the saved language.
  if C.setup(stillOpen~=nil,language..': fixture: the early guide stayed open through start-up') then
   local firstStep={}
   for _,t in ipairs(late[1]) do firstStep[t]=true end
   local stale={}
   for _,t in ipairs(stillOpen) do if english[t] and not firstStep[t] then stale[#stale+1]=t end end
   C.expect(#stale==0,language..': the guide left open shows no early English word once start-up finished',Join(stale):sub(1,300))
  end
 end)
end

C.scenario('enUS: an English session is unchanged by an early open',function()
 local _,late=Session('enUS',false)
 local _,after=Session('enUS',true)
 local differing=0
 for i=1,#late do if Join(after[i])~=Join(late[i]) then differing=differing+1 end end
 C.guard(differing==0,'enUS: the guide reads the same after an early open',differing)
end)

C.finish('(guide opened before the saved language is ready; offline staged boot, native finding reproduced)')
