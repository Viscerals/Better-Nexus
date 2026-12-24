-- Nexus: tests/prototype/russian_catalog_complete.lua
-- The Russian pack against the reviewed English catalog, through the runtime
-- loader (core/Localization.lua), and the Wishlist editor's instruction line.
--
-- 1. The Russian pack holds an accepted entry for every English key: the 40
--    meanings it lacked until this change (Auto-pick by rarity, the compact hub
--    names, the offers heading and "wrong quality", auto-pick by rarity, the
--    background opacity menu, sixteen FAQ texts, the Orb Start line and the
--    Tome checkbox) are listed here as literals, apart from the data. In a
--    Russian session each resolves from the pack, not from the English base,
--    with its placeholders filled; in an English session each is the exact
--    English. The other five packs were not part of that change; since
--    2026-11-28 each of them holds an accepted entry for every English key
--    too, which is all this file checks of them.
-- 2. The editor's instruction line (editor.label.list_header) is one unbounded
--    line from x=34 beside the "Selected Echoes" heading at x=674, above the
--    600-wide catalog (ui/WishlistRenderer.lua). In the bundled PT Sans face
--    of a Russian session the former Russian wording was wider than the
--    English line is in that face, and ran into the heading in the client at
--    a 75% scale. The wording is now no wider than the English line in the
--    same face, measured from the font's own advance widths.
--
-- Offline evidence only: the advance widths are the font file's, not the
-- client's rendering (hinting and pixel rounding are the client's), and the
-- wording is a draft like the rest of the pack. That the line clears the
-- heading in the client is native evidence this test cannot give.
local failures={}
local function check(ok,what,detail)
 if not ok then failures[#failures+1]=what..(detail~=nil and (' ('..tostring(detail)..')') or '') end
end

local function Load(language)
 Nexus=nil
 dofile('data/DefaultProfile.lua')
 dofile('data/LocalizationEnglish.lua')
 dofile('data/LocalizationPacks.lua')
 dofile('core/Localization.lua')
 local L=Nexus.Localization
 if language then L.InitializeActiveLanguage(language) end
 return L
end

-- The 40 meanings: key, then for a template a sample value per field.
local ADDED={
 {'command.chat.reference_random_roll',{command='/nexus leveling',rule='RULE7',limits='LIMITS7'}},
 {'command.chat.reference_random_roll_limits'},
 {'command.chat.reference_random_roll_rule'},
 {'readout.body.scope_random_roll',{value='VALUE7',rule='RULE7',limits='LIMITS7',command='/nexus leveling'}},
 {'readout.body.scope_random_roll_limits'},
 {'readout.body.scope_random_roll_rule'},
 {'readout.menu.random_roll',{value='VALUE7',rule='RULE7',limits='LIMITS7'}},
 {'readout.menu.random_roll_limits'},
 {'readout.menu.random_roll_rule'},
 {'panel.button.hub_builds'},
 {'panel.button.hub_wishlist'},
 {'panel.heading.your_offers'},
 {'panel.label.offer_wrong_quality'},
 {'panel.value.wishlist_rarity_mode',{state='STATE7'}},
 {'editor.button.rarity_mode'},
 {'editor.chat.manage_restored_from_first_run',{name='NAME7',slot='3',state='STATE7'}},
 {'editor.menu.rarity_mode'},
 {'editor.menu.rarity_mode_state',{state='STATE7'}},
 {'theme.menu.opacity_choice',{percent=75}},
 {'theme.menu.opacity_default'},
 {'theme.menu.unknown_opacity',{value='VALUE7'}},
 {'theme.tooltip.opacity'},
 {'help.label.faq_echo_not_counted_question'},
 {'help.body.faq_echo_not_counted_answer'},
 {'help.label.faq_orb_start_maximum_question'},
 {'help.body.faq_orb_start_maximum_answer'},
 {'help.label.faq_orb_blocked_question'},
 {'help.body.faq_orb_blocked_answer'},
 {'help.label.faq_auto_replace_build_question'},
 {'help.body.faq_auto_replace_build_answer'},
 {'help.label.faq_hidden_panel_reload_question'},
 {'help.body.faq_hidden_panel_reload_answer'},
 {'help.label.faq_library_empty_question'},
 {'help.body.faq_library_empty_answer'},
 {'help.label.faq_before_reload_question'},
 {'help.body.faq_before_reload_answer'},
 {'help.label.faq_random_roll_leveling_question'},
 {'help.body.faq_random_roll_leveling_answer'},
 {'orb.status.run_until_goal'},
 {'readout.menu.auto_manage_tomes'},
}
-- A slash command of the English text must stand unchanged in the Russian.
local COMMANDS={'/nexus leveling on','/nexus leveling off','/nexus panel','/nexus report','/nexus update','/nexus loading'}

local function Show(L,row)
 local key,arguments=row[1],row[2]
 if arguments then
  local sample={}
  for field,value in pairs(arguments) do sample[field]=type(value)=='number' and L.Count(value) or value end
  return L.Format(key,sample)
 end
 return L.Text(key)
end

-- English session: the exact English base, nothing from a pack.
local english={}
do
 local L=Load('enUS')
 check(#ADDED==40,'fixture: the 40 added meanings',#ADDED)
 -- (4132 since the 15 meanings of the auto-pick hover joined the same day; the
 -- Russian pack holds those too, checked below against every English key and
 -- shown in tests/prototype/rarity_tooltip_russian.lua.)
 -- (4175 since the 43 meanings of the auto-pick choice joined on 2026-11-28.)
 -- (4281 since the 106 reachable-English meanings joined on 2026-11-30.)
 -- (4279 since the retired "I already have a Saved Build" Welcome row, 2026-12-02.)
-- Six unused changelog keys were retired in the 9906 review, leaving 4272;
-- Settings added three and retired four; Orbs added eight; Reference retired eight (4271);
-- the seven of Community Builds on request make 4278; the four of the
-- recent Library list make 4282; the Reference's short topics retire 3
-- and add 16: 4295; the Share minimum text makes 4296; per-Echo or-better adds 7: 4303;
-- its three save lines make 4306; the support copy adds 3: 4309; one support entry adds 1 and retires 3: 4307; the free-pick credit adds 1: 4308.
check(#L.Keys()==4308,'fixture: the English catalog holds its 4308 keys',#L.Keys())
 for _,row in ipairs(ADDED) do
  local text,source,reason=Show(L,row)
  check(L.Has(row[1]) and (source=='base' or source=='template') and reason==nil,
   'english: '..row[1]..' is the English base',tostring(source)..' / '..tostring(reason))
  check(type(text)=='string' and not text:find('[\208\209]'),'english: '..row[1]..' holds no Cyrillic')
  english[row[1]]=text
 end
 english.header=L.Text('editor.label.list_header')
end

-- Russian session.
local russianHeader
do
 local L=Load('ruRU')
 local facts=L.Diagnostics()
 check(facts.language.active=='ruRU','russian: the session language',facts.language.active)
 local rows={}
 for _,row in ipairs(facts.packs.rows) do rows[row.id]=row end
 check(rows.ruRU and rows.ruRU.accepted==#L.Keys() and rows.ruRU.rejected==0,
  'russian: the pack holds an accepted entry for every English key',
  rows.ruRU and (rows.ruRU.accepted..' accepted, '..rows.ruRU.rejected..' rejected of '..#L.Keys()))
 for _,id in ipairs({'frFR','deDE','esES','plPL','ptBR'}) do
  -- (2026-11-28: each of the other five packs holds every English key too.)
  check(rows[id] and rows[id].accepted==#L.Keys() and rows[id].rejected==0,
   id..': the pack holds an accepted entry for every English key',rows[id] and rows[id].accepted)
 end
 for _,row in ipairs(ADDED) do
  local key=row[1]
  local text,source,reason=Show(L,row)
  check(type(text)=='string' and text:find('[\208\209]') and text~=english[key] and reason==nil
   and source~='base' and source~='unavailable',
   'russian: '..key..' is shown in Russian from the pack',tostring(source)..' / '..tostring(reason))
  if type(text)=='string' then
   for _,value in pairs(row[2] or {}) do
    check(text:find(tostring(value),1,true)~=nil,'russian: '..key..' shows its value '..tostring(value))
   end
   for _,command in ipairs(COMMANDS) do
    if english[key]:find(command,1,true) then
     check(text:find(command,1,true)~=nil,'russian: '..key..' keeps '..command)
    end
   end
  end
 end
 local text,source=L.Text('editor.label.list_header')
 check(source~='base' and type(text)=='string' and text:find('79',1,true) and text:find('6',1,true)
  and text:find('85',1,true) and text:find('+ / -',1,true) and text:find('Echo',1,true),
  'russian: the instruction line keeps its numbers, + / - and Echo',text)
 russianHeader=text
end

-- The advance width of a UTF-8 text in the bundled face, in font units
-- (cmap format 4, hmtx). nil for a character the face does not map.
local function Advance(path)
 local file=assert(io.open(path,'rb'))
 local data=file:read('*a')
 file:close()
 local function u16(at) local a,b=data:byte(at+1,at+2);return a*256+b end
 local function u32(at) return u16(at)*65536+u16(at+2) end
 local tables={}
 for index=0,u16(4)-1 do
  local at=12+16*index
  tables[data:sub(at+1,at+4)]=u32(at+8)
 end
 local metrics,hmtx=u16(tables.hhea+34),tables.hmtx
 local map={}
 local cmap=tables.cmap
 for index=0,u16(cmap+2)-1 do
  local record=cmap+4+8*index
  local at=cmap+u32(record+4)
  if u16(record)==3 and u16(at)==4 then
   local count=u16(at+6)/2
   local ends,starts,deltas,ranges=at+14,at+16+2*count,at+16+4*count,at+16+6*count
   for segment=0,count-1 do
    local first,last=u16(starts+2*segment),u16(ends+2*segment)
    local delta,range=u16(deltas+2*segment),u16(ranges+2*segment)
    for code=first,math.min(last,65534) do
     local glyph
     if range==0 then glyph=(code+delta)%65536
     else
      glyph=u16(ranges+2*segment+range+2*(code-first))
      if glyph~=0 then glyph=(glyph+delta)%65536 end
     end
     if glyph~=0 then map[code]=glyph end
    end
   end
  end
 end
 return function(text)
  local total,at=0,1
  while at<=#text do
   local a=text:byte(at)
   local code,size
   if a<128 then code,size=a,1
   elseif a<224 then code,size=(a-192)*64+(text:byte(at+1)-128),2
   else code,size=(a-224)*4096+(text:byte(at+1)-128)*64+(text:byte(at+2)-128),3 end
   local glyph=map[code]
   if not glyph then return nil,code end
   total=total+u16(hmtx+4*math.min(glyph,metrics-1))
   at=at+size
  end
  return total
 end,u16(tables.head+18)
end

do
 local Width,unitsPerEm=Advance('third_party/PTSans/PT_Sans-Web-Regular.ttf')
 local russian,missing=Width(russianHeader)
 local englishWidth=Width(english.header)
 check(russian~=nil,'the bundled face maps every character of the Russian instruction line',missing)
 check(englishWidth~=nil and unitsPerEm>0,'fixture: the English instruction line is measured in the bundled face')
 if russian and englishWidth then
  check(russian<=englishWidth,'the Russian instruction line is no wider than the English one in the bundled face',
   russian..' > '..englishWidth..' font units')
 end
 -- The former Russian wording, as a control of the measure: it was wider.
 local former=Width('\208\146\209\139\208\177\208\181\209\128\208\184\209\130\208\181 \208\180\208\190 79 \208\178\209\139\208\191\208\176\208\178\209\136\208\184\209\133 \208\186\208\190\208\191\208\184\208\185 + 6 \208\183\208\176\208\186\209\128\208\181\208\191\208\187\209\145\208\189\208\189\209\139\209\133 \208\186\208\190\208\191\208\184\208\185 Echo (\208\178\209\129\208\181\208\179\208\190 85). + / - \208\188\208\181\208\189\209\143\209\142\209\130 \209\135\208\184\209\129\208\187\208\190 \208\183\208\176\208\191\209\128\208\190\209\136\208\181\208\189\208\189\209\139\209\133 \208\186\208\190\208\191\208\184\208\185.')
 check(former and englishWidth and former>englishWidth,'control: the former Russian wording was wider than the English line',former)
end

if #failures>0 then
 io.stderr:write('russian_catalog_complete: '..#failures..' failure(s)\n - '..table.concat(failures,'\n - ')..'\n')
 os.exit(1)
end
print('russian_catalog_complete: ok')
