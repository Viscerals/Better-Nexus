-- The level-1 Echo Tome dialog in every language (reachable-English sweep of
-- 2026-11-30: the Auto-OFF question, the live progress line, the stalled and
-- the finished line and the buttons Yes / No / Hide / OK were English in
-- every session; core/AutomationRuntime.lua wrote raw literals into the
-- StaticPopup table).
--
-- EXPECT (fails until the six meanings below are catalog keys with an entry
-- in every pack; the checks are recorded failures, never a crash):
--   in each of the six languages the question, its two buttons, the progress
--   line with its three numbers, the stalled line, the finished line and the
--   one button under each are the session pack's own entries, numbers filled
--   in, and no sentence is the English one; the six meanings are catalog keys
--   of their kind whose English base is the English shown before.
-- GUARD (passes before and after the keys exist): an English session shows
--   every text byte for byte as before (restated here, never read from the
--   code under test); a dialog with a part the pack lacks, and a seam that
--   cannot answer, show the whole English dialog, text and buttons together;
--   an entry holding a percent sign reaches the dialog table doubled, as the
--   English progress line always did; the dialog's id, the number of buttons
--   and the runtime's raw status lines during the same drive are what they
--   were, in every language; injected candidate entries are shown, which is
--   the pack path itself.
-- Synthetic; no game client: the wording's fluency, the popup's width and
-- wrapping, the button fit and the glyphs of the 3.3.5a client are native and
-- human evidence this does not give. The harness popup has no text or button
-- widgets, so what is read is the dialog table the client renders from.
local S=dofile('tests/prototype/approved_tome_coverage_support.lua')
-- tests/prototype/l10n_rarity_tome_reach.lua runs this file once more in one pseudo
-- session: with L10N_PSEUDO_SESSION set ({language, entries, install}) every boot
-- below takes that session, the seven languages are not run, and the failures
-- are returned instead of ending the process.
local PSEUDO=L10N_PSEUDO_SESSION
local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ['..tostring(detail)..']') or '') end
 return ok
end

-- The English this dialog showed at dc9f972e, restated. The progress line is
-- given as the dialog table holds it for the client's format call: its
-- percent sign doubled.
local DASH='\226\128\148'
local EN={
 prompt='Your wishlist requires Echo Tome changes, but Auto is OFF. Enable Auto to configure them before you level past 1?',
 yes='Yes',no='No',ok='OK',hide='Hide',
 progress='Configuring Echo Tomes: {done} / {total} ({percent}%) '..DASH..' Please wait before leveling up...',
 stalled='Echo Tomes: {done} of {total} confirmed. Remaining tomes are unconfirmed or unreadable '..DASH
  ..' Nexus will not send another automatic change.',
 done='Echo Tomes configured ({done} / {total})! You may now level up.',
}
local K={prompt='automation.popup.tome_prompt',progress='automation.popup.tome_progress',
 stalled='automation.popup.tome_stalled',done='automation.popup.tome_done',
 ok='automation.button.tome_ok',hide='automation.button.tome_hide',
 yes='consent.button.yes',no='consent.button.no'}
-- The six meanings this change gives keys, with their kinds; Yes and No are
-- the catalog's existing words.
local NEW={{'prompt','block'},{'progress','template'},{'stalled','template'},{'done','template'},
 {'ok','text'},{'hide','text'}}
local POPUP='NEXUS_LEVEL1_AUTO_TOMES'
-- The runtime's own status lines each drive passes through, as they were
-- (raw English in every language; the panel words them on its side).
local FIRST_RUN='First-run wishlist active '..DASH..' Saved Build will be created by normal server progression'
local RAW={
 prompt={FIRST_RUN},
 run={'re-enabling wishlist tome lever 777001',FIRST_RUN,'disabling off-wishlist tome lever 777002',
  'disabling off-wishlist tome lever 777003','disabling off-wishlist tome lever 777004'},
 stalled={'disabling off-wishlist tome lever 777002',FIRST_RUN},
}

local function Fill(template,values)
 return (tostring(template):gsub('{(%w+)}',function(slot) return tostring(values[slot]) end))
end
-- What the dialog table holds for a shown sentence: its percent signs doubled.
local function Doubled(text) return (tostring(text):gsub('%%','%%%%')) end

-- A fresh boot in `language` (nil: English), with the real runtime captured
-- for its raw status line. S.Fixture clears the saved data before S.Prepare,
-- so the language is stored there, before the TOC boots.
local prepare=S.Prepare
local bootLanguage
S.Prepare=function(H,o)
 prepare(H,o)
 if bootLanguage then NexusDB={settings={uiLanguage=bootLanguage}} end
 local fire=H.Fire
 H.Fire=function(event,...)
  if event=='ADDON_LOADED' and not H.runtime then
   local factory=Nexus.MainInternals.AutomationRuntime
   local new=factory.New
   factory.New=function(...) H.runtime=new(...);return H.runtime end
  end
  return fire(event,...)
 end
end
local function Fixture(language,o)
 bootLanguage=language
 if PSEUDO then PSEUDO.install() end
 local H,A=S.Fixture(o)
 bootLanguage=nil
 return H,A
end

-- The seam's answers for this boot. `lacking`: keys the session pack is made
-- to lack (the seam then answers its English base, or nothing for a key the
-- catalog does not hold). `unavailable`: the seam answers nothing at all.
-- `inject`: candidate entries by key, as a pack would give them.
local function Seam(o)
 local Loc=Nexus.Localization
 local text,format=Loc.Text,Loc.Format
 if o.unavailable then
  Loc.Text=function() return Loc.UNAVAILABLE,'unavailable','test' end
  Loc.Format=function() return Loc.UNAVAILABLE,'unavailable','test' end
 elseif o.lacking then
  Loc.Text=function(key,p) if o.lacking[key] then return text(key,{}) end return text(key,p) end
  Loc.Format=function(key,args,p) if o.lacking[key] then return format(key,args,{}) end return format(key,args,p) end
 elseif o.inject then
  Loc.Text=function(key,p)
   if o.inject[key] then return o.inject[key],'candidate',nil end
   return text(key,p)
  end
  Loc.Format=function(key,args,p)
   if not o.inject[key] then return format(key,args,p) end
   local values={}
   for slot,count in pairs(args) do
    if type(count)~='table' or count.known~=true then return Loc.UNAVAILABLE,'unavailable','invalid_arguments' end
    values[slot]=count.value
   end
   return Fill(o.inject[key],values),'candidate',nil
  end
 end
end

local function Info() return StaticPopupDialogs and StaticPopupDialogs[POPUP] or {} end
local function Statuses(H,seen,order)
 local status=H.runtime and tostring(H.runtime.StatusLine()) or '<no runtime>'
 if not seen[status] then seen[status]=true;order[#order+1]=status end
end
local function Sample(H)
 local info=Info()
 return {text=tostring(info.text),b1=info.button1,b2=info.button2,which=H.popup and H.popup.which,
  frame=H.popup and H.popup.frame and H.popup.frame.text,buttons=H.popup and H.popup.numButtons}
end

-- The three real triggers (as tests/prototype/tome_review_controls.lua).
-- 1. Level 1, Auto OFF, a Wishlist tome known but disabled: the question.
local function DrivePrompt(language,seam)
 local R=S.Lever(1,'Prompt Echo',true,true)
 local H,A=Fixture(language,{levers={R}})
 if seam then Seam(seam) end
 local ok=S.Assign(H,A,'Prompt plan',{R})
 S.ResetToLevel1(H)
 local seen,order={},{}
 for _=1,20 do H.Advance(.05,.05);Statuses(H,seen,order) end
 return {reached=ok==true and H.popup~=nil,shown=Sample(H),raw=order,auto=Nexus.RecomputeStats().autoEnabled==true}
end
-- 2. Level 1, Auto ON, one Wishlist tome to turn on and three to turn off,
-- the server mirror held and released one tome at a time: the progress line
-- at 0, 1, 2 and 3 of 4, then the finished line.
local function DriveRun(language,seam)
 local R=S.Lever(1,'Run Anchor',true,true)
 local X1,X2,X3=S.Lever(2,'Run Spare One',true,false),S.Lever(3,'Run Spare Two',true,false),
  S.Lever(4,'Run Spare Three',true,false)
 local H,A=Fixture(language,{levers={R,X1,X2,X3},holdMirror=true})
 local ok=S.Assign(H,A,'Run plan',{R}) and S.AutoOn(H)
 if seam then Seam(seam) end
 S.ResetToLevel1(H)
 local seen,order,texts,stages={},{},{},{}
 local function Step()
  H.Advance(.05,.05);Statuses(H,seen,order)
  local sample=Sample(H)
  if H.popup and not texts[sample.text] then texts[sample.text]=true;stages[#stages+1]=sample end
 end
 for step=1,60 do
  Step()
  if step%10==0 then
   for id,value in pairs(H.heldMirror) do H.disabled[id]=value;H.heldMirror[id]=nil;H.Notify();break end
  end
 end
 H.holdMirror=false
 for id,value in pairs(H.heldMirror) do H.disabled[id]=value end
 H.heldMirror={};H.Notify()
 for _=1,80 do Step() end
 return {reached=ok==true and #stages>0,stages=stages,raw=order,toggles=#H.trace}
end
-- 3. Level 1, Auto ON, nothing left to send but one Wishlist tome unreadable:
-- the stalled line.
local function DriveStalled(language,seam)
 local R,X=S.Lever(1,'Unread Keep',true,false),S.Lever(2,'Unread Spare',true,false)
 local H,A=Fixture(language,{levers={R,X}})
 local ok=S.Assign(H,A,'Unread plan',{R})
 local raw=H.service.IsTomeEchoDisabled
 H.service.IsTomeEchoDisabled=function(id) if id==R.echo then return nil end return raw(id) end
 ok=ok and S.AutoOn(H)
 if seam then Seam(seam) end
 S.ResetToLevel1(H)
 local seen,order={},{}
 for _=1,24 do H.Advance(.05,.05);Statuses(H,seen,order) end
 return {reached=ok==true and H.popup~=nil,shown=Sample(H),raw=order,toggles=#H.trace}
end

-- Every line of `expected` is among the status lines seen, in that order.
-- Other lines of the same boot (a run's own transient line) may lie between.
local function Same(seen,expected)
 local at=1
 for index=1,#seen do
  if seen[index]==expected[at] then at=at+1 end
 end
 return at>#expected
end
-- One shown dialog against its expected sentence and buttons.
local function Dialog(tag,what,shown,text,b1,b2)
 check(shown.text==Doubled(text),tag..what..': the sentence',shown.text)
 check(shown.b1==b1 and shown.b2==b2,tag..what..': the buttons',tostring(shown.b1)..' / '..tostring(shown.b2))
 check(shown.which==POPUP and shown.frame==shown.text,tag..what..': the same dialog id, shown with that sentence',
  tostring(shown.which)..' / '..tostring(shown.frame))
end
local RUN_COUNTS={{0,0},{1,25},{2,50},{3,75}}
-- The five stages of the run, each from `words` (the sentences and buttons
-- expected at this stage: the pack's or the English).
local function RunStages(tag,what,result,progress,hide,done,ok)
 if not check(result.reached and #result.stages==5,tag..what..': fixture: four progress stages, then finished',#result.stages) then return end
 for index,count in ipairs(RUN_COUNTS) do
  Dialog(tag,what..', '..count[1]..' of 4',result.stages[index],
   Fill(progress,{done=count[1],total=4,percent=count[2]}),hide,nil)
  check(result.stages[index].buttons==1,tag..what..': one button while configuring')
 end
 Dialog(tag,what..', finished',result.stages[5],Fill(done,{done=4,total=4}),ok,nil)
end

for _,language in ipairs(PSEUDO and {PSEUDO.language} or {false,'frFR','deDE','esES','plPL','ptBR','ruRU'}) do
 language=language or nil
 local tag=(language or 'English')..': '
 local prompt=DrivePrompt(language)
 local Loc=Nexus.Localization
 check(Loc.ActiveLanguage()==(language or 'enUS'),tag..'fixture: the session language',tostring(Loc.ActiveLanguage()))
 local pack=PSEUDO and PSEUDO.entries or (language and Nexus.LocalizationPacks[language].entries or nil)

 -- 1. The catalog: every meaning is a key of its kind, English as before,
 -- and in a language the pack's own valid entry.
 for _,row in ipairs(NEW) do
  local id,kind=row[1],row[2]
  local key=K[id]
  check(Loc.Has(key)==true and Loc.Kind(key)==kind,tag..'catalog: the meaning is a key of its kind: '..key,tostring(Loc.Kind(key)))
  local base=Nexus.LocalizationEnglish[key]
  check(base==EN[id],tag..'catalog: its English is the English the dialog showed before: '..key,tostring(base))
  if pack then
   local entry=pack[key]
   check(type(entry)=='string' and not entry:find('[%c|]'),tag..'catalog: the pack holds its own entry: '..key,tostring(entry))
   -- A sentence is never the English one; a button's word may be the same
   -- in two languages.
   if kind~='text' then check(entry~=EN[id],tag..'catalog: the pack\'s sentence is not the English: '..key) end
  end
 end
 for _,id in ipairs({'yes','no'}) do
  check(Loc.Has(K[id])==true and Nexus.LocalizationEnglish[K[id]]==EN[id],tag..'catalog: the existing word is still the catalog\'s: '..K[id])
  if pack then check(type(pack[K[id]])=='string',tag..'catalog: the pack holds the existing word: '..K[id]) end
 end
 -- What a meaning is expected to show: the pack's entry, or the old English.
 -- A meaning the pack lacks is a recorded failure and is compared as absent.
 local function Shown(id)
  if not pack then return EN[id] end
  local entry=pack[K[id]]
  check(type(entry)=='string',tag..'the pack has no entry to show for '..K[id])
  return type(entry)=='string' and entry or ('<no '..(language or '')..' entry for '..K[id]..'>')
 end

 -- 2. The question, Auto OFF.
 if check(prompt.reached,tag..'fixture: the Auto-OFF question is open') then
  Dialog(tag,'question',prompt.shown,Shown('prompt'),Shown('yes'),Shown('no'))
  if pack then check(prompt.shown.text~=EN.prompt,tag..'question: not the English sentence') end
  check(not prompt.auto,tag..'question: asking does not turn Auto ON')
 end
 check(Same(prompt.raw,RAW.prompt),tag..'question: the runtime\'s raw status lines are the English they were',table.concat(prompt.raw,' // '))

 -- 3. Progress and finished, Auto ON.
 local run=DriveRun(language)
 RunStages(tag,'run',run,Shown('progress'),Shown('hide'),Shown('done'),Shown('ok'))
 if pack and run.stages[1] and run.stages[5] then
  check(run.stages[1].text~=Doubled(Fill(EN.progress,{done=0,total=4,percent=0}))
   and run.stages[5].text~=Fill(EN.done,{done=4,total=4}),tag..'run: neither sentence is the English one')
 end
 check(Same(run.raw,RAW.run),tag..'run: the runtime\'s raw status lines are the English they were',table.concat(run.raw,' // '))
 check(run.toggles==4,tag..'run: the same four tome requests',run.toggles)

 -- 4. Stalled, Auto ON.
 local stalled=DriveStalled(language)
 if check(stalled.reached,tag..'fixture: the stalled dialog is open') then
  Dialog(tag,'stalled',stalled.shown,Fill(Shown('stalled'),{done=1,total=2}),Shown('ok'),nil)
  if pack then check(stalled.shown.text~=Fill(EN.stalled,{done=1,total=2}),tag..'stalled: not the English sentence') end
 end
 check(Same(stalled.raw,RAW.stalled),tag..'stalled: the runtime\'s raw status lines are the English they were',table.concat(stalled.raw,' // '))
 check(stalled.toggles==1,tag..'stalled: the same single tome request',stalled.toggles)

 -- 5. Never two languages in one dialog: a part the pack lacks gives the
 -- whole English dialog, sentence and buttons; so does a seam that cannot
 -- answer. The other dialog of the same run keeps the pack's words.
 local function English(what,seam)
  local p=DrivePrompt(language,seam)
  if check(p.reached,tag..what..': fixture: the question is open') then
   Dialog(tag,what..', question',p.shown,EN.prompt,EN.yes,EN.no)
  end
  local r=DriveRun(language,seam)
  RunStages(tag,what..', run',r,EN.progress,EN.hide,EN.done,EN.ok)
  local s=DriveStalled(language,seam)
  if check(s.reached,tag..what..': fixture: the stalled dialog is open') then
   Dialog(tag,what..', stalled',s.shown,Fill(EN.stalled,{done=1,total=2}),EN.ok,nil)
  end
 end
 English('while the seam cannot answer',{unavailable=true})
 if pack then
  for _,id in ipairs({'prompt','yes','no'}) do
   local p=DrivePrompt(language,{lacking={[K[id]]=true}})
   if check(p.reached,tag..'fixture: the question is open without '..K[id]) then
    Dialog(tag,'question without '..K[id],p.shown,EN.prompt,EN.yes,EN.no)
   end
  end
  -- The progress sentence and the finished button lacking: both dialogs
  -- English whole. Then the Hide button and the finished sentence.
  local r=DriveRun(language,{lacking={[K.progress]=true,[K.ok]=true}})
  RunStages(tag,'run without its progress sentence and its OK',r,EN.progress,EN.hide,EN.done,EN.ok)
  r=DriveRun(language,{lacking={[K.hide]=true,[K.done]=true}})
  RunStages(tag,'run without its Hide and its finished sentence',r,EN.progress,EN.hide,EN.done,EN.ok)
  -- One dialog lacking a part leaves the other in the pack's words.
  r=DriveRun(language,{lacking={[K.hide]=true}})
  RunStages(tag,'run without its Hide only',r,EN.progress,EN.hide,Shown('done'),Shown('ok'))
  for _,id in ipairs({'stalled','ok'}) do
   local s=DriveStalled(language,{lacking={[K[id]]=true}})
   if check(s.reached,tag..'fixture: the stalled dialog is open without '..K[id]) then
    Dialog(tag,'stalled without '..K[id],s.shown,Fill(EN.stalled,{done=1,total=2}),EN.ok,nil)
   end
  end
 end

 -- 6. The pack path itself: candidate entries the seam gives are what the
 -- dialog shows, numbers filled in and a percent sign doubled for the
 -- client's format call. Independent of what the catalog holds and of the
 -- language, so it is driven in an English and in one translated session.
 if not language or language=='ruRU' then
  local inject={[K.prompt]='<Q 100% sure?>',[K.yes]='<Y>',[K.no]='<N>',
   [K.progress]='<P {done} ; {total} ; {percent}%>',[K.stalled]='<S {total} : {done}>',
   [K.done]='<D {done} = {total}>',[K.ok]='<O>',[K.hide]='<H>'}
  local p=DrivePrompt(language,{inject=inject})
  if check(p.reached,tag..'injected: fixture: the question is open') then
   Dialog(tag,'injected question',p.shown,inject[K.prompt],'<Y>','<N>')
   check(p.shown.text=='<Q 100%% sure?>',tag..'injected question: its percent sign is doubled in the dialog table',p.shown.text)
  end
  check(Same(p.raw,RAW.prompt),tag..'injected question: raw status lines unchanged',table.concat(p.raw,' // '))
  local r=DriveRun(language,{inject=inject})
  RunStages(tag,'injected run',r,inject[K.progress],'<H>',inject[K.done],'<O>')
  check(Same(r.raw,RAW.run) and r.toggles==4,tag..'injected run: raw status lines and requests unchanged',table.concat(r.raw,' // '))
  local s=DriveStalled(language,{inject=inject})
  if check(s.reached,tag..'injected: fixture: the stalled dialog is open') then
   Dialog(tag,'injected stalled',s.shown,'<S 2 : 1>','<O>',nil)
  end
 end
end

S.Prepare=prepare
if PSEUDO then return failures end
if #failures>0 then
 for _,f in ipairs(failures) do print('FAIL '..f) end
 print('tome_popup_languages: '..#failures..' failure(s)')
 os.exit(1)
end
print('tome_popup_languages: PASS')
