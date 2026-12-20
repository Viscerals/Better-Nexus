-- Nexus: core/WishlistController.lua
-- Frame-free Wishlist draft, session, association, and apply-retry owner.

Nexus = Nexus or {}
Nexus.WishlistInternals = Nexus.WishlistInternals or {}

local Controller = {}

-- Strict, bounded validation for the ordinary planning handoff. Rebuild only
-- the explicit choice with the accepted model, then compare its entire result;
-- never feed the alternative pool to an import/evidence normalizer.
local function PlanPlain(value)
    return type(value) == "table" and getmetatable(value) == nil
end
local function PlanLength(value, bound)
    if not PlanPlain(value) then return nil end
    local count, highest = 0, 0
    for key in next, value do
        count = count + 1
        if count > bound or type(key) ~= "number" or key ~= math.floor(key)
            or key < 1 or key > bound then return nil end
        highest = math.max(highest, key)
    end
    return count == highest and count or nil
end
local function PlanEqual(value, expected, depth)
    if type(value) ~= type(expected) then return false end
    if type(expected) ~= "table" then return value == expected end
    if depth == 0 or not PlanPlain(value) then return false end
    local count = 0
    for key, field in next, value do
        count = count + 1
        if count > 256 or rawget(expected, key) == nil
            or not PlanEqual(field, rawget(expected, key), depth - 1) then return false end
    end
    for key in next, expected do if rawget(value, key) == nil then return false end end
    return true
end
local function ValidatePlanDraft(draft, alternatives, current)
    local count = PlanLength(alternatives, 256)
    if not count or count == 0 then return nil, "INVALID_ALTERNATIVES" end
    if not PlanPlain(current) or not PlanPlain(rawget(current, "rows")) then
        return nil, "CATALOG_UNAVAILABLE"
    end
    local ids, catalog = {}, {rows={}}
    for i = 1, count do
        local row = rawget(alternatives, i)
        if not PlanPlain(row) then return nil, "INVALID_CATALOG" end
        local id = rawget(row, "spellId")
        if type(id) ~= "number" or id ~= id or id < 1 or id > 2147483647
            or id ~= math.floor(id) or catalog.rows[id] then return nil, "INVALID_ALTERNATIVES" end
        ids[i], catalog.rows[id] = id, row
    end
    local pool, why = Nexus.FlexiblePlanModel.New({alternativeSpellIds=ids, catalog=catalog})
    if not pool then return nil, why end
    if not PlanPlain(draft) then return nil, "INVALID_DRAFT" end
    local echoes = rawget(draft, "echoes")
    local length = PlanLength(echoes, 79)
    if not length or length == 0 then return nil, "INVALID_SELECTION" end
    local selection = {}
    for i = 1, length do
        local row = rawget(echoes, i)
        if not PlanPlain(row) then return nil, "INVALID_SELECTION" end
        selection[i] = {spellId=rawget(row, "spellId"), stacks=rawget(row, "stacks")}
    end
    local detached
    detached, why = pool.Choose(selection)
    if not detached then return nil, why end
    if not PlanEqual(draft, detached, 4) then return nil, "INVALID_DRAFT" end
    for _, echo in ipairs(detached.echoes) do
        local captured = catalog.rows[echo.spellId]
        local live = rawget(current.rows, echo.spellId)
        if not PlanPlain(live) or rawget(live, "spellId") ~= captured.spellId
            or rawget(live, "quality") ~= captured.quality
            or rawget(live, "maxStack") ~= captured.maxStack
            or rawget(live, "groupId") ~= captured.groupId
            or rawget(live, "locked") ~= nil or rawget(live, "sourceRole") ~= nil
            or rawget(live, "lockIntent") ~= nil then return nil, "CATALOG_CHANGED" end
    end
    return detached, nil, pool.Alternatives()
end

-- MASTER-RC-001 (amendment 10). Store.State() is a DURABLE_READ returning a
-- defensive copy; writes must go through StoreAuthorityOwnerV1.UpdateStateV1,
-- the architecture's counted private mutation entry (lines 1907-1912).
-- The constructor records the INJECTED store here. The helper lives at file
-- scope (AutomationRuntime.New is already at the Lua 5.1 200-local ceiling),
-- so it cannot close over the constructor-local `Store` directly.
local boundStore

local function UpdateStoreState(mutator)
    local internals = Nexus and Nexus.MainInternals
    local owner = type(internals) == "table" and internals.StoreAuthorityOwner
    -- Honour the INJECTED Store. A stub Store must never resolve the real
    -- durable writer -- writing through the global owner would bypass
    -- dependency injection, which tests/run_wishlist_controller_parity.lua
    -- exists to catch. A stub exposes only the surface it needs (typically
    -- State/Settings); a real Store module exposes the full nine-export facade.
    -- Identity alone is not usable here: fixtures re-`dofile` core/Store.lua,
    -- which rebinds Nexus.Store and the owner while an already-initialized
    -- consumer still holds the previous module, so a real Store legitimately
    -- fails an identity check.
    local Store = boundStore
    local realStore = type(Store) == "table"
        and type(Store.Init) == "function"
        and type(Store.CurrentOwnerKey) == "function"
    if realStore and type(owner) == "table"
        and type(owner.UpdateStateV1) == "function" then
        return owner.UpdateStateV1(mutator)
    end
    -- No authorized owner for THIS Store. Fall back to whatever state table the
    -- injected facade exposes, which is exactly the pre-migration behaviour for
    -- such a Store.
    local injected = Store and Store.State and Store.State()
    if type(injected) ~= "table" then return nil end
    return true, mutator(injected)
end

-- A settings change from a control goes through the same owner the runtime
-- reads (Store.Settings), never into a settings table found on the saved root:
-- for a read-only saved root that table is not the one the runtime uses, and
-- it must stay unchanged. The real owner reports whether the change was saved
-- ("durable") or applies to this session only ("session").
local function UpdateStoreSetting(key, value)
    local internals = Nexus and Nexus.MainInternals
    local owner = type(internals) == "table" and internals.StoreAuthorityOwner
    local Store = boundStore
    local realStore = type(Store) == "table"
        and type(Store.Init) == "function"
        and type(Store.CurrentOwnerKey) == "function"
    if realStore and type(owner) == "table"
        and type(owner.UpdateSettingsV1) == "function" then
        return owner.UpdateSettingsV1(key, value)
    end
    local settings = Store and Store.Settings and Store.Settings()
    if type(settings) ~= "table" then return nil, "settings unavailable" end
    settings[key] = value
    return {mode="injected"}
end

-- An error inside a save attempt is raised again with where it happened: the
-- original message first, then the stack (debugstack in the client,
-- debug.traceback offline). A non-string error object is passed on unchanged.
local function WithTraceback(err)
    if type(err) ~= "string" then return err end
    local stack
    if type(debugstack) == "function" then
        local ok, text = pcall(debugstack, 2)
        if ok then stack = text end
    elseif type(debug) == "table" and type(debug.traceback) == "function" then
        local ok, text = pcall(debug.traceback, "", 2)
        if ok then stack = text end
    end
    if type(stack) == "string" and stack ~= "" then return err .. "\n" .. stack end
    return err
end

-- Full-UI localization (v3): the chat lines below (notify) keep their raw
-- English; UserText.Message says them in the active language through this
-- phrase source. Each entry is a message body after the coloured "Nexus:"
-- tag, exactly as this file builds it (string.format: %d a count, %s a
-- code-filled slot; nested: a slot value shown through its key or through
-- this same book, which also holds the Library's record reasons).
-- WISHLIST-NOTIFY BEGIN (generated from the fragment)
local NOTIFY_PHRASES={exact={
    ["adapter not ready."]="editor.notify.adapter_not_ready",
    ["there are no echoes in your pending list"]="editor.notify.apply_no_echoes",
    ["none of the pending echoes look valid"]="editor.notify.apply_no_valid_echoes",
    ["the server refused the change (are you in a state that allows editing your build?)"]="editor.notify.apply_refused",
    ["the server is busy with another build operation -- try again in a moment"]="editor.notify.apply_spacing",
    ["this server Wishlist refuses some Echoes, and saving it from Nexus would remove those refusals; nothing was saved -- change it in the game's Echo Journal instead"]="editor.notify.apply_refused_entries",
    ["click an Echo -- either list -- to assign it to this locked slot."]="editor.notify.assign_locked_slot",
    ["Wishlist uploaded and targets saved, but assignment failed. Select a valid loadout and assign it again."]="editor.notify.assignment_failed",
    ["Associated wishlist data is unavailable."]="editor.notify.associated_unavailable",
    ["cancelled."]="editor.notify.cancelled",
    ["This confirmation was already used for a save of this draft, so nothing was sent again."]="editor.notify.confirmation_used",
    ["Copy unavailable: record validation is unavailable."]="editor.notify.copy_validation_unavailable",
    ["the saved data format marker is not valid, so saved data is kept unchanged and read-only"]="editor.notify.note_saved_format_invalid",
    ["More than one saved locked-target design exists for these rolled contents, so no locked targets were filled in. Set this plan's locked targets here; nothing is saved until you save."]="editor.notify.design_ambiguous",
    ["Not saved: the locked-target design is invalid or no longer matches the Echo catalog. Nothing was uploaded or assigned; your edits are kept. Review the locked targets before saving again."]="editor.notify.design_invalid",
    ["Not saved: the destination named in the confirmation is not the one this editor would use now (the active or selected Saved Build changed). Nothing was uploaded or assigned; your edits are kept. Review and save again."]="editor.notify.destination_changed",
    ["Wishlist identity found; awaiting authoritative locked-Echo evidence."]="editor.notify.identity_found_awaiting",
    ["Not saved: this save action is not recognised. Nothing was uploaded or assigned."]="editor.notify.intent_unrecognised",
    ["the first-run Wishlist"]="editor.notify.label_first_run",
    ["Wishlist uploaded, but local designed targets could not be saved. Your draft is preserved."]="editor.notify.local_targets_unsaved",
    ["This saved plan has no distinct current server mirror. It is kept exactly as it is; saving it would need a mirror to write to, and no other Wishlist will be overwritten."]="editor.notify.mirror_unresolved",
    ["Enter a wishlist name before saving."]="editor.notify.name_required",
    ["Not saved: Save & assign needs a destination this editor captured, and this draft has none. Nothing was uploaded or assigned; your edits are kept."]="editor.notify.no_destination",
    ["the normal wishlist is already full -- remove another Echo before moving this locked target back into it."]="editor.notify.normal_full_move_back",
    ["pending list is empty -- add something first."]="editor.notify.pending_empty",
    ["click an Echo in either list to plan its replacement. Your current one remains in its locked Echo slot. Automatic changes require both Automation and locked-Echo slot management ON, plus the acquired target and safety checks."]="editor.notify.plan_replacement",
    ["record evidence is ambiguous"]="editor.notify.reason_record_ambiguous",
    ["record evidence changed"]="editor.notify.reason_record_changed",
    ["Save retry cancelled: the draft changed. Review and save again."]="editor.notify.retry_cancelled",
    ["Save cancelled: the editor changed. Review and save again."]="editor.notify.save_cancelled_changed",
    ["A save is already in progress; this click sends nothing."]="editor.notify.save_in_progress",
    ["This save is already waiting for the server's spacing; the editor sends it when the server is ready and does not start another one."]="editor.notify.save_pending_spacing",
    ["the active Saved Build"]="editor.notify.value_active_saved_build",
    ["off"]="editor.notify.value_off",
    ["on"]="editor.notify.value_on",
    ["that Echo"]="editor.notify.value_that_echo",
    ["wishlist is full (79 / 79 Echoes)."]="editor.notify.wishlist_full",
    ["wishlist is full (79 / 79 Echoes). Use an empty Locked slot to design an additional locked Echo."]="editor.notify.wishlist_full_use_locked",
},formats={
    {format="this wishlist has more than %d Echo copies -- %d don't fit and aren't locked yet. They're listed below as locked-slot targets and are pursued separately from the 79-copy wishlist.",
        key="editor.notify.overflow_not_locked", fields={"max", "count"}},
    {format="This import exceeds %d rolled copies, and %d copies could not be assigned a locked role. Keep the original build. Review and confirm the intended locked targets before saving; do not delete the original to clear this message.",
        key="editor.notify.import_overflow_unassigned", fields={"max", "count"}},
    {format="This plan has %d locked target different from your currently locked Echoes (gold in the target strip). Choosing targets changes no owned Echoes. Review any replacement yourself, or use locked-Echo slot automation only with both Automation and that option enabled.",
        key="editor.notify.locked_swaps_one", fields={"count"}},
    {format="This plan has %d locked targets different from your currently locked Echoes (gold in the target strip). Choosing targets changes no owned Echoes. Review any replacement yourself, or use locked-Echo slot automation only with both Automation and that option enabled.",
        key="editor.notify.locked_swaps_many", fields={"count"}},
    {format="%d of this build's locked picks share an Echo with one already queued (different quality copies of the same Echo) -- only the higher-quality copy of each is kept, so fewer than 6 locked-design slots may be filled.",
        key="editor.notify.lock_design_collisions", fields={"count"}},
    {format="this build asks for %d more locked-design Echoes than the %d locked target copies a plan designs -- they were left out entirely, not just queued.",
        key="editor.notify.lock_budget_exceeded", fields={"count", "max"}},
    {format="locked-Echo slot automation was not changed (%s).",
        key="editor.notify.auto_lock_not_changed", fields={"reason"}},
    {format="locked-Echo slot automation is %s for this session only: %s.",
        key="editor.notify.auto_lock_session_only", fields={"state", "note"}, nested={state={["on"]="editor.notify.value_on", ["off"]="editor.notify.value_off"}, note=true}},
    {format="saved data format %d is kept unchanged and read-only",
        key="editor.notify.note_saved_format_read_only", fields={"number"}},
    {format="%s is already locked -- it doesn't need a wishlist slot.",
        key="editor.notify.already_locked", fields={"echo"}, nested={echo={["that Echo"]="editor.notify.value_that_echo"}}},
    {format="a plan designs at most %d locked target copies -- untag one first.",
        key="editor.notify.lock_designs_full", fields={"max"}},
    {format="all %d locked Echo slots the game reports are occupied or planned -- untag a target, or right-click a locked Echo to plan its replacement.",
        key="editor.notify.lock_slots_occupied", fields={"count"}},
    {format="the game has not stated its locked Echo slots, so at most %d occupied or planned are counted -- untag a target, or right-click a locked Echo to plan its replacement.",
        key="editor.notify.lock_slots_unstated", fields={"max"}},
    {format="%s is now designed for a locked slot and no longer consumes the 79-copy wishlist budget.",
        key="editor.notify.designed_locked", fields={"echo"}},
    {format="%s is already designed for a locked slot.",
        key="editor.notify.already_designed_locked", fields={"echo"}},
    {format="added %s as a locked-slot target. It is pursued separately from the 79-copy wishlist.",
        key="editor.notify.added_locked_target", fields={"echo"}},
    {format="Copy unavailable: %s.",
        key="editor.notify.copy_unavailable", fields={"reason"}, nested={reason=true}},
    {format="Not saved: %s was assigned, unassigned or restored while the editor was open, and that choice is kept. Nothing was uploaded or assigned; your edits are still shown. Close and reopen the editor to edit the current Wishlist.",
        key="editor.notify.assignment_changed_open", fields={"destination"}, nested={destination=true}},
    {format="Saved Build '%s'",
        key="editor.notify.label_saved_build_named", fields={"name"}},
    {format="Saved Build %s",
        key="editor.notify.label_saved_build_number", fields={"slot"}},
    {format="Not saved: Saved Build %s is empty or not loaded, so this Wishlist cannot be assigned to it. Nothing was uploaded or assigned; your assignments and your edits are kept. Add Echoes to that Saved Build and save again.",
        key="editor.notify.destination_empty", fields={"slot"}},
    {format="Not saved: server Wishlist slot %s refuses some Echoes. The Nexus editor shows only its wanted Echoes and cannot keep those refusals, so saving it from Nexus would remove those refusals. Nothing was uploaded or assigned, and your edits are kept. Change this Wishlist in the game's Echo Journal instead.",
        key="editor.notify.server_slot_refused_entries", fields={"slot"}},
    {format="Not saved: server Wishlist slot %s no longer holds the Wishlist this editor opened (the slot is empty or not loaded). Nothing was uploaded or assigned; your edits are kept. Close the editor and open the Wishlist again from the Echo Journal.",
        key="editor.notify.server_slot_stale_missing", fields={"slot"}},
    {format="Not saved: server Wishlist slot %s no longer holds the Wishlist this editor opened. Nothing was uploaded or assigned; your edits are kept. Close the editor and open the Wishlist again from the Echo Journal.",
        key="editor.notify.server_slot_stale", fields={"slot"}},
    {format="Not saved: this plan's locked targets hold %d copies, and a plan designs at most %d locked target copies -- untag one first. Nothing was uploaded or assigned; your edits are kept.",
        key="editor.notify.design_limit", fields={"count", "max"}},
    {format="'%s' may already have been sent from this draft (the game reported an error during that upload), so nothing was uploaded again. Check the Wishlist list in the Echo Journal. To create another Wishlist anyway, change the plan or its name, or use New Wishlist.",
        key="editor.notify.maybe_sent", fields={"name"}},
    {format="'%s' was sent from this draft and the game accepted the upload, so it counts as already created and nothing was uploaded again. To create another Wishlist, change the plan or its name, or use New Wishlist.",
        key="editor.notify.already_created", fields={"name"}},
    {format="Not saved: a Wishlist named '%s' now exists. Nothing was uploaded; your edits are kept. Press Create again to see the name it will get.",
        key="editor.notify.name_taken", fields={"name"}},
    {format="'%s' was uploaded, but the editor changed during the upload (another draft was opened or this one was edited). This save changed no assignment and updated no locked targets, so any assignment it already had is kept; nothing is uploaded again. To edit the uploaded Wishlist, open it from the Echo Journal.",
        key="editor.notify.uploaded_draft_changed", fields={"name"}},
    {format="'%s' was uploaded, but its assignment was changed while the editor was open; that choice is kept.",
        key="editor.notify.uploaded_assignment_kept", fields={"name"}},
    {format="'%s' saved without an assignment, as you chose. No Saved Build or first-run target changed. To assign it, use Assign now... or the Wishlist selector in the Echo Journal.",
        key="editor.notify.saved_unassigned_new", fields={"name"}},
    {format="'%s' saved without an assignment, as you chose. The Saved Build this editor opened it for keeps its current Wishlist, and no first-run target changed. To assign it, use Save & assign or the Wishlist selector in the Echo Journal.",
        key="editor.notify.saved_unassigned_opened", fields={"name"}},
    {format="assigned '%s' to %s.",
        key="editor.notify.assigned_to", fields={"name", "destination"}, nested={destination={["the active Saved Build"]="editor.notify.value_active_saved_build"}}},
    {format="'%s' is the first-run Wishlist target (used until a Saved Build with Echoes is active).",
        key="editor.notify.first_run_target", fields={"name"}},
    {format="'%s' saved. Saved Build data is not loaded yet, so it is not assigned. To assign it, use the Wishlist selector in My Builds.",
        key="editor.notify.saved_not_loaded", fields={"name"}},
    {format="'%s' saved. This editor has no Saved Build destination for it, so it is not assigned. To assign it, use the Wishlist selector in My Builds.",
        key="editor.notify.saved_no_destination", fields={"name"}},
    {format="'%s' saved. The editor did not capture a Saved Build for this draft, so it is not assigned. To assign it, use the Wishlist selector in My Builds.",
        key="editor.notify.saved_not_captured", fields={"name"}},
    {format="Wishlist uploaded and targets saved, but assignment failed (%s). Select a valid loadout and assign it again.",
        key="editor.notify.assignment_failed_reason", fields={"reason"}},
    {format="Wishlist saved (%d/79 rolled copies planned; planned locked targets are saved separately). Saved data cannot be written right now, so its assignment and locked targets on this character last this session only.",
        key="editor.notify.saved_session_only", fields={"count"}},
    {format="Wishlist saved (%d/79 rolled copies planned; planned locked targets are saved separately). Saved data cannot be written right now, so its assignment, locked targets and 'Or better' choices on this character last this session only.",
        key="editor.notify.saved_session_only_or_better", fields={"count"}},
    {format="Wishlist saved (%d/79 rolled copies planned; planned locked targets are saved separately). The 'Or better' choices of this save could not be stored on this character; reopening this Wishlist uses the earlier ones, or exact rarities if there were none.",
        key="editor.notify.saved_or_better_not_stored", fields={"count"}},
    {format="Wishlist saved (%d/79 rolled copies planned; planned locked targets are saved separately). The 'Or better' choices of this save stay with this assignment, but could not be stored with the Wishlist itself; once it is no longer assigned here, reopening it uses the earlier ones, or exact rarities if there were none.",
        key="editor.notify.saved_or_better_assignment_only", fields={"count"}},
    {format="Wishlist saved (%d/79 rolled copies planned; planned locked targets are saved separately).",
        key="editor.notify.saved", fields={"count"}},
    {format="The game reported an error while sending '%s'. It may or may not have reached the server, so it is not sent again from this draft and nothing was assigned. Check the Wishlist list in the Echo Journal before saving again.",
        key="editor.notify.host_error", fields={"name"}},
    {format="couldn't apply: %s",
        key="editor.notify.apply_failed", fields={"reason"}, nested={reason=true}},
    {format="Copy can no longer be saved: %s. Reopen the current record.",
        key="editor.notify.copy_stale", fields={"reason"}, nested={reason=true}},
    {format="the %s character is not kept in a wishlist name; this plan will be named \"%s\".",
        key="editor.notify.name_character_dropped", fields={"character", "name"}},
    {format="Not saved: no free name was found for \"%s\". Choose another name.",
        key="editor.notify.no_free_name", fields={"name"}},
    {format="A Wishlist named \"%s\" is already listed (on the server list, in your saved plans or created this session), so this new one will be named \"%s\".",
        key="editor.notify.name_listed_renamed", fields={"name", "unique"}},
    {format="Copy save refused: %s. Reopen the current record.",
        key="editor.notify.copy_save_refused", fields={"reason"}, nested={reason=true}},
}}
-- WISHLIST-NOTIFY END
local notifyBook
local function NotifyPhrase(text)
    if type(text) ~= "string" then return text, false end
    local prefix, body = text:match("^(|c%x%x%x%x%x%x%x%xNexus:|r )(.*)$")
    local L = Nexus.Localization
    if not prefix or type(L) ~= "table" or type(L.PhraseBook) ~= "function" then return text, false end
    if not notifyBook or notifyBook.seam ~= L then
        local spec = {exact = {}, formats = NOTIFY_PHRASES.formats}
        for raw, key in pairs(NOTIFY_PHRASES.exact) do spec.exact[raw] = key end
        local community = Nexus.CommunityInternals
        local reasons = community and type(community.ReasonBook) == "function" and community.ReasonBook() or nil
        if type(reasons) == "table" and type(reasons.exact) == "table" then
            for raw, key in pairs(reasons.exact) do
                if spec.exact[raw] == nil then spec.exact[raw] = key end
            end
        end
        notifyBook = L.PhraseBook(spec)
        notifyBook.seam = L
    end
    local shown, known = L.Phrase(body, notifyBook)
    if known then return prefix .. shown, true end
    return text, false
end
Controller.NotifyPhrase = NotifyPhrase
-- A chat line whose code-filled values (an accepted Wishlist name, a
-- destination, an Echo name) this file already holds: said through its key
-- with those values as their own slots, never recaptured from the English
-- (a name may contain the line's own words, quotes or delimiters, or a
-- phrase a legacy UserText rule would read as a refusal). typed = {key =,
-- args =}; an arg {key = k} is the seam's text of that code-owned value.
-- The English line is shown when the seam is absent or refuses the values.
local function SayTyped(message, typed)
    local L = Nexus.Localization
    local tag, body = tostring(message):match("^(|c%x%x%x%x%x%x%x%xNexus:|r )(.*)$")
    if not tag or type(L) ~= "table" or type(L.Format) ~= "function" then return message end
    local args = {}
    for name, value in pairs(typed.args) do
        if type(value) == "table" then
            local text, source = L.Text(value.key)
            if source == "unavailable" then return message end
            value = text
        end
        args[name] = value
    end
    local shown, source = L.Format(typed.key, args)
    if type(shown) ~= "string" or source == "unavailable" then return message end
    return tag .. shown
end
Controller.SayTyped = SayTyped
-- The reasons the Wishlist editor, Manage, the role chooser, assignment and
-- the Plan workspace insert verbatim (this file, GameAdapter, WishlistModel,
-- WishlistEditor, FullUIWorkspaces): exact texts only, with the Library's
-- record reasons. Shown where a reason is displayed (UserText.Recognized).
-- WISHLIST-REASONS BEGIN (generated from the fragment)
local WISHLIST_REASONS={
    ["a Save is pending; return after it settles"]="editor.reason.a_save_is_pending_return_after_it_settles",
    ["close Plan alternatives or finish its replacement before leaving Plan"]="editor.reason.close_plan_alternatives_or_finish_its",
    ["context changed; choose whether to discard the draft"]="editor.reason.context_changed_choose_whether_to_discard",
    ["deletion support is unknown"]="editor.reason.deletion_support_is_unknown",
    ["every Saved Build already holds a plan; this one stays recoverable until one is free"]="editor.reason.every_saved_build_already_holds_a_plan_this",
    ["finish or cancel the imported Wishlist name before leaving Plan"]="editor.reason.finish_or_cancel_the_imported_wishlist_name",
    ["finish or cancel the pending Save before leaving Plan"]="editor.reason.finish_or_cancel_the_pending_save_before",
    ["first-run association unavailable"]="editor.reason.first_run_association_unavailable",
    ["imported Echo evidence is invalid"]="editor.reason.imported_echo_evidence_is_invalid",
    ["imported Echo evidence is unavailable"]="editor.reason.imported_echo_evidence_is_unavailable",
    ["invalid active loadout"]="editor.reason.invalid_active_loadout",
    ["invalid loadout"]="editor.reason.invalid_loadout",
    ["invalid wishlist"]="editor.reason.invalid_wishlist",
    ["loadout association unavailable"]="editor.reason.loadout_association_unavailable",
    ["locked Echo evidence is invalid"]="editor.reason.locked_echo_evidence_is_invalid",
    ["locked Echo evidence validator is unavailable"]="editor.reason.locked_echo_evidence_validator_is",
    ["no plan was selected"]="editor.reason.no_plan_was_selected",
    ["no workspace draft"]="editor.reason.no_workspace_draft",
    ["nothing could be restored"]="editor.reason.nothing_could_be_restored",
    ["nothing was removed in a way this can restore"]="editor.reason.nothing_was_removed_in_a_way_this_can",
    ["ordinary Echo evidence exceeds the 79-copy limit"]="editor.reason.ordinary_echo_evidence_exceeds_the_79_copy",
    ["ordinary Echo evidence is invalid"]="editor.reason.ordinary_echo_evidence_is_invalid",
    ["Plan action refused"]="editor.reason.plan_action_refused",
    ["Plan action unavailable"]="editor.reason.plan_action_unavailable",
    ["Plan draft protection is unavailable"]="editor.reason.plan_draft_protection_is_unavailable",
    ["Plan is not open"]="editor.reason.plan_is_not_open",
    ["Role selection must preserve every original Echo ID, quality and copy"]="editor.reason.role_selection_must_preserve_every_original",
    ["Saved Build context is not known"]="editor.reason.saved_build_context_is_not_known",
    ["saved data is not writable right now"]="editor.reason.saved_data_is_not_writable_right_now",
    ["store unavailable"]="editor.reason.store_unavailable",
    ["that exact plan is no longer retained"]="editor.reason.that_exact_plan_is_no_longer_retained",
    ["that loadout slot is empty or unavailable"]="editor.reason.that_loadout_slot_is_empty_or_unavailable",
    ["that plan could not be removed"]="editor.reason.that_plan_could_not_be_removed",
    ["That Saved Build changed or could not be read after you chose it. Nothing was assigned. Open the Wishlist list and choose again."]="editor.reason.that_saved_build_changed_or_could_not_be_read",
    ["the exact plan identity is required"]="editor.reason.the_exact_plan_identity_is_required",
    ["The selected Wishlist is not currently available; refresh and reopen it"]="editor.reason.the_selected_wishlist_is_not_currently",
    ["The Wishlist has no current server slot; import it as a new plan instead"]="editor.reason.the_wishlist_has_no_current_server_slot",
    ["this build cannot remove a saved wishlist"]="editor.reason.this_build_cannot_remove_a_saved_wishlist",
    ["this build cannot restore a removed wishlist"]="editor.reason.this_build_cannot_restore_a_removed_wishlist",
    ["this client build exposes no Wishlist deletion call"]="editor.reason.this_client_build_exposes_no_wishlist",
    ["This Wishlist changed while the role picker was open; reopen it"]="editor.reason.this_wishlist_changed_while_the_role_picker",
    ["This Wishlist now provides different locked roles; reopen its current version"]="editor.reason.this_wishlist_now_provides_different_locked",
    ["typed Echo evidence is unavailable"]="editor.reason.typed_echo_evidence_is_unavailable",
    ["wishlist association failed"]="editor.reason.wishlist_association_failed",
    ["wishlist changed; refresh and try again"]="editor.reason.wishlist_changed_refresh_and_try_again",
    ["wishlist identity is ambiguous; refresh and try again"]="editor.reason.wishlist_identity_is_ambiguous_refresh",
    ["Wishlist identity or structure is invalid"]="editor.reason.wishlist_identity_or_structure_is_invalid",
}
-- WISHLIST-REASONS END
local reasonBook
local function ReasonPhrase(text)
    local L = Nexus.Localization
    if type(text) ~= "string" or type(L) ~= "table" or type(L.PhraseBook) ~= "function" then return text, false end
    if not reasonBook or reasonBook.seam ~= L then
        local spec = {exact = {}}
        for raw, key in pairs(WISHLIST_REASONS) do spec.exact[raw] = key end
        local community = Nexus.CommunityInternals
        local reasons = community and type(community.ReasonBook) == "function" and community.ReasonBook() or nil
        if type(reasons) == "table" and type(reasons.exact) == "table" then
            for raw, key in pairs(reasons.exact) do
                if spec.exact[raw] == nil then spec.exact[raw] = key end
            end
        end
        reasonBook = L.PhraseBook(spec)
        reasonBook.seam = L
    end
    return L.Phrase(text, reasonBook)
end
Controller.ReasonPhrase = ReasonPhrase
function Controller.ReasonBook()
    ReasonPhrase("")
    return reasonBook
end
function Controller.NotifyBook()
    NotifyPhrase("|cffffffffNexus:|r ")
    return notifyBook
end
if Nexus.UserText and type(Nexus.UserText.AddPhraseSource) == "function" then
    Nexus.UserText.AddPhraseSource(NotifyPhrase)
    Nexus.UserText.AddPhraseSource(ReasonPhrase)
end

function Controller.New(options)
    options = type(options) == "table" and options or {}
    local DraftModel = assert(options.model, "Wishlist controller requires WishlistModel")
    local Store = assert(options.store, "Wishlist controller requires Store")
    boundStore = Store
    -- The one presentation of a chat line (UserText.Message); the callback
    -- prints what it is given.
    -- typed: the line's own key and code-filled values (SayTyped), so a
    -- player's name is never parsed back out of the English.
    local notify = function(message, typed)
        local callback=type(options.notify)=="function" and options.notify or print
        if typed then return callback(SayTyped(message, typed)) end
        callback(Nexus.UserText and Nexus.UserText.Message(message) or message)
    end
    local Adapter

    local MAX_WISHLIST_ECHOES = 79
    local MAX_LOCK_SLOTS = 6
    local APPLY_FRIENDLY = {
        spacing = "the server is busy with another build operation -- try again in a moment",
        refused = "the server refused the change (are you in a state that allows editing your build?)",
        ["no echoes"] = "there are no echoes in your pending list",
        ["no valid echoes"] = "none of the pending echoes look valid",
        -- Updated client: the adapter's refused_entries (the server Wishlist
        -- refuses some Echoes, or the draft carries a refusal). The reason
        -- stays the stable machine token; the player reads what it means.
        refused_entries = "this server Wishlist refuses some Echoes, and saving it from Nexus would remove those refusals; "
            .. "nothing was saved -- change it in the game's Echo Journal instead",
    }
    -- Save intents (UX-03). Save changes uploads the plan: an opened plan
    -- keeps the assignment it already has in step, and a new plan is saved
    -- with no assignment written. Save & assign is a new plan's save to the
    -- destination this editor captured (a Saved Build when the draft began,
    -- or the first-run target), named in its confirmation. Callers that name
    -- no intent get M.DefaultIntent(): the behaviour before intents existed.
    local INTENT = {SAVE_CHANGES = "saveChanges", SAVE_AND_ASSIGN = "saveAndAssign"}

    local state = {
        pending = {},
        pendingLock = {},
        fulfilledDraftTargets = {},
        pendingSeeded = false,
        editingContext = nil,
        createTargetContext = nil,
        -- Display-only origin of a draft with neither context above, set
        -- where that draft begins ("reset", "copy", "firstRun", "unknown").
        -- Read only by M.DestinationPresentation; never a destination,
        -- default or Save authority.
        destinationOrigin = nil,
        awaitingWishlist = nil,
        scrollOffset = 0,
        pickOffset = 0,
        pendingLoadoutOpen = nil,
        assigningLockSlot = false,
        replacingSpellId = nil,
        currentLockKey = 0,
        applyRetry = nil,
        applyConfirmation = nil,
        candidateContext = nil,
        candidateSerial = 0,
        candidateApplyToken = nil,
        presentationRevision = 0,
        -- What this editor's last save attempt actually did (M.SaveResult).
        -- Session presentation state only: never saved, never an authority.
        saveResult = nil,
        -- Create admission (see IsCreate): a save attempt is running; the
        -- draft a Create already sent; names this editor created this session.
        applying = false,
        createdDraft = nil,
        createdNames = {},
        -- The identity of the draft in the editor (see NewDraftIdentity).
        draftSerial = 0,
        -- The draft as a saved Wishlist holds it (see NoteDraftSaved).
        savedDraft = nil,
    }
    local metrics = {
        lockedSkipped = 0,
        overflowSkipped = 0,
        untrustedOverflowSkipped = 0,
        lockDesignCollisions = 0,
        lockBudgetExceeded = 0,
        swapPairs = 0,
    }

    local M = {}

    local function TouchPresentation()
        state.presentationRevision = state.presentationRevision + 1
        if state.presentationRevision > 9007199254740000 then
            state.presentationRevision = 1
        end
        return state.presentationRevision
    end

    -- A new identity for the draft in the editor. It changes whenever a whole
    -- draft is replaced (New, Copy, Import, opening a Wishlist or a Saved
    -- Build, loading a list) and never on an edit of the same draft. A save
    -- compares it after its own upload (TryApply), so an equal-content
    -- replacement with no editor or Create context is still a replacement.
    local function NewDraftIdentity()
        state.draftSerial = state.draftSerial + 1
        return state.draftSerial
    end

    local function CopyRecord(value)
        if type(value) ~= "table" then return value end
        local out = {}
        for key, field in pairs(value) do out[key] = field end
        return out
    end

    local function AccountRoot()
        if type(options.accountRoot) == "function" then
            local root = options.accountRoot()
            if type(root) == "table" then return root end
        end
        return {}
    end

    local function Preferences()
        return AccountRoot()
    end

    -- Current locked ownership: exact copies by spell, the occupied records
    -- (one row each, and their count by spell) and the live capacity they
    -- were held to (nil: unknown).
    local function TrustedLockedProjection()
        if Adapter and Adapter.LockedOwned then
            local locked = Adapter.LockedOwned()
            local projection = DraftModel.LockedProjection(locked)
            if projection then
                return {synced=true,bySpell=projection.bySpell,
                    occupied=projection.occupied,records=projection.records,
                    recordsBySpell=projection.recordsBySpell,
                    capacity=projection.capacity}
            end
        end
        return nil
    end

    local function LockedBySpell()
        local locked = TrustedLockedProjection()
        return locked and locked.bySpell or {}
    end

    local function Catalog()
        return Adapter and Adapter.Catalog and Adapter.Catalog() or nil
    end

    local function BoundedReason(value, fallback)
        local reason = tostring(value or fallback or "record evidence changed")
        if #reason > 140 then reason = reason:sub(1, 140) end
        return reason
    end

    local function CandidateCurrent()
        local context = state.candidateContext
        if not context then return true end
        if type(context.validate) ~= "function" then
            return false, "record validation is unavailable"
        end
        local ok, current, reason = pcall(context.validate,
            context.sourceIdentity, context.sourceRevision,
            context.evidenceToken)
        if not ok or current ~= true then
            return false, BoundedReason(reason,
                ok and "record evidence changed" or "record validation failed")
        end
        return true
    end

    local function CurrentDraftToken()
        local ordinary, locked = {}, {}
        local orBetterSet = {}
        for _, id in ipairs(DraftModel.OrBetterSpellIds(state.pending)) do
            orBetterSet[id] = true
        end
        for _, echo in ipairs(DraftModel.CanonicalEchoes(state.pending)) do
            ordinary[#ordinary + 1] = table.concat({
                tostring(echo.spellId or 0),
                tostring(echo.quality or 0),
                tostring(echo.stacks or 1),
                orBetterSet[echo.spellId] and "ob" or "",
            }, ":")
        end
        local function AddLockedToken(id, copies, replaces)
            id = tonumber(id)
            copies = tonumber(copies)
            if not id or not copies or copies < 1
                or copies >= math.huge or copies ~= math.floor(copies) then
                return
            end
            local current = locked[id] or {copies=0}
            current.copies = current.copies + copies
            if current.replaces == nil and type(replaces) == "number" then
                current.replaces = replaces
            end
            locked[id] = current
        end
        for _, row in pairs(state.pending) do
            if row and row.lockIntent and tonumber(row.spellId) then
                AddLockedToken(row.spellId, 1, row.replaces)
            end
        end
        for _, row in pairs(state.pendingLock) do
            if row and tonumber(row.spellId) then
                AddLockedToken(row.spellId, row.stacks, row.replaces)
            end
        end
        for spellId, replacement in pairs(state.fulfilledDraftTargets) do
            local id = tonumber(spellId)
            local copies = DraftModel.TargetCopies(replacement, id)
            if id and copies then
                locked[id] = {
                    copies=copies,
                    replaces=DraftModel.TargetReplacement(replacement, id),
                }
            end
        end
        local lockedIds = {}
        for id, replacement in pairs(locked) do
            lockedIds[#lockedIds + 1] = {
                id=id,replacement=tostring(replacement.copies) .. ":"
                    .. tostring(replacement.replaces or ""),
            }
        end
        table.sort(lockedIds,function(left,right) return left.id<right.id end)
        for index, row in ipairs(lockedIds) do
            lockedIds[index]=tostring(row.id)..">"..row.replacement
        end
        return table.concat(ordinary, ",") .. "|" .. table.concat(lockedIds, ",")
    end

    local function ApplyPayloadToken(slot, name, echoes)
        local safeName = tostring(name or "")
        local parts = {tostring(tonumber(slot) or 0),
            tostring(#safeName) .. ":" .. safeName}
        for _, echo in ipairs(type(echoes) == "table" and echoes or {}) do
            parts[#parts + 1] = table.concat({
                tostring(echo.spellId or 0),
                tostring(echo.quality or 0),
                tostring(echo.stacks or 1),
            }, ":")
        end
        return table.concat(parts, "|")
    end

    -- The visible save result describes the draft as it was saved. A real
    -- edit of that draft retires it; a refused or no-op edit does not, and
    -- neither does the passive locked-Echo reconciliation of a refresh.
    -- `before` is the draft token taken as the edit began, only while a
    -- result is shown.
    local function ResultDraftToken()
        return state.saveResult ~= nil and CurrentDraftToken() or nil
    end

    local function RetireResultIfEdited(before)
        if before ~= nil and state.saveResult ~= nil
            and CurrentDraftToken() ~= before then
            state.saveResult = nil
        end
    end

    -- The shown draft is what a saved Wishlist holds: one was opened, or a
    -- save of this draft succeeded. An edit changes the draft token and a
    -- replaced draft has another identity, so neither needs to clear it.
    -- `names` (a new plan only): the names that save went by.
    local function NoteDraftSaved(names)
        state.savedDraft = {serial = state.draftSerial, names = names,
            tokens = {[CurrentDraftToken()] = true}}
    end

    -- The assignment-action epoch: it changes with the Store owner, so a
    -- result taken under another owner is never shown.
    local function ActionEpoch()
        local snapshot = Adapter and Adapter.AssignmentActionSnapshot
            and Adapter.AssignmentActionSnapshot()
        return type(snapshot) == "table" and snapshot.epoch or nil
    end

    local function CharacterName()
        if type(UnitName) ~= "function" then return nil end
        local ok, name = pcall(UnitName, "player")
        name = ok and type(name) == "string" and name or ""
        return name ~= "" and name or nil
    end

    local function WishlistPresentationRevision()
        if not (Adapter and Adapter.PresentationRevisions) then return 0 end
        local _, _, _, _, revision = Adapter.PresentationRevisions()
        return tonumber(revision) or 0
    end

    local function DraftUntouched()
        return next(state.pending) == nil
            and next(state.pendingLock) == nil
            and next(state.fulfilledDraftTargets) == nil
            and (state.currentLockKey == nil or state.currentLockKey == 0)
    end

    -- Returns the committed per-slot target table of the current content key, read
    -- THROUGH the authorized entry rather than through Store.State() (the
    -- DURABLE_READ no longer hands out writable durable state). A lookup never
    -- creates a bucket: with no committed design it answers a fresh EMPTY table that
    -- is not stored. Its callers (ApplyCommittedTargets, PlanLockCommit) only read it;
    -- a bucket is created only by CommitLockDesignTargets for a design that has
    -- targets, and by the one-time move of the retired flat account table below.
    -- Before this rule every distinct Wishlist content that was opened or saved left a
    -- permanent empty bucket (docs/W4_EMPTY_LOCK_BUCKETS.md).
    local function LockDesignTargets()
        if state.currentDesignTargets~=nil then return state.currentDesignTargets end
        local account = AccountRoot()
        local old = account.lockDesignTargets
        local key = state.currentLockKey or 0
        local moved = false
        local ok, targets = UpdateStoreState(function(character)
            moved = false -- a re-run of the mutator starts clean
            local map = character.lockDesignTargetsBySlot
            local found = type(map) == "table" and map[key] or nil
            if found == nil and type(old) == "table" then
                -- The retired flat account table moves under this key, once.
                character.lockDesignTargetsBySlot = map or {}
                character.lockDesignTargetsBySlot[key] = old
                found = old
                moved = true
            end
            return found
        end)
        if type(old) == "table" then
            -- The flat table is retired only once its targets are known to be
            -- kept: the Store accepted the move and the bucket reads back
            -- equal, or the key already holds an equal bucket, and the Store
            -- reports durable. A refused or unverified move, a different
            -- bucket that must not be overwritten, or a Store that is not
            -- durable leaves the flat table untouched.
            local function Same(a, b, depth)
                if type(a) ~= "table" or type(b) ~= "table" then return a == b end
                if (depth or 0) > 8 then return false end
                for k, v in pairs(a) do
                    if not Same(v, b[k], (depth or 0) + 1) then return false end
                end
                for k in pairs(b) do
                    if a[k] == nil then return false end
                end
                return true
            end
            -- Retirement also needs the Store to be durable now: while it is
            -- only keeping a transient, never-persisted row, or the lifecycle
            -- is still loading, an equal bucket proves nothing about the saved
            -- data. An injected facade is its own authority; a real Store
            -- that cannot say is treated as not durable.
            local function Durable()
                local Store = boundStore
                if not (type(Store) == "table" and type(Store.Init) == "function"
                    and type(Store.CurrentOwnerKey) == "function") then
                    return true
                end
                if type(Store.StateWriteStatus) ~= "function" then return false end
                local ok, status = pcall(Store.StateWriteStatus)
                return ok and type(status) == "table" and status.mode == "durable"
            end
            if ok and not moved and type(targets) == "table" then
                if Same(targets, old) and Durable() then
                    account.lockDesignTargets = nil
                end
            elseif ok and moved then
                local verified, stored = UpdateStoreState(function(character)
                    local map = character.lockDesignTargetsBySlot
                    return type(map) == "table" and map[key] or nil
                end)
                if verified and Same(stored, old) then
                    if Durable() then account.lockDesignTargets = nil end
                    -- A bucket was really created and verified: readers that
                    -- cached this Wishlist's plan re-read it (a revision step
                    -- only; no data changes).
                    if Adapter and type(Adapter.NoteLockDesignTargetsMoved) == "function" then
                        Adapter.NoteLockDesignTargetsMoved()
                    end
                end
            end
        end
        if not ok or type(targets) ~= "table" then return {} end
        return targets
    end

    local function PublishLoadMetrics()
        if metrics.overflowSkipped > 0 then
            notify(string.format(
                "|cffff6060Nexus:|r this wishlist has more than %d Echo copies -- %d don't fit "
                    .. "and aren't locked yet. They're listed below as locked-slot targets and are "
                    .. "pursued separately from the 79-copy wishlist.",
                MAX_WISHLIST_ECHOES, metrics.overflowSkipped))
        end
        if metrics.untrustedOverflowSkipped > 0 then
            notify(string.format(
                "|cffff6060Nexus:|r This import exceeds %d rolled copies, and %d copies could not be assigned a locked role. "
                    .. "Keep the original build. Review and confirm the intended locked targets before saving; do not delete the original to clear this message.",
                MAX_WISHLIST_ECHOES, metrics.untrustedOverflowSkipped))
        end
        if metrics.swapPairs > 0 then
            notify(string.format(
                "|cff4dff80Nexus:|r This plan has %d locked target%s different from your currently locked Echoes (gold in the target strip). "
                    .. "Choosing targets changes no owned Echoes. Review any replacement yourself, or use locked-Echo slot automation only with both Automation and that option enabled.",
                metrics.swapPairs, metrics.swapPairs == 1 and "" or "s"))
        end
        if metrics.lockDesignCollisions > 0 then
            notify(string.format(
                "|cffff9040Nexus:|r %d of this build's locked picks share an Echo with one already "
                    .. "queued (different quality copies of the same Echo) -- only the higher-quality "
                    .. "copy of each is kept, so fewer than 6 locked-design slots may be filled.",
                metrics.lockDesignCollisions))
        end
        if metrics.lockBudgetExceeded > 0 then
            notify(string.format(
                "|cffff6060Nexus:|r this build asks for %d more locked-design Echoes than the "
                    .. "%d locked target copies a plan designs -- they were left out entirely, not just queued.",
                metrics.lockBudgetExceeded, MAX_LOCK_SLOTS))
        end
    end

    function M.Initialize(adapter)
        -- Rebinding the live facade must not replace an in-progress draft or
        -- retry record. Store/account callbacks are deliberately read late.
        Adapter = adapter
        TouchPresentation()
        return true
    end

    -- Scalar-only invalidation state for the open editor. Adapter revisions
    -- own represented game data; this controller revision owns draft, filter,
    -- scroll, association-session, and retry-visible state. A missing revision
    -- provider deliberately disables the renderer's warm cache.
    function M.RefreshState()
        local provider = Adapter and Adapter.PresentationRevisions
        if type(provider) ~= "function" then
            return false, state.presentationRevision
        end
        local ok, slots, active, granted, owned, wishlist, catalog,
            locked, lockedProjection, discovery, lever, firstRun =
            pcall(provider)
        if not ok or slots == nil or active == nil or granted == nil
            or owned == nil or wishlist == nil or catalog == nil
            or locked == nil or lockedProjection == nil
            or discovery == nil or lever == nil or firstRun == nil then
            return false, state.presentationRevision
        end
        return true, state.presentationRevision, slots, active, granted,
            owned, wishlist, catalog, locked, lockedProjection, discovery,
            lever, firstRun
    end

    -- Read-only presentation projections keep the renderer behind this
    -- controller boundary. The Adapter remains private to the controller;
    -- render code cannot upload, associate, persist, or submit gameplay work.
    function M.CatalogProjection()
        return Catalog()
    end

    function M.OwnedProjection()
        return Adapter and Adapter.Owned and Adapter.Owned() or nil
    end

    function M.LockedProjection()
        return TrustedLockedProjection()
    end

    function M.WishlistProjection()
        return Adapter and Adapter.Wishlist and Adapter.Wishlist() or nil
    end

    function M.WishlistCandidatesProjection()
        return Adapter and Adapter.GetWishlistCandidates
            and Adapter.GetWishlistCandidates() or {}
    end

    -- Read-only management projections.
    function M.RetainedPlansProjection()
        return Adapter and Adapter.RetainedWishlistPlans
            and Adapter.RetainedWishlistPlans() or {}
    end

    function M.ForgottenPlanProjection()
        return Adapter and Adapter.ForgottenWishlistPlan
            and Adapter.ForgottenWishlistPlan() or nil
    end

    -- Everything still recoverable, newest first, so the list can offer more
    -- than the newest one back.
    function M.ForgottenPlansProjection()
        return Adapter and Adapter.ForgottenWishlistPlans
            and Adapter.ForgottenWishlistPlans() or {}
    end

    function M.ServerDeletionSupportProjection()
        local probe = Adapter and Adapter.ServerWishlistDeletionSupport
        if type(probe) ~= "function" then
            return {supported = false, reason = "deletion support is unknown"}
        end
        return probe()
    end

    -- Intentions. Each returns ok plus the reason to show when it refuses, and
    -- a refusal is retained with the same bounded facts as a switch refusal.
    function M.ForgetRetainedPlan(selector)
        local act = Adapter and Adapter.ForgetWishlistPlan
        if type(act) ~= "function" then
            return false, "this build cannot remove a saved wishlist"
        end
        local ok, reason, detail = act(selector)
        if not ok then
            if M._RecordSwitchRefusal then M._RecordSwitchRefusal("forget wishlist", "FORGET_REFUSED", {
                detail = reason,
                key = type(selector) == "table" and selector.key or nil,
                loadoutSlot = type(selector) == "table"
                    and selector.associationIndex or nil,
                sourceKind = "local",
            }) end
            return false, reason or "that plan could not be removed"
        end
        return true, nil, detail
    end

    function M.RestoreForgottenPlan(selector)
        local act = Adapter and Adapter.RestoreForgottenWishlistPlan
        if type(act) ~= "function" then
            return false, "this build cannot restore a removed wishlist"
        end
        local ok, reason, detail = act(selector)
        if ok then return true, nil, detail end
        if M._RecordSwitchRefusal then
            M._RecordSwitchRefusal("restore wishlist", "RESTORE_REFUSED",
                {detail = reason, sourceKind = "local"})
        end
        return false, reason or "nothing could be restored"
    end

    function M.SlotsProjection()
        return Adapter and Adapter.Slots and Adapter.Slots() or nil
    end

    function M.LoadoutWishlistProjection(slot)
        return Adapter and Adapter.GetLoadoutWishlist
            and Adapter.GetLoadoutWishlist(slot) or nil
    end

    -- The Saved Build Nexus selects, as the Echo Journal names it (the
    -- adapter's SelectedSavedBuild): the native active slot when it is a Saved
    -- Build, else the one kept while a native Wishlist is active. An adapter
    -- without that facade gives the native active slot only when it is a whole
    -- number in 1..declared. Never a Wishlist index. The native slot stays in
    -- Slots().activeSlot. `slots` is the caller's own read (no second read);
    -- none or an unknown one selects nothing.
    function M.SelectedSavedBuild(slots)
        if type(slots) ~= "table" or slots.activeKnown == false then return nil end
        if Adapter and type(Adapter.SelectedSavedBuild) == "function" then
            return (Adapter.SelectedSavedBuild(slots))
        end
        local active = tonumber(slots.activeSlot)
        if active and active >= 1 and active <= (tonumber(slots.maxSlots) or 5)
            and active == math.floor(active) then
            return active
        end
        return nil
    end

    -- The runtime's own settings (Store.Settings), so the editor shows exactly
    -- what locked-Echo slot automation will do.
    function M.AutoLockEnabled()
        local settings = Store.Settings and Store.Settings()
        return type(settings) == "table" and settings.autoLockEchoes and true or false
    end

    function M.SetAutoLockEnabled(value)
        local wasEnabled = M.AutoLockEnabled()
        local enabled = value and true or false
        local result, why = UpdateStoreSetting("autoLockEchoes", enabled)
        if not result then
            notify("|cffff6060Nexus:|r locked-Echo slot automation was not changed ("
                .. tostring(why) .. ").")
            return false
        end
        if result.mode == "session" and result.note then
            notify(string.format("|cffff9040Nexus:|r locked-Echo slot automation is %s "
                .. "for this session only: %s.", enabled and "on" or "off", result.note))
        end
        if wasEnabled ~= enabled then TouchPresentation() end
        local retried = false
        if enabled and not wasEnabled
            and type(options.retryAutoLock) == "function" then
            retried = options.retryAutoLock() == true
        end
        if not retried and type(options.requestRecompute) == "function" then
            options.requestRecompute()
        end
        return true
    end

    function M.PendingRows() return state.pending end
    function M.PendingLockRows() return state.pendingLock end
    function M.FulfilledDraftTargets() return state.fulfilledDraftTargets end
    function M.PendingTotal() return DraftModel.PendingTotal(state.pending) end
    function M.CanonicalEchoes() return DraftModel.CanonicalEchoes(state.pending) end
    function M.EditingContext() return CopyRecord(state.editingContext) end
    function M.IsEditing() return state.editingContext ~= nil end
    function M.CreateTargetContext() return CopyRecord(state.createTargetContext) end
    -- A passive destination descriptor (the UserText DestinationFields d
    -- table) for the editor's destination strip. It reads only the captured
    -- contexts and the display-only origin, plus the three facts its caller
    -- passes: the Slots observation the renderer already made, the
    -- character the HUD already cached for this world session, and
    -- observedSelected, the scalar the renderer's own one
    -- SelectedSavedBuild(slots) call gave for those same slots, before any
    -- editor override (an observed nil is passed as 0). A nil
    -- observedSelected was not observed: it is never "no target". A
    -- selected Saved Build is the current role only, never a capture, this
    -- draft's destination or a target to adopt. It calls no getter,
    -- adapter, Store or service and changes nothing; Save still uses
    -- SaveDestination/TryApply, never this. A captured Saved Build is never
    -- retargeted to the active one, a captured Wishlist name is never called
    -- assigned, and a missing row or unknown stays unknown.
    function M.DestinationPresentation(slots, character, observedSelected)
        local d = {}
        if type(character) == "string" and character ~= "" then
            d.character = character
        end
        local context, target = state.editingContext, state.createTargetContext
        local slot, name
        if context then
            d.origin = "opened"
            -- The Wishlist this editor opened, as captured: its assignment
            -- now is not stated (wishlistState stays nil).
            d.wishlist = context.name
            slot, name = tonumber(context.loadoutSlot), context.loadoutName
            if not slot then
                if context.destination == "first" then
                    d.kind, d.captured = "firstRun", true
                else
                    d.kind, d.reason = "none", "unboundPlan"
                end
                return d
            end
        elseif type(target) == "table" and tonumber(target.loadoutSlot) then
            d.origin = "newDraft"
            slot, name = tonumber(target.loadoutSlot), target.loadoutName
        else
            local origin = state.destinationOrigin
            d.origin = origin or "none"
            if origin == "firstRun" or origin == "unknown" then
                -- That begin captured nothing, so its origin is only a
                -- begin-time hint: this pure strip states what the supplied
                -- facts show now. It needs a slots table whose activeKnown
                -- is not false (an absent flag passes) and takes the maximum
                -- as tonumber(slots.maxSlots), else a default of 5. Then
                -- observedSelected, the native active slot and that maximum
                -- must pass the finite, whole, range and agreement checks
                -- below. An observedSelected of 0 with a native active slot
                -- of 0, or one above that maximum, shows the current first
                -- run. A selected row with #echoes > 0 shows no destination,
                -- regardless of roleSourceValid, and is never adopted; an
                -- empty one shows the current first run only when ReadSlots
                -- marked its source valid (roleSourceValid == true). All
                -- other cases stay unknown.
                -- That conservative unknown asserts no opposite target and
                -- does not redefine the confirmations, FirstRunOwnsSave or
                -- TryApply, which remain separate, unchanged authority.
                local kind, reason = "unknown", "notLoaded"
                local selected = observedSelected
                if type(slots) == "table" and slots.activeKnown ~= false
                    and type(selected) == "number" and selected >= 0
                    and selected < math.huge
                    and selected == math.floor(selected) then
                    local maxSlots = tonumber(slots.maxSlots) or 5
                    local native = tonumber(slots.activeSlot)
                    -- Current facts prove nothing unless the native active
                    -- slot is a finite whole number from 0 and the declared
                    -- maximum a finite whole number from 1: a missing,
                    -- infinite, NaN, fractional or negative active slot, or
                    -- a declared maximum below 1, stays unknown.
                    local valid = native ~= nil and native >= 0
                        and native < math.huge and native == math.floor(native)
                        and maxSlots >= 1 and maxSlots < math.huge
                        and maxSlots == math.floor(maxSlots)
                    -- A native active Saved Build is the selected one
                    -- (SelectedSavedBuild); a scalar that differs proves
                    -- nothing, so a missing row stays unknown.
                    local agrees = valid and not (native and native >= 1
                        and native <= maxSlots and native == math.floor(native)
                        and selected ~= native)
                    local rows = slots.bySlot
                    local row = agrees and selected >= 1 and selected <= maxSlots
                        and type(rows) == "table" and rows[selected] or nil
                    local echoes = type(row) == "table" and row.echoes or nil
                    if agrees and selected == 0 then
                        kind, reason = "firstRun", nil
                    elseif type(echoes) == "table" then
                        if #echoes > 0 then
                            kind, reason = "none", "noDestination"
                        elseif row.roleSourceValid == true then
                            -- An empty list proves first run only from a
                            -- source ReadSlots marked valid; a malformed,
                            -- missing or sparse one stays unknown.
                            kind, reason = "firstRun", nil
                        end
                    end
                end
                d.kind, d.reason = kind, reason
            elseif origin == "copy" then
                d.kind, d.reason = "none", "unboundPlan"
            else
                d.kind, d.reason = "none", "noDestination"
            end
            return d
        end
        d.kind, d.slot, d.captured = "savedBuild", slot, true
        -- Only the supplied row of that same captured slot: its name when
        -- none was captured, and whether it is empty now. A missing row
        -- claims nothing.
        local rows = type(slots) == "table" and slots.bySlot or nil
        local row = type(rows) == "table" and rows[slot] or nil
        name = tostring(name or "")
        if name == "" and type(row) == "table" then name = tostring(row.name or "") end
        if name ~= "" then d.name = name end
        -- Empty only from a source list ReadSlots marked valid
        -- (roleSourceValid, as IsKnownEmptyLoadout): a malformed, missing
        -- or sparse list projected to no Echoes is not known to be empty.
        if type(row) == "table" and type(row.echoes) == "table"
            and row.roleSourceValid == true and #row.echoes == 0 then
            d.empty = true
        end
        return d
    end
    function M.CandidateContext()
        local context = state.candidateContext
        return context and {
            serial=context.serial,
            sourceIdentity=context.sourceIdentity,
            sourceRevision=context.sourceRevision,
            evidenceToken=context.evidenceToken,
        } or nil
    end
    function M.ApplyBlockReason()
        local current, reason = CandidateCurrent()
        return current and nil or reason
    end
    function M.IsAssigningLockSlot() return state.assigningLockSlot end
    function M.ReplacingSpellId() return state.replacingSpellId end
    function M.ScrollOffset() return state.scrollOffset end
    function M.PickOffset() return state.pickOffset end
    function M.PendingLoadoutOpen() return CopyRecord(state.pendingLoadoutOpen) end
    function M.ClearPendingLoadoutOpen()
        if state.pendingLoadoutOpen ~= nil then
            state.pendingLoadoutOpen = nil
            TouchPresentation()
        end
    end

    function M.FilterState()
        local preferences = Preferences()
        return {
            search = preferences.editorSearch or "",
            classOnly = preferences.editorClassOnly ~= false,
        }
    end

    function M.SetSearch(value)
        local preferences = Preferences()
        value = tostring(value or "")
        if tostring(preferences.editorSearch or "") ~= value
            or state.scrollOffset ~= 0 then
            preferences.editorSearch = value
            state.scrollOffset = 0
            TouchPresentation()
        end
    end

    function M.SetClassOnly(value)
        local preferences = Preferences()
        value = value and true or false
        if (preferences.editorClassOnly ~= false) ~= value
            or state.scrollOffset ~= 0 then
            preferences.editorClassOnly = value
            state.scrollOffset = 0
            TouchPresentation()
        end
    end

    function M.SetScrollOffset(value)
        value = math.max(0, tonumber(value) or 0)
        if state.scrollOffset ~= value then
            state.scrollOffset = value
            TouchPresentation()
        end
        return state.scrollOffset
    end

    -- One wheel notch. lastFull (optional): the last full window the list
    -- was drawn with. A notch past it, from an offset already at it, keeps
    -- the offset, so nothing is touched and the list is not drawn again for
    -- a window that does not move (the bottom edge). Without lastFull, or
    -- below it, the notch moves as before; ClampScroll still bounds it.
    local function Notch(offset, delta, lastFull)
        local target = offset - (tonumber(delta) or 0) * 3
        lastFull = tonumber(lastFull)
        if lastFull and target > lastFull then target = math.max(lastFull, math.min(target, offset)) end
        return target
    end

    function M.AdjustScroll(delta, lastFull)
        return M.SetScrollOffset(Notch(state.scrollOffset, delta, lastFull))
    end

    function M.ClampScroll(count, visible)
        count, visible = math.max(0, tonumber(count) or 0), math.max(0, tonumber(visible) or 0)
        -- #63: never past the last full window.
        local lastFull = math.max(0, count - visible)
        if state.scrollOffset > lastFull then
            state.scrollOffset = lastFull
            TouchPresentation()
        end
        return state.scrollOffset
    end

    function M.SetPickOffset(value)
        value = math.max(0, tonumber(value) or 0)
        if state.pickOffset ~= value then
            state.pickOffset = value
            TouchPresentation()
        end
        return state.pickOffset
    end

    function M.AdjustPick(delta, lastFull)
        return M.SetPickOffset(Notch(state.pickOffset, delta, lastFull))
    end

    function M.ClampPick(count, visible)
        count, visible = math.max(0, tonumber(count) or 0), math.max(0, tonumber(visible) or 0)
        -- #63: never past the last full window.
        local lastFull = math.max(0, count - visible)
        if state.pickOffset > lastFull then
            state.pickOffset = lastFull
            TouchPresentation()
        end
        return state.pickOffset
    end

    function M.LoadPendingEchoes(echoes, trustOrder, designTargets, orBetterIds, wishlistName, wishlistSlot, orBetterResolved)
        if trustOrder == nil then trustOrder = true end
        -- A loaded list replaces the draft a save result described.
        state.saveResult = nil
        NewDraftIdentity()
        state.currentDesignTargets=designTargets
        state.pending = {}
        state.pendingLock = {}
        state.fulfilledDraftTargets = {}
        state.currentLockKey = (Adapter and Adapter.WishlistKey
            and Adapter.WishlistKey(echoes)) or 0

        local catalog = Catalog()
        local lockedBySpell = LockedBySpell()
        local ordinaryEchoes, lockedEchoes = {}, {}
        local typedRoles = type(echoes) == "table" and #echoes > 0
        for _, echo in ipairs(type(echoes) == "table" and echoes or {}) do
            if type(echo) ~= "table" or type(echo.locked) ~= "boolean" then
                typedRoles = false
                break
            end
            local target = echo.locked and lockedEchoes or ordinaryEchoes
            target[#target + 1] = echo
        end
        local prepared, prepareError
        if typedRoles then
            prepared, prepareError = DraftModel.NormalizeCandidateEvidence(
                ordinaryEchoes, lockedEchoes, {
                    catalog=catalog,lockedBySpell=lockedBySpell,
                })
        else
            prepared = DraftModel.NormalizeDraft(echoes, {
                trustOrder = trustOrder,
                catalog = catalog,
                lockedBySpell = lockedBySpell,
            })
        end
        if not prepared then
            TouchPresentation()
            return false, prepareError or "Wishlist evidence is invalid"
        end
        state.pending = prepared.pending
        state.pendingLock = prepared.pendingLock
        state.fulfilledDraftTargets = prepared.fulfilledTargets
        metrics = prepared.metrics
        PublishLoadMetrics()

        -- A complete explicit-role input already contains its locked targets.
        -- Merging an older sidecar here would duplicate or resurrect targets.
        -- Ordinary-only server uploads still need their separate local designs.
        local withCommitted = prepared
        if not typedRoles or #lockedEchoes==0 then
            -- A plan without its own design reads the content-key bucket,
            -- except when the retained designs of these rolled contents differ
            -- (GameAdapter WishlistDesignAmbiguous): then none is filled in,
            -- and a save keeps only the targets the player sets here.
            if designTargets == nil and Adapter
                and type(Adapter.WishlistDesignAmbiguous) == "function"
                and Adapter.WishlistDesignAmbiguous(state.currentLockKey) then
                state.currentDesignTargets = {}
                notify("|cffff9040Nexus:|r More than one saved locked-target design exists for these "
                    .. "rolled contents, so no locked targets were filled in. Set this plan's locked "
                    .. "targets here; nothing is saved until you save.")
            else
                withCommitted = DraftModel.ApplyCommittedTargets(prepared,
                    LockDesignTargets(), {catalog = catalog, lockedBySpell = lockedBySpell})
            end
        end
        state.pending = withCommitted.pending
        state.pendingLock = withCommitted.pendingLock
        state.fulfilledDraftTargets = withCommitted.fulfilledTargets
        local resolvedOrBetter = type(orBetterIds) == "table" and orBetterIds or nil
        if resolvedOrBetter == nil and orBetterResolved ~= true and wishlistName ~= nil and Adapter
            and type(Adapter.WishlistOrBetter) == "function" then
            resolvedOrBetter = Adapter.WishlistOrBetter(echoes, wishlistName, wishlistSlot)
        end
        if type(resolvedOrBetter) == "table" and #resolvedOrBetter > 0 then
            local obSet = {}
            for i = 1, #resolvedOrBetter do
                local id = tonumber(resolvedOrBetter[i])
                if id then obSet[id] = true end
            end
            for _, row in pairs(state.pending) do
                if type(row) == "table" and not row.lockIntent
                    and (row.quality == 0 or row.quality == 1)
                    and obSet[tonumber(row.spellId)] then
                    row.orBetter = true
                end
            end
        end
        TouchPresentation()
        return true
    end

    function M.SeedPendingFromWishlist()
        if state.pendingSeeded then return false end
        state.pendingSeeded = true
        local wishlist = Adapter and Adapter.Wishlist and Adapter.Wishlist()
        if wishlist then
            M.LoadPendingEchoes(wishlist.entries or {}, false,
                wishlist.designTargets, wishlist.orBetterIds, wishlist.name,
                wishlist.slot, wishlist.orBetterResolved)
        end
        if not wishlist then TouchPresentation() end
        return wishlist ~= nil
    end

    function M.AddPending(row)
        if not row or not tonumber(row.spellId) then return "invalid" end
        local before = ResultDraftToken()
        local lockedBySpell = LockedBySpell()
        if (tonumber(lockedBySpell[tonumber(row.spellId)]) or 0) > 0 then
            notify("|cffff6060Nexus:|r " .. tostring(row.name or "that Echo")
                .. " is already locked -- it doesn't need a wishlist slot.", {key = "editor.notify.already_locked",
                args = {echo = row.name and tostring(row.name) or {key = "editor.notify.value_that_echo"}}})
            return "already_locked"
        end
        local nextPending, outcome = DraftModel.AddPending(state.pending, row, {
            catalog = Catalog(), lockedBySpell = lockedBySpell,
        })
        if outcome == "full" then
            notify("|cffff6060Nexus:|r wishlist is full (79 / 79 Echoes). Use an empty Locked slot to design an additional locked Echo.")
            return outcome
        end
        state.pending = nextPending
        RetireResultIfEdited(before)
        TouchPresentation()
        return outcome
    end

    function M.RemovePending(rowKey)
        local before = ResultDraftToken()
        state.pending, state.pendingLock =
            DraftModel.RemovePending(state.pending, state.pendingLock, rowKey)
        RetireResultIfEdited(before)
        TouchPresentation()
    end

    -- A refused locked target names the rule that refused it (WishlistModel
    -- LockBudgetRefusal): the plan's authored design of six target copies, or
    -- the locked Echo slots -- occupied records and planned targets against
    -- the live capacity, or the six authored cells while the game states none.
    local function NotifyLockBudget(outcome, locked)
        if outcome == "lock_full" then
            notify(string.format(
                "|cffff6060Nexus:|r a plan designs at most %d locked target copies -- untag one first.",
                MAX_LOCK_SLOTS))
            return
        end
        local capacity = locked and tonumber(locked.capacity)
        notify(capacity and string.format(
            "|cffff6060Nexus:|r all %d locked Echo slots the game reports are occupied or planned -- "
                .. "untag a target, or right-click a locked Echo to plan its replacement.", capacity)
            or string.format(
            "|cffff6060Nexus:|r the game has not stated its locked Echo slots, so at most %d occupied "
                .. "or planned are counted -- untag a target, or right-click a locked Echo to plan its replacement.",
            MAX_LOCK_SLOTS))
    end

    function M.ToggleDesignLock(rowKey)
        if not rowKey then return "invalid" end
        local resolved = DraftModel.ResolveDraftKey(state.pending, rowKey)
        local localOnly = state.pendingLock[rowKey]
            or (resolved and state.pending[resolved].lockIntent)
        if not localOnly and not resolved then return "unchanged" end
        local before = ResultDraftToken()
        local locked = not localOnly and TrustedLockedProjection() or nil
        local nextPending, nextLock, nextReplacing, outcome =
            DraftModel.ToggleDesignLock(state.pending, state.pendingLock, rowKey, {
                lockedProjection = locked,
                fulfilledTargets = state.fulfilledDraftTargets,
                replacingSpellId = state.replacingSpellId,
            })
        if outcome == "normal_full" then
            notify("|cffff6060Nexus:|r the normal wishlist is already full -- remove another Echo before moving this locked target back into it.")
            return outcome
        end
        if outcome == "lock_full" or outcome == "slots_full" then
            NotifyLockBudget(outcome, locked)
        end
        state.pending, state.pendingLock, state.replacingSpellId =
            nextPending, nextLock, nextReplacing
        RetireResultIfEdited(before)
        TouchPresentation()
        return outcome
    end

    function M.AdjustStacks(rowKey, delta)
        local before = ResultDraftToken()
        local nextPending, outcome = DraftModel.AdjustStacks(state.pending, rowKey, delta)
        if outcome == "full" then
            notify("|cffff6060Nexus:|r wishlist is full (79 / 79 Echoes).")
            return outcome
        end
        state.pending = nextPending
        RetireResultIfEdited(before)
        TouchPresentation()
        return outcome
    end

    function M.ToggleOrBetter(rowKey)
        local before = ResultDraftToken()
        local nextPending, outcome = DraftModel.ToggleOrBetter(state.pending, rowKey)
        if outcome ~= "toggled" then return outcome end
        state.pending = nextPending
        RetireResultIfEdited(before)
        TouchPresentation()
        return outcome
    end

    function M.HasOrBetter()
        return #DraftModel.OrBetterSpellIds(state.pending) > 0
    end

    function M.AssignLockSlot(data)
        if not data or not tonumber(data.spellId) then return "invalid" end
        local catalog = Catalog()
        local family = DraftModel.Family(data.spellId, catalog)
        local rowKey = DraftModel.DraftKey(data.spellId, catalog)
        local localOnly = (state.pending[rowKey] and state.pending[rowKey].lockIntent)
            or state.pendingLock[family]
        local locked = not localOnly and TrustedLockedProjection() or nil
        local before = ResultDraftToken()
        local nextPending, nextLock, nextReplacing, outcome =
            DraftModel.AssignLockSlot(state.pending, state.pendingLock, data, {
                catalog = catalog,
                lockedProjection = locked,
                fulfilledTargets = state.fulfilledDraftTargets,
                replacingSpellId = state.replacingSpellId,
            })
        state.pending, state.pendingLock, state.replacingSpellId =
            nextPending, nextLock, nextReplacing
        RetireResultIfEdited(before)
        TouchPresentation()
        if outcome == "tagged" then
            notify("|cff4dff80Nexus:|r " .. tostring(data.name)
                .. " is now designed for a locked slot and no longer consumes the 79-copy wishlist budget.",
                {key = "editor.notify.designed_locked", args = {echo = tostring(data.name)}})
        elseif outcome == "already" then
            notify("|cff4dff80Nexus:|r " .. tostring(data.name)
                .. " is already designed for a locked slot.",
                {key = "editor.notify.already_designed_locked", args = {echo = tostring(data.name)}})
        elseif outcome == "lock_full" or outcome == "slots_full" then
            NotifyLockBudget(outcome, locked)
        elseif outcome == "queued" then
            notify("|cff4dff80Nexus:|r added " .. tostring(data.name)
                .. " as a locked-slot target. It is pursued separately from the 79-copy wishlist.",
                {key = "editor.notify.added_locked_target", args = {echo = tostring(data.name)}})
        end
        return outcome
    end

    function M.ToggleEmptyAssignment()
        state.assigningLockSlot = not state.assigningLockSlot
        state.replacingSpellId = nil
        TouchPresentation()
        if state.assigningLockSlot then
            notify("|cff4dff80Nexus:|r click an Echo -- either list -- to assign it to this locked slot.")
        else
            notify("|cff7fff7fNexus:|r cancelled.")
        end
        return state.assigningLockSlot
    end

    function M.ToggleReplacementAssignment(spellId)
        spellId = tonumber(spellId)
        if not spellId then return false end
        if state.replacingSpellId == spellId then
            state.assigningLockSlot = false
            state.replacingSpellId = nil
            notify("|cff7fff7fNexus:|r cancelled.")
        else
            state.assigningLockSlot = true
            state.replacingSpellId = spellId
            notify("|cff4dff80Nexus:|r click an Echo in either list to plan its "
                .. "replacement. Your current one remains in its locked Echo slot. Automatic changes require "
                .. "both Automation and locked-Echo slot management ON, plus the acquired target and safety checks.")
        end
        TouchPresentation()
        return state.assigningLockSlot
    end

    function M.EndAssignment()
        if state.assigningLockSlot then
            state.assigningLockSlot = false
            TouchPresentation()
        end
    end

    function M.ReconcileLocked(lockedBySpell)
        -- A passive reconciliation (an Echo became locked) is not an edit: a
        -- draft a Create already sent stays that draft, so the reconciled
        -- token joins the tokens it was sent under (never a fresh copy).
        -- The same holds for a draft that is as it was saved (NoteDraftSaved).
        local created, saved = state.createdDraft, state.savedDraft
        local before = (created or saved) and CurrentDraftToken() or nil
        state.pending, state.pendingLock, state.fulfilledDraftTargets =
            DraftModel.ReconcileLocked(state.pending, state.pendingLock,
                state.fulfilledDraftTargets, lockedBySpell)
        if before ~= nil then
            local after = CurrentDraftToken()
            if created and created.draftTokens[before] then created.draftTokens[after] = true end
            if saved and saved.tokens[before] then saved.tokens[after] = true end
        end
        TouchPresentation()
    end

    function M.CancelApply(data)
        if data and data.confirmation ~= state.applyConfirmation then return false end
        state.applyConfirmation = nil
        state.applyRetry = nil
        state.candidateApplyToken = nil
        return true
    end

    -- The editor is closing, or loading something else, while a save the
    -- player already confirmed still waits for the server's spacing: that save
    -- is cancelled, as before, and now says so (it vanished without a word,
    -- and the Wishlist was simply not saved). A cancel with nothing waiting,
    -- and the confirmation's own Cancel, stay silent.
    function M.CancelWaitingApply()
        local waiting = state.applyRetry ~= nil
        M.CancelApply()
        if waiting then
            notify("|cffff6060Nexus:|r Save cancelled: the editor changed. Review and save again.")
        end
        return waiting
    end

    function M.ResetNewWishlistDraft()
        M.CancelApply()
        -- A new draft or another context: no earlier save describes it, and
        -- an earlier Create no longer stands for it (New, Copy, Import).
        state.saveResult = nil
        state.createdDraft = nil
        NewDraftIdentity()
        state.editingContext = nil
        state.createTargetContext = nil
        state.destinationOrigin = "reset"
        -- Assignment actions as this new draft begins (see TryApply).
        state.draftActions = Adapter and Adapter.AssignmentActionSnapshot
            and Adapter.AssignmentActionSnapshot() or nil
        state.awaitingWishlist = nil
        state.pending = {}
        state.pendingLock = {}
        state.fulfilledDraftTargets = {}
        state.scrollOffset = 0
        state.pickOffset = 0
        state.pendingLoadoutOpen = nil
        state.pendingSeeded = true
        state.currentLockKey = 0
        state.currentDesignTargets={}
        state.candidateContext = nil
        state.candidateApplyToken = nil
        state.applyRetry = nil
        -- Locked-slot assign mode arms the next catalogue click of the draft
        -- it was started in; it does not carry into another draft.
        state.assigningLockSlot, state.replacingSpellId = false, nil
        TouchPresentation()
    end

    function M.BeginCandidate(candidate)
        if type(candidate) == "table" and candidate.evidenceKind ~= nil then
            local evidence = Nexus and Nexus.CandidateEvidence
            if not (evidence and type(evidence.Validate) == "function") then
                notify("|cffff6060Nexus:|r Copy unavailable: record validation is unavailable.")
                return nil, "record validation is unavailable"
            end
            local current, validationReason = evidence.Validate(candidate)
            if not current then
                local reason = BoundedReason(validationReason,
                    "record evidence changed")
                notify("|cffff6060Nexus:|r Copy unavailable: " .. reason .. ".")
                return nil, reason
            end
            local catalog = Catalog()
            local lockedBySpell = LockedBySpell()
            local prepared, reason = DraftModel.NormalizeCandidateEvidence(
                current.ordinaryEchoes, current.lockedEchoes, {
                    catalog=catalog,
                    lockedBySpell=lockedBySpell,
                })
            if not prepared then
                notify("|cffff6060Nexus:|r Copy unavailable: "
                    .. BoundedReason(reason, "record evidence is ambiguous") .. ".")
                return nil, reason
            end
            M.ResetNewWishlistDraft()
            state.destinationOrigin = "copy"
            state.pendingSeeded = true
            state.pending = prepared.pending
            state.pendingLock = prepared.pendingLock
            state.fulfilledDraftTargets = prepared.fulfilledTargets
            metrics = prepared.metrics
            state.currentLockKey = (Adapter and Adapter.WishlistKey
                and Adapter.WishlistKey(current.ordinaryEchoes)) or 0
            state.candidateSerial = state.candidateSerial + 1
            state.candidateContext = {
                serial=state.candidateSerial,
                sourceIdentity=tostring(current.sourceIdentity or ""),
                sourceRevision=tostring(current.sourceRevision or ""),
                evidenceToken=tostring(current.evidenceToken or ""),
                validate=current.validate,
            }
            PublishLoadMetrics()
            return DraftModel.TrimName(current.title)
        end
        M.ResetNewWishlistDraft()
        state.destinationOrigin = "copy"
        state.pendingSeeded = true
        M.LoadPendingEchoes(type(candidate) == "table" and candidate.echoes or {})
        return type(candidate) == "table" and DraftModel.TrimName(candidate.title) or ""
    end

    -- Whether a Wishlist identity is the first-run plan: the same assignment
    -- identity; the content key when neither has one.
    local function IsFirstRunPlan(identity)
        local root = Store.State and Store.State()
        local first = type(root) == "table" and root.firstRunWishlist
        if type(first) ~= "table" or type(identity) ~= "table" then return false end
        if identity.assignmentId ~= nil or first.assignmentId ~= nil then
            return first.assignmentId == identity.assignmentId
        end
        return identity.key ~= nil and first.key == identity.key
    end

    function M.BeginWishlist(wishlist, loadoutSlot, selectedToken)
        M.CancelApply()
        -- Validated before anything of the current draft is cleared: a refused
        -- open keeps that draft, its result and the destination it captured,
        -- so it is never re-admitted as a different (copy-named) Create.
        if type(wishlist) ~= "table" or type(wishlist.echoes)~="table" then
            notify("|cffff6060Nexus:|r Associated wishlist data is unavailable.")
            return false
        end
        -- The selected record's identity, from its own name and content, before
        -- any resolution below can replace it (the editor passes the one it took
        -- when the selection was made).
        if selectedToken == nil and tonumber(wishlist.slot) and Adapter
            and Adapter.ServerWishlistTokenFor then
            selectedToken = Adapter.ServerWishlistTokenFor(tostring(wishlist.name or ""), wishlist.echoes)
        end
        if Adapter and type(Adapter.ResolveWishlistEvidence) == "function"
            and (wishlist.lockEvidenceStatus == "unavailable"
                or wishlist.evidenceSource == "verified-active"
                or DraftModel.EchoListTotal(wishlist.echoes or {}) > MAX_WISHLIST_ECHOES) then
            local resolved, status, _, reason = Adapter.ResolveWishlistEvidence(wishlist)
            if status ~= "actionable" then
                notify("|cffff9040Nexus:|r " .. tostring(reason
                    or "Wishlist identity found; awaiting authoritative locked-Echo evidence") .. ".")
                return false
            end
            wishlist = resolved
        end
        if wishlist.lockEvidenceStatus == "unavailable"
            or (tonumber(wishlist.lockEvidenceVersion) ~= 1
                and DraftModel.EchoListTotal(wishlist.echoes or {})
                    > MAX_WISHLIST_ECHOES) then
            notify("|cffff9040Nexus:|r Wishlist identity found; awaiting authoritative lock evidence before editing.")
            return false
        end
        state.saveResult = nil
        state.candidateContext = nil
        state.candidateApplyToken = nil
        state.applyRetry = nil
        state.createTargetContext = nil
        state.awaitingWishlist = nil
        state.pendingSeeded = true
        state.assigningLockSlot, state.replacingSpellId = false, nil
        -- The Saved Build this editor is opened for: its identity and its
        -- name are taken from ONE read of its slot, made here. The caller's
        -- name can be older than that read (a Journal chooser left open over
        -- a slot that was saved over or filled since), and a name from one
        -- Saved Build must never stand beside the identity of another. So a
        -- name the caller supplied is replaced by the name of the row the
        -- identity is taken from. Without a readable Saved Build there (empty
        -- or unreadable) no identity is captured and the caller's name is
        -- kept until one is (M._BindReadableSavedBuild). A caller that
        -- supplied no name keeps none: the destination is then named from
        -- its slot whenever it is described (DestinationDescriptor).
        local boundName, boundIdentity = tostring(wishlist.loadoutName or ""), nil
        if tonumber(loadoutSlot) and Adapter and type(Adapter.SavedBuildIdentity) == "function" then
            local slots = Adapter.Slots and Adapter.Slots()
            local row = type(slots) == "table" and type(slots.bySlot) == "table"
                and slots.bySlot[tonumber(loadoutSlot)] or nil
            boundIdentity = type(row) == "table"
                and Adapter.SavedBuildIdentity(tonumber(loadoutSlot), row) or nil
            if boundIdentity and boundName ~= "" then
                boundName = tostring(row.name or "")
                if boundName == "" then boundName = "Saved Build " .. tostring(tonumber(loadoutSlot)) end
            end
        end
        state.editingContext = {
            slot = tonumber(wishlist.slot),
            name = tostring(wishlist.name or "Wishlist"),
            key = wishlist.key,
            assignmentId=wishlist.assignmentId,
            loadoutSlot = tonumber(loadoutSlot),
            loadoutName = boundName,
            -- Which Saved Build that slot holds now (its name and contents,
            -- GameAdapter.SavedBuildIdentity; nil when it is empty or
            -- unreadable): a save that would newly assign this Wishlist to it
            -- must find the same one there (M._SavedBuildChanged).
            savedBuildIdentity = boundIdentity,
            -- What that Saved Build and the first-run plan hold now: a save
            -- does not undo a choice made after this (see TryApply).
            boundAssignment = tonumber(loadoutSlot) and Adapter
                and Adapter.LoadoutAssignmentToken
                and Adapter.LoadoutAssignmentToken(loadoutSlot) or nil,
            boundFirstRun = tonumber(loadoutSlot) and Adapter
                and Adapter.FirstRunToken and Adapter.FirstRunToken() or nil,
            -- Assignment actions as the editor opens, and the destination its
            -- save assigns: the Saved Build, the first-run plan when this is
            -- that plan, or none.
            boundActions = Adapter and Adapter.AssignmentActionSnapshot
                and Adapter.AssignmentActionSnapshot() or nil,
        }
        state.editingContext.destination = tonumber(loadoutSlot)
            or (IsFirstRunPlan(wishlist) and "first" or nil)
        -- The selected record's identity is what a save may overwrite, plus every
        -- state this editor later uploads. It is never taken from the slot service:
        -- a slot that already shows something else when the editor opens is a
        -- contradiction, and the binding is marked so that a later reading equal
        -- to the selection cannot restore it (see StaleServerSlot). A slot that
        -- cannot be read now is unknown, not a contradiction. An adapter that
        -- cannot name slot identities binds nothing and keeps the earlier behavior.
        if tonumber(state.editingContext.slot) and Adapter
            and Adapter.ServerWishlistSlotToken then
            local accepted = {}
            if selectedToken then accepted[selectedToken] = true end
            state.editingContext.mirrorTokens = accepted
            local current = Adapter.ServerWishlistSlotToken(state.editingContext.slot)
            if current ~= nil and not accepted[current] then
                state.editingContext.slotContradicted = true
            end
        end
        M.LoadPendingEchoes(wishlist.echoes or {}, false,
            wishlist.designTargets, wishlist.orBetterIds, wishlist.name,
            wishlist.slot, wishlist.orBetterResolved)
        NoteDraftSaved()
        return true
    end

    function M.SelectLoadout(slot)
        slot = tonumber(slot)
        if not slot then return false, "invalid" end
        local slots = Adapter and Adapter.Slots and Adapter.Slots()
        local row = slots and slots.bySlot and slots.bySlot[slot]
        local name = row and tostring(row.name or "") or ""
        if name == "" then name = "Saved Build " .. tostring(slot) end
        local linked = Adapter and Adapter.GetLoadoutWishlist
            and Adapter.GetLoadoutWishlist(slot)
        if linked then
            linked.loadoutName = name
            return M.BeginWishlist(linked, slot), "wishlist"
        end
        local pending, evidenceState, key
        if Adapter and Adapter.GetLoadoutWishlistState then
            pending, evidenceState, key = Adapter.GetLoadoutWishlistState(slot)
        end
        M.ResetNewWishlistDraft()
        -- The Saved Build itself is captured with its slot and name, from the
        -- same row (nil for an empty or missing one): see M._SavedBuildChanged.
        state.createTargetContext = {loadoutSlot = slot, loadoutName = name,
            savedBuildIdentity = type(row) == "table" and Adapter
                and type(Adapter.SavedBuildIdentity) == "function"
                and Adapter.SavedBuildIdentity(slot, row) or nil}
        if evidenceState == "evidence-pending" and type(pending) == "table"
            and type(key) == "string" and key ~= "" then
            state.awaitingWishlist = {
                loadoutSlot=slot,loadoutName=name,key=key,
                revision=WishlistPresentationRevision(),
            }
        end
        return true, "new"
    end

    function M.BeginNewWishlist()
        M.ResetNewWishlistDraft()
        local slots = Adapter and Adapter.Slots and Adapter.Slots()
        -- The selected Saved Build, as the Journal names it. A new plan's
        -- destination is fixed here, as the draft begins (with draftActions);
        -- a later change of selection never retargets it.
        local active = M.SelectedSavedBuild(slots) or 0
        local maxSlots = slots and (tonumber(slots.maxSlots) or 5) or 5
        local activeRow = slots and slots.bySlot and slots.bySlot[active]
        if active >= 1 and active <= maxSlots and activeRow
            and type(activeRow.echoes) == "table" and #activeRow.echoes > 0 then
            local name = tostring(activeRow.name or "")
            if name == "" then name = "Saved Build " .. tostring(active) end
            -- The Saved Build itself is captured with its slot and name, from
            -- the same row: see M._SavedBuildChanged.
            state.createTargetContext = {loadoutSlot = active, loadoutName = name,
                savedBuildIdentity = Adapter and type(Adapter.SavedBuildIdentity) == "function"
                    and Adapter.SavedBuildIdentity(active, activeRow) or nil}
        end
        -- Display-only origin, from the slots this begin already read: slot
        -- data not loaded is unknown, and so is a Saved Build those slots
        -- positively identify (the selected one, else the native active slot
        -- when it is a whole number in 1..declared) whose row is absent:
        -- missing data is no first-run proof. Otherwise no populated Saved
        -- Build was selected, the first-run case of the Journal's rule. No
        -- branch or destination changes here.
        if not state.createTargetContext then
            local origin = "firstRun"
            if type(slots) ~= "table" or slots.activeKnown == false then
                origin = "unknown"
            else
                local native = tonumber(slots.activeSlot)
                local slot = (active >= 1 and active <= maxSlots) and active
                    or (native and native >= 1 and native <= maxSlots
                        and native == math.floor(native)) and native or nil
                local rows = slots.bySlot
                local row = slot and type(rows) == "table" and rows[slot] or nil
                if slot and type(row) ~= "table" then origin = "unknown" end
            end
            state.destinationOrigin = origin
        end
    end

    -- Preparing is read-only, including an existing save confirmation. The
    -- returned closure owns detached inputs and can install at most once.
    -- A later edit/context/confirmation makes it stale before any reset.
    function M.PrepareNewExactDraft(draft, alternatives)
        local detached, why, captured = ValidatePlanDraft(draft, alternatives, Catalog())
        if not detached then return nil, why end
        local adapter = Adapter
        local pending, locked, fulfilled = state.pending, state.pendingLock, state.fulfilledDraftTargets
        local editing, target, candidate = state.editingContext, state.createTargetContext, state.candidateContext
        local awaiting, opening = state.awaitingWishlist, state.pendingLoadoutOpen
        local confirmation, retry = state.applyConfirmation, state.applyRetry
        local token, consumed = CurrentDraftToken(), false
        local replaces = not DraftUntouched() or state.editingContext ~= nil
            or state.createTargetContext ~= nil or state.candidateContext ~= nil
            or state.awaitingWishlist ~= nil or confirmation ~= nil or retry ~= nil
        return {replaces=replaces, Install=function()
            if consumed or adapter ~= Adapter or pending ~= state.pending
                or locked ~= state.pendingLock or fulfilled ~= state.fulfilledDraftTargets
                or editing ~= state.editingContext or target ~= state.createTargetContext
                or candidate ~= state.candidateContext or awaiting ~= state.awaitingWishlist
                or opening ~= state.pendingLoadoutOpen
                or token ~= CurrentDraftToken() or confirmation ~= state.applyConfirmation
                or retry ~= state.applyRetry then return false, "EDITOR_CHANGED" end
            local ready, reason = ValidatePlanDraft(detached, captured, Catalog())
            if not ready then return false, reason end
            M.BeginNewWishlist()
            state.pending = ready.pending
            state.pendingLock = ready.pendingLock
            state.fulfilledDraftTargets = ready.fulfilledTargets
            consumed = true
            return true
        end}
    end

    function M.BeginShow()
        local slots = Adapter and Adapter.Slots and Adapter.Slots()
        local active = M.SelectedSavedBuild(slots) or 0
        -- The Saved Builds the server declares (Slots() uses 5 when it
        -- declares nothing), not a fixed five.
        local maxSlots = slots and (tonumber(slots.maxSlots) or 5) or 5
        if active >= 1 and active <= maxSlots then
            local ok, mode = M.SelectLoadout(active)
            return ok, mode, mode == "new"
        end
        local firstRun = Adapter and Adapter.GetFirstRunWishlist
            and Adapter.GetFirstRunWishlist()
        if firstRun then
            return M.BeginWishlist(firstRun, nil), "wishlist", false
        end
        M.ResetNewWishlistDraft()
        -- Display-only origin, from the slots this begin already read, by
        -- the same predicate as BeginNewWishlist (a selected slot cannot
        -- reach here, so only the native active slot can identify one).
        local origin = "firstRun"
        if type(slots) ~= "table" or slots.activeKnown == false then
            origin = "unknown"
        else
            local native = tonumber(slots.activeSlot)
            local slot = (active >= 1 and active <= maxSlots) and active
                or (native and native >= 1 and native <= maxSlots
                    and native == math.floor(native)) and native or nil
            local rows = slots.bySlot
            local row = slot and type(rows) == "table" and rows[slot] or nil
            if slot and type(row) ~= "table" then origin = "unknown" end
        end
        state.destinationOrigin = origin
        return true, "new", false
    end

    -- The renderer calls this from its existing half-second refresh ticker.
    -- Until the bounded Wishlist revision changes this reads one scalar only;
    -- it never repeats catalog, slot, or candidate traversal on the warm path.
    function M.RefreshWishlistEvidence(nameText)
        local awaiting = state.awaitingWishlist
        if not awaiting then return false end
        local revision = WishlistPresentationRevision()
        if revision == awaiting.revision then return false end
        awaiting.revision = revision

        -- Never replace a draft the player has started while evidence was
        -- pending. Any typed name or Echo edit converts the view into an
        -- intentional new Wishlist and retires the automatic promotion.
        if tostring(nameText or "") ~= "" or not DraftUntouched() then
            state.awaitingWishlist = nil
            return false
        end
        if not (Adapter and Adapter.GetLoadoutWishlistState) then return false end
        local candidate, evidenceState, key =
            Adapter.GetLoadoutWishlistState(awaiting.loadoutSlot)
        if evidenceState ~= "actionable" or key ~= awaiting.key
            or type(candidate) ~= "table" then
            if evidenceState == "association-mismatch"
                or evidenceState == "invalid-schema" then
                state.awaitingWishlist = nil
            end
            return false
        end
        candidate.loadoutName = awaiting.loadoutName
        local name = tostring(candidate.name or "Wishlist")
        if not M.BeginWishlist(candidate, awaiting.loadoutSlot) then return false end
        return true, name
    end

    function M.CandidateAssignment(candidate)
        if type(candidate) ~= "table" then return nil, nil end
        local slots = Adapter and Adapter.Slots and Adapter.Slots()
        if not slots then return nil, nil end
        local active = tonumber(slots.activeSlot)
        local maxSlots = tonumber(slots.maxSlots) or 5
        local fallbackSlot, fallbackName
        for slotId, row in pairs(slots.bySlot or {}) do
            slotId = tonumber(slotId)
            if slotId and slotId >= 1 and slotId <= maxSlots and row
                and type(row.echoes) == "table" and #row.echoes > 0 then
                local linked = Adapter.GetLoadoutWishlist
                    and Adapter.GetLoadoutWishlist(slotId)
                local exact=linked and candidate.assignmentId and linked.assignmentId==candidate.assignmentId
                if linked and (exact or (not candidate.assignmentId
                    and ((candidate.key and linked.key==candidate.key)
                        or (candidate.slot and tonumber(linked.slot)==tonumber(candidate.slot))))) then
                    local name = tostring(row.name or "")
                    if name == "" then name = "Saved Build " .. tostring(slotId) end
                    if slotId == active then return slotId, name end
                    fallbackSlot = fallbackSlot or slotId
                    fallbackName = fallbackName or name
                end
            end
        end
        return fallbackSlot, fallbackName
    end

    function M.AssociateCandidate(candidate)
        local slots = Adapter and Adapter.Slots and Adapter.Slots()
        local active = slots and tonumber(slots.activeSlot) or 0
        local maxSlots = slots and (tonumber(slots.maxSlots) or 5) or 5
        if active >= 1 and active <= maxSlots then
            if not (Adapter and type(Adapter.SetLoadoutWishlist) == "function") then
                return false, "loadout association unavailable", active, false
            end
            local ok, err = Adapter.SetLoadoutWishlist(
                active, candidate and candidate.slot, candidate)
            if ok then
                TouchPresentation()
                return ok, err, active, false
            end
            if M._RecordSwitchRefusal then M._RecordSwitchRefusal("associate wishlist", "ASSOCIATION_REFUSED", {
                detail = err or "wishlist association failed",
                key = candidate and candidate.key or nil,
                loadoutSlot = active,
                mirrorSlot = candidate and candidate.slot or nil,
            }) end
            return ok, err or "wishlist association failed", active, false
        end
        if active == 0 then
            if not (Adapter and type(Adapter.SetFirstRunWishlist) == "function") then
                return false, "first-run association unavailable", nil, true
            end
            local ok, err = Adapter.SetFirstRunWishlist(
                candidate and candidate.slot, candidate)
            if ok then
                TouchPresentation()
                return ok, err, nil, true
            end
            if M._RecordSwitchRefusal then M._RecordSwitchRefusal("associate wishlist", "ASSOCIATION_REFUSED", {
                detail = err or "first-run association unavailable",
                key = candidate and candidate.key or nil,
                mirrorSlot = candidate and candidate.slot or nil,
            }) end
            return ok, err or "first-run association unavailable", nil, true
        end
        -- The active Saved Build is outside the configured range: the same
        -- refusal a player sees when switching, and it is retained too.
        if M._RecordSwitchRefusal then M._RecordSwitchRefusal("associate wishlist", "ASSOCIATION_REFUSED", {
            detail = "invalid active loadout",
            key = candidate and candidate.key or nil,
            loadoutSlot = active,
            mirrorSlot = candidate and candidate.slot or nil,
        }) end
        return false, "invalid active loadout", active, false
    end

    function M.LoadImported(parsed, chosenName)
        if not parsed or type(parsed.entries) ~= "table" or #parsed.entries == 0 then
            return false, nil, 0, "imported Echo evidence is unavailable"
        end
        local ordinary, locked = {}, {}
        for _, echo in ipairs(parsed.entries) do
            if type(echo) ~= "table"
                or (echo.locked ~= nil and type(echo.locked) ~= "boolean") then
                return false, nil, 0, "imported Echo evidence is invalid"
            end
            local target = echo.locked == true and locked or ordinary
            target[#target + 1] = echo
        end
        local prepared, why = DraftModel.NormalizeCandidateEvidence(
            ordinary, locked, {catalog=Catalog(),lockedBySpell=LockedBySpell()})
        if not prepared then return false, nil, 0, why end

        -- Only a fully representable typed draft may replace the current one.
        -- BeginNewWishlist owns the association/reset boundary; the prepared
        -- ordinary and locked pools are installed together afterward.
        M.BeginNewWishlist()
        state.pending = prepared.pending
        state.pendingLock = prepared.pendingLock
        state.fulfilledDraftTargets = prepared.fulfilledTargets
        state.pendingSeeded = true
        state.scrollOffset = 0
        state.pickOffset = 0
        metrics = prepared.metrics
        PublishLoadMetrics()
        TouchPresentation()
        return true, DraftModel.TrimName(chosenName), #parsed.entries
    end

    function M.ExportEntries()
        local locked = TrustedLockedProjection()
        local lockedBySpell = locked and locked.bySpell or {}
        local catalog = Adapter and Adapter.LockedOwned
            and Adapter.Catalog and Adapter.Catalog() or nil
        local planned = DraftModel.ExportEntries(state.pending, state.pendingLock,
            {}, catalog, state.fulfilledDraftTargets)
        local L = Nexus.Localization
        local orBetterNote = M.HasOrBetter()
            and L.Text("wishlist.status.export_or_better_omitted") or nil
        local function CombineNotes(first, second)
            if first and second then return first .. ". " .. second end
            return first or second
        end
        -- A design may intentionally differ from current permanent ownership.
        -- Do not append unrelated owned locks to its explicit target set: that
        -- corrupts the exported role split (and can exceed the six-copy limit).
        for _, echo in ipairs(planned) do
            if echo.locked == true then return planned, orBetterNote end
        end
        -- A plan without locked targets carries the current locked Echoes as
        -- its locked rows only while their copies fit the six locked target
        -- copies a plan (and an EBH1 code) holds. Above that the ordinary plan
        -- is exported without them; the second value says so.
        local held = 0
        for _, copies in pairs(lockedBySpell) do held = held + (tonumber(copies) or 0) end
        if held > MAX_LOCK_SLOTS then
            -- Display only (the export dialog's prompt and its chat line):
            -- the reviewed seam's text, looked up now.
            local excessNote = L.Format("wishlist.status.export_locked_excess",
                {held = L.Count(held), max = L.Count(MAX_LOCK_SLOTS)})
            return planned, CombineNotes(excessNote, orBetterNote)
        end
        return DraftModel.ExportEntries(state.pending, state.pendingLock,
            lockedBySpell, catalog, state.fulfilledDraftTargets), orBetterNote
    end

    -- An exported code carries this name verbatim, and it is copied out of an
    -- edit box, so it is normalised here as well as where a name is accepted.
    -- The name box, an edit of an existing wishlist and the adapter record are
    -- three separate sources; a rule applied to only one of them is not a rule.
    function M.ExportName(nameText)
        if state.editingContext then
            return DraftModel.TrimName(state.editingContext.name)
        end
        if nameText ~= nil then return DraftModel.TrimName(nameText) end
        if Adapter and Adapter.Wishlist and Adapter.Wishlist() then
            return DraftModel.TrimName(Adapter.Wishlist().name)
        end
        return "Nexus"
    end

    local function PrepareLockDesignTargets()
        local existing = LockDesignTargets()
        local lockedBySpell = LockedBySpell()
        local catalog = Catalog()
        local fresh, reason = DraftModel.PlanLockCommit(state.pending, state.pendingLock,
            state.fulfilledDraftTargets,
            state.candidateContext and {} or existing, lockedBySpell, catalog)
        if not fresh then
            state.applyRetry = nil
            notify("|cffff6060Nexus:|r Not saved: the locked-target design is invalid or no longer "
                .. "matches the Echo catalog. Nothing was uploaded or assigned; your edits are kept. "
                .. "Review the locked targets before saving again.")
            return nil, reason or "invalid_locked_design"
        end
        return {targets=fresh,lockedBySpell=lockedBySpell,catalog=catalog}
    end

    local function CommitLockDesignTargets(echoes, prepared)
        -- Use the exact design and catalog validated before this upload. A
        -- second planning pass after it could silently turn a changed or
        -- invalid design into an empty assignment.
        local fresh, lockedBySpell = prepared.targets, prepared.lockedBySpell
        local nextKey = (Adapter and Adapter.WishlistKey
            and Adapter.WishlistKey(echoes)) or 0
        local committed, commitReason = UpdateStoreState(function(character)
            -- Preserve legacy plans. New saves carry their own complete design
            -- on the durable assignment; equal rolled contents are not an ID.
            -- An empty design needs no bucket: absent reads as empty.
            if next(fresh) ~= nil then
                character.lockDesignTargetsBySlot =
                    character.lockDesignTargetsBySlot or {}
                if character.lockDesignTargetsBySlot[nextKey]==nil then
                    character.lockDesignTargetsBySlot[nextKey] = fresh
                end
            end
        end)
        if not committed then return false, commitReason or "local_state_unavailable" end
        if Adapter and type(Adapter.RememberWishlistRoles)=="function" then
            -- Do not append arbitrary currently-owned locks. Only this user's
            -- explicit design belongs to the saved plan's role evidence.
            local designed=DraftModel.ExportEntries(state.pending,state.pendingLock,
                {},prepared.catalog,state.fulfilledDraftTargets)
            local hasLocked=false
            for _,echo in ipairs(designed) do
                echo.locked=echo.locked==true
                if echo.locked then hasLocked=true end
            end
            if hasLocked then
                local saved,why,code=Adapter.RememberWishlistRoles(designed)
                -- A full history removes nothing and adds nothing. This plan's
                -- design is already stored above and goes on its assignment,
                -- so the save goes on and says so; stopping here left the
                -- Wishlist uploaded and unassigned. Any other refusal stops it.
                if not saved and code=="limit" then notify("|cffffd200Nexus:|r "..tostring(why))
                elseif not saved then return false,why end
            end
        end
        state.currentLockKey = nextKey
        state.currentDesignTargets=fresh
        state.fulfilledDraftTargets = {}
        for id, value in pairs(fresh) do
            local copies = DraftModel.TargetCopies(value, id)
            if copies and (tonumber(lockedBySpell[id]) or 0) >= copies then
                state.fulfilledDraftTargets[id] = value
            end
        end
        return true,nil,fresh
    end

    -- Whether a save without a loadout context belongs to the first-run
    -- plan. An opened existing Wishlist does only when it is that plan (same
    -- assignment identity; the content key when neither has one): saving
    -- another Wishlist never takes over the first-run target. A new plan
    -- does when the first-run plan is the current target by the Echo
    -- Journal's rule (no selected Saved Build, M.SelectedSavedBuild, or an
    -- empty one; see ui/JournalTab.lua). Slot data that is not loaded yet
    -- proves neither; the second result then says so.
    local function FirstRunOwnsSave()
        local context = state.editingContext
        if context then return IsFirstRunPlan(context) end
        local slots = Adapter and Adapter.Slots and Adapter.Slots()
        if type(slots) ~= "table" or slots.activeKnown == false then return false, true end
        local active = M.SelectedSavedBuild(slots) or 0
        local maxSlots = tonumber(slots.maxSlots) or 5
        local row = slots.bySlot and slots.bySlot[active]
        local populated = row and type(row.echoes) == "table" and #row.echoes > 0
        return active < 1 or active > maxSlots or not populated
    end

    -- A save stamps a new assignment identity on the plan it updated. The
    -- open editor still holds that same plan, so its binding follows the new
    -- identity (and, for a Saved Build, what it now holds): the next save in
    -- this session is proven by the unchanged checks. The first-run binding
    -- stays as it was at open. A new plan (no editing context) is not bound.
    -- Of the assignment actions, the editor adopts exactly the tokens its own
    -- save installed (AdoptActions); nothing else that happened since it
    -- opened.
    local function AdoptActions(bound, installed)
        if type(bound) ~= "table" or type(installed) ~= "table" then return end
        bound.tokens = bound.tokens or {}
        for destination, token in pairs(installed) do bound.tokens[destination] = token end
    end

    local function RebindAfterSave(assignmentId, key, installed)
        local context = state.editingContext
        if context and assignmentId ~= nil then
            context.assignmentId = assignmentId
            if key ~= nil then context.key = key end
            if context.loadoutSlot and Adapter.LoadoutAssignmentToken then
                context.boundAssignment = Adapter.LoadoutAssignmentToken(context.loadoutSlot)
            end
            AdoptActions(context.boundActions, installed)
        end
    end

    -- The destination this save would assign and the actions bound for it:
    -- an opened Wishlist's own; a new plan's Saved Build, or the first-run
    -- plan by the Echo Journal's rule (bound when the draft began).
    local function SaveDestination()
        local context = state.editingContext
        if context then return context.destination, context.boundActions end
        if state.createTargetContext then
            return state.createTargetContext.loadoutSlot, state.draftActions
        end
        if FirstRunOwnsSave() then return "first", state.draftActions end
        return nil
    end

    -- What a save of this draft would assign, as the editor captured it, for
    -- confirmations and the save result: the opened Wishlist's Saved Build or
    -- first-run binding, a new plan's Saved Build fixed as the draft began,
    -- else the first-run plan by the Journal's rule (FirstRunOwnsSave). Never
    -- a Saved Build selected later and never slot 1 by default; slot data
    -- that is not loaded is "unknown". A description only: TryApply decides.
    local function DestinationDescriptor()
        local context = state.editingContext
        -- The captured slot's name; when none was captured (an editor opened
        -- without one), that same slot's name as the server lists it. Never
        -- another slot's.
        local function Named(slot, name)
            name = tostring(name or "")
            if name == "" then
                local slots = Adapter and Adapter.Slots and Adapter.Slots()
                local row = type(slots) == "table" and slots.bySlot and slots.bySlot[slot]
                name = type(row) == "table" and tostring(row.name or "") or ""
            end
            return {kind = "savedBuild", slot = slot, name = name ~= "" and name or nil}
        end
        if context then
            local slot = tonumber(context.loadoutSlot)
            if slot then
                local described = Named(slot, context.loadoutName)
                described.bound = true
                return described
            end
            if context.destination == "first" then
                return {kind = "firstRun", character = CharacterName(), bound = true}
            end
            return {kind = "none", reason = "unboundPlan"}
        end
        local target = state.createTargetContext
        if target and tonumber(target.loadoutSlot) then
            return Named(tonumber(target.loadoutSlot), target.loadoutName)
        end
        local firstRun, unloaded = FirstRunOwnsSave()
        if firstRun then return {kind = "firstRun", character = CharacterName()} end
        if unloaded then return {kind = "unknown", reason = "notLoaded"} end
        return {kind = "none", reason = "noDestination"}
    end

    function M.SaveDestinationDescriptor() return DestinationDescriptor() end

    -- Whether an opened Wishlist is the plan its bound Saved Build holds (a
    -- read of the saved assignment): the same assignment identity; else, for a
    -- record that names its server Wishlist, that same server slot; else (a
    -- record kept without one) the same contents under the same name. Its save
    -- then only refreshes that same assignment. A Wishlist opened for a Saved
    -- Build that holds another plan or none is not: saving it with Save &
    -- assign makes it that Saved Build's Wishlist. (An assignment changed
    -- after the editor bound it refuses the save anyway: TryApply.)
    local function SameBoundPlan(context)
        local loadoutSlot = type(context) == "table" and tonumber(context.loadoutSlot) or nil
        if not loadoutSlot then return false end
        local root = Store.State and Store.State()
        local links = type(root) == "table" and root.loadoutWishlists or nil
        local record = type(links) == "table" and links[loadoutSlot] or nil
        if type(record) ~= "table" then
            -- The oldest shape: a bare server slot number.
            return tonumber(record) ~= nil and tonumber(record) == tonumber(context.slot)
        end
        if context.assignmentId ~= nil and record.assignmentId == context.assignmentId then return true end
        if tonumber(record.slot) then return tonumber(record.slot) == tonumber(context.slot) end
        return type(record.key) == "string" and record.key ~= "" and record.key == context.key
            and tostring(record.name or "") == tostring(context.name or "")
    end

    -- An opened Wishlist whose save would assign it to the Saved Build the
    -- editor opened it for (Save & assign); false for one already assigned
    -- there, the first-run plan and an unbound Wishlist (Save changes).
    function M.SaveAssignsOpened()
        local context = state.editingContext
        return context ~= nil and tonumber(context.loadoutSlot) ~= nil and not SameBoundPlan(context)
    end

    -- The destination a Save & assign of this draft writes: a new plan's
    -- captured Saved Build or first-run target (DestinationDescriptor), else
    -- nil. An opened plan has no assignment to choose: its save keeps the one
    -- it already has (or none).
    local function AssignTarget()
        if state.editingContext then return nil end
        local destination = DestinationDescriptor()
        if destination.kind == "savedBuild" or destination.kind == "firstRun" then
            return destination
        end
        return nil
    end

    -- A descriptor's identity for the confirmation binding: what it names, not
    -- how it is worded (a Saved Build's slot, the first-run target, none or not
    -- loaded).
    local function DestinationKey(destination)
        if type(destination) ~= "table" then return "none" end
        if destination.kind == "savedBuild" then
            return "savedBuild:" .. tostring(tonumber(destination.slot) or "?")
        end
        return tostring(destination.kind or "none")
    end

    -- The intent of one attempt: the one its confirmation bound (a spaced
    -- retry keeps it), else the default of this draft (legacy callers).
    local function IntentOf(guard)
        local confirmation = type(guard) == "table" and guard.confirmation or nil
        local intent = type(confirmation) == "table" and confirmation.intent or nil
        if intent == nil and type(guard) == "table" then intent = guard.intent end
        if intent == INTENT.SAVE_CHANGES or intent == INTENT.SAVE_AND_ASSIGN then return intent end
        return AssignTarget() and INTENT.SAVE_AND_ASSIGN or INTENT.SAVE_CHANGES
    end

    -- The destination a confirmation showed (kept by its spaced retry); nil
    -- for the direct payload API, which showed none.
    local function BoundDestinationKey(guard)
        local confirmation = type(guard) == "table" and guard.confirmation or nil
        if type(confirmation) == "table" and confirmation.destinationKey ~= nil then
            return confirmation.destinationKey
        end
        return type(guard) == "table" and guard.destinationKey or nil
    end

    M.INTENT = {SAVE_CHANGES = INTENT.SAVE_CHANGES, SAVE_AND_ASSIGN = INTENT.SAVE_AND_ASSIGN}
    function M.DefaultIntent() return AssignTarget() and INTENT.SAVE_AND_ASSIGN or INTENT.SAVE_CHANGES end
    -- What the editor may offer to assign a new plan to. A captured Saved
    -- Build that holds no Echoes now is not offered: a save assigned to it is
    -- refused before anything is uploaded (EmptyDestination below), so the
    -- editor shows "Create unassigned" alone instead of a primary action that
    -- can only refuse. This is the offer only: DefaultIntent, the checks of
    -- PrepareApply and TryApply and the writers still refuse a save that asks
    -- to assign there, and nothing is ever redirected to the first-run plan.
    -- An adapter that cannot tell is not treated as empty.
    function M.SaveAndAssignTarget()
        local target = AssignTarget()
        if not target then return nil end
        if not state.editingContext and target.kind == "savedBuild" then
            local slot = tonumber(target.slot)
            if slot and Adapter and Adapter.IsLoadoutPopulated and not Adapter.IsLoadoutPopulated(slot) then
                return nil
            end
        end
        return CopyRecord(target)
    end

    -- Whether a write the Store accepted was kept only for this session: the
    -- owner writes a transient, never-saved row while saved data cannot be
    -- written (Store.StateWriteStatus is not "durable"). Returns that mode and
    -- its reason, or nil. A store that cannot tell is not described either way.
    local function SessionOnlyWrite()
        if type(Store.StateWriteStatus) ~= "function" then return nil end
        local ok, status = pcall(Store.StateWriteStatus)
        if not ok or type(status) ~= "table" or status.mode == nil or status.mode == "durable" then
            return nil
        end
        return tostring(status.mode), status.reason ~= nil and tostring(status.reason) or nil
    end

    local function NotSavedChanged(destination)
        local context = state.editingContext or state.createTargetContext
        local named = context and context.loadoutName ~= nil and tostring(context.loadoutName) ~= ""
        local label = named and ("Saved Build '" .. tostring(context.loadoutName) .. "'")
            or (destination == "first" and "the first-run Wishlist")
            or ("Saved Build " .. tostring(destination))
        local L = Nexus.Localization
        local typedLabel = named and L.Format("editor.notify.label_saved_build_named", {name = tostring(context.loadoutName)})
            or (destination == "first" and L.Text("editor.notify.label_first_run"))
            or L.Format("editor.notify.label_saved_build_number", {slot = tostring(destination)})
        notify("|cffffd200Nexus:|r Not saved: " .. label .. " was assigned, unassigned or restored "
            .. "while the editor was open, and that choice is kept. Nothing was uploaded or "
            .. "assigned; your edits are still shown. Close and reopen the editor to edit the "
            .. "current Wishlist.", {key = "editor.notify.assignment_changed_open", args = {destination = typedLabel}})
    end

    -- The numbered Saved Build this save would assign, when it holds no Echoes
    -- now (it can empty while the editor is open). Nothing is uploaded for it:
    -- the assignment would be refused after the upload, or, from an opened
    -- Wishlist, stored unusable while it cleared the first-run plan. The save
    -- is never redirected to the first-run plan; that is the player's choice.
    -- An adapter that cannot tell is not treated as empty.
    local function EmptyDestination()
        local context = state.editingContext or state.createTargetContext
        local loadoutSlot = context and tonumber(context.loadoutSlot)
        if not loadoutSlot or not (Adapter and Adapter.IsLoadoutPopulated) then return nil end
        if Adapter.IsLoadoutPopulated(loadoutSlot) then return nil end
        return loadoutSlot
    end

    local function NotSavedEmptyDestination(loadoutSlot)
        notify("|cffff6060Nexus:|r Not saved: Saved Build " .. tostring(loadoutSlot)
            .. " is empty or not loaded, so this Wishlist cannot be assigned to it. Nothing was uploaded "
            .. "or assigned; your assignments and your edits are kept. Add Echoes to that Saved Build "
            .. "and save again.")
        if M._RecordSwitchRefusal then M._RecordSwitchRefusal("save wishlist", "DESTINATION_EMPTY", {
            detail = "the Saved Build this save would assign is empty",
            loadoutSlot = loadoutSlot,
        }) end
    end

    -- D7 (N-4): a save that would give a numbered Saved Build a NEW Wishlist
    -- is bound to the Saved Build itself, not to its slot number or name.
    -- Returns that slot and the context that captured it, or nil when this
    -- save newly assigns no numbered Saved Build: Save changes of a new plan,
    -- the first-run target, an explicit Save changes that keeps the Saved
    -- Build's own Wishlist, and the save of the Wishlist its Saved Build
    -- already holds. That last one only refreshes an assignment the player
    -- made for that slot; the Saved Build under it changes whenever Auto
    -- saves a finished run there, and that never stops such a save.
    function M._NewlyAssignedSavedBuild(intent, keepsAssignment)
        local context = state.editingContext
        if context then
            local slot = tonumber(context.loadoutSlot)
            if not slot or keepsAssignment or not M.SaveAssignsOpened() then return nil end
            return slot, context
        end
        local target = state.createTargetContext
        local slot = target and tonumber(target.loadoutSlot)
        if not slot or intent ~= INTENT.SAVE_AND_ASSIGN then return nil end
        return slot, target
    end

    -- Whether the Saved Build such a save would newly assign is no longer the
    -- one that was bound: the one its context captured as the editor or the
    -- draft began (slot, name and contents; GameAdapter.SavedBuildIdentity)
    -- and the one its confirmation named when it was offered. A context that
    -- captured none (an empty slot then) is bound by the confirmation alone;
    -- a confirmation that could bind none proves nothing, so it has changed.
    -- The direct payload API shows no confirmation: a context that captured
    -- none leaves it to the existing guards. An adapter that cannot tell is
    -- not treated as changed. Read only; checked before every upload (the
    -- accept and each spaced retry) and again before the assignment writer.
    function M._SavedBuildChanged(intent, keepsAssignment, guard)
        local slot, context = M._NewlyAssignedSavedBuild(intent, keepsAssignment)
        if not slot then return false end
        if not (Adapter and type(Adapter.SavedBuildIdentity) == "function") then return false end
        local captured = context.savedBuildIdentity
        local confirmation = type(guard) == "table" and guard.confirmation or nil
        local confirmed = nil
        if type(confirmation) == "table" then
            confirmed = confirmation.savedBuildIdentity
            if captured == nil and confirmed == nil then return true end
        end
        if captured == nil and confirmed == nil then return false end
        local current = Adapter.SavedBuildIdentity(slot)
        if captured ~= nil and current ~= captured then return true end
        if confirmed ~= nil and current ~= confirmed then return true end
        return false
    end

    -- The refusal for it (the destination-changed notice), after which the
    -- context names and is bound to the Saved Build its slot holds now: the
    -- slot is kept, never another one, and "Review and save again" then
    -- offers a new confirmation for that Saved Build. Nothing is rebound
    -- while the slot is empty or unreadable.
    function M._NotSavedSavedBuildChanged(intent, keepsAssignment)
        notify("|cffff6060Nexus:|r Not saved: the destination named in the confirmation is not the one "
            .. "this editor would use now (the active or selected Saved Build changed). Nothing was uploaded "
            .. "or assigned; your edits are kept. Review and save again.")
        local slot, context = M._NewlyAssignedSavedBuild(intent, keepsAssignment)
        if not slot then return end
        local slots = Adapter and Adapter.Slots and Adapter.Slots()
        local row = type(slots) == "table" and type(slots.bySlot) == "table" and slots.bySlot[slot] or nil
        local identity = type(row) == "table" and Adapter.SavedBuildIdentity(slot, row) or nil
        if not identity then return end
        local name = tostring(row.name or "")
        if name == "" then name = "Saved Build " .. tostring(slot) end
        context.loadoutName, context.savedBuildIdentity = name, identity
    end

    -- D7-S5: a context that captured no Saved Build (its slot was empty,
    -- missing or unreadable then) is bound to the first one read there: its
    -- identity AND its name, from one row, before a confirmation is worded or
    -- a save is recorded. Until then the context held a name that belongs to
    -- no Saved Build now in that slot (the emptied build's name, "Saved Build
    -- N" or the Journal's placeholder). The slot is kept; a context that
    -- already holds an identity is never rebound here (a replacement of a
    -- captured Saved Build stays a refusal, M._SavedBuildChanged); and a
    -- context opened without a name keeps none (it is named from its slot).
    -- Nothing happens while the slot is still empty or unreadable, or for an
    -- adapter that cannot tell.
    function M._BindReadableSavedBuild()
        local context = state.editingContext or state.createTargetContext
        local slot = type(context) == "table" and tonumber(context.loadoutSlot) or nil
        if not slot or context.savedBuildIdentity ~= nil then return end
        if not (Adapter and type(Adapter.SavedBuildIdentity) == "function") then return end
        local slots = Adapter.Slots and Adapter.Slots()
        local row = type(slots) == "table" and type(slots.bySlot) == "table" and slots.bySlot[slot] or nil
        local identity = type(row) == "table" and Adapter.SavedBuildIdentity(slot, row) or nil
        if not identity then return end
        context.savedBuildIdentity = identity
        if tostring(context.loadoutName or "") ~= "" then
            local name = tostring(row.name or "")
            if name == "" then name = "Saved Build " .. tostring(slot) end
            context.loadoutName = name
        end
    end

    -- The server Wishlist slot this save would overwrite, when it no longer
    -- shows what this editor opened or last uploaded: another Wishlist reused
    -- it, it was removed or emptied, or it could not be identified when the
    -- editor opened. Nothing is uploaded for it, and the save is never
    -- redirected to another slot. Returns the slot and "missing" or "replaced".
    -- Updated client (Fable R1): a server Wishlist that refuses Echoes has no
    -- identity token, because the adapter cannot represent it in full (its
    -- refused entries are kept apart on the slot row, `row.refused`). A
    -- missing token is then not "the slot is empty": the adapter's own slot
    -- row says the Wishlist is there and refuses Echoes. A read that fails is
    -- no such proof and keeps the earlier "missing".
    local function RowRefusesEchoes(slot)
        if not (Adapter and type(Adapter.Slots) == "function") then return false end
        local ok, slots = pcall(Adapter.Slots)
        local rows = ok and type(slots) == "table" and slots.bySlot or nil
        local row = type(rows) == "table" and rows[slot] or nil
        return type(row) == "table" and type(row.refused) == "table" and #row.refused > 0
    end

    local function StaleServerSlot()
        local context = state.editingContext
        local slot = context and tonumber(context.slot)
        if not slot or slot < 1 or type(context.mirrorTokens) ~= "table"
            or not (Adapter and Adapter.ServerWishlistSlotToken) then
            return nil
        end
        -- A replacement this binding has seen stays seen: a later reading equal
        -- to the selection does not give the overwrite back. Reopening the
        -- Wishlist is a new selection.
        if context.slotContradicted then return slot, "replaced" end
        local current = Adapter.ServerWishlistSlotToken(slot)
        if current ~= nil and context.mirrorTokens[current] then return nil end
        if current ~= nil then context.slotContradicted = true end
        if current == nil and RowRefusesEchoes(slot) then return slot, "refused" end
        return slot, current == nil and "missing" or "replaced"
    end

    -- Fable R1: the true reason for a Wishlist that refuses Echoes. The editor
    -- holds only its wanted Echoes, so a save from here would send them alone
    -- and remove the refusals. The slot is loaded; reopening it changes
    -- nothing, so no reopen remedy is offered. Nothing is uploaded, assigned
    -- or removed; the server Wishlist, its name and its refusals stay as they are.
    local function NotSavedRefusedEntries(slot)
        notify("|cffff6060Nexus:|r Not saved: server Wishlist slot " .. tostring(slot)
            .. " refuses some Echoes. The Nexus editor shows only its wanted Echoes and cannot keep "
            .. "those refusals, so saving it from Nexus would remove those refusals. Nothing was uploaded "
            .. "or assigned, and your edits are kept. Change this Wishlist in the game's Echo Journal instead.")
        if M._RecordSwitchRefusal then M._RecordSwitchRefusal("save wishlist", "SERVER_SLOT_REFUSED_ENTRIES", {
            detail = "the server Wishlist refuses Echoes the editor cannot represent",
            mirrorSlot = slot,
        }) end
    end

    local function NotSavedStaleSlot(slot, why)
        notify("|cffff6060Nexus:|r Not saved: server Wishlist slot " .. tostring(slot)
            .. " no longer holds the Wishlist this editor opened"
            .. (why == "missing" and " (the slot is empty or not loaded)" or "")
            .. ". Nothing was uploaded or assigned; "
            .. "your edits are kept. Close the editor and open the Wishlist again from the Echo Journal.")
        if M._RecordSwitchRefusal then M._RecordSwitchRefusal("save wishlist", "SERVER_SLOT_STALE", {
            detail = "the server slot no longer shows the opened Wishlist (" .. tostring(why) .. ")",
            mirrorSlot = slot,
        }) end
    end

    -- The plan's design policy at Save, the design rule of LockBudgetRefusal
    -- (WishlistModel DesignCopies): the draft's own final design -- one copy
    -- per lock intent, each queued target's copies, and once each the
    -- fulfilled targets the commit keeps (held, not replaced, not designed
    -- again; PlanLockCommit) -- holds at most six locked target copies. A plan
    -- rule only: occupied records, the live capacity and maxStack do not enter
    -- it. A refusal keeps no retry: a queued upload is discarded with it.
    -- Returns the copies when it refuses.
    local function DesignLimitRefusal()
        local copies = DraftModel.DesignCopies(state.pending, state.pendingLock,
            state.fulfilledDraftTargets, LockedBySpell())
        if copies <= MAX_LOCK_SLOTS then return nil end
        state.applyRetry = nil
        notify(string.format(
            "|cffff6060Nexus:|r Not saved: this plan's locked targets hold %d copies, and a plan "
                .. "designs at most %d locked target copies -- untag one first. Nothing was uploaded "
                .. "or assigned; your edits are kept.", copies, MAX_LOCK_SLOTS))
        return copies
    end

    -- Create admission. A Create is an upload to the create sentinel (server
    -- slot 0); a Save to an opened Wishlist's own slot keeps its behaviour.
    -- One logical Create reaches the host at most once: while an attempt runs
    -- (state.applying, any mode) or a Create waits for the service spacing,
    -- nothing else is admitted, and a draft a Create already sent is refused
    -- under either name it went by (state.createdDraft) until the plan or the
    -- name changes or New, Copy or Import starts another draft.
    local function IsCreate(slot) return (tonumber(slot) or 0) < 1 end

    local function AlreadyCreated(nameKey, requestedKey)
        local created = state.createdDraft
        if not created or created.createTargetContext ~= state.createTargetContext
            or created.draftSerial ~= state.draftSerial
            or not created.draftTokens[CurrentDraftToken()] then
            return nil
        end
        if created.keys[nameKey] or (requestedKey and created.keys[requestedKey]) then
            return created
        end
        return nil
    end

    -- The upload call of a Create began and did not report that nothing was
    -- sent. `settled`: the draft that authorized the call is still the
    -- editor's (same contexts, draft identity and contents), so the draft the
    -- commit leaves (its fulfilled targets may be rewritten) is that draft.
    -- `uncertain`: the call ended in an error, so whether the server received
    -- it is unknown; it still counts as sent (never repeated blindly). The
    -- record names the authorizing draft identity: a draft that replaced it
    -- during the call (New, Copy, Import) is never taken for it, while the
    -- uploaded name still counts as taken.
    local function NoteCreated(trace, name, requested, settled, uncertain)
        local nameKey = DraftModel.NameKey(name)
        if nameKey ~= "" then state.createdNames[nameKey] = true end
        local tokens = {[trace.draftToken] = true}
        if settled then tokens[CurrentDraftToken()] = true end
        state.createdDraft = {
            createTargetContext = trace.createTargetContext,
            draftSerial = trace.draftSerial,
            draftTokens = tokens,
            name = tostring(name or ""),
            keys = {[nameKey] = true,
                [DraftModel.NameKey(requested or name)] = true},
            uncertain = uncertain and true or nil,
        }
    end

    -- Admission refusals, said as what this editor knows: an upload it sent
    -- (and the game accepted), or one whose outcome an error left unknown.
    local function NotAdmitted(reason, name, uncertain)
        if reason == "save_in_progress" then
            notify("|cffffd200Nexus:|r A save is already in progress; this click sends nothing.")
        elseif reason == "save_pending" then
            notify("|cffffd200Nexus:|r This save is already waiting for the server's spacing; the editor sends "
                .. "it when the server is ready and does not start another one.")
        elseif uncertain then
            notify("|cffffd200Nexus:|r '" .. tostring(name) .. "' may already have been sent from this draft "
                .. "(the game reported an error during that upload), so nothing was uploaded again. Check the "
                .. "Wishlist list in the Echo Journal. To create another Wishlist anyway, change the plan or its "
                .. "name, or use New Wishlist.", {key = "editor.notify.maybe_sent", args = {name = tostring(name)}})
        else
            notify("|cffffd200Nexus:|r '" .. tostring(name) .. "' was sent from this draft and the game accepted "
                .. "the upload, so it counts as already created and nothing was uploaded again. To create "
                .. "another Wishlist, change the plan or its name, or use New Wishlist.", {key = "editor.notify.already_created", args = {name = tostring(name)}})
        end
        return reason
    end

    -- The names a player already sees on a Wishlist, as NameKey values: the
    -- server's Wishlist rows (the designed slots, as ReadLiveWishlistCandidates
    -- lists them), retained plans and the first-run plan, and the names this
    -- editor created that the server may not list yet. Read once per Create
    -- action, never on a refresh. The second value is false when the server
    -- list could not be read.
    local function TakenWishlistNames()
        local taken, known = {}, false
        for key in pairs(state.createdNames) do taken[key] = true end
        local function Take(name)
            local key = DraftModel.NameKey(name)
            if key ~= "" then taken[key] = true end
        end
        local slots = Adapter and Adapter.Slots and Adapter.Slots()
        if type(slots) == "table" and type(slots.bySlot) == "table" then
            known = true
            local maxSlots = tonumber(slots.maxSlots) or 5
            for slot, row in pairs(slots.bySlot) do
                if type(row) == "table" and (row.verified == false
                    or (tonumber(row.slot) or tonumber(slot) or 0) > maxSlots) then
                    Take(row.name)
                end
            end
        end
        local root = Store.State and Store.State()
        if type(root) == "table" then
            if type(root.firstRunWishlist) == "table" then Take(root.firstRunWishlist.name) end
            for _, record in pairs(type(root.loadoutWishlists) == "table"
                and root.loadoutWishlists or {}) do
                if type(record) == "table" then Take(record.name) end
            end
        end
        return taken, known
    end

    -- `trace` (ApplyAndRecord) receives which branch actually ran: whether
    -- the upload was accepted, the destination written and the tokens that
    -- write installed. It changes no decision below.
    local function TryApply(slot, name, echoes, guard, trace)
        trace = trace or {}
        -- An upload may be delayed by the service's spacing guard. The confirmed
        -- draft must still be current BEFORE sending, not merely before opening
        -- the confirmation dialog. A changed draft is never silently substituted.
        local draftToken = guard and (guard.draftToken
            or (guard.confirmation and guard.confirmation.draftToken))
            or CurrentDraftToken()
        if draftToken ~= CurrentDraftToken() then
            state.applyRetry = nil
            notify("|cffff6060Nexus:|r Save cancelled: the editor changed. Review and save again.")
            return false, "stale_confirmation"
        end
        trace.draftToken = draftToken
        local intent = IntentOf(guard)
        trace.intent = intent
        -- A Save changes the control named (the editor's Save changes and
        -- Create unassigned) writes no destination the plan did not already
        -- have: a new plan is assigned nowhere, and an opened first-run plan
        -- creates no new slot-1 handoff (see the writers below). Callers that
        -- name no intent keep the writers' earlier rules.
        local confirmed = type(guard) == "table" and guard.confirmation or nil
        local explicitSave = intent == INTENT.SAVE_CHANGES and type(confirmed) == "table"
            and confirmed.explicit == true
        trace.explicit = explicitSave or nil
        -- The destination the confirmation named is the one this save may
        -- write (F6): when the editor would now resolve another one (a Saved
        -- Build became active or empty, the first-run target came or went),
        -- nothing is uploaded and the player reviews again. A confirmed save is
        -- never redirected. The direct payload API showed no destination.
        local boundKey = BoundDestinationKey(guard)
        if boundKey ~= nil and boundKey ~= DestinationKey(DestinationDescriptor()) then
            state.applyRetry = nil
            notify("|cffff6060Nexus:|r Not saved: the destination named in the confirmation is not the one "
                .. "this editor would use now (the active or selected Saved Build changed). Nothing was uploaded "
                .. "or assigned; your edits are kept. Review and save again.")
            return false, "destination_changed"
        end
        if intent == INTENT.SAVE_AND_ASSIGN and ((not state.editingContext and not AssignTarget())
            or (state.editingContext and state.editingContext.destination == nil)) then
            state.applyRetry = nil
            notify("|cffff6060Nexus:|r Not saved: Save & assign needs a destination this editor captured, and "
                .. "this draft has none. Nothing was uploaded or assigned; your edits are kept.")
            return false, "no_destination"
        end
        -- An explicit Save changes of a Wishlist opened for a Saved Build that
        -- does not hold it assigns nothing (the branch below), so neither an
        -- assignment made meanwhile nor an emptied Saved Build stops it. That
        -- is what its confirmation said (`keepsAssignment`, bound when it was
        -- made), and only while the Saved Build still does not hold it. A
        -- Save changes confirmed as the bound plan's own save ("Saving also
        -- updates its assignment") never becomes one without a writer when
        -- that assignment changes before the accept or a spaced retry: the
        -- check below refuses it before anything is uploaded.
        local keepsAssignment = explicitSave and state.editingContext ~= nil
            and confirmed.keepsAssignment == true and M.SaveAssignsOpened()
        -- An Assign, Unassign or Restore of the destination this save would
        -- assign (in the Echo Journal, My Builds or the editor's own assign
        -- buttons), made after the editor bound it, is authoritative: nothing
        -- is uploaded, and the editor must be reopened. Checked again inside
        -- each writer.
        -- Save changes of a new plan writes no destination, so neither a
        -- destination changed meanwhile nor an emptied one stops it.
        local writesDestination = (state.editingContext ~= nil and not keepsAssignment)
            or intent == INTENT.SAVE_AND_ASSIGN
        local destination, bound = SaveDestination()
        if writesDestination and destination ~= nil and bound ~= nil and Adapter.AssignmentActionUnchanged
            and not Adapter.AssignmentActionUnchanged(bound, destination) then
            state.applyRetry = nil
            NotSavedChanged(destination)
            return false, "assignment_changed"
        end
        local emptySlot = writesDestination and EmptyDestination() or nil
        if emptySlot then
            state.applyRetry = nil
            NotSavedEmptyDestination(emptySlot)
            return false, "destination_empty"
        end
        -- D7 (N-4): a save that would newly assign a numbered Saved Build
        -- must still find the Saved Build that was bound in that slot (not
        -- only the slot number, a name or any Echoes). Saved over or renamed
        -- since the context or the confirmation bound it: nothing is
        -- uploaded or assigned and nothing stays queued. The accept and
        -- every spaced retry pass here.
        if M._SavedBuildChanged(intent, keepsAssignment, guard) then
            state.applyRetry = nil
            M._NotSavedSavedBuildChanged(intent, keepsAssignment)
            return false, "destination_changed"
        end
        local staleSlot, staleWhy = StaleServerSlot()
        if staleSlot and staleWhy == "refused" then
            state.applyRetry = nil
            NotSavedRefusedEntries(staleSlot)
            return false, "refused_entries"
        end
        if staleSlot then
            state.applyRetry = nil
            NotSavedStaleSlot(staleSlot, staleWhy)
            return false, "stale_slot"
        end
        -- The last check before the upload: a confirmed Save, a direct payload
        -- and a spaced retry all pass here, so a design above six is never
        -- uploaded and keeps no retry.
        if DesignLimitRefusal() then return false, "design_limit" end
        local preparedDesign, designReason = PrepareLockDesignTargets()
        if not preparedDesign then return false, designReason end
        -- A new Wishlist's name was checked when its confirmation was made. A
        -- name another Wishlist has taken since then (the server now lists it,
        -- or another Create used it) is refused here, on Create, its spaced
        -- retry and a direct payload alike: never uploaded, never renamed after
        -- the player accepted it.
        if IsCreate(slot) and TakenWishlistNames()[DraftModel.NameKey(name)] then
            state.applyRetry = nil
            notify("|cffff6060Nexus:|r Not saved: a Wishlist named '" .. tostring(name) .. "' now exists. "
                .. "Nothing was uploaded; your edits are kept. Press Create again to see the name "
                .. "it will get.", {key = "editor.notify.name_taken", args = {name = tostring(name)}})
            return false, "name_taken"
        end
        -- The draft that authorized this upload: its editor and Create
        -- contexts, its identity and its contents. A host callback during the
        -- call can open another Wishlist, begin New/Copy/Import or edit the
        -- draft; the upload is then bookkept against the authorizing draft
        -- only. An equal-content replacement with no editor or Create context
        -- differs from it in identity alone.
        local submitting, creating = state.editingContext, state.createTargetContext
        local authorizing = state.draftSerial
        local function SameAuthorizingDraft()
            return submitting == state.editingContext
                and creating == state.createTargetContext
                and authorizing == state.draftSerial
                and draftToken == CurrentDraftToken()
        end
        local expected = submitting and submitting.mirrorTokens or nil
        trace.sending, trace.createTargetContext = true, state.createTargetContext
        trace.draftSerial = authorizing
        local ok, err = Adapter.UploadWishlist(slot or 0, name, echoes, expected)
        -- The call returned: an error raised from here on did not interrupt it.
        trace.returned = true
        if ok then
            trace.uploaded = true
            -- This editor's own upload is part of the slot's lineage from now on, even
            -- when the draft changed during the call, so a second save in the same
            -- session is not mistaken for slot reuse whether or not the mirror has
            -- caught up yet.
            if submitting and type(submitting.mirrorTokens) == "table"
                and tonumber(submitting.slot) == tonumber(slot)
                and Adapter.ServerWishlistTokenFor then
                local own = Adapter.ServerWishlistTokenFor(name, echoes)
                if own then submitting.mirrorTokens[own] = true end
            end
            -- A host callback replaced the authorizing draft (another draft
            -- identity or context) or edited it (same identity, other
            -- contents): the draft now shown is never assigned, committed,
            -- settled or uploaded by this save. The notice says what this save
            -- did not write; an earlier assignment of the uploaded Wishlist is
            -- not touched. Never repeat the upload.
            if not SameAuthorizingDraft() then
                state.applyRetry = nil
                notify("|cffff6060Nexus:|r '" .. tostring(name) .. "' was uploaded, but the editor changed "
                    .. "during the upload (another draft was opened or this one was edited). This save "
                    .. "changed no assignment and updated no locked targets, so any assignment it already "
                    .. "had is kept; nothing is uploaded again. To edit the uploaded Wishlist, open it from "
                    .. "the Echo Journal.", {key = "editor.notify.uploaded_draft_changed", args = {name = tostring(name)}})
                return false, "uploaded_draft_changed"
            end
            -- The draft is the one uploaded: whatever the commit below rewrites
            -- (its fulfilled targets) is still that draft, also if a later
            -- step ends in an error.
            trace.settled = true
            local committed, commitReason, designTargets = CommitLockDesignTargets(echoes, preparedDesign)
            if not committed then
                state.applyRetry = nil
                notify("|cffff6060Nexus:|r Wishlist uploaded, but local designed targets could not be saved. Your draft is preserved.")
                return false, commitReason or "local_save_incomplete"
            end
            local orBetterIds = DraftModel.OrBetterSpellIds(state.pending)
            local orBetterSet = {}
            for i = 1, #orBetterIds do orBetterSet[orBetterIds[i]] = true end
            local orBetterSaved, orBetterWhy = true, nil
            if Adapter and type(Adapter.RememberWishlistOrBetter) == "function" then
                local saveSlot = tonumber(slot)
                local previous = submitting and {
                    slot = tonumber(submitting.slot),
                    name = submitting.name,
                    key = submitting.orBetterKey or submitting.key,
                } or nil
                orBetterSaved, orBetterWhy = Adapter.RememberWishlistOrBetter(
                    echoes, name, orBetterIds,
                    saveSlot and saveSlot > 0 and saveSlot or nil,
                    previous)
                if orBetterSaved == false then
                    trace.orBetterWhy = tostring(orBetterWhy or "storage unavailable")
                elseif submitting and Adapter.WishlistKey then
                    submitting.orBetterKey = Adapter.WishlistKey(echoes)
                end
            end
            -- Accepted by the Store, but kept only for this session when saved
            -- data cannot be written now: said, never shown as saved for good.
            trace.writeMode, trace.writeReason = SessionOnlyWrite()
            -- The uploaded rows are exactly the plan's ORDINARY rows (locked
            -- targets are the committed design). Record them with that role:
            -- stored without it, an explicit ordinary row became untyped, and
            -- a save that changed nothing let current locks count for
            -- ordinary copies the plan still asks for.
            local recorded = {}
            for index, echo in ipairs(echoes) do
                recorded[index] = {spellId=echo.spellId, quality=echo.quality,
                    stacks=echo.stacks, locked=false,
                    orBetter=orBetterSet[echo.spellId] or nil}
            end
            local associated, associationReason = true, nil
            local function KeptNotice()
                -- Only if a destination changed after the check above.
                associated = true
                trace.outcome = "kept"
                notify("|cffffd200Nexus:|r '" .. tostring(name) .. "' was uploaded, but its assignment "
                    .. "was changed while the editor was open; that choice is kept.", {key = "editor.notify.uploaded_assignment_kept", args = {name = tostring(name)}})
            end
            if not state.editingContext and intent == INTENT.SAVE_CHANGES and AssignTarget() then
                -- Save changes of a new plan that could have been assigned:
                -- the player chose to save it unassigned. No writer runs.
                trace.outcome = "saveOnly"
                notify("|cffffd200Nexus:|r '" .. tostring(name) .. "' saved without an assignment, as you chose. "
                    .. "No Saved Build or first-run target changed. To assign it, use Assign now... or the "
                    .. "Wishlist selector in the Echo Journal.", {key = "editor.notify.saved_unassigned_new", args = {name = tostring(name)}})
            elseif keepsAssignment then
                -- Save changes of a Wishlist opened for a Saved Build that
                -- does not hold it: its edits are saved, and that Saved Build
                -- keeps its current Wishlist. No writer runs.
                trace.outcome = "saveOnly"
                notify("|cffffd200Nexus:|r '" .. tostring(name) .. "' saved without an assignment, as you chose. "
                    .. "The Saved Build this editor opened it for keeps its current Wishlist, and no first-run "
                    .. "target changed. To assign it, use Save & assign or the Wishlist selector in the Echo Journal.", {key = "editor.notify.saved_unassigned_opened", args = {name = tostring(name)}})
            elseif M._SavedBuildChanged(intent, keepsAssignment, guard) and not EmptyDestination() then
                -- The bound Saved Build was replaced during the upload call
                -- itself (a host callback): no writer runs for the build
                -- now in that slot. Reported as a refused assignment without
                -- a guessed reason. A slot emptied meanwhile is the writer's
                -- own refusal, as before.
                associated, associationReason = false, nil
            elseif state.editingContext and state.editingContext.loadoutSlot
                and Adapter.UpdateWishlistAssociationAfterSave then
                -- The open editor's binding goes with the save (see the writer).
                local context, assignmentId, key, installed = state.editingContext
                trace.destination = tonumber(context.loadoutSlot)
                associated, associationReason, assignmentId, key, installed =
                    Adapter.UpdateWishlistAssociationAfterSave(
                        context.loadoutSlot, slot, name, recorded, designTargets,
                        context.boundActions and {actions=context.boundActions,
                            assignment=context.boundAssignment,
                            firstRun=context.boundFirstRun} or nil)
                if associated then
                    RebindAfterSave(assignmentId, key, installed)
                    trace.outcome, trace.installed = "assigned", installed
                elseif associationReason == "assignment_changed" then
                    KeptNotice()
                end
            elseif state.createTargetContext and not explicitSave and Adapter.SetLoadoutWishlistIdentity then
                local createdId, createdKey, installed
                trace.destination = tonumber(state.createTargetContext.loadoutSlot)
                associated, associationReason, createdId, createdKey, installed = Adapter.SetLoadoutWishlistIdentity(
                    state.createTargetContext.loadoutSlot, name, recorded, designTargets,
                    state.draftActions)
                if associated then
                    AdoptActions(state.draftActions, installed)
                    trace.outcome, trace.installed = "assigned", installed
                    local loadoutName = state.createTargetContext.loadoutName
                    notify("|cff4dff80Nexus:|r assigned '" .. tostring(name)
                    .. "' to " .. tostring(loadoutName
                        or "the active Saved Build") .. ".", {key = "editor.notify.assigned_to",
                        args = {name = tostring(name), destination = loadoutName ~= nil and tostring(loadoutName)
                            or {key = "editor.notify.value_active_saved_build"}}})
                elseif associationReason == "assignment_changed" then
                    KeptNotice()
                end
            else
                -- No loadout context. It is the first-run plan's save only
                -- by FirstRunOwnsSave; otherwise (another existing Wishlist,
                -- or a new plan while a Saved Build is active) it assigns
                -- nothing and never falls back to slot 1 or the first-run plan.
                local firstRun, unloaded = FirstRunOwnsSave()
                local context = state.editingContext
                -- An opened Wishlist saves to the first-run plan only when it
                -- was that plan when the editor bound it; an explicit Save
                -- changes of a new plan never becomes the first-run target.
                if context and context.destination ~= "first" then firstRun = false end
                if not context and explicitSave then firstRun = false end
                if firstRun and Adapter.SetFirstLoadoutWishlistIdentity then
                    local assignmentId, key, installed
                    local bound = state.draftActions
                    if context then bound = context.boundActions end
                    -- Explicit Save changes of the opened first-run plan: its
                    -- proven slot-1 handoff is refreshed with it, but where
                    -- slot 1 holds no assignment none is created (that would
                    -- be a new destination). The writer's own slot-1 check
                    -- sees a token that can never match; "first" is checked
                    -- exactly as before.
                    local root = context and explicitSave and Store.State and Store.State() or nil
                    if type(root) == "table" and (type(root.loadoutWishlists) ~= "table"
                        or root.loadoutWishlists[1] == nil) then
                        local snapshot = bound
                        if type(snapshot) ~= "table" and Adapter.AssignmentActionSnapshot then
                            snapshot = Adapter.AssignmentActionSnapshot()
                        end
                        if type(snapshot) == "table" then
                            local tokens = {}
                            for destination, token in pairs(type(snapshot.tokens) == "table"
                                and snapshot.tokens or {}) do tokens[destination] = token end
                            tokens[1] = "saveChanges:no-new-handoff"
                            bound = {epoch = snapshot.epoch, tokens = tokens}
                            trace.handoffWithheld = true
                        end
                    end
                    trace.destination = "first"
                    associated, associationReason, assignmentId, key, installed =
                        Adapter.SetFirstLoadoutWishlistIdentity(name, recorded, designTargets, bound)
                    if associated then
                        if context then RebindAfterSave(assignmentId, key, installed)
                        else AdoptActions(state.draftActions, installed) end
                        trace.outcome, trace.installed = "firstRun", installed
                        notify("|cff4dff80Nexus:|r '" .. tostring(name)
                            .. "' is the first-run Wishlist target (used until a Saved Build with Echoes is active).", {key = "editor.notify.first_run_target", args = {name = tostring(name)}})
                    elseif associationReason == "assignment_changed" then
                        KeptNotice()
                    end
                else
                    -- Saved, and intentionally assigned to nothing.
                    trace.outcome = unloaded and "notLoaded"
                        or (context and "unboundPlan" or "noDestination")
                    -- What this editor captured, not what the game shows open
                    -- (a copied draft can begin while a Saved Build is selected).
                    notify("|cffffd200Nexus:|r '" .. tostring(name) .. "' saved. "
                        .. (unloaded and "Saved Build data is not loaded yet, so it is not assigned."
                            or context and "This editor has no Saved Build destination for it, so it is not assigned."
                            or "The editor did not capture a Saved Build for this draft, so it is not assigned.")
                        .. " To assign it, use the Wishlist selector in My Builds.", {key = unloaded and "editor.notify.saved_not_loaded"
                            or context and "editor.notify.saved_no_destination" or "editor.notify.saved_not_captured",
                            args = {name = tostring(name)}})
                end
            end
            if associated ~= true then
                state.applyRetry = nil
                trace.associationReason = associationReason
                if M._RecordSwitchRefusal then M._RecordSwitchRefusal("assign saved wishlist", "ASSIGNMENT_REFUSED", {
                    detail = tostring(associationReason or "unavailable"),
                    loadoutSlot = state.createTargetContext
                        and state.createTargetContext.loadoutSlot or nil,
                }) end
                -- A writer that gave no reason is said without a guessed one.
                notify("|cffff6060Nexus:|r Wishlist uploaded and targets saved, but assignment failed"
                    .. (associationReason ~= nil and (" (" .. tostring(associationReason) .. ")") or "")
                    .. ". Select a valid loadout and assign it again.")
                return false, "association_incomplete"
            end
            state.applyRetry = nil
            state.candidateContext = nil
            state.candidateApplyToken = nil
            -- Read again after the writer: what it wrote is kept for good only
            -- while saved data can be written.
            trace.writeMode, trace.writeReason = SessionOnlyWrite()
            -- Or better is kept in two places: with the Wishlist itself
            -- (reopening it) and on the assignment this save wrote. A refused
            -- store leaves the second untouched, so each case says only what
            -- is true of it; the store's reason stays in SaveResult.
            local onAssignment = trace.outcome == "assigned" or trace.outcome == "firstRun"
            local saved = (orBetterSaved == false and "|cffffd200Nexus:|r Wishlist saved (" or "|cff4dff80Nexus:|r Wishlist saved (")
                .. DraftModel.EchoListTotal(echoes) .. "/79 rolled copies planned; planned locked targets are saved separately)."
            if trace.writeMode then
                -- Named only where some were kept for the session: stored, or
                -- on the assignment this save wrote.
                saved = saved .. (#orBetterIds > 0 and (orBetterSaved ~= false or onAssignment)
                    and " Saved data cannot be written right now, so its assignment, locked targets and "
                        .. "'Or better' choices on this character last this session only."
                    or " Saved data cannot be written right now, so its assignment and locked "
                        .. "targets on this character last this session only.")
            elseif orBetterSaved == false then
                saved = saved .. (onAssignment
                    and " The 'Or better' choices of this save stay with this assignment, but could not be "
                        .. "stored with the Wishlist itself; once it is no longer assigned here, reopening it "
                        .. "uses the earlier ones, or exact rarities if there were none."
                    or " The 'Or better' choices of this save could not be stored on this character; "
                        .. "reopening this Wishlist uses the earlier ones, or exact rarities if there were none.")
            end
            notify(saved)
            return true
        end
        if tostring(err) == "host_error" then
            -- The host raised during its own upload call: it may have sent the
            -- plan before failing. Never repeated from here; an opened
            -- Wishlist's slot may now show this upload, so it joins the lineage.
            state.applyRetry = nil
            trace.uncertain = true
            -- Settled only while the authorizing draft is still the editor's
            -- (the same identity rule as an accepted upload).
            trace.settled = SameAuthorizingDraft()
            if submitting and type(submitting.mirrorTokens) == "table"
                and tonumber(submitting.slot) == tonumber(slot)
                and Adapter.ServerWishlistTokenFor then
                local own = Adapter.ServerWishlistTokenFor(name, echoes)
                if own then submitting.mirrorTokens[own] = true end
            end
            notify("|cffff6060Nexus:|r The game reported an error while sending '" .. tostring(name)
                .. "'. It may or may not have reached the server, so it is not sent again from this draft and "
                .. "nothing was assigned. Check the Wishlist list in the Echo Journal before saving again.", {key = "editor.notify.host_error", args = {name = tostring(name)}})
            return false, "host_error"
        end
        if tostring(err) == "stale_slot" then
            state.applyRetry = nil
            local current = Adapter.ServerWishlistSlotToken
                and Adapter.ServerWishlistSlotToken(slot)
            if current ~= nil and submitting and tonumber(submitting.slot) == tonumber(slot) then
                submitting.slotContradicted = true
            end
            NotSavedStaleSlot(slot, current == nil and "missing" or "replaced")
            return false, "stale_slot"
        end
        if tostring(err) == "spacing" then
            state.applyRetry = state.applyRetry or {
                slot=slot,name=name,echoes=echoes,tries=0,
                candidateSerial=guard and guard.candidateSerial,
                draftToken=draftToken,
                applyToken=guard and guard.applyToken
                    or ApplyPayloadToken(slot,name,echoes),
                requestedName=guard and guard.requestedName,
                editingContext=state.editingContext,
                createTargetContext=state.createTargetContext,
                -- The confirmed intent and destination travel with the wait,
                -- and so does the confirmation that bound them: its explicit
                -- Save changes stays explicit on the retry (no assignment, no
                -- new slot-1 handoff), and a legacy caller's stays legacy.
                intent=intent,
                destinationKey=boundKey,
                confirmation=confirmed,
            }
            return false, "spacing"
        end
        notify("|cffff6060Nexus:|r couldn't apply: "
            .. (APPLY_FRIENDLY[tostring(err)] or tostring(err)))
        state.applyRetry = nil
        return false, err
    end

    -- The editor's save result (M.SaveResult), from what actually happened:
    -- the branch TryApply ran or the refusal returned, never an intended
    -- request, a slot name or the generic saved line. It is bound to the
    -- editing and create contexts and the Store owner of the attempt.
    local function NewSaveResult(kind, reason, name, destination)
        -- A per-editor counter that versions each recorded result for the
        -- read-only receipt below (M.SaveReceipt); it decides nothing.
        state.saveSerial = (state.saveSerial or 0) + 1
        return {serial = state.saveSerial, kind = kind, reason = reason, name = tostring(name or ""),
            destination = destination,
            editingContext = state.editingContext,
            createTargetContext = state.createTargetContext,
            draftSerial = state.draftSerial,
            epoch = ActionEpoch()}
    end

    local function RecordRefusal(reason, name)
        state.saveResult = NewSaveResult("notSaved", tostring(reason or "refused"),
            name, DestinationDescriptor())
    end

    -- One save attempt (a confirmed Save or Create, or its spaced retry) and
    -- its result. A wait for the service's spacing guard keeps no result;
    -- the retry that follows records one. Returns TryApply's own values.
    local function ApplyAndRecord(slot, name, echoes, guard)
        local trace = {}
        -- D7-S5: the direct payload path shows no confirmation, so a
        -- destination captured without a Saved Build is bound here instead,
        -- before it is described for the result (a confirmed save was bound
        -- when its confirmation was made; this is then a no-op).
        M._BindReadableSavedBuild()
        local destination = DestinationDescriptor()
        local result = NewSaveResult(nil, nil, name, destination)
        -- The name the player typed, when a Create offered a copy name for it.
        result.requestedName = guard and guard.requestedName or nil
        result.intent = IntentOf(guard)
        result.create = IsCreate(slot) or nil
        state.saveResult = nil
        -- One attempt at a time, from its first check to its last write: a host
        -- callback that re-enters Save or Create meanwhile is refused. An error
        -- still ends the attempt (and is raised again with its stack), and a
        -- Create whose upload call had begun counts as sent, so it is not sent
        -- again: certainly when the upload was accepted, as unknown when the
        -- call ended in an error (the host's, or one raised out of the call).
        state.applying = true
        local called, ok, reason = xpcall(function()
            return TryApply(slot, name, echoes, guard, trace)
        end, WithTraceback)
        state.applying = false
        local uncertain = not trace.uploaded and (trace.uncertain
            or (not called and trace.sending and not trace.returned)) or false
        if IsCreate(slot) and (trace.uploaded or uncertain) then
            NoteCreated(trace, name, guard and guard.requestedName,
                trace.settled == true, uncertain)
        end
        result.copies = DraftModel.EchoListTotal(echoes or {})
        -- The content identity of the uploaded rows, for the receipt only.
        result.key = Adapter and type(Adapter.WishlistKey) == "function"
            and Adapter.WishlistKey(echoes or {}) or nil
        if not called then
            -- Recorded as far as it got before the error is raised again:
            -- uploaded and then stopped, possibly sent, or nothing sent.
            if trace.uploaded then
                result.kind, result.reason = "partial", "error"
            elseif uncertain then
                result.kind = "uncertain"
            else
                result.kind, result.reason = "notSaved", "error"
            end
            state.saveResult = result
            error(ok, 0)
        end
        if not ok and reason == "spacing" then return ok, reason end
        result.sessionOnly, result.writeReason = trace.writeMode, trace.writeReason
        result.orBetterError = trace.orBetterWhy
        if not ok and reason == "host_error" then
            result.kind = "uncertain"
            state.saveResult = result
            return ok, reason
        end
        if ok then
            NoteDraftSaved(IsCreate(slot) and {[DraftModel.NameKey(name)] = true,
                [DraftModel.NameKey(result.requestedName or name)] = true} or nil)
            local outcome = trace.outcome
            if outcome == "assigned" or outcome == "firstRun" then
                result.kind = outcome
                result.written = trace.destination
                result.token = type(trace.installed) == "table"
                    and trace.installed[trace.destination] or nil
            elseif outcome == "kept" then
                result.kind = "kept"
            else
                result.kind, result.reason = "unassigned", outcome or "noDestination"
            end
        elseif trace.uploaded then
            -- Uploaded, then stopped: never uploaded again from here.
            result.kind = "partial"
            if reason == "association_incomplete" then
                result.reason = "association"
                -- A writer that refused without a reason keeps none (shown
                -- neutrally), never a guessed one.
                result.detail = trace.associationReason ~= nil
                    and tostring(trace.associationReason) or nil
            elseif reason == "uploaded_draft_changed" then
                result.reason = "draftChanged"
            else
                result.reason, result.detail = "localTargets", tostring(reason or "")
            end
        else
            result.kind, result.reason = "notSaved", tostring(reason or "refused")
        end
        state.saveResult = result
        return ok, reason
    end

    -- Whether a recorded result still describes this editor: the same
    -- editing/create context, draft identity and Store owner; for an accepted assignment,
    -- the destination still holds what that save installed (an Assign,
    -- Unassign, Restore or hand-off since then contradicts it); for a new
    -- plan, the name field still holds the saved name.
    local function SaveResultCurrent(result, nameText)
        if result.editingContext ~= state.editingContext
            or result.createTargetContext ~= state.createTargetContext
            or result.draftSerial ~= state.draftSerial then
            return false
        end
        if result.epoch ~= ActionEpoch() then return false end
        if (result.kind == "assigned" or result.kind == "firstRun")
            and result.token ~= nil and Adapter and Adapter.AssignmentActionToken
            and Adapter.AssignmentActionToken(result.written) ~= result.token then
            return false
        end
        if not state.editingContext and nameText ~= nil then
            local typed = DraftModel.TrimName(nameText)
            if typed ~= result.name and typed ~= result.requestedName then return false end
        end
        return true
    end

    -- Guided setup receipt (read-only): what the last recorded save did,
    -- with its version, content key, written destination and the token that
    -- write installed. A result that no longer describes this editor is not
    -- returned; unlike M.SaveResult nothing is retired here.
    function M.SaveReceipt()
        local result = state.saveResult
        if not result or not SaveResultCurrent(result, nil) then return nil end
        return {serial = result.serial, kind = result.kind, reason = result.reason,
            name = result.name, key = result.key, written = result.written,
            token = result.token, epoch = result.epoch, intent = result.intent,
            create = result.create, copies = result.copies,
            destination = CopyRecord(result.destination)}
    end

    local ASSIGN_NOW_KINDS = {unassigned = true, kept = true}

    -- A copy of the current save result, or nil. A result that no longer
    -- describes this editor is retired here and never returns. Reading it
    -- changes nothing else.
    function M.SaveResult(nameText)
        local result = state.saveResult
        if not result then return nil end
        if not SaveResultCurrent(result, nameText) then
            state.saveResult = nil
            return nil
        end
        return {
            kind = result.kind, reason = result.reason, detail = result.detail,
            name = result.name, copies = result.copies,
            destination = CopyRecord(result.destination),
            assignNow = ASSIGN_NOW_KINDS[result.kind] == true
                or (result.kind == "partial" and result.reason == "association"),
            -- The intent of the save, and whether what it wrote on this
            -- character lasts this session only (saved data not writable).
            intent = result.intent, create = result.create,
            sessionOnly = result.sessionOnly, writeReason = result.writeReason,
            orBetterError = result.orBetterError,
        }
    end

    -- Assign now: may the established Echo Journal assignment route be opened
    -- for the plan the current result describes? Read-only. Opening that
    -- route uploads, assigns, activates and toggles nothing; the Journal's
    -- picker and its own checks decide any assignment the player chooses
    -- there. A captured destination the Journal does not target now is
    -- refused, never redirected to the current, first or another Saved Build.
    -- Returns true, or false with a reason and the captured destination.
    function M.AssignNowCheck(nameText)
        local result = M.SaveResult(nameText)
        if not (result and result.assignNow) then return false, "no_result" end
        local slots = Adapter and Adapter.Slots and Adapter.Slots()
        if type(slots) ~= "table" or slots.activeKnown == false then
            return false, "not_loaded", result.destination
        end
        local destination = result.destination
        local selected = M.SelectedSavedBuild(slots) or 0
        local row = slots.bySlot and slots.bySlot[selected]
        local populated = row and type(row.echoes) == "table" and #row.echoes > 0
        -- The same Saved Build: the Journal's own empty-slot refusal applies.
        if destination and destination.kind == "savedBuild"
            and selected ~= destination.slot then
            return false, "elsewhere", destination
        end
        if destination and destination.kind == "firstRun" and populated
            and selected >= 1 and selected <= (tonumber(slots.maxSlots) or 5) then
            return false, "elsewhere", destination
        end
        -- The Journal's target is a numbered Saved Build with no Echoes (or
        -- not loaded): the Journal refuses any assignment to it, so the route
        -- would end in that refusal. It is said here instead; nothing opens.
        if selected >= 1 and selected <= (tonumber(slots.maxSlots) or 5) and not populated then
            local name = type(row) == "table" and tostring(row.name or "") or ""
            return false, "empty_target",
                {kind = "savedBuild", slot = selected, name = name ~= "" and name or nil}
        end
        return true
    end

    -- One bounded record of a refused switch, assignment or save, through the
    -- incident owner this addon already has. Identity travels as a short hash
    -- of the exact content key, never the key, the name, the Echo list or the
    -- character: enough to tell two plans apart in a ticket, not enough to
    -- reconstruct either. A refusal is a business rule, not a Lua error.
    local function RecordSwitchRefusal(operation, reason, detail)
        local support = Nexus and Nexus.SupportIncidents
        if not (support and type(support.Record) == "function") then return end
        detail = type(detail) == "table" and detail or {}
        local context = state.editingContext or {}
        local slots = Adapter and Adapter.Slots and Adapter.Slots() or nil
        local function alias(value)
            if type(value) ~= "string" or value == "" then return nil end
            local sum = 0
            for index = 1, #value do
                sum = (sum * 31 + value:byte(index)) % 4294967296
            end
            return string.format("plan-%08x", sum)
        end
        pcall(support.Record, "wishlist-refusal", {
            reason = reason,
            producer = "Wishlist editor",
            origin = "local",
            operation = operation,
            build = Nexus.Release and Nexus.Release.buildLabel or nil,
            representation = "inline",
            committed = false,
            scope = "no Wishlist was uploaded, assigned or removed by this refusal",
            detail = detail.detail,
            readiness = {
                planAlias = alias(detail.key or context.key),
                sourceKind = detail.sourceKind or (context.assignmentId and "local" or "live"),
                targetLoadoutSlot = tonumber(detail.loadoutSlot or context.loadoutSlot),
                mirrorSlot = tonumber(detail.mirrorSlot or context.slot),
                configuredMaxLoadout = tonumber(slots and slots.maxSlots),
                matchingCandidates = tonumber(detail.matches),
            },
        })
    end
    M._RecordSwitchRefusal = RecordSwitchRefusal

    local function PrepareApplyChecked(nameText, intent)
        if not (Adapter and Adapter.UploadWishlist) then
            notify("|cffff6060Nexus:|r adapter not ready.")
            return nil, "adapter"
        end
        -- Create admission (IsCreate) before anything is prepared: nothing is
        -- offered, consumed or recorded, and the earlier result stays.
        if state.applying then return nil, NotAdmitted("save_in_progress") end
        if not state.editingContext then
            if state.applyRetry then return nil, NotAdmitted("save_pending") end
            local created = AlreadyCreated(DraftModel.NameKey(nameText))
            if created then return nil, NotAdmitted("already_created", created.name, created.uncertain) end
        end
        -- The intent this confirmation is for: named by the control, else the
        -- draft's default (the behaviour before intents). Save & assign needs
        -- a destination this editor captured; it is refused before anything
        -- is offered when there is none. `explicit`: the control named it (the
        -- editor's actions always do); see TryApply for what that changes.
        local explicit = intent ~= nil
        if intent == nil then intent = M.DefaultIntent() end
        if intent ~= INTENT.SAVE_CHANGES and intent ~= INTENT.SAVE_AND_ASSIGN then
            notify("|cffff6060Nexus:|r Not saved: this save action is not recognised. Nothing was uploaded or assigned.")
            return nil, "invalid_intent"
        end
        if intent == INTENT.SAVE_AND_ASSIGN and ((not state.editingContext and not AssignTarget())
            or (state.editingContext and state.editingContext.destination == nil)) then
            notify("|cffff6060Nexus:|r Not saved: Save & assign needs a destination this editor captured, and "
                .. "this draft has none. Nothing was uploaded or assigned; your edits are kept.")
            return nil, "no_destination"
        end
        if state.editingContext and not tonumber(state.editingContext.slot) then
            notify("|cffff9040Nexus:|r This saved plan has no distinct current server mirror. It is kept exactly as it is; saving it would need a mirror to write to, and no other Wishlist will be overwritten.")
            RecordSwitchRefusal("save wishlist", "MIRROR_UNRESOLVED",
                {detail = "the saved plan has no distinct current server mirror"})
            return nil,"mirror_unresolved"
        end
        local current, staleReason = CandidateCurrent()
        if not current then
            notify("|cffff6060Nexus:|r Copy can no longer be saved: "
                .. BoundedReason(staleReason) .. ". Reopen the current record.")
            return nil, "stale_candidate"
        end
        local echoes = M.CanonicalEchoes()
        if #echoes == 0 then
            notify("|cffff6060Nexus:|r pending list is empty -- add something first.")
            return nil, "empty"
        end
        if DesignLimitRefusal() then return nil, "design_limit" end
        local preparedDesign, designReason = PrepareLockDesignTargets()
        if not preparedDesign then return nil, designReason end
        -- Save changes of a new plan writes no destination: an emptied one does
        -- not stop it; nor does it stop an explicit Save changes of a Wishlist
        -- opened for a Saved Build that does not hold it (assigned nowhere).
        local keepsAssignment = explicit and intent == INTENT.SAVE_CHANGES and M.SaveAssignsOpened()
        local emptySlot = ((state.editingContext and not keepsAssignment) or intent == INTENT.SAVE_AND_ASSIGN)
            and EmptyDestination() or nil
        if emptySlot then
            NotSavedEmptyDestination(emptySlot)
            return nil, "destination_empty"
        end
        -- D7-S5: a destination captured without a Saved Build takes the name
        -- and identity of the one its slot holds now, before the destination
        -- is described for this confirmation (M._BindReadableSavedBuild).
        M._BindReadableSavedBuild()
        -- D7 (N-4): no confirmation is offered under the name of a Saved
        -- Build that is no longer the one this editor captured in that slot.
        -- The context is bound to the one there now (see the refusal), so
        -- the next attempt names it.
        if M._SavedBuildChanged(intent, keepsAssignment, nil) then
            state.applyConfirmation = nil
            M._NotSavedSavedBuildChanged(intent, keepsAssignment)
            return nil, "destination_changed"
        end
        local staleSlot, staleWhy = StaleServerSlot()
        if staleSlot and staleWhy == "refused" then
            state.applyConfirmation = nil
            NotSavedRefusedEntries(staleSlot)
            return nil, "refused_entries"
        end
        if staleSlot then
            state.applyConfirmation = nil
            NotSavedStaleSlot(staleSlot, staleWhy)
            return nil, "stale_slot"
        end
        local slot = state.editingContext and tonumber(state.editingContext.slot) or 0
        local name, requestedName, namesUnknown
        if state.editingContext then
            -- An existing wishlist keeps the name the game holds for it. This
            -- path re-uploads that name, so normalising it here would rename
            -- somebody's server wishlist as a side effect of saving echoes.
            name = tostring(state.editingContext.name or "Wishlist")
        else
            local typed = tostring(nameText or "")
            name = DraftModel.TrimName(typed)
            if name == "" then
                notify("|cffff6060Nexus:|r Enter a wishlist name before saving.")
                return nil, "name"
            end
            -- Said only once the name is usable, and said as intent: this
            -- prepares the confirmation, it does not save anything yet.
            if name ~= typed:gsub("^%s+", ""):gsub("%s+$", "") then
                notify("|cffff6060Nexus:|r the | character is not kept in a "
                    .. "wishlist name; this plan will be named \"" .. name .. "\".",
                    {key = "editor.notify.name_character_dropped", args = {character = "|", name = name}})
            end
            -- A new Wishlist never takes a name a Wishlist the player can see
            -- already has (DraftModel.NameKey): it is offered the first free
            -- copy name, and the confirmation names it. No existing Wishlist is
            -- renamed. An unreadable server list is said, not guessed.
            local taken, known = TakenWishlistNames()
            local unique = DraftModel.UniqueName(name, taken)
            if not unique then
                notify("|cffff6060Nexus:|r Not saved: no free name was found for \"" .. name
                    .. "\". Choose another name.", {key = "editor.notify.no_free_name", args = {name = name}})
                return nil, "name_unavailable"
            end
            if unique ~= name then
                -- Taken means listed where the player can see it (the server
                -- list, a saved plan, or a Create of this session).
                notify("|cffffd200Nexus:|r A Wishlist named \"" .. name .. "\" is already listed (on the server "
                    .. "list, in your saved plans or created this session), so this new one will be named \""
                    .. unique .. "\".", {key = "editor.notify.name_listed_renamed", args = {name = name, unique = unique}})
            end
            requestedName, name, namesUnknown = name, unique, not known or nil
        end
        -- `destination`: what the confirmation names (DestinationDescriptor).
        -- `requestedName`/`namesUnknown`: a Create's typed name, when it was
        -- given a copy name, and whether existing names could not be read.
        -- `intent` and the destination's key are bound into the confirmation:
        -- its accept saves with that intent, to that destination, or not at all.
        local destination = DestinationDescriptor()
        -- `keepsAssignment`: an explicit Save changes of a Wishlist opened for
        -- a Saved Build that does not hold it saves it there unassigned.
        local data = {slot = slot, name = name, echoes = echoes,
            destination = destination, intent = intent,
            assigns = (state.editingContext == nil and intent == INTENT.SAVE_AND_ASSIGN) or nil,
            keepsAssignment = keepsAssignment or nil,
            requestedName = requestedName, namesUnknown = namesUnknown}
        -- `keepsAssignment` is bound too: the accept and its spaced retry save
        -- the way this confirmation is worded (TryApply).
        local confirmation = {adapter=Adapter,editingContext=state.editingContext,
            createTargetContext=state.createTargetContext,
            draftToken=CurrentDraftToken(),
            applyToken=ApplyPayloadToken(slot,name,echoes),
            intent=intent, explicit=explicit or nil, destinationKey=DestinationKey(destination),
            keepsAssignment=keepsAssignment == true or nil}
        -- The numbered Saved Build this confirmation names, as its slot holds
        -- it now (D7, N-4): the accept and a spaced retry must find it again
        -- (M._SavedBuildChanged). nil for any other destination.
        if destination.kind == "savedBuild" and Adapter and type(Adapter.SavedBuildIdentity) == "function" then
            confirmation.savedBuildIdentity = Adapter.SavedBuildIdentity(destination.slot)
        end
        state.applyConfirmation = confirmation
        data.confirmation = confirmation
        if state.candidateContext then
            data.candidateSerial = state.candidateContext.serial
            data.sourceIdentity = state.candidateContext.sourceIdentity
            data.sourceRevision = state.candidateContext.sourceRevision
            data.evidenceToken = state.candidateContext.evidenceToken
            data.draftToken = CurrentDraftToken()
            data.applyToken = ApplyPayloadToken(slot, name, echoes)
            state.candidateApplyToken = data.applyToken
        end
        return data,
            state.editingContext and "update" or "create"
    end

    -- Admission refusals say why in chat but are not a save result: the
    -- earlier save (or the one still waiting) keeps its result.
    local NOT_ADMITTED = {save_in_progress = true, save_pending = true, already_created = true}

    -- A refusal before any confirmation is a visible not-saved result too.
    -- `intent` (optional): M.INTENT.SAVE_CHANGES or M.INTENT.SAVE_AND_ASSIGN;
    -- without it the draft's default intent (M.DefaultIntent) applies.
    function M.PrepareApply(nameText, intent)
        local data, mode = PrepareApplyChecked(nameText, intent)
        if not data and not NOT_ADMITTED[mode] then
            RecordRefusal(mode, state.editingContext and state.editingContext.name
                or DraftModel.TrimName(tostring(nameText or "")))
        end
        return data, mode
    end

    function M.AcceptApply(slot, name, echoes)
        if state.applying then return false, NotAdmitted("save_in_progress") end
        local data
        if type(slot) == "table" then
            data = slot
            slot, name, echoes = data.slot, data.name, data.echoes
            local confirmation = data.confirmation
            -- PrepareApply always binds UI confirmations. Preserve the existing
            -- direct controller payload API for callers without a popup token.
            if confirmation and (confirmation.used or confirmation ~= state.applyConfirmation
                or confirmation.adapter ~= Adapter
                or confirmation.editingContext ~= state.editingContext
                or confirmation.createTargetContext ~= state.createTargetContext
                or confirmation.draftToken ~= CurrentDraftToken()
                or confirmation.applyToken ~= ApplyPayloadToken(slot,name,echoes)) then
                -- An accept already used, or a superseded one for a draft that
                -- was already sent, is a repeat: nothing is sent, and the result
                -- of the save that did happen is not replaced by a refusal.
                if confirmation.used or (IsCreate(slot) and AlreadyCreated(DraftModel.NameKey(name),
                    data.requestedName and DraftModel.NameKey(data.requestedName))) then
                    notify("|cffffd200Nexus:|r This confirmation was already used for a save of this draft, "
                        .. "so nothing was sent again.")
                    return false, "confirmation_used"
                end
                notify("|cffff6060Nexus:|r Save cancelled: the editor changed. Review and save again.")
                RecordRefusal("stale_confirmation", name)
                return false, "stale_confirmation"
            end
        end
        if state.candidateContext then
            local context = state.candidateContext
            local current, reason = CandidateCurrent()
            if not data or tonumber(data.candidateSerial) ~= context.serial
                or data.sourceIdentity ~= context.sourceIdentity
                or data.sourceRevision ~= context.sourceRevision
                or data.evidenceToken ~= context.evidenceToken
                or data.draftToken ~= CurrentDraftToken()
                or data.applyToken ~= state.candidateApplyToken
                or data.applyToken ~= ApplyPayloadToken(slot, name, echoes)
                or not current then
                notify("|cffff6060Nexus:|r Copy save refused: "
                    .. BoundedReason(reason, "the preview is stale")
                    .. ". Reopen the current record.")
                RecordRefusal("stale_candidate", name)
                return false, "stale_candidate"
            end
        end
        -- The direct payload API passes the same Create admission as the
        -- confirmation (which PrepareApply already refused in these states).
        if IsCreate(slot) then
            if state.applyRetry then return false, NotAdmitted("save_pending") end
            local created = AlreadyCreated(DraftModel.NameKey(name),
                data and data.requestedName and DraftModel.NameKey(data.requestedName))
            if created then return false, NotAdmitted("already_created", created.name, created.uncertain) end
        end
        state.applyConfirmation = nil
        -- One accept per confirmation: a repeated callback is a repeat.
        if data and type(data.confirmation) == "table" then data.confirmation.used = true end
        return ApplyAndRecord(slot, name, echoes, data)
    end

    function M.PumpApplyRetry()
        local retry = state.applyRetry
        if not retry then return nil, "idle" end
        -- Re-entered from a host callback of the running attempt: it waits.
        if state.applying then return nil, "in_progress" end
        if retry.editingContext ~= state.editingContext
            or retry.createTargetContext ~= state.createTargetContext then
            state.applyRetry = nil
            return false, "stale_confirmation"
        end
        if retry.draftToken ~= CurrentDraftToken() then
            state.applyRetry = nil
            notify("|cffff6060Nexus:|r Save retry cancelled: the draft changed. Review and save again.")
            RecordRefusal("retry_draft_changed", retry.name)
            return false, "stale_confirmation"
        end
        retry.tries = retry.tries + 1
        if retry.tries > 12 then
            notify("|cffff6060Nexus:|r couldn't apply: " .. APPLY_FRIENDLY.spacing)
            state.applyRetry = nil
            RecordRefusal("expired", retry.name)
            return false, "expired"
        end
        if state.candidateContext then
            local current = CandidateCurrent()
            if not current
                or retry.candidateSerial ~= state.candidateContext.serial
                or retry.draftToken ~= CurrentDraftToken()
                or retry.applyToken ~= state.candidateApplyToken
                or retry.applyToken ~= ApplyPayloadToken(
                    retry.slot,retry.name,retry.echoes) then
                state.applyRetry = nil
                notify("|cffff6060Nexus:|r Copy retry refused because its preview is stale.")
                RecordRefusal("stale_candidate", retry.name)
                return false, "stale_candidate"
            end
        elseif retry.applyToken ~= ApplyPayloadToken(
            retry.slot,retry.name,retry.echoes) then
            state.applyRetry = nil
            notify("|cffff6060Nexus:|r retry refused because its payload changed.")
            RecordRefusal("stale_payload", retry.name)
            return false, "stale_payload"
        end
        return ApplyAndRecord(retry.slot, retry.name, retry.echoes, retry)
    end

    function M.IsApplyPending() return state.applyRetry ~= nil end

    -- Read-only: whether replacing the shown draft would lose work. A blank
    -- new draft (no Echo, no typed name), a Wishlist opened and left as it
    -- is, and a draft as its last save uploaded it have nothing unsaved; a
    -- copied or imported draft does until it is saved. `nameText`: the name
    -- typed now (a new plan only; an opened Wishlist keeps its saved name).
    function M.HasUnsavedEdits(nameText)
        local typed = DraftModel.NameKey(nameText)
        if not state.editingContext and not state.candidateContext
            and typed == "" and DraftUntouched() then
            return false
        end
        local saved = state.savedDraft
        if not saved or saved.serial ~= state.draftSerial
            or not saved.tokens[CurrentDraftToken()] then
            return true
        end
        return not state.editingContext and not (saved.names and saved.names[typed])
    end

    -- Read-only: the name the shown new draft was already sent under (and
    -- whether an error left that send unconfirmed), or nil. The apply control
    -- says so; pressing it for this draft sends nothing (Create admission).
    -- With `nameText` (the name typed now) the answer is the admission's own
    -- (AlreadyCreated, as PrepareApply asks it): nil once the typed name is
    -- one this draft was not sent under, since that press would create again.
    function M.SentDraft(nameText)
        if nameText ~= nil then
            if state.editingContext then return nil end
            local sent = AlreadyCreated(DraftModel.NameKey(nameText))
            if not sent then return nil end
            return sent.name, sent.uncertain == true
        end
        local created = state.createdDraft
        if state.editingContext or not created
            or created.createTargetContext ~= state.createTargetContext
            or created.draftSerial ~= state.draftSerial
            or not created.draftTokens[CurrentDraftToken()] then
            return nil
        end
        return created.name, created.uncertain == true
    end

    function M.PendingApply()
        local retry = state.applyRetry
        if not retry then return nil end
        return {
            slot = retry.slot,
            name = retry.name,
            echoes = retry.echoes,
            tries = retry.tries,
        }
    end

    function M.DebugDraftState()
        local pendingCount, pendingLockCount, fulfilledCount = 0, 0, 0
        for _ in pairs(state.pending) do pendingCount = pendingCount + 1 end
        for _ in pairs(state.pendingLock) do pendingLockCount = pendingLockCount + 1 end
        for _ in pairs(state.fulfilledDraftTargets) do fulfilledCount = fulfilledCount + 1 end
        return {
            pending = pendingCount,
            pendingLock = pendingLockCount,
            fulfilled = fulfilledCount,
            scrollOffset = state.scrollOffset,
            pickOffset = state.pickOffset,
            pendingLoadoutOpen = CopyRecord(state.pendingLoadoutOpen),
            awaitingWishlist = CopyRecord(state.awaitingWishlist),
            candidateContext = M.CandidateContext(),
            applyBlockReason = M.ApplyBlockReason(),
        }
    end

    function M.OpenCommunity()
        if type(options.openCommunity) == "function" then
            return options.openCommunity()
        end
        return false
    end

    return M
end

Nexus.WishlistInternals.Controller = Controller
