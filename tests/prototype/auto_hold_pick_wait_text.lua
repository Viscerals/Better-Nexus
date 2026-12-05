-- The Auto hover and the inline Auto line, while a pick Nexus sent has no
-- result yet. The runtime's reason for that wait is one English sentence of
-- about eighty words ("waiting for the result of the Echo selection already
-- sent: ..."): it was shown in English in every language and the hover cut it
-- at 160 bytes, mid-word. Those two places now say the short sentence the
-- catalog and manual already hold (orb.guidance.waiting_confirm), whole and
-- in the session's language. The Auto details list ("Paused because: ...")
-- keeps the runtime's whole reason, as before.
-- Readout's own functions with the runtime's real sentence; real TOC boot in
-- English and German. The live wait itself is covered by the select_* fixtures.
local checks=0
local function check(v,m) checks=checks+1;assert(v,m) end
local REASON='waiting for the result of the Echo selection already sent: the game shows a selection pending and no result yet'
 ..'; Nexus re-reads the granted Echoes while Auto is ON and nothing else pauses it'
for _,language in ipairs({false,'deDE'}) do
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;NexusPanel=nil
 if language then NexusDB={settings={uiLanguage=language}} end
 local H=dofile('tests/prototype/harness.lua');H.Boot()
 local tag=(language or 'enUS')..': '
 local R,L=Nexus.Readout,Nexus.Localization
 check(L.ActiveLanguage()==(language or 'enUS'),tag..'fixture: the session language')
 local want=L.Text('orb.guidance.waiting_confirm')
 local short=R.AutoHoldText(REASON)
 print('OBSERVED',tag..'short=['..tostring(short)..']')
 check(short==want,tag..'the hold text is the short catalog sentence: '..tostring(short))
 check(#short<=160,tag..'it fits the hover whole ('..#short..' bytes)')
 check(not short:find('waiting for the result',1,true),tag..'it is not the runtime sentence')
 if language then check(short~='Waiting for the game to confirm the last Echo action.',tag..'it is the pack\'s own sentence') end
 local note=R.AutoHoldNote(REASON)
 check(type(note)=='string' and note:find(want,1,true)~=nil,tag..'the inline Auto line says the same sentence: '..tostring(note))
 local whole=R.AutoHoldText(REASON,true)
 check(whole:find('no result yet',1,true)~=nil,tag..'asked for whole, the runtime reason is kept: '..whole:sub(1,80))
 local lines=table.concat(R.AutomationScopeLines({selected=true,held=REASON,settings={}}),'\n')
 check(lines:find('no result yet',1,true)~=nil,tag..'the Auto details keep the whole reason')
 -- Other reasons are worded as before.
 check(R.AutoHoldText('manual mode')==R.AutoHoldText('manual mode',true),tag..'a listed reason is unchanged')
 check(R.AutoHoldText('some other reason')==R.AutoHoldText('some other reason',true),tag..'an unlisted reason is unchanged')
end
print('PASS auto_hold_pick_wait_text checks='..checks)
