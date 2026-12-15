-- The Build Library's filters as the player uses them (Explore, Builds
-- view): a filter in force is a chip, and a click on the chip takes it off;
-- a filter not in force is a row of the "+" menu after the chips, and a
-- click on that row puts it on. Names: class, qualified, mine, search (the
-- search has a chip only; typing in the box puts it on).
local F={}
local function Truthy(value) return value==true or value==1 end

function F.Chip(frame,name) return assert(frame._filterChips[name],'no chip: '..tostring(name)) end
function F.Row(frame,name) return assert(frame._addFilterRows[name],'no "+" menu row: '..tostring(name)) end

-- Whether the filter's chip is shown, i.e. the filter is in force.
function F.InForce(frame,name) return Truthy(F.Chip(frame,name):IsVisible()) end

-- The chips shown, in their order, as their labels without the remove mark.
function F.Labels(frame)
 local out={}
 for _,name in ipairs({'class','qualified','mine','search'}) do
  if F.InForce(frame,name) then
   out[#out+1]=(tostring(F.Chip(frame,name):GetText()):gsub('  |cffff8080x|r$',''))
  end
 end
 return out
end

-- Puts the filter on (through the opened "+" menu) or takes it off (its
-- chip). Returns false when it already is as asked.
function F.Set(frame,name,on)
 if F.InForce(frame,name)==(on==true) then return false end
 if not on then F.Chip(frame,name):Click();return true end
 local add=frame._addFilterBtn
 assert(Truthy(add:IsVisible()) and Truthy(add:IsEnabled()),'the "+" filter menu is offered')
 add:Click()
 local row=F.Row(frame,name)
 assert(Truthy(row:IsVisible()),'the "+" menu lists the filter: '..tostring(name))
 row:Click()
 return true
end

function F.Toggle(frame,name) return F.Set(frame,name,not F.InForce(frame,name)) end

return F
