-- A bare /nexus and a word that is no command are answered in chat, in one
-- line, and open no window. Both used to open the eight-page Reference window
-- and print its five lines of tuning commands, and nothing said a mistyped
-- word was unknown (the login line says "type /nexus for commands").
-- /nexus reference is unchanged: the window and its five lines. Before
-- start-up finishes the not-ready reply is unchanged too.
-- Real TOC and slash handler; synthetic harness.
local H=dofile('tests/prototype/harness.lua')
H.Boot()
local checks=0
local function check(v,m) checks=checks+1;assert(v,m) end
local function Plain(s) return (tostring(s):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
local function Said(word)
 if NexusHelpWindow then NexusHelpWindow:Hide() end
 local from=#H.chat
 SlashCmdList.NEXUS(word)
 local out={}
 for i=from+1,#H.chat do out[#out+1]=Plain(H.chat[i]) end
 return out,(NexusHelpWindow and NexusHelpWindow:IsShown()) and true or false
end
local LIST='/nexus help | reference | editor | builds | leaderboard | status | panel | auto | orbs | report'
local lines,window=Said('')
print('OBSERVED','bare: '..table.concat(lines,' / ')..' window='..tostring(window))
check(#lines==1 and lines[1]:find('Nexus reference: '..LIST,1,true)~=nil,'bare /nexus prints the command list in one line: '..table.concat(lines,' / '))
check(not window,'bare /nexus opens no window')
lines,window=Said('   ')
check(#lines==1 and not window,'spaces alone are a bare command')
for _,word in ipairs({'statu','settings','auto maybe','banish off'}) do
 lines,window=Said(word)
 check(#lines==1 and lines[1]:find('Use '..LIST,1,true)~=nil,'/nexus '..word..' prints the usage line: '..table.concat(lines,' / '))
 check(not window,'/nexus '..word..' opens no window')
end
print('OBSERVED','unknown: '..table.concat(lines,' / '))
-- Every word the list names is a command: none of them gets the usage line.
-- The log viewer's own words are no longer listed (/nexus report is the one
-- support entry) and stay commands.
for word in (LIST:gsub('^/nexus ','')..' | log | logs'):gmatch('[^| ]+') do
 lines=Said(word)
 local usage=false
 for _,l in ipairs(lines) do if l:find('Use '..LIST,1,true) then usage=true end end
 check(not usage,'/nexus '..word..' is a command')
 for _,name in ipairs({'NexusHelpWindow','NexusLogViewer','NexusEditorFrame','NexusOrbPanel','NexusGuidedSetup','NexusSupportReport'}) do
  if _G[name] and _G[name].Hide then _G[name]:Hide() end
 end
end
-- A rolling option typed without its value gets that option's own usage line.
for _,word in ipairs({'reroll','freeze','currentlocks'}) do
 lines,window=Said(word)
 check(#lines==1 and lines[1]:find('/nexus reroll on|off',1,true)~=nil and lines[1]:find('/nexus currentlocks on|off',1,true)~=nil,
  '/nexus '..word..' prints the rolling-option usage line: '..table.concat(lines,' / '))
 check(not window,'/nexus '..word..' opens no window')
end
-- /nexus reference is unchanged.
lines,window=Said('reference')
check(#lines==5 and window,'/nexus reference still opens the Reference window and prints its five lines ('..#lines..')')
print('PASS slash_bare_unknown checks='..checks)
