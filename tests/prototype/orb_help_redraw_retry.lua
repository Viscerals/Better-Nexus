-- Nexus: tests/prototype/orb_help_redraw_retry.lua
-- Help said an unanswered Orb request is never repeated (independent
-- first-use review, rank 1). The runtime may send one further redraw: the
-- same published offer, cards and Orb count, no needed pick, no competing
-- action, after the 20-second no-answer point (core/OrbRuntime.lua
-- retryRedraw, ANSWER_GIVEUP; CONTRACTS.md "one retry of an overdue
-- redraw"), and that can spend another Orb. Spends and picks are not sent
-- again (orb_auto_start_stop case 4; the retry itself is case 32).
--
-- TRACE at d6792bde. help.body.orbs_run_steps_5 (Help / Reference > Orbs,
-- ui/Help.lua PAGE_BLOCKS.orbs) and orb.status.run_until_goal (the Orb
-- window's line before Start, ui/OrbPanel.lua) said "waited on and never
-- repeated" / "not repeated" in English and in each of the six packs.
--
-- SETUP: real TOC boots over the synthetic harness, one per language, the
-- language set in the saved settings before the boot; Help opened on its
-- Orbs page and the Orb window opened through their own entries.
-- EXPECT (fails at d6792bde): in each of the seven languages the composed
-- Orbs page and the Orb window's line say the session pack's (or English)
-- words: an unanswered request is not sent again, except one redraw after
-- 20 seconds, sent once more, which can spend another Orb; neither says the
-- request is never repeated.
-- GUARD: the separate paragraph about an Orb record left from before a
-- reload still says Nexus never retries or refunds it (it is history, not
-- the live run); English shows the English base.
-- Synthetic; no game client. The six translations are draft wording,
-- checked by model only.
local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

local realPrint=print
local function Boot(language)
 Nexus=nil;NexusDB=nil;WishlistRenderer=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 NexusHelpWindow=nil;NexusOrbPanel=nil
 print=realPrint
 local H=dofile('tests/prototype/harness.lua')
 if language then NexusDB={settings={uiLanguage=language}} end
 H.Boot()
 print=function() end
 Nexus.Panel.Show();H.Advance(1)
 return H
end

-- Each language's word for the redraw, its words for "once" and for the
-- possible extra Orb (one of each must be in both texts), and the old
-- claim's words.
local WORDS={
 enUS={redraw='redraw',once={'once more'},cost={'can spend another Orb'},old={'never repeated','not repeated'}},
 frFR={redraw='nouveau tirage',once={'une fois'},cost={'peut dépenser un Orb','coûter un Orb'},old={'jamais répétée','pas répétée'}},
 deDE={redraw='Neuziehen',once={'noch einmal'},cost={'Orb kosten'},old={'nie wiederholt','nicht wiederholt'}},
 esES={redraw='renovación',once={'una vez más','otra vez'},cost={'gastar otro Orb'},old={'nunca se repite','no se repite'}},
 plPL={redraw='przelosowanie',once={'jeszcze raz','raz jeszcze'},cost={'zużyć'},old={'nigdy się go nie powtarza','nie jest powtarzane'}},
 ptBR={redraw='novo sorteio',once={'mais uma vez'},cost={'gastar outro Orb'},old={'nunca repetido','não repetido'}},
 ruRU={redraw='пересдач',once={'ещё раз','одна пересдача'},cost={'может потратить ещё один Orb','может стоить Orb'},old={'никогда не повторяется','не повторяется'}},
}
local function Holds(text,words)
 for _,word in ipairs(words) do if text:find(word,1,true) then return word end end
end
-- The page's complete text: a topic opens as its short article, and the
-- player's Show details click shows the rest in place.
local function Document()
 local w=NexusHelpWindow
 if not w.detailsOpen then w.details:Click() end
 local out={}
 for _,part in ipairs(w.parts) do out[#out+1]=part:GetText() or '' end
 return table.concat(out,'\n')
end
local function Texts(root)
 local out,seen={},{}
 local function Walk(w)
  if seen[w] then return end;seen[w]=true
  if w.kind=='FontString' and (w:GetText() or '')~='' then out[#out+1]=w:GetText() end
  for _,r in ipairs(w.regions or {}) do Walk(r) end
  for _,c in ipairs(w.children or {}) do Walk(c) end
 end
 Walk(root)
 return table.concat(out,'\n')
end

for _,language in ipairs({'enUS','frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 local H=Boot(language~='enUS' and language or nil)
 local Loc=Nexus.Localization
 local english=Nexus.LocalizationEnglish
 local pack=language~='enUS' and Nexus.LocalizationPacks[language].entries or nil
 local words=WORDS[language]
 check(language=='enUS' or Loc.ActiveLanguage()==language,language..': fixture: the session language',Loc.ActiveLanguage())
 for _,key in ipairs({'help.body.orbs_run_steps_5','orb.status.run_until_goal'}) do
  local text,source=Loc.Text(key)
  if pack then
   check(source=='candidate' and text==pack[key],language..': '..key..' is the pack\'s own entry',source)
  else
   check(source=='base' and text==english[key],'enUS: '..key..' is the English base',source)
  end
  -- The 20 seconds are Help's detail (owner decision after the first-player
  -- reading audit): the Orb window's line keeps that one unanswered redraw
  -- may be sent again and can spend another Orb, without the timing.
  check(type(text)=='string' and text:find(words.redraw,1,true)~=nil
   and (text:find('20',1,true)~=nil)==(key=='help.body.orbs_run_steps_5'),
   language..': '..key..' names the one redraw sent again'..(key=='help.body.orbs_run_steps_5' and ' after 20 seconds' or ', the timing left to Help'),text)
  check(type(text)=='string' and Holds(text,words.once)~=nil and Holds(text,words.cost)~=nil,
   language..': '..key..' says the redraw is sent once more and can spend another Orb',text)
  check(type(text)=='string' and not Holds(text,words.old),language..': '..key..' no longer says a request is never repeated',
   type(text)=='string' and Holds(text,words.old))
 end
 -- The Help window's Orbs page, as the player opens it.
 Nexus.Help.Show('orbs')
 local page=Document()
 local step=Loc.Text('help.body.orbs_run_steps_5')
 check(NexusHelpWindow:IsShown() and page:find(step,1,true)~=nil,language..': the Orbs page shows the redraw step')
 local history=Loc.Text('help.body.orbs_unresolved_2')
 check(page:find(history,1,true)~=nil,language..': the Orbs page still shows the pre-reload record paragraph')
 if pack then
  check(history==pack['help.body.orbs_unresolved_2'],language..': the pre-reload record paragraph is the pack\'s, unchanged')
 else
  check(history:find('never retries or refunds it',1,true)~=nil,'enUS: the pre-reload record is still never retried')
 end
 Nexus.Help.Hide()
 -- The Orb window, as the player opens it: the line shown before Start.
 Nexus.OrbPanel.Show();H.Advance(.3)
 local line=Loc.Text('orb.status.run_until_goal')
 check(NexusOrbPanel and NexusOrbPanel:IsShown() and Texts(NexusOrbPanel):find(line,1,true)~=nil,
  language..': the Orb window shows the run line with the redraw exception',line)
 NexusOrbPanel:Hide()
end

if #failures>0 then
 for _,failure in ipairs(failures) do realPrint('FAIL '..failure) end
 error('orb_help_redraw_retry: '..#failures..' failure(s)')
end
realPrint('orb_help_redraw_retry: ok')
