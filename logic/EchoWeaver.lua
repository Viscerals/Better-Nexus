-- Nexus: EchoWeaver, the internally maintained ordinary-Wishlist rolling
-- engine (Take, Freeze, Banish, Reroll decisions for one board).
-- No WoW API calls, saved-state writes, or predicted Snapshot guarantees here.
Nexus = Nexus or {}
local EchoWeaver = { name = "EchoWeaver" }
Nexus.EchoWeaver = EchoWeaver

local function Integer(value, minimum)
    return type(value) == "number" and value == math.floor(value)
        and value > -math.huge and value < math.huge and value >= (minimum or 0)
end
local function Count(value)
    return Integer(value, 0) and value or 0
end
local function Block(reason)
    return {action="BLOCKED", reasonCode=reason, strategyKind="WISHLIST_RANDOM"}
end
local function Frozen(c)
    return c.frozen == true or c.isFrozen == true or c.isCarried == true
        or c.justFrozen == true
end

-- Deliberate Nexus rules on top of the base strategy. Each one is an explicit
-- input option of EchoWeaver.Decide. Without the option, EchoWeaver.Decide
-- keeps the base decision. DecideNexus passes this table. See
-- docs/ROLLING_ORB_REVIEW_EADFF8A.md for the fixtures and the trade-offs.
EchoWeaver.NEXUS_POLICY = {
    -- R3: a requested Echo whose exact count is already met does not stop a
    -- permitted Reroll. Only an Echo that is still needed does.
    rerollIgnoresSatisfiedTargets = true,
    -- R5: do not Freeze a copy that the next selection makes surplus: another
    -- selectable copy of the same Echo is on the board and one copy is needed.
    freezeMustStayNeeded = true,
}

-- Normalized pure policy with a fixed action order and fixed tie breakers.
-- Runtime-specific safety differences belong in the adapter below, never in
-- hidden re-scoring after this function returns.
function EchoWeaver.Decide(input)
    if type(input) ~= "table" then return Block("INVALID_WISHLIST_STATE") end
    local obj, board = input.objective, input.board
    if type(obj) ~= "table" or type(obj.requestedCounts) ~= "table"
        or type(obj.outstandingCounts) ~= "table" then
        return Block("INVALID_WISHLIST_STATE")
    end
    local left = input.remainingPicks
    if not Integer(left, 0) then return Block("INVALID_WISHLIST_STATE") end
    if type(board) ~= "table" or type(board.choices) ~= "table" then
        return Block("INVALID_BOARD")
    end
    local total = obj.outstandingTotal
    if not Integer(total, 0) then
        total = 0
        for id in pairs(obj.requestedCounts) do total = total + Count(obj.outstandingCounts[id]) end
    end
    local pressure = total == 0 and "COMPLETE"
        or ((left <= 6 or total >= left) and "HIGH")
        or ((left <= 18 or total * 3 >= left) and "MEDIUM") or "LOW"
    local cap, resources = board.capabilities or {}, input.resources or board.resources or input
    local special = (board.boardType == "ORB_LOST_MEMORIES" or board.isOrb == true)
    local pending = cap.pending == true or input.pending == true or input.pendingAction ~= nil
    local canSelect = cap.canSelect ~= false
    local canBanish = cap.canBanish ~= false and not special and not pending
    local canFreeze = cap.canFreeze ~= false and not special and not pending
    local canReroll = input.commonBoardRerollEnabled == true and cap.canReroll == true
        and board.twoFrozenRerollProhibited ~= true and not special and not pending
    local legal, wanted, held, disposable = {}, {}, {}, {}
    local anyRequested, forbiddenSelectable = false, false
    local anyOutstanding = false
    local policy = type(input.policy) == "table" and input.policy or {}
    for i = 1, 3 do
        local raw = board.choices[i]
        if type(raw) ~= "table" then return Block("INVALID_BOARD") end
        local id = raw.echoID or raw.spellId
        if not Integer(id, 1) then return Block("INVALID_BOARD") end
        local index = raw.index or raw.slot or i
        if not Integer(index, 1) then index = i end
        local c = {echoID=id,index=index,quality=Integer(raw.quality,-math.huge) and raw.quality or nil,
            frozen=Frozen(raw), selectable=raw.selectable ~= false}
        c.freezeEligible = not c.frozen and raw.freezeEligible ~= false
        c.banishEligible = not c.frozen and raw.banishEligible ~= false
        c.need = Count(obj.outstandingCounts[id])
        local requested = Count(obj.requestedCounts[id]) > 0
        anyRequested = anyRequested or requested
        anyOutstanding = anyOutstanding or c.need > 0
        c.forbidden = not requested and type(obj.banlistedEchoes)=="table" and obj.banlistedEchoes[id] == true
        c.legal = c.selectable and canSelect and not c.forbidden
        if c.selectable and canSelect and c.forbidden then forbiddenSelectable = true end
        if c.legal then legal[#legal+1] = c end
        if c.legal and c.need > 0 then
            wanted[#wanted+1] = c
            if c.frozen then held[#held+1] = c end
        elseif c.banishEligible and (c.legal or c.forbidden) then
            disposable[#disposable+1] = c
        end
    end
    local function Better(a,b)
        if a.frozen ~= b.frozen then return not a.frozen end
        if a.need ~= b.need then return a.need > b.need end
        if a.quality ~= b.quality then return (a.quality or -math.huge) > (b.quality or -math.huge) end
        if a.index ~= b.index then return a.index < b.index end
        return a.echoID < b.echoID
    end
    table.sort(wanted, Better)
    table.sort(held, Better)
    table.sort(disposable, function(a,b)
        if a.forbidden ~= b.forbidden then return a.forbidden end
        if a.frozen ~= b.frozen then return not a.frozen end
        if a.index ~= b.index then return a.index < b.index end
        return a.echoID < b.echoID
    end)
    local best, frozen, trash = wanted[1], held[1], disposable[1]
    local banish = canBanish and Count(resources.banishesRemaining) > 0 and trash
    local function Result(action, c, reason)
        local result = {action=action,reasonCode=reason,strategyKind="WISHLIST_RANDOM",
            pressure=pressure,outstandingCounts=obj.outstandingCounts,outstandingTotal=total,
            remainingPicks=left,completionFeasibleByCount=total<=left,boardType=board.boardType}
        if total > left then result.completionAdvisory="INSUFFICIENT_PICKS_FOR_CURRENT_DEFICIT" end
        if c then result.echoID=c.echoID; result.index=c.index; result.slot=c.index end
        return result
    end
    if #legal == 0 then
        if not forbiddenSelectable then
            local invalid = Result("BLOCKED",nil,"INVALID_BOARD")
            invalid.pressure, invalid.completionFeasibleByCount = "INVALID", false
            invalid.completionAdvisory = "INSUFFICIENT_PICKS_FOR_CURRENT_DEFICIT"
            return invalid
        end
        if banish then return Result("BANISH",trash,"AVOID_NEVER_SELECT_ECHO") end
        return Result("BLOCKED",nil,"NEVER_SELECT_ECHO_ONLY_BOARD")
    end
    if special then
        return Result("SELECT",best or legal[1],best and "SPECIAL_BOARD_SELECT" or "SPECIAL_BOARD_FALLBACK")
    end
    if total == 0 then return Result("SELECT",legal[1],"OBJECTIVE_COMPLETE_FALLBACK") end
    -- Reference rule: any Echo of the original Wishlist on the board stops the
    -- Reroll. With the explicit R3 option, only a still-needed Echo stops it.
    local keepBoard = anyRequested
    if policy.rerollIgnoresSatisfiedTargets == true then keepBoard = anyOutstanding end
    if canReroll and Count(resources.rerollsRemaining)>0 and not keepBoard then
        -- Adaptive-policy option (docs/ADAPTIVE_ROLLING.md). Without it the
        -- decision is unchanged. It reuses the protected-card, permission and
        -- resource gates above: `banish` is already false when any is unmet.
        if policy.banishBeforeReroll == true and banish then
            return Result("BANISH",trash,"BANISH_BEFORE_REROLL")
        end
        return Result("REROLL",nil,anyRequested and "REROLL_NO_OUTSTANDING_ON_BOARD" or "REROLL_COMMON_UNWANTED_BOARD")
    end
    if frozen then
        if best and not best.frozen then return Result("SELECT",best,"SELECT_OUTSTANDING_WISHLIST") end
        if pressure == "HIGH" and banish then return Result("BANISH",trash,"BANISH_FOR_WISHLIST_SEARCH") end
        return Result("SELECT",frozen,"SELECT_OUTSTANDING_WISHLIST")
    end
    if best then
        -- After a Freeze of `best`, the next observation selects the next
        -- unfrozen wanted offer (wanted[2]). With the explicit R5 option, skip
        -- the Freeze when that selection is the same Echo and exhausts its need:
        -- the held copy would then be surplus and would occupy an offer slot.
        local following = wanted[2]
        local surplusAfterNext = false
        if policy.freezeMustStayNeeded == true and following ~= nil then
            if type(policy.pairStillNeeded) == "function" then
                surplusAfterNext = not policy.pairStillNeeded(best.index, following.index)
            else
                surplusAfterNext = following.echoID == best.echoID and best.need <= 1
            end
        end
        if pressure == "HIGH" and total >= 2 and left >= 2 and canFreeze and not surplusAfterNext
            and Count(resources.freezesRemaining)>0 and best.freezeEligible and banish then
            return Result("FREEZE",best,"FREEZE_OUTSTANDING_FOR_HIGH_PRESSURE_SEARCH")
        end
        return Result("SELECT",best,"SELECT_OUTSTANDING_WISHLIST")
    end
    if pressure == "MEDIUM" or pressure == "HIGH" then
        if banish then return Result("BANISH",trash,"BANISH_FOR_WISHLIST_SEARCH") end
        return Result("SELECT",legal[1],"RESOURCE_EXHAUSTED_FALLBACK")
    end
    return Result("SELECT",legal[1],"LOW_PRESSURE_FALLBACK")
end

-- Rolling-policy identity. The released planner above stays selectable.
-- ADAPTIVE is the live variant of the studied adaptive-0-settle candidate
-- (private study echo-banish-policy-sim 85ec1d2) with its group-protected,
-- neutral-weight profile. Neutral weight (equal draw weight for every eligible
-- exact Echo) is an ASSUMPTION of the study, not a measured server rule. Two
-- study inputs do not exist live and are not invented here: the eligible draw
-- pool and its weights. Scarcity therefore uses outstanding copies only, and
-- the Banish victim among equally safe offers is the first one on the board.
-- That differs from the study only when the study could rank victims by
-- family pool weight, so this variant has its own ID.
EchoWeaver.POLICY = {
    RELEASED = "released-nexus-1",
    ADAPTIVE = "adaptive-0-settle-live1",
    PROFILE = "group-protected-neutral-1",
}

-- Selector values are "adaptive" (the default) and "released" (the explicit
-- rollback). nil means the default. Any other value is not guessed at: it
-- runs the released planner and says why.
function EchoWeaver.PolicySelection(value)
    if value == nil or value == "adaptive" then return "adaptive" end
    if value == "released" then return "released" end
    return "released", "SELECTOR_UNKNOWN"
end

local LABELS = {
    SELECT_OUTSTANDING_WISHLIST="Take wanted Echo (EchoWeaver)",
    FREEZE_OUTSTANDING_FOR_HIGH_PRESSURE_SEARCH="Freeze wanted Echo before search (EchoWeaver)",
    BANISH_FOR_WISHLIST_SEARCH="Banish to find Wishlist targets (EchoWeaver)",
    REROLL_COMMON_UNWANTED_BOARD="Reroll: no requested Echo on board (EchoWeaver)",
    REROLL_NO_OUTSTANDING_ON_BOARD="Reroll: no needed Echo on board (EchoWeaver)",
    LOW_PRESSURE_FALLBACK="Take available filler (EchoWeaver)",
    RESOURCE_EXHAUSTED_FALLBACK="Take filler; search unavailable (EchoWeaver)",
    OBJECTIVE_COMPLETE_FALLBACK="Wishlist complete; take filler (EchoWeaver)",
    BANISH_BEFORE_REROLL="Banish an unwanted Echo before Reroll (EchoWeaver, experimental)",
    PAIR_FREEZE_SECOND_NEEDED="Freeze one wanted Echo to keep a second wanted offer (EchoWeaver, experimental)",
    SETTLE_HELD_WANTED="Take the held wanted Echo instead of searching (EchoWeaver, experimental)",
}

local SOUVENIR_PLAYER = "souvenir: take it or draw three random Echoes; the choice is left to the player"
EchoWeaver.SOUVENIR_PLAYER = SOUVENIR_PLAYER
local SOUVENIR = {
    REVEAL = "Give up the unneeded souvenir and reveal three Echoes (EchoWeaver)",
    SENT = "souvenir given up; waiting for the three revealed Echoes",
    SETTLE = "waiting for the game's own pick window to pass",
}
EchoWeaver.SOUVENIR = SOUVENIR

-- Everything both policies read, built once per decision. Returns nil and a
-- wait result when a required input is missing or incomplete: that refusal is
-- the same for both policies. A souvenir stage also returns nil and its whole
-- decision (a Take of the needed souvenir, or a wait for the player).
local function Prepare(state)
    local annotations, deltas = {}, {}
    local function Wait(reason) return nil, {type="wait",reason=reason,annotations=annotations,deltas=deltas,planner="echoweaver"} end
    local plan, owned, board = state.plan, state.owned, state.board
    if state.ordinaryBoardAllowed == false then
        return Wait(type(state.ordinaryWhy) == "string" and state.ordinaryWhy ~= "" and state.ordinaryWhy
            or "Orb state active or unknown")
    end
    if not plan or plan.advisorOnly then return Wait("assign a Wishlist") end
    if not owned or (owned.synced ~= true and (tonumber(state.level) or 0)>1) then return Wait("unsynced") end
    if state.pending or state.pendingAction then return Wait("waiting for action confirmation") end
    -- A souvenir stage (adapter memoryStage) shows fewer than three cards by
    -- design; it is decided below, never waited on as a short board. Bound:
    -- the captured client lays out at most three carried cards plus the
    -- souvenir (CONTRACTS.md, souvenir stage).
    local memoryStage = type(board)=="table" and board.memoryStage==true
        and type(board.cards)=="table" and #board.cards>=1 and #board.cards<=4
    if not board or type(board.cards)~="table" or (#board.cards~=3 and not memoryStage) then
        return Wait("waiting for three-card board")
    end
    if not Integer(state.horizon,0) then return Wait("waiting for pending-pick count") end
    local locked = state.locked
    -- Permanent locked ownership must be known before subtracting copies.
    if locked and locked.synced == false then return Wait("waiting for locked Echo state") end
    local OR_BETTER_MAX_QUALITY = 2 -- Rare
    local function CatalogFamily(id, catalog)
        if type(catalog) ~= "table" or not id then return nil end
        if type(catalog.familyOf) == "table" and catalog.familyOf[id] ~= nil then
            return catalog.familyOf[id]
        end
        local row = type(catalog.rows) == "table" and catalog.rows[id] or nil
        if type(row) == "table" then
            local g = tonumber(row.groupId)
            if g and g > 0 then return "g" .. tostring(g) end
            if type(row.name) == "string" and row.name ~= "" then
                return "n:" .. row.name:lower()
            end
        end
        return nil
    end
    local function CatalogQuality(id, explicitQ, catalog)
        local q = tonumber(explicitQ)
        if q ~= nil then return q end
        local row = type(catalog) == "table" and type(catalog.rows) == "table"
            and catalog.rows[id] or nil
        return row and tonumber(row.quality) or nil
    end
    local requested, outstanding, total = {}, {}, 0
    local lockedTargets = plan.lockedRequestedCounts or {}
    local orBetterTargets = type(plan.orBetterRequestedCounts) == "table"
        and plan.orBetterRequestedCounts or {}
    local hasOrBetter = false
    local exactDemand, orBetterDemand, orBetterOrder = {}, {}, {}
    for id,n in pairs(plan.requestedCounts or {}) do
        local req = Count(n)
        requested[id] = req
        local lockedReq = Count(lockedTargets[id])
        local lockedHave = Count(locked and locked.bySpell and locked.bySpell[id])
        if plan.explicitRoles then
            lockedHave = math.min(lockedHave, lockedReq)
        end
        local obRaw = Count(orBetterTargets[id])
        local q = CatalogQuality(id, nil, state.catalog)
        local ordinaryReq = math.max(0, req - lockedReq)
        local obReq = (q == 0 or q == 1) and math.min(ordinaryReq, obRaw) or 0
        if obReq > 0 then hasOrBetter = true end
        local exactReq
        if plan.explicitRoles then
            exactReq = math.max(0, lockedReq - lockedHave) + (ordinaryReq - obReq)
        else
            local baseExact = req - obReq
            local lockedToExact = math.min(lockedHave, baseExact)
            exactReq = baseExact - lockedToExact
            local lockedLeft = lockedHave - lockedToExact
            obReq = math.max(0, obReq - lockedLeft)
        end
        exactDemand[id] = exactReq
        orBetterDemand[id] = obReq
        if obReq > 0 then
            orBetterOrder[#orBetterOrder + 1] = {id=id, q=q, fam=CatalogFamily(id, state.catalog)}
        end
    end
    if next(requested)==nil then return Wait("no exact Wishlist targets") end
    local pool, poolIds = {}, {}
    for rawId, rawCount in pairs(type(owned.bySpell)=="table" and owned.bySpell or {}) do
        local id = tonumber(rawId)
        local count = Count(rawCount)
        if id and id > 0 and id == math.floor(id) and count > 0 then
            if pool[id] == nil then poolIds[#poolIds + 1] = id end
            pool[id] = (pool[id] or 0) + count
        end
    end
    table.sort(poolIds)
    local exactRem, orBetterRem = {}, {}
    -- Pass 1: exact targets first (including locked target acquisition).
    for id, need in pairs(exactDemand) do
        local take = math.min(need, pool[id] or 0)
        if take > 0 then pool[id] = pool[id] - take end
        exactRem[id] = need - take
    end
    -- Pass 2: "or better" targets from their own exact rarity next.
    for id, need in pairs(orBetterDemand) do
        local take = math.min(need, pool[id] or 0)
        if take > 0 then pool[id] = pool[id] - take end
        orBetterRem[id] = need - take
    end
    -- Pass 3: remaining "or better" targets from higher-rarity siblings up to Rare.
    if #orBetterOrder > 0 then
        table.sort(orBetterOrder, function(a, b)
            if a.q ~= b.q then return a.q > b.q end
            return a.id < b.id
        end)
        for _, ob in ipairs(orBetterOrder) do
            local rem = orBetterRem[ob.id] or 0
            if rem > 0 and ob.fam ~= nil then
                local sibs = {}
                for _, sibId in ipairs(poolIds) do
                    if (pool[sibId] or 0) > 0 and sibId ~= ob.id
                        and CatalogFamily(sibId, state.catalog) == ob.fam then
                        local sibQ = CatalogQuality(sibId, nil, state.catalog)
                        if sibQ ~= nil and sibQ > ob.q and sibQ <= OR_BETTER_MAX_QUALITY then
                            sibs[#sibs + 1] = {id=sibId, q=sibQ}
                        end
                    end
                end
                table.sort(sibs, function(a, b)
                    if a.q ~= b.q then return a.q < b.q end
                    return a.id < b.id
                end)
                for _, sib in ipairs(sibs) do
                    if rem <= 0 then break end
                    local take = math.min(rem, pool[sib.id])
                    pool[sib.id] = pool[sib.id] - take
                    rem = rem - take
                end
                orBetterRem[ob.id] = rem
            end
        end
    end
    for id in pairs(requested) do
        outstanding[id] = (exactRem[id] or 0) + (orBetterRem[id] or 0)
        total = total + outstanding[id]
    end
    -- Effective board need / requested sets for board cards matching "or better" targets.
    local boardOutstanding, boardRequested = {}, {}
    for id, n in pairs(outstanding) do boardOutstanding[id] = n end
    for id, n in pairs(requested) do boardRequested[id] = n end
    local function OrBetterForCard(id, cardQ, fam)
        local extraNeed, matchedAny = 0, false
        if not hasOrBetter or fam == nil or cardQ == nil or cardQ > OR_BETTER_MAX_QUALITY then
            return 0, false
        end
        for _, ob in ipairs(orBetterOrder) do
            if ob.fam == fam and ob.id ~= id and ob.q < cardQ then
                matchedAny = true
                extraNeed = extraNeed + (orBetterRem[ob.id] or 0)
            end
        end
        return extraNeed, matchedAny
    end
    local choices, frozenCount = {},0
    for i,c in ipairs(board.cards) do
        local isFrozen=Frozen(c)
        if isFrozen then frozenCount=frozenCount+1 end
        local id=tonumber(c.spellId)
        local family=c.family
        if family==nil and id then family=CatalogFamily(id, state.catalog) end
        local cardQ=CatalogQuality(id, c.quality, state.catalog)
        local extraNeed, matchedOrBetter = OrBetterForCard(id, cardQ, family)
        if id and matchedOrBetter then
            boardRequested[id] = math.max(boardRequested[id] or 0, 1)
            boardOutstanding[id] = (outstanding[id] or 0) + extraNeed
        end
        choices[i]={echoID=id,index=i,quality=cardQ,family=family,frozen=isFrozen,
            selectable=c.selectable~=false,
            -- Nexus server guards: a guaranteed occurrence cannot be banished
            -- or frozen, even though the generic policy supports such inputs.
            banishEligible=not c.isGuaranteed and c.banishEligible~=false,
            freezeEligible=not c.isGuaranteed and c.freezeEligible~=false}
        local wanted=id and (boardOutstanding[id] or 0)>0
        -- A different quality tier of a wished family is not taken in place
        -- of the requested tier, but it is on the Wishlist: say so rather
        -- than "not on Wishlist". Explanation only; the value is unchanged.
        -- Only when the card's quality differs from every requested tier of
        -- that family: a same-quality variant is not a quality difference.
        local otherTier=false
        local target=family~=nil and plan.wishedFamilies and plan.wishedFamilies[family]
            and plan.targets and plan.targets[family]
        if target then
            otherTier=cardQ~=nil
            for _,tier in ipairs(target.qualityTiers or {}) do
                if tonumber(tier.q)==cardQ then otherTier=false end
            end
            if not target.qualityTiers or #target.qualityTiers==0 then
                otherTier=cardQ~=nil and tonumber(target.wishedQuality)~=cardQ
            end
        end
        annotations[i]=isFrozen and "frozen" or c.isGuaranteed and "guaranteed"
            or wanted and "wanted" or boardRequested[id] and "target satisfied"
            or otherTier and "wrong quality" or "filler"
        deltas[i]=wanted and (100+(cardQ or 0)*2) or -15
    end
    if memoryStage then
        -- Souvenir stage (updated provider). Taking any other card, or asking
        -- for the three hidden random cards, gives the souvenir up for the
        -- climb. Two actions are automatic: a Take of exactly one visible
        -- souvenir that a Wishlist target still needs, and the reveal below
        -- of a lone unneeded souvenir while a target is still missing.
        -- Everything else is the player's choice.
        local index
        for i,c in ipairs(board.cards) do
            if c.isGuaranteed==true then
                if index then return Wait(SOUVENIR_PLAYER) end
                index=i
            end
        end
        local card=index and board.cards[index]
        local id=card and tonumber(card.spellId)
        if not id or card.selectable==false or (boardOutstanding[id] or 0)<=0 then
            if board.revealSent==true then return Wait(SOUVENIR.SENT) end
            -- User requirement: an unneeded souvenir, shown alone (adapter
            -- revealable), is given up for the three hidden Echoes while a
            -- Wishlist target is still missing; with nothing missing the
            -- player decides.
            local eligible=id and card.selectable~=false and #board.cards==1
                and total>0
            if eligible and board.revealSettling==true then return Wait(SOUVENIR.SETTLE) end
            if eligible and board.revealable==true then
                return nil,{type="reveal",spellId=card.spellId,index=index,
                    reason=SOUVENIR.REVEAL,reasonCode="SOUVENIR_REVEAL",
                    annotations=annotations,deltas=deltas,outstanding=total,planner="echoweaver"}
            end
            return Wait(SOUVENIR_PLAYER)
        end
        return nil,{type="take",spellId=card.spellId,index=index,
            reason=LABELS.SELECT_OUTSTANDING_WISHLIST,reasonCode="SOUVENIR_NEEDED",
            annotations=annotations,deltas=deltas,outstanding=total,planner="echoweaver"}
    end
    -- The three Echoes that answered Nexus's own souvenir reveal: chosen
    -- from, never searched (no Banish, Freeze or Reroll).
    local revealed=board.revealBound==true
    -- Also an ordinary updated-provider draw that is not yet actionable.
    if board.revealSettling==true then return Wait(SOUVENIR.SETTLE) end
    local charges,refused=state.charges or {},state.searchRefused or {}
    local trusted=charges.trustworthy==true
    local function PairStillNeeded(firstIndex, secondIndex)
        local a, b = choices[firstIndex], choices[secondIndex]
        if not a or not b then return false end
        if a.echoID == b.echoID then
            return (boardOutstanding[a.echoID] or 0) >= 2
        end
        if not hasOrBetter or a.family == nil or a.family ~= b.family then
            return true
        end
        -- Simulate taking `a` (exact target first, else highest-min eligible "or better"),
        -- then check if `b` still matches an unmet target in the same family.
        local exRem = (exactRem[a.echoID] or 0)
        local simExactA = exRem
        local simOb = {}
        for _, ob in ipairs(orBetterOrder) do
            if ob.fam == a.family then simOb[ob.id] = orBetterRem[ob.id] or 0 end
        end
        if simExactA > 0 then
            simExactA = simExactA - 1
        elseif (simOb[a.echoID] or 0) > 0 then
            simOb[a.echoID] = simOb[a.echoID] - 1
        elseif a.quality ~= nil and a.quality <= OR_BETTER_MAX_QUALITY then
            for _, ob in ipairs(orBetterOrder) do
                if ob.fam == a.family and ob.q < a.quality and (simOb[ob.id] or 0) > 0 then
                    simOb[ob.id] = simOb[ob.id] - 1
                    break
                end
            end
        end
        if (exactRem[b.echoID] or 0) > 0 then return true end
        if (simOb[b.echoID] or 0) > 0 then return true end
        if b.quality ~= nil and b.quality <= OR_BETTER_MAX_QUALITY then
            for _, ob in ipairs(orBetterOrder) do
                if ob.fam == b.family and ob.q < b.quality and (simOb[ob.id] or 0) > 0 then
                    return true
                end
            end
        end
        return false
    end
    return {state=state,requested=requested,outstanding=outstanding,
        boardRequested=boardRequested,boardOutstanding=boardOutstanding,
        hasOrBetter=hasOrBetter,pairStillNeeded=PairStillNeeded,
        total=total,choices=choices,
        frozenCount=frozenCount,annotations=annotations,deltas=deltas,charges=charges,trusted=trusted,
        catalog=state.catalog,
        canBanish=trusted and state.allowBanish~=false and not refused.banish and not revealed,
        canFreeze=trusted and state.canFreeze~=false and state.allowFreeze~=false and not revealed,
        canReroll=trusted and state.allowReroll~=false and not refused.reroll and not revealed}
end

-- The normalized input of the pure planner. The capability arguments let the
-- adaptive policy ask the same planner a narrower question (no Freeze, or no
-- Banish) without a second code path for the safety gates.
local function PlannerInput(prep, canBanish, canFreeze, policy)
    local state, charges = prep.state, prep.charges
    local effPolicy = policy
    if prep.hasOrBetter and type(policy) == "table" and policy.freezeMustStayNeeded == true then
        effPolicy = {}
        for k, v in pairs(policy) do effPolicy[k] = v end
        effPolicy.pairStillNeeded = prep.pairStillNeeded
    end
    return {
        objective={
            requestedCounts=prep.boardRequested or prep.requested,
            outstandingCounts=prep.boardOutstanding or prep.outstanding,
            outstandingTotal=prep.total,
        },
        remainingPicks=state.horizon,
        board={choices=prep.choices,twoFrozenRerollProhibited=prep.frozenCount>=2,
            capabilities={canSelect=true,canBanish=canBanish,canFreeze=canFreeze,canReroll=prep.canReroll}},
        resources={banishesRemaining=charges.banish,freezesRemaining=charges.freeze,rerollsRemaining=charges.reroll},
        commonBoardRerollEnabled=state.allowReroll~=false,
        policy=effPolicy}
end

local KINDS={SELECT="take",FREEZE="freeze",BANISH="banish",REROLL="reroll",BLOCKED="wait"}
local function Finish(prep, decision, policyId, profile, requested, fallback)
    return {type=KINDS[decision.action] or "wait",spellId=decision.echoID,index=decision.index,
        reason=LABELS[decision.reasonCode] or decision.reasonCode,reasonCode=decision.reasonCode,
        annotations=prep.annotations,deltas=prep.deltas,pressure=decision.pressure,
        outstanding=prep.total,planner="echoweaver",
        policyId=policyId,policyProfile=profile,policyRequested=requested,fallbackReason=fallback}
end

local function Released(prep, requested, fallback)
    local decision=EchoWeaver.Decide(PlannerInput(prep,prep.canBanish,prep.canFreeze,EchoWeaver.NEXUS_POLICY))
    return Finish(prep,decision,EchoWeaver.POLICY.RELEASED,"none",requested,fallback)
end

-- A copy of the planner's decision aimed at another offer. Every field the
-- planner set (pressure, completion advice) is kept.
local function Redirect(prep, decision, action, index, code)
    local out={}
    for key,value in pairs(decision) do out[key]=value end
    local card=prep.choices[index]
    out.action,out.echoID,out.index,out.slot=action,card.echoID,card.index,card.index
    out.reasonCode=code or decision.reasonCode
    return out
end

-- Adaptive-0-settle, live variant. Rules, in order:
--   1. The pure planner decides with Banish-before-Reroll on unwanted boards
--      and without Freeze (it keeps every permission, resource, pending,
--      Orb-board and two-held-card Reroll rule).
--   2. A Take with two useful unheld offers and no held offer becomes a
--      Freeze of one of them (never the surplus copy of a single needed Echo).
--   3. A Take or Freeze aims at the useful offer with the most outstanding
--      copies (neutral weight, so copies per unit weight = copies).
--   4. A Banish aims at the first unheld, unguaranteed offer that is not
--      needed and whose quality group holds no needed Echo. With no such
--      offer the planner decides again without Banish.
--   5. A Banish with only held useful offers becomes a Take of the held one.
-- Returns the decision, or nil and a reason when a required input is missing.
local function Adaptive(prep)
    local choices, need, boardNeed, charges, state = prep.choices, prep.outstanding,
        prep.boardOutstanding or prep.outstanding, prep.charges, prep.state
    local familyOf = prep.catalog and type(prep.catalog.familyOf)=="table" and prep.catalog.familyOf or nil
    local missing = {}
    for id,count in pairs(need) do
        if count>0 then
            local family = familyOf and familyOf[id]
            if family==nil then return nil,"FAMILY_UNKNOWN" end
            missing[family]=true
        end
    end
    local held, unheld = {}, {}
    for i=1,3 do
        local c=choices[i]
        if c.selectable and (boardNeed[c.echoID] or 0)>0 then
            local list=c.frozen and held or unheld
            list[#list+1]=i
        end
    end
    local options={}
    for key,value in pairs(EchoWeaver.NEXUS_POLICY) do options[key]=value end
    options.banishBeforeReroll=true
    local base=EchoWeaver.Decide(PlannerInput(prep,prep.canBanish,false,options))
    if base.action=="BLOCKED" then return base end
    local decision=base
    if base.action=="SELECT" and prep.canFreeze and Count(charges.freeze)>0
        and Integer(state.horizon,2) and prep.frozenCount==0 and #unheld>=2 then
        for _,i in ipairs(unheld) do
            local card=choices[i]
            for _,j in ipairs(unheld) do
                if i~=j and card.freezeEligible and prep.pairStillNeeded(i, j) then
                    decision=Redirect(prep,base,"FREEZE",i,"PAIR_FREEZE_SECOND_NEEDED")
                    break
                end
            end
            if decision~=base then break end
        end
    end
    local action=decision.action
    if action=="SELECT" or action=="FREEZE" then
        local list=#unheld>0 and unheld or held
        local best,bestScore
        for _,i in ipairs(list) do
            local c=choices[i]
            local eligible=action=="SELECT"
            if action=="FREEZE" and not c.frozen and c.freezeEligible then
                for _,j in ipairs(unheld) do
                    if j~=i and prep.pairStillNeeded(i, j) then eligible=true end
                end
            end
            local score=boardNeed[c.echoID]
            if eligible then
                local better = not bestScore or score > bestScore
                if not better and score == bestScore and prep.hasOrBetter and best then
                    local prev = choices[best]
                    if prev and c.family ~= nil and c.family == prev.family
                        and (c.quality or -math.huge) > (prev.quality or -math.huge) then
                        better = true
                    end
                end
                if better then best,bestScore=i,score end
            end
        end
        if best and best~=decision.index then return Redirect(prep,decision,action,best) end
        return decision
    elseif action=="BANISH" then
        if #held>0 and #unheld==0 then return Redirect(prep,decision,"SELECT",held[1],"SETTLE_HELD_WANTED") end
        for i=1,3 do
            local c=choices[i]
            local family=familyOf and familyOf[c.echoID]
            if not c.frozen and c.banishEligible and c.selectable and (boardNeed[c.echoID] or 0)==0
                and family~=nil and not missing[family] then
                if i==decision.index then return decision end
                return Redirect(prep,decision,"BANISH",i)
            end
        end
        return EchoWeaver.Decide(PlannerInput(prep,false,false,options))
    end
    return decision
end

-- Every action the adaptive policy returns is checked again against the
-- normalized board, permissions and resources before it leaves this module.
local function Valid(prep, decision)
    local action, charges = decision.action, prep.charges
    if action=="BLOCKED" then return true end
    if action=="REROLL" then
        return prep.canReroll and Count(charges.reroll)>0 and prep.frozenCount<2
    end
    local card=prep.choices[decision.index or 0]
    if not card or card.echoID~=decision.echoID or not card.selectable then return false end
    if action=="SELECT" then return true end
    if action=="BANISH" then
        return prep.canBanish and Count(charges.banish)>0 and card.banishEligible and not card.frozen
    end
    if action=="FREEZE" then
        return prep.canFreeze and Count(charges.freeze)>0 and card.freezeEligible and not card.frozen
    end
    return false
end

function EchoWeaver.DecideNexus(state)
    local prep, waited = Prepare(state)
    if not prep then return waited end
    local selection, note = EchoWeaver.PolicySelection(state.rollingPolicy)
    if selection=="released" then return Released(prep,selection,note) end
    local ok, decision, why = pcall(Adaptive,prep)
    if not ok then return Released(prep,selection,"ADAPTIVE_ERROR") end
    if not decision then return Released(prep,selection,why) end
    if not Valid(prep,decision) then return Released(prep,selection,"ACTION_INVALID") end
    return Finish(prep,decision,EchoWeaver.POLICY.ADAPTIVE,EchoWeaver.POLICY.PROFILE,selection,nil)
end
