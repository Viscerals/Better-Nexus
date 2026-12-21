-- The prepared report file has two forms: the default one, and the extended
-- one the player marks as private before it is prepared. The start-up lines
-- keep the failing owner's own error text, the selection row, the legacy class
-- and the saved-format field for the extended form only (StartupLines), and
-- the copyable summary leaves them out. The default prepared file wrote them
-- anyway. Synthetic start-up status; no file is written and nothing is sent.
local T=dofile('tests/prototype/startup_support.lua')
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
NexusSupportDB=nil;NexusSupportStorage=nil
local H=dofile('tests/prototype/harness.lua')
NexusDB=T.Profile(0,0)
T.Load();H.Fire('ADDON_LOADED','Nexus');H.Fire('PLAYER_ENTERING_WORLD')
T.Until(H,function()return Nexus.StartupStatus().state=='ready' end)
local builder=assert(Nexus.SupportReport,'the report builder is loaded')

-- A failed start-up whose owner raised: every field the extended form adds.
local SENTINEL='PRIVATE_SENTINEL_owner_error_text'
local failed={state='failed',coreReady=false,reason='STORE_INVALID',failure={
 stage='STORE_AUTHORITY_PENDING',owner='LoadoutEvidence.Init',error=SENTINEL,row=5,
 legacyClass='FOREIGN_BLOCK',formatClass='supported',formatVersion=2,formatField='SENTINEL_format_field'}}
local real=Nexus.StartupStatus
Nexus.StartupStatus=function()return failed end

local function Prepared(extended)
 local job=builder.NewPreparation({extended=extended})
 local guard=0
 while builder.Step(job)=='pending' and guard<800 do guard=guard+1 end
 assert(guard<800,'the preparation finishes')
 return table.concat(job.chunks or {},'')
end
local EXTENDED_ONLY={'owner error:','selection row:','legacy class:',SENTINEL,'SENTINEL_format_field'}

-- 1. The copyable summary is the non-extended form.
local summary=builder.Summary()
check(summary:find('STARTUP FAILED',1,true)~=nil and summary:find('owner=LoadoutEvidence.Init',1,true)~=nil,
 'summary: the failed start-up and its retained facts are stated')
for _,text in ipairs(EXTENDED_ONLY) do
 check(summary:find(text,1,true)==nil,'summary: leaves out "'..text..'"')
end

-- 2. The default prepared file carries the same start-up facts as the summary.
local basic=Prepared(false)
check(basic:find('extended=false',1,true)~=nil,'default file: says it is not the extended form')
check(basic:find('-- startup --',1,true)~=nil and basic:find('STARTUP FAILED',1,true)~=nil
 and basic:find('owner=LoadoutEvidence.Init',1,true)~=nil and basic:find('saved format: supported version 2',1,true)~=nil,
 'default file: the start-up section states the failure and its retained facts')
for _,text in ipairs(EXTENDED_ONLY) do
 check(basic:find(text,1,true)==nil,'default file: leaves out "'..text..'"')
end

-- 3. Control: the extended file, labelled private, still carries all of it.
local extended=Prepared(true)
check(extended:find('extended=true',1,true)~=nil,'extended file: says it is the extended form')
for _,text in ipairs(EXTENDED_ONLY) do
 check(extended:find(text,1,true)~=nil,'extended file: carries "'..text..'"')
end

Nexus.StartupStatus=real
print('PASS support_report_startup_extended: '..checks..' checks')
