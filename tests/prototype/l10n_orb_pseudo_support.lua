-- Test support (dofile only; not a test): the Orb window, the main panel's Orb
-- strip and the mini panel in a pseudo session on the fake game of
-- tests/prototype/orbs_support.lua, for the fixtures that show what the
-- Start/Stop Orb automation says (l10n_orb_fallback_reach,
-- l10n_orb_run_reasons). Nothing here replaces Nexus code.
local P={}
local S=dofile('tests/prototype/l10n_pseudo_support.lua')
P.S=S
-- An Orb offer that holds the planned Echo (410002), and one that does not.
P.HIT={{spellId=410004,quality=3},{spellId=410002,quality=2},{spellId=410005,quality=0}}
P.MISS={{spellId=410004,quality=3},{spellId=410005,quality=0},{spellId=410006,quality=3}}

-- A fresh pseudo-session boot with the three surfaces open. entries: the pack
-- (default: every key's pseudo entry). opts.updated: the updated provider, as
-- the game marks it (its loadout reader). opts.plan: the assigned Wishlist.
function P.World(entries,opts)
 opts=opts or {}
 if NexusOrbRuntime then NexusOrbRuntime:SetScript('OnUpdate',nil);NexusOrbRuntime:SetScript('OnEvent',nil);NexusOrbRuntime:Hide() end
 if NexusOrbAuto then NexusOrbAuto:SetScript('OnUpdate',nil);NexusOrbAuto:SetScript('OnEvent',nil);NexusOrbAuto:Hide() end
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonhold=nil;NexusPanel=nil;NexusOrbPanel=nil
 NexusOrbMini=nil;NexusOrbContinue=nil;NexusOrbRunLog=nil;NexusOrbHistoryCopy=nil
 S.InstallBootHook(nil,entries)
 local H=dofile('tests/prototype/orbs_support.lua')
 assert(Nexus.Localization.ActiveLanguage()=='frFR','pseudo session')
 local O=H.O
 local orb=ProjectEbonhold.OrbService
 O.canRedraw=true
 orb.CanRerollOffer=function() return O.canRedraw and O.charges>0 end
 orb.RerollOffer=function()
  H.actions[#H.actions+1]={'orb-redraw'}
  if O.redrawThrows then error('synthetic redraw failure') end
  return true
 end
 if opts.updated then ProjectEbonhold.PerkService.WantsMoreOfEcho=function() return false end end
 H.OrbPlan(opts.plan or {{spellId=410002,quality=2,stacks=1}})
 local ui={}
 ui.f=Nexus.OrbPanel.Show();H.Advance(.3)
 Nexus.Panel.Show();H.Advance(.3)
 ui.strip=NexusPanel._orbControls
 ui.mini=Nexus.OrbPanel.ShowMini();H.Advance(.3)
 return H,ui
end
-- Every surface redrawn without game time passing, so the sentence under test
-- is not replaced by the engine's next pass.
function P.Redraw(ui)
 Nexus.OrbPanel.Refresh()
 if ui.strip and ui.strip.refresh then ui.strip.refresh() end
 ui.mini=Nexus.OrbPanel.ShowMini()
end
-- What a visible widget shows (its hover text when the box cut it), else nil.
function P.Seen(widget)
 if not widget or not widget:IsVisible() then return nil end
 return rawget(widget,'_nexusFullText') or widget:GetText()
end
-- The five places the automation's words appear, by name.
function P.Surfaces(ui)
 return {['status box']=P.Seen(ui.f.status),['strip']=ui.strip and P.Seen(ui.strip.summary) or nil,
  ['mini reason']=P.Seen(ui.mini and ui.mini.reason),['Start line']=P.Seen(ui.f.startWhy),
  ['notice']=P.Seen(ui.f.notice)}
end
return P
