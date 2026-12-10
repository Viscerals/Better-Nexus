-- M6 (UX-16 / LP-16): an unresolved earlier Orb result reads in layers in the
-- Orb window. First what it blocks, then what the player can do now (the
-- Continue state actually shown), then the runtime's own reason, unshortened,
-- so recorded Echo names and earlier facts stay exact. Usage reads in one form
-- on the window, strip, mini panel and history. The Continue window says when
-- the session history before a reload is gone. Help gives reload advice by
-- state: no universal reload fix, no retry, refund, deletion or automatic
-- continuation.
-- Categories (view_regression_support): EXPECT marks behaviour introduced
-- with its check, GUARD marks earlier behaviour that must keep holding, and
-- SETUP marks the fixture.
-- M7 oracle-only update: where a new run can keep the record as history the
-- headline also names that run and Start (HEADLINE_CONTINUE), and a restored
-- record that stays PAUSED reads in the same layers under its own label. L1
-- and L3 compare the headline to the Continue state shown. L1b keeps its GUARD
-- (the reason whole, no guessed target) and adds one EXPECT for the layered
-- paused form. L4 (this session) keeps its GUARD unchanged.
-- F1 successor against 752b91fe: L1b's former Paused+reason GUARD is
-- replaced by restored-record layer EXPECTs. Its strip pending/block EXPECT
-- also fails there; navigation, hover, geometry and action gates are GUARDs.
-- M7+F1 composition: L1b keeps M7's GUARD and paused-layer EXPECT beside F1's
-- Layered consumer checks, which are given M7's paused Continue headline.
-- Oracles:
--  * the real Orb window, Continue window, strip, mini panel and history page;
--  * the real OrbRuntime (Status, ContinueView, RunLog, BlocksOrdinary);
--  * the Help pages and the runtime source as shipped;
--  * spend, send and saved-receipt checks.
-- Real Store/OrbRuntime/OrbAdapter/GameAdapter; synthetic game services only.
-- No native recovery, reload or historical-cause claim.
local V=dofile('tests/prototype/view_regression_support.lua')
local G=dofile('tests/prototype/layout_geometry_support.lua')
local C=V.Checker('orb_recovery_layers')
local R=dofile('tests/prototype/orb_recovery_support.lua');local S=R.S
local HEADLINE='Previous result is unresolved: Saved Build, lock and Wishlist upload changes can wait until it settles.'
local HEADLINE_CONTINUE='Previous result is unresolved: Saved Build, lock and Wishlist upload changes can wait until it settles or a new run started with Start keeps it as history.'
local PAUSED_HEADLINE_CONTINUE='Paused - a result restored after a reload is unresolved: Saved Build, lock and Wishlist upload changes can wait until it settles or a new run started with Start keeps it as history.'
-- The headline for the Continue state actually offered.
local function Headline(cv)
 return (cv.eligible==true or cv.stage=='checking' or cv.stage=='ready') and HEADLINE_CONTINUE or HEADLINE
end

local function Lines(text) local out={};for l in (text..'\n'):gmatch('(.-)\n') do out[#out+1]=l end;return out end
local function Fresh()
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 Nexus=nil;NexusDB=nil;NexusSupportDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil;NexusPanel=nil
 local H=dofile('tests/prototype/orbs_support.lua')
 UIParent:SetSize(1920,1080)
 return H,H.M,H.A,H.O
end
-- The second reported RDF case (orb_rdf_recovery_followups): Nexus's choice was
-- sent and observed, then a loading screen lost the game's reply.
local function LostReply()
 local H,M,A,O=Fresh()
 H.perks.serverBuildSlots={[1]={name='One',verified=true,echoes={{spellId=410001,quality=1,stacks=1}}},
  [2]={name='Two',verified=true,echoes={{spellId=410003,quality=0,stacks=1}}}}
 H.perks.serverActiveSlot=1;H.Notify();A.Poll()
 assert(A.SetLoadoutWishlistIdentity(1,'First',{{spellId=410002,quality=2,stacks=2}}))
 assert(M.Start(3))
 H.Offer();H.Advance(.5)
 local r=Nexus.Store.State().orbRefinement.pending
 C.setup(r and r.spendConfirmed and r.choiceObserved and r.selectedKey=='410002:2','fixture: confirmed spend, choice sent and observed')
 H.Fire('PLAYER_LEAVING_WORLD');H.Advance(.5);H.Fire('PLAYER_ENTERING_WORLD')
 return H,M,A,O
end
local function Reload(H)
 H.Fire('PLAYER_LOGOUT')
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 H.perks.pendingSelectSpellId=nil
 assert(loadfile('core/OrbAdapter.lua'))('Nexus',{})
 assert(loadfile('core/OrbRuntime.lua'))('Nexus',{})
 return Nexus.OrbRuntime
end
-- The layered status: headline, the action line, then exactly the reason. The
-- window is refreshed and the runtime read at the same moment.
local function Layered(f,M,label,headline)
 Nexus.OrbPanel.Refresh()
 local s=M.Status()
 local text=f.status:GetText();local lines=Lines(text)
 C.expect(lines[1]==(headline or Headline(M.ContinueView())),label..': what is blocked comes first',lines[1])
 C.expect(lines[2] and lines[2]:find('^What you can do: ')~=nil,label..': what the player can do comes second',lines[2])
 C.expect(text==lines[1]..'\n'..lines[2]..'\nDetails: '..s.reason,label..': the runtime reason follows as the details, unchanged',text)
 C.guard(f.status._nexusFullText==nil,label..': nothing in the status was shortened')
 return lines
end

-- The eligible class with the original slot still live (latch=false): no
-- loadout hold in the receipt, so the restored record stays in RECOVERY. The
-- default R.Class() keeps the reported loadout hold and is paused by it; L1b
-- covers that record.
C.scenario('L1 eligible restored record: layered status; Continue stays explicit; cleared history said',function()
 local H,M,A,O=R.Class({latch=false});R.Server(H);S.Pass(H,M,A,2)
 local receipt=R.Saved()
 C.setup(receipt and receipt.spendConfirmed and receipt.loadoutChanged==nil and receipt.originalSlot==H.perks.serverActiveSlot,
  'L1: fixture: the saved receipt holds no loadout hold and its slot is the live one')
 local s=M.Status();local cv=M.ContinueView()
 C.setup(s.state=='RECOVERY' and s.pending and cv.eligible==true,'L1: a restored record eligible for Continue',s.state)
 local saved=H.Clone(R.Saved());local sent=#H.sent
 SlashCmdList.NEXUS('orbs');local f=assert(NexusOrbPanel);H.Advance(.5)
 local lines=Layered(f,M,'L1',HEADLINE_CONTINUE)
 C.expect(lines[2]=='What you can do: start a new run with Start when it is available. The new run keeps this record as history.','L1: the action names Start, the control the window shows',lines[2])
 C.guard(not f.cont:IsShown(),'L1: no Continue opener (Start/Stop rework: no recovery buttons)')
 C.guard(M.BlocksOrdinary(),'L1: the record holds Saved Build, lock and upload changes, as the headline says')
 f.cont:Click();local w=assert(NexusOrbContinue);H.Advance(.5)
 C.setup(M.RunLog('current').runId==nil,'L1: fixture: this session has no run history')
 C.expect(w.history:GetText()==Nexus.OrbHistory.RELOAD_CLEARED_NOTE,'L1: the Continue window says the earlier steps are not listed',w.history:GetText())
 C.guard(w.body:GetText()==M.ContinueView().text and #w.body:GetText()<1500,'L1: the Continue explanation itself is the runtime text, bounded')
 C.guard(w.check:IsEnabled() and not w.go:IsEnabled(),'L1: Continue still needs its read-only check and an explicit confirmation')
 C.guard(#H.sent==sent and H.Count('orb-spend')==0 and R.Same(R.Saved(),saved),'L1: reading and opening sent, spent and changed nothing')
 w:Hide()
end)

-- The reported class as built (R.Class() default): its saved receipt keeps the
-- loadout hold, so the passive recovery read pauses it (the original loadout
-- cannot be verified). It is still eligible for an explicit Continue
-- (orb_recovery_continue). A restored record has no assignment to compare, so
-- no Resume target is guessed for it.
C.scenario('L1b loadout-uncertain restored record: paused, no guessed target, nothing retried',function()
 local H,M,A,O=R.Class();R.Server(H);S.Pass(H,M,A,2)
 local receipt=R.Saved()
 local s=M.Status();local cv=M.ContinueView()
 C.setup(receipt and receipt.loadoutChanged==true and s.state=='PAUSED' and s.pending and s.recovery and s.recovery.kind=='PAUSED' and cv.eligible==true,
  'L1b: the restored record with the loadout hold is paused and still eligible for Continue',s.state)
 C.guard(s.reason:find('original loadout cannot be verified',1,true)~=nil and s.reason:find('no retry is allowed',1,true)~=nil,
  'L1b: the runtime states the loadout uncertainty and that nothing is retried',s.reason)
 local saved=H.Clone(R.Saved());local sent=#H.sent
 SlashCmdList.NEXUS('orbs');local f=assert(NexusOrbPanel);H.Advance(.5)
 Nexus.OrbPanel.Refresh()
 s=M.Status();local c=M.CompactStatus()
 C.expect(s.resumeTarget and s.resumeTarget.kind=='blocked' and c.resumeTarget and c.resumeTarget.kind=='blocked',
  'L1b: Resume names nothing for a restored record, in the full and the compact read',s.resumeTarget and s.resumeTarget.kind)
 local text=f.status:GetText()
 C.guard(text:sub(-#s.reason)==s.reason and not text:find('Resume would use',1,true) and not text:find('Resume uses',1,true),
  'L1b: the window shows the runtime reason whole, with no guessed Resume target',text)
 C.expect(text==PAUSED_HEADLINE_CONTINUE..'\nWhat you can do: start a new run with Start when it is available. The new run keeps this record as history.\nDetails: '..s.reason,
  'L1b: the restored paused record reads in layers under its own label, Start named',text)
 local lines=Layered(f,M,'L1b',PAUSED_HEADLINE_CONTINUE)
 C.expect(lines[2]=='What you can do: start a new run with Start when it is available. The new run keeps this record as history.',
  'L1b: the paused restored record names Start, the control the window shows',lines[2])
 C.guard(cv.explanation==true and not s.running and not s.canResume and not c.canResume,
  'L1b: restored explanation is independent of the blocked Resume target')
 C.guard(not f.cont:IsShown() and not f.resume:IsShown() and M.BlocksOrdinary(),
  'L1b: no Continue opener and no Resume (Start/Stop rework); the record still blocks')
 local mini=Nexus.OrbPanel.ShowMini()
 C.guard(mini.state:GetText()=='Paused - a pending result must settle first' and not mini.resume:IsEnabled(),'L1b: the mini panel offers no Resume',mini.state:GetText())
 -- Root-adjudicated current-contract fixture adaptation (L1b only; not a
 -- product RED/GREEN claim; not executed by this resolution): the composed
 -- mini layout keeps the generic unsettled cue visible on its state line
 -- (above, with Resume disabled), and its pending line shows the separate
 -- unknown spend, current exposure and unknown-outcome counts of this record
 -- restored after a reload (CompactStatus historyKnown=false). The complete
 -- pending explanation stays reachable through the line's actual hover. The
 -- old pending-row literal is not recovered by a product change, and no
 -- native fit is claimed from the synthetic model.
 local cm=M.CompactStatus() or {}
 local unknown,exposure=tonumber(cm.uncertain),tonumber(cm.reserved)
 local counts=unknown and exposure and ('Unknown spend: '..string.format('%d',unknown)..'; Reserved: '
  ..string.format('%d',exposure)..'; Outcomes: ?') or nil
 -- F4 wording adaptation of this one constructed literal (still a GUARD):
 -- the unsettled last result leads and the explanation ends awaiting its Orb
 -- result; the separate unknown-spend, exposure and history facts are kept.
 local pendingFull=unknown and exposure and ('Last Orb result not settled; Unknown spend: '..string.format('%d',unknown)
  ..'; current exposure: '..string.format('%d',exposure)
  ..'; earlier outcome/check totals unavailable after reload; awaiting Orb result') or nil
 C.guard(counts~=nil and cm.pending==true and cm.historyKnown==false and mini.pending:GetText()==counts
  and mini.pending:GetText():find('requested',1,true)==nil and s.spent>0 and s.reserved==0,
  'L1b: a spent unsettled action is not an unconfirmed request; the pending line shows its separate counts',mini.pending:GetText())
 local pendingTip,pendingTipOK=V.TooltipLines(function()mini.pendingHit:GetScript('OnEnter')(mini.pendingHit)end)
 C.guard(pendingFull~=nil and pendingTipOK and pendingTip[1]==pendingFull and mini.pending._nexusFullText==pendingFull,
  'L1b: actual mini hover exposes the complete pending explanation beside the visible counts',pendingTip[1])
 mini.pendingHit:GetScript('OnLeave')(mini.pendingHit)
 local complete=mini.reason._nexusFullText or mini.reason:GetText()
 C.guard(complete==s.reason,'L1b: the mini retains the complete runtime reason',complete)
 local hovered,hoverOK=V.TooltipLines(function()mini.reasonHit:GetScript('OnEnter')(mini.reasonHit)end)
 C.guard(hoverOK and hovered[1]==s.reason,'L1b: actual mini hover exposes that complete reason',hovered[1])
 mini.reasonHit:GetScript('OnLeave')(mini.reasonHit)
 -- Stale exact 445/74 pin updated (finish pass item D, OrbPanel flowBands):
 -- the full window's rows are measured, at most their former boxes.
 C.guard(f:GetWidth()==620 and f:GetHeight()<=445 and f.status:GetWidth()==580
  and f.status:GetHeight()>=12 and f.status:GetHeight()<=74
  ,'L1b: the existing full window geometry is retained')
 -- v22: the owner requested a narrower mini that fits its content. The old
 -- 356 x 196 pin is obsolete; the full-window checks above are unchanged.
 -- Measure the actual recovery mini here, not a layout function's answer:
 -- normal-font width 284, all visible content inside, all status boxes apart,
 -- and the closing note clear of every footer control. Action, recovery,
 -- receipt, text and hover guards in this scenario remain unchanged.
 C.guard(mini:GetWidth()==284,'L1b: the recovery mini uses the requested normal-font width',mini:GetWidth())
 local miniBox={0,0,mini:GetWidth(),mini:GetHeight()}
 local placed={}
 for _,key in ipairs({'title','state','reason','usage','pending','missing','notice','note','close','pause','resume','stop','open'})do
  local region=mini[key]
  if region:IsShown() and not(key=='notice' and (region:GetText() or '')=='')then
   local ok,rect=pcall(G.Rect,region,mini)
   C.setup(ok and rect~=nil,'L1b: recovery mini '..key..' has measurable geometry')
   if ok and rect then placed[key]=rect;C.guard(G.Inside(rect,miniBox),'L1b: recovery mini '..key..' stays inside')end
  end
 end
 local previous
 for _,key in ipairs({'state','reason','usage','pending','missing','notice','note'})do
  if placed[key]then
   if previous then C.guard(G.Apart(placed[previous],placed[key]),'L1b: recovery mini '..previous..' and '..key..' do not overlap')end
   previous=key
  end
 end
 for _,key in ipairs({'pause','resume','stop','open'})do
  if placed.note and placed[key]then C.guard(G.Apart(placed.note,placed[key]),'L1b: recovery note clears '..key)end
 end
 -- Supply font measurement only: the actual fixed-box tooltip owns the
 -- overflow decision and must expose the exact rendered text when needed.
 local measured=G.Rows(f.status:GetText(),f.status:GetWidth(),G.MODELS.px16.char)*G.MODELS.px16.line
 local realHeight=f.status.GetStringHeight
 f.status.GetStringHeight=function()return measured end
 local detail,detailOK=V.TooltipLines(function()f.statusHit:GetScript('OnEnter')(f.statusHit)end)
 f.status.GetStringHeight=realHeight
 C.guard(detailOK and (measured<=f.status:GetHeight() or detail[1]==f.status:GetText()),
  'L1b: overflow in the stated 16px model has actual full-status hover access',detail[1])
 f.statusHit:GetScript('OnLeave')(f.statusHit)
 f:Hide();C.setup(not f:IsVisible(),'L1b: the full window is closed before Open Orbs')
 mini.open:Click()
 C.guard(f:IsVisible() and not f.cont:IsVisible(),
  'L1b: actual Open Orbs opens the full window (no Continue opener)')
 Layered(f,M,'L1b Open Orbs',PAUSED_HEADLINE_CONTINUE)
 f:Hide();Nexus.Panel.Show();H.Advance(.3)
 local bar=NexusPanel and NexusPanel._orbControls
 C.setup(bar and bar:IsVisible() and not f:IsVisible(),'L1b: the real main panel shows its strip with the full window closed')
 bar.refresh()
 local strip=Lines(bar.summary._nexusFullText or bar.summary:GetText())
 C.expect(strip[2]=='Last Orb action is not settled' and strip[3]=='Paused - result must settle',
  'L1b: the strip shows a truthful generic pending/block cue without guessing Continue',bar.summary:GetText())
 C.guard(bar.details:IsVisible() and bar.details:GetText()=='Details' and not bar.resume:IsEnabled()
  and bar:GetHeight()==100 and bar.summary:GetHeight()==52,'L1b: existing Details, blocked Resume and strip geometry remain')
 bar.details:Click()
 C.guard(f:IsVisible() and not f.cont:IsVisible(),
  'L1b: actual Details opens the full window (no Continue opener)')
 Layered(f,M,'L1b Details',PAUSED_HEADLINE_CONTINUE)
 mini.resume:GetScript('OnClick')(mini.resume)
 C.guard(mini.notice:GetText()=='Not resumed: a pending result must settle.','L1b: a mini Resume that reaches the handler is refused',mini.notice:GetText())
 C.guard(not M.Resume(),'L1b: the runtime refuses Resume for the restored record')
 C.guard(#H.sent==sent and H.Count('orb-spend')==0 and R.Same(R.Saved(),saved) and M.Status().state=='PAUSED',
  'L1b: reading and the refused Resumes sent, spent and changed nothing')
 mini:Hide()
end)

C.scenario('L2 unobservable record: layered status keeps every earlier fact',function()
 local H,M,A,O=R.Class({latch=false,edit=function(row,state)row.spendConfirmed=false;state.spendConfirmed=false end})
 S.Pass(H,M,A,1)
 H.granted[H.names[500001]]={{spellId=500001,quality=1}};H.Notify();A.Poll();M.Pump()
 C.setup(M.RecoveryView().recovery=='UNOBSERVABLE' and M.Status().state=='RECOVERY','L2: the unobservable class is reached')
 local saved=H.Clone(R.Saved())
 Nexus.OrbPanel.Show()
 local f=NexusOrbPanel
 local lines=Layered(f,M,'L2',HEADLINE)
 C.expect(lines[2]=='What you can do: follow the details below.','L2: the action names no Why blocked..., a control the window does not show',lines[2])
 C.guard(not f.cont:IsShown(),'L2: no explanation opener (Start/Stop rework: no recovery buttons)')
 local text=f.status:GetText()
 C.guard(text:find('does not prove that the server spent nothing',1,true)~=nil and text:find('Nothing is retried, refunded or deleted',1,true)~=nil,
  'L2: no invented conclusion; never retried, refunded or deleted',text)
 C.guard(M.Status().pending and M.Status().reserved==1 and R.Same(R.Saved(),saved),'L2: the record and its exposure are kept')
end)

C.scenario('L3 recorded Echo after a reload: the exact name stays visible',function()
 local H,M,A,O=LostReply()
 H.Advance(2)
 M=Reload(H)
 H.Advance(1)
 local s=M.Status()
 C.setup(s.state=='RECOVERY' and s.recovery and s.recovery.gate and s.recovery.gate.gate=='offer','L3: the recorded offer is still open after the reload',s.state)
 C.setup(s.reason:find('Desired A',1,true)~=nil,'L3: fixture: the runtime reason names the recorded Echo',s.reason)
 local f=Nexus.OrbPanel.Show()
 local lines=Layered(f,M,'L3')
 C.guard(f.status:GetText():find('Desired A',1,true)~=nil and f.status:GetText():find('different Echo',1,true)~=nil,
  'L3: the shown status keeps the exact Echo name and its condition')
 C.expect(lines[2]=='What you can do: follow the details below.' and not f.cont:IsShown() and lines[2]:find(f.cont:GetText(),1,true)==nil,
  'L3: the action line names no hidden button',lines[2])
 C.guard(H.Count('orb-spend')==1,'L3: only the original Orb spend reached the game')
end)

-- Root-adjudicated current-contract fixture adaptation (L4 only; not a
-- product RED/GREEN claim; not executed by this resolution; the header's
-- categories and receipts are unchanged): under accepted bounded loading
-- recovery the held in-session original choice keeps its approved session,
-- so its actual phase may be WAIT_RESULT. Only the obsolete PAUSED/raw
-- headline assumptions follow that actual phase: L4_PHASE is the Orb
-- window's state label and L4_CUE the strip's block cue for it. The
-- original-specific Echo/reload instruction, the unresolved receipt, no
-- Resume, no new host or selection action, no restored-history claim and
-- Stop authority are kept.
local L4_PHASE={PAUSED='Paused',WAIT_RESULT='Waiting for result confirmation'}
local L4_CUE={PAUSED='Paused - result must settle',WAIT_RESULT='Waiting for result confirmation'}
local function L4Window(s) return (L4_PHASE[s.state] or tostring(s.state))..'\n'..tostring(s.reason) end
C.scenario('L4 held game choice in this session: state-specific reload advice, no cleared-history note',function()
 local H,M,A,O=LostReply()
 H.Advance(2);H.Advance(6)
 local s=M.Status()
 C.setup(L4_PHASE[s.state]~=nil and s.pending and s.reason:find('/reload',1,true)~=nil and s.reason:find('Desired A',1,true)~=nil,
  'L4: the runtime names the held choice, the Echo and /reload',tostring(s.state)..': '..tostring(s.reason))
 local f=Nexus.OrbPanel.Show()
 s=M.Status()
 local text=f.status:GetText()
 C.guard(text==L4Window(s),'L4: the window shows the runtime instruction whole, with no guessed Resume target',text)
 local rt=s.resumeTarget
 C.expect(not s.canResume and not (type(rt)=='table' and rt.name~=nil)
  and (s.state~='PAUSED' or (type(rt)=='table' and rt.kind=='blocked')),
  'L4: Resume names nothing while the choice is held',type(rt)=='table' and tostring(rt.kind) or tostring(rt))
 C.guard(not f.resume:IsEnabled() and not M.Resume(),'L4: no Resume is offered or accepted while the choice is held')
 local w=Nexus.OrbPanel.ShowContinue()
 C.expect(w.history:GetText()=='','L4: an action of this session gets no cleared-history note')
 C.guard(not M.ContinueView().explanation,'L4: fixture: the record is not a restored one')
 w:Hide()
 f:Hide();Nexus.Panel.Show();H.Advance(.3)
 local bar=NexusPanel and NexusPanel._orbControls
 C.setup(bar and bar:IsVisible(),'L4: the actual current-session strip is visible')
 bar.refresh()
 local summary,cue=bar.summary:GetText() or '',L4_CUE[M.Status().state]
 C.expect(summary:find('Last Orb action is not settled',1,true)~=nil
  and cue~=nil and summary:find(cue,1,true)~=nil and summary:find('restored',1,true)==nil,
  'L4: the same compact cue states the current unresolved action without claiming restoration',summary)
 bar.details:Click()
 C.guard(f:IsVisible() and f.status:GetText()==L4Window(M.Status()),
  'L4: Details keeps the current-session runtime instruction without a restored headline')
 -- Stop authority: a deliberate Stop through the window's own button ends
 -- the run, keeps the unresolved receipt and its ordinary-roll block, and
 -- nothing continues afterwards.
 C.guard(f.stop:IsEnabled() and bar.stop:IsEnabled(),'L4: Stop stays available in the window and the strip')
 f.stop:Click()
 local stopped,receipt=M.Status(),Nexus.Store.State().orbRefinement.pending
 C.guard(stopped.state=='STOPPED' and not stopped.running and stopped.pending and M.BlocksOrdinary()
  and type(receipt)=='table' and receipt.selectedKey=='410002:2',
  'L4: a deliberate Stop ends the run and keeps the unresolved receipt and its block',tostring(stopped.state))
 H.Advance(6)
 local after=M.Status()
 C.guard(after.state=='STOPPED' and not after.running and not M.Resume(),'L4: nothing continues by itself after Stop',tostring(after.state))
 C.guard(H.Count('orb-spend')==1 and H.Count('take')==1,'L4: nothing more was sent')
end)

C.scenario('L5 one usage form on the window, strip, mini panel and history',function()
 local H,M,A,O=Fresh()
 H.OrbPlan({{spellId=410002,quality=2,stacks=3}})
 local f=Nexus.OrbPanel.Show()
 local idle=f.usage:GetText()
 C.guard(idle:find('^Orbs used: 0 / ')~=nil and not idle:find('approved',1,true),'L5: before a run the draft is not called approved',idle)
 C.setup(M.Start(3) and M.Status().reserved==1,'L5: an approved run with one requested Orb')
 Nexus.OrbPanel.Refresh()
 C.expect(f.usage:GetText()=='Orbs used: 0 / 3 approved; pending: 1 Orb requested, not confirmed yet','L5: the window',f.usage:GetText())
 Nexus.Panel.Show();H.Advance(.3)
 local bar=NexusPanel and NexusPanel._orbControls
 C.setup(bar~=nil,'L5: the strip exists')
 bar.refresh()
 -- Independent Spec review of 24a40301: the attached strip is a surface the main panel owns, so it draws no run count (counts only inside expanded Details).
 -- The usage and the pending count are its hover; it draws the wait in words.
 local lines=Lines(bar.summary._nexusFullText)
 C.expect(lines[1]=='Orbs used: 0 / 3 approved' and lines[2]=='1 Orb pending, not confirmed yet','L5: the strip\'s hover',tostring(bar.summary._nexusFullText))
 C.expect(Lines(bar.summary:GetText())[1]=='awaiting Orb result' and not bar.summary:GetText():find('%d'),
  'L5: the strip says the wait in words, with no count',bar.summary:GetText())
 local mini=Nexus.OrbPanel.ShowMini()
 C.guard(mini.usage:GetText()=='Orbs used: 0 of 3 approved' and mini.pending:GetText()=='Pending: 1 Orb requested, not confirmed yet',
  'L5: the mini panel keeps its words',mini.usage:GetText())
 local log=Nexus.OrbPanel.ShowLog()
 local view,live=M.RunLog('current'),M.Status()
 C.setup(view.runId~=nil and log.header:GetText():find('Run '..tostring(view.runId),1,true)~=nil,'L5: the history shows the current run',log.header:GetText())
 C.expect(log.header:GetText():find('Orbs used: 0 / 3 approved',1,true)~=nil,'L5: the history header',log.header:GetText())
 -- The request was logged just before its Orb was reserved; the current run's
 -- history carries the run's own usage and exposure, not that earlier copy.
 -- (EXPECT: before this repair the history said nothing here, on M5 too.)
 C.expect(view.reserved==live.reserved and view.spent==live.spent,'L5: the current history carries the run usage and exposure',
  tostring(view.spent)..'/'..tostring(view.reserved)..' vs '..tostring(live.spent)..'/'..tostring(live.reserved))
 C.expect(log.warning:GetText()=='Pending (requested, not confirmed): 1 Orb; the run has an unresolved operation and is not settled.','L5: the history states the unresolved operation',log.warning:GetText())
 C.expect(Nexus.OrbHistory.Header({runId=1,spent=14,limit=15,reserved=0,state='FINISHED'}).usage=='Orbs used: 14 / 15 approved','L5: the history projection')
 C.guard(H.Count('orb-spend')==1,'L5: reading every surface spent nothing more')
 -- Settled: the result arrives while the run is paused (as orb_finished_run_log
 -- section 8). The same history then counts the Orb as used and states no
 -- unresolved operation.
 log:Hide()
 H.Offer();C.setup(M.Pause(),'L5: the run is paused before its result arrives')
 H.Result(410002,2)
 live=M.Status()
 C.setup(not live.pending and live.spent==1 and live.reserved==0,'L5: the result settled while paused',live.state)
 log=Nexus.OrbPanel.ShowLog();view=M.RunLog('current')
 C.guard(view.spent==1 and view.reserved==0 and log.warning:GetText()=='','L5: a settled history states no unresolved operation',log.warning:GetText())
 C.expect(log.header:GetText():find('Orbs used: 1 / 3 approved',1,true)~=nil,'L5: the settled history header',log.header:GetText())
 -- The open page keys on the shown usage and exposure as well as the revision:
 -- a change of exposure at the same revision is shown, and so is its return.
 local realRunLog=M.RunLog
 M.RunLog=function(...) local v=realRunLog(...);if v.runId then v.reserved=1 end;return v end
 log:GetScript('OnUpdate')(log,1)
 C.expect(log.warning:GetText()=='Pending (requested, not confirmed): 1 Orb; the run has an unresolved operation and is not settled.','L5: an open history follows exposure at the same revision',log.warning:GetText())
 M.RunLog=realRunLog
 log:GetScript('OnUpdate')(log,1)
 C.guard(log.warning:GetText()=='','L5: and shows it settled again',log.warning:GetText())
 log:Hide()
 C.guard(H.Count('orb-spend')==1 and not M.Status().running,'L5: settling while paused spent nothing more')
end)

C.scenario('L6 Help: fixed controls, target review, usage words and state-specific reload advice',function()
 Fresh()
 local orbs,trouble
 for _,p in ipairs(Nexus.Help.Pages) do
  if p.id=='orbs' then orbs=p.text elseif p.id=='troubleshooting' then trouble=p.text end
 end
 C.setup(orbs and trouble,'L6: the Orb and troubleshooting pages exist')
 local function has(t,s) return t:find(s,1,true)~=nil end
 -- (2026-11-19, user/coordinator-approved Start/Stop wording: no maximum, Pause/Resume, Review target or Continue.)
 for _,s in ipairs({'A run has no Pause or Resume',"is used from the run's next step",
  'There is no maximum to set','Pending means an Orb was requested and its answer has not been seen yet',
  'a reload never clears the record','Otherwise do not reload',
  'before any reload','Run history clears on reload or logout'}) do
  C.expect(has(orbs,s),'L6: the Orb page says: '..s)
 end
 for _,s in ipairs({'do not clear it','Nexus never retries or refunds it, and never deletes the record','Nexus never continues an earlier run by itself',
  'A maximum saved by an earlier version is kept but not used','Closing the window does not stop a run. Use Stop'}) do
  C.guard(has(orbs,s),'L6: the Orb page keeps: '..s)
 end
 C.guard(not orbs:lower():find('try again',1,true) and not orbs:lower():find('choose again if',1,true),'L6: no retry advice')
 C.guard(not orbs:lower():find('reload fixes',1,true) and not orbs:lower():find('reload to fix',1,true)
  and not orbs:lower():find('reloading fixes',1,true),'L6: no universal reload fix')
 C.guard(has(trouble,'before any reload') and has(trouble,'do not reload'),'L6: troubleshooting keeps its report-first advice')
 -- Each reload case Help names is one the runtime actually states.
 local handle=assert(io.open('core/OrbRuntime.lua','rb'));local src=handle:read('*a');handle:close()
 C.guard(has(src,'/reload ends that wait') and has(src,'reload the game: Continue') and has(src,'A reload usually clears it')
  and has(src,'/reload may restore it'),'L6: the runtime states each reload case that Help lists')
end)

C.finish('real Orb windows, strip, mini and history; synthetic services; no native recovery claim')
