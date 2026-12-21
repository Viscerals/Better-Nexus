-- Test support (run as a script; not a test): the runtime consumer witness for
-- localization keys (Refs #147). It runs one existing fixture (the driver)
-- unchanged under LuaJIT and records, for the real TOC-loaded product code only,
-- which declared keys the product asks the real seam for and which of those it
-- then shows on a client output. tools/l10n_consumer_witness.py starts it, once
-- per driver, and reads the record it writes:
--
--   luajit tests/prototype/l10n_witness_support.lua <driver.lua> <record.tsv> [overlay.lua]
--
-- What one record proves, and only this:
--  REQUEST  the real seam (Text, Format or Resolve of an instance of
--           core/Localization.lua loaded with loadfile or dofile under a path
--           that ends in that name; each is instrumented the moment its chunk
--           has run) answered a key to a
--           caller whose nearest stack frame outside this file and outside the
--           seam file is a file one of the two product TOCs loads. A call from
--           a test file never counts.
--  MARKED   an answer taken from a pack whose every line is exactly one
--           balanced span between the marks U+00AB and U+00BB: the shape of
--           every entry of the pseudo session a driver runs itself
--           (tests/prototype/l10n_pseudo_support.lua, untouched), where each
--           answer is its English inside the marks, line by line. Neither
--           English nor a code literal has that shape. No catalog byte is
--           changed here.
--  RENDERED product code handed an observed output a text holding a balanced
--           marked span that is byte for byte one whole line of a MARKED answer
--           the seam gave that key before (for a formatted key: the rendering
--           with the arguments of that call), no other key was answered the
--           same bytes before, whoever asked, and product code asked for that
--           key before (REQUEST). Two keys with the same pseudo text are
--           therefore never told apart: neither counts. Observed outputs:
--            * a chat line (DEFAULT_CHAT_FRAME:AddMessage or print), the text
--              of a stock dropdown item (EasyMenu, UIDropDownMenu_AddButton)
--              and a text or button of the dialog StaticPopup_Show is called
--              for, each when product code makes the call (the dialog's text
--              as the client formats it: a doubled percent sign is one);
--            * the text product code gave a widget, once the widget is visible
--              and still holds that text at a later checkpoint;
--            * a GameTooltip line product code added since the last SetOwner,
--              ClearLines, Hide or other Set call that is not a layout setter,
--              once product code has shown the tooltip and, at a later
--              checkpoint, it is still shown with those lines on a visible
--              owner.
--           A checkpoint is a moment at which control is back in test code or
--           the harness, on the main thread, with no product file on the
--           calling stack, and nothing is being changed: there a widget is
--           read (GetText, IsShown, IsVisible; by the harness itself at most
--           once per clock value), a line is added to the tooltip or it is
--           shown, a tooltip method is replaced, the seam is asked, or the
--           clock is advanced or an event fired (H.Advance, H.Fire); and the
--           end of the driver. A text that is shown and hidden or replaced
--           again before the next checkpoint is therefore never counted, and
--           neither is one a test hides before it reads anything. An output
--           call from a test file never counts. A text cut short (its closing
--           mark lost) never counts.
--  LANGUAGES the first two product calls of a key in this run are repeated,
--           with their arguments, on a private second instance of the real seam
--           file loaded with the real packs: the languages in which both return
--           the pack's own entry (never the English fallback) are listed.
-- Limits. This is synthetic offline evidence of the harness model, not native
-- display, glyph, font or layout evidence. Visibility is the shown state of a
-- widget and its ancestors in the harness; anchors, alpha, size and clipping
-- are not modelled. It observes one run: a key the driver does not make the
-- product show is simply absent, which is no evidence that it has no consumer,
-- and text shown only during start-up work paced by the real clock can differ
-- between runs. A driver is trusted test code: one that itself asks the seam
-- for a key and feeds that text into product code could put that key's marked
-- text on an output (it counts only together with a separate product request of
-- the same key). LuaJIT keeps no frame for a tail call: a product function that
-- returns the seam call directly is attributed to its own caller (not counted
-- for a test caller), and a driver function that tail-calls the seam or an
-- output while product code calls it is attributed to that product code (part
-- of the trusted-driver limit); a product function that returns
-- GameTooltip:Show() directly is not seen as showing it. Outputs a driver
-- replaces wholesale (its own frame or tooltip stub) are not observed. A seam
-- instance a driver compiles from a string is not instrumented: its answers
-- are neither counted nor known to the same-bytes rule. The seam chunk a
-- driver receives from loadfile is a function of this file around the real
-- chunk (it follows setfenv); a driver that dumps or inspects it sees that. A real pack entry that is itself one whole marked
-- line has the MARKED shape; tools/l10n_consumer_witness.py therefore takes
-- RENDERED evidence only from drivers that load the pseudo-session support.
local driver, recordPath, overlayPath = arg and arg[1], arg and arg[2], arg and arg[3]
assert(type(driver)=='string' and type(recordPath)=='string',
 'usage: luajit tests/prototype/l10n_witness_support.lua <driver.lua> <record.tsv> [overlay.lua]')

local type,select,pairs,ipairs,tostring,tonumber,pcall,unpack,next=type,select,pairs,ipairs,tostring,tonumber,pcall,unpack,next
local realRawget,realRawset,getmetatable,setmetatable=rawget,rawset,getmetatable,setmetatable
local find,gsub,sub,gmatch=string.find,string.gsub,string.sub,string.gmatch
local getinfo,getupvalue=debug.getinfo,debug.getupvalue
local realLoadfile,realLoadstring,realOpen,realExit,setfenv,getfenv=loadfile,loadstring,io.open,os.exit,setfenv,getfenv
local sort,concat=table.sort,table.concat

local FORMAT_VERSION=2
local SELF=getinfo(1,'S').source
local SEAM_PATH='core/Localization.lua'
local HARNESS='tests/prototype/harness.lua'
local MAX_SITES,MAX_LANGUAGE_SAMPLES,MAX_SPANS=4,2,400000
local function norm(path) return type(path)=='string' and (gsub(path,'\\','/')) or path end
-- Any spelling of the seam file's path: its name, or a path ending in it, in
-- either case of letters.
local function SeamPath(path)
 if type(path)~='string' then return false end
 local name=string.lower(norm(path))
 return name=='core/localization.lua' or sub(name,-22)=='/core/localization.lua'
end
local function SeamSource(source) return type(source)=='string' and sub(source,1,1)=='@' and SeamPath(sub(source,2)) end
local running=coroutine.running

-- The chunk names of the files the two product TOCs load.
local PRODUCT={}
for _,toc in ipairs({'Nexus.toc','companion/NexusSupport/NexusSupport.toc'}) do
 local base=toc:match('^(.*/)') or ''
 local file=assert(realOpen(toc,'rb'));local text=file:read('*a');file:close()
 for line in gmatch(text,'[^\r\n]+') do
  if not line:match('^%s*#') and line:match('%S') then PRODUCT['@'..base..norm(line:match('^%s*(.-)%s*$'))]=true end
 end
end

-- "path:line" of the nearest frame outside this file and the seam when it is a
-- product file, else nil.
local function origin()
 for level=2,60 do
  local info=getinfo(level,'Sl')
  if not info then return nil end
  if info.what~='C' and info.source~=SELF then
   local source=norm(info.source)
   if not SeamSource(source) then
    if PRODUCT[source] then return sub(source,2)..':'..tostring(info.currentline) end
    return nil
   end
  end
 end
 return nil
end

-- No product file is running: no frame of the calling stack is a product file.
-- Only then is control back in test code or the harness (a checkpoint, below);
-- a test or harness function that product code is calling is not.
local function Idle()
 -- Another thread's stack cannot be read from inside a coroutine.
 local thread,main=running()
 if thread and not main then return false end
 for level=2,250 do
  local info=getinfo(level,'S')
  if not info then return true end
  if info.what~='C' and PRODUCT[norm(info.source)] then return false end
 end
 return false
end

-- Optional in-memory replacements of product files (controls only): a Lua file
-- returning {["ui/Help.lua"]="<path of the replacement bytes>", ...}. The
-- replacement is compiled under the product file's own chunk name.
local overlay={}
if overlayPath then overlay=assert(realLoadfile(overlayPath))();assert(type(overlay)=='table','overlay is a table') end
local function load(path,...)
 local replacement=overlay[norm(path)]
 if not replacement then return realLoadfile(path,...) end
 local file,err=realOpen(replacement,'rb');if not file then return nil,err end
 local bytes=file:read('*a');file:close()
 return realLoadstring(bytes,'@'..norm(path))
end

-- Pseudo marks (tests/prototype/l10n_pseudo_support.lua S.OPEN, S.CLOSE).
local OPEN,CLOSE='\194\171','\194\187'
-- Every balanced marked span of text, marks included, also the spans inside
-- another span. An opener without its closer gives no span.
local function Spans(text)
 local out,stack,index={},{},1
 while true do
  local o=find(text,OPEN,index,true)
  local c=find(text,CLOSE,index,true)
  if not c then break end
  if o and o<c then stack[#stack+1]=o;index=o+#OPEN
  else
   local start=stack[#stack]
   if start then stack[#stack]=nil;out[#out+1]=sub(text,start,c+#CLOSE-1) end
   index=c+#CLOSE
  end
 end
 return out
end
-- One line that is exactly one balanced span: it opens at its first byte and
-- the closer of that opener is its last bytes.
local function WholeSpan(line)
 if sub(line,1,#OPEN)~=OPEN then return false end
 local depth,index=0,1
 while true do
  local o=find(line,OPEN,index,true)
  local c=find(line,CLOSE,index,true)
  if not c then return false end
  if o and o<c then depth=depth+1;index=o+#OPEN
  else
   depth=depth-1;index=c+#CLOSE
   if depth==0 then return index>#line end
  end
 end
end
-- The lines of a MARKED answer, or nil when any line has another shape.
local function MarkedLines(text)
 local lines={}
 for line in gmatch(text..'\n','(.-)\n') do
  if not WholeSpan(line) then return nil end
  lines[#lines+1]=line
 end
 return lines
end
-- line bytes -> the keys the seam answered them for (any caller).
local owners,spanCount,saturated={},0,false

-- Private second instance of the real seam with the real packs (LANGUAGES).
local oracle
local function Oracle()
 if oracle==nil then
  oracle=false
  local env=setmetatable({Nexus={}},{__index=_G})
  local ok=pcall(function()
   for _,path in ipairs({'data/DefaultProfile.lua','data/LocalizationEnglish.lua','data/LocalizationPacks.lua',SEAM_PATH}) do
    local chunk=assert(realLoadfile(path));setfenv(chunk,env);chunk('Nexus',{})
   end
  end)
  local N=env.Nexus
  if ok and type(N.Localization)=='table' and type(N.LocalizationPacks)=='table' then
   local packs={}
   for id,pack in pairs(N.LocalizationPacks) do
    if type(id)=='string' and find(id,'^%a+$') and type(pack)=='table' and type(pack.entries)=='table' then
     packs[#packs+1]={id=id,entries=pack.entries}
    end
   end
   sort(packs,function(a,b) return a.id<b.id end)
   if #packs>0 then oracle={L=N.Localization,packs=packs} end
  end
 end
 return oracle
end

local requests={}  -- key -> {count,sites,nsites,marked,samples,languageFailed}
local refused={}   -- {key,reason,site} of a product request the seam could not answer
local refusedSeen={}
local hits={}      -- key -> {class=true}
local counters={tooltipUnshown=0,widgetUnseen=0}
local Checkpoint   -- defined below

local function Languages(row,key,arguments)
 if row.samples>=MAX_LANGUAGE_SAMPLES then return end
 row.samples=row.samples+1
 local o=Oracle()
 if not o then return end
 for _,pack in ipairs(o.packs) do
  local ok,_,source
  if arguments~=nil then ok,_,source=pcall(o.L.Format,key,arguments,pack.entries)
  else ok,_,source=pcall(o.L.Text,key,pack.entries) end
  if not ok or source~='candidate' then row.languageFailed[pack.id]=true end
 end
end

local function Request(key,text,source,reason,arguments,formatted)
 if type(key)~='string' then return end
 -- Every marked answer is remembered, whoever asked: a later output is
 -- attributed to a key only when no other key was answered the same bytes.
 local lines=source=='candidate' and type(text)=='string' and MarkedLines(text) or nil
 if lines and not saturated then
  for _,line in ipairs(lines) do
   local set=owners[line]
   if not set then
    set={};owners[line]=set;spanCount=spanCount+1
    if spanCount>MAX_SPANS then saturated=true end
   end
   set[key]=true
  end
 end
 local site=origin()
 if not site then if Idle() then Checkpoint() end;return end
 if source=='unavailable' then
  local id=key..'\0'..tostring(reason)..'\0'..site
  if not refusedSeen[id] then refusedSeen[id]=true;refused[#refused+1]={key,tostring(reason),site} end
  return
 end
 local row=requests[key]
 if not row then row={count=0,sites={},nsites=0,marked=false,samples=0,languageFailed={}};requests[key]=row end
 row.count=row.count+1
 if not row.sites[site] and row.nsites<MAX_SITES then row.sites[site]=true;row.nsites=row.nsites+1 end
 if lines then row.marked=true end
 Languages(row,key,formatted and arguments or nil)
end

-- Only a table whose three functions are compiled from the seam file is the seam.
local instrumented=setmetatable({},{__mode='k'})
local function FromSeam(fn)
 if type(fn)~='function' then return false end
 local info=getinfo(fn,'S')
 return info~=nil and SeamSource(info.source)
end
local function Instrument(L)
 if type(L)~='table' or instrumented[L] then return end
 local text,format,resolve=realRawget(L,'Text'),realRawget(L,'Format'),realRawget(L,'Resolve')
 if not (FromSeam(text) and FromSeam(format) and FromSeam(resolve)) then return end
 instrumented[L]=true
 L.Text=function(key,pack) local a,b,c=text(key,pack);Request(key,a,b,c,nil,false);return a,b,c end
 L.Format=function(key,arguments,pack) local a,b,c=format(key,arguments,pack);Request(key,a,b,c,arguments,true);return a,b,c end
 L.Resolve=function(key,pack) local a,b,c=resolve(key,pack);Request(key,a,b,c,nil,false);return a,b,c end
end

-- The keys the text shows: each marked span of it that is a line one key alone
-- was answered before, when product code asked for that key.
local function Marked(text)
 if saturated or type(text)~='string' or not find(text,OPEN,1,true) then return nil end
 local keys
 for _,span in ipairs(Spans(text)) do
  local set=owners[span]
  local key=set and next(set)
  if key and next(set,key)==nil then
   local row=requests[key]
   if row and row.marked then keys=keys or {};keys[#keys+1]=key end
  end
 end
 return keys
end
local function Hit(keys,class)
 for _,key in ipairs(keys or {}) do
  local h=hits[key];if not h then h={};hits[key]=h end
  h[class]=true
 end
end
-- An output call that shows its text at once (chat), made by product code.
local function Output(class,text)
 local keys=Marked(text)
 if keys and origin() then Hit(keys,class) end
end

-- The harness rule for IsVisible, read from the raw state.
local function Visible(region)
 for _=1,64 do
  if type(region)~='table' or not realRawget(region,'shown') then return false end
  region=realRawget(region,'parent')
  if region==nil then return true end
 end
 return false
end

-- Widget text product code set, waiting to be seen at a checkpoint.
local held=setmetatable({},{__mode='k'})   -- region -> {text,keys}
local tips=setmetatable({},{__mode='k'})   -- tooltip -> state
local liveTips=0
-- Set whenever something a checkpoint looks at may have changed (a text is
-- held, a widget is shown, hidden or reparented, a tooltip is shown), so that a
-- run of reads costs one pass.
local dirty=false
local function WidgetText(region)
 if tips[region] then return end -- a tooltip's text is a tooltip line (below)
 local text=realRawget(region,'text')
 local keys=Marked(text)
 if keys and origin() then held[region]={text=text,keys=keys};dirty=true else held[region]=nil end
end
Checkpoint=function(always)
 if not (dirty or always) then return end
 dirty=false
 for region,entry in pairs(held) do
  if realRawget(region,'text')~=entry.text then held[region]=nil
  elseif Visible(region) then Hit(entry.keys,'widget');held[region]=nil end
 end
 if liveTips>0 then
  for tip,state in pairs(tips) do
   if state.live then
    if realRawget(tip,'shown') and Visible(state.owner) then Hit(state.live,'tooltip')
    else counters.tooltipUnshown=counters.tooltipUnshown+1 end
    state.live=nil
   end
  end
  liveTips=0
 end
end
-- A widget read while no product file is running is a checkpoint. The
-- harness reads visibility between the update handlers of one clock value; of
-- its reads only the first at each clock value counts, so two handlers of the
-- same tick are one moment.
local harness,lastTick=nil,nil
local function Observed()
 local caller
 for level=3,12 do
  local info=getinfo(level,'S')
  if not info then break end
  if info.what~='C' and info.source~=SELF then caller=norm(info.source);break end
 end
 if caller=='@'..HARNESS and type(harness)=='table' then
  -- The clock value is used up by the harness's first read on an idle stack,
  -- whether or not anything was waiting then.
  local now=realRawget(harness,'now')
  if now==lastTick or not Idle() then return end
  lastTick=now
  Checkpoint()
 elseif dirty and Idle() then Checkpoint() end
end

-- Functions a driver may replace (the chat frame's AddMessage, a stock
-- global): every assigned function is wrapped once, so the observation
-- survives the replacement and a restore of an earlier value.
local wrappers=setmetatable({},{__mode='k'})
local function Wrap(value,observe)
 if type(value)~='function' or wrappers[value] then return value end
 local wrapped=function(...) observe(...);return value(...) end
 wrappers[wrapped]=value
 return wrapped
end

-- GameTooltip. Lines product code adds are collected until SetOwner,
-- ClearLines, Hide or any other Set call (the client's SetText and its item,
-- spell and unit setters replace the lines; every other Set call is treated the
-- same way, which can only lose evidence), except the frame's layout setters
-- below, which leave its lines alone. When product code shows the tooltip the
-- collected lines wait for the next checkpoint. Hide also ends the ownership,
-- as the client does.
local TIP_LAYOUT={SetPoint=true,SetAllPoints=true,SetScale=true,SetAlpha=true,SetWidth=true,SetHeight=true,
 SetSize=true,SetFrameStrata=true,SetFrameLevel=true,SetScript=true,SetParent=true,SetBackdrop=true,
 SetBackdropColor=true,SetBackdropBorderColor=true,SetMinimumWidth=true,SetPadding=true,
 SetClampedToScreen=true,SetToplevel=true,SetMovable=true,SetID=true}
local function TipMethod(name)
 return type(name)=='string' and (name=='Show' or name=='Hide' or name=='ClearLines' or name=='AddLine'
  or name=='AddDoubleLine' or (find(name,'^Set')~=nil and not TIP_LAYOUT[name]))
end
local function TipDrop(state)
 if #state.keys>0 then counters.tooltipUnshown=counters.tooltipUnshown+1 end
 if state.live then counters.tooltipUnshown=counters.tooltipUnshown+1;liveTips=liveTips-1 end
 state.keys,state.live={},nil
end
local function TipLines(state,...)
 for i=1,select('#',...) do
  for _,key in ipairs(Marked((select(i,...))) or {}) do state.keys[#state.keys+1]=key end
 end
end
local function TipObserve(tip,name,first,second)
 local state=tips[tip]
 local product=origin()~=nil
 -- Showing the tooltip or adding a line while no product file is running is a
 -- checkpoint, taken first. A call that drops lines never is one.
 if not product and (name=='Show' or name=='AddLine' or name=='AddDoubleLine') and Idle() then Checkpoint() end
 if name=='Show' then
  if product and #state.keys>0 then
   if not state.live then liveTips=liveTips+1 end
   state.live,state.keys=state.keys,{}
   dirty=true
  end
 elseif name=='AddLine' then
  if product then TipLines(state,first) end
 elseif name=='AddDoubleLine' then
  if product then TipLines(state,first,second) end
 else -- SetOwner, Hide, ClearLines and every other Set call drop the lines
  TipDrop(state)
  if name=='SetOwner' then state.owner=first
  elseif name=='Hide' then state.owner=nil
  elseif name=='SetText' and product then TipLines(state,first) end
 end
end
-- A fixture may replace a tooltip method (rawset or assignment) and may call
-- the value it read before from its replacement. Each read therefore answers a
-- function bound to the method that was current then; assigning such a function
-- back restores that method.
local tipFunctions=setmetatable({},{__mode='k'})
local function TrapTooltip(tip)
 if type(tip)~='table' or tips[tip] then return end
 local meta=getmetatable(tip)
 if type(meta)~='table' or type(meta.__index)~='function' then return end
 local state={keys={},side={},cache={},depth=0}
 tips[tip]=state
 local index=meta.__index
 -- tests/prototype/layout_geometry_support.lua reads the harness method table
 -- from this function's upvalues; keep it reachable under the same name.
 local regionMethods
 for i=1,20 do
  local name,value=getupvalue(index,i)
  if not name then break end
  if name=='regionMethods' then regionMethods=value end
 end
 local raw={}
 for name,value in next,tip do if TipMethod(name) then raw[name]=value end end
 for name,value in pairs(raw) do state.side[name]=value;realRawset(tip,name,nil) end
 local function Method(name)
  local target=state.side[name]
  local cached=state.cache[name]
  if cached and cached.target==target then return cached.fn end
  -- Only the outermost call of a tooltip method is observed: a hook the
  -- product installs around a method calls the method again from inside.
  local fn=function(self,...)
   local outer=state.depth==0
   if outer then TipObserve(tip,name,...) end
   local call=target
   if call==nil then call=index(tip,name) end
   if call==nil then return end
   state.depth=state.depth+1
   local results={pcall(call,self,...)}
   state.depth=state.depth-1
   if not results[1] then error(results[2],0) end
   return unpack(results,2,table.maxn(results))
  end
  tipFunctions[fn]={tip=tip,target=target}
  state.cache[name]={target=target,fn=fn}
  return fn
 end
 state.assign=function(name,value)
  local known=tipFunctions[value]
  if known and known.tip==tip then value=known.target end
  state.side[name]=value
 end
 meta.__index=function(t,k)
  if t==tip and TipMethod(k) then return Method(k) end
  if regionMethods and regionMethods[k]~=nil then return regionMethods[k] end
  return index(t,k)
 end
 meta.__newindex=function(t,k,v)
  if t==tip and TipMethod(k) then
   if Idle() then Checkpoint() end
   state.assign(k,v)
  else realRawset(t,k,v) end
 end
end
rawset=function(t,k,v)
 local state=tips[t]
 if state and TipMethod(k) then
  if Idle() then Checkpoint() end
  state.assign(k,v);return t
 end
 return realRawset(t,k,v)
end
rawget=function(t,k)
 local state=tips[t]
 if state and TipMethod(k) then
  if Idle() then Checkpoint() end
  return state.side[k]
 end
 return realRawget(t,k)
end

local function MenuItems(items,depth)
 if type(items)~='table' or depth>8 then return end
 for _,item in ipairs(items) do
  if type(item)=='table' then
   Hit(Marked(realRawget(item,'text')),'menu')
   MenuItems(realRawget(item,'menuList'),depth+1)
  end
 end
end
-- Stock globals a fixture or the harness defines; each assigned function is
-- observed. They live beside the global table so every assignment is seen.
local OBSERVED={
 print=function(...) if origin() then for i=1,select('#',...) do Hit(Marked((select(i,...))),'chat') end end end,
 EasyMenu=function(items) if origin() then MenuItems(items,0) end end,
 UIDropDownMenu_AddButton=function(info) if origin() then MenuItems({info},0) end end,
 StaticPopup_Show=function(which)
  local dialog=type(StaticPopupDialogs)=='table' and StaticPopupDialogs[which]
  if type(dialog)=='table' and origin() then
   -- The client formats the dialog's text (a doubled percent sign is one
   -- sign on screen); its buttons are shown as they are.
   local text=realRawget(dialog,'text')
   if type(text)=='string' then Hit(Marked((gsub(text,'%%%%','%%'))),'popup') end
   for _,field in ipairs({'button1','button2','button3'}) do Hit(Marked(realRawget(dialog,field)),'popup') end
  end
 end,
}
local shadow={}
for name,observe in pairs(OBSERVED) do
 shadow[name]=Wrap(realRawget(_G,name),observe);realRawset(_G,name,nil)
end
setmetatable(_G,{
 __index=function(_,k) return shadow[k] end,
 __newindex=function(t,k,v)
  if OBSERVED[k] then shadow[k]=Wrap(v,OBSERVED[k]) else realRawset(t,k,v) end
 end})

local function InstrumentHarness(H)
 local meta=getmetatable(UIParent)
 local methods
 for i=1,20 do
  local name,value=getupvalue(meta.__index,i)
  if not name then break end
  if name=='regionMethods' then methods=value end
 end
 assert(type(methods)=='table','harness region methods')
 -- Text setters: the text is held for the next checkpoint. A call that
 -- changes what is shown is never a checkpoint itself (a product function may
 -- end with it as a tail call, which leaves no product frame to see).
 for _,name in ipairs({'SetText','SetFormattedText','Insert'}) do
  local method=methods[name]
  methods[name]=function(self,...) local r=method(self,...);WidgetText(self);return r end
 end
 for _,name in ipairs({'GetText','IsShown','IsVisible'}) do
  local method=methods[name]
  methods[name]=function(self,...) Observed();return method(self,...) end
 end
 for _,name in ipairs({'Show','Hide','SetParent'}) do
  local method=methods[name]
  methods[name]=function(self,...) dirty=true;return method(self,...) end
 end
 harness,lastTick=H,nil
 if type(H)=='table' then
  for _,name in ipairs({'Advance','Fire'}) do
   local fn=realRawget(H,name)
   if type(fn)=='function' then H[name]=function(...) if Idle() then Checkpoint() end;return fn(...) end end
  end
 end
 TrapTooltip(GameTooltip)
 local chat=DEFAULT_CHAT_FRAME
 if type(chat)=='table' and getmetatable(chat)==nil then
  local function observe(_,line) Output('chat',line) end
  local current=Wrap(realRawget(chat,'AddMessage'),observe)
  realRawset(chat,'AddMessage',nil)
  setmetatable(chat,{
   __index=function(_,k) if k=='AddMessage' then return current end end,
   __newindex=function(t,k,v) if k=='AddMessage' then current=Wrap(v,observe) else realRawset(t,k,v) end end})
 end
end

-- Loader hooks. A seam chunk is handed out as a function that runs the real
-- chunk in whatever environment its caller gave that function and instruments
-- the instance the moment the chunk has run, before any other code can ask it.
local function SeamChunk(chunk)
 local proxy
 proxy=function(...)
  setfenv(chunk,getfenv(proxy))
  local results={chunk(...)}
  local env=getfenv(chunk)
  local N=type(env)=='table' and env.Nexus
  Instrument(type(N)=='table' and N.Localization or nil)
  return unpack(results)
 end
 return proxy
end
loadfile=function(path,...)
 local chunk,err=load(path,...)
 if chunk and SeamPath(path) then return SeamChunk(chunk) end
 return chunk,err
end
dofile=function(path)
 local chunk=assert(load(path))
 local name=norm(path)
 if SeamPath(path) then return SeamChunk(chunk)() end
 local results={chunk()}
 if name==HARNESS then InstrumentHarness(results[1]) end
 return unpack(results)
end

local written=false
local function Write(status,message)
 if written then return end
 written=true
 Checkpoint(true)
 for _ in pairs(held) do counters.widgetUnseen=counters.widgetUnseen+1 end
 local out={}
 -- A field never holds a control byte, so no value can forge a row or a column.
 local function line(...)
  local fields={...}
  for i=1,#fields do fields[i]=gsub(tostring(fields[i]),'%c',' ') end
  out[#out+1]=concat(fields,'\t')
 end
 line('WITNESS',FORMAT_VERSION)
 line('DRIVER',norm(driver))
 line('STATUS',status,message or '')
 line('SESSION',spanCount,saturated and 1 or 0,counters.tooltipUnshown,counters.widgetUnseen)
 local o=Oracle()
 local ids={}
 for _,pack in ipairs(o and o.packs or {}) do ids[#ids+1]=pack.id end
 line('PACKS',concat(ids,','))
 local keys={}
 for key in pairs(requests) do keys[#keys+1]=key end
 sort(keys)
 for _,key in ipairs(keys) do
  local row=requests[key]
  local sites,languages={},{}
  for site in pairs(row.sites) do sites[#sites+1]=site end
  sort(sites)
  for _,pack in ipairs(o and o.packs or {}) do
   if not row.languageFailed[pack.id] then languages[#languages+1]=pack.id end
  end
  line('R',key,row.count,row.marked and 1 or 0,concat(languages,','),concat(sites,','))
  if hits[key] then
   local classes={}
   for class in pairs(hits[key]) do classes[#classes+1]=class end
   sort(classes)
   line('S',key,concat(classes,','))
  end
 end
 for _,row in ipairs(refused) do line('U',row[1],row[2],row[3]) end
 line('END')
 local file=assert(realOpen(recordPath,'wb'))
 file:write(concat(out,'\n'),'\n');file:close()
end
os.exit=function(code,...)
 Write((code==nil or code==0 or code==true) and 'ok' or 'error','driver exit '..tostring(code))
 return realExit(code,...)
end

-- The driver sees the arguments a plain `luajit <driver>` run gives it.
arg={[0]=driver}
local chunk,loadError=realLoadfile(driver)
if not chunk then Write('error',loadError);error(loadError,0) end
local ok,err=pcall(chunk)
Write(ok and 'ok' or 'error',err)
if not ok then error(err,0) end
