-- Per-Echo "or better" matching in the Wishlist editor, regular rolls,
-- Orb rolls, Wishlist progress display, local persistence, copy/export/share
-- notices, and in-flight Orb roll isolation.
local checks = 0
local function check(v, msg)
    assert(v, msg or "check failed")
    checks = checks + 1
end

local function FreshWorld()
    if NexusOrbRuntime then
        NexusOrbRuntime:SetScript("OnUpdate", nil)
        NexusOrbRuntime:SetScript("OnEvent", nil)
        NexusOrbRuntime:Hide()
    end
    if NexusOrbAuto then
        NexusOrbAuto:SetScript("OnUpdate", nil)
        NexusOrbAuto:SetScript("OnEvent", nil)
        NexusOrbAuto:Hide()
    end
    Nexus = nil; NexusDB = nil; WishlistRealizerDB = nil
    SlashCmdList = nil; ProjectEbonhold = nil

    local H = dofile("tests/prototype/harness.lua")
    -- Multi-rarity family A (groupId = 9001): Common -> Uncommon -> Rare -> Epic
    H.AddEcho(90010, "Quick Hands", 0, 3, 9001)
    H.AddEcho(90011, "Quick Hands", 1, 3, 9001)
    H.AddEcho(90012, "Quick Hands", 2, 3, 9001)
    H.AddEcho(90013, "Quick Hands", 3, 3, 9001)
    -- Separate family B (groupId = 9002)
    H.AddEcho(90020, "Iron Skin", 0, 3, 9002)
    H.AddEcho(90021, "Iron Skin", 1, 3, 9002)
    H.AddEcho(90022, "Iron Skin", 2, 3, 9002)
    -- Disposable sources & filler
    H.AddEcho(90030, "Disposable Source", 0, 4, 9003)
    H.AddEcho(90031, "Junk Echo", 0, 4, 9004)
    H.AddEcho(90032, "Other Junk", 1, 4, 9005)
    H.AddEcho(90033, "Locked Epic", 3, 1, 9006)

    H.granted = {
        ["Disposable Source"] = {{spellId = 90030, quality = 0}},
    }
    H.orbs = {charges = 5, known = true, offer = false, mode = "accept", requests = 0, redraws = 0, canRedraw = true}
    local O = H.orbs
    ProjectEbonhold.OrbService = {
        IsStateKnown = function() return O.known end,
        GetCharges = function() return O.charges end,
        IsOfferPending = function() return O.offer end,
        ConfirmSpend = function(id, n)
            H.actions[#H.actions + 1] = {"orb-spend", id, n}
            O.spends = (O.spends or 0) + 1
            O.source = id
            return true
        end,
        RequestCharges = function() O.requests = O.requests + 1; return true end,
        CanRerollOffer = function() return O.canRedraw and O.charges > 0 end,
        RerollOffer = function()
            O.redraws = O.redraws + 1
            H.actions[#H.actions + 1] = {"orb-redraw"}
            return true
        end,
    }
    H.Boot()
    return H, Nexus.GameAdapter, O
end

local function CountAction(H, kind)
    local n = 0
    for _, a in ipairs(H.actions) do if a[1] == kind then n = n + 1 end end
    return n
end

local function OrbTaken(H, O, id, q)
    local out = H.Clone(H.granted)
    if O.source then
        for _, es in pairs(out) do
            for i = #es, 1, -1 do
                if es[i].spellId == O.source then table.remove(es, i); O.source = nil; break end
            end
        end
    end
    out[H.names[id]] = out[H.names[id]] or {}
    table.insert(out[H.names[id]], {spellId = id, quality = q})
    H.granted = out
    H.perks.pendingSelectSpellId = nil
    H.perks.currentChoice = nil
    O.offer = false
    H.Notify()
    Nexus.GameAdapter.Poll()
end

------------------------------------------------------------------------
-- 1. Exact defaults, per-Echo Common/Uncommon or better, Epic ceiling,
--    and locked targets always matching exact across Model / Progress /
--    EchoWeaver / OrbPolicy.
------------------------------------------------------------------------
do
    local H, A = FreshWorld()
    local Model = Nexus.Model
    local Strategy = Nexus.Strategy
    local EchoWeaver = Nexus.EchoWeaver
    local OrbPolicy = Nexus.OrbPolicy
    local Ratchet = Nexus.Ratchet
    local cat = A.Catalog()

    -- 1a. Exact default: Common target WITHOUT orBetter does NOT match Rare.
    local exactEntries = {{spellId = 90010, quality = 0, stacks = 1, locked = false}}
    local ownedRare = {synced = true, bySpell = {[90012] = 1}, byFamily = {[cat.familyOf[90012]] = 1}}
    local progExact = Model.WishlistEntryProgress(exactEntries, ownedRare, {synced = true, bySpell = {}}, cat)
    check(progExact.ordinaryHave == 0 and progExact.ordinaryWant == 1,
        "1a: exact default does not count Rare for Common target")

    -- 1b. Common or better accepts Common (0), Uncommon (1), Rare (2), NOT Epic (3) or other family.
    local obCommon = {{spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true}}
    for _, case in ipairs({
        {id = 90010, expect = 1, label = "Common"},
        {id = 90011, expect = 1, label = "Uncommon"},
        {id = 90012, expect = 1, label = "Rare"},
        {id = 90013, expect = 0, label = "Epic rejected"},
        {id = 90022, expect = 0, label = "different family Rare rejected"},
    }) do
        local owned = {synced = true, bySpell = {[case.id] = 1}, byFamily = {[cat.familyOf[case.id]] = 1}}
        local p = Model.WishlistEntryProgress(obCommon, owned, {synced = true, bySpell = {}}, cat)
        check(p.ordinaryHave == case.expect, "1b Model Common or better vs " .. case.label)
    end

    -- 1c. Uncommon or better accepts Uncommon (1) and Rare (2), NOT Common (0) or Epic (3).
    local obUncommon = {{spellId = 90011, quality = 1, stacks = 1, locked = false, orBetter = true}}
    for _, case in ipairs({
        {id = 90010, expect = 0, label = "Common rejected"},
        {id = 90011, expect = 1, label = "Uncommon"},
        {id = 90012, expect = 1, label = "Rare"},
        {id = 90013, expect = 0, label = "Epic rejected"},
    }) do
        local owned = {synced = true, bySpell = {[case.id] = 1}, byFamily = {[cat.familyOf[case.id]] = 1}}
        local p = Model.WishlistEntryProgress(obUncommon, owned, {synced = true, bySpell = {}}, cat)
        check(p.ordinaryHave == case.expect, "1c Model Uncommon or better vs " .. case.label)
    end

    -- 1d. Locked targets ALWAYS match exact even if orBetter=true is passed.
    local lockedCommon = {{spellId = 90010, quality = 0, stacks = 1, locked = true, orBetter = true}}
    local lockedRareOwned = {synced = true, bySpell = {[90012] = 1}}
    local pLocked = Model.WishlistEntryProgress(lockedCommon, ownedRare, lockedRareOwned, cat)
    check(pLocked.lockedHave == 0 and pLocked.lockedWant == 1,
        "1d: locked Common target never accepts Rare")
    local orbLocked = OrbPolicy.Normalize(lockedCommon)
    check(orbLocked[1].orBetter == nil and orbLocked[1].role == "permanent",
        "1d: OrbPolicy strips orBetter on permanent targets")
    local sOrbLocked = {
        granted = {["90012:2"] = 1},
        locked = {["90012:2"] = 1},
        catalog = {
            [90010] = {spellId = 90010, quality = 0, maxStack = 3, group = "g:9001", available = true},
            [90012] = {spellId = 90012, quality = 2, maxStack = 3, group = "g:9001", available = true},
        },
    }
    local opLocked = OrbPolicy.Progress(orbLocked, sOrbLocked)
    check(opLocked.permanentMissing == 1, "1d: OrbPolicy Progress keeps locked target exact")

    -- 1e. Rare target ignores orBetter=true.
    local obRare = {{spellId = 90012, quality = 2, stacks = 1, locked = false, orBetter = true}}
    local ownedEpic = {synced = true, bySpell = {[90013] = 1}}
    local pRare = Model.WishlistEntryProgress(obRare, ownedEpic, {synced = true, bySpell = {}}, cat)
    check(pRare.ordinaryHave == 0, "1e: Rare target cannot use orBetter to accept Epic")
    check(OrbPolicy.Normalize(obRare)[1].orBetter == nil, "1e: OrbPolicy strips orBetter on Rare")

    -- 1f. Overlapping targets: exact target satisfied FIRST, each stack counted ONCE!
    local overlap = {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
        {spellId = 90012, quality = 2, stacks = 1, locked = false}, -- exact Rare
    }
    local p1Rare = Model.WishlistEntryProgress(overlap, {synced = true, bySpell = {[90012] = 1}}, {synced = true, bySpell = {}}, cat)
    check(p1Rare.rows[2].have == 1 and p1Rare.rows[2].complete, "1f: exact Rare satisfied first")
    check(p1Rare.rows[1].have == 0 and not p1Rare.rows[1].complete, "1f: single Rare not double-counted for Common or better")
    check(p1Rare.ordinaryHave == 1 and p1Rare.ordinaryWant == 2, "1f: total 1/2 with 1 Rare")

    local p2Rare = Model.WishlistEntryProgress(overlap, {synced = true, bySpell = {[90012] = 2}}, {synced = true, bySpell = {}}, cat)
    check(p2Rare.rows[2].have == 1 and p2Rare.rows[1].have == 1 and p2Rare.ordinaryHave == 2,
        "1f: 2 Rares satisfy both exact Rare and Common or better")
    check(p2Rare.reservedBySpell[90012] == 2, "1f: both Rares reserved against shed")

    -- Overlapping Common or better + Uncommon or better with 1 Rare -> Uncommon or better satisfied first
    local overlap2 = {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
        {spellId = 90011, quality = 1, stacks = 1, locked = false, orBetter = true},
    }
    local pOverlap2 = Model.WishlistEntryProgress(overlap2, {synced = true, bySpell = {[90012] = 1}}, {synced = true, bySpell = {}}, cat)
    check(pOverlap2.rows[2].have == 1 and pOverlap2.rows[1].have == 0 and pOverlap2.ordinaryHave == 1,
        "1f: Uncommon or better gets Rare before Common or better so Common still completes")

    -- Verify OrbPolicy gives identical overlapping allocation + source protection
    local orbCatalog = {
        [90010] = {spellId = 90010, name = "Quick Hands", quality = 0, maxStack = 3, group = "g:9001", available = true},
        [90011] = {spellId = 90011, name = "Quick Hands", quality = 1, maxStack = 3, group = "g:9001", available = true},
        [90012] = {spellId = 90012, name = "Quick Hands", quality = 2, maxStack = 3, group = "g:9001", available = true},
        [90013] = {spellId = 90013, name = "Quick Hands", quality = 3, maxStack = 3, group = "g:9001", available = true},
        [90030] = {spellId = 90030, name = "Disposable Source", quality = 0, maxStack = 4, group = "g:9003", available = true},
    }
    local orbTargets = OrbPolicy.Normalize(overlap)
    local op1 = OrbPolicy.Progress(orbTargets, {granted = {["90012:2"] = 1}, locked = {}, catalog = orbCatalog})
    check(op1.items[2].owned == 1 and op1.items[1].owned == 0 and op1.rolledMissing == 1,
        "1f OrbPolicy: exact Rare satisfied first, 1 stack counted once")
    local op2 = OrbPolicy.Progress(orbTargets, {granted = {["90012:2"] = 2}, locked = {}, catalog = orbCatalog})
    check(op2.items[2].owned == 1 and op2.items[1].owned == 1 and op2.rolledMissing == 0,
        "1f OrbPolicy: 2 Rares satisfy both targets")
    local srcs2 = OrbPolicy.Sources(orbTargets, {granted = {["90012:2"] = 2, ["90030:0"] = 1}, locked = {}, catalog = orbCatalog})
    check(#srcs2 == 1 and srcs2[1].spellId == 90030,
        "1f OrbPolicy.Sources: both Rares fulfilling exact + or-better remain protected")

    -- OrbPolicy.Decide picks higher rarity when both Common and Rare are offered for Common or better
    local obNorm = OrbPolicy.Normalize(obCommon)
    local obEmpty = OrbPolicy.Progress(obNorm, {granted = {}, locked = {}, catalog = orbCatalog})
    local pickBoth = OrbPolicy.Decide({
        {spellId = 90010, quality = 0},
        {spellId = 90012, quality = 2},
        {spellId = 90030, quality = 0},
    }, obEmpty, {granted = {}, locked = {}, catalog = orbCatalog}, false, nil)
    check(pickBoth and pickBoth.kind == "TARGET" and pickBoth.spellId == 90012,
        "1f OrbPolicy.Decide: picks Rare over Common for Common or better")

    -- 1g. Regular rolls (EchoWeaver released + adaptive): exact default vs or-better,
    --     higher-rarity preference, PairFreeze non-surplus safety, and Souvenir stage.
    local wlOb = {
        name = "OB Plan",
        entries = {
            {spellId = 90010, quality = 0, stacks = 1, family = cat.familyOf[90010], locked = false, orBetter = true},
        },
        byFamily = {
            [cat.familyOf[90010]] = {targetStacks = 1, wishedQuality = 0, spellId = 90010, qualityTiers = {{q = 0, n = 1, spellId = 90010}}},
        },
    }
    local planOb = Strategy.Compile(cat, wlOb, {})
    check(planOb.orBetterRequestedCounts[90010] == 1, "1g: Strategy compiles orBetterRequestedCounts")

    for _, mode in ipairs({"released", "adaptive"}) do
        -- Board offers Rare + 2 junk -> takes Rare!
        local dec = EchoWeaver.DecideNexus({
            plan = planOb,
            catalog = cat,
            owned = {synced = true, bySpell = {}},
            locked = {synced = true, bySpell = {}},
            horizon = 10,
            charges = {trustworthy = true, banish = 2, freeze = 2, reroll = 2},
            rollingPolicy = mode,
            board = {cards = {
                {spellId = 90031, quality = 0},
                {spellId = 90012, quality = 2},
                {spellId = 90032, quality = 1},
            }},
        })
        check(dec.type == "take" and dec.spellId == 90012 and dec.annotations[2] == "wanted",
            "1g EchoWeaver (" .. mode .. "): takes Rare for Common or better")

        -- Board offers Common + Rare when only 1 copy needed -> takes Rare (NO wasteful PairFreeze!)
        local decPair1 = EchoWeaver.DecideNexus({
            plan = planOb,
            catalog = cat,
            owned = {synced = true, bySpell = {}},
            locked = {synced = true, bySpell = {}},
            horizon = 5,
            charges = {trustworthy = true, banish = 2, freeze = 2, reroll = 2},
            rollingPolicy = mode,
            board = {cards = {
                {spellId = 90010, quality = 0},
                {spellId = 90012, quality = 2},
                {spellId = 90031, quality = 0},
            }},
        })
        check(decPair1.type == "take" and decPair1.spellId == 90012,
            "1g EchoWeaver (" .. mode .. "): picks Rare and skips PairFreeze when 1 copy satisfies Common or better")

        -- Board offers Epic (q=3) -> NOT wanted (wrong quality), rerolls or banishes!
        local decEpic = EchoWeaver.DecideNexus({
            plan = planOb,
            catalog = cat,
            owned = {synced = true, bySpell = {}},
            locked = {synced = true, bySpell = {}},
            horizon = 10,
            charges = {trustworthy = true, banish = 0, freeze = 0, reroll = 2},
            rollingPolicy = mode,
            board = {cards = {
                {spellId = 90013, quality = 3},
                {spellId = 90031, quality = 0},
                {spellId = 90032, quality = 1},
            }},
        })
        check(decEpic.type == "reroll" and decEpic.annotations[1] == "wrong quality",
            "1g EchoWeaver (" .. mode .. "): rejects Epic for Common or better")

        -- Overlapping exact Rare + Common or better with 1 Rare owned -> takes 2nd Rare!
        local wlOverlap = {
            name = "Overlap Plan",
            entries = {
                {spellId = 90010, quality = 0, stacks = 1, family = cat.familyOf[90010], locked = false, orBetter = true},
                {spellId = 90012, quality = 2, stacks = 1, family = cat.familyOf[90012], locked = false},
            },
            byFamily = {
                [cat.familyOf[90010]] = {
                    targetStacks = 2, wishedQuality = 0, spellId = 90010,
                    qualityTiers = {{q = 0, n = 1, spellId = 90010}, {q = 2, n = 1, spellId = 90012}},
                },
            },
        }
        local planOverlap = Strategy.Compile(cat, wlOverlap, {})
        local decOv = EchoWeaver.DecideNexus({
            plan = planOverlap,
            catalog = cat,
            owned = {synced = true, bySpell = {[90012] = 1}},
            locked = {synced = true, bySpell = {}},
            horizon = 10,
            charges = {trustworthy = true, banish = 0, freeze = 0, reroll = 2},
            rollingPolicy = mode,
            board = {cards = {
                {spellId = 90012, quality = 2},
                {spellId = 90031, quality = 0},
                {spellId = 90032, quality = 1},
            }},
        })
        check(decOv.type == "take" and decOv.spellId == 90012 and decOv.outstanding == 1,
            "1g EchoWeaver (" .. mode .. "): overlapping exact+orBetter still needs 1 after 1 Rare")
    end

    -- 1h. Automatic Saved Build replacement (Ratchet.Dominates) stays exact / unchanged.
    local exactCov = Ratchet.ExactCoverage(Ratchet.WantedExact(planOb), {[90012] = 1})
    check(exactCov == 0, "1h: Ratchet exact coverage for Saved Build replacement stays untouched")
end

------------------------------------------------------------------------
-- 2. Orb rolling stops when Wishlist fills (NO extra Orbs for upgrades)
--    AND Wishlist edit while an Orb roll is in flight does NOT change
--    how that in-flight Orb roll is handled.
------------------------------------------------------------------------
do
    -- 2a. Already holding 1x Common satisfies Common or better -> 0 Orbs spent!
    local H, A, O = FreshWorld()
    local M = Nexus.OrbAuto
    H.granted["Quick Hands"] = {{spellId = 90010, quality = 0}}
    H.Notify(); A.Poll()
    assert(A.SetFirstLoadoutWishlistIdentity("OB Full", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    local can, why = M.CanStart()
    check(not can and tostring(why):find("complete", 1, true),
        "2a: OrbAuto sees Common copy fulfills Common or better and spends 0 Orbs")
    local okStart = M.Start()
    check(not okStart and CountAction(H, "orb-spend") == 0,
        "2a: Start refuses and spends zero Orbs when Common or better is already full")

    -- 2b. Start with 0 copies -> spend 1 Orb -> offer shows Common -> pick Common -> DONE (no upgrade roll!)
    local H2, A2, O2 = FreshWorld()
    local M2 = Nexus.OrbAuto
    assert(A2.SetFirstLoadoutWishlistIdentity("OB Fill Once", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    check(M2.Start(), "2b: Start succeeds with 0 copies")
    H2.Advance(0.5)
    check(CountAction(H2, "orb-spend") == 1, "2b: spends 1 Orb")
    O2.charges = O2.charges - 1; O2.offer = true
    H2.Board({{spellId = 90010, quality = 0}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H2.Advance(0.5)
    check(CountAction(H2, "take") == 1, "2b: picks Common copy")
    OrbTaken(H2, O2, 90010, 0)
    H2.Advance(0.5)
    check(not M2.Active() and M2.Status().state == "DONE" and CountAction(H2, "orb-spend") == 1 and O2.redraws == 0,
        "2b: stops immediately after filling Common or better with Common (no extra upgrade Orb)")

    -- 2c. Start with 0 copies -> spend 1 Orb -> offer shows Rare -> pick Rare -> DONE!
    local H3, A3, O3 = FreshWorld()
    local M3 = Nexus.OrbAuto
    assert(A3.SetFirstLoadoutWishlistIdentity("OB Rare Fill", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    check(M3.Start(), "2c: Start succeeds")
    H3.Advance(0.5)
    O3.charges = O3.charges - 1; O3.offer = true
    H3.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H3.Advance(0.5)
    check(CountAction(H3, "take") == 1, "2c: picks Rare for Common or better")
    OrbTaken(H3, O3, 90012, 2)
    H3.Advance(0.5)
    check(not M3.Active() and M3.Status().state == "DONE" and CountAction(H3, "orb-spend") == 1,
        "2c: completes with Rare after 1 Orb")

    -- 2d. IN-FLIGHT ISOLATION (unsaved Wishlist editor toggle while OrbAuto spend is in flight):
    --     Toggling orBetter in the Wishlist editor draft does NOT mutate live targets
    --     or change how the in-flight Orb offer is handled!
    local H4, A4, O4 = FreshWorld()
    local M4 = Nexus.OrbAuto
    local WM4 = Nexus.WishlistModel.New()
    local Ctrl4 = Nexus.WishlistInternals.Controller.New({
        adapter = A4, model = WM4, store = Nexus.Store,
    })
    assert(A4.SetFirstLoadoutWishlistIdentity("InFlight Exact", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false},
    }))
    check(M4.Start(), "2d: Start exact run")
    H4.Advance(0.5)
    check(M4.Status().inflight == "spend", "2d: spend in flight")
    -- Open the Wishlist in the editor and toggle orBetter while spend is in flight (unsaved):
    assert(Ctrl4.BeginWishlist({
        name = "InFlight Exact",
        echoes = {{spellId = 90010, quality = 0, stacks = 1, locked = false}},
    }))
    check(Ctrl4.ToggleOrBetter(WM4.DraftKey(90010, A4.Catalog())) == "toggled", "2d: toggled in editor draft")
    check(Ctrl4.HasUnsavedEdits("InFlight Exact"), "2d: draft holds unsaved orBetter edit")
    O4.charges = O4.charges - 1; O4.offer = true
    H4.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H4.Advance(0.5)
    check(CountAction(H4, "take") == 0 and O4.redraws == 1,
        "2d: unsaved editor toggle did NOT flip in-flight exact Orb offer to pick Rare")

    -- 2e. IN-FLIGHT ISOLATION (saved orBetter edit during pending OrbRuntime roll):
    --     OrbRuntime detects the orBetter change via sameContent/fingerprint, pauses,
    --     and refuses to pick from the in-flight offer under the changed plan!
    local H5, A5, O5 = FreshWorld()
    local RT = Nexus.OrbRuntime
    assert(A5.SetFirstLoadoutWishlistIdentity("InFlight RT", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false},
    }))
    assert(RT.UseAssignedWishlist())
    assert(RT.Start(2))
    check(CountAction(H5, "orb-spend") == 1 and RT.Status().pending, "2e: spend pending in OrbRuntime")
    -- Save an orBetter edit to the assigned Wishlist while Orb roll is pending:
    assert(A5.SetFirstLoadoutWishlistIdentity("InFlight RT", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    RT.Pump()
    check(RT.Status().state == "PAUSED" and RT.Status().pending,
        "2e: saving an orBetter edit mid-roll pauses OrbRuntime rather than changing the in-flight roll")
    O5.charges = O5.charges - 1; O5.offer = true
    H5.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    RT.Pump()
    check(CountAction(H5, "take") == 0 and not RT.Resume(),
        "2e: paused OrbRuntime refuses to pick Rare from the old offer after orBetter edit")
end

------------------------------------------------------------------------
-- 3. Local persistence, WishlistModel / WishlistController editor flow,
--    EBH1 import/export notice, and Community Share notice.
------------------------------------------------------------------------
do
    local H, A = FreshWorld()
    local cat = A.Catalog()
    local WM = Nexus.WishlistModel.New()

    -- 3a. WishlistModel.ToggleOrBetter eligibility & lock clearing
    local pending = {}
    pending = WM.AddPending(pending, {spellId = 90010, quality = 0, maxStack = 3}, {catalog = cat})
    pending = WM.AddPending(pending, {spellId = 90012, quality = 2, maxStack = 3}, {catalog = cat})
    local kCommon = WM.DraftKey(90010, cat)
    local kRare = WM.DraftKey(90012, cat)

    local p1, res1 = WM.ToggleOrBetter(pending, kCommon)
    check(res1 == "toggled" and p1[kCommon].orBetter == true, "3a: Common row toggles to orBetter")
    local p2, res2 = WM.ToggleOrBetter(p1, kRare)
    check(res2 == "ineligible" and p2[kRare].orBetter == nil, "3a: Rare row refuses ToggleOrBetter")
    check(#WM.OrBetterSpellIds(p1) == 1 and WM.OrBetterSpellIds(p1)[1] == 90010, "3a: OrBetterSpellIds extracts Common")

    -- Tagging as locked clears orBetter immediately
    local pLocked, _, _, lockOut = WM.ToggleDesignLock(p1, {}, kCommon, {})
    check(lockOut == "tagged" and pLocked[kCommon].lockIntent == true and pLocked[kCommon].orBetter == nil,
        "3a: tagging Echo as locked clears orBetter")
    local _, resLocked = WM.ToggleOrBetter(pLocked, kCommon)
    check(resLocked == "ineligible", "3a: locked Echo refuses ToggleOrBetter")

    -- 3b. Local persistence round-trip via GameAdapter
    local echoes = {{spellId = 90010, quality = 0, stacks = 1, locked = false}}
    check(A.RememberWishlistOrBetter(echoes, "Local Plan", {90010}), "3b: RememberWishlistOrBetter saves")
    local stored = A.WishlistOrBetter(echoes, "Local Plan")
    check(type(stored) == "table" and #stored == 1 and stored[1] == 90010, "3b: WishlistOrBetter restores")
    assert(A.SetFirstLoadoutWishlistIdentity("Local Plan", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    local wl = A.Wishlist()
    check(wl and wl.entries[1].orBetter == true, "3b: GameAdapter.Wishlist restores orBetter")
    local assigned = A.AssignedWishlist()
    check(assigned and assigned.state == "ready" and assigned.entries[1].orBetter == true,
        "3b: GameAdapter.AssignedWishlist projects orBetter")

    -- Clearing orBetter removes stored record and restores exact default
    check(A.RememberWishlistOrBetter(echoes, "Local Plan", {}), "3b: clearing orBetter succeeds")
    assert(A.SetFirstLoadoutWishlistIdentity("Local Plan", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false},
    }))
    local wlExact = A.Wishlist()
    check(wlExact and wlExact.entries[1].orBetter == nil, "3b: cleared plan returns to exact default")

    -- 3c. Codec EBH1 format is unchanged; old/exported codes decode as exact
    local code = Nexus.Codec.EncodeEBH1(echoes, "WARRIOR", "Local Plan")
    local decoded = Nexus.Codec.DecodeEBH1(code, true)
    check(decoded and #decoded.entries == 1 and decoded.entries[1].orBetter == nil,
        "3c: EBH1 codes stay exact format and import without orBetter")

    -- 3d. WishlistController: ToggleOrBetter marks unsaved edits & ExportEntries reports dropped orBetter
    local Controller = Nexus.WishlistInternals.Controller.New({
        adapter = A, model = WM, store = Nexus.Store,
    })
    assert(Controller.BeginWishlist({
        name = "Edit Plan",
        echoes = {{spellId = 90010, quality = 0, stacks = 1, locked = false}},
    }))
    check(not Controller.HasUnsavedEdits("Edit Plan"), "3d: clean draft starts saved")
    local expClean, noteClean = Controller.ExportEntries()
    check(#expClean == 1 and noteClean == nil, "3d: exact draft exports with no omission note")

    check(Controller.ToggleOrBetter(kCommon) == "toggled", "3d: Controller.ToggleOrBetter toggles")
    check(Controller.HasUnsavedEdits("Edit Plan"), "3d: toggling orBetter marks draft as unsaved")
    local expOb, noteOb = Controller.ExportEntries()
    check(#expOb == 1 and type(noteOb) == "string" and noteOb:find("or better", 1, true),
        "3d: ExportEntries emits UI notice when dropping or-better: " .. tostring(noteOb))

    -- 3e. CommunityController.ShareSourceRoles reports orBetterDropped without changing format
    local commCtrl = Nexus.CommunityBuilds and Nexus.CommunityBuilds._controller
    if not commCtrl and Nexus.CommunityInternals and Nexus.CommunityInternals.Controller then
        commCtrl = Nexus.CommunityInternals.Controller.New({
            adapter = A, store = Nexus.Store, codec = Nexus.Codec,
            identity = Nexus.Identity, catalog = Nexus.BuildCatalog,
        })
    end
    assert(A.SetFirstLoadoutWishlistIdentity("Share Plan", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    local liveWl = A.Wishlist()
    check(liveWl and liveWl.orBetterIds and liveWl.orBetterIds[1] == 90010,
        "3e: live assigned Wishlist exposes orBetterIds for share notice")
    if commCtrl and type(commCtrl.ShareSourceRoles) == "function" then
        local rolesOb = commCtrl.ShareSourceRoles(liveWl)
        check(rolesOb and rolesOb.orBetterDropped == true,
            "3e: ShareSourceRoles flags orBetterDropped when sharing an or-better Wishlist")
        local rolesExact = commCtrl.ShareSourceRoles({
            name = "Exact Share Plan",
            entries = {{spellId = 90010, quality = 0, stacks = 1, locked = false}},
        })
        check(rolesExact and rolesExact.orBetterDropped == nil,
            "3e: ShareSourceRoles does not flag orBetterDropped for exact Wishlists")
    end
end

print("PER_ECHO_OR_BETTER_OK checks=" .. tostring(checks))
