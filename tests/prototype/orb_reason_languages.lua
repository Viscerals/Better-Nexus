-- The reasons of the Start/Stop Orb automation in every language (9127: the
-- Orb window's status box showed the run's reason in English in every
-- session, and the strip, the mini panel and the "Start:" line showed the
-- Start/Stop engine's own sentences in English because the Orb book had no
-- entry for them).
--
-- EXPECT: in each of the six languages the Orb window's status box, the
--   main-panel Orb strip, the mini panel's reason (its whole text) and the
--   "Start:" line and notice show the session pack's own entry for the
--   reason's key, never the English sentence; a reason the Orb book already
--   knew is said in the session's language on the status box too.
-- GUARD: an English session shows every one of those texts byte for byte as
--   before (restated here, never read from the code under test); with the
--   seam answering only the English base for a key the whole English
--   sentence is shown; a candidate the seam answers is shown on every one of
--   those surfaces; the engine's own reason (OrbAuto.Status().reason and
--   CanStart's reason) stays the English it was in every language.
-- Each sentence is driven by its real trigger on the fake game services of
-- orbs_support.lua. The fallback sentences no harness route reaches (listed
-- under UNREACHED) are checked at the display function only.
-- Synthetic; no game client: wording quality, fit, wrapping and glyphs in the
-- 3.3.5a client are native and human evidence this does not give.
local failures={}
local checks=0
local function check(ok,what,detail)
 checks=checks+1
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local OFFER_HIT={{spellId=410004,quality=3},{spellId=410002,quality=2},{spellId=410005,quality=0}}
local OFFER_MISS={{spellId=410004,quality=3},{spellId=410005,quality=0},{spellId=410006,quality=3}}
local function World(language,opts)
 opts=opts or {}
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 if NexusOrbAuto then NexusOrbAuto:SetScript('OnUpdate',nil);NexusOrbAuto:SetScript('OnEvent',nil);NexusOrbAuto:Hide() end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil;NexusPanel=nil;NexusOrbPanel=nil
 NexusOrbMini=nil;NexusOrbContinue=nil;NexusOrbRunLog=nil;NexusOrbHistoryCopy=nil
 if language then NexusDB={settings={uiLanguage=language}} end
 local H=dofile('tests/prototype/orbs_support.lua')
 local O=H.O
 local orb=ProjectEbonhold.OrbService
 O.redraws=0;O.canRedraw=true
 orb.CanRerollOffer=function() return O.canRedraw and O.charges>0 end
 orb.RerollOffer=function()
  O.redraws=O.redraws+1;H.actions[#H.actions+1]={'orb-redraw'}
  if O.redrawThrows then error('synthetic redraw failure') end
  return true
 end
 if opts.updated then ProjectEbonhold.PerkService.WantsMoreOfEcho=function() return false end end
 if not opts.noPlan then H.OrbPlan(opts.plan or {{spellId=410002,quality=2,stacks=1}}) end
 local ui={}
 ui.f=Nexus.OrbPanel.Show();H.Advance(.3)
 Nexus.Panel.Show();H.Advance(.3)
 ui.strip=NexusPanel._orbControls
 ui.mini=Nexus.OrbPanel.ShowMini();H.Advance(.3)
 return H,Nexus.OrbAuto,H.A,O,ui
end
local function Offer(H,O,cards) O.offer=true;H.Board(cards) end
local function Taken(H,O,id,q)
 local out=H.Clone(H.granted)
 if O.source then
  for _,es in pairs(out) do for i=#es,1,-1 do if es[i].spellId==O.source then table.remove(es,i);O.source=nil;break end end end
 end
 out[H.names[id]]=out[H.names[id]] or {};table.insert(out[H.names[id]],{spellId=id,quality=q})
 H.granted=out;H.perks.pendingSelectSpellId=nil;H.perks.currentChoice=nil;O.offer=false
 H.Notify();H.A.Poll()
end
local function Pass(H,s) H.Advance(s or .5) end
-- Every surface redrawn without game time passing (a reason shown only until
-- the next 0.2 s pass stays the one under test).
local function Redraw(ui)
 Nexus.OrbPanel.Refresh()
 if ui.strip and ui.strip.refresh then ui.strip.refresh() end
 if Nexus.OrbPanel.ShowMini then ui.mini=Nexus.OrbPanel.ShowMini() end
end
local function Shown(w)
 if not w or (w.IsShown and not w:IsShown()) then return nil end
 return w:GetText()
end
-- A box's whole text: its hover text when the box cut it, else the box.
local function Whole(w)
 if not w or (w.IsShown and not w:IsShown()) then return nil end
 return rawget(w,'_nexusFullText') or w:GetText()
end

-- The cases: key, the English shown before (restated), the surfaces that show
-- it (s status box, t strip, m mini reason, w "Start:" line, n notice) and
-- the real trigger. known = an entry the Orb book already had (orb-01).
local CASES={}
local function case(key,english,on,opts,fn,known)
 CASES[#CASES+1]={key=key,english=english,on=on,opts=opts,fn=fn,known=known}
end
case('orb.status.run_all_complete','All selected targets are complete.','s',nil,function(H,M,A,O,ui)
 Offer(H,O,OFFER_HIT);ui.f.start:Click();Pass(H);Taken(H,O,410002,2);Pass(H) end,true)
case('orb.runtime.auto_free_pick_not_listed','The game accepted an Echo picked from a free draw, but its list does not show that copy. The run ended without spending more Orbs on it; Start can search for it again.','s',nil,function(H,M,A,O,ui)
 H.Board(OFFER_HIT);ui.f.start:Click();Pass(H)
 H.perks.pendingSelectSpellId=nil;H.perks.currentChoice=nil;ProjectEbonhold.EchoJournal.NotifyNewEcho()
 H.granted=H.Clone(H.granted);H.Notify();A.Poll();Pass(H,13) end)
case('orb.adapter.spend_refused','The game refused the Orb spend.','s',nil,function(H,M,A,O,ui)
 O.mode='refuse';ui.f.start:Click() end,true)
case('orb.runtime.auto_wait_offer','Waiting for the Orb offer.','stm',nil,function(H,M,A,O,ui)
 ui.f.start:Click();Pass(H,3) end)
case('orb.runtime.auto_wait_redrawn_offer','Waiting for the redrawn Orb offer.','stm',nil,function(H,M,A,O,ui)
 Offer(H,O,OFFER_MISS);ui.f.start:Click();Pass(H,3) end)
case('orb.runtime.auto_wait_chosen_echo','Waiting for the chosen Echo.','stm',nil,function(H,M,A,O,ui)
 Offer(H,O,OFFER_HIT);ui.f.start:Click();Pass(H,3) end)
case('orb.runtime.auto_no_answer','Nexus did not see an answer to the earlier Orb request. Nothing is repeated; Stop ends automation.','stm',nil,function(H,M,A,O,ui)
 ui.f.start:Click();Pass(H,25) end)
case('orb.runtime.auto_stopped','Stopped. No further Orb action will be sent.','s',nil,function(H,M,A,O,ui)
 ui.f.start:Click();Pass(H);ui.f.stop:Click();Pass(H) end)
case('orb.runtime.auto_orb_spent','One Orb spent; waiting for its offer.','st',nil,function(H,M,A,O,ui)
 ui.f.start:Click() end)
case('orb.runtime.auto_offer_redrawn','Orb offer redrawn; waiting for the new offer.','st',nil,function(H,M,A,O,ui)
 Offer(H,O,OFFER_MISS);ui.f.start:Click() end)
case('orb.runtime.auto_echo_chosen','Needed Echo chosen; waiting for the result.','st',nil,function(H,M,A,O,ui)
 Offer(H,O,OFFER_HIT);ui.f.start:Click() end)
case('orb.runtime.auto_paused_resume_first','Nexus is paused for this session. Resume Nexus first.','w',nil,function(H,M,A,O,ui)
 Nexus.SessionPause.Pause();Pass(H) end)
case('orb.runtime.auto_paused_resume_first','Nexus is paused for this session. Resume Nexus first.','n',nil,function(H,M,A,O,ui)
 -- Paused after the window's last refresh: Start's own refusal is the notice.
 Nexus.SessionPause.Pause();local click=ui.f.start:GetScript('OnClick');click(ui.f.start) end)
-- The notice is written at the click, not at a refresh: said again by a click.
CASES[#CASES].again=function(ui) local click=ui.f.start:GetScript('OnClick');click(ui.f.start) end
case('orb.runtime.auto_paused_no_action','Nexus is paused for this session. No Orb action is sent.','stm',nil,function(H,M,A,O,ui)
 ui.f.start:Click();Pass(H);Nexus.SessionPause.Pause();Pass(H,1) end)
case('orb.runtime.auto_wait_after_loading','Waiting after loading.','stm',nil,function(H,M,A,O,ui)
 ui.f.start:Click();Pass(H);H.Fire('PLAYER_LEAVING_WORLD');H.Fire('PLAYER_ENTERING_WORLD');Pass(H,.5) end)
case('orb.runtime.auto_choice_left_to_you','An Echo choice is open. Nexus leaves it to you and spends no Orb while it is open.','stm',nil,function(H,M,A,O,ui)
 ui.f.start:Click();Pass(H);H.Board(OFFER_MISS);A.Poll();Pass(H,1) end)
case('orb.runtime.auto_wait_pending_action',"Waiting for the game's pending action.",'stm',nil,function(H,M,A,O,ui)
 ui.f.start:Click();Pass(H);H.Board(OFFER_MISS);A.Poll();Pass(H,1)
 H.perks.pendingSelectSpellId=410005;H.Notify();A.Poll();Pass(H,1) end)
case('orb.runtime.auto_loadout_changed','The active loadout changed. Orb automation ended.','s',nil,function(H,M,A,O,ui)
 H.perks.serverBuildSlots={[1]={name='One',verified=true,echoes={{spellId=410001,quality=1,stacks=1}}},
  [2]={name='Two',verified=true,echoes={{spellId=410003,quality=0,stacks=1}}}}
 H.perks.serverActiveSlot=1;H.Notify();A.Poll()
 assert(A.SetLoadoutWishlistIdentity(1,'First',{{spellId=410002,quality=2,stacks=1}}))
 assert(A.SetLoadoutWishlistIdentity(2,'Second',{{spellId=410002,quality=2,stacks=1}}))
 Offer(H,O,OFFER_MISS);ui.f.start:Click();Pass(H)
 H.perks.serverActiveSlot=2;Offer(H,O,OFFER_HIT);Pass(H) end)
case('orb.runtime.auto_pick_refused_offer','The game did not take the chosen Echo. The offer is left to you.','s',nil,function(H,M,A,O,ui)
 Offer(H,O,OFFER_HIT);ui.f.start:Click();Pass(H);H.perks.pendingSelectSpellId=nil;Pass(H,1) end)
case('orb.runtime.auto_pick_refused_choice','The game did not take the chosen Echo. The Echo choice is left to you.','s',nil,function(H,M,A,O,ui)
 H.Board(OFFER_HIT);A.Poll();Pass(H);Redraw(ui);ui.f.start:Click();Pass(H,1)
 H.perks.pendingSelectSpellId=nil;Pass(H,1) end)
case('orb.runtime.auto_no_orbs_to_redraw','No Orbs left to redraw. The Orb offer is left to you.','s',nil,function(H,M,A,O,ui)
 Offer(H,O,OFFER_MISS);O.charges=0;ui.f.start:Click();Pass(H) end)
case('orb.runtime.auto_no_redraw_on_client','This game client offers no Orb redraw. The Orb offer is left to you.','s',nil,function(H,M,A,O,ui)
 ProjectEbonhold.OrbService.RerollOffer=nil;Offer(H,O,OFFER_MISS);ui.f.start:Click();Pass(H) end)
case('orb.runtime.auto_redraw_not_allowed','The game does not allow an Orb redraw now. The Orb offer is left to you.','s',nil,function(H,M,A,O,ui)
 O.canRedraw=false;Offer(H,O,OFFER_MISS);ui.f.start:Click();Pass(H) end)
case('orb.adapter.choice_memory_card','The Orb offer shows a memory card. Nexus leaves that choice to you; no choice was sent.','stm',{updated=true},function(H,M,A,O,ui)
 local memory=H.Clone(OFFER_HIT);memory[1].isGuaranteed=true;Offer(H,O,memory);ui.f.start:Click();Pass(H) end)
case('orb.adapter.client_spec_draw',"The game's Echo choice data reports a specialization draw, which is not an Orb choice. No Orb or choice was sent. Use the game's own Orb and choice windows.",'stm',{updated=true},function(H,M,A,O,ui)
 H.perks.currentSpecDraw={};Offer(H,O,OFFER_HIT);ui.f.start:Click();Pass(H) end)
case('orb.adapter.redraw_call_failed','The redraw call failed; its outcome is unknown. No repeat will be sent.','st',nil,function(H,M,A,O,ui)
 O.redrawThrows=true;Offer(H,O,OFFER_MISS);ui.f.start:Click() end)
-- The assigned Saved Build's Wishlist holds only an Echo this client's
-- catalog does not list (499999 is never added): the adapter reads no
-- resolved Wishlist and gives no note of its own (core/GameAdapter.lua
-- ReadAssignedWishlist), so Start's own reason is the engine's sentence.
local function UnresolvedWishlist(H,A)
 H.perks.serverBuildSlots={[1]={name='One',verified=true,echoes={{spellId=499999,quality=2,stacks=1}}}}
 H.perks.serverActiveSlot=1;H.Notify();A.Poll()
 assert(A.SetLoadoutWishlistIdentity(1,'First',{{spellId=499999,quality=2,stacks=1}}))
end
case('orb.runtime.auto_assign_wishlist_first','Assign a resolved Wishlist to the active loadout first.','w',nil,function(H,M,A,O,ui)
 UnresolvedWishlist(H,A);Pass(H) end)
case('orb.runtime.auto_assign_wishlist_first','Assign a resolved Wishlist to the active loadout first.','n',nil,function(H,M,A,O,ui)
 UnresolvedWishlist(H,A);Pass(H);local click=ui.f.start:GetScript('OnClick');click(ui.f.start) end)
-- The notice is written at the click, not at a refresh: said again by a click.
CASES[#CASES].again=function(ui) local click=ui.f.start:GetScript('OnClick');click(ui.f.start) end

-- Fallback sentences of the same book that no product route reaches: the
-- display function only (the engine's literal is checked in its source).
-- Checked against 3bf56fb9 (2026-12-02); none is reachable without replacing
-- Nexus code:
-- * auto_unavailable: Nexus.GameAdapter.Orbs is set when the adapter loads,
--   so OrbAuto's B() is never nil once booted;
-- * auto_ownership_lost: RunRebind fails only for a token other than the
--   run's own, and nothing replaces the owner while a run holds it;
-- * auto_state_unreadable: every nil return of the adapter's Read carries
--   its own reason;
-- * auto_request_refused, _refused_unsent and _unknown: every failed Spend,
--   Select and Redraw gives its own reason, so the 'why or ...' fallback
--   never shows;
-- * client_unreadable, choice_not_three_cards and spend_choice_open: the
--   adapter's Read of the same game data refuses first with its own text,
--   or agrees with the admission's raw read (the game's
--   PerkService.GetCurrentChoice returns its plain Perks.currentChoice
--   field), so only a host shape the real client never has would show them;
-- * redraw_state_check_failed: shown only if the redraw's validation throws
--   after Pump's own read of the same moment succeeded, which needs a game
--   global (IsAddOnLoaded) that throws only some of the time; the real one
--   does not throw.
local UNREACHED={
 {'orb.runtime.auto_unavailable','Orb mode is unavailable.'},
 {'orb.runtime.auto_ownership_lost','Orb ownership was lost.'},
 {'orb.runtime.auto_request_refused','The game refused the Orb request.'},
 {'orb.runtime.auto_request_refused_unsent','The game refused the Orb request. Nothing was sent.'},
 {'orb.runtime.auto_request_unknown','The last Orb request has an unknown outcome. Nothing is repeated.'},
 {'orb.runtime.auto_state_unreadable','The current Orb state cannot be read.'},
 {'orb.adapter.choice_not_three_cards','The Orb offer is not a complete three-card choice. No choice was sent.'},
 {'orb.adapter.spend_choice_open','An Echo choice is open. No Orb was spent.'},
 {'orb.adapter.client_unreadable',"The game's Echo choice state cannot be read. No Orb or choice was sent."},
 {'orb.adapter.redraw_state_check_failed','The Orb state check failed. No redraw was sent.'},
}
-- The two sentences the engine builds: the adapter's redraw refusal, one
-- space, then the engine's own closing sentence.
local BUILT={
 ['orb.runtime.auto_no_redraw_on_client']={'"This game client offers no Orb redraw."','reason.." The Orb offer is left to you."'},
 ['orb.runtime.auto_redraw_not_allowed']={'"The game does not allow an Orb redraw now."','reason.." The Orb offer is left to you."'},
}
local START_LABEL={key='orb.label.start_reason',english='Start:'}

-- What each surface of the case shows now, by surface letter.
local function Read(c,ui)
 local out={}
 if c.on:find('s',1,true) then out.s=Shown(ui.f.status) end
 if c.on:find('t',1,true) then out.t=ui.strip and Shown(ui.strip) and Shown(ui.strip.summary) or nil end
 if c.on:find('m',1,true) then out.m=Whole(ui.mini and ui.mini.reason) end
 if c.on:find('w',1,true) then out.w=Whole(ui.f.startWhy) end
 if c.on:find('n',1,true) then out.n=Shown(ui.f.notice) end
 return out
end
local NAME={s='status box',t='strip',m='mini reason',w='Start line',n='notice'}
-- Every surface of the case shows `sentence` (the Start line after `label`).
local function Expect(tag,c,ui,sentence,label)
 local got=Read(c,ui)
 for letter in c.on:gmatch('.') do
  local want=sentence
  if letter=='w' and want~=nil then want=label..' '..sentence end
  check(want~=nil and got[letter]==want,tag..NAME[letter],tostring(got[letter])..' ~= '..tostring(want))
 end
end

local source={}
for _,path in ipairs({'core/OrbRuntime.lua','core/OrbAdapter.lua'}) do
 local f=assert(io.open(path,'rb'));source[#source+1]=f:read('*a');f:close()
end
source=table.concat(source,'\n')

for _,language in ipairs({false,'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 local name=language or 'enUS'
 for index,c in ipairs(CASES) do
  local tag=name..' '..c.key..' #'..index..': '
  local ok,err=pcall(function()
   local H,M,A,O,ui=World(language,c.opts)
   local Loc=Nexus.Localization
   check(Loc.ActiveLanguage()==name,tag..'the session language',Loc.ActiveLanguage())
   local pack=language and Nexus.LocalizationPacks[language].entries or nil
   c.fn(H,M,A,O,ui)
   Redraw(ui)
   -- (d) the engine's own reason stays the English it was.
   local raw
   if c.on=='w' then raw=select(2,M.CanStart()) elseif c.on~='n' then raw=M.Status().reason end
   if c.on~='n' then check(raw==c.english,tag..'the engine keeps its English reason',raw) end
   if not language then
    -- (a) English: the exact former bytes.
    Expect(tag..'English ',c,ui,c.english,START_LABEL.english)
   else
    -- (b) the session pack's own entry, never the English.
    local entry,label=pack[c.key],pack[START_LABEL.key]
    check(type(entry)=='string' and entry~='' and entry~=c.english,tag..'the pack has its own entry',entry)
    check(type(label)=='string',tag..'the pack has the Start label',label)
    Expect(tag..'pack entry on the ',c,ui,type(entry)=='string' and entry~=c.english and entry or nil,tostring(label))
   end
   -- (c) the seam answering only the English base: the whole English.
   -- (e) the seam answering a candidate: that candidate on every surface.
   local text=Loc.Text
   local shownLabel=language and (text(START_LABEL.key)) or START_LABEL.english
   Loc.Text=function(key,p) if key==c.key then return text(key,{}) end return text(key,p) end
   if c.again then c.again(ui) end
   Redraw(ui)
   Expect(tag..'English base only, ',c,ui,c.english,shownLabel)
   local candidate='ZZ '..c.key..' ZZ'
   Loc.Text=function(key,p) if key==c.key then return candidate,'candidate',nil end return text(key,p) end
   if c.again then c.again(ui) end
   Redraw(ui)
   Expect(tag..'a candidate is shown on the ',c,ui,candidate,shownLabel)
   Loc.Text=text
   if c.again then c.again(ui) end
   Redraw(ui)
   if c.on~='n' and c.on~='w' then check(M.Status().reason==c.english,tag..'showing changes no reason',M.Status().reason) end
  end)
  check(ok,tag..'the scenario runs',err)
 end
 -- The unreached fallbacks, and every case sentence, at the display function.
 local ok,err=pcall(function()
  World(language)
  local Loc=Nexus.Localization
  local pack=language and Nexus.LocalizationPacks[language].entries or nil
  local list={}
  for _,row in ipairs(UNREACHED) do list[#list+1]={key=row[1],english=row[2]} end
  for _,c in ipairs(CASES) do list[#list+1]=c end
  for _,row in ipairs(list) do
   local tag=name..' '..row.key..' (display function): '
   for _,part in ipairs(BUILT[row.key] or {'"'..row.english..'"'}) do
    check(source:find(part,1,true)~=nil,tag..'the sentence is still what the engine writes',part)
   end
   local shown=Nexus.OrbPanel.Phrase(row.english)
   if not language then
    check(shown==row.english,tag..'English bytes',shown)
   else
    local entry=pack[row.key]
    check(type(entry)=='string' and entry~=row.english and shown==entry,tag..'the pack entry',tostring(shown)..' ~= '..tostring(entry))
   end
   local text=Loc.Text
   Loc.Text=function(key,p) if key==row.key then return text(key,{}) end return text(key,p) end
   check(Nexus.OrbPanel.Phrase(row.english)==row.english,tag..'English base only')
   Loc.Text=function(key,p) if key==row.key then return 'ZZ '..key,'candidate',nil end return text(key,p) end
   local candidate,knownNow=Nexus.OrbPanel.Phrase(row.english)
   check(candidate=='ZZ '..row.key and knownNow==true,tag..'a candidate is shown',candidate)
   Loc.Text=text
  end
  -- Absent seam: the raw English, as before.
  local seam=Nexus.Localization
  Nexus.Localization=nil
  for _,row in ipairs(list) do
   check(Nexus.OrbPanel.Phrase(row.english)==row.english,name..' '..row.key..': absent seam shows the English')
  end
  Nexus.Localization=seam
 end)
 check(ok,name..' display function section runs',err)
end


-- Saved Build without a Wishlist (reproduced in live test.9904).
do
 local key='automation.status.loadout_unassigned'
 local raw='Loadout 2 has no wishlist association. Set it in the Echo Journal.'
 for _,lang in ipairs({'enUS','frFR','deDE','esES','plPL','ptBR','ruRU'}) do
  local H,M,A,O,ui=World(lang,{noPlan=true})
  H.perks.serverBuildSlots={[2]={name='QA saved build',verified=true,echoes={{spellId=410001,quality=1,stacks=1}}}}
  H.perks.serverActiveSlot=2;H.Notify();A.Poll()
  local L=Nexus.Localization
  local can,why=M.CanStart()
  check(can==false and why==raw,lang..': exact adapter reason still refuses Start',why)
  Nexus.OrbPanel.Refresh();H.Advance(.3)
  local translated,source=L.Format(key,{slot=L.Count(2)})
  local label=L.Text('orb.label.start_reason')
  check(source==(lang=='enUS' and 'base' or 'candidate'),lang..': real catalogue entry exists',source)
  check(Whole(ui.f.startWhy)==label..' '..translated,lang..': the visible Start reason is translated',Whole(ui.f.startWhy))
  check(not ui.f.start:IsEnabled() and H.Count('orb-spend')==0 and H.Count('orb-redraw')==0
   and H.Count('take')==0,lang..': disabled Start, no Orb or Echo action')
 end
end


-- Empty Saved Build #1 (live test.9905 with ElvUI, Russian and Polish): the
-- adapter's empty-build reason under a disabled Start is shown in the
-- session's language; the populated case above is unchanged.
do
 local key='automation.status.loadout_empty'
 local raw='Loadout 1 is empty. A Wishlist can be assigned once it holds Echoes.'
 for _,lang in ipairs({'enUS','frFR','deDE','esES','plPL','ptBR','ruRU'}) do
  local H,M,A,O,ui=World(lang,{noPlan=true})
  H.perks.serverBuildSlots={[1]={name='Loadout 1',verified=true,echoes={}}}
  H.perks.serverActiveSlot=1;H.Notify();A.Poll()
  local L=Nexus.Localization
  local can,why=M.CanStart()
  check(can==false and why==raw,lang..': empty build: exact adapter reason still refuses Start',why)
  check(A.WishlistNote()==raw,lang..': empty build: the adapter note is the English source',A.WishlistNote())
  Nexus.OrbPanel.Refresh();H.Advance(.3)
  local translated,source=L.Format(key,{slot=L.Count(1)})
  local label=L.Text('orb.label.start_reason')
  check(source==(lang=='enUS' and 'base' or 'candidate'),lang..': empty build: real catalogue entry exists',source)
  check(Whole(ui.f.startWhy)==label..' '..translated,lang..': empty build: the visible Start reason is translated',Whole(ui.f.startWhy))
  check(lang=='enUS' or not Whole(ui.f.startWhy):find(raw,1,true),lang..': empty build: no English sentence left',Whole(ui.f.startWhy))
  check(not ui.f.start:IsEnabled() and H.Count('orb-spend')==0 and H.Count('orb-redraw')==0
   and H.Count('take')==0,lang..': empty build: disabled Start, no Orb or Echo action')
 end
 -- Absent seam: the raw English, as before.
 local seam=Nexus.Localization
 Nexus.Localization=nil
 check(Nexus.OrbPanel.Phrase(raw)==raw,'empty build: absent seam shows the English')
 Nexus.Localization=seam
end

if #failures>0 then
 for _,f in ipairs(failures) do print('FAIL '..f) end
 print('orb_reason_languages: '..#failures..' failure(s) of '..checks..' checks')
 os.exit(1)
end
print('orb_reason_languages: '..checks..' checks OK')
