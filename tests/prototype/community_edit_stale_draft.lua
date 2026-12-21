-- The Community Edit dialog is its own frame and stays open while the Build
-- Library is closed and opened again. A Saved import can rewrite the mirror's
-- generated title and description in that time. Save Details with nothing
-- typed stored the text the dialog had been seeded with as the owner's: the
-- description froze and the title stopped following server renames.
-- A field the owner did not edit is now submitted as unchanged. Text the owner
-- types is still owner text. Synthetic server slots only.
local F=dofile('tests/prototype/format5_support.lua')
local checks=0
local function check(v,m)assert(v,m);checks=checks+1 end

local function E(id,stacks) return {spellId=id,quality=(id-200000)%4,stacks=stacks} end
local function Slot1(second,third)
 local rows={E(200001,2),E(200002,second)}
 if third then rows[3]=E(200003,1) end
 return rows
end
local NAME='Artificial Saved Build'
local H=F.Boot(F.Database(),function(h)
 h.perks.serverBuildSlots={[1]={name=NAME,verified=true,echoes=h.Clone(Slot1(1))}}
 h.perks.serverActiveSlot=1
end)
local A,CB=Nexus.GameAdapter,Nexus.CommunityBuilds
local function Until(limit,fn)
 for _=1,limit do if fn() then return true end;H.Advance(.05,.05) end
 return false
end
local function ImportIdle()
 local stats=CB.VirtualStats()
 return not (type(stats)=='table' and type(stats.savedImport)=='table' and stats.savedImport.pending==true)
end
local function Mirror()
 local found
 for _,b in pairs(CB.Builds() or {}) do
  if type(b)=='table' and b.importedSavedBuild==true and tonumber(b.serverSlot)==1 then found=b end
 end
 return found
end
-- The server Saved Build changes and the Library is closed and opened again.
local function ServerChange(change,settled)
 change(H.perks.serverBuildSlots)
 H.Notify();A.Poll()
 CB.Hide();CB.Show()
 assert(Until(4000,function() local m=Mirror();return m and settled(m) and ImportIdle() end),'setup: the import follows the server')
 return Mirror()
end
local function OpenEdit(id)
 CB.ShowBuild(id)
 assert(Until(2000,function()
  local f=NexusCommunityBuildsFrame;local p=f and f._detailPanel
  return p and p:IsShown() and p._nexusShownId==id and ImportIdle()
 end),'setup: detail shown')
 NexusCommunityBuildsFrame._detailPanel.editBtn:Click()
 local popup=NexusEditPopup
 assert(popup and popup:IsShown() and popup._editingId==id,'setup: edit dialog open')
 return popup
end
local function SaveDetails(popup)
 popup._saveBtn:Click()
 for _=1,400 do H.Advance(.05,.05) end
 assert(Until(400,ImportIdle),'setup: the save settled')
 return Mirror()
end
local function Type(box,text)
 box:SetFocus();box:SetText('');box:Insert(text)
 return box:_NexusRawText()
end

CB.Show()
assert(Until(2000,function() return Mirror()~=nil and ImportIdle() end),'setup: first import')
local first=Mirror();local id=first.id
assert(first.userTitle==nil and first.description:find('3/6',1,true),'setup: generated description at 3/6')

-- 1. The description is regenerated while the dialog is open; nothing is typed.
do
 local popup=OpenEdit(id)
 check(popup._editDescBox:_NexusRawText():find('3/6',1,true)~=nil,'the dialog is seeded with the 3/6 description')
 local now=ServerChange(function(slots) slots[1].echoes=Slot1(2) end,function(m) return m.destinationProgress==4 end)
 check(popup:IsShown() and popup._editDescBox:_NexusRawText():find('3/6',1,true)~=nil,'the dialog stays open with its seeded text')
 check(now.userTitle==nil and now.description:find('4/6',1,true)~=nil,'the import regenerated the description to 4/6')
 local saved=SaveDetails(popup)
 check(saved.userTitle==nil,'a save that typed nothing leaves no owner marker')
 check(saved.description:find('4/6',1,true)~=nil and not saved.description:find('3/6',1,true),'the current generated description is kept')
 check(saved.generatedDescriptionWitness==now.generatedDescriptionWitness,'the generated-description witness is unchanged')
 local later=ServerChange(function(slots) slots[1].echoes=Slot1(3,true);slots[1].name=NAME..' renamed' end,
  function(m) return m.destinationProgress==6 end)
 check(later.description:find('6/6',1,true)~=nil,'a later import still rewrites the description')
 check(later.title==NAME..' renamed','the title still follows a server rename')
end

-- 2. The server renames the Saved Build while the dialog is open; nothing is typed.
do
 local popup=OpenEdit(id)
 check(popup._editTitleBox:_NexusRawText()==NAME..' renamed','the dialog is seeded with the current title')
 local now=ServerChange(function(slots) slots[1].name=NAME..' twice' end,function(m) return m.title==NAME..' twice' end)
 check(now.userTitle==nil,'the import renamed an unmarked mirror')
 local saved=SaveDetails(popup)
 check(saved.title==NAME..' twice','a save that typed nothing keeps the current server title')
 check(saved.userTitle==nil,'and leaves no owner marker')
end

-- 3. Control: a title the owner types is owner text, and the description stays generated.
do
 local popup=OpenEdit(id)
 check(Type(popup._editTitleBox,'Owner title')=='Owner title','the owner types a title')
 local saved=SaveDetails(popup)
 check(saved.title=='Owner title' and saved.userTitle=='Owner title','a typed title is stored as the owner\'s')
 check(saved.description:find('6/6',1,true)~=nil and saved.generatedDescriptionWitness~=nil,'a title-only edit keeps the generated description')
end

-- 4. Control: a description the owner types is owner text.
do
 local popup=OpenEdit(id)
 check(Type(popup._editDescBox,'Owner words')=='Owner words','the owner types a description')
 local saved=SaveDetails(popup)
 check(saved.description=='Owner words','a typed description is stored')
 check(saved.userTitle=='Owner title' and saved.generatedDescriptionWitness==nil,'and marks the text as the owner\'s')
end

-- 5. Control: the owner empties the description. That is an edit, not "unchanged".
do
 local popup=OpenEdit(id)
 check(popup._editDescBox:_NexusRawText()=='Owner words','the dialog is seeded with the owner text')
 check(Type(popup._editDescBox,'')=='','the owner empties the description')
 local saved=SaveDetails(popup)
 check(saved.description=='','an emptied description is stored empty')
end

print('PASS community_edit_stale_draft: '..checks..' checks')
