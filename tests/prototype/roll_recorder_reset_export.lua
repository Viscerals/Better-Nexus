-- Roll recorder: Reset clears the last error (it left the number 0, which a
-- reader takes for an error), and the export reads the saved history once
-- (it read it a second time only to count it). The exported text is unchanged.
local checks=0
local function check(v,m)assert(v,m);checks=checks+1 end

Nexus={};NexusDB={}
for _,path in ipairs({'core/DiagnosticHistory.lua','core/DiagnosticLogs.lua','core/RollRecorder.lua'}) do
 assert(loadfile(path))('Nexus',Nexus)
end
local R,L=Nexus.RollRecorder,Nexus.DiagnosticLogs
L.Init(NexusDB)

-- 1. A failed write is reported, and Reset clears it.
local append=L.Append
L.Append=function() return false,'synthetic diagnostic write failure' end
R.Boundary('session')
local failed=R.Status()
check(type(failed.lastError)=='string' and failed.lastError:find('synthetic diagnostic write failure',1,true)~=nil,
 'a failed write is reported as the last error')
L.Append=append
R.Reset()
local reset=R.Status()
check(reset.lastError==nil,'Reset clears the last error ('..tostring(reset.lastError)..')')
check(reset.failed==0 and reset.recorded==0 and reset.late==0,'Reset zeroes the counters')

-- 2. The export reads the history once and states the same counts as Status.
check(R.Boundary('session'),'a record is written')
local status=R.Status()
check(status.retained==1 and type(status.cap)=='number' and status.evicted==0,'Status counts the saved record')
local peek,reads=L.Peek,0
L.Peek=function(...) reads=reads+1;return peek(...) end
local lines=R.ExportLines()
L.Peek=peek
check(reads==1,'the export reads the saved history once ('..reads..')')
check(lines[2]:find('|retained=1|cap='..status.cap..'|evicted=0|failed=0|dropped=0|late=0',1,true)~=nil,
 'the export header states the counts Status reports: '..lines[2])
check(#lines==7 and lines[1]=='NEXUS_ROLL_TRACE_'..R.SCHEMA,'one header block and one record line')

-- 3. A history that cannot be read is said so, and the header stays complete.
L.Peek=function() return nil,'synthetic unreadable history' end
local unread=R.ExportLines()
check(R.Status().unreadable=='synthetic unreadable history','Status reports an unreadable history')
L.Peek=peek
check(unread[1]=='NEXUS_ROLL_TRACE_'..R.SCHEMA..' (record not read: synthetic unreadable history)','the export says the record was not read')
check(unread[2]:find('|retained=0|cap=nil|evicted=nil|',1,true)~=nil,'and states no counts it did not read: '..unread[2])
check(#unread==6,'with no record line')

-- 4. Without the diagnostic log module the export is a header with no counts.
Nexus.DiagnosticLogs=nil
local bare=R.ExportLines()
Nexus.DiagnosticLogs=L
check(bare[1]=='NEXUS_ROLL_TRACE_'..R.SCHEMA and bare[2]:find('|retained=0|cap=nil|evicted=nil|',1,true)~=nil,
 'no log module: a plain header: '..bare[2])

print('PASS roll_recorder_reset_export: '..checks..' checks')
