#!/usr/bin/env python3
"""Run only the prototype-specific checks. Never represents the upstream full suite.
Python 3.9+. Native LuaJIT is preferred if installed; the local Lua 5.4 fallback
is explicitly labelled and requires liblua5.4. No network or game access.
Python unittest files are registered in PYTHON_TESTS, apart from NAMES. tools/ci_check.py
runs them; this runner never passes one to a Lua runtime and never counts one.
"""
from __future__ import annotations
import argparse, ctypes.util, hashlib, json, os, pathlib, shutil, subprocess, sys, time
ROOT=pathlib.Path(__file__).resolve().parents[1]
NAMES=['parse','boot','wishlist','lock_evidence','ownership','typed_hash','transport','automation','manual_sync','diagnostics','features','echoweaver_planner','startup','startup_evidence','startup_failure','startup_validation','startup_drift','startup_budget','startup_persistence','startup_source_change','role_selection','role_boundaries','role_persistence','role_export','current_locks','loading_status','loading_local','current_locks_reload','current_locks_exact','orbs','orbs_controls','orbs_ambiguity','orbs_same_echo','orbs_prerequisites','orbs_reload','echoweaver_orb_policy','orbs_ui','orbs_context','orbs_permanent','orbs_loading','help','terminology']
# Post-retention loadoutEvidence garbage collection: automatic bounded reclamation after committed removals, dry-run zero-orphan guard, busy retry recovery, SessionPause guard, and no scheduling on zero-removal runs.
NAMES += ['retention_evidence_gc']
# Successor fixtures: a paused cleanup stays owed and holds no uncommitted transaction, retry exhaustion is recorded, stats show the outcome; a key-only raw DPS row the served recovery still reads keeps its evidence.
NAMES += ['retention_evidence_gc_pause','retention_evidence_gc_legacy_dps']
NAMES += ['support_tome_permission']
NAMES += ['tome_late_discovery']
NAMES += ['tome_observation_workflow','tome_observation_gates','tome_observation_bounds','tome_observation_parity']
NAMES += ['catalog_admission_origin','catalog_admission_limits','catalog_admission_rollback','catalog_admission_inbound','catalog_admission_legacy_field']
NAMES += ['catalog_admission_bare','catalog_admission_bare_wire','catalog_admission_semantics']
NAMES += ['catalog_admission_retained']
NAMES += ['tome_pause_visibility', 'tome_pause_observation']
NAMES += ['sync_replacement_budget', 'sync_replacement_budget_caller', 'sync_replacement_role_overlap', 'sync_replacement_roles_public', 'sync_replacement_roles_lifecycle']
NAMES += ['wishlist_locked_design_save', 'orb_assignment_invalid_status', 'orb_resume_assignment_gate', 'orb_resume_context_gate', 'orb_resume_assignment_adoption', 'orb_resume_original_assignment_restore', 'orb_resume_compact_read_cost', 'orb_resume_nil_slot_pending', 'orb_resume_nil_slot_settled']
# Accepted Claude tome regression fixtures (support is a dofile dependency only).
NAMES += ['approved_tome_state_contract','approved_tome_rows_refresh']

NAMES += ['native_wishlist_tome_sequence', 'progress_tome_refresh', 'progress_tome_refresh_controls', 'progress_owned_tooltips']
NAMES += ['policy_lab','search_order_sim']  # retained repository-only experiments
NAMES += ['orbs_review_sources','orbs_review_lifecycle','orbs_review_same_id','orbs_review_recheck','orbs_review_availability','orbs_review_ordering','orbs_review_disclosure','orbs_review_recovery','terminology_consumers']
NAMES += ['select_recovery_provenance', 'select_recovery_transition']
NAMES += ['select_recovery_controls', 'select_result_receipt']
NAMES += ['select_followup_effective','select_followup_heading','select_followup_admission','select_followup_lifecycle','select_followup_controls']
NAMES += ['select_followup_wording']
NAMES += ['select_review_lows']
NAMES += ['select_final_capacity']
NAMES += ['orbs_review_rejected_selection','orbs_review_catalog','orbs_review_catalog_grouping']
NAMES += ['orbs_assigned','help_layout','assignment_restore','orbs_target_changes','orbs_assigned_protection','orbs_main_controls','session_permissions','orbs_assignment_races','orbs_assigned_resources','assignment_identity','orbs_loadout_change']
NAMES += ['assignment_distinct_designs','orbs_loadout_result_alias']
NAMES += ['assignment_design_lifecycle']
NAMES += ['orbs_loadout_early_change']
NAMES += ['assignment_journal_picker','assignment_editing_menu']
NAMES += ['assignment_journal_controls']
NAMES += ['orbs_legacy_editbox_idle','orbs_legacy_editbox_busy','orbs_legacy_editbox_loading']
NAMES += ['orbs_help_layers']
NAMES += ['assignment_first_run_edit']
NAMES += ['assignment_first_run_unassign']
NAMES += ['assignment_first_run_reselect','assignment_first_run_handoff']
NAMES += ['journal_picker_layers','wishlist_editor_context_label']
NAMES += ['assignment_equal_content_picker']
NAMES += ['share_catalog_contention','share_catalog_lifecycle','share_inbound_listing']
NAMES += ['share_send_liveness','share_send_guards','share_transport_prepared']
NAMES += ['share_edit_liveness','share_edit_guards']
NAMES += ['share_terminal_cleanup']
NAMES += ['stop_sharing_refusal','stop_sharing_pending','stop_sharing_outcomes']
NAMES += ['stop_sharing_layers','stop_sharing_layer_lifecycle']
NAMES += ['sync_deferred_admission','sync_deferred_transfer','sync_withdrawal_guards','sync_deferred_scope','sync_deferred_fairness','sync_multichunk_pressure','sync_request_readiness','sync_request_full_record']
NAMES += ['sync_responder_turn','sync_responder_aged','sync_responder_inflight','sync_responder_recovery']
NAMES += ['rolling_no_guarantee','rolling_no_guarantee_runtime','policy_compare']
NAMES += ['diagnostics_gate_status']
NAMES += ['sync_channel_late_join']
NAMES += ['sync_dps_native_channel_owner']
NAMES += ['sync_dps_native_realm_shim']
NAMES += ['sync_dps_current_native_owner']
NAMES += ['sync_dps_native_bucket_claim','sync_dps_native_claim_reconciler','sync_dps_native_claim_wire']
NAMES += ['sync_dps_native_claim_inflight_wire']
NAMES += ['sync_dps_correlation_wire','sync_correlation_limits','sync_claim_correlation']
NAMES += ['sync_requester_filter']
NAMES += ['sync_dps_bare_native_context','sync_dps_bare_native_paced']
NAMES += ['sync_dps_bare_requester_route']
NAMES += ['dps_lookup_fixed_key']
NAMES += ['startup_build_identity']
NAMES += ['community_cursor_readers','community_failure_hold','sync_locked_roles_request','leaderboard_roles_names']
NAMES += ['sync_dps_native_relay_scan']
NAMES += ['update_notices']
NAMES += ['release_stable_identity']
NAMES += ['update_peer_provenance']
NAMES += ['sync_request_size']
NAMES += ['orb_panel_idle_work','orb_readiness_persistence','orb_stacked_copies']
NAMES += ['orb_bounded_recovery']  # Bounded recovery, lifecycle, capacity, consent and safety controls.
NAMES += ['share_role_preservation']
NAMES += ['share_pending_status']
NAMES += ['share_plan_design_roles']
NAMES += ['advisor_attachment']
NAMES += ['rolling_review_unknown_orb_state']
NAMES += ['orb_review_reload_unobservable','orb_review_reload_manual_choice','orb_review_reload_offer_after_reload']
NAMES += ['orb_review_reload_offer_mismatch','orb_review_reload_no_observer','orb_review_reload_rejected_selection']
NAMES += ['rolling_review_reroll_outstanding']
NAMES += ['rolling_review_freeze_surplus']
NAMES += ['orb_review_reload_other_loadout','orb_review_reload_choice_between_reads']
NAMES += ['rolling_review_orb_state_recompute']
NAMES += ['orb_review_reload_early_ownership','orb_review_reload_early_ownership_inexact','orb_review_reload_slow_cadence']
NAMES += ['orb_review_reload_choice_event_guards','orb_review_reload_truthful_blocks']
NAMES += ['rolling_review_policy_flags']
NAMES += ['orb_review_reload_refused_first_choice','orb_review_reload_balance_guard']
NAMES += ['rolling_review_automatic_paths_orb_state']
NAMES += ['loading_step_progress','loading_step_source_change']
NAMES += ['format5_known_transition','format5_ownership','format5_protection']
NAMES += ['format_marker_malformed']
NAMES += ['sync_saved_mode_off','sync_saved_mode_manual','sync_saved_mode_controls','sync_saved_mode_share_retry']
NAMES += ['startup_failure_causes','format5_bundle_placeholder']
NAMES += ['catalog_root_capacity']
NAMES += ['catalog_capacity_local_ready']
NAMES += ['changelog_seen_guard']
NAMES += ['update_keys_read_only']
NAMES += ['quickstart_seen_guard']
NAMES += ['sync_admission_batch']
NAMES += ['sync_admission_traffic_acceptance']
NAMES += ['orb_finished_run_log']
NAMES += ['wishlist_import_paste_path']
NAMES += ['wishlist_export_copy_field']
NAMES += ['orb_finished_new_run_confirm']
NAMES += ['orb_history_view']
NAMES += ['dps_capture_envelope']
NAMES += ['support_report']
NAMES += ['sync_phase_attribution']
NAMES += ['sync_admission_restore']
NAMES += ['update_public_test_hints']
NAMES += ['startup_attempt_key_width']
NAMES += ['wishlist_switch_recovery']
NAMES += ['server_hud_handoff']
NAMES += ['first_hud_display']
NAMES += ['select_intent_ownership']
NAMES += ['catalog_capacity_envelope','catalog_marker_expiry','catalog_saturation','catalog_saturation_order']
NAMES += ['hash_cache_source_coalescing']
NAMES += ['catalog_dependency_reads']
NAMES += ['leaderboard_recovery_rows','leaderboard_recovery_upstream']
NAMES += ['retention_ranked_marker_pass']
NAMES += ['rival_picker_detection']
NAMES += ['retention_busy_retry_bound']
NAMES += ['retention_timestamp_only']
NAMES += ['share_source_drift_order']
NAMES += ['compaction_rebind_release']
NAMES += ['dps_compaction_preservation']
NAMES += ['dps_evidence_open_candidate']
NAMES += ['retention_ranked_dps_preservation']
NAMES += ['retention_ranked_guard_identity']
NAMES += ['automation_world_transition','auto_port_notice',
          'auto_port_recovery','auto_port_review_edges']
NAMES += ['readonly_profile_preservation','readonly_saved_dps_visibility']
NAMES += ['autosave_overwrite_warning','autosave_assignment_recheck']
NAMES += ['hud_prepare_reuse']
NAMES += ['quickstart_layout_fit']
NAMES += ['assignment_picker_selected_marker']
NAMES += ['support_report_errors']
NAMES += ['orb_recovery_slot_and_gate']
NAMES += ['journal_selector_tooltip_visibility']
NAMES += ['legacy_repair_progress_fairness','legacy_repair_boot_cases']
NAMES += ['dps_sync_digest_bounded']
NAMES += ['dps_locked_history_preserved']
NAMES += ['dps_receive_envelope']
NAMES += ['community_card_dps_pair']
NAMES += ['server_status_click_and_hook']
NAMES += ['view_refresh_refusal_once']
NAMES += ['utf8_safe_truncation']
NAMES += ['hud_quality_labels']
NAMES += ['wishlist_scroll_clamp', 'wishlist_footer_layout']
NAMES += ['role_save_keeps_explicit_ordinary']
NAMES += ['automation_role_deficit']
NAMES += ['automation_tier_annotation']
NAMES += ['orb_guidance_navigation','orb_guidance_passive_open']
NAMES += ['orb_draft_approval_preserved','orb_guidance_geometry']
NAMES += ['orb_budget_draft']
NAMES += ['community_dps_filter']
NAMES += ['sync_locked_roles_wire','sync_locked_roles_payload','community_update_roles']
NAMES += ['sync_owner_promotion_receive']
NAMES += ['sync_native_channel_owner']
NAMES += ['public_label_presentation']
NAMES += ['hud_roll_footprint']
NAMES += ['help_action_first']
NAMES += ['orb_rdf_balance_drift']
NAMES += ['orb_rdf_recovery_followups']
NAMES += ['orb_read_signature_cost','catalog_budget_exhausted']
NAMES += ['hud_assignment_reads','poll_tome_pending_idle','catalog_idle_frames']
NAMES += ['assignment_context_merge','assignment_detail_timing']
NAMES += ['orb_recovery_guidance_diag','orb_boundary_diagnostics',
          'stutter_diagnostic_spans','stutter_diagnostic_integration',
          'support_targeted_diagnostics']
NAMES += ['perf_lifecycle_phases']
NAMES += ['lifecycle_counter_accounting']
NAMES += ['sync_scalar_root_reject','tome_toggle_snapshot_isolation','startup_identity_repair_noop','panel_annotation_labels','help_decision_order']
NAMES += ['orb_live_balance_drift','wishlist_save_slot_safety']
NAMES += ['wishlist_editor_binding']
NAMES += ['wishlist_assignment_action_token']
NAMES += ['catalog_verdict_reuse','catalog_verdict_reuse_differential']
NAMES += ['legacy_recovery_flow','legacy_recovery_guards','legacy_recovery_unchanged']
NAMES += ['adaptive_policy_rules','adaptive_policy_parity','roll_recorder_unit','roll_recorder_runtime','roll_recorder_freeze_observation']
NAMES += ['rolling_latency']
NAMES += ['lock_bucket_growth']
NAMES += ['auto_lock_absent_empty_bucket']
NAMES += ['empty_saved_build_save']
NAMES += ['empty_saved_build_assignment_status']
NAMES += ['empty_saved_build_journal_text']
NAMES += ['stale_server_slot_save']
NAMES += ['stale_server_slot_open','stale_server_slot_roles']
NAMES += ['legacy_assignment_snapshot']
NAMES += ['leaderboard_arithmetic_cases']
NAMES += ['wishlist_loadout_selector_slots']
NAMES += ['wishlist_overlay_locked_targets']
NAMES += ['wishlist_overlay_legacy_design_refresh']
NAMES += ['lock_design_legacy_preservation']
NAMES += ['sync_realm_syntax']
NAMES += ['orb_loadout_hold_repro','orb_loadout_hold_shape','orb_loadout_hold_cause','orb_loadout_hold_history']
NAMES += ['orb_pick_evidence','orb_transport_observer','orb_recovery_continue','orb_recovery_refusals','orb_recovery_store_compat','orb_recovery_ui','orb_recovery_after']
NAMES += ['community_detail_layout','leaderboard_detail_layout','wishlist_menu_label_layout','text_overflow_policy']
NAMES += ['automation_refused_freeze','dps_build_link_index','dps_board_cursor_source','catalog_tombstone_unknown_evidence']
NAMES += ['catalog_tombstone_readers','dps_capture_readonly_note','tombstone_retirement_policy','dps_build_link_bounded']
NAMES += ['sync_received_dps_egress','hash_cache_warm_budget','summary_cursor_named_readers','sync_hot_build_expiry']
NAMES += ['journal_association_lazy_candidates','dps_index_summary_rows']
NAMES += ['hash_cache_collision_budget','hash_cache_identity_fail_closed','sync_hot_build_release']
NAMES += ['hash_cache_source_refusal']
NAMES += ['echo_snapshot_rejected_field','fallback_static_invalidation']
NAMES += ['echo_raw_shape_bounds']
NAMES += ['orb_panel_assignment_failure_text','orb_passive_readiness_report','orb_readiness_collection_pure']
NAMES += ['orb_choice_observation', 'choice_presence_diagnostics', 'orb_diagnostic_lifecycle_freshness']
NAMES += ['orb_world_entry_hold', 'callboard_review_repairs']
NAMES += ['ownership_passive_diagnostics']
NAMES += ['locked_shape_capture','locked_shape_bounds','locked_shape_report','locked_shape_correlation']
NAMES += ['legacy_dps_conversion_served','legacy_dps_conversion_recovery','legacy_dps_conversion_refusals']
NAMES += ['orb_count_refusal_truthful','orb_count_refusal_fallbacks']
NAMES += ['legacy_dps_conversion_interrupted','legacy_dps_conversion_unsupported']
NAMES += ['community_pending_marker_counts','saved_mirror_assigned_description','tooltip_rank_presented_board']
NAMES += ['leaderboard_selection_publication','leaderboard_empty_detail_text','leaderboard_class_menu_close','community_link_draft_refresh']
NAMES += ['tooltip_marker_name_guild','wishlist_selector_truthful_context','wishlist_manage_menu_close','hud_quickstart_restore']
NAMES += ['peer_log_page_keep']
NAMES += ['saved_mirror_owner_description_reimport']
NAMES += ['legacy_dps_recovery_nonbest_personal','saved_mirror_link_only_description']
NAMES += ['saved_mirror_title_only_description','wishlist_unassigned_selector_context']
NAMES += ['saved_mirror_description_provenance']
NAMES += ['long_description_boundary_probe']
NAMES += ['saved_mirror_pipe_resubmit']
NAMES += ['saved_mirror_pipe_controls']
# Ten-group repair batch regressions (SETUP/EXPECT/GUARD; EXPECT fails at 8c by design).
NAMES += ['batch_class_capture_publication','batch_class_saved_import']
NAMES += ['batch_description_unseeded_edit']
NAMES += ['batch_locked_units_trust','batch_locked_units_envelopes','batch_locked_units_autolock']
NAMES += ['batch_locked_units_autolock_gates','batch_locked_units_display']
NAMES += ['batch_intensity_constants']
NAMES += ['batch_design_reassignment']
NAMES += ['batch_orb_spend_wording']
NAMES += ['batch_feedback_event_wiring']
NAMES += ['batch_hud_named_fields']
NAMES += ['batch_saved_locked_mirror']
NAMES += ['batch_journal_fallback_argument','batch_low_score_display','batch_slot_range_observation']
# Supplement r2: dynamic capacity, record partitions, locked partial target, wire records, restored Orb wording.
NAMES += ['batch_locked_capacity_trust','batch_locked_capacity_autolock','batch_locked_capacity_display']
NAMES += ['batch_autolock_locked_partial_target','batch_locked_wire_records','batch_orb_restored_wording']
# Issue #25 refused copy page (SETUP/EXPECT/GUARD; EXPECT fails at 8eb6a3a by design). Parent #25 stays open.
NAMES += ['triage_copy_refusal']

# Issue #29 triage regression (SETUP/EXPECT/GUARD; EXPECT fails at 8eb6a3a by design).
NAMES += ['triage_locked_diagnostics']

# Selectable appearance, the embedded Orb history page and the Build Progress presentation.
NAMES += ['ui_theme_appearance','orb_history_embedded','advisor_build_progress','advisor_build_progress_runtime']
NAMES += ['orb_mini_panel']
NAMES += ['hud_orb_mini_access']
NAMES += ['panel_screen_fit']
NAMES += ['ui_theme_native_templates']
NAMES += ['ui_theme_setup_dialogs']
NAMES += ['help_theme_appearance']
NAMES += ['log_viewer_theme_appearance']
NAMES += ['overwrite_warning']
NAMES += ['overwrite_warning_template_init']
NAMES += ['tome_wishlist_revisit']
NAMES += ['tome_wishlist_priority']
NAMES += ['tome_review_controls']
NAMES += ['tome_state_journal','tome_state_observation']
NAMES += ['tome_state_rows']
NAMES += ['overwrite_auto_gate']
NAMES += ['overwrite_warning_lifecycle']
NAMES += ['overwrite_warning_clock']
NAMES += ['server_status_reload_consumer']
NAMES += ['share_preparation_read_reuse','orb_panel_refresh_failure']
NAMES += ['orb_continue_affordance']
NAMES += ['overwrite_warning_welcome']

# Offline-peer lifetime and exact attribution regressions (actual modules, synthetic APIs).
NAMES += ['offline_peer_owner','offline_peer_lifecycle','offline_peer_notices','offline_peer_reentrancy']
NAMES += ['offline_peer_callbacks','offline_peer_scope_boundaries']
NAMES += ['offline_peer_legacy_dps']
NAMES += ['offline_peer_status_probe']
NAMES += ['startup_legacy_relay_pair_width']

# NX-03 slot projection catalog work (BOUND fails at 3d52b0e by design) and its semantic controls.
NAMES += ['stutter_slot_projection','stutter_catalog_semantics']
# NX-02 Orb display reconciliation work (BOUND fails at 3d52b0e by design) and its semantic controls.
NAMES += ['stutter_orb_display','stutter_orb_authority']
# NX-01 scheduled Echo catalog check work (BOUND fails at 3d52b0e by design) and its lifecycle controls.
NAMES += ['stutter_catalog_budget','stutter_catalog_lifecycle']
# CX-04 Orb run pump assignment reads (BOUND fails before the CX-04 fix by design) and its semantic controls.
NAMES += ['stutter_orb_pump','stutter_orb_pump_authority']
# NX-02 Orb display reuse expiry with display-only reads, backward clock and exact opt-ins (review B1).
NAMES += ['stutter_orb_display_expiry']
NAMES += ['dps_sync_digest_publication']  # DPS digest across an in-window catalog publication (public route).
# Nexus Saved Build selection across native Wishlist changes (Journal picker/gear destinations) and its boundaries.
NAMES += ['saved_build_wishlist_transition','saved_build_wishlist_destination_guards']
# AutoLock: a native Wishlist row is neither ownership evidence nor an unlock context (review 03 B1).
NAMES += ['saved_build_wishlist_autolock_guard']
# Wishlist Editor entries follow the Nexus Saved Build selection; never a native Wishlist index (review 03 N1-N3).
NAMES += ['saved_build_wishlist_editor_context']
# Evidence-pending role picker: assignment follows the Nexus selection; an unknown native read refuses (review 07 R1, U).
NAMES += ['saved_build_wishlist_evidence_picker']
# Build Progress details: a validated Pending list is not drawn twice; unknown summaries keep raw lines (approved cleanup).
NAMES += ['journal_pending_summary_dedup']
# UX M1: persistent truthful save/assignment result and captured-destination confirmations (EXPECT fails at 84de977 by design).
NAMES += ['ux_save_assignment_result','ux_captured_destination_labels']
# UX M2: replayable setup, manual recommendation marker/charges consumer, direct Help pages and chooser routes (EXPECT fails on accepted M1 by design).
NAMES += ['ux_setup_replay','ux_manual_recommendation','ux_help_navigation']
# Priority user bug: one logical Wishlist Create uploads once; new same-name Wishlists get copy names (EXPECT fails on delivered1704 and pre-fix current by design).
NAMES += ['wishlist_create_once','wishlist_unique_names']
NAMES += ['flexible_plan_player_choice']
NAMES += ['flexible_plan_editor_handoff']
NAMES += ['manual_external_orb_refresh']
NAMES += ['manual_refresh_projection_consistency']
# UX M3: Save changes vs Save & assign intents, bound destinations, truthful partial/unconfirmed results, Auto consent and scope (EXPECT fails on accepted ea3268a8 by design).
NAMES += ['ux_save_intents','ux_auto_assignment_consent','ux_automation_scope']
# UX M3 review repair: a spaced Save changes keeps its bound confirmation; every Auto-ON assignment route asks before any role or assignment write (EXPECT fails on combined-03 2594d591 by design).
NAMES += ['ux_save_retry_intent','ux_assignment_consent_routes']
# UX M4: captured destination presentation, one qualified count vocabulary, record scope/detail and terminology lint (EXPECT fails on accepted M3 ab3cb307 by design).
NAMES += ['ux_destination_context','ux_qualified_counts','ux_record_scope_terms']
# UX M5: a separate, confirmed Share of your own Saved Build (Copy stays draft-only); the saved Sync mode shown, never set, in one vocabulary matching actual sends (EXPECT fails on accepted M4 23109b90 by design).
NAMES += ['ux_share_confirmation','ux_sync_disclosure','ux_sync_disclosure_sends']
# UX M5 14d: the optional account-level Sync mode choice (LP-12), its applied transitions, the Library status fit (MB1) and the automatic DPS Record Loadout page disclosure (MB2) (EXPECT fails on preimage d15ba07c by design).
NAMES += ['ux_sync_mode_choice','ux_sync_mode_transitions','ux_sync_status_fit','ux_sync_dps_page']
# M5 catalog cause witness (first stage): replays catalog_idle_frames lines 11-117 and prints passive C1-C5 observations of its preparation-window frame; no remedy (the first full-run failure at catalog_idle_frames:113 stays NOT_ESTABLISHED).
NAMES += ['catalog_idle_frames_witness']
# M5 P-ALIGN-1 alignment probe: fresh in-process boots that vary only the idle frames before the first write of the catalog_idle_frames sequence and record how the preparation-window ticket settles; observation only, no remedy (the first full-run failure at catalog_idle_frames:113 stays NOT_ESTABLISHED).
NAMES += ['catalog_idle_frames_alignment_probe']
# M5R2-MB1: a confirmed own Saved Build Share is the explicit Share operation; its actual admission or final refusal is stated after the local save; two runtimes (EXPECT fails on closed aeb35417 by design).
NAMES += ['ux_share_admission']
NAMES += ['ux_share_reshare']
# UX M6: named Resume target and its full-window review after a target change, fixed separate Pause/Resume, and layered recovery, usage and Continue-history wording on the Orb window, strip, mini panel and history (SETUP/EXPECT/GUARD; real handlers, synthetic services).
NAMES += ['orb_target_review','orb_fixed_pause_resume','orb_recovery_layers']
# UX M7 (not accepted): setup checklist/status, Orb rendered-key review and recovery vocabulary, Share approval retirement and linked-DPS disclosure, Retry Share feedback, contextual Help (EXPECT predicted to fail on accepted M6 0924d06a, by design; not executed by the author).
NAMES += ['ux_setup_checklist','ux_status_composition','orb_review_identity','orb_recovery_vocabulary']
NAMES += ['ux_share_approval_retirement','ux_share_linked_dps','ux_retry_share_feedback','ux_context_help_access']

# Wall-clock limit for one test process. It is a runner limit only: no test, timer or budget reads it.
DEFAULT_TIMEOUT_SECONDS=45
# Exact test names with a larger limit; every other test gets DEFAULT_TIMEOUT_SECONDS. No patterns.
# Through a local LuaJIT bridge they passed in 42-43 s and 58-61 s; hosted CI run 36000257959
# (ubuntu-latest, apt luajit) stopped both at 45 s.
# main() refuses a name here that is not in NAMES, so a misspelt name cannot silently get 45 s.
# #114 follow-up: orb_bounded_recovery, automation and community_failure_hold took 37.5-39.1 s,
# 28.4-32.1 s and 29.1-33.2 s on the fastest hosted runners (catalog_root_capacity 7.3-7.6 s; runs
# 44249390173 attempt 1 and 44088186649 job 134056099737) and hit 45 s on slower ones
# (catalog_root_capacity 9.6-11.5 s; 44088186649 job 134056099608, test.9096 base, and
# 44249390173 attempt 2). Locally they take 30 s, 25 s and 26 s, identical before and after the
# 9101 rolling changes. 90 s is about 1.5x the slowest observed runner's projected time.
# auto_reason_languages (seven languages, a full boot per scenario) takes 28.1-28.2 s locally, as
# orb_bounded_recovery (29.3 s) does. Hosted run 46907342357 stopped it at 45.03 s (literal-head job
# 143553037102) and 45.07 s (merge job 143553037743), where orb_bounded_recovery took 62.9 s and
# 51.7 s and automation 49.7 s and 40.4 s (2.1x and 1.7x local): a projected 48-61 s, so it
# takes orb_bounded_recovery's 90 s.
# orb_reason_languages (seven languages, a fresh Orb world per case) takes 23.4-23.6 s locally at
# c3ac6692 (21.7-21.8 s before its two auto_assign_wishlist_first cases). Hosted run 47004465035
# stopped it at 45 s in both jobs (literal-head 143905701842, merge 143905701859), where
# auto_reason_languages took 65.4 s and 65.9 s, orb_bounded_recovery 59.8 s and 60.3 s and
# automation 48.0 s and 48.3 s (2.0x local): a projected 47-48 s, so it takes the same 90 s.
# community_auto_share_public_best (four paired scenarios, each two full runtimes with reloads)
# takes 44 s locally; at the 2.1x seen on hosted runners that is about 93 s, so it takes 150 s.
TEST_TIMEOUT_SECONDS={'catalog_root_capacity':120,'sync_admission_traffic_acceptance':120,
    'orb_bounded_recovery':90,'automation':90,'community_failure_hold':90,'auto_reason_languages':90,
    'orb_reason_languages':90,'community_auto_share_public_best':150}

# Issue #132: an accepted Wishlist upload stays bound to the editor/Create context and draft that
# authorized it (SETUP/EXPECT/GUARD). Categories are pinned to the fixed public base bc5f495, whose
# post-upload check compared the draft token only: EXPECT is predicted from source to fail there
# (equal-content replacements, the bookkeeping after a host error that follows an equal-content
# Copy, the partial notice that names the upload and its next step); GUARD is predicted to hold
# there. Each check also states its source-predicted outcome at 791cdcc (context check) and
# 9c60456 (draft identity); these are predictions from source, not recorded executions.
NAMES += ['wishlist_upload_context']
# #151: pure local-pool codec (EXPECT fails on docs-only 15dace7 by design).
NAMES += ['flexible_plan_persistence_codec']
# #151: private Store pool seam and FlexiblePlanStore.New Read/Save/Clear through real boot/reload (EXPECT fails before the seam by design).
NAMES += ['flexible_plan_persistence_store']
# #151 retention: measured maximal-pool startup work against actual PumpCaps/SourceBounds, a 28,672-byte sibling, released 9049 and current peers keep the key; no pool message or action.
NAMES += ['flexible_plan_persistence_retention']
# #151: chooser SavePool/LoadPool/PersistenceState, owned Load/Clear consent and the visible Save pool/Load saved controls over the real facade (EXPECT fails at 4c92d3f by design).
NAMES += ['flexible_plan_persistence_chooser']
# Issue #131: guided setup coach flow/navigation and receipt/read-back evidence (EXPECT fails at 2b287ef8 by design).
NAMES += ['guided_setup_flow','guided_setup_readback']
# First entry routing: a healthy first use is the guided setup coach; Help's primary Setup / Welcome opens it; declines, read-only and refusals stay honest (EXPECT fails at f67ba51e by design).
NAMES += ['guided_first_entry']
# Issue #131: the guide's place kept per character across an offline reload; every outcome read again; read-only, foreign and loading kept session-only (EXPECT fails at dfcca312 by design; native reload NOT_RUN).
NAMES += ['guided_setup_resume']
# Issue #163 UI review prototype: shared status vocabulary and grouped navigation with existing labels.
NAMES += ['ui_review_navigation']
# Setup Alternative (Codex review4): the setup window's and checklist's Help open the guarded coach, the manual is a separately named Reference; warning-open refusal falls back to Reference; 420 px / 125% and declared text-model geometry (EXPECT fails at the review3 cut by design; native NOT_RUN).
NAMES += ['setup_help_entry_points']
NAMES += ['full_ui_workspaces']
# Issue #163: dedicated Settings window delegates to guarded owners; navigation reads only.
NAMES += ['full_ui_settings']
NAMES += ['full_ui_plan_routes']
# Issue #163 Play panel (Claude Design full UI): offer cards, the offer heading, the waiting state and the Auto ON line; cards never choose (EXPECT fails before the change by design).
NAMES += ['play_offer_cards']
# Issue #163 Play panel summary (Claude Design full UI): compact plan progress with Details, the Difficulty / Soul Ash line, your vs best known DPS rows and the Orb run line (EXPECT fails before the change by design).
NAMES += ['play_panel_summary']
# Issue #165: the header Options button: its localized label with the code-owned trusted-notice "!", its hover, header line 1 geometry at 420 and 640 px and 125% text in both Difficulty / Soul Ash HUD modes, and its read-only menu route (synthetic fixtures; native glyph widths NOT_RUN).
NAMES += ['panel_options_label']
NAMES += ['panel_original_design']
# Typography correction (reviewed revision 2): the Nexus-owned fonts follow GameFontHighlightSmall from 1x to 2x, never under 10 / 12 / 14, and the heading row's charges cell is 72 px x font scale in the room the shown heading leaves, never under 72; derived cells, heading form kept, native 10 at exactly 72 (EXPECT fails at 0dfbcf64 by design; native glyph widths NOT RUN).
NAMES += ['panel_native_font_metrics']
# Native QA test.163037 (source 328868e8): after start-up the client shortens the main panel's Wishlist caption, CALLBOARD label and PROGRESS caption, whose boxes are measured in the first render while the panel is hidden and has never been shown; on a client that reports another width for such a text (the one measured never-shown / shown pair, a fixture value for these labels) each label must fit once the panel is first shown, with no Details click, no added room, no font, scale or saved-choice change and no idle polling (EXPECT fails at 328868e8 by design; synthetic client model, native NOT_RUN).
NAMES += ['panel_first_render_label_widths']
# Native QA test.163008: window Help opens the guided coach and a labelled Reference opens the window's manual page; Options offers direct choices (no Manage submenu); Hide details collapses the Play detail section and its space, Show details restores the same counts, reload starts collapsed; Display Settings opens clear of the editor's upper-right controls at scaled and edge layouts (EXPECT fails at 0e5b84d7 by design; native NOT_RUN).
NAMES += ['native_qa_163008']
# Issues #131/#163 guide slice after native QA test.163008: the Wishlist the active Saved Build follows says Assigned now apart from the coach's single choice (duplicate-content identity, failing/missing/changed/inactive reads, replay and offline reload, honest summary); choice cards use the client round radio mark (UIRadioButtonTemplate); Step 7 rows show an icon and 12 px word with Go to step as a link on the row; a missing/failing active Saved Build reader is unknown, never a retained first-run plan; the coach is held by its top; Reference topics open in-view articles (Escape article -> topics -> step -> close) and Open full Reference is the separate manual route; the summary words its rows as the guide's own progress (EXPECT fails at 0e5b84d7 / 9bf92559 by design; native NOT_RUN).
NAMES += ['visual_guide_context_163009']
# Issue #163 workspace composition: opaque bases under styled windows and Nexus tooltips, the Theme primary fill; Records title/scope/selection prompt/scroll cue; Explore catalog version on hover and a no-selection detail; Plan search placeholder, primary Save and an Auto-manage label clear of My Builds; the Orb window's Start reason under Start (EXPECT fails at 9bf92559 by design; offline model only, native NOT_RUN).
NAMES += ['visual_workspaces_163009']
# Native acceptance of test.163009, Options menu: the shared DropDownList<n> showing a Nexus menu gets one opaque fill under its rows only while it shows that menu (UIDROPDOWNMENU_OPEN_MENU plus visibility); submenus, a level made on demand, close/reopen, other addons' and game menus reusing the lists, stock handlers and tooltip ownership, over a synthetic FrameXML dropdown written from the build-12340 export contract (EXPECT fails at a9ff2eda by design; native opacity NOT_RUN). M8/M9 (native test.163012) guard the Options toggle across ordinary renders, a foreign menu kept through them, and Pause / Resume through the stock row click (list hidden before the callback, owner once, title at once).
NAMES += ['native_dropdown_ownership']
# Native acceptance of test.163009, Play Details: five missing and seven extra distinct names show two names and +3 / +5 more as separate measured one-line rows, whole inside their columns at default, taller and 125% text and both no-wrap readings; held top, downward growth / edge clamp, collapse of all four categories and every row, memory-only reload (EXPECT fails at a9ff2eda by design; native fit NOT_RUN).
NAMES += ['native_details_measurement']
# Issue #126: the mirrored difficulty is only the hardmode service's confirmed state (IsDifficultyKnown exactly true, GetCurrentDifficulty 1..6), read passively; compact HUD text and the selected Hardcore draft are never the difficulty; unknown stays the generic caption through the real TOC/Main/ViewModel/Panel (EXPECT fails at 9bfb2bb9 by design; native NOT_RUN).
NAMES += ['server_status_difficulty_authority']
# Issue #21 Stage A: a Community or Leaderboard scroll that keeps the exact bound virtual window (same rows, revisions, selection, layout and checked-out frames) does not release and rebind it; wheel steps, clamping, the overflow cue and every data, dirty, filter, selection, layout, resize and failure rebind are kept (EXPECT fails at 9bfb2bb9 by design; native flicker and frame timing NOT_RUN).
NAMES += ['community_scroll_same_window','leaderboard_scroll_same_window']
# Leaderboard top-100 display: every Leaderboard path (synchronous and resumable ViewProjections, the real window and its no-projection fallback) shows exactly the first 100 rows of the old full output after all filters and ranking over the entire eligible board, including real-pair combined eligibility, class rows from beyond the overall top 100 and a tie across position 100; preparation stops at the cut; the full DPS board, its cursor, tooltip ranks and stored records are unchanged (EXPECT fails at d14fa7eb by design; native NOT_RUN).
NAMES += ['leaderboard_top100_display']
# Issue #167: the attached main-panel Orb strip of a settled finished run has its own session-only Hide; the same run stays hidden through ticker refresh and panel re-render, a different run (same numbers), active, pending, paused or recovery state stays shown, a stale click is refused, and nothing is spent, saved or changed (EXPECT fails at c7e4d7cd by design; native NOT_RUN).
NAMES += ['orb_strip_dismiss']
# Issue #168 (panelA): plain-left drag of the main panel from its background, grip and every passive label, count, card and icon through one owner (one StartMoving / StopMovingOrSizing, panelX / panelY saved once in UIParent units, only after a real move with valid reads); clicks, right drags and a second start do nothing; editor counts, difficulty and buttons are excluded; root / origin hide ends a move, the render transaction does not; hover areas fit their text (EXPECT fails at c7e4d7cd by design; native pointer capture NOT_RUN).
NAMES += ['crimson_panel_drag']
# Issue #170 (panelA): Options > Main panel size, 50%-150% in 5% steps with Reset to 100% (key removed); panelScale absent/malformed reads 100% without a write, explicit requests clamp and step; the choice is the main panel's FitToScreen ceiling (other callers keep 1) with Reduced to fit your screen shown and never saved; physical top-left kept on a size change, no panelX / panelY write; UIParent-unit drag save at 150%; no rescale during a drag; no other frame rescaled; read-only root session-only (EXPECT fails at 025d0ea by design; native pixels NOT_RUN).
NAMES += ['crimson_panel_scale']
# Issue #171 (panelA, UI slice): Options > Session over a boundary double of the frozen Nexus.SessionPause API: unavailable/malformed API shown as not available and never labelled paused; render/Options/Help call no Pause or Resume; one Pause / Resume per click, Nexus paused in the title and roll status, Resume with its note, no refresh step or Auto toggle; failing or unconfirmed Pause not shown as paused (EXPECT fails at e1183fd by design; whole-addon pause and native NOT_RUN).
NAMES += ['crimson_panel_pause']
# Issue #169 (panelA): short Auto hover (state, next action, consequence; OFF, selected ON, held, refused click, session pause) naming Options > Auto explained, which opens the Help Auto page with every former disclosure and current permission values; Options > Questions (FAQ) page and tab; reading changes nothing (EXPECT fails at e1183fd by design; native tooltip drawing NOT_RUN).
NAMES += ['crimson_panel_auto_help']
# Auto-pick by rarity as the alternative to a Wishlist: Plan's button and chooser row, the guarded removal of only the verified destination's assignment (asked first, cancel and every changed, unknown, failed or pending-Save case change nothing), no Auto start, no permission change, and Play's selected / Auto OFF / paused / level / ON words from real facts.
NAMES += ['rarity_auto_pick_mode']
# Independent review of the panelA slices (#168, #170, #171, #169): a render's hide reaching the drag origin keeps the move while a real hide or origin removal ends it once; Charges, recommendation and Details-heading hovers fit their text; Callboard title/objective tooltips suppressed after their producers during a move; a centre saved at a fitted size survives a fresh load; FitToScreen refuses infinite sizes; an unreadable pause Status is unknown, not unpaused; a confirmed pause is the Auto hold over stale state words (EXPECT fails at 4358349 by design; native NOT_RUN).
NAMES += ['crimson_panel_review_fixes']
# Issue #171: whole-addon session pause (Nexus.SessionPause): ordinary Auto held without an OFF/ON toggle, Orb runs held and never resumed by Resume, Sync/share/DPS quiet, memory-only lifetime (synthetic fixtures; native NOT_RUN).
NAMES += ['session_pause_auto','session_pause_orb','session_pause_sync','session_pause_dps','session_pause_lifetime']
# Issue #171 review repairs: pauses raised inside final callbacks (Orb pick boundary/refresh, option, tome, upload, wire, whisper, Details) stop the unsent work; a timely ACK settles a pre-pause HELLO; stale preparing Sync and queued handshakes end; paused start-up joins nothing (native NOT_RUN).
NAMES += ['session_pause_final_boundaries','session_pause_sync_settlement']
# Issue #171 second review repair: a correlated answer to a Sync request sent before a pause still settles after Resume; the old grant sends nothing more (native NOT_RUN).
NAMES += ['session_pause_sync_receive']
# Issue #171 third review repair: a pause raised inside the transport's pre-submit observers (send_settled, send_attempting) stops the stale packet before submission with no attempt counted; a send already entered keeps its result (native NOT_RUN).
NAMES += ['session_pause_transport_observers']
# Issue #172: after an explicit Continue, a newly approved running Orb run keeps the ordinary pump cadence; idle late observation and restored receipts stay slow (synthetic timing; native NOT_RUN).
NAMES += ['orb_continue_running_cadence']
# Crimson composition (#167, #171, #169): the real SessionPause loaded from Nexus.toc, driven through the panel's registered Options rows (Pause, Resume, Auto explained, Questions), its title, roll status and Help pages; an approved Orb run held by the global Pause stays PAUSED with the same run after the panel Resume; the attached strip of that run and of a finished run with unknown outcomes stays shown without Hide and a kept Hide callback cannot hide it, while a settled run's Hide works; Auto OFF, saved roots and counted calls unchanged (EXPECT fails before the core lane is merged; read-only EasyMenu observer; native NOT_RUN).
NAMES += ['crimson_pause_panel_orb_integration']
# Native test.163012 (#165, #168): a successful render no longer hides the shown root or its descendants, so an Options click and a plain-left move straddling an ordinary render are kept under an explicit input-loss model; a failing render still hides it and ends a move once (EXPECT fails at b1ef408; native pointer capture, focus and hit order NOT_RUN).
NAMES += ['native_panel_input_continuity']
# Issue #169 (with #131 / #163), owner-approved FAQ readability: each Reference > Questions (FAQ) question is a gold line of its own, answers keep the white body font, groups are one more blank line apart; wording, other pages and passive reading unchanged; measured height and scroll range cover every wrapped row at the stated font models (EXPECT fails at b1ef408; native colour, contrast and glyph fit NOT_RUN).
NAMES += ['faq_readability']
# Owner-approved usability follow-up 2026-10-30, Panel/menu lane (#171, #165, #174, #164, #175, #169; displayed items 1, 2+9, 7, 8, 12, 14, 15): confirmed-pause banner with one Resume, unknown/failed pause honest; shorter grouped Options with every distinct route and current setting values; complete cached extra-copies window that stays truthful after a failed render and fits the screen; once-per-hide restore guidance; plain update copy; Soul Ash / Intensity / DPS hover; header FAQ shortcut; visible Auto OFF unchanged (synthetic fixtures; native NOT_RUN).
NAMES += ['owner14_panel_usability']
# Owner-approved usability follow-up 2026-10-30, Wishlist editor lane (#173; displayed items 3, 4, 6): the locked-slot automation caption readable without hover, always-visible counts and Owned text with long UTF-8 / escaped-pipe names and measured row pitch at default, 16 px and 2.0 text, and the destination row's assigned-now versus opened wording; reading changes nothing (stated font models only; native fit NOT_RUN).
NAMES += ['owner14_editor_usability']
# Owner-approved usability follow-up 2026-10-30, guide/Help/shared-copy lane (#131, #173, #169; displayed items 5, 6, 11, 13): shorter plain coach wording with consent, refusal and saved place kept; UserText.DestinationFields assigned now versus captured; Help page tabs apart from window buttons; one checklist marker language beside status words; every Auto OFF wording exact (EXPECT fails at f8cce3f4 by design; native NOT_RUN).
NAMES += ['owner14_guide_help_usability']
# Issue #147 S1: shared runtime/offline localization parity corpus (tests/prototype/fixtures/l10n_parity) through the unchanged core/Localization.lua under the harness Lua; P19/P20 native behaviour UNKNOWN (synthetic offline evidence; native NOT_RUN).
NAMES += ['localization_parity']
# Full visible-UI localization (#143-#148): the bounded 4096 cap, the block kind and the typed template kind of core/Localization.lua; text/format rules unchanged (synthetic offline; native NOT_RUN).
NAMES += ['l10n_full_contract']
# Full visible-UI localization: Settings selects Options rows by stable semantic identities, never English titles, so translated menus keep every setting; stale-click refusal kept (native NOT_RUN).
NAMES += ['l10n_settings_identity']
# Issue #144 passivity (family-144 PD1/PD3): passive Build Library/Leaderboard open, refresh, show and select write no saved filters (even same-value) and queue no loadout request; explicit filter choices and lock-in unchanged; incomplete Leaderboard row reachability UNKNOWN (native NOT_RUN).
NAMES += ['l10n_passivity_library']
# Full visible-UI localization: every declaration has admitted English, every Text/Format key literal in a TOC runtime source is a reviewed key of the matching kind, and no reviewed key lacks a consumer (static source + real seam; native NOT_RUN).
NAMES += ['l10n_catalog_consumers']
# Full-UI pseudo-locale support guards (early review FULLUI-FOUNDATION-1/2): tooltip capture restores every method incl. inherited nil originals on success and failure; an unmatched pseudo opener never hides English (synthetic; native NOT_RUN).
NAMES += ['l10n_pseudo_support_guards']
# Full-UI family library (helper a6a913ced96885815): Build Library window, detail states, Sync mode dialog and hovers through the seam under a pseudo pack; English, long and missing-entry fallback runs; passive re-render/hover/select (synthetic; native NOT_RUN).
NAMES += ['l10n_ui_library']
# Full-UI family chat (helper a35a4b3aaf9604e36): chat lines, ~40 slash commands, lifecycle/update notices and view-model labels through the seam under a pseudo pack; exact English via the UserText rewrite path; fallback, slots, passivity (synthetic; native NOT_RUN).
NAMES += ['l10n_ui_chat']
# Full-UI family records (helper ab3569b2cf0edc78d): Leaderboard, loading status, log viewer, support report window and release note through the seam under a pseudo pack; support payload bytes identical across languages; passivity (synthetic; native NOT_RUN).
NAMES += ['l10n_ui_records']
# Full-UI family hud (helper ae8fa98fd17184856): Readout builders and charge legend, Theme, unit tooltip, Callboard, server notice and layout labels at their real receivers under a pseudo pack; exact English, unknown vs zero (synthetic; native NOT_RUN).
NAMES += ['l10n_ui_hud']
# Full-UI family usertext (helper a1d43a30c9cab02fd): every visible UserText output except T.Guide through the seam from the real raw inputs; exact English, raw codes kept, count/zero/unknown distinct, one real Panel render (synthetic; native NOT_RUN).
NAMES += ['l10n_ui_usertext']
# Full-UI family journal (helper ad1d915f09b0c1c32): Echo Journal Nexus Progress tab and Plan alternatives chooser through the seam under a pseudo pack; dialogs, slots, missing-entry, English and UTF-8 boundary runs (synthetic; native NOT_RUN).
NAMES += ['l10n_ui_journal']
# Full-UI family panel (helper a47a23a0761650bb8): main panel header, footer, workspaces, cards, details, hovers and every Options menu level at the real receivers under a pseudo pack; English, long and missing-entry runs; passivity (synthetic; native NOT_RUN).
NAMES += ['l10n_ui_panel']
# Full-UI family wishlist (helper a3e168aca82c2c089): Wishlist editor, display popup, chooser, menus, popups and on-screen Wishlist under a pseudo pack; slots, fallback, English, passivity (synthetic; native NOT_RUN).
NAMES += ['l10n_ui_wishlist']
# Full-UI family orb (helper a2e9c1797a97d607b): Orb window states, history, Continue chrome, strip, mini panel and hovers under a pseudo pack; runtime texts mapped at display; no spend/action/send/write (synthetic; native NOT_RUN).
NAMES += ['l10n_ui_orb']
# Russian font rendering (reports on public test 9116): in a Russian session the Nexus-owned fonts, the HUD Options button and the Wishlist editor's labels and buttons take the bundled PT Sans face at unchanged sizes, across a reload; a Polish session takes the same face for its Latin Extended-A letters, and the face maps every character the Polish and Russian packs draw; English, French, German, Spanish and Portuguese sessions and every client font object are untouched (synthetic font model; native glyph rendering not proven).
NAMES += ['russian_session_face']
# Russian UI completion: the ruRU pack holds an accepted entry for every English key through the runtime loader (the 40 meanings it lacked resolve from the pack with their placeholders and slash commands; English shows the exact English; each of the other five packs holds an accepted entry for every English key too), and the editor's instruction line is no wider than the English one in the bundled face (font advance widths; offline, not the client's rendering)
NAMES += ['russian_catalog_complete']
# Russian text outside the HUD and editor (field reports on private test 9118): in a Russian session the first-launch warning, the Welcome, the checklist, the guided coach and the settings window take the bundled face at unchanged sizes, and a tooltip of a Nexus frame takes it per line and gives the client font objects back on hide or another owner; in English and French only the Russian row of the Language settings and its hover text take it, nothing else is read or changed and the shared tooltip is not hooked before that; the editor's New Wishlist button has the shorter Russian label (synthetic font and tooltip model; native rendering not proven)
NAMES += ['russian_surface_faces']
# Russian menus and start-up windows (tester reports on private test 9119 and its review): rows of a Nexus menu in the client's shared dropdown lists take bundled-face copies of the client font objects they hold (every row in a Russian session, only the Russian language row otherwise) and get the very objects back on close, a closed submenu and another addon's menu; a Language settings slot keeps its colour and alignment after the Russian row; the loading window (also one built before the language is set), the release note and the shared start-up window take the face; the drag grip's hover says Shift and left button; both Auto-manage hovers are Nexus tooltips (synthetic dropdown, font and tooltip model; the client's dropdown code and rendering are not observed)
NAMES += ['russian_menu_faces']
# Russian workspace and Help tabs (tester screenshots; exact build not stated): in a Russian session the workspace tabs (open and not open), Help, Reference and titles of the Build Library and the Leaderboard after FullUIWorkspaces.ApplyHeader, the Help window's page tabs (the disabled open one and the enabled others, across a page change), and every label and template button of those three windows hold the bundled face at unchanged sizes; English and French read and change nothing; no Russian text says "список желаний" (synthetic font model; native rendering not proven)
NAMES += ['russian_workspace_faces']
# Russian and Polish glyphs in the Orb window and the Journal's Wishlist strip (native test of 9127 without another UI addon: question marks and wrong diacritics there): in a Russian and a Polish session every label and template button of the Orb window's run page, history page and copy view, of the Journal strip and of its picker (empty row, rows made at a later open, Unassign row) holds the bundled face at unchanged sizes; English and French read and change nothing; no client font object is set (synthetic font model; native rendering not proven)
NAMES += ['session_face_orb_journal']
# Polish main Orb on test.9128-431c907a (native: the Wishlist line stayed in the client face until the face pass ran on the open window): under a modelled client rule (a SetFont made while the window had never been shown is dropped at its first Show), opening the Orb window leaves its Wishlist line and every run and history label in the bundled face in Polish and Russian, also after reopen, when opened on the history page first, and when the window was built before the session language was active; no font is set on a refresh tick; English and French unchanged (synthetic font model; the client's rule and glyphs are native evidence)
NAMES += ['session_face_orb_first_show']
# The Wishlist editor's save-result line in Polish (native tests of 9127 and 9130, without and with ElvUI): after Create unassigned the Polish line beside Assign now leaves 10 units of its 330 width in both natively measured configurations (bundled PT Sans advance widths at the effective sizes calibrated from four native readings: 11.25 for nominal 10, 13.2 for ElvUI's 12) and is no wider than the English line; heading saved and not assigned, body the plan and the player's own choice; the English line is unchanged; the hover repeats it whole; an idle editor sets it no more often than in English (calibrated offline widths; the client's rendering is native evidence)
NAMES += ['polish_save_result_fit']
# The Wishlist editor's top context row in Polish for a remembered empty Saved Build (native tests of 9130, without and with ElvUI: the state cell cut at the right): the row made as the editor makes it shows every Polish cell whole with 40 units to spare, gaps included, in both configurations (bundled PT Sans at factors extrapolated from the small-font calibration, conservative against the native cut point it reproduces at 1.09); English shows its exact four cells; a repeated update is settled (calibrated offline widths; the client's rendering is native evidence)
NAMES += ['polish_destination_row_fit']
# The Wishlist editor's mouse wheel past the bottom of a list (independent performance review of 9131, 2026-12-02: each such notch redrew the unmoved list): at the bottom of the catalog and of the Selected list, 20 notches past the bottom cost no more text writes or width/height reads than 20 plain refreshes and leave the rows as they were; a notch that moves still redraws and moves, in both directions; the wheel still refreshes; a list that shrank is still clamped (synthetic widget counts, not native frame time)
NAMES += ['wishlist_wheel_edge']
# Community Builds scrolling (independent performance review of 9131, 2026-12-02: 20 alternating real wheel notches read 100 full records): an ordinary row's card data is read once per publication and kept as a private copy with only the icons a card shows; 20 notches read only rows first shown; every bound card keeps its title, icons and +N count; a build library revision reads again; a click still selects and highlights; Saved Build mirrors stay read live (synthetic counts, not native frame time)
NAMES += ['community_scroll_record_reads']
# Orb Help and the Orb window's run line in all seven languages (independent first-use review, rank 1: they said an unanswered request is never repeated, but one overdue redraw may be sent again and can spend another Orb): Help > Orbs and the Orb window, opened through their own entries, name the one redraw sent again after 20 seconds and no longer say never repeated; the pre-reload record paragraph is unchanged (synthetic; draft translations)
NAMES += ['orb_help_redraw_retry']
# One setup action in the coach's Welcome (independent first-use review, rank 2: New to Nexus and I already have a Saved Build chose the same seven steps): in all seven languages Help opens the coach on a Welcome step with exactly two choices, the pack's Set up Nexus row and Just look around, and no persona title; setup is the seven steps, Just look around the four-step lesson; a place kept as existing is still the setup route and is not rewritten (synthetic; draft translations)
NAMES += ['guide_one_setup_route']
# Reference and the Orb window opened before start-up sets the saved Russian language (native QA of 9131 and 9132 without ElvUI: Reference > Orbs in the client's Latin face on every later open): in a client-face and an ElvUI-like mode, Reference > Orbs opened early and again shows every part and the topic card in the bundled face with a late session's text and wrapped heights; the Orb window left open shows its lines in the bundled face from its next refresh; reopening and later ticks set no font; English unchanged (synthetic font model; native rendering pending)
NAMES += ['reference_face_after_activation']
# The Orb window's balance line with the Start/Stop run sentence (native QA of 9133, Russian with ElvUI: the sentence was cut at the line's 34-unit cap): in a client and an ElvUI-like font mode and in all seven languages, the line holds its whole wrapped text (it may take up to 72 units while it shows that sentence; 34 otherwise) (modelled PT Sans widths and rows; native fit pending)
NAMES += ['orb_balance_run_line']
# Idle Orb texts no longer name the removed maximum (2026-12-02), in every language.
NAMES += ['orb_idle_no_maximum']
# The mini panel's usage hover and the coach's Orbs topic describe Start/Stop (2026-12-02), in every language.
NAMES += ['orb_usage_reference_wording']
# The Build Library's Sync Now after a receive window with no answer (scratch repro on 9127: receiving off, view clean, binds unchanged, button still Listening): once the windows of a real Sync Now end, the button says Sync Now and the line no longer says it is listening, with no rebind or deferred refresh; the ended window is stated once and an idle Library renders no status again; a window whose data changed still publishes once (synthetic; no peer, native NOT_RUN)
NAMES += ['library_listening_expiry']
# Russian auto-pick hover (tester report on private test 9121): the hover of Plan's Auto-pick by rarity button and chooser row shows the ruRU pack's heading, rule, state reason and click line with the destination in the pack's shared Saved Build wording, on every state and destination path, and a French, German, Spanish, Polish and Portuguese session shows its own pack's four lines the same way; an English session shows the four English lines exactly as before, a missing entry or an absent seam shows the whole English line, the mode's chat and confirmation words stay English, and hovering changes nothing (synthetic tooltip capture; the client's tooltip width, wrapping and glyphs are not observed)
NAMES += ['rarity_tooltip_russian']
# Translations that follow the current English (request of 2026-11-28): in each of the six languages the 35 Help, hover and FAQ entries whose English the Orb rework and the Shift-drag change rewrote resolve from the session's pack and no longer name an Orb maximum, Pause or Resume, name the Shift key and the Tome checkbox where the English does, and the Help window's Orbs page shows the current steps; English shows its English (synthetic; named terms only, the wording is unreviewed draft)
NAMES += ['l10n_orb_help_current']
# The auto-pick by rarity choice in every language (request of 2026-11-28): its chat lines, confirmation, state words and the
# /nexus leveling lines are the session pack's in each of the six languages, one language a sentence, English byte for byte as before.
NAMES += ['rarity_choice_languages']
# The same words reached through real triggers (release check of 2026-12-03): each state of the mode, as a player reaches
# it, says the pack's own word on the Play header, Plan's destination row and the chooser's row, and Plan's rarity button,
# pressed while the assignment cannot be known, prints one whole red line with the pack's words for each real reason.
# Synthetic; no native fit or fluency (a row cut by width is listed, not judged).
NAMES += ['rarity_choice_real_triggers']
# Texts a session in another language still showed in English (request of 2026-11-30), each in English and the six languages
# through its real trigger, English byte for byte as before, raw engine strings unchanged. Synthetic; no native fit or fluency.
NAMES += ['tome_popup_languages']
NAMES += ['orb_reason_languages']
# Issue #147: the ten Orb fallback sentences this release added to the Orb phrase book, in a pseudo
# session: the four the unchanged adapter says under an injected host fault are shown on the status
# box, strip and mini panel (with consistent-host and missing-entry controls); the six without any
# route are recorded, not counted. A driver of tools/l10n_consumer_witness.py. Tests only.
NAMES += ['l10n_orb_fallback_reach']
# Issue #147: the sentences of the Start/Stop Orb automation (23 keys of this release) reached by their real
# triggers in a pseudo session and read from the visible status box, strip, mini reason, Start line and
# notice, with a missing-entry control per case. Shares l10n_orb_pseudo_support.lua. Tests only.
NAMES += ['l10n_orb_run_reasons']
NAMES += ['auto_reason_languages']
# Issue #147: the scenarios of auto_reason_languages (handed over by its AUTO_REASON_SCENARIOS_ONLY switch) once more in
# a pseudo session, read only from what the Options hover, recommendation line, Auto hover, Reference Auto page, panel
# and chat received, with a missing-entry control per scenario. A driver of tools/l10n_consumer_witness.py. Tests only.
NAMES += ['l10n_auto_reasons']
# Issue #147: rarity_choice_real_triggers, rarity_choice_languages and tome_popup_languages once more in one pseudo session
# (their L10N_PSEUDO_SESSION switch), each without a failure, and with a state word, a reason, a confirmation line and the
# dialog's finished line missing in turn, which each must report. A driver of tools/l10n_consumer_witness.py. Tests only.
NAMES += ['l10n_rarity_tome_reach']
# Issue #147: journal_editor_refusal_languages once more in one pseudo session (its L10N_PSEUDO_SESSION switch), without a
# failure and with a reason, a refusal and a note missing in turn; and the real editor's Save of a server Wishlist that
# refuses some Echoes, read from chat. A driver of tools/l10n_consumer_witness.py. Tests only.
NAMES += ['l10n_editor_refusal_reach']
# Issue #147: one flow that crosses files, at its output. A real click on the visible Options button in a pseudo session;
# the only source is what the client's EasyMenu received from ui/Panel.lua through ui/Theme.lua (rows of five panel
# builders, Readout's words and Theme's own). Controls: a missing entry arrives as plain English and is reported, the
# click is passive, and without EasyMenu nothing is handed on. A driver of tools/l10n_consumer_witness.py. Tests only.
NAMES += ['l10n_menu_reach']
NAMES += ['journal_editor_refusal_languages']
# Full-UI family guide (helper aa74953994bed3b99): Help pages and FAQ (blocks), Welcome/checklist, guided coach, Auto overwrite consent, Settings window and workspace labels under a pseudo pack; long, missing-entry and English phases; passivity (synthetic; native NOT_RUN).
NAMES += ['l10n_ui_guide']
# Full-UI v3 remainder: an Auto hold reason is presented once (AutomationRuntime keeps the English wording for its support report line; Readout.AutoHoldText -> UserText.Message says it in the active language), and the Orb block sentence through the Orb book; real boot, real Auto and Orb gate, exact English and pseudo (synthetic; native NOT_RUN).
NAMES += ['l10n_hold_presentation']
# Global v4 amendment: nine long paragraphs (block / lines=true template) are complete above 256 bytes at their real receivers (extra list, Language menu/Settings/chat, Details, size, Orb mini, Auto confirmation line, context popup, import chat); invalid/missing fall back to exact English; English bytes; passive (synthetic; native NOT_RUN).
NAMES += ['l10n_long_paragraphs']
# Souvenir stage (updated provider, flag 3 memory card shown alone or beside carried cards): a needed visible souvenir is taken; any other souvenir board is left to the player with a stated reason, never given up (no memory draw); older provider unchanged (synthetic; native NOT_RUN).
NAMES += ['automation_souvenir_stage']
# Souvenir reveal (user requirement 2026-11-17): an unneeded lone souvenir is given up once per draw (CS 349, empty body) and only the bound three-card reply is chosen from (Take only); wanted/native-wanted/ambiguous/held cases send nothing; delayed, wrong-shape and repeated replies; changes inside the reveal (synthetic; native NOT_RUN).
NAMES += ['automation_souvenir_reveal']
# Updated provider, ordinary rolling through the runtime: the later-frame settle rule delays a leveling or Wishlist Take and never leaves it as a rejected intent (a republished choice is superseded and decided again); a pending native pick sends nothing (synthetic; native NOT_RUN).
NAMES += ['updated_provider_settle_runtime']
# The game's own auto-accept timer (0.18 s, armed at the parse, never re-checks its option) against the later-frame settle rule in adversarial frame order (driver before timer; 60 fps, 20 fps, one long frame, late first read, option off): no Nexus action before the native pick; measures the no-timer admit delay (synthetic; native NOT_RUN).
NAMES += ['updated_provider_native_timer_order']
# A receipt restored after a reload whose Orb offer was seen (spend observed, or offer recorded with the spend
# unconfirmed), with no recorded choice and no Orb offer open no longer
# locks ordinary Auto (the 9101 lockout); a current offer, unknown Orb state, recorded choice, this session's receipt and a pause still block.
NAMES += ['orb_restored_ordinary_release']
# Start/Stop Orb automation (user-authorized rework 2026-11-19): no Orb maximum; needed Echo from an Orb offer whatever the
# balance; native Orb redraw for an offer without one; one Orb opens a draw on a clear table; ordinary choices left to the player.
NAMES += ['orb_auto_start_stop']
# An accepted free pick the game's list never shows: that one copy costs the same Orb run no Orbs.
NAMES += ['orb_free_pick_credit']
NAMES += ['orb_auto_surfaces']
# A complete Wishlist pays for no Orb redraw: Start with an Orb offer open is refused, a run whose Wishlist completes while its
# offer is open ends normally, and the one retry of an overdue redraw is not sent; an intentional Start (a target still needed) is unchanged.
NAMES += ['orb_complete_wishlist_no_drain']
# The Orb window's Stop stays offered while the Start/Stop run is ON when the earlier runtime's status read fails; a stopped run's
# pending request is not read as answered during a loading screen, so a later Start rejoins it instead of paying a second redraw.
NAMES += ['orb_stop_exit_and_loading']
# Locked-slot assign mode ends with its draft: after New Wishlist or opening another Wishlist the first catalogue click adds an
# ordinary Echo, not a locked target or the old draft's replacement; a refused open keeps the draft and its mode.
NAMES += ['wishlist_assign_mode_reset']
# The Journal chooser's Unassign removes only the assignment it showed: one made on that Saved Build after the chooser opened is kept,
# the chooser closes on the current state, and no confirmation is added; a current chooser unassigns as before.
NAMES += ['journal_stale_unassign']
# A full role-choice history (128 records, none removed) no longer stops a designed Save & assign after its upload: the save assigns
# with its locked target and says the history is full; any other refusal of the history still stops the save.
NAMES += ['wishlist_role_history_full_save']
# A requested build reaches a peer with a short (native) sender name after the addon handshake: every chunk keeps the channel instead of
# its short final chunk moving to a whisper; qualified names, summaries and claims keep their routes. Uses the pair bridge's short-sender mode.
NAMES += ['sync_build_bare_requester_route']
# Sync session edges: a dropped follow-up loadout request no longer ends the whole convergence; a manual convergence left receive-only by
# a session pause hands out no grant; an explicit Sync refused before it starts leaves the login Sync armed.
NAMES += ['sync_session_followup_and_grant']
# The server HUD summary is published again when only the Intensity thresholds change (they were missing from its signature).
NAMES += ['server_status_threshold_refresh']
# A shared-catalog root refusal that is not a capacity refusal is final: start-up stops asking instead of binding the Store every frame.
NAMES += ['startup_root_refusal_latched']
# A run boundary seen under a session pause sends nothing while paused; after Resume the adapter asks for the new run's owned Echoes.
NAMES += ['owned_request_after_paused_boundary']
# The hand-off of a first-run Wishlist to a populated Saved Build applies the lock-evidence gate its two sibling reads apply.
NAMES += ['wishlist_promotion_lock_evidence']
# The Share Build form's Echo preview scrolls with the mouse wheel when its rows do not fit (it had the wheel enabled and no handler).
NAMES += ['share_preview_wheel_scroll']
# A restored Orb receipt no longer holds loadout, lock and upload changes when a Start has nothing to do.
NAMES += ['orb_restored_receipt_exit']
# The default prepared report file carries the start-up facts of the summary, not the extended-only lines.
NAMES += ['support_report_startup_extended']
# The Orb window's instruction and refusals name Start, the control it shows; the empty Run history says what it does not list.
NAMES += ['orb_start_surface_wording']
# The Locked Echoes log page lists an entry that asks for more copies than the room left under the 79 cap.
NAMES += ['diagnostics_locked_overflow']
# The Community detail panel's buttons act only on the build the panel shows (after a failed refresh it is not the selection).
NAMES += ['community_detail_actions_shown_build']
# Save Details from an Edit dialog left open across a Saved import stores no seeded text as the owner's.
NAMES += ['community_edit_stale_draft']
# An approved level-80 save refused by the 3-second build-action spacing is looked at again when the spacing has passed.
NAMES += ['autosave_spacing_retry']
# Roll recorder: Reset clears the last error, and the export reads the saved history once.
NAMES += ['roll_recorder_reset_export']
# Guided setup: a listed Wishlist set aside for the paste field is not reported as chosen by the step's result box.
NAMES += ['guided_setup_set_aside_status']
# Reference > Auto opened again (field report on private test 9122, a brief stutter on that page): a page's text is resolved once a
# session language, an unchanged reopen gives no part text or a height, and only parts a document uses are given text; live Auto lines kept.
NAMES += ['reference_auto_repeat_open']
# Issue #21, Leaderboard: a published row's record key is kept with its row table, so binding rows that were bound before (a wheel
# notch, a resize, a selection) no longer establishes each row's owner again; highlight, publication and filter behaviour kept.
NAMES += ['leaderboard_bind_record_keys']
# The HUD's own-record summary has no leaderboard rank: a HUD preparation after a DPS revision reads no presented board (projection and
# Main's compatibility path); the shown record row, its hover and the unit tooltip's rank, ties and same-name rows are unchanged.
NAMES += ['hud_best_dps_rank_free']
# Legacy qualification repair: a pair's two DPS rows are copied and resolved only when the pair goes on to the evidence checks
# and recovery; an exact-current pair is decided on its stored rows. Results over login, reload and a new DPS record kept.
NAMES += ['legacy_repair_deferred_copies']
# The Orb texts a player reads follow the Start/Stop runner: the window's idle box (Start's own refusal, the unavailable-target
# warning), a disabled Start beside a second automation addon, and the hub hover, setup checklist and mini panel during and after a run.
NAMES += ['orb_live_state_text']
# Guided setup: after the guide's own verified Create & assign, Continue opens the lesson instead of asking to pick and confirm the
# same destination again; Create unassigned, an observed link, an unrelated save, a stale or pending result walk the steps as before.
NAMES += ['guided_setup_own_save']
# /nexus auto on|off are commands through the toggle's own warning and replies; one "Automation ON" line when Yes commits.
NAMES += ['command_auto_on_off']
# The catalog's related-builds index resolves a row's author key once per row, not once per Echo spell; index answers unchanged.
NAMES += ['catalog_index_author_key']
# Guided setup's Wishlist step lists every Wishlist (it showed eight), so a ninth or later one can be chosen in the guide.
NAMES += ['guided_setup_wishlist_rows']
# The locked-target picker changes nothing when no currently locked Echo matches: default line, the player's picks kept.
NAMES += ['role_picker_no_match']
# The panel's Auto button stays while Auto is ON on a complete Wishlist with no offer (it was removed, leaving no control to turn Auto OFF).
NAMES += ['panel_auto_button_stays_on']
# The Auto hover and inline line say an unanswered pick in the short catalog sentence, whole and in the session's language.
NAMES += ['auto_hold_pick_wait_text']
# /nexus status says when the saved profile is read-only and changes last for the session only.
NAMES += ['readonly_status_notice']
# The Leaderboard's class filter and search reuse the ranked board while the window is open; nothing is kept after it hides.
NAMES += ['leaderboard_filter_reuse']
# A bare /nexus lists the everyday commands and an unknown word gets the usage line: one chat line, no Reference window.
NAMES += ['slash_bare_unknown']
# A filter, scope, class or search change in the Build Library is answered while Sync is listening (it waited for the window to end).
NAMES += ['library_click_during_listening']
# Mine in the Build Library lists the player's own builds whatever "Require both DPS records" says; the box is not shown there.
NAMES += ['library_mine_ignores_dps_requirement']
# Older saved data that waits for the player's decision is said once at login, not only as the reply to a command.
NAMES += ['legacy_login_notice']
# An untouched install's destination is the first-run target (not "none"); a Saved Build with no Wishlist stays a Saved Build.
NAMES += ['panel_first_run_destination']
# The setup guide opened before the saved language is ready (during start-up) shows that language once it is, also when reopened.
NAMES += ['guide_early_open_language']
# Native first-player walkthrough of test.9901-7f69f943.
NAMES += ['panel_header_label_widths', 'panel_empty_build_cells']
# First-player reading cuts (owner decision after the reading audit).
NAMES += ['first_player_reading_cuts']
# The texts the Orb window shows name neither Recheck nor Resume, the two controls it hides.
NAMES += ['orb_hidden_control_wording']
# A chat line the seam worded shows a Wishlist or Saved Build name as given; raw lines keep the legacy rewrite.
NAMES += ['chat_keyed_literal_names']
# The rows Nexus adds to another player's tooltip take the bundled face in a Russian or Polish session and are given back when the lines are cleared.
NAMES += ['unit_tooltip_row_faces']
# Private 9907 playtest dead ends: a saved Plan draft no longer blocks another Wishlist (with the
# genuine block said beside the control), the Auto words explain themselves, a one-copy Echo's count.
NAMES += ['plan_draft_lock_clean', 'plan_draft_block_library', 'panel_auto_state_hover', 'editor_copy_count_of_max']
# The A + B prototype's Wishlist editor declutter: the visible controls by state, the one Options
# menu with each row's own click, the one primary action and the line over an empty Saved Build.
NAMES += ['editor_declutter_controls']
# The A + B prototype's setup popup: one primary Set up Nexus on the guide's setup route, the
# occasional windows as four menu rows, no Reference, and nothing saved by opening or closing it.
NAMES += ['quickstart_primary_setup']
# The A + B prototype's Wishlist editor in design C: the saved Wishlists as a list on the left (none,
# assigned, unassigned, thirty of them), the Saved Build selector beside the name, and the draft guard.
NAMES += ['editor_wishlist_list']
# Design C on populated, assigned Saved Builds: looking around, an edit and save of the assigned
# Wishlist, reopening and a reload keep each Saved Build's own Wishlist; nothing is spent or sent.
NAMES += ['editor_assigned_saved_build']
# Nexus Options in four sections by effect: the read-only Now box, each row drawn as its kind (check
# box, round mark, button, plain text), every owner's choice kept, and a Russian page laid out whole.
NAMES += ['settings_sections']
# Accepted menu design, Orbs option A (2026-12-14): the Run controls page lists what Start needs (met, missing or not checked yet, from
# the window's own display read; Start is still offered by OrbAuto.CanStart alone), and the empty Run history page says what it lists and
# where a Start run's state is shown. English and the six packs, two font models. Synthetic; no native fit or fluency.
NAMES += ['orb_start_needs_checklist']
# Explore holds Builds and Records as two views: the old routes, the view switch and its selected
# state, the record categories inside Records, removable filter chips that restore the results, the
# list states, the Sync strip (Details, its menu, one request per Sync Now) and Russian label fit.
NAMES += ['explore_builds_records']
# Menu design A for the Reference window (private preview): one topic list at the left under the
# guide entry and a taller reading column, in seven languages at two font models; no pager, tab
# strip or window-button row; deep links, Open actions, Escape and Close kept (synthetic; native NOT_RUN).
NAMES += ['reference_topic_list']
# Reference option A, the approved short copy: the topics in their approved order, each under one
# name, open as a short article with the page's complete text under Show details in the same place;
# five short questions, the installed build on About, the critical notes in view, in seven languages
# at two font models (synthetic; native NOT_RUN, draft translations).
NAMES += ['reference_short_topics', 'reference_auto_explained_details']
# The Reference texts about the Build Library name the controls the integrated Explore workspace
# has, in seven languages: filters taken off by a click and put back from the "+" menu, and Sync
# mode... in the ACTIONS menu beside Sync Now (synthetic; translations not language-reviewed).
NAMES += ['help_explore_copy']
# Native test of test.99076-64b24d72, in English and Russian: the Auto page's note and the empty
# Build Library card keep every line of their text, and the DPS-records filter's explanation
# names the click that takes it off and the "+" menu (synthetic; native NOT_RUN, draft translations).
NAMES += ['native_copy_fit']
# Community Builds on request: the player's entry points, and what a not-loaded start-up skips
# and keeps at 0/100/700/1400 saved builds.
NAMES += ['community_on_request_entry', 'community_on_request_scale', 'community_on_request_dps', 'community_on_request_share_fetch']
# Private integration 2026-12-15: Community Builds on request with the Saved Build Share: nothing
# before consent, one listing through an Echo change and a reload, locked Echoes to a peer that was
# online before the Share, Sync Off, and no DPS hand-off before or after the explicit Load.
NAMES += ['integration_on_request_saved_build_share']
# The saved choice in the Build Library itself: a check box row of the loaded Library's Actions
# menu and a check box under the unchanged Load action of the not-loaded window, both the Options
# row's own setting; next-login behaviour both ways; English and Russian fit at two font models.
NAMES += ['community_on_request_library_choice']
# The Build Library's first list: own, recent and the ten best ranked older
# builds of each class; the older builds behind one chip, a search and the ID.
NAMES += ['library_recent_list']
# The Build Library's Actions menu button: its label and its arrow keep their own room in
# every shipped language at the four font models; Sort and the chips are unchanged.
NAMES += ['library_actions_label_fit']
# Automatic Share of a record page needs both recorded DPS on that page.
NAMES += ['community_auto_share_dual_dps']
# A build is shared, by its owner or automatically, only with at least 31 ordinary Echo copies.
NAMES += ['community_share_minimum']
# While a new best is held, the public best it replaced is what peers are given: no repeat answers.
NAMES += ['community_auto_share_public_best']
# Stop Sharing of a held page is a local, pending-then-removed removal; the pair on a page made again is shared from its one save.
NAMES += ['community_auto_share_stop_held']
# Per-Echo "or better" choice in the Wishlist editor across regular rolls, Orb rolls, progress, local persistence, export/share notices, and in-flight Orb isolation.
NAMES += ['per_echo_or_better']
# The private long copy alone carries an ordinary Auto wait: Auto state and reason, the own Select with its counts; the copy field is focused and highlighted.
NAMES += ['support_report_auto_wait']
# The Discord copy (one message, at most 1800 bytes of valid UTF-8), the private report and its fallback, and the copyable folder path.
NAMES += ['support_discord_summary']
# /nexus report as the one advertised support entry, its View diagnostic logs button (also without a viewer), and every older command.
NAMES += ['support_entry_point']

# Python unittest files, as POSIX paths from the repository root. They are registered here, apart
# from NAMES, because CONTRIBUTING.md requires every new test file to be listed in this runner.
# tools/ci_check.py checks this list against every tools/tests/test_*.py file and runs each entry
# as its own process with the current Python interpreter. This runner never passes one to a Lua
# runtime and never counts one with NAMES.
PYTHON_TESTS=['tools/tests/test_l10n_inventory.py','tools/tests/test_l10n_catalog.py']
# Issue #147 S1: offline side of the shared parity corpus and the G1 registry interlock sentinel.
PYTHON_TESTS += ['tools/tests/test_l10n_parity.py']
# Issue #147 R union: nonexecuting declaration parser of core/Localization.lua and the five-input registry-bound API and report v2.
PYTHON_TESTS += ['tools/tests/test_l10n_registry.py']
# Issue #147 R union, split from tools/tests/test_l10n_registry.py so that each file runs within
# PYTHON_TEST_TIMEOUT_SECONDS (every class and test kept, each once): S7 provenance; S8 consumer
# binding receipt and controls C0-C19, C20-C39, and --consumers with _children and the state bounds.
# Their shared non-test code is tools/tests/l10n_registry_support.py (not a test_*.py file).
# Since Dec 2026 C2 blocks on a broken reference in the repository's receipt (unparsed file,
# undeclared key, wrong kind, seam mutation) and no longer on a declared key the analysis cannot
# follow to an output: that list never was empty and stays in the receipt as a diagnostic.
PYTHON_TESTS += ['tools/tests/test_l10n_registry_provenance.py',
                 'tools/tests/test_l10n_registry_consumers.py',
                 'tools/tests/test_l10n_registry_consumer_flow.py',
                 'tools/tests/test_l10n_registry_consumer_cli.py']
# Issue #147: controls of the runtime consumer witness (tools/l10n_consumer_witness.py and its probe
# tests/prototype/l10n_witness_support.lua): what counts as a product request and a rendered answer
# under LuaJIT, and each thing that must not. The tool's report is not a gate. The test file is:
# its RenderedOutputRegressionTests require that the keys it lists for three real paths (boot
# widgets, chat, the Options menu) are still shown, and fail on a text that is read and discarded
# or never handed to the client. They cover those keys only, not the catalog (offline; native NOT_RUN).
PYTHON_TESTS += ['tools/tests/test_l10n_consumer_witness.py']
# Full visible-UI (#143-#148, #147): the final six-pack composition gate over the actual bytes, its runtime seam/receiver cross-check under LuaJIT and its synthetic controls (offline; native NOT_RUN).
PYTHON_TESTS += ['tools/tests/test_l10n_full_ui_gate.py']
# Wall-clock limit for one Python test process, read by tools/ci_check.py.
PYTHON_TEST_TIMEOUT_SECONDS=DEFAULT_TIMEOUT_SECONDS
# Exact registered Python files with a larger limit; every other one gets PYTHON_TEST_TIMEOUT_SECONDS.
# tools/ci_check.py refuses a path here that is not in PYTHON_TESTS. test_l10n_full_ui_gate.py
# (44 tests, including its LuaJIT runtime cross-check) takes 27.6 s locally; hosted it took 45.02 s
# (TIMEOUT) in run 47004465035 literal-head job 143905701842 and 44.61 s in its merge job
# 143905701859, and timed out at 45 s in run 46907342357 literal-head job 143553037102: 1.6x local,
# at the limit. It takes the Lua tests' 90 s (about 2x the slowest observed run).
PYTHON_TEST_TIMEOUT_OVERRIDES={'tools/tests/test_l10n_full_ui_gate.py':90}

def timeout_for(name:str)->int:
    return TEST_TIMEOUT_SECONDS.get(name,DEFAULT_TIMEOUT_SECONDS)

# Captured output as text. On a timeout, TimeoutExpired carries what was read so far: None when
# nothing was, and on POSIX raw bytes even with text=True. Reporting it must not raise or print a
# bytes repr; the row's status stays TIMEOUT.
def output_text(value)->str:
    if value is None: return ''
    if isinstance(value,bytes): return value.decode('utf-8',errors='replace')
    return str(value)

def main() -> int:
    ap=argparse.ArgumentParser()
    ap.add_argument('--runtime',choices=['auto','luajit','lua54'],default='auto')
    ap.add_argument('--output',type=pathlib.Path,default=pathlib.Path('prototype-test-results.json'))
    ap.add_argument('--only',help='Comma-separated existing test names for a bounded shard; omitted runs every test')
    ap.add_argument('--progress',action='store_true',help='Write current Lua test to stderr as it starts')
    ns=ap.parse_args()
    unlisted=sorted(set(TEST_TIMEOUT_SECONDS)-set(NAMES))
    if unlisted: ap.error('TEST_TIMEOUT_SECONDS names a test that is not listed: '+', '.join(unlisted))
    names=ns.only.split(',') if ns.only else NAMES
    if len(names)!=len(set(names)) or any(n not in NAMES for n in names): ap.error('Unknown or duplicate --only test')
    native=shutil.which('luajit')
    if ns.runtime=='luajit' and not native: ap.error('LuaJIT requested but not installed')
    if native and ns.runtime!='lua54': command=[native]; runtime='LuaJIT'
    else:
        if not ctypes.util.find_library('lua5.4'): ap.error('Neither requested LuaJIT nor liblua5.4 is available')
        command=[sys.executable,str(ROOT/'tools/prototype_lua54.py')]
        runtime='Lua 5.4 with test-only compatibility shims; NOT LuaJIT/Lua 5.1/WoW'
    env=os.environ.copy()
    results=[]
    # Every listed test runs; none needs a separate checkout or archive.
    for name in names:
        if ns.progress:
            print(f'CI Lua start: {name}', file=sys.stderr, flush=True)
        # 'seconds' is the measured elapsed time, also for TIMEOUT; 'timeout_seconds' is the configured limit.
        timeout=timeout_for(name);start=time.monotonic()
        try:
            p=subprocess.run(command+[f'tests/prototype/{name}.lua'],cwd=ROOT,env=env,text=True,encoding='utf-8',errors='replace',capture_output=True,timeout=timeout)
            row={'test':name,'status':'PASS' if p.returncode==0 else 'FAIL','exit':p.returncode,
                 'seconds':round(time.monotonic()-start,6),'timeout_seconds':timeout,'stdout':p.stdout,'stderr':p.stderr}
        except subprocess.TimeoutExpired as exc:
            row={'test':name,'status':'TIMEOUT','seconds':round(time.monotonic()-start,6),'timeout_seconds':timeout,
                 'stdout':output_text(exc.stdout),'stderr':output_text(exc.stderr)}
        results.append(row);print(name,row['status']);print(output_text(row.get('stdout')).rstrip());print(output_text(row.get('stderr')).rstrip())
    runtime_files=[]
    for line in (ROOT/'Nexus.toc').read_text().splitlines():
        if line.strip() and not line.startswith('#'):
            p=ROOT/line.replace('\\','/');runtime_files.append({'path':str(p.relative_to(ROOT)).replace('\\','/'),'sha256':hashlib.sha256(p.read_bytes()).hexdigest()})
    report={'schema':'nexus-prototype-tests/1','runtime':runtime,'selected_tests':names,'complete_inventory':NAMES,'source_runtime_files':runtime_files,
            'scope':'Prototype-specific synthetic offline tests, not the original 245-runner suite or native WoW validation',
            'registered_python_tests':list(PYTHON_TESTS),
            'python_tests_scope':'Registered Python unittest files; tools/ci_check.py runs them as separate processes. Not run or counted by this runner.',
            'results':results,'passed':sum(r['status']=='PASS' for r in results),
            'failed':sum(r['status'] in ('FAIL','TIMEOUT') for r in results),'not_run':sum(r['status']=='NOT_RUN' for r in results)}
    print('Python tests (run by tools/ci_check.py, not by this runner):',', '.join(PYTHON_TESTS) or 'none')
    out=ns.output.resolve();out.parent.mkdir(parents=True,exist_ok=True);out.write_text(json.dumps(report,indent=2),encoding='utf-8')
    print('REPORT',out);return 1 if report['failed'] or report['not_run'] else 0
if __name__=='__main__': raise SystemExit(main())
