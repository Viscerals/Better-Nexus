-- Per-Echo "or better" matching in the Wishlist editor, regular rolls,
-- Orb rolls, Wishlist progress display, local persistence, copy/export/share
-- notices, and in-flight Orb roll isolation.
local checks = 0
local function check(v, msg)
    assert(v, msg or "check failed")
    checks = checks + 1
end

local function FreshWorld(initialDB)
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
    Nexus = nil; NexusDB = initialDB; WishlistRealizerDB = nil
    SlashCmdList = nil; ProjectEbonhold = nil

    local H = dofile("tests/prototype/harness.lua")
    if initialDB ~= nil then NexusDB = H.Clone(initialDB) end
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

------------------------------------------------------------------------
-- 4. Regression (Review #1): Freeze ONLY the rarity preference used by
--    the paid OrbAuto action (spend + redraw, both edit directions).
------------------------------------------------------------------------
do
    -- 4a. Exact -> spend -> save Or better -> Rare-only offer MUST stay Exact;
    --     the later paid redraw uses live Or better and picks Rare.
    local H, A, O = FreshWorld()
    local M = Nexus.OrbAuto
    H.granted["Disposable Source"] = {{spellId = 90030, quality = 0}, {spellId = 90030, quality = 0}}
    H.Notify(); A.Poll()
    assert(A.SetFirstLoadoutWishlistIdentity("Auto Freeze E2OB", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false},
    }))
    check(M.Start(), "4a: Start exact OrbAuto run")
    H.Advance(0.5)
    check(M.Status().inflight == "spend" and CountAction(H, "orb-spend") == 1, "4a: spend in flight")
    -- Save the Wishlist as Or better while spend is in flight:
    assert(A.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1, locked = false}}, "Auto Freeze E2OB", {90010}))
    assert(A.SetFirstLoadoutWishlistIdentity("Auto Freeze E2OB", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    -- Deliver Rare-only offer for that Exact spend -> MUST NOT pick Rare (must redraw instead):
    O.charges = O.charges - 1; O.offer = true
    H.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H.Advance(0.5)
    check(CountAction(H, "take") == 0 and O.redraws == 1 and M.Status().inflight == "redraw",
        "4a: paid Exact spend offer stays Exact after saving Or better (no Rare pick; redraws)")
    -- While that redraw is still pending on the OLD choice table, still do NOT pick Rare off old board:
    H.Advance(0.5)
    check(CountAction(H, "take") == 0, "4a: pending redraw waiting tick does not pick Rare from old Exact offer")
    -- Later paid redraw delivers a NEW Rare-only choice table -> uses live Or better and picks Rare!
    O.charges = O.charges - 1
    H.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H.Advance(0.5)
    check(CountAction(H, "take") == 1, "4a: later paid redraw uses updated Or better and picks Rare")
    OrbTaken(H, O, 90012, 2)
    H.Advance(0.5)
    check(not M.Active() and M.Status().state == "DONE", "4a: completes cleanly after picking Rare")

    -- 4b. Inverse edit on spend: Or better (2 stacks) -> spend -> save Exact ->
    --     first Rare-only offer MUST stay Or better (picks Rare); second spend uses live Exact!
    local H2, A2, O2 = FreshWorld()
    local M2 = Nexus.OrbAuto
    H2.granted["Disposable Source"] = {{spellId = 90030, quality = 0}, {spellId = 90030, quality = 0}}
    H2.Notify(); A2.Poll()
    assert(A2.SetFirstLoadoutWishlistIdentity("Auto Freeze OB2E", {
        {spellId = 90010, quality = 0, stacks = 2, locked = false, orBetter = true},
    }))
    check(M2.Start(), "4b: Start Or better OrbAuto run")
    H2.Advance(0.5)
    check(M2.Status().inflight == "spend" and CountAction(H2, "orb-spend") == 1, "4b: 1st spend in flight")
    -- Save as Exact while 1st spend is in flight:
    assert(A2.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 2, locked = false}}, "Auto Freeze OB2E", {}))
    assert(A2.SetFirstLoadoutWishlistIdentity("Auto Freeze OB2E", {
        {spellId = 90010, quality = 0, stacks = 2, locked = false},
    }))
    -- Deliver Rare-only offer for 1st spend -> MUST still be handled as Or better and pick Rare!
    O2.charges = O2.charges - 1; O2.offer = true
    H2.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H2.Advance(0.5)
    check(CountAction(H2, "take") == 1 and O2.redraws == 0,
        "4b: paid Or better spend offer stays Or better after saving Exact (picks Rare)")
    OrbTaken(H2, O2, 90012, 2)
    -- 2nd spend runs under live Exact:
    H2.Advance(0.5)
    check(CountAction(H2, "orb-spend") == 2 and M2.Status().inflight == "spend", "4b: 2nd spend sent under Exact")
    O2.charges = O2.charges - 1; O2.offer = true
    H2.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H2.Advance(0.5)
    check(CountAction(H2, "take") == 1 and O2.redraws == 1,
        "4b: later paid spend uses updated Exact and redraws Rare-only offer")

    -- 4c. Pending redraw (Exact -> save Or better while redraw is pending):
    --     neither an in-place card change nor the redrawn Rare-only answer picks Rare;
    --     the NEXT redraw (paid after saving Or better) uses Or better and picks Rare!
    local H3, A3, O3 = FreshWorld()
    local M3 = Nexus.OrbAuto
    O3.offer = true
    H3.Board({{spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}, {spellId = 90030, quality = 0}})
    assert(A3.SetFirstLoadoutWishlistIdentity("Auto Redraw E2OB", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false},
    }))
    check(M3.Start(), "4c: Start on open miss offer sends Exact redraw")
    check(M3.Status().inflight == "redraw" and O3.redraws == 1, "4c: Exact redraw in flight")
    -- Save as Or better while redraw is pending:
    assert(A3.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1, locked = false}}, "Auto Redraw E2OB", {90010}))
    assert(A3.SetFirstLoadoutWishlistIdentity("Auto Redraw E2OB", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    -- In-place mutation of the same choice table to Rare -> MUST NOT pick Rare while Exact redraw pending:
    H3.perks.currentChoice[1] = {spellId = 90012, quality = 2}
    H3.Advance(0.5)
    check(CountAction(H3, "take") == 0, "4c: in-place Rare during pending Exact redraw is not picked")
    -- Redraw answer arrives (new choice table with Rare-only) -> MUST STILL stay Exact and trigger 2nd redraw!
    O3.charges = O3.charges - 1
    H3.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H3.Advance(0.5)
    check(CountAction(H3, "take") == 0 and O3.redraws == 2 and M3.Status().inflight == "redraw",
        "4c: paid Exact redraw answer stays Exact after saving Or better; 2nd redraw starts under Or better")
    -- 2nd redraw (paid after saving Or better) delivers Rare-only -> picks Rare!
    O3.charges = O3.charges - 1
    H3.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H3.Advance(0.5)
    check(CountAction(H3, "take") == 1, "4c: subsequent paid redraw uses live Or better and picks Rare")

    -- 4d. Inverse pending redraw (Or better -> save Exact while redraw is pending):
    --     redrawn Rare-only answer MUST STILL be handled as Or better (picks Rare);
    --     subsequent spend uses live Exact!
    local H4, A4, O4 = FreshWorld()
    local M4 = Nexus.OrbAuto
    H4.granted["Disposable Source"] = {{spellId = 90030, quality = 0}, {spellId = 90030, quality = 0}}
    H4.Notify(); A4.Poll()
    O4.offer = true
    H4.Board({{spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}, {spellId = 90030, quality = 0}})
    assert(A4.SetFirstLoadoutWishlistIdentity("Auto Redraw OB2E", {
        {spellId = 90010, quality = 0, stacks = 2, locked = false, orBetter = true},
    }))
    check(M4.Start(), "4d: Start on open miss offer sends Or better redraw")
    check(M4.Status().inflight == "redraw" and O4.redraws == 1, "4d: Or better redraw in flight")
    -- Save as Exact while redraw is pending:
    assert(A4.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 2, locked = false}}, "Auto Redraw OB2E", {}))
    assert(A4.SetFirstLoadoutWishlistIdentity("Auto Redraw OB2E", {
        {spellId = 90010, quality = 0, stacks = 2, locked = false},
    }))
    -- Redraw answer arrives with Rare-only -> MUST still use Or better and pick Rare!
    O4.charges = O4.charges - 1
    H4.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H4.Advance(0.5)
    check(CountAction(H4, "take") == 1, "4d: paid Or better redraw answer stays Or better after saving Exact")
    OrbTaken(H4, O4, 90012, 2)
    -- Next spend uses live Exact -> Rare-only offer redraws instead of picking Rare!
    H4.Advance(0.5)
    check(CountAction(H4, "orb-spend") == 1 and M4.Status().inflight == "spend", "4d: later spend sent")
    O4.charges = O4.charges - 1; O4.offer = true
    H4.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H4.Advance(0.5)
    check(CountAction(H4, "take") == 1 and O4.redraws == 2,
        "4d: later spend after inverse redraw uses live Exact and redraws Rare-only offer")
end

------------------------------------------------------------------------
-- 5. Regression (Review #2): Persist by Wishlist identity, NEVER by
--    another Wishlist's matching content (including EBH1 import, reopen,
--    reselect, reload, and switching back to Exact).
------------------------------------------------------------------------
do
    local function SeedServerSlots(H, includeBeta)
        H.perks.serverActiveSlot = 1
        local slots = {
            [1] = {name = "Build One", verified = true, echoes = {{spellId = 90030, quality = 0, stacks = 1}}},
            [2] = {name = "Build Two", verified = true, echoes = {{spellId = 90030, quality = 0, stacks = 1}}},
            [6] = {name = "Alpha", verified = false, echoes = {{spellId = 90010, quality = 0, stacks = 1}}},
            [8] = {name = "Imported", verified = false, echoes = {{spellId = 90010, quality = 0, stacks = 1}}},
        }
        if includeBeta then
            slots[7] = {name = "Beta", verified = false, echoes = {{spellId = 90010, quality = 0, stacks = 1}}}
        end
        H.perks.serverBuildSlots = slots
        H.Notify()
    end

    local function FindCandidate(A, name, slot)
        for _, c in ipairs(A.GetWishlistCandidates()) do
            if c.name == name and (slot == nil or tonumber(c.slot) == slot) then return c end
        end
        return nil
    end

    local H, A = FreshWorld()
    SeedServerSlots(H, true)
    A.Poll()
    local WM = Nexus.WishlistModel.New()
    local Ctrl = Nexus.WishlistInternals.Controller.New({model = WM, store = Nexus.Store})
    Ctrl.Initialize(A)
    local echoes = {{spellId = 90010, quality = 0, stacks = 1, locked = false}}

    -- Save Alpha with Or better; leave Beta Exact; import EBH1 into Imported as Exact.
    check(A.RememberWishlistOrBetter(echoes, "Alpha", {90010}, 6), "5a: remember Alpha Or better")
    check(A.RememberWishlistOrBetter(echoes, "Beta", {}, 7), "5a: keep Beta Exact")

    -- EBH1 import of identical Echoes MUST start and remain Exact!
    local code = Nexus.Codec.EncodeEBH1(echoes, "WARRIOR", "Imported")
    local decoded = Nexus.Codec.DecodeEBH1(code, true)
    local okImp = Ctrl.LoadImported(decoded, "Imported")
    check(okImp and not Ctrl.HasOrBetter(), "5a: EBH1 import with identical content starts Exact")

    -- Reopen Alpha, Beta, and Imported from server candidates:
    local candA = assert(FindCandidate(A, "Alpha", 6), "5b: find Alpha candidate")
    local candB = assert(FindCandidate(A, "Beta", 7), "5b: find Beta candidate")
    local candC = assert(FindCandidate(A, "Imported", 8), "5b: find Imported candidate")
    assert(Ctrl.BeginWishlist(candA))
    check(Ctrl.HasOrBetter(), "5b: reopening Alpha restores Or better")
    assert(Ctrl.BeginWishlist(candB))
    check(not Ctrl.HasOrBetter(), "5b: reopening identical-content Beta stays Exact")
    assert(Ctrl.BeginWishlist(candC))
    check(not Ctrl.HasOrBetter(), "5b: reopening identical-content Imported stays Exact")

    -- Reselect Alpha onto Loadout 1 and Beta onto Loadout 2:
    check(A.SetLoadoutWishlist(1, 6, candA), "5c: assign Alpha to Loadout 1")
    check(A.SetLoadoutWishlist(2, 7, candB), "5c: assign Beta to Loadout 2")
    H.perks.serverActiveSlot = 1; H.Notify(); A.Poll()
    local wl1 = A.Wishlist()
    check(wl1 and wl1.name == "Alpha" and wl1.entries[1].orBetter == true,
        "5c: Loadout 1 (Alpha) keeps Or better after reselect")
    H.perks.serverActiveSlot = 2; H.Notify(); A.Poll()
    local wl2 = A.Wishlist()
    check(wl2 and wl2.name == "Beta" and wl2.entries[1].orBetter == nil,
        "5c: Loadout 2 (Beta) stays Exact after reselect")

    -- Reload simulation (fresh world booted with persisted NexusDB) with BOTH mirrors AND with Beta mirror missing!
    local savedDB = H.Clone(NexusDB)
    local function ReloadAndCheck(includeBeta, tag)
        local Hr, Ar = FreshWorld(savedDB)
        SeedServerSlots(Hr, includeBeta)
        Ar.Poll()
        Hr.perks.serverActiveSlot = 1; Hr.Notify(); Ar.Poll()
        local r1 = Ar.Wishlist()
        check(r1 and r1.name == "Alpha" and r1.entries[1].orBetter == true,
            tag .. ": Alpha keeps Or better after reload")
        Hr.perks.serverActiveSlot = 2; Hr.Notify(); Ar.Poll()
        local r2 = Ar.Wishlist()
        check(r2 and r2.entries[1].orBetter == nil,
            tag .. ": Beta stays Exact after reload (never inherits Alpha)")
        local WMr = Nexus.WishlistModel.New()
        local Ctrlr = Nexus.WishlistInternals.Controller.New({model = WMr, store = Nexus.Store})
        Ctrlr.Initialize(Ar)
        local cA = assert(FindCandidate(Ar, "Alpha", 6))
        assert(Ctrlr.BeginWishlist(cA))
        check(Ctrlr.HasOrBetter(), tag .. ": reopening Alpha after reload keeps Or better")
        if includeBeta then
            local cB = assert(FindCandidate(Ar, "Beta", 7))
            assert(Ctrlr.BeginWishlist(cB))
            check(not Ctrlr.HasOrBetter(), tag .. ": reopening Beta after reload stays Exact")
        end
        return Hr, Ar, WMr, Ctrlr
    end

    ReloadAndCheck(true, "5d-both-mirrors")
    local Hr, Ar, _, Ctrlr = ReloadAndCheck(false, "5d-beta-mirror-absent")
    SeedServerSlots(Hr, true); Ar.Poll()

    -- Switching Alpha back to Exact (including when Loadout 1 stored orBetterIds directly) MUST persist!
    assert(Ar.SetLoadoutWishlistIdentity(1, "Alpha", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    check(Ar.RememberWishlistOrBetter(echoes, "Alpha", {}, 6), "5e: switch Alpha back to Exact")
    Hr.perks.serverActiveSlot = 1; Hr.Notify(); Ar.Poll()
    local wlAfterClear = Ar.Wishlist()
    check(wlAfterClear and wlAfterClear.entries[1].orBetter == nil,
        "5e: Loadout 1 (Alpha) immediately reflects Exact after clearing")
    local cA2 = assert(FindCandidate(Ar, "Alpha", 6))
    assert(Ctrlr.BeginWishlist(cA2))
    check(not Ctrlr.HasOrBetter(), "5e: reopening Alpha after switching to Exact stays Exact")
    check(Ar.SetLoadoutWishlist(1, 6, cA2), "5e: reselecting Alpha keeps Exact")

    -- Reload after switching Alpha back to Exact:
    local savedExactDB = Hr.Clone(NexusDB)
    local He, Ae = FreshWorld(savedExactDB)
    SeedServerSlots(He, true); Ae.Poll()
    He.perks.serverActiveSlot = 1; He.Notify(); Ae.Poll()
    local wlReloadExact = Ae.Wishlist()
    check(wlReloadExact and wlReloadExact.entries[1].orBetter == nil,
        "5e: Alpha stays Exact across reload")
    -- And switching Alpha back to Exact via SetLoadoutWishlistIdentity also clears stale wishlistOrBetter:
    assert(Ae.RememberWishlistOrBetter(echoes, "Alpha", {90010}, 6))
    assert(Ae.SetLoadoutWishlistIdentity(1, "Alpha", echoes))
    He.perks.serverActiveSlot = 1; He.Notify(); Ae.Poll()
    local wlIdExact = Ae.Wishlist()
    check(wlIdExact and wlIdExact.entries[1].orBetter == nil,
        "5e: SetLoadoutWishlistIdentity with Exact clears stale wishlistOrBetter for Alpha")

    -- Same-name, different-slot isolation: slot 6 "Twin" = Or better, slot 7 "Twin" = Exact
    local Ht, At = FreshWorld()
    Ht.perks.serverActiveSlot = 1
    Ht.perks.serverBuildSlots = {
        [1] = {name = "Build One", verified = true, echoes = {{spellId = 90030, quality = 0, stacks = 1}}},
        [6] = {name = "Twin", verified = false, echoes = {{spellId = 90010, quality = 0, stacks = 1}}},
        [7] = {name = "Twin", verified = false, echoes = {{spellId = 90010, quality = 0, stacks = 1}}},
    }
    Ht.Notify(); At.Poll()
    check(At.RememberWishlistOrBetter(echoes, "Twin", {90010}, 6), "5f: remember slot 6 Twin Or better")
    local WMt = Nexus.WishlistModel.New()
    local Ctrlt = Nexus.WishlistInternals.Controller.New({model = WMt, store = Nexus.Store})
    Ctrlt.Initialize(At)
    assert(Ctrlt.BeginWishlist(assert(FindCandidate(At, "Twin", 6))))
    check(Ctrlt.HasOrBetter(), "5f: slot 6 Twin keeps Or better")
    assert(Ctrlt.BeginWishlist(assert(FindCandidate(At, "Twin", 7))))
    check(not Ctrlt.HasOrBetter(), "5f: slot 7 Twin stays Exact despite identical name and content")
end

------------------------------------------------------------------------
-- 6. Regression (Review #3): Allocate owned copies ONCE, with locked
--    Exact first, across regular rolling, Orb progress/sources/Auto,
--    and HUD progress + extra-copy (shed) display.
------------------------------------------------------------------------
do
    local H, A = FreshWorld()
    local Model = Nexus.Model
    local Strategy = Nexus.Strategy
    local EchoWeaver = Nexus.EchoWeaver
    local OrbPolicy = Nexus.OrbPolicy
    local M = Nexus.OrbAuto
    local MainVM = Nexus.MainInternals.ViewModel.New({
        model = Model,
        ratchet = Nexus.Ratchet,
        wishlistModel = Nexus.WishlistModel.New(),
        qualityName = function(q) return ({"Common", "Uncommon", "Rare", "Epic", "Legendary"})[(tonumber(q) or 0) + 1] or "?" end,
        qualityLabel = function(q) return ({"Common", "Uncommon", "Rare", "Epic", "Legendary"})[(tonumber(q) or 0) + 1] or "?" end,
    })
    local cat = A.Catalog()
    local fam = cat.familyOf[90010]

    local inlineEntries = {
        {spellId = 90012, quality = 2, stacks = 1, family = fam, locked = true},
        {spellId = 90010, quality = 0, stacks = 1, family = fam, locked = false, orBetter = true},
    }
    local wlInline = {
        name = "Locked Plus Flex",
        entries = inlineEntries,
        byFamily = {
            [fam] = {
                targetStacks = 2, wishedQuality = 0, spellId = 90010,
                qualityTiers = {{q = 0, n = 1, spellId = 90010}, {q = 2, n = 1, spellId = 90012}},
            },
        },
    }
    local planInline = Strategy.Compile(cat, wlInline, {})
    local wlDesignForm = {
        name = "Locked Plus Flex (Design)",
        entries = {
            {spellId = 90010, quality = 0, stacks = 1, family = fam, locked = false, orBetter = true},
        },
        byFamily = wlInline.byFamily,
    }
    local designTargets = {[90012] = 1}
    local orbCatalog = {
        [90010] = {spellId = 90010, name = "Quick Hands", quality = 0, maxStack = 3, group = "g:9001", available = true},
        [90011] = {spellId = 90011, name = "Quick Hands", quality = 1, maxStack = 3, group = "g:9001", available = true},
        [90012] = {spellId = 90012, name = "Quick Hands", quality = 2, maxStack = 3, group = "g:9001", available = true},
        [90030] = {spellId = 90030, name = "Disposable Source", quality = 0, maxStack = 4, group = "g:9003", available = true},
    }
    local orbTargets = OrbPolicy.Normalize(inlineEntries)
    local noLocked = {synced = true, bySpell = {}, byFamily = {}, occupied = 0, records = {}}

    -- 6a. ONE owned Rare (0 locked owned): reserved for locked Rare; flexible Common stays UNMET everywhere!
    local owned1Rare = {synced = true, bySpell = {[90012] = 1}, byFamily = {[fam] = 1}}
    for _, mode in ipairs({"released", "adaptive"}) do
        local dec = EchoWeaver.DecideNexus({
            plan = planInline, catalog = cat, owned = owned1Rare, locked = noLocked,
            horizon = 10, charges = {trustworthy = true, banish = 0, freeze = 0, reroll = 2},
            rollingPolicy = mode,
            board = {cards = {
                {spellId = 90012, quality = 2},
                {spellId = 90031, quality = 0},
                {spellId = 90032, quality = 1},
            }},
        })
        check(dec.type == "take" and dec.spellId == 90012 and dec.outstanding == 1,
            "6a EchoWeaver (" .. mode .. "): 1 Rare reserved for locked Rare; Common orBetter remains unmet")
    end

    local sOrb1 = {granted = {["90012:2"] = 1, ["90030:0"] = 1}, locked = {}, catalog = orbCatalog}
    local op1 = OrbPolicy.Progress(orbTargets, sOrb1)
    check(op1.permanentMissing == 1 and op1.rolledMissing == 1,
        "6a OrbPolicy.Progress: 1 Rare reserved for locked Rare; flexible Common stays missing")
    local src1 = OrbPolicy.Sources(orbTargets, sOrb1)
    check(#src1 == 1 and src1[1].spellId == 90030,
        "6a OrbPolicy.Sources: reserved Rare is NOT offered as surplus source")

    local m1 = Model.WishlistEntryProgress(inlineEntries, owned1Rare, noLocked, cat)
    check(m1.lockedHave == 0 and m1.ordinaryHave == 0 and m1.ordinaryWant == 1 and m1.reservedBySpell[90012] == 1,
        "6a Model.WishlistEntryProgress: 1 Rare reserved for locked Rare; flexible Common stays 0/1")

    local hud1Inline = MainVM.BuildProgress({
        plan = planInline, owned = owned1Rare, catalog = cat, wishlist = wlInline, lockedOwned = noLocked,
    })
    check(hud1Inline.owned == 0 and hud1Inline.total == 1 and #hud1Inline.missing == 1 and #hud1Inline.shed == 0,
        "6a MainViewModel (inline): 0/1 rolled progress and 0 extra copies with 1 Rare")
    local hud1Design = MainVM.BuildProgress({
        plan = planInline, owned = owned1Rare, catalog = cat, wishlist = wlDesignForm,
        lockedOwned = noLocked, designTargets = designTargets,
    })
    check(hud1Design.owned == 0 and hud1Design.total == 1 and #hud1Design.missing == 1 and #hud1Design.shed == 0,
        "6a MainViewModel (designTargets): 0/1 rolled progress and 0 extra copies with 1 Rare")

    -- OrbAuto MUST NOT declare the Wishlist full with 1 owned Rare!
    H.granted = {
        ["Quick Hands"] = {{spellId = 90012, quality = 2}},
        ["Disposable Source"] = {{spellId = 90030, quality = 0}},
    }
    H.locked = {}
    H.Notify(); A.Poll()
    assert(A.SetFirstLoadoutWishlistIdentity("Locked Plus Flex Auto", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }, {[90012] = 1}))
    local can1, why1 = M.CanStart()
    check(can1 == true, "6a OrbAuto.CanStart: does NOT declare Wishlist full with 1 Rare (" .. tostring(why1) .. ")")

    -- 6b. TWO owned Rares (0 locked owned): both targets count; NEITHER Rare is extra or a source!
    local owned2Rare = {synced = true, bySpell = {[90012] = 2}, byFamily = {[fam] = 2}}
    for _, mode in ipairs({"released", "adaptive"}) do
        local dec = EchoWeaver.DecideNexus({
            plan = planInline, catalog = cat, owned = owned2Rare, locked = noLocked,
            horizon = 10, charges = {trustworthy = true, banish = 0, freeze = 0, reroll = 2},
            rollingPolicy = mode,
            board = {cards = {
                {spellId = 90012, quality = 2},
                {spellId = 90031, quality = 0},
                {spellId = 90032, quality = 1},
            }},
        })
        check(dec.outstanding == 0,
            "6b EchoWeaver (" .. mode .. "): 2 Rares satisfy both locked Rare reservation and flexible Common")
    end

    local sOrb2 = {granted = {["90012:2"] = 2, ["90030:0"] = 1}, locked = {}, catalog = orbCatalog}
    local op2 = OrbPolicy.Progress(orbTargets, sOrb2)
    check(op2.permanentMissing == 1 and op2.rolledMissing == 0,
        "6b OrbPolicy.Progress: 2 Rares satisfy flexible Common while reserving 1st for locked Rare")
    local src2 = OrbPolicy.Sources(orbTargets, sOrb2)
    check(#src2 == 1 and src2[1].spellId == 90030,
        "6b OrbPolicy.Sources: NEITHER of the 2 reserved Rares is offered as surplus source")

    local m2 = Model.WishlistEntryProgress(inlineEntries, owned2Rare, noLocked, cat)
    check(m2.lockedHave == 0 and m2.ordinaryHave == 1 and m2.ordinaryWant == 1 and m2.reservedBySpell[90012] == 2,
        "6b Model.WishlistEntryProgress: 2 Rares satisfy flexible Common and reserve both copies")

    local hud2Inline = MainVM.BuildProgress({
        plan = planInline, owned = owned2Rare, catalog = cat, wishlist = wlInline, lockedOwned = noLocked,
    })
    check(hud2Inline.owned == 1 and hud2Inline.total == 1 and #hud2Inline.missing == 0 and #hud2Inline.shed == 0,
        "6b MainViewModel (inline): 1/1 rolled progress and 0 extra copies with 2 Rares")
    local hud2Design = MainVM.BuildProgress({
        plan = planInline, owned = owned2Rare, catalog = cat, wishlist = wlDesignForm,
        lockedOwned = noLocked, designTargets = designTargets,
    })
    check(hud2Design.owned == 1 and hud2Design.total == 1 and #hud2Design.missing == 0 and #hud2Design.shed == 0,
        "6b MainViewModel (designTargets): 1/1 rolled progress and 0 extra copies with 2 Rares")

    -- OrbAuto declares rolled targets complete with 2 owned Rares (0 Orbs needed):
    H.granted = {
        ["Quick Hands"] = {{spellId = 90012, quality = 2}, {spellId = 90012, quality = 2}},
        ["Disposable Source"] = {{spellId = 90030, quality = 0}},
    }
    H.Notify(); A.Poll()
    local can2, why2 = M.CanStart()
    check(not can2 and tostring(why2):find("complete", 1, true),
        "6b OrbAuto.CanStart: declares rolled targets complete with 2 Rares")

    -- 6c. THREE owned Rares (0 locked owned): 3rd Rare IS extra / surplus!
    local owned3Rare = {synced = true, bySpell = {[90012] = 3}, byFamily = {[fam] = 3}}
    local sOrb3 = {granted = {["90012:2"] = 3}, locked = {}, catalog = orbCatalog}
    local src3 = OrbPolicy.Sources(orbTargets, sOrb3)
    check(#src3 == 1 and src3[1].spellId == 90012 and src3[1].excess == 1,
        "6c OrbPolicy.Sources: 3rd Rare has excess=1 (no double-counting of locked reservation)")
    local hud3Design = MainVM.BuildProgress({
        plan = planInline, owned = owned3Rare, catalog = cat, wishlist = wlDesignForm,
        lockedOwned = noLocked, designTargets = designTargets,
    })
    check(#hud3Design.shed == 1, "6c MainViewModel: 3rd Rare is shown as 1 extra copy")
end

------------------------------------------------------------------------
-- 7. Regression (Follow-up #1): Separate resolving a paid Orb offer
--    from paying for a new redraw, including Stop -> Save -> Start
--    when the answer arrives while stopped.
------------------------------------------------------------------------
do
    -- 7a. Start with Exact Common + owned Rare of same Echo + unrelated disposable
    --     source. Spend once, then save Common-or-better before the answer.
    --     On a board without Exact Common: zero picks under original Exact rule,
    --     AND zero redraws because the CURRENT Wishlist is already full!
    local H, A, O = FreshWorld()
    local M = Nexus.OrbAuto
    H.granted = {
        ["Quick Hands"] = {{spellId = 90012, quality = 2}},
        ["Disposable Source"] = {{spellId = 90030, quality = 0}},
    }
    H.Notify(); A.Poll()
    assert(A.SetFirstLoadoutWishlistIdentity("PaidVsRedraw Full", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false},
    }))
    check(M.Start(), "7a: Start Exact Common run while holding Rare + disposable source")
    H.Advance(0.5)
    check(CountAction(H, "orb-spend") == 1 and M.Status().inflight == "spend",
        "7a: 1 Orb spent under Exact Common")
    -- Save Common-or-better before the offer arrives (current Wishlist is now full via owned Rare):
    assert(A.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1, locked = false}}, "PaidVsRedraw Full", {90010}))
    assert(A.SetFirstLoadoutWishlistIdentity("PaidVsRedraw Full", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    -- Deliver an offer without Exact Common (has Rare + 2 junk):
    O.charges = O.charges - 1; O.offer = true
    H.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H.Advance(0.5)
    check(CountAction(H, "take") == 0 and O.redraws == 0 and CountAction(H, "orb-spend") == 1
        and not M.Active() and M.Status().state == "DONE",
        "7a: miss under original Exact rule stops with ZERO redraws when current Wishlist is full")

    -- 7b. Stop -> Save Common-or-better -> answer arrives with Exact Common while
    --     stopped -> Start: zero actions while stopped, CanStart & Start accept
    --     the still-open offer under its original rule, one Exact Common pick,
    --     no duplicate spend or redraw!
    local H2, A2, O2 = FreshWorld()
    local M2 = Nexus.OrbAuto
    H2.granted = {
        ["Quick Hands"] = {{spellId = 90012, quality = 2}},
        ["Disposable Source"] = {{spellId = 90030, quality = 0}},
    }
    H2.Notify(); A2.Poll()
    assert(A2.SetFirstLoadoutWishlistIdentity("StopSaveStart Pick", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false},
    }))
    check(M2.Start(), "7b: Start Exact Common run")
    H2.Advance(0.5)
    check(CountAction(H2, "orb-spend") == 1 and M2.Status().inflight == "spend", "7b: spend in flight")
    check(M2.Stop(), "7b: Stop before offer arrives")
    -- Save Common-or-better while stopped (current Wishlist is now full via owned Rare):
    assert(A2.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1, locked = false}}, "StopSaveStart Pick", {90010}))
    assert(A2.SetFirstLoadoutWishlistIdentity("StopSaveStart Pick", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    -- Board arrives with Exact Common while stopped:
    O2.charges = O2.charges - 1; O2.offer = true
    H2.Board({{spellId = 90010, quality = 0}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    -- Check CanStart both BEFORE and AFTER stopped OnUpdate settles carried:
    local canBefore, whyBefore = M2.CanStart()
    check(canBefore == true, "7b: CanStart accepts open paid offer before OnUpdate (" .. tostring(whyBefore) .. ")")
    H2.Advance(0.5)
    check(CountAction(H2, "take") == 0 and CountAction(H2, "orb-spend") == 1 and O2.redraws == 0,
        "7b: zero actions sent while stopped")
    local canAfter, whyAfter = M2.CanStart()
    check(canAfter == true, "7b: CanStart accepts open paid offer after OnUpdate (" .. tostring(whyAfter) .. ")")
    local okStart, whyStart = M2.Start()
    check(okStart == true, "7b: Start accepts open paid offer (" .. tostring(whyStart) .. ")")
    check(CountAction(H2, "take") == 1 and CountAction(H2, "orb-spend") == 1 and O2.redraws == 0,
        "7b: Start makes one original-rule Exact Common pick with no duplicate spend or redraw")
    local lastTake
    for _, act in ipairs(H2.actions) do if act[1] == "take" then lastTake = act[2] end end
    check(lastTake == 90010, "7b: picked Exact Common 90010 under original rule")
    OrbTaken(H2, O2, 90010, 0)
    H2.Advance(0.5)
    check(not M2.Active() and M2.Status().state == "DONE"
        and CountAction(H2, "orb-spend") == 1 and O2.redraws == 0,
        "7b: finishes cleanly after original-rule pick with no extra spend or redraw")

    -- 7c. Stop -> Save Common-or-better -> board arrives WITHOUT Exact Common while
    --     stopped -> CanStart & Start reject as already complete (no paid redraw)!
    local H3, A3, O3 = FreshWorld()
    local M3 = Nexus.OrbAuto
    H3.granted = {
        ["Quick Hands"] = {{spellId = 90012, quality = 2}},
        ["Disposable Source"] = {{spellId = 90030, quality = 0}},
    }
    H3.Notify(); A3.Poll()
    assert(A3.SetFirstLoadoutWishlistIdentity("StopSaveStart Full", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false},
    }))
    check(M3.Start(), "7c: Start Exact Common run")
    H3.Advance(0.5)
    check(M3.Stop(), "7c: Stop before offer arrives")
    assert(A3.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1, locked = false}}, "StopSaveStart Full", {90010}))
    assert(A3.SetFirstLoadoutWishlistIdentity("StopSaveStart Full", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    O3.charges = O3.charges - 1; O3.offer = true
    H3.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H3.Advance(0.5)
    local canMiss, whyMiss = M3.CanStart()
    check(not canMiss and tostring(whyMiss):find("complete", 1, true),
        "7c: CanStart refuses miss offer when current Wishlist is already complete")
    local okMiss = M3.Start()
    check(not okMiss and CountAction(H3, "take") == 0 and O3.redraws == 0 and CountAction(H3, "orb-spend") == 1,
        "7c: Start refuses without redrawing or spending")

    -- 7d. Timed retry of an unanswered redraw: start Exact Common with an owned
    --     Rare + disposable source -> paid miss sends 1 redraw -> leave redraw
    --     unanswered (same board & charge count) -> save Common-or-better ->
    --     advance past existing retry interval (20s): current Wishlist is full,
    --     so redraw count stays at 1 (no paid retry redraw)!
    local H4, A4, O4 = FreshWorld()
    local M4 = Nexus.OrbAuto
    H4.granted = {
        ["Quick Hands"] = {{spellId = 90012, quality = 2}},
        ["Disposable Source"] = {{spellId = 90030, quality = 0}},
    }
    H4.Notify(); A4.Poll()
    assert(A4.SetFirstLoadoutWishlistIdentity("TimedRetry Full", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false},
    }))
    check(M4.Start(), "7d: Start Exact Common run")
    H4.Advance(0.5)
    check(CountAction(H4, "orb-spend") == 1 and M4.Status().inflight == "spend", "7d: 1 Orb spent")
    -- Deliver paid miss offer -> OrbAuto sends 1 redraw:
    O4.charges = O4.charges - 1; O4.offer = true
    H4.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H4.Advance(0.5)
    check(O4.redraws == 1 and M4.Status().inflight == "redraw" and CountAction(H4, "take") == 0,
        "7d: paid miss sent 1 redraw")
    -- Leave redraw unanswered with the SAME board and SAME charge count, save Common-or-better:
    assert(A4.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1, locked = false}}, "TimedRetry Full", {90010}))
    assert(A4.SetFirstLoadoutWishlistIdentity("TimedRetry Full", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    -- Advance past ANSWER_GIVEUP (20s) retry interval:
    H4.Advance(25, 0.5)
    check(O4.redraws == 1 and CountAction(H4, "take") == 0 and CountAction(H4, "orb-spend") == 1,
        "7d: timed retry does NOT send a second redraw when current Wishlist is already full (redraws=" .. tostring(O4.redraws) .. ")")

    -- 7e. Same pending redraw after saving Common-or-better: if the already-paid
    --     redraw's answer arrives before retry with Exact Common on the board,
    --     OrbAuto still picks Exact Common under its original rule (0 extra redraws)!
    local H5, A5, O5 = FreshWorld()
    local M5 = Nexus.OrbAuto
    H5.granted = {
        ["Quick Hands"] = {{spellId = 90012, quality = 2}},
        ["Disposable Source"] = {{spellId = 90030, quality = 0}},
    }
    H5.Notify(); A5.Poll()
    assert(A5.SetFirstLoadoutWishlistIdentity("TimedRetry AnswerPick", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false},
    }))
    check(M5.Start(), "7e: Start Exact Common run")
    H5.Advance(0.5)
    O5.charges = O5.charges - 1; O5.offer = true
    H5.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H5.Advance(0.5)
    check(O5.redraws == 1 and M5.Status().inflight == "redraw", "7e: 1 redraw in flight")
    assert(A5.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1, locked = false}}, "TimedRetry AnswerPick", {90010}))
    assert(A5.SetFirstLoadoutWishlistIdentity("TimedRetry AnswerPick", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    H5.Advance(5, 0.5)
    check(O5.redraws == 1 and CountAction(H5, "take") == 0 and M5.Active(),
        "7e: still waiting for already-paid redraw answer before retry interval")
    O5.charges = O5.charges - 1
    H5.Board({{spellId = 90010, quality = 0}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H5.Advance(0.5)
    check(CountAction(H5, "take") == 1 and O5.redraws == 1 and CountAction(H5, "orb-spend") == 1,
        "7e: late answer with Exact Common still picked under original rule with no extra redraw")
    OrbTaken(H5, O5, 90010, 0)
    H5.Advance(0.5)
    check(not M5.Active() and M5.Status().state == "DONE" and O5.redraws == 1 and CountAction(H5, "orb-spend") == 1,
        "7e: finishes cleanly after original-rule pick")

    -- 7f. Timed retry bought AFTER saving Common-or-better (with 0 qualifying
    --     copies owned) uses the CURRENT rarity (Common-or-better) for the new
    --     retry request, while an answer to the original request still uses Exact!
    local H6, A6, O6 = FreshWorld()
    local M6 = Nexus.OrbAuto
    H6.granted = {
        ["Disposable Source"] = {{spellId = 90030, quality = 0}},
    }
    H6.Notify(); A6.Poll()
    assert(A6.SetFirstLoadoutWishlistIdentity("TimedRetry NewRarity", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false},
    }))
    check(M6.Start(), "7f: Start Exact Common with 0 qualifying copies")
    H6.Advance(0.5)
    O6.charges = O6.charges - 1; O6.offer = true
    H6.Board({{spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}, {spellId = 90030, quality = 0}})
    H6.Advance(0.5)
    check(O6.redraws == 1 and M6.Status().inflight == "redraw", "7f: 1st Exact redraw in flight")
    -- Save Common-or-better while redraw is pending (still 0 owned -> still needs Echo):
    assert(A6.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1, locked = false}}, "TimedRetry NewRarity", {90010}))
    assert(A6.SetFirstLoadoutWishlistIdentity("TimedRetry NewRarity", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    -- Advance past ANSWER_GIVEUP (20s) with same board & charge count -> timed retry buys 1 new redraw:
    H6.Advance(22, 0.5)
    check(O6.redraws == 2 and M6.Status().inflight == "redraw" and CountAction(H6, "take") == 0,
        "7f: timed retry bought 1 new redraw under current Wishlist")
    -- While waiting on the OLD board, an in-place Rare still follows the old offer's Exact rule:
    H6.perks.currentChoice[1] = {spellId = 90012, quality = 2}
    H6.Advance(0.5)
    check(CountAction(H6, "take") == 0, "7f: old board still uses Exact rule while retry awaits new response")
    -- New response to the timed retry shows Rare-only -> MUST pick Rare without a 3rd redraw!
    O6.charges = O6.charges - 1
    H6.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H6.Advance(0.5)
    check(CountAction(H6, "take") == 1 and O6.redraws == 2,
        "7f: timed retry bought after edit uses current Common-or-better and picks Rare without a 3rd redraw (takes="
        .. tostring(CountAction(H6, "take")) .. ", redraws=" .. tostring(O6.redraws) .. ")")
    OrbTaken(H6, O6, 90012, 2)
    H6.Advance(0.5)
    check(not M6.Active() and M6.Status().state == "DONE" and O6.redraws == 2,
        "7f: completes cleanly after picking Rare from timed retry")

    -- 7f-orig: Answer to the ORIGINAL redraw (before retry) still uses Exact!
    local H7, A7, O7 = FreshWorld()
    local M7 = Nexus.OrbAuto
    H7.granted = {
        ["Disposable Source"] = {{spellId = 90030, quality = 0}},
    }
    H7.Notify(); A7.Poll()
    assert(A7.SetFirstLoadoutWishlistIdentity("TimedRetry OrigExact", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false},
    }))
    check(M7.Start(), "7f-orig: Start Exact Common with 0 qualifying copies")
    H7.Advance(0.5)
    O7.charges = O7.charges - 1; O7.offer = true
    H7.Board({{spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}, {spellId = 90030, quality = 0}})
    H7.Advance(0.5)
    check(O7.redraws == 1 and M7.Status().inflight == "redraw", "7f-orig: 1st Exact redraw in flight")
    assert(A7.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1, locked = false}}, "TimedRetry OrigExact", {90010}))
    assert(A7.SetFirstLoadoutWishlistIdentity("TimedRetry OrigExact", {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
    }))
    -- Answer to original redraw arrives at t+5s (before retry) with Rare-only -> stays Exact (does not pick Rare):
    H7.Advance(5, 0.5)
    O7.charges = O7.charges - 1
    H7.Board({{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}})
    H7.Advance(0.5)
    check(CountAction(H7, "take") == 0 and O7.redraws == 2,
        "7f-orig: answer to original redraw still uses Exact and redraws Rare-only offer")

    -- 7g. A refused pick leaves the SAME paid offer on screen: Stop, edit the
    --     rarity either way, Start again. That offer is still resolved under
    --     the rule it was paid with (no further Orb, no redraw), whether the
    --     refusal arrived while running or after Stop. Controls: an offer
    --     that was replaced or cleared meanwhile follows the edited Wishlist.
    local MIXED = {{spellId = 90010, quality = 0}, {spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}}
    local RARE_ONLY = {{spellId = 90012, quality = 2}, {spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}}
    local function RefusedPick(label, paidOrBetter, board, how, stopFirst)
        local Hr, Ar, Or = FreshWorld()
        local Mr = Nexus.OrbAuto
        local function SetRule(orBetter)
            assert(Ar.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1, locked = false}},
                "Refused Pick", orBetter and {90010} or nil))
            assert(Ar.SetFirstLoadoutWishlistIdentity("Refused Pick", {
                {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = orBetter or nil},
            }))
        end
        SetRule(paidOrBetter)
        check(Mr.Start(), label .. ": Start")
        Hr.Advance(0.5)
        Or.charges = Or.charges - 1; Or.offer = true
        Hr.Board(board)
        Hr.Advance(0.5)
        check(Mr.Status().inflight == "select" and CountAction(Hr, "take") == 1, label .. ": paid-rule pick in flight")
        local paidRef = Hr.perks.currentChoice
        if stopFirst then check(Mr.Stop(), label .. ": Stop before the refusal arrives") end
        Hr.perks.pendingSelectSpellId = nil
        Hr.Notify(); Ar.Poll()
        Hr.Advance(2)
        check(not Mr.Active(), label .. ": the refused pick ends the run")
        if how == "same" then
            check(rawequal(Hr.perks.currentChoice, paidRef) and Or.offer, label .. ": the same paid offer is still shown")
        elseif how == "replaced" then
            Hr.Board(board)
            Hr.Advance(0.5)
            check(not rawequal(Hr.perks.currentChoice, paidRef), label .. ": another offer replaced the paid one")
        else
            Hr.perks.currentChoice = nil; Or.offer = false
            Hr.Notify(); Ar.Poll()
            Hr.Advance(0.5)
        end
        Mr.Stop()
        SetRule(not paidOrBetter)
        local takes, spends, redraws = CountAction(Hr, "take"), CountAction(Hr, "orb-spend"), Or.redraws
        check(Mr.Start(), label .. ": Start after the edit")
        Hr.Advance(1)
        if how == "cleared" and Mr.Status().inflight == "spend" then
            Or.charges = Or.charges - 1; Or.offer = true
            Hr.Board(board)
            Hr.Advance(1)
        end
        local lastTake
        for _, act in ipairs(Hr.actions) do if act[1] == "take" then lastTake = act[2] end end
        return CountAction(Hr, "take") - takes, lastTake, CountAction(Hr, "orb-spend") - spends, Or.redraws - redraws
    end
    for _, stopFirst in ipairs({false, true}) do
        local tag = stopFirst and "7g (refused while stopped) " or "7g (refused while running) "
        local takes, picked, spends, redraws = RefusedPick(tag .. "Or better to Exact", true, RARE_ONLY, "same", stopFirst)
        check(takes == 1 and picked == 90012 and spends == 0 and redraws == 0,
            tag .. "Or better to Exact: the still-shown paid offer keeps Or better and takes Rare with no new Orb or redraw"
            .. " (takes=" .. tostring(takes) .. " picked=" .. tostring(picked) .. " spends=" .. tostring(spends)
            .. " redraws=" .. tostring(redraws) .. ")")
        takes, picked, spends, redraws = RefusedPick(tag .. "Exact to Or better", false, MIXED, "same", stopFirst)
        check(takes == 1 and picked == 90010 and spends == 0 and redraws == 0,
            tag .. "Exact to Or better: the still-shown paid offer keeps Exact and takes Common with no new Orb or redraw"
            .. " (takes=" .. tostring(takes) .. " picked=" .. tostring(picked) .. " spends=" .. tostring(spends)
            .. " redraws=" .. tostring(redraws) .. ")")
    end
    local takes, picked, spends, redraws = RefusedPick("7g control (replaced) Or better to Exact", true, RARE_ONLY, "replaced", false)
    check(takes == 0 and spends == 0 and redraws == 1,
        "7g control: a replaced offer follows the edited Exact rule (Rare is not taken)")
    takes, picked, spends, redraws = RefusedPick("7g control (replaced) Exact to Or better", false, MIXED, "replaced", false)
    check(takes == 1 and picked == 90012 and spends == 0 and redraws == 0,
        "7g control: a replaced offer follows the edited Or better rule (picked=" .. tostring(picked) .. ")")
    takes, picked, spends, redraws = RefusedPick("7g control (cleared) Or better to Exact", true, RARE_ONLY, "cleared", false)
    check(takes == 0 and spends == 1 and redraws == 1,
        "7g control: after a cleared offer the new request follows the edited Exact rule")
    takes, picked, spends, redraws = RefusedPick("7g control (cleared) Exact to Or better", false, MIXED, "cleared", false)
    check(takes == 1 and picked == 90012 and spends == 1 and redraws == 0,
        "7g control: after a cleared offer the new request follows the edited Or better rule (picked=" .. tostring(picked) .. ")")
end

------------------------------------------------------------------------
-- 8. Regression (Follow-up #2): Save chat ("Save sent" and "No
--    improvement") agrees with the Wishlist HUD when a higher rarity
--    already satisfies an "or better" Echo (reporting only; Ratchet
--    save decision stays unchanged).
------------------------------------------------------------------------
do
    local function FindChat(H, fragment)
        for _, line in ipairs(H.chat) do
            if tostring(line):find(fragment, 1, true) then return tostring(line) end
        end
        return nil
    end

    local wlEchoes = {
        {spellId = 90010, quality = 0, stacks = 1, locked = false, orBetter = true},
        {spellId = 90020, quality = 0, stacks = 1, locked = false},
    }
    local function MakeFillerBuild(extraEchoes)
        local out = {}
        for _, e in ipairs(extraEchoes) do out[#out + 1] = e end
        for i = 1, 79 - #extraEchoes do
            out[#out + 1] = {spellId = 200000 + i, quality = i % 4, stacks = 1}
        end
        return out
    end
    local function MakeFillerGranted(extraList)
        local out = {}
        for _, e in ipairs(extraList) do
            out[e.name] = out[e.name] or {}
            out[e.name][#out[e.name] + 1] = {spellId = e.spellId, quality = e.quality}
        end
        for i = 1, 79 - #extraList do
            out["Echo " .. i] = {{spellId = 200000 + i, quality = i % 4}}
        end
        return out
    end

    -- 8a. "Save sent" chat message: run gains exact Iron Skin (triggers save)
    --     and holds Rare Quick Hands (satisfies Quick Hands Common or better).
    --     Chat MUST report "Still needed: none." (never reporting Quick Hands missing).
    local H1, A1 = FreshWorld()
    H1.perks.serverActiveSlot = 1
    H1.perks.serverBuildSlots = {
        [1] = {name = "SaveChat", verified = true, echoes = MakeFillerBuild({
            {spellId = 90030, quality = 0, stacks = 1},
            {spellId = 90031, quality = 0, stacks = 1},
        })},
    }
    H1.Notify(); A1.Poll()
    assert(A1.SetLoadoutWishlistIdentity(1, "SaveChat", wlEchoes))
    H1.Notify(); H1.Advance(1)
    -- Observe an offering during the run so StepSave treats this as an active run:
    H1.Board({{spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}, {spellId = 90030, quality = 0}})
    H1.Notify(); H1.Advance(0.5)
    H1.perks.currentChoice = nil
    H1.granted = MakeFillerGranted({
        {name = "Quick Hands", spellId = 90012, quality = 2},
        {name = "Iron Skin", spellId = 90020, quality = 0},
    })
    H1.playerLevel = 80; H1.Notify(); H1.Advance(0.5)
    SlashCmdList.NEXUS("auto")
    H1.Advance(6, 0.1)
    local sentLine = FindChat(H1, "Save sent")
    check(sentLine ~= nil, "8a: Save sent chat line printed")
    check(sentLine and sentLine:find("Still needed: none.", 1, true) and not sentLine:find("Quick Hands", 1, true),
        "8a: Save sent chat agrees with HUD (Still needed: none; got: " .. tostring(sentLine) .. ")")

    -- 8b. "No improvement" chat message: incumbent already holds exact Iron Skin;
    --     run holds exact Iron Skin + Rare Quick Hands (Ratchet stays exact ->
    --     no improvement, not saving; HUD & chat both show Still needed: none).
    local H2, A2 = FreshWorld()
    H2.perks.serverActiveSlot = 1
    H2.perks.serverBuildSlots = {
        [1] = {name = "NoImpChat", verified = true, echoes = MakeFillerBuild({
            {spellId = 90020, quality = 0, stacks = 1},
            {spellId = 90030, quality = 0, stacks = 1},
        })},
    }
    H2.Notify(); A2.Poll()
    assert(A2.SetLoadoutWishlistIdentity(1, "NoImpChat", wlEchoes))
    H2.Notify(); H2.Advance(1)
    H2.Board({{spellId = 90031, quality = 0}, {spellId = 90032, quality = 1}, {spellId = 90030, quality = 0}})
    H2.Notify(); H2.Advance(0.5)
    H2.perks.currentChoice = nil
    H2.granted = MakeFillerGranted({
        {name = "Quick Hands", spellId = 90012, quality = 2},
        {name = "Iron Skin", spellId = 90020, quality = 0},
    })
    H2.playerLevel = 80; H2.Notify(); H2.Advance(0.5)
    SlashCmdList.NEXUS("auto")
    H2.Advance(6, 0.1)
    local noImpLine = FindChat(H2, "No improvement run")
    check(noImpLine ~= nil, "8b: No improvement chat line printed")
    check(noImpLine and noImpLine:find("Still needed: none.", 1, true) and not noImpLine:find("Quick Hands", 1, true),
        "8b: No improvement chat agrees with HUD (Still needed: none; got: " .. tostring(noImpLine) .. ")")
    local saves2 = 0
    for _, act in ipairs(H2.actions) do if act[1] == "save" then saves2 = saves2 + 1 end end
    check(saves2 == 0, "8b: Ratchet save decision unchanged (0 saves when only higher rarity differs)")
end

------------------------------------------------------------------------
-- 9. Regression (Review #6424703952 #2): "Or better" survives Save
--    changes + reopen even at 128 stored preference records, only
--    replaces a prior record for the exact Wishlist/slot without
--    evicting unrelated preferences, and reports any preference-store
--    failure in the existing save message rather than silently
--    reopening as Exact.
------------------------------------------------------------------------
do
    local function FindCandidate(A, name, slot)
        for _, c in ipairs(A.GetWishlistCandidates()) do
            if c.name == name and (slot == nil or tonumber(c.slot) == slot) then return c end
        end
        return nil
    end

    -- 9a. Seed 128 valid unrelated records, open an unassigned Wishlist, set
    --     row to Common-or-better, choose Save changes, then reopen and confirm
    --     it still says Or better (and zero unrelated records were evicted!).
    local H, A = FreshWorld()
    H.perks.serverActiveSlot = 1
    H.perks.serverBuildSlots = {
        [1] = {name = "Build One", verified = true, echoes = {{spellId = 90030, quality = 0, stacks = 1}}},
        [6] = {name = "Unassigned Plan", verified = false, echoes = {{spellId = 90010, quality = 0, stacks = 1}}},
        [7] = {name = "SameName Other", verified = false, echoes = {{spellId = 90010, quality = 0, stacks = 1}}},
    }
    H.Notify(); A.Poll()
    for i = 1, 128 do
        assert(A.RememberWishlistOrBetter(
            {{spellId = 90010, quality = 0, stacks = 1, locked = false}},
            "Seeded Pref " .. tostring(i), {90010}, 200 + i),
            "9a setup: seed record " .. tostring(i))
    end
    check(#(Nexus.Store.State().wishlistOrBetter or {}) == 128, "9a setup: 128 stored preference records")

    local WM = Nexus.WishlistModel.New()
    local notices = {}
    local Ctrl = Nexus.WishlistInternals.Controller.New({
        model = WM, store = Nexus.Store,
        notify = function(msg) notices[#notices + 1] = tostring(msg) end,
    })
    Ctrl.Initialize(A)
    local cand = assert(FindCandidate(A, "Unassigned Plan", 6), "9a: find unassigned candidate")
    assert(Ctrl.BeginWishlist(cand), "9a: open unassigned Wishlist")
    check(not Ctrl.HasOrBetter(), "9a: starts Exact")
    check(Ctrl.ToggleOrBetter(WM.DraftKey(90010, A.Catalog())) == "toggled", "9a: toggle Common-or-better")
    local data, mode = Ctrl.PrepareApply("Unassigned Plan", Ctrl.INTENT.SAVE_CHANGES)
    check(data ~= nil and mode == "update", "9a: PrepareApply Save changes ready")
    local okSave, whySave = Ctrl.AcceptApply(data)
    check(okSave == true, "9a: Save changes succeeds: " .. tostring(whySave))
    -- Confirm zero unrelated records were evicted (128 seeded + 1 new = 129):
    local stored = Nexus.Store.State().wishlistOrBetter or {}
    check(#stored == 129, "9a: all 128 unrelated records preserved plus new record (count=" .. tostring(#stored) .. ")")
    local seed1 = A.WishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1}}, "Seeded Pref 1", 201)
    check(type(seed1) == "table" and seed1[1] == 90010, "9a: earliest unrelated seeded record was NOT evicted")
    -- Reopen Unassigned Plan -> MUST still say Or better!
    local candReopen = assert(FindCandidate(A, "Unassigned Plan", 6))
    assert(Ctrl.BeginWishlist(candReopen), "9a: reopen Unassigned Plan")
    check(Ctrl.HasOrBetter(), "9a: reopened Unassigned Plan still says Or better after Save changes at 128 records")
    -- Unrelated same-content list stays Exact:
    local candOther = assert(FindCandidate(A, "SameName Other", 7))
    assert(Ctrl.BeginWishlist(candOther), "9a: open other same-content list")
    check(not Ctrl.HasOrBetter(), "9a: unrelated same-content list stays Exact")

    -- 9b. Editing an existing Wishlist's Echoes on its exact slot replaces ONLY
    --     that exact Wishlist/slot's prior record (never touching a same-name
    --     different-slot list or unrelated records).
    local H2, A2 = FreshWorld()
    H2.perks.serverActiveSlot = 1
    H2.perks.serverBuildSlots = {
        [1] = {name = "Build One", verified = true, echoes = {{spellId = 90030, quality = 0, stacks = 1}}},
        [6] = {name = "Twin Edit", verified = false, echoes = {{spellId = 90010, quality = 0, stacks = 1}}},
        [7] = {name = "Twin Edit", verified = false, echoes = {{spellId = 90010, quality = 0, stacks = 1}}},
    }
    H2.Notify(); A2.Poll()
    assert(A2.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1}}, "Twin Edit", {90010}, 6))
    assert(A2.RememberWishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1}}, "Twin Edit", {90010}, 7))
    for i = 1, 126 do
        assert(A2.RememberWishlistOrBetter(
            {{spellId = 90010, quality = 0, stacks = 1}}, "Other " .. tostring(i), {90010}, 300 + i))
    end
    check(#(Nexus.Store.State().wishlistOrBetter or {}) == 128, "9b setup: 128 records including slot 6 and slot 7 twins")
    local WM2 = Nexus.WishlistModel.New()
    local Ctrl2 = Nexus.WishlistInternals.Controller.New({model = WM2, store = Nexus.Store, notify = function() end})
    Ctrl2.Initialize(A2)
    assert(Ctrl2.BeginWishlist(assert(FindCandidate(A2, "Twin Edit", 6))))
    check(Ctrl2.HasOrBetter(), "9b: slot 6 Twin Edit opens with Or better")
    -- Edit slot 6 Echoes (add Iron Skin 90020 so Wishlist key changes) while keeping 90010 Or better:
    check(Ctrl2.AddPending(A2.Catalog().rows[90020]) == "added", "9b: add 90020 to slot 6 draft")
    local data2 = assert(Ctrl2.PrepareApply("Twin Edit", Ctrl2.INTENT.SAVE_CHANGES))
    check(Ctrl2.AcceptApply(data2) == true, "9b: Save changes on edited slot 6 succeeds")
    -- Simulate server reflecting slot 6's updated Echoes:
    H2.perks.serverBuildSlots[6].echoes = {
        {spellId = 90010, quality = 0, stacks = 1},
        {spellId = 90020, quality = 0, stacks = 1},
    }
    H2.Notify(); A2.Poll()
    check(#(Nexus.Store.State().wishlistOrBetter or {}) == 128,
        "9b: replaced exact slot 6 prior record in place (count stays 128)")
    assert(Ctrl2.BeginWishlist(assert(FindCandidate(A2, "Twin Edit", 6))))
    check(Ctrl2.HasOrBetter(), "9b: edited slot 6 reopens with Or better")
    assert(Ctrl2.BeginWishlist(assert(FindCandidate(A2, "Twin Edit", 7))))
    check(Ctrl2.HasOrBetter(), "9b: same-name slot 7 record was NOT touched or replaced")

    -- 9c. When the build saves on the server but the Or better preference cannot
    --     be stored (real full-cap refusal in GameAdapter, zero mocks), no
    --     unrelated records are evicted and the existing save message explicitly
    --     says so rather than silently reporting a plain save and reopening as Exact!
    local H3, A3 = FreshWorld()
    H3.perks.serverActiveSlot = 1
    H3.perks.serverBuildSlots = {
        [1] = {name = "Build One", verified = true, echoes = {{spellId = 90030, quality = 0, stacks = 1}}},
        [6] = {name = "Refused Pref", verified = false, echoes = {{spellId = 90010, quality = 0, stacks = 1}}},
    }
    H3.Notify(); A3.Poll()
    for i = 1, 512 do
        assert(A3.RememberWishlistOrBetter(
            {{spellId = 90010, quality = 0, stacks = 1}}, "Full Cap " .. tostring(i), {90010}, 1000 + i),
            "9c setup: seed " .. tostring(i))
    end
    check(#(Nexus.Store.State().wishlistOrBetter or {}) == 512, "9c setup: 512 stored records")
    local WM3 = Nexus.WishlistModel.New()
    local notices3 = {}
    local Ctrl3 = Nexus.WishlistInternals.Controller.New({
        model = WM3, store = Nexus.Store,
        notify = function(msg) notices3[#notices3 + 1] = tostring(msg) end,
    })
    Ctrl3.Initialize(A3)
    assert(Ctrl3.BeginWishlist(assert(FindCandidate(A3, "Refused Pref", 6))))
    check(Ctrl3.ToggleOrBetter(WM3.DraftKey(90010, A3.Catalog())) == "toggled", "9c: toggle Or better")
    local data3 = assert(Ctrl3.PrepareApply("Refused Pref", Ctrl3.INTENT.SAVE_CHANGES))
    local ok3 = Ctrl3.AcceptApply(data3)
    check(ok3 == true, "9c: build upload/save still succeeds when only preference storage hits limit")
    check(#(Nexus.Store.State().wishlistOrBetter or {}) == 512, "9c: zero unrelated records evicted at full cap")
    local firstCap = A3.WishlistOrBetter({{spellId = 90010, quality = 0, stacks = 1}}, "Full Cap 1", 1001)
    check(type(firstCap) == "table" and firstCap[1] == 90010, "9c: earliest unrelated record preserved at full cap")
    local function SaveLine(lines)
        local found
        for _, line in ipairs(lines) do
            if line:find("Wishlist saved (", 1, true) then found = line end
        end
        return found
    end
    local SAVED = "Nexus:|r Wishlist saved (1/79 rolled copies planned; planned locked targets are saved separately)."
    local NOT_STORED = " The 'Or better' choices of this save could not be stored on this character; "
        .. "reopening this Wishlist uses the earlier ones, or exact rarities if there were none."
    local saveLine = SaveLine(notices3)
    check(saveLine == "|cffffd200" .. SAVED .. NOT_STORED,
        "9c: the save line says the Or better choices were not stored (got: " .. tostring(saveLine) .. ")")
    check(saveLine ~= nil and saveLine:find("limit", 1, true) == nil,
        "9c: the store's own reason is not part of the player's line")
    local sr3 = Ctrl3.SaveResult("Refused Pref")
    check(sr3 and type(sr3.orBetterError) == "string" and sr3.orBetterError:find("limit", 1, true) ~= nil,
        "9c: SaveResult records orBetterError")
    assert(Ctrl3.BeginWishlist(assert(FindCandidate(A3, "Refused Pref", 6))))
    check(not Ctrl3.HasOrBetter(), "9c: with none stored earlier, the unassigned Wishlist reopens with exact rarities")

    -- 9d. The same full store, but the save is of the Wishlist ASSIGNED to the
    --     active Saved Build: the assignment keeps Or better (an Orb run reads
    --     it), which the line says; only the Wishlist's own record is missing,
    --     so it reopens exact once that Saved Build holds another Wishlist.
    local H4, A4 = FreshWorld()
    H4.perks.serverActiveSlot = 1
    H4.perks.serverBuildSlots = {
        [1] = {name = "Build One", verified = true, echoes = {{spellId = 90030, quality = 0, stacks = 1}}},
        [6] = {name = "Assigned Pref", verified = false, echoes = {{spellId = 90010, quality = 0, stacks = 1}}},
        [7] = {name = "Other Plan", verified = false, echoes = {{spellId = 90020, quality = 0, stacks = 1}}},
    }
    H4.Notify(); A4.Poll()
    assert(A4.SetLoadoutWishlistIdentity(1, "Assigned Pref", {{spellId = 90010, quality = 0, stacks = 1, locked = false}}))
    for i = 1, 512 do
        assert(A4.RememberWishlistOrBetter(
            {{spellId = 90010, quality = 0, stacks = 1}}, "Full Cap " .. tostring(i), {90010}, 1000 + i))
    end
    local notices4 = {}
    local Ctrl4 = Nexus.WishlistInternals.Controller.New({
        model = Nexus.WishlistModel.New(), store = Nexus.Store,
        notify = function(msg) notices4[#notices4 + 1] = tostring(msg) end,
    })
    Ctrl4.Initialize(A4)
    assert(Ctrl4.BeginWishlist(assert(FindCandidate(A4, "Assigned Pref", 6)), 1))
    check(Ctrl4.ToggleOrBetter(Nexus.WishlistModel.New().DraftKey(90010, A4.Catalog())) == "toggled", "9d: toggle Or better")
    check(Ctrl4.AcceptApply(assert(Ctrl4.PrepareApply("Assigned Pref", Ctrl4.INTENT.SAVE_CHANGES))) == true,
        "9d: Save changes of the assigned Wishlist succeeds at the full store")
    local line4 = SaveLine(notices4)
    check(line4 == "|cffffd200" .. SAVED .. " The 'Or better' choices of this save stay with this assignment, but "
        .. "could not be stored with the Wishlist itself; once it is no longer assigned here, reopening it uses "
        .. "the earlier ones, or exact rarities if there were none.",
        "9d: the save line says the assignment keeps Or better (got: " .. tostring(line4) .. ")")
    local sr4 = Ctrl4.SaveResult("Assigned Pref")
    check(sr4 and type(sr4.orBetterError) == "string" and sr4.orBetterError:find("limit", 1, true) ~= nil,
        "9d: SaveResult still records orBetterError")
    H4.Notify(); A4.Poll()
    local assigned4 = A4.AssignedWishlist()
    check(assigned4 and assigned4.entries and assigned4.entries[1] and assigned4.entries[1].orBetter == true,
        "9d: the assignment still matches Or better, as the line says")
    assert(A4.SetLoadoutWishlistIdentity(1, "Other Plan", {{spellId = 90020, quality = 0, stacks = 1, locked = false}}))
    H4.Notify(); A4.Poll()
    assert(Ctrl4.BeginWishlist(assert(FindCandidate(A4, "Assigned Pref", 6))))
    check(not Ctrl4.HasOrBetter(), "9d: once no longer assigned there, it reopens with exact rarities")

    -- 9e. Saved data that cannot be written: the session-only line names the
    --     Or better choices too when the save has some, and is the line it
    --     always was when it has none. The ordinary save line is unchanged.
    --     With the store refusing as well (full), the choices are named only
    --     where the assignment this save wrote keeps them; an unassigned
    --     save, which keeps none, says the plain session-only line.
    local function SavedLine(orBetter, sessionOnly, storeFull, assign)
        local H5, A5 = FreshWorld()
        -- "first": no Saved Build is active, and a new plan is created.
        local first = assign == "first"
        local name = first and "Starter Plan" or "Plain Plan"
        H5.perks.serverActiveSlot = first and 0 or 1
        H5.perks.serverBuildSlots = {
            [1] = not first
                and {name = "Build One", verified = true, echoes = {{spellId = 90030, quality = 0, stacks = 1}}} or nil,
            [6] = {name = "Plain Plan", verified = false, echoes = {{spellId = 90010, quality = 0, stacks = 1}}},
        }
        H5.Notify(); A5.Poll()
        local plain = {{spellId = 90010, quality = 0, stacks = 1, locked = false}}
        if assign == "build" then assert(A5.SetLoadoutWishlistIdentity(1, "Plain Plan", plain)) end
        for i = 1, storeFull and 512 or 0 do
            assert(A5.RememberWishlistOrBetter(
                {{spellId = 90010, quality = 0, stacks = 1}}, "Full Cap " .. tostring(i), {90010}, 1000 + i))
        end
        local lines = {}
        local Ctrl5 = Nexus.WishlistInternals.Controller.New({
            model = Nexus.WishlistModel.New(), store = Nexus.Store,
            notify = function(msg) lines[#lines + 1] = tostring(msg) end,
        })
        Ctrl5.Initialize(A5)
        local function Open()
            if first then return true end
            return Ctrl5.BeginWishlist(assert(FindCandidate(A5, "Plain Plan", 6)), assign == "build" and 1 or nil)
        end
        assert(Open(), "9e: open")
        if first then assert(Ctrl5.AddPending(A5.Catalog().rows[90010]) == "added") end
        if orBetter then
            assert(Ctrl5.ToggleOrBetter(Nexus.WishlistModel.New().DraftKey(90010, A5.Catalog())) == "toggled")
        else
            -- Something to save: one more Echo, all rows Exact.
            assert(Ctrl5.AddPending(A5.Catalog().rows[90020]) == "added")
        end
        local data5 = assert(Ctrl5.PrepareApply(name,
            first and Ctrl5.INTENT.SAVE_AND_ASSIGN or Ctrl5.INTENT.SAVE_CHANGES))
        local realStatus = Nexus.Store.StateWriteStatus
        if sessionOnly then
            Nexus.Store.StateWriteStatus = function() return {mode = "unavailable", reason = "database"} end
        end
        local ok5 = Ctrl5.AcceptApply(data5)
        Nexus.Store.StateWriteStatus = realStatus
        assert(ok5 == true, "9e: save succeeds")
        local result = Ctrl5.SaveResult(name)
        H5.Notify(); A5.Poll()
        local held = A5.AssignedWishlist()
        local reopened = not first and Open() and Ctrl5.HasOrBetter()
        return SaveLine(lines), result,
            held and held.entries and held.entries[1] and held.entries[1].orBetter == true, reopened
    end
    local SAVED2 = "Nexus:|r Wishlist saved (2/79 rolled copies planned; planned locked targets are saved separately)."
    local line5 = SavedLine(true, true)
    check(line5 == "|cff4dff80" .. SAVED .. " Saved data cannot be written right now, so its assignment, locked "
        .. "targets and 'Or better' choices on this character last this session only.",
        "9e: the session-only line names the Or better choices (got: " .. tostring(line5) .. ")")
    check(select(2, Nexus.WishlistInternals.Controller.NotifyPhrase(line5)) == true, "9e: that line is a known phrase")
    line5 = SavedLine(false, true)
    check(line5 == "|cff4dff80" .. SAVED2 .. " Saved data cannot be written right now, so its assignment and locked "
        .. "targets on this character last this session only.",
        "9e: without Or better choices the session-only line is unchanged (got: " .. tostring(line5) .. ")")
    local SESSION_PLAIN = " Saved data cannot be written right now, so its assignment and locked "
        .. "targets on this character last this session only."
    local SESSION_OR_BETTER = " Saved data cannot be written right now, so its assignment, locked "
        .. "targets and 'Or better' choices on this character last this session only."
    local result5, held5, reopened5
    line5, result5, held5, reopened5 = SavedLine(true, true, true, nil)
    check(line5 == "|cffffd200" .. SAVED .. SESSION_PLAIN and not reopened5,
        "9e: session-only and refused store, unassigned: no Or better is claimed and it reopens exact (got: "
        .. tostring(line5) .. ")")
    check(result5 and type(result5.orBetterError) == "string" and result5.orBetterError:find("limit", 1, true) ~= nil,
        "9e: that save still records orBetterError")
    line5, result5, held5 = SavedLine(true, true, true, "build")
    check(result5 and result5.kind == "assigned" and held5 == true
        and line5 == "|cffffd200" .. SAVED .. SESSION_OR_BETTER,
        "9e: session-only and refused store, assigned: the assignment keeps Or better and the line names it (kind="
        .. tostring(result5 and result5.kind) .. " held=" .. tostring(held5) .. " got: " .. tostring(line5) .. ")")
    check(result5 and type(result5.orBetterError) == "string", "9e: the assigned save still records orBetterError")
    line5, result5, held5 = SavedLine(true, true, true, "first")
    check(result5 and result5.kind == "firstRun" and held5 == true
        and line5 == "|cffffd200" .. SAVED .. SESSION_OR_BETTER,
        "9e: session-only and refused store, first-run target: kept and named (kind="
        .. tostring(result5 and result5.kind) .. " held=" .. tostring(held5) .. " got: " .. tostring(line5) .. ")")
    line5, result5, held5 = SavedLine(true, false, true, "first")
    check(result5 and result5.kind == "firstRun" and held5 == true
        and line5 ~= nil and line5:find("stay with this assignment", 1, true) ~= nil,
        "9e: refused store alone, first-run target: the assignment line (got: " .. tostring(line5) .. ")")
    line5 = SavedLine(true, false)
    check(line5 == "|cff4dff80" .. SAVED, "9e: a stored Or better save says the ordinary line (got: " .. tostring(line5) .. ")")
    line5 = SavedLine(false, false)
    check(line5 == "|cff4dff80" .. SAVED2, "9e: the ordinary save line is unchanged (got: " .. tostring(line5) .. ")")

    -- 9f. Each of the six language packs says the save line, ordinary and
    --     the three Or better ones, through its own text with the count filled.
    local NotifyPhrase = Nexus.WishlistInternals.Controller.NotifyPhrase
    local TAILS = {
        {"editor.notify.saved", ""},
        {"editor.notify.saved_session_only_or_better", " Saved data cannot be written right now, so its assignment, "
            .. "locked targets and 'Or better' choices on this character last this session only."},
        {"editor.notify.saved_or_better_not_stored", NOT_STORED},
        {"editor.notify.saved_or_better_assignment_only", " The 'Or better' choices of this save stay with this "
            .. "assignment, but could not be stored with the Wishlist itself; once it is no longer assigned here, "
            .. "reopening it uses the earlier ones, or exact rarities if there were none."},
    }
    for _, language in ipairs({"frFR", "deDE", "esES", "plPL", "ptBR", "ruRU"}) do
        FreshWorld({settings = {uiLanguage = language}})
        local L = Nexus.Localization
        check(L.ActiveLanguage() == language, "9f: " .. language .. " is the session language")
        NotifyPhrase = Nexus.WishlistInternals.Controller.NotifyPhrase
        for _, row in ipairs(TAILS) do
            local english = "|cffffd200" .. SAVED .. row[2]
            local shown, known = NotifyPhrase(english)
            local own, source = L.Format(row[1], {count = L.Count(1)})
            check(known == true and source ~= "unavailable" and shown == "|cffffd200Nexus:|r " .. tostring(own)
                and shown ~= english and shown:find("1/79", 1, true) ~= nil,
                "9f: " .. language .. " says " .. row[1] .. " in its own text (got: " .. tostring(shown) .. ")")
        end
    end
end

print("PER_ECHO_OR_BETTER_OK checks=" .. tostring(checks))
