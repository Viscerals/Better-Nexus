-- Player report (private 9907 playtest): the editor's header says "+ / -
-- changes the requested copies", but the two selected Echoes showed only
-- "x1" and a remove button. An Echo that holds one copy gets no + / - (on
-- purpose: they could never do anything), and nothing said so.
-- EXPECT: a Selected Echoes row counts its copies of the most the Echo holds
--   ("x1/1", "x1/5"), so the one-copy row explains its missing + / -.
-- GUARD: the one-copy row still has no + / -, the stackable row has both and
--   + plans one more ("x2/5").
-- Real TOC boot on the synthetic harness; no native layout is claimed.
local checks=0
local function check(ok,msg) checks=checks+1;assert(ok,msg) end
Nexus=nil;NexusDB=nil;WishlistRealizerDB=nil;SlashCmdList=nil;ProjectEbonholdEchoJournal=nil
local H=dofile('tests/prototype/harness.lua')
H.playerLevel=2
wipe(H.db)
H.AddEcho(320001,'Copy Single',0,1);H.AddEcho(320002,'Copy Stack',0,5)
H.perks.serverActiveSlot=0;H.perks.serverBuildSlots={}
H.Boot()
SlashCmdList.NEXUS('editor')
Nexus.WishlistEditor.NewWishlist()
local function Catalog(id)
 for _,f in ipairs(H.frames) do
  if f.kind=='Button' and f:IsVisible() and f.status and f.data and f.data.spellId==id then return f end
 end
 error('visible catalog row absent: '..id)
end
local function Pick(id)
 for _,f in ipairs(H.frames) do
  if f.kind=='Button' and f:IsVisible() and f.count and f.remove and f.data and f.data.spellId==id then return f end
 end
 error('selected row absent: '..id)
end
local function Note(row) return (row.count:GetText():gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')) end
Catalog(320001):Click();Catalog(320002):Click();Nexus.WishlistEditor.Refresh()
local single,stack=Pick(320001),Pick(320002)
check(Note(single)=='x1/1','the one-copy Echo says 1 of 1: '..Note(single))
check(not single.plus:IsShown() and not single.minus:IsShown(),'and still has no + / -')
check(Note(stack)=='x1/5','the stackable Echo says 1 of 5: '..Note(stack))
check(stack.plus:IsShown() and stack.plus:IsEnabled() and stack.minus:IsShown(),'and has both + and -')
stack.plus:Click();Nexus.WishlistEditor.Refresh()
check(Note(Pick(320002))=='x2/5','+ plans one more copy: '..Note(Pick(320002)))
print('PASS editor_copy_count_of_max checks='..checks)
