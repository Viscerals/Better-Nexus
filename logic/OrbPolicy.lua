-- EchoWeaver single-Orb policy (source, target and fallback rules).
-- No gameplay calls. Nexus keeps rolled and permanent roles and exact quality.
Nexus=Nexus or {}
local P={name="EchoWeaver Orb policy"};Nexus.OrbPolicy=P
local function key(id,q) return tostring(id)..":"..tostring(q) end
P.Key=key
local function integer(n,min) return type(n)=="number" and n==math.floor(n) and n<math.huge and n>=(min or 0) end
local OR_BETTER_MAX_QUALITY = 2 -- Rare
local function rowGroup(s,id)
    local row=s and s.catalog and s.catalog[id]
    if type(row)~="table" then return nil end
    if row.group~=nil then return row.group end
    if integer(row.groupId,1) then return "g:"..tostring(row.groupId) end
    return "s:"..tostring(id)
end
function P.Normalize(entries)
    if type(entries)~="table" or #entries<1 or #entries>170 then return nil,"Choose a resolved Wishlist first." end
    local targets,byKey,ordinary,locks={}, {},0,0
    for _,e in ipairs(entries) do
        if type(e)~="table" or not integer(e.spellId,1) or not integer(e.quality,0)
            or e.quality>255 or not integer(e.stacks or 1,1) then return nil,"The target list is invalid." end
        local n=e.stacks or 1;local role=e.locked==true and "permanent" or "rolled"
        local orBetter=role=="rolled" and e.orBetter==true and (e.quality==0 or e.quality==1)
        local k=key(e.spellId,e.quality)..":"..role..(orBetter and ":ob" or "")
        local t=byKey[k]
        if t then t.copies=t.copies+n else
            t={spellId=e.spellId,quality=e.quality,copies=n,role=role,key=key(e.spellId,e.quality),
                orBetter=orBetter or nil}
            targets[#targets+1]=t;byKey[k]=t
        end
        if role=="permanent" then locks=locks+n else ordinary=ordinary+n end
    end
    if ordinary>79 or locks>6 then return nil,"Targets exceed 79 rolled and 6 locked copies. Confirm the locked targets in the Wishlist editor." end
    return targets
end
function P.Progress(targets,s)
    local result={items={},remaining=0,permanentMissing=0,rolledMissing=0,targetSet={},reserved={}}
    local pool,poolEntries={},{}
    for k,count in pairs(s and s.granted or {}) do
        if integer(count,1) then
            pool[k]=count
            local id,q=k:match("^(%d+):(%d+)$");id,q=tonumber(id),tonumber(q)
            if id and q then
                poolEntries[#poolEntries+1]={key=k,spellId=id,quality=q,group=rowGroup(s,id)}
            end
        end
    end
    table.sort(poolEntries,function(a,b)
        if a.quality~=b.quality then return a.quality<b.quality end
        return a.spellId<b.spellId
    end)
    local allocated,exactIdx,obIdx={}, {},{}
    for i,t in ipairs(targets or {}) do
        if t.role=="permanent" then
            allocated[i]=math.min(t.copies,(s and s.locked and s.locked[t.key]) or 0)
        elseif t.orBetter then
            allocated[i]=0;obIdx[#obIdx+1]=i
        else
            allocated[i]=0;exactIdx[#exactIdx+1]=i
        end
    end
    local function allocate(i,k)
        local t=targets[i]
        local avail=pool[k] or 0
        local need=t.copies-allocated[i]
        if avail<=0 or need<=0 then return end
        local take=math.min(need,avail)
        pool[k]=avail-take
        allocated[i]=allocated[i]+take
        result.reserved[k]=(result.reserved[k] or 0)+take
    end
    -- Pass 0: unmet permanent (locked) targets reserve exact granted copies first,
    -- so rolled targets cannot count a copy reserved for locking. Permanent
    -- progress itself still counts locked ownership only (allocated[i]).
    for i,t in ipairs(targets or {}) do
        if t.role=="permanent" then
            local unmet=t.copies-allocated[i]
            local avail=pool[t.key] or 0
            if unmet>0 and avail>0 then
                local take=math.min(unmet,avail)
                pool[t.key]=avail-take
                result.reserved[t.key]=(result.reserved[t.key] or 0)+take
            end
        end
    end
    -- Pass 1: exact rolled targets first.
    for _,i in ipairs(exactIdx) do allocate(i,targets[i].key) end
    -- Pass 2: "or better" rolled targets from their own exact rarity next.
    for _,i in ipairs(obIdx) do allocate(i,targets[i].key) end
    -- Pass 3: remaining "or better" rolled targets from higher-rarity siblings up to Rare.
    table.sort(obIdx,function(a,b)
        local ta,tb=targets[a],targets[b]
        if ta.quality~=tb.quality then return ta.quality>tb.quality end
        if ta.spellId~=tb.spellId then return ta.spellId<tb.spellId end
        return a<b
    end)
    for _,i in ipairs(obIdx) do
        local t=targets[i]
        if allocated[i]<t.copies then
            local grp=rowGroup(s,t.spellId)
            if grp~=nil then
                for _,cand in ipairs(poolEntries) do
                    if allocated[i]>=t.copies then break end
                    if cand.key~=t.key and cand.group==grp and cand.quality>t.quality
                        and cand.quality<=OR_BETTER_MAX_QUALITY then
                        allocate(i,cand.key)
                    end
                end
            end
        end
    end
    for i,t in ipairs(targets or {}) do
        local held=allocated[i] or 0
        local missing=math.max(0,t.copies-held)
        local e={spellId=t.spellId,quality=t.quality,copies=t.copies,key=t.key,role=t.role,
            orBetter=t.orBetter,owned=held,missing=missing}
        result.items[#result.items+1]=e
        result.targetSet[t.key]=true
        if t.role=="permanent" then result.permanentMissing=result.permanentMissing+missing
        else result.rolledMissing=result.rolledMissing+missing end
    end
    result.remaining=result.rolledMissing+result.permanentMissing
    return result
end
function P.Sources(targets,s,excluded)
    local progress=P.Progress(targets,s)
    local needed,groups,qualities={},{},{}
    for k,n in pairs(progress.reserved or {}) do needed[k]=(needed[k] or 0)+n end
    for k,count in pairs(s.granted or {}) do
        local id,q=k:match("^(%d+):(%d+)$");id,q=tonumber(id),tonumber(q)
        local row=s.catalog[id]
        if row and count>0 then
            if qualities[id] and qualities[id]~=q then qualities[id]=false
            elseif qualities[id]==nil then qualities[id]=q end
            local group=groups[row.group] or {};groups[row.group]=group
            group[#group+1]={key=k,spellId=id,quality=q,name=row.name,group=row.group,
                count=count,excess=math.max(0,count-(needed[k] or 0)),excluded=excluded and excluded[k]==true,
                sourceAvailable=row.sourceAvailable}
        end
    end
    local sources={}
    for _,g in pairs(groups) do
        table.sort(g,function(a,b)if a.quality~=b.quality then return a.quality<b.quality end;return a.spellId<b.spellId end)
        -- The game may remove the lowest owned quality in a family. Never jump
        -- over a protected low-quality copy to authorize a seemingly safe higher one.
        local first=g[1]
        if first and first.excess>0 and not first.excluded and first.sourceAvailable~=false then
            -- Passing only an ID cannot disambiguate locked/unlocked copies of
            -- that same identity on an undocumented client. Conservatively exclude it.
            local anyLocked=false
            for k,n in pairs(s.locked or {}) do if n>0 and tonumber(k:match("^(%d+):"))==first.spellId then anyLocked=true end end
            -- ConfirmSpend accepts only an ID. Multiple owned qualities of
            -- that ID cannot be approved by guessing which one it consumes.
            if not anyLocked and qualities[first.spellId]~=false then sources[#sources+1]=first end
        end
    end
    table.sort(sources,function(a,b)
        if a.quality~=b.quality then return a.quality<b.quality end
        if a.name~=b.name then return a.name<b.name end
        return a.spellId<b.spellId
    end)
    return sources
end
function P.Decide(board,progress,s,allowRecycle,excluded)
    local offered={}
    for i,c in ipairs(board or {}) do
        if c.selectable~=false then offered[key(c.spellId,c.quality)]=offered[key(c.spellId,c.quality)] or {index=i,card=c} end
    end
    -- Pass 1: exact rolled targets first.
    for _,t in ipairs(progress.items or {}) do
        local c=t.role=="rolled" and not t.orBetter and t.missing>0 and offered[t.key]
        if c and s.catalog[t.spellId] and s.catalog[t.spellId].available and not (excluded and excluded[t.key]) then
            return {kind="TARGET",index=c.index,key=t.key,spellId=t.spellId,quality=t.quality}
        end
    end
    -- Pass 2: "or better" rolled targets, preferring the highest eligible rarity on the board (up to Rare).
    for _,t in ipairs(progress.items or {}) do
        if t.role=="rolled" and t.orBetter and t.missing>0 then
            local grp=rowGroup(s,t.spellId)
            local best
            for i,c in ipairs(board or {}) do
                if c.selectable~=false then
                    local ck=key(c.spellId,c.quality)
                    local crow=s.catalog and s.catalog[c.spellId]
                    if crow and crow.available and not (excluded and excluded[ck]) then
                        local match = ck==t.key or (grp~=nil and rowGroup(s,c.spellId)==grp
                            and integer(c.quality,0) and c.quality>t.quality
                            and c.quality<=OR_BETTER_MAX_QUALITY)
                        if match and (not best or c.quality>best.quality) then
                            best={kind="TARGET",index=i,key=ck,spellId=c.spellId,quality=c.quality}
                        end
                    end
                end
            end
            if best then return best end
        end
    end
    if allowRecycle then
        local function protectedByOrBetter(c)
            if not integer(c.quality,0) or c.quality>OR_BETTER_MAX_QUALITY then return false end
            local cgrp=rowGroup(s,c.spellId)
            if cgrp==nil then return false end
            for _,t in ipairs(progress.items or {}) do
                if t.role=="rolled" and t.orBetter and c.quality>t.quality
                    and rowGroup(s,t.spellId)==cgrp then
                    return true
                end
            end
            return false
        end
        for i,c in ipairs(board or {}) do
            local k=key(c.spellId,c.quality);local row=s.catalog[c.spellId]
            local own=(s.granted[k] or 0)+(s.locked[k] or 0)
            if c.selectable~=false and row and row.available and not progress.targetSet[k]
                and not protectedByOrBetter(c)
                and not (excluded and excluded[k]) and own<(row.maxStack or 1) then
                return {kind="RECYCLE",index=i,key=k,spellId=c.spellId,quality=c.quality}
            end
        end
    end
    return nil,"No safe target or approved recyclable offer. Resolve the offer manually."
end
function P.SingleGain(before,removed,after)
    local expected={};for k,v in pairs(before or {}) do expected[k]=v end
    if not expected[removed] or expected[removed]<1 then return nil,"MISMATCH" end
    expected[removed]=expected[removed]-1
    local sum,result,seen=0,nil,{}
    for k,v in pairs(expected) do
        local d=(after[k] or 0)-v;seen[k]=true
        if d<0 then return nil,"MISMATCH" end
        if d>0 then sum=sum+d;result=k end
    end
    for k,v in pairs(after or {}) do if not seen[k] then
        if not integer(v,0) then return nil,"MISMATCH" end
        sum=sum+v;if v>0 then result=k end
    end end
    if sum==0 then return nil,"WAIT" end
    if sum~=1 then return nil,"MISMATCH" end
    return result,"CONFIRMED"
end
