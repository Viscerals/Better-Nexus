-- /nexus auto on and /nexus auto off are commands. Before, only the bare
-- toggle was: "auto off" with Auto ON opened the Reference window, printed
-- the command summary and left Auto ON. They go through the same toggle,
-- warning and replies as the bare command; a request for the state Auto
-- already has changes nothing and says that state.
-- After Yes on the Auto warning one "Automation ON" line is printed: the
-- request's own reply said "Automation OFF" (the warning was still open), so
-- the last chat word contradicted an Auto that was ON. A request that enables
-- at once (the warning suppressed) still prints one line, not two.
-- Real TOC, real slash handler and warning window; synthetic harness.
local H=dofile('tests/prototype/harness.lua')
UIParent:SetSize(1280,720)
H.keepOverwriteWarningPrompts=true
H.Boot()
local checks=0
local function check(v,m) checks=checks+1;assert(v,m) end
local function On() return Nexus.RecomputeStats().autoEnabled end
local function Plain(s) return (tostring(s):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
local function Said(fn)
 local from=#H.chat
 fn()
 local out={}
 for i=from+1,#H.chat do out[#out+1]=Plain(H.chat[i]) end
 return out
end
local function Has(lines,needle) local n=0;for _,l in ipairs(lines) do if l:find(needle,1,true) then n=n+1 end end;return n end
local function Reference() return NexusHelpWindow and NexusHelpWindow:IsShown() end
local f

-- The first-launch warning is not this fixture's subject: read and continue.
H.Advance(1)
if NexusOverwriteWarning and NexusOverwriteWarning:IsShown() then H.Advance(5);NexusOverwriteWarning.yes:Click() end
check(not (NexusOverwriteWarning and NexusOverwriteWarning:IsShown()),'fixture: no warning is open')
check(not On(),'fixture: Auto starts OFF')
-- off while OFF: one line, nothing opens.
local lines=Said(function() SlashCmdList.NEXUS('auto off') end)
check(#lines==1 and Has(lines,'Automation OFF')==1,'auto off while OFF says Automation OFF once: '..table.concat(lines,' / '))
check(not Reference() and not On(),'auto off opens no Reference window')
check(not (NexusOverwriteWarning and NexusOverwriteWarning:IsShown()),'auto off opens no warning')

-- on while OFF: the same warning as the toggle; No leaves it OFF.
lines=Said(function() SlashCmdList.NEXUS('auto on') end)
f=NexusOverwriteWarning
check(f and f:IsShown() and not On(),'auto on opens the Auto warning and enables nothing by itself')
check(not Reference(),'auto on opens no Reference window')
check(Has(lines,'Automation OFF')==1,'the request replies Automation OFF while the warning waits: '..table.concat(lines,' / '))
H.Advance(5)
lines=Said(function() f.no:Click() end)
check(not On() and Has(lines,'Automation ON')==0,'No leaves Auto OFF and prints no ON line')

-- on, then Yes: exactly one Automation ON line when Yes commits.
SlashCmdList.NEXUS('auto on')
check(f:IsShown(),'fixture: the warning is open again')
lines=Said(function() f.yes:Click() end)
check(On(),'Yes turns Auto ON')
check(Has(lines,'Automation ON')==1,'Yes prints Automation ON once: '..table.concat(lines,' / '))
lines=Said(function() f.yes:GetScript('OnClick')(f.yes) end)
check(On() and Has(lines,'Automation ON')==0,'a repeated approval prints nothing more')

-- on while ON: one line, no toggle.
lines=Said(function() SlashCmdList.NEXUS('auto on') end)
check(On() and #lines==1 and Has(lines,'Automation ON')==1,'auto on while ON says Automation ON once and stays ON')

-- off while ON: Auto goes OFF with one line and no window (the reported case).
lines=Said(function() SlashCmdList.NEXUS('auto off') end)
check(not On(),'auto off turns Auto OFF')
check(#lines==1 and Has(lines,'Automation OFF')==1,'auto off prints Automation OFF once: '..table.concat(lines,' / '))
check(not Reference(),'auto off opens no Reference window')

-- The bare toggle after a Yes with the warning suppressed: one line, not two.
SlashCmdList.NEXUS('auto');f.suppress:SetChecked(true);f.yes:Click()
check(On(),'fixture: Auto ON with the warning suppressed from now on')
SlashCmdList.NEXUS('auto');check(not On(),'fixture: toggled OFF')
lines=Said(function() SlashCmdList.NEXUS('auto on') end)
check(On() and not f:IsShown(),'auto on enables at once when the warning is suppressed')
check(Has(lines,'Automation ON')==1,'and prints Automation ON once, not twice: '..table.concat(lines,' / '))

-- The panel's Auto button: the same line after Yes.
NexusDB.overwriteWarnings.auto=nil
SlashCmdList.NEXUS('auto off')
Nexus.Panel.Show();NexusPanel._autoBtn:Click()
check(not On() and f:IsShown(),'fixture: the panel button opens the warning')
lines=Said(function() f.yes:Click() end)
check(On() and Has(lines,'Automation ON')==1,'Yes after the panel button prints Automation ON once: '..table.concat(lines,' / '))

-- Another word after auto is not a command: it changes nothing and gets the
-- usage line (slash_bare_unknown covers that reply).
SlashCmdList.NEXUS('auto off')
if NexusHelpWindow then NexusHelpWindow:Hide() end
lines=Said(function() SlashCmdList.NEXUS('auto maybe') end)
check(not On() and not Reference() and #lines==1 and Has(lines,'Use /nexus')==1,'an unknown word after auto changes nothing and gets the usage line: '..table.concat(lines,' / '))
print('command_auto_on_off: '..checks..' checks OK')

-- Chat lines that show a typed command write its pipe doubled where the next
-- letter would make a colour code ("|r" resets the colour, "|c" opens one):
-- the client then prints one pipe. Raw chat bytes, colour codes kept.
local function Raw(word)
 local from=#H.chat
 SlashCmdList.NEXUS(word)
 local out={}
 for i=from+1,#H.chat do out[#out+1]=tostring(H.chat[i]) end
 return table.concat(out,' / ')
end
local reference=Raw('reference')
check(reference:find('adaptive||released',1,true) and not reference:find('adaptive|released',1,true),
 'the reference line writes adaptive||released: '..reference)
local policy=Raw('policy bogus')
check(policy:find('adaptive||released',1,true) and not policy:find('adaptive|released',1,true),'the policy usage line writes adaptive||released: '..policy)
local trace=Raw('trace bogus')
check(trace:find('on|off||clear',1,true)~=nil,'the trace usage line writes off||clear: '..trace)
-- /nexus err opens the Errors tab, as /nexus errors does. It printed the one
-- latest message, or "Nexus: nil" when no error was recorded.
if NexusLogViewer then NexusLogViewer:Hide() end
lines=Said(function() SlashCmdList.NEXUS('err') end)
check(NexusLogViewer and NexusLogViewer:IsShown(),'/nexus err shows the log window')
check(Has(lines,'nil')==0,'/nexus err prints no "nil" line: '..table.concat(lines,' / '))
local viaErr=#lines
NexusLogViewer:Hide()
lines=Said(function() SlashCmdList.NEXUS('errors') end)
check(NexusLogViewer:IsShown() and #lines==viaErr,'/nexus err and /nexus errors do the same')
print('command_auto_on_off: '..checks..' checks OK (with chat pipes and err)')
