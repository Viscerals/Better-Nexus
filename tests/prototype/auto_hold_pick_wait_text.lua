-- The Auto hover and the inline Auto line, while a pick Nexus sent has no
-- result yet. The runtime's reason for that wait is one English sentence of
-- about eighty words ("waiting for the result of the Echo selection already
-- sent: ..."): it was shown in English in every language and the hover cut it
-- mid-word, on its hold line (160 bytes) and on its "Now:" line (120 bytes).
-- For the two waits the game can still settle (its pending flag, or a grant
-- not yet visible) those places now say the short sentence the catalog and
-- manual already hold (orb.guidance.waiting_confirm), whole and in the
-- session's language, once: the hover's "Now:" line gives the state alone
-- when the hold line above it already says the reason.
-- The four waits that last until a new run keep the runtime's own words
-- (they say so, and "it continues when that clears" would be untrue beside
-- the short sentence). The Auto details list keeps the whole reason always.
-- Readout's own functions and the real hover with the runtime's sentences
-- (core/AutomationRuntime.lua SelectWait); real TOC boot, English and German.
local checks=0
local function check(v,m) checks=checks+1;assert(v,m) end
local PRE='waiting for the result of the Echo selection already sent: '
local TAIL='; Auto off and on keeps it, and a /reload drops it without learning or cancelling its result'
local RR='; Nexus re-reads the granted Echoes while Auto is ON and nothing else pauses it'
local L1='Nexus keeps this wait until a new run'
local L3='The game gives Nexus no receipt for a selection and a matching grant may never arrive, so this wait can last until a new run'
local SETTLEABLE={
 latch=PRE..'the game shows a selection pending and no result yet'..RR..' -- nothing is resent. '..L3..TAIL,
 grant=PRE.."the game's pending flag cleared, but no matching grant is visible yet"..RR..' -- nothing is resent. '..L3..TAIL,
}
local UNTIL_NEW_RUN={
 run=PRE..'it was sent before a run boundary, so no grant of this run can settle it -- nothing is resent. '..L1..TAIL,
 ambiguous=PRE..'Nexus cannot attribute a grant to this selection alone, and the game does not say which request a grant answers, so no later grant can settle it -- nothing is resent. '..L1..TAIL,
}
for _,language in ipairs({false,'deDE'}) do
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 if language then NexusDB={settings={uiLanguage=language}} end
 local H=dofile('tests/prototype/harness.lua');H.Boot()
 local tag=(language or 'enUS')..': '
 local R,L,P=Nexus.Readout,Nexus.Localization,Nexus.Panel
 check(L.ActiveLanguage()==(language or 'enUS'),tag..'fixture: the session language')
 local want=L.Text('orb.guidance.waiting_confirm')
 local function Hover(reason)
  P._lastModel={auto=true,paused=reason,effective={state='waiting',reason=reason,hold=true},
   progress={total=5,owned=1,wishlistName='W',toLock={}},cards={},recommendation=''}
  local lines={}
  local add=GameTooltip.AddLine
  GameTooltip.AddLine=function(_,t) lines[#lines+1]=tostring(t) end
  P.ShowAutoTooltip(UIParent)
  GameTooltip.AddLine=add
  return lines
 end
 for kind,reason in pairs(SETTLEABLE) do
  local short=R.AutoHoldText(reason)
  check(short==want and #short<=120,tag..kind..': the hold text is the short catalog sentence, whole: '..tostring(short))
  if language then check(short~='Waiting for the game to confirm the last Echo action.',tag..kind..': it is the pack\'s own sentence') end
  local note=R.AutoHoldNote(reason)
  check(type(note)=='string' and note:find(want,1,true)~=nil,tag..kind..': the inline Auto line says the same sentence')
  check(R.AutoHoldText(reason,true):find('nothing is resent',1,true)~=nil,tag..kind..': asked for whole, the runtime reason is kept')
  local lines=Hover(reason)
  local all=table.concat(lines,' || ')
  local _,times=all:gsub(want:gsub('%p','%%%0'),'')
  print('OBSERVED',tag..kind..' hover: '..all:sub(1,260))
  check(times==1,tag..kind..': the hover says the short sentence once ('..times..')')
  check(not all:find('waiting for the result of the Echo selection',1,true),tag..kind..': and no line of it holds the runtime sentence')
 end
 for kind,reason in pairs(UNTIL_NEW_RUN) do
  local text=R.AutoHoldText(reason)
  check(text~=want and text:find('new run',1,true)~=nil or #text>#want,tag..kind..': a wait that lasts until a new run keeps its own words: '..tostring(text):sub(1,80))
  check(text==R.AutoHoldText(reason,true),tag..kind..': the same words as the whole reason')
 end
 local lines=table.concat(R.AutomationScopeLines({selected=true,held=SETTLEABLE.latch,settings={}}),'\n')
 check(lines:find('nothing is resent',1,true)~=nil,tag..'the Auto details keep the whole reason')
 check(R.AutoHoldText('manual mode')==R.AutoHoldText('manual mode',true),tag..'a listed reason is unchanged')
 check(R.AutoHoldText('some other reason')==R.AutoHoldText('some other reason',true),tag..'an unlisted reason is unchanged')
end
print('PASS auto_hold_pick_wait_text checks='..checks)
