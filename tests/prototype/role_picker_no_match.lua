-- The locked-target picker when no currently locked Echo matches the plan.
-- Before: it opened under "Using matching currently locked Echoes..." with
-- 0 of 6 chosen; "Suggest matching locked targets" cleared the targets the
-- player had already picked and said they were suggested.
-- Now nothing is changed when nothing matches: the default line shows, and
-- Suggest leaves the player's picks alone. A match still fills as before
-- (current_locks covers it; a control here too).
-- Real TOC, editor and picker window by its own buttons; synthetic harness.
local function World(locked)
 Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil
 for _,n in ipairs({'NexusEditorFrame','NexusWishlistNameInput','NexusWishlistRolePicker','NexusWishlistRoleConfirm',
  'NexusWishlistRoleUseOwned','NexusWishlistRoleCancel','NexusWishlistOnlyPicker','NexusActiveWishlistSelector',
  'NexusLoadoutAssociationPanel','NexusPanel'}) do _G[n]=nil end
 local H=dofile('tests/prototype/harness.lua')
 local entries={}
 for i=1,85 do entries[i]={spellId=200000+i,quality=i%4,stacks=1} end
 H.perks.serverBuildSlots={[1]={name='Current',verified=true,echoes={{spellId=200090,quality=2,stacks=1}}},
  [101]={name='Legacy85',verified=false,echoes=H.Clone(entries)}}
 H.perks.serverActiveSlot=1
 for _,id in ipairs(locked or {}) do H.locked[#H.locked+1]={spellId=id,stacks=1} end
 H.Boot()
 return H
end
local checks=0
local function check(v,msg) assert(v,msg);checks=checks+1 end
local function Plain(s) return (tostring(s or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
local function Candidate()
 for _,c in ipairs(Nexus.GameAdapter.GetWishlistCandidates()) do if c.slot==101 then return c end end
end
local function Picker() return _G.NexusWishlistRolePicker end
local function Line() return Plain(Picker().message:GetText()) end
local function Count() return Plain(Picker().count:GetText()) end
local function Plus(n)
 -- The first rows' own "+" buttons, in order.
 local done=0
 for i=1,n do
  local row=Picker().rows[i]
  if row and row.plus and row.plus:IsVisible() then row.plus:Click();done=done+1 end
 end
 return done
end

-- No locked Echo at all.
local H=World({})
local L=Nexus.Localization
local DEFAULT,USING,SUGGESTED=L.Text('editor.status.role_default'),L.Text('editor.status.role_using_current'),L.Text('editor.status.role_suggested')
local actions=#H.actions
check(Nexus.WishlistEditor.OpenForWishlist(Candidate(),1)~=nil,'fixture: the 85-copy Wishlist is opened')
check(Picker() and Picker():IsShown(),'fixture: the picker opens (nothing matches, so a choice is needed)')
print('OBSERVED','open: line=['..Line()..'] count=['..Count()..']')
check(Line()==Plain(DEFAULT),'with nothing matching the picker opens under its default line: '..Line())
check(Line()~=Plain(USING),'and not under "Using matching currently locked Echoes"')
local picked=Plus(2)
check(picked==2,'fixture: two targets picked by their + buttons ('..picked..')')
local before=Count()
check(before:find('Locked targets 2/6',1,true)~=nil,'fixture: the count shows the two picks: '..before)
_G.NexusWishlistRoleUseOwned:Click()
print('OBSERVED','after Suggest: line=['..Line()..'] count=['..Count()..']')
check(Count()==before,'Suggest with nothing to match keeps the player\'s two picks: '..Count())
check(Line()~=Plain(SUGGESTED),'and does not say targets were suggested: '..Line())
check(#H.actions==actions,'nothing was sent or uploaded')

-- Control: three locked Echoes that match are still suggested.
H=World({200080,200081,200082})
check(Nexus.WishlistEditor.OpenForWishlist(Candidate(),1)~=nil,'control: the Wishlist is opened')
check(Picker() and Picker():IsShown(),'control: three of six match, so the picker opens for the rest')
print('OBSERVED','control: line=['..Line()..'] count=['..Count()..']')
check(Line()==Plain(L.Text('editor.status.role_using_current')),'control: the matching locked Echoes are used and the line says so: '..Line())
check(Count():find('Locked targets 3/6',1,true)~=nil,'control: three targets are chosen: '..Count())
print('PASS role_picker_no_match checks='..checks)
