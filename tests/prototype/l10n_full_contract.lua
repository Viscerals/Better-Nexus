-- Full UI localization contract (issues #143-#148, full visible-UI scope).
-- The bounded catalog extension of core/Localization.lua: the declaration and
-- entry cap (MAX_BASE_ENTRIES) for a complete measured UI catalog, the
-- "block" kind for long single-meaning paragraphs, and the "template" kind
-- whose named placeholders carry code-owned slot types ("count", the existing
-- known/unknown record, or "text", a code-supplied display value inserted
-- verbatim in one pass). The original "text" and "format" rules are kept
-- unchanged (tests/prototype/terminology.lua). Each fixture reloads the real
-- file with only its declaration block replaced, in memory. Synthetic offline
-- evidence; native glyph, font and layout behavior is NOT_RUN.
local H=dofile('tests/prototype/harness.lua');H.Boot()
local checks=0
local function check(v,m) assert(v,m);checks=checks+1 end
local L=assert(Nexus.Localization)
local U=L.UNAVAILABLE
local real,realData,realPacks=Nexus.Localization,Nexus.LocalizationEnglish,Nexus.LocalizationPacks

local source
do local f=assert(io.open('core/Localization.lua','rb'));source=f:read('*a');f:close() end
local OPEN,CLOSE='-- NEXUS-L10N-REGISTRY BEGIN','-- NEXUS-L10N-REGISTRY END'
local _,openEnd=source:find(OPEN,1,true)
if openEnd then openEnd=openEnd+#(source:match('^\r?\n',openEnd+1) or '') end
local closeStart=source:find('\n'..CLOSE,1,true)
check(openEnd and closeStart and openEnd<closeStart,'SETUP one declaration block')
local head,tail=source:sub(1,openEnd),source:sub(closeStart+1)

-- Loads the real file with `declarations` (key -> Lua literal) as its block,
-- `english` as the English base and `packs` as the optional packs.
local function load(declarations,english,packs)
 local lines={'local DECLARATIONS = {'}
 local keys={};for key in pairs(declarations) do keys[#keys+1]=key end;table.sort(keys)
 for _,key in ipairs(keys) do lines[#lines+1]=('    ["%s"] = %s,'):format(key,declarations[key]) end
 lines[#lines+1]='}'
 local chunk=assert((loadstring or load)(head..table.concat(lines,'\n')..'\n'..tail,'=core/Localization.lua'))
 Nexus.LocalizationEnglish,Nexus.LocalizationPacks=english,packs
 local ok,err=pcall(chunk);local module=Nexus.Localization
 Nexus.Localization,Nexus.LocalizationEnglish,Nexus.LocalizationPacks=real,realData,realPacks
 assert(ok,err)
 return module
end
local TEXT='{kind = "text"}'
local BLOCK='{kind = "block"}'

-- 1. Cap: a complete measured UI catalog (thousands of meanings) fits a
-- bounded cap; one more fails closed exactly as the 64-entry pilot did.
-- v33 slice A: the bound is 5120 (4116 planned meanings with 1004 headroom).
-- BOUND is restated here, not read from the runtime, so these fixtures test
-- the real loader against the intended boundary. load() keeps every byte of
-- the real file, its MAX_BASE_ENTRIES line included, and replaces only the
-- literal declaration data between the registry markers. The fixtures are
-- 5120 declarations, English entries and optional-pack entries (accepted
-- whole) and 5121 of each (refused whole by the existing fail-closed rules).
-- A runtime still at 4096 declares nothing and adopts nothing at 5120.
local BOUND=5120
do
 local decl,eng,pack={},{},{}
 for i=1,BOUND do local k='cap.entry_'..i;decl[k]=TEXT;eng[k]='Entry '..i;pack[k]='Eintrag '..i end
 local full=load(decl,eng,{deDE={name='Deutsch',entries=pack}})
 local b=full.Diagnostics().base
 check(b.present and b.accepted==BOUND and b.rejected==0 and not b.oversized and #full.Keys()==BOUND,
  'EXPECT exactly '..BOUND..' declared entries are admitted (accepted '..tostring(b.accepted)..', undeclared '
  ..tostring(b.undeclared)..', oversized '..tostring(b.oversized)..')')
 check(full.Text('cap.entry_'..BOUND)=='Entry '..BOUND,'EXPECT the last entry at the cap resolves')
 -- Languages of the real enum without a supplied pack count as refused in
 -- both loads, so the pack facts are compared between the two loads.
 local function Row(packs,id) for _,r in ipairs(packs.rows) do if r.id==id then return r end end end
 local p0=full.Diagnostics().packs
 local row=Row(p0,'deDE')
 check(p0.adopted==1 and row and row.accepted==BOUND and row.rejected==0,
  'EXPECT a '..BOUND..'-entry optional pack is adopted whole (adopted '..tostring(p0.adopted)..', deDE '
  ..tostring(row and row.accepted)..')')
 pack['cap.entry_'..(BOUND+1)]='Noch einer'
 local packOver=load(decl,eng,{deDE={name='Deutsch',entries=pack}})
 local p=packOver.Diagnostics().packs;b=packOver.Diagnostics().base
 check(p.adopted==0 and p.refused==p0.refused+1 and Row(p,'deDE')==nil and b.accepted==BOUND and not b.oversized,
  'GUARD a pack of cap+1 entries is refused whole; the English base is unaffected')
 pack['cap.entry_'..(BOUND+1)]=nil
 eng['cap.entry_'..(BOUND+1)]='One more'
 local over=load(decl,eng,nil);b=over.Diagnostics().base
 check(b.oversized and b.accepted==0 and b.rejected==BOUND+1 and over.Text('cap.entry_1')==U,'GUARD cap+1 English entries fail closed')
 decl['cap.entry_'..(BOUND+1)]=TEXT;eng['cap.entry_'..(BOUND+1)]=nil
 local none=load(decl,eng,nil);b=none.Diagnostics().base
 check(not b.oversized and b.accepted==0 and b.undeclared==BOUND and #none.Keys()==0,'GUARD more than cap declarations declare nothing')
end
-- The real runtime constant agrees with the bound the fixtures above proved.
check(type(L.MAX_BASE_ENTRIES)=='number' and L.MAX_BASE_ENTRIES==BOUND,
 'EXPECT the bounded full-UI cap is '..BOUND..' entries (runtime '..tostring(L.MAX_BASE_ENTRIES)..')')

-- 2. Block kind: one meaning in several lines (LF only), at most 1024 bytes.
check(L.MAX_BLOCK_BYTES==1024,'EXPECT block limit is 1024 bytes')
do
 local para='First line of a paragraph.\nSecond line, with \195\169 and \208\150.\n\nAfter a blank line.'
 local long=string.rep('a',1023)..'\n'
 local decl={['help.body.sample']=BLOCK,['help.body.long']=BLOCK,['help.body.cr']=BLOCK,['help.body.pipe']=BLOCK,
  ['help.body.over']=BLOCK,['help.body.blank']=BLOCK,['help.label.one']=TEXT}
 local eng={['help.body.sample']=para,['help.body.long']=long,['help.body.cr']='A\r\nB',['help.body.pipe']='A|cffff0000B',
  ['help.body.over']=string.rep('b',1025),['help.body.blank']='\n \n',['help.label.one']='One line'}
 local packs={frFR={name='Fran\195\167ais',entries={['help.body.sample']='Premi\195\168re ligne.\nSeconde ligne.',
  ['help.body.long']='bad|pipe',['help.label.one']='Une\nligne'}}}
 local m=load(decl,eng,packs)
 local b=m.Diagnostics().base
 check(m.Kind('help.body.sample')=='block' and m.Resolve('help.body.sample')==para,'EXPECT a block keeps its exact bytes, LF included')
 check(m.Has('help.body.long') and #m.Resolve('help.body.long')==1024,'EXPECT a 1024-byte block is admitted')
 for _,k in ipairs({'help.body.cr','help.body.pipe','help.body.over','help.body.blank'}) do
  check(not m.Has(k),'GUARD block contract refuses '..k)
 end
 check(b.accepted==3 and b.rejected==4 and b.missingDeclared==4,'EXPECT block admission is counted like text')
 local t,s,r=m.Resolve('help.body.sample',{['help.body.sample']='Pack\nblock'})
 check(t=='Pack\nblock' and s=='candidate' and r==nil,'EXPECT a valid candidate block replaces the English block')
 t,s,r=m.Resolve('help.body.sample',{['help.body.sample']='Bad\rblock'})
 check(t==para and s=='base' and r=='invalid_candidate','GUARD an invalid candidate block falls back to English')
 t,s,r=m.Resolve('help.label.one',{['help.label.one']='Une\nligne'})
 check(t=='One line' and r=='invalid_candidate','GUARD a text key never admits a newline candidate')
 local row=m.Diagnostics().packs.rows[1]
 check(row and row.id=='frFR' and row.accepted==1 and row.rejected==2,'EXPECT pack copy uses the declared kind contract')
 check(m.InitializeActiveLanguage('frFR')=='frFR' and m.Text('help.body.sample')=='Premi\195\168re ligne.\nSeconde ligne.'
  and m.Text('help.body.long')==long and m.Text('help.label.one')=='One line','EXPECT active pack blocks with English fallback')
 check(select(3,m.Format('help.body.sample',{}))=='wrong_key_kind','GUARD a block is never formatted')
end

-- 3. Template kind: typed named slots, reorder, one pass, result limit.
check(L.MAX_TEMPLATE_RESULT_BYTES==2048 and L.MAX_SLOT_TEXT_BYTES==1024,'EXPECT template result and text slot bounds')
do
 local decl={
  ['orb.status.named']='{kind = "template", fields = {"name", "count"}, slots = {"text", "count"}, resultLimit = 300}',
  ['orb.status.small']='{kind = "template", fields = {"name"}, slots = {"text"}, resultLimit = 20}',
  ['help.body.lines']='{kind = "template", fields = {"name"}, slots = {"text"}, resultLimit = 600, lines = true}',
  ['bad.slot.type']='{kind = "template", fields = {"name"}, slots = {"number"}, resultLimit = 100}',
  ['bad.slot.count']='{kind = "template", fields = {"name", "count"}, slots = {"text"}, resultLimit = 100}',
  ['bad.result.limit']='{kind = "template", fields = {"name"}, slots = {"text"}, resultLimit = 4096}',
  ['bad.extra.field']='{kind = "template", fields = {"name"}, slots = {"text"}, resultLimit = 100, markup = true}',
  ['bad.lines.value']='{kind = "template", fields = {"name"}, slots = {"text"}, resultLimit = 100, lines = 1}',
  ['readout.charge_counts']='{fields = {"banish", "reroll", "freeze"}, kind = "format", slot = "count", resultLimit = 254}',
 }
 local eng={['orb.status.named']='{name} has {count} Echoes',['orb.status.small']='Hi {name}',
  ['help.body.lines']='Line one {name}\nLine two',['bad.slot.type']='X {name}',['bad.slot.count']='X {name} {count}',
  ['bad.result.limit']='X {name}',['bad.extra.field']='X {name}',['bad.lines.value']='X {name}',
  ['readout.charge_counts']='B:{banish} R:{reroll} F:{freeze}'}
 local packs={deDE={name='Deutsch',entries={['orb.status.named']='{count} Echos: {name}',['orb.status.small']='{name} {name}',
  ['help.body.lines']='Zeile {name}\nZwei'}}}
 local m=load(decl,eng,packs)
 local b=m.Diagnostics().base
 check(m.Kind('orb.status.named')=='template' and m.Kind('help.body.lines')=='template','EXPECT template kind is admitted')
 for _,k in ipairs({'bad.slot.type','bad.slot.count','bad.result.limit','bad.extra.field','bad.lines.value'}) do
  check(m.Kind(k)==nil,'GUARD malformed template declaration is left out: '..k)
 end
 check(b.accepted==4 and b.formatted==4 and b.undeclared==5,'EXPECT templates are counted as formatted entries')
 local args={name='Ash|cffff0000x|r {count}',count={known=true,value=0}}
 local t,s,r=m.Format('orb.status.named',args)
 check(t=='Ash|cffff0000x|r {count} has 0 Echoes' and s=='base' and r==nil,'EXPECT a text slot is inserted verbatim, once, never parsed again')
 t=m.Format('orb.status.named',{name='A',count={known=false}})
 check(t=='A has ? Echoes','EXPECT unknown count stays distinct from zero')
 t,s,r=m.Format('orb.status.named',{name='A',count=3})
 check(t==U and r=='invalid_arguments','GUARD a count slot still requires its typed record')
 t,s,r=m.Format('orb.status.named',{name=7,count={known=true,value=1}})
 check(t==U and r=='invalid_arguments','GUARD a text slot requires a string')
 t,s,r=m.Format('orb.status.named',{name=string.rep('n',1025),count={known=true,value=1}})
 check(t==U and r=='invalid_arguments','GUARD a text slot above 1024 bytes is refused')
 t,s,r=m.Format('orb.status.named',{name='A',count={known=true,value=1},extra='x'})
 check(t==U and r=='invalid_arguments','GUARD extra argument refused')
 t,s,r=m.Format('orb.status.small',{name=string.rep('n',30)})
 check(t==U and s=='unavailable' and r=='output_limit','GUARD English output above the declared limit is never cut')
 t,s,r=m.Format('orb.status.named',{name='A',count={known=true,value=2}},packs.deDE.entries)
 check(t=='2 Echos: A' and s=='candidate' and r==nil,'EXPECT a candidate may reorder typed slots')
 t,s,r=m.Format('orb.status.small',{name='A'},packs.deDE.entries)
 check(t=='Hi A' and s=='base' and r=='invalid_candidate','GUARD a repeated placeholder candidate falls back to English')
 t=m.Format('help.body.lines',{name='X'})
 check(t=='Line one X\nLine two','EXPECT a lines template keeps its LF')
 check(m.Diagnostics().packs.rows[1].accepted==2,'EXPECT pack templates are copied only when they compile')
 check(m.InitializeActiveLanguage('deDE')=='deDE' and m.Format('help.body.lines',{name='X'})=='Zeile X\nZwei'
  and m.Format('orb.status.small',{name='A'})=='Hi A','EXPECT active pack templates with English fallback')
 check(m.Format('readout.charge_counts',{banish={known=true,value=1},reroll={known=false},freeze={known=true,value=0}})=='B:1 R:? F:0','GUARD the charge format is unchanged beside templates')
 check(select(3,m.Text('orb.status.named'))=='format_requires_arguments','GUARD a template never resolves as static text')
end

-- 4. Count helper: known whole numbers, otherwise unknown; never zero-filled.
check(type(L.Count)=='function','EXPECT Count helper')
do
 local k,u,f=L.Count(4),L.Count(nil),L.Count(1.5)
 check(k.known==true and k.value==4,'EXPECT known count record')
 check(u.known==false and u.value==nil and f.known==false and L.Count(-1).known==false and L.Count(0/0).known==false,'EXPECT non-count values are unknown, not zero')
 check(L.Count(0).known==true and L.Count(0).value==0,'EXPECT zero is a known count')
end

-- 5. Display phrasebook (full-UI remainder): a producer keeps its raw
-- English (compared, recorded, sent); the display boundary maps that exact
-- English, or the producer's own format string, to a reviewed key. Captured
-- %d values become count slots, %s values text slots; an unmatched or
-- unavailable result shows the raw text unchanged. Pure; never raises.
check(type(L.Phrase)=='function' and type(L.PhraseBook)=='function','EXPECT phrasebook helpers')
do
 local decl={
  ['orb.status.plain']=TEXT,
  ['orb.status.counted']='{kind = "template", fields = {"have", "limit"}, slots = {"count", "count"}, resultLimit = 300}',
  ['orb.status.named']='{kind = "template", fields = {"name", "count"}, slots = {"text", "count"}, resultLimit = 300}',
  ['orb.status.kept']=TEXT,['orb.status.done']=TEXT,
  ['orb.status.pair']='{kind = "template", fields = {"name", "destination"}, slots = {"text", "text"}, resultLimit = 300}',
 }
 local eng={['orb.status.plain']='Session interrupted.',['orb.status.kept']=' Kept.',['orb.status.done']='Done.',
  ['orb.status.pair']="assigned '{name}' to {destination}.",
  ['orb.status.counted']='It lists {have} occupied records, more than the {limit} allowed.',
  ['orb.status.named']='{name} needs {count} more copies.'}
 local packs={frFR={name='Fran\195\167ais',entries={['orb.status.plain']='Session interrompue.',['orb.status.kept']=' Gard\195\169.',['orb.status.done']='Fini.',
  ['orb.status.pair']='DEST={destination};NAME={name}',
  ['orb.status.counted']='{limit} max, {have} vus.',['orb.status.named']='{name} : encore {count}.'}}}
 local m=load(decl,eng,packs)
 local book=m.PhraseBook({
  exact={['Session interrupted.']='orb.status.plain'},
  formats={
   {format='It lists %d occupied records, more than the %d allowed.',key='orb.status.counted',fields={'have','limit'}},
   {format='%s needs %d more copies.',key='orb.status.named',fields={'name','count'}},
  }})
 check(book.size==3,'EXPECT the book compiles every entry')
 local t,hit=m.Phrase('Session interrupted.',book)
 check(t=='Session interrupted.' and hit==true,'EXPECT English session: exact entry resolves to the same English')
 t,hit=m.Phrase('It lists 7 occupied records, more than the 6 allowed.',book)
 check(t=='It lists 7 occupied records, more than the 6 allowed.' and hit,'EXPECT a format entry renders its exact English')
 t,hit=m.Phrase('Something else entirely.',book)
 check(t=='Something else entirely.' and hit==false,'GUARD unmatched raw text is shown unchanged')
 t=m.Phrase(nil,book);check(t==nil,'GUARD nil stays nil')
 check(m.InitializeActiveLanguage('frFR')=='frFR','SETUP frFR active')
 t,hit=m.Phrase('Session interrupted.',book)
 check(t=='Session interrompue.' and hit,'EXPECT exact entry shows the active language')
 t=m.Phrase('It lists 7 occupied records, more than the 6 allowed.',book)
 check(t=='6 max, 7 vus.','EXPECT format captures become typed slots in the translation order')
 t=m.Phrase('Ash|cffff0000Red|r needs 3 more copies.',book)
 check(t=='Ash|cffff0000Red|r : encore 3.','EXPECT a text capture is inserted verbatim (escaped data kept)')
 t=m.Phrase('It lists x occupied records, more than the 6 allowed.',book)
 check(t=='It lists x occupied records, more than the 6 allowed.','GUARD a non-number never matches a %d slot')
 t=m.Phrase('It lists 7 occupied records, more than the 6 allowed. Extra',book)
 check(t=='It lists 7 occupied records, more than the 6 allowed. Extra','GUARD formats are anchored: trailing text is not dropped')
 local bad=m.PhraseBook({formats={{format='%q oops',key='orb.status.plain',fields={'x'}},{format='%d only',key='orb.status.counted',fields={'have','limit'}}}})
 check(bad.size==0,'GUARD unsupported conversions and field-count mismatches are left out')
 -- A field may name its own exact lookup (a finite set of code-owned values):
 -- only those exact values are shown through their keys; any other value
 -- (a player-named source) stays verbatim.
 local nb=m.PhraseBook({formats={{format='%s needs %d more copies.',key='orb.status.named',fields={'name','count'},
  nested={name={['Session interrupted.']='orb.status.plain'}}}}})
 check(m.Phrase('Session interrupted. needs 2 more copies.',nb)=='Session interrompue. : encore 2.','EXPECT a nested exact value is shown in the active language')
 check(m.Phrase('Plan A needs 2 more copies.',nb)=='Plan A : encore 2.','GUARD a value outside the nested map stays verbatim')
 -- nested = true: the captured value is shown through the same book.
 local rb=m.PhraseBook({exact={['Session interrupted.']='orb.status.plain'},
  formats={{format='%s needs %d more copies.',key='orb.status.named',fields={'name','count'},nested={name=true}}}})
 check(m.Phrase('Session interrupted. needs 4 more copies.',rb)=='Session interrompue. : encore 4.','EXPECT a nested=true value goes through the book')
 -- segments = true: a text made only of known units (single spaces between
 -- them kept) is shown unit by unit; any uncovered byte leaves it raw.
 local sb=m.PhraseBook({segments=true,exact={['Session interrupted.']='orb.status.plain',
  [' Kept.']='orb.status.kept',['Done.']='orb.status.done'}})
 check(sb.segments==true,'EXPECT a segment book')
 check(m.Phrase('Session interrupted. Kept.',sb)=='Session interrompue. Gard\195\169.','EXPECT a leading-space unit joins')
 check(m.Phrase('Session interrupted. Done.',sb)=='Session interrompue. Fini.','EXPECT a single space between units is kept')
 check(m.Phrase('Session interrupted. Unknown tail.',sb)=='Session interrupted. Unknown tail.','GUARD partial coverage shows the raw text unchanged')
 check(m.Phrase('Session interrupted.  Done.',sb)=='Session interrupted.  Done.','GUARD only one separating space is allowed')
 -- R5 (Source86): two text slots are recaptured only when the English has
 -- exactly one split; a value holding the format's own delimiter makes it
 -- ambiguous, and the raw text is kept rather than a guessed split.
 local pb=m.PhraseBook({formats={{format="assigned '%s' to %s.",key='orb.status.pair',fields={'name','destination'}}}})
 check(m.Phrase("assigned 'Alpha' to My Build.",pb)=='DEST=My Build;NAME=Alpha','EXPECT a unique split is recaptured and reordered')
 check(m.Phrase("assigned 'O'Brien' to My Build.",pb)=="DEST=My Build;NAME=O'Brien",'EXPECT an apostrophe alone keeps a unique split')
 local amb="assigned 'A' to B' to My Build."
 local shown,known=m.Phrase(amb,pb)
 check(shown==amb and known==false,'GUARD a delimiter inside a value: ambiguous split, raw text kept')
 shown,known=m.Phrase("assigned 'Alpha' to Build' to C.",pb)
 check(shown=="assigned 'Alpha' to Build' to C." and known==false,'GUARD a delimiter inside the other value: raw text kept')
end

-- Source16 (global v6): the declared contracts of the real catalog. Fourteen
-- templates are lines = true with result limit 2048, two static texts are
-- blocks, the offer paragraph's three keys each fit raw 1024 and, with the
-- largest text slot (1024 bytes), render within 2048. The catalog stays at or
-- below the bounded cap (v33 slice A: 5120, section 1's BOUND).
do
 local function Declared(key)
  return source:match('\n    %["'..key:gsub('%.','%%.')..'"%] = (%b{}),')
 end
 for _,key in ipairs({'orb.runtime.blocked_submitted_unresolved','orb.runtime.blocked_unattributable_next','editor.notify.already_created',
  'editor.notify.assignment_changed_open','editor.notify.destination_empty','editor.notify.host_error',
  'editor.notify.import_overflow_unassigned','editor.notify.lock_design_collisions','editor.notify.lock_slots_unstated',
  'editor.notify.saved_session_only','editor.notify.saved_unassigned_opened','editor.notify.server_slot_stale',
  'editor.notify.server_slot_stale_missing','editor.notify.lock_slots_occupied','editor.notify.maybe_sent'}) do
  local d=Declared(key) or ''
  check(d:find('kind = "template"',1,true) and d:find('resultLimit = 2048',1,true) and d:find('lines = true',1,true),'S16 contract: '..key..' is a lines template, result 2048: '..d)
 end
 for _,key in ipairs({'orb.runtime.recovery_needs_fresh_reply','orb.status.headline_paused_continue','orb.recovery.offer_open_proposed_exits',
  'orb.recovery.offer_open_proposed_route'}) do
  check(Declared(key)=='{kind = "block"}','S16 contract: '..key..' is a block: '..tostring(Declared(key)))
 end
 check(Declared('editor.reason.every_saved_build_already_holds_a_plan_this')=='{kind = "text"}','S16 contract: RU-18 keeps its text contract (justified, fits 256)')
 local english=Nexus.LocalizationEnglish
 local n=0;for _ in pairs(english) do n=n+1 end
 check(n<=BOUND and L.MAX_BASE_ENTRIES==BOUND,'S16 contract: the catalog ('..n..') stays within the bounded '..BOUND..' cap')
 local seg1,seg2,seg3=english['orb.recovery.offer_open_proposed'],english['orb.recovery.offer_open_proposed_exits'],english['orb.recovery.offer_open_proposed_route']
 check(#seg1<=1024 and #seg2<=1024 and #seg3<=1024,'S16 contract: each offer paragraph is within raw 1024')
 check(1024-#'{echo}'+1024<=2048,'S16 contract: paragraph 1 renders within 2048 with a 1024-byte Echo slot')
 local shown,source1=L.Format('orb.recovery.offer_open_proposed',{echo=string.rep('e',1024)})
 check(source1~='unavailable' and #shown<=2048,'S16 contract: paragraph 1 with a 1024-byte Echo name renders ('..#shown..' bytes)')
end

-- v33 slice A: the six current packs are valid partial packs. Root's
-- mechanical key-set measurement of exact 35 (PACK_KEY_SHAPE, no translated
-- value read) shows each lacking exactly the 18 meanings below. Here, from the
-- loaded real data (keys only), each real pack must lack exactly those 18
-- English keys and hold no key outside English. Then the REAL
-- core/Localization.lua, loaded whole with the real English and packs, is run
-- once per language with that language active: each of the 18 must show its
-- exact English through the documented fallback (source "base", reason
-- "missing_candidate"), and a dated cohort key must show the pack's own entry
-- (source "candidate"), so the language is really active. This proves the
-- fallback only. It is not a translation, and the 18 stay missing: coverage,
-- language and native gates remain OPEN.
-- v39 (B/C RED): the 20 accepted new meanings (v33 PLAN newKeys20: 4 opacity
-- rows of the Appearance menu, 16 FAQ question/answer keys) are English keys
-- with their exact accepted text and declared kind, and no pack holds them
-- yet: each pack then lacks exactly the 18 legacy plus these 20 (38), and each
-- of the 38 shows its exact English through the fallback in every language.
-- The text is restated here (PLAN / FAQ_DRAFT r3), not read from production.
do
 local LEGACY18={'command.chat.reference_random_roll','command.chat.reference_random_roll_limits',
  'command.chat.reference_random_roll_rule','editor.button.rarity_mode','editor.chat.manage_restored_from_first_run',
  'editor.menu.rarity_mode','editor.menu.rarity_mode_state','panel.button.hub_builds','panel.button.hub_wishlist',
  'panel.heading.your_offers','panel.label.offer_wrong_quality','panel.value.wishlist_rarity_mode',
  'readout.body.scope_random_roll','readout.body.scope_random_roll_limits','readout.body.scope_random_roll_rule',
  'readout.menu.random_roll','readout.menu.random_roll_limits','readout.menu.random_roll_rule'}
 local NEW20={
  {'theme.menu.opacity_choice','template','Background opacity: {percent}%'},
  {'theme.menu.opacity_default','text','Background opacity: 100% (default)'},
  {'theme.menu.unknown_opacity','template','Saved background opacity "{value}" is not in this build; it stays saved.'},
  {'theme.tooltip.opacity','text','Changes only how see-through Nexus window backgrounds are; text, buttons and the difficulty card stay solid. 100% is the default look and clears the choice.'},
  {'help.label.faq_echo_not_counted_question','text',"Why doesn't an Echo I can see count for my Wishlist?"},
  {'help.body.faq_echo_not_counted_answer','block','A target is one exact Echo at one exact quality. A lower-quality copy does not count for a higher-quality target; on the panel, an offer at another quality can show Wrong quality. An Echo your Wishlist does not ask for never counts. Only copies you have count, up to the copies the plan asks for; locked copies count only up to its locked targets. Copies above a target are extras. See the Wishlists topic.'},
  {'help.label.faq_orb_start_maximum_question','text','Does Auto ON start an Orb run, and is there a maximum?'},
  {'help.body.faq_orb_start_maximum_answer','block','No. Auto never starts an Orb run. A run starts only when you open Orbs and click Start; starting it leaves ordinary Automation as it is. There is no maximum: Nexus uses one Orb per replacement and stops when your rolled targets are complete, when you press Stop, or when no Orb can be used safely.'},
  {'help.label.faq_orb_blocked_question','text',"Why can't I start an Orb run, or why did it stop early?"},
  {'help.body.faq_orb_blocked_answer','block','Open the Orb window: it shows what is blocked, then what you can do now. An Orb action from before a reload without a confirmed result is kept as history; it does not hold a new Start. A run ends when your rolled targets are complete, when no Orb or safe source is left, when you press Stop, or when the active loadout changes. Orb mode never changes locked Echo slots. A reload does not settle an unknown result. Do not clear saved data. See the Orbs topic.'},
  {'help.label.faq_auto_replace_build_question','text','Can Auto replace a Saved Build that has Echoes I value?'},
  {'help.body.faq_auto_replace_build_answer','block','Yes, while Auto is ON. After a finished run, Nexus may save it over your active Saved Build when overall Wishlist progress is higher, or equal with cleanup. It counts Wishlist progress, not Orbs spent, so an Echo you got with Orbs can be lost. At level 80 after a finished run, turning Auto ON or changing the assigned Wishlist can lead to a replacement without a new run. Saving edits to the assigned Wishlist can also lead to a replacement without a new run. Nexus cannot undo a save, and Unassign does not restore a Saved Build. There is no separate automatic-save switch: keep Auto OFF to leave it unchanged.'},
  {'help.label.faq_hidden_panel_reload_question','text','Does a hidden panel stay hidden after a reload?'},
  {'help.body.faq_hidden_panel_reload_answer','block',"Yes. Hide Nexus Panel is saved as your choice, so the panel stays hidden after a reload or login. Type /nexus panel to show it again. If Nexus's saved data is read-only, the choice lasts this session only. Hiding changes no Auto setting."},
  {'help.label.faq_library_empty_question','text','Why is the Build Library empty?'},
  {'help.body.faq_library_empty_answer','block','Check the scope: All Shared, or Mine (your Saved Builds and shared listings). The Current Class Only filter can limit the list to your current class; click it to show all classes. Require both DPS records lists only builds with both a Training Dummy and a Lich King record this client holds; click it to drop that requirement. The + menu puts a filter back. Updating results... means a filter change is still applying, and a gray Explore control means shared views are loading or unavailable (/nexus loading). The list shows only what this client has stored. See the Sharing topic.'},
  {'help.label.faq_before_reload_question','text','Something went wrong. What do I do before a reload?'},
  {'help.body.faq_before_reload_answer','block','Do not reload, relog or change builds first. Type /nexus report and click Copy Discord summary. The text is selected: press Ctrl+C (if it is not, click in it and press Ctrl+A first) and paste it into your report; it starts with Nexus support summary. Add your exact build (/nexus update shows it), what happened versus what you expected, and Auto ON or OFF. If reporting fails or says Not prepared, say so and send what you have. Never post the report file in public. See the Problems topic.'},
  {'help.label.faq_random_roll_leveling_question','text','Can Nexus pick Echoes while I level without a Wishlist?'},
  {'help.body.faq_random_roll_leveling_answer','block',"Yes, with Auto-pick by rarity, an optional mode. Type /nexus leveling on or /nexus leveling off; /nexus leveling alone shows whether it is ON or OFF. It picks only when no Wishlist is assigned, at levels 2 to 79, with Auto ON and its Take permission allowed. Turning it on does not turn Auto ON. It takes the highest-rarity Echo offered (the first offer on a tie), not a random one. If an offer's rarity is unknown, it waits: pick by hand. It never rerolls, banishes, freezes, spends, saves or uses Orbs, and it makes no new pick at level 80. An assigned Wishlist always uses the normal rules instead."},
 }
 -- The one count slot of the 20 (theme.menu.opacity_choice percent).
 local COUNT={['theme.menu.opacity_choice']={percent=true}}
 local MISSING={}
 for _,key in ipairs(LEGACY18) do MISSING[#MISSING+1]=key end
 for _,row in ipairs(NEW20) do MISSING[#MISSING+1]=row[1] end
 local LANGS={'frFR','deDE','esES','plPL','ptBR','ruRU'}
 local missing={};for _,key in ipairs(MISSING) do missing[key]=true end
 -- v47 (2026-11-19): one more reviewed meaning with no pack entry yet (English shown).
 MISSING[#MISSING+1]='orb.status.run_until_goal';missing['orb.status.run_until_goal']=true
 MISSING[#MISSING+1]='readout.menu.auto_manage_tomes';missing['readout.menu.auto_manage_tomes']=true
 -- 2026-11-27 (Russian auto-pick hover): the 15 meanings of the hover of
 -- Plan's Auto-pick by rarity button and chooser row, restated here apart
 -- from the data. Only ruRU holds an entry for them.
 local HOVER15={'editor.tooltip.rarity_heading','editor.tooltip.rarity_rule','editor.tooltip.rarity_state_off',
  'editor.tooltip.rarity_state_running','editor.tooltip.rarity_state_assigned','editor.tooltip.rarity_state_unknown',
  'editor.tooltip.rarity_state_level','editor.tooltip.rarity_state_no_permission','editor.tooltip.rarity_state_paused',
  'editor.tooltip.rarity_state_auto_off','editor.tooltip.rarity_state_waiting','editor.tooltip.rarity_select',
  'editor.tooltip.rarity_deselect','editor.tooltip.rarity_target_first_run','editor.tooltip.rarity_target_unknown'}
 for _,key in ipairs(HOVER15) do MISSING[#MISSING+1]=key;missing[key]=true end
 check(#LEGACY18==18 and #NEW20==20 and #HOVER15==15 and #MISSING==55,'SETUP the 18 measured legacy keys, the 20 accepted new keys, the Orb and Tome keys and the 15 hover keys')
 -- 2026-11-27 (Russian UI completion, then the auto-pick hover): ruRU alone
 -- holds a draft entry for each of the 55, so it lacks no English key and
 -- shows its own entry; the other five packs lack exactly the 55 and show
 -- the exact English.
 -- 2026-11-28 (all languages): frFR, deDE, esES, plPL and ptBR hold a draft
 -- entry for each of the 55 too, so every pack lacks no English key and shows
 -- its own entry.
 local COMPLETE={frFR=true,deDE=true,esES=true,plPL=true,ptBR=true,ruRU=true}
 for _,key in ipairs(LEGACY18) do check(type(realData[key])=='string','SETUP '..key..' is a current English key') end
 for _,row in ipairs(NEW20) do
  check(realData[row[1]]==row[3] and L.Kind(row[1])==row[2],
   'EXPECT v39: '..row[1]..' is a declared '..row[2]..' with its exact accepted English (English '..type(realData[row[1]])..', kind '..tostring(L.Kind(row[1]))..')')
 end
 for _,id in ipairs(LANGS) do
  local pack=type(realPacks)=='table' and realPacks[id] or nil
  check(type(pack)=='table' and type(pack.entries)=='table','SETUP the real '..id..' pack is loaded')
  local lacks,other,extra=0,{},0
  for key in pairs(realData) do
   if pack.entries[key]==nil then lacks=lacks+1;if not missing[key] then other[#other+1]=key end end
  end
  for key in pairs(pack.entries) do if realData[key]==nil then extra=extra+1 end end
  table.sort(other)
  if COMPLETE[id] then
   check(lacks==0 and extra==0,'EXPECT the real '..id..' pack holds every English key, with no extra key ('..lacks..' lacking; '..extra..' extra)')
  else
   check(lacks==55 and #other==0 and extra==0,'EXPECT the real '..id..' pack lacks exactly the 18 legacy, 20 new, the Orb and Tome and the 15 hover English keys and no other, with no extra key ('
    ..lacks..' lacking, other: '..table.concat(other,', ')..'; '..extra..' extra)')
  end
 end
 local function LoadReal()
  local chunk=assert(loadstring(source,'=core/Localization.lua'))
  Nexus.LocalizationEnglish,Nexus.LocalizationPacks=realData,realPacks
  local ok,err=pcall(chunk);local module=Nexus.Localization
  Nexus.Localization,Nexus.LocalizationEnglish,Nexus.LocalizationPacks=real,realData,realPacks
  assert(ok,err)
  return module
 end
 for _,id in ipairs(LANGS) do
  local m=LoadReal()
  check(m.InitializeActiveLanguage(id)==id,'SETUP '..id..' is the session language')
  local t,s=m.Text('panel.button.options')
  check(s=='candidate' and t==realPacks[id].entries['panel.button.options'],'SETUP '..id..': a dated cohort key shows the pack entry, so '..id..' is active')
  for _,key in ipairs(MISSING) do
   local english=realData[key]
   local args,shown={},{}
   for field in english:gmatch('{(%w+)}') do
    if COUNT[key] and COUNT[key][field] then args[field]={known=true,value=70};shown[field]='70'
    else args[field]='v_'..field;shown[field]='v_'..field end
   end
   local r
   if COMPLETE[id] then
    local entry=realPacks[id].entries[key]
    if next(args) then
     local want=(entry:gsub('{(%w+)}',shown))
     t,s,r=m.Format(key,args)
     check(entry~=english and t==want and s~='base' and r==nil,'EXPECT '..id..' '..key..' shows its own pack entry with its values: '..tostring(s)..' '..tostring(r))
    else
     t,s,r=m.Text(key)
     check(entry~=english and t==entry and s=='candidate' and r==nil,'EXPECT '..id..' '..key..' shows its own pack entry: '..tostring(s)..' '..tostring(r))
    end
   elseif next(args) then
    local want=(english:gsub('{(%w+)}',shown))
    t,s,r=m.Format(key,args)
    check(t==want and s=='base' and r=='missing_candidate','EXPECT '..id..' '..key..' shows its exact English (fallback): '..tostring(s)..' '..tostring(r))
   else
    t,s,r=m.Text(key)
    check(t==english and s=='base' and r=='missing_candidate','EXPECT '..id..' '..key..' shows its exact English (fallback): '..tostring(s)..' '..tostring(r))
   end
  end
 end
end

check(Nexus.Localization==real and Nexus.LocalizationEnglish==realData and Nexus.LocalizationPacks==realPacks,'GUARD real seam restored')
print('l10n_full_contract: '..checks..' checks')
