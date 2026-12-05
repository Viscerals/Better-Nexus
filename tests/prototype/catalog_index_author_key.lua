-- The catalog's related-builds index resolves a row's author key once per row.
-- Before, PumpIndexRow validated the same author text again for every Echo
-- spell of every row on every catalog commit (Identity.PlayerKey through
-- RelatedKey): measured offline as the largest repeated cost of a commit.
-- EXPECT (fails on the parent): indexing a build of 30 Echoes validates its
-- author no more often than indexing a build of 3.
-- GUARD (holds on both): the index answers are unchanged. A build is found by
-- its author and title and by its author and Echo spells, for an author with
-- a realm, in another letter case, and for author text that is not a valid
-- player name (which keys by its lowered text); another author's build with
-- the same spells and title is never returned.
-- Real TOC, catalog owner and persistence; synthetic harness. No timing claim.
local S=dofile('tests/prototype/catalog_admission_policy_support.lua')
local checks=0;local function check(v,m)assert(v,m);checks=checks+1 end
local function Echoes(n,base)
 local out={}
 for i=1,n do out[i]={spellId=(base or 200000)+i,quality=1,stacks=1} end
 return out
end
local function Query(n,base)
 local out={}
 for i=1,n do out[i]=((base or 200000)+i)..'x1' end
 return table.concat(out,',')
end
-- Every id the related cursor returns for this author, title and fingerprint
-- (a paced step answers nothing yet and is simply asked again).
local function Related(C,H,author,title,fingerprint)
 local ids={}
 local cursor=C.BeginRelatedCursor(author,title,fingerprint)
 if not cursor then return ids end
 for _=1,400 do
  local copy,done=C.RelatedCursorNext(cursor)
  if copy then ids[#ids+1]=tostring(copy.id) end
  if done then break end
 end
 table.sort(ids)
 return table.concat(ids,',')
end
-- Author validations the index spends on one accepted Put of `record` into an
-- empty catalog. The index keys a row by its author text lowered and trimmed,
-- and only the index passes that form; every other reader of the record (its
-- owner check, the Store, DPS capture) passes the author as written, so the
-- count below is the index's own.
local PROBE='Zzindexprobe'
local function Cost(record)
 local H,C=S.Boot(0)
 local identity=Nexus.Identity
 local real,calls=identity.PlayerKey,0
 identity.PlayerKey=function(value,...) if value==PROBE:lower() then calls=calls+1 end;return real(value,...) end
 local ok,why=S.Put(record,{source='local'})
 identity.PlayerKey=real
 check(ok==true,'fixture: the build is admitted: '..tostring(why))
 check(C.Get(record.id)~=nil,'fixture: the build is stored')
 return calls
end
local small=Cost(S.Record('small',{author=PROBE,echoes=Echoes(3)}))
local large=Cost(S.Record('large',{author=PROBE,echoes=Echoes(30)}))
print('OBSERVED','index author validations for one commit: 3 Echoes='..small..' 30 Echoes='..large)
check(small>=1,'fixture: the index validated the author of the 3-Echo build ('..small..')')
check(large==small and large<=2,'the index validates a row\'s author once, whatever its Echo count (3 Echoes: '..small..', 30 Echoes: '..large..')')

-- Index answers.
local H,C=S.Boot(0)
local function Put(id,extra) local ok,why=S.Put(S.Record(id,extra),{source='local'});check(ok==true,'fixture: '..id..' admitted: '..tostring(why)) end
Put('realm-many',{author='Owner-Ebonhold',title='Fire Plan',echoes=Echoes(12)})
Put('case-few',{author='MiXed',title='Frost Plan',echoes=Echoes(3,300000)})
Put('other-many',{author='Rival-Ebonhold',ownerKey='rival@ebonhold',title='Fire Plan',echoes=Echoes(12)})
Put('odd-author',{author='Not A Player',ownerKey='odd@ebonhold',title='Odd Plan',echoes=Echoes(7,400000)})
local out={
 byTitle=Related(C,H,'Owner-Ebonhold','Fire Plan',''),
 byTitleBare=Related(C,H,'owner','fire plan',''),
 bySpells=Related(C,H,'Owner-Ebonhold','no such title',Query(6)),
 byExact=Related(C,H,'Owner-Ebonhold','no such title',Query(12)),
 caseTitle=Related(C,H,'mixed','Frost Plan',''),
 caseOther=Related(C,H,'MIXED','frost plan',''),
 rival=Related(C,H,'Rival-Ebonhold','Fire Plan',Query(6)),
 odd=Related(C,H,'Not A Player','Odd Plan',''),
 oddSpells=Related(C,H,'not a player','none',Query(7,400000)),
 nobody=Related(C,H,'Nobody','Fire Plan',Query(12)),
}
local keys={};for k in pairs(out) do keys[#keys+1]=k end;table.sort(keys)
for _,k in ipairs(keys) do print('INDEX',k,out[k]) end
check(out.byTitle=='realm-many','author and title find the build: '..out.byTitle)
check(out.byTitleBare=='realm-many','the bare lower-case name and title find it too: '..out.byTitleBare)
check(out.bySpells=='realm-many','author and six of its Echo spells find it: '..out.bySpells)
check(out.byExact=='realm-many','author and its whole Echo list find it: '..out.byExact)
check(out.caseTitle=='case-few' and out.caseOther=='case-few','an author is matched whatever its letter case: '..out.caseTitle..' / '..out.caseOther)
check(out.rival=='other-many','another author with the same title and spells finds only its own build: '..out.rival)
check(out.odd=='odd-author' and out.oddSpells=='odd-author','author text that is not a player name keys by its lowered text: '..out.odd..' / '..out.oddSpells)
check(out.nobody=='','an author with no build finds nothing: '..out.nobody)
print('PASS catalog_index_author_key checks='..checks)
