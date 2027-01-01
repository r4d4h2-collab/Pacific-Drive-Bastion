-- Local discoveries are per profile, independently of who owns the vehicle.
local G,Parts,icons=require("baygear"),require("b01parts"),require("b01icons")
local ids,recipes=require("ids"),require("b01recipes")
local I={}
local groups={Door={12,13,14,15,11},Panel={7,8,9,10,6},Bumper={16,17},Headlight={18,19},Wheel={20,21,22,23}}
local C=require("common")
local last={}
function I.reset() last={} end

-- A station can unlock crafting before the driver scans the part (and vice versa).
-- The journal stores ItemArchetype data, independent of the installed instance's HP.
-- No read of a recipe, scan call, world tag write, or AddEntry is needed here.
local function hasEntry(path,t)
    local pm=C.first("BP_ProgressionManager_C")
    if not ids.alive(pm) then return end
    local book=pm.LogBook
    if not ids.alive(book) then return end
    local key=C.identity(book)
    if not key then return end
    local entries=book.Entries
    local n=#entries
    if last.owner~=key or last.count~=n or t<last.t or t-last.t>=3 then
        local set={}
        for i=1,n do
            local item=entries[i].DataObject
            if ids.alive(item) then
                local full=item:GetFullName()
                local p=full:match("^ItemArchetype (.+)%.[^./]+$")
                if p then set[p]=true end
            end
        end
        last={owner=key,count=n,t=t,seen=set}
    end
    return last.seen[path]==true
end
local function lookup(path,id,t)
    if not path or not recipes[id] or path:match("/(IA_[%w_]+)$")~=id then return end
    -- These stock variants explicitly opt out of logbook entries in their item data.
    if id:match("^IA_Attach_Body_Panel_Titanium_") or id:match("^IA_Attach_Body_Door_Titanium_")
        or id=="IA_Attach_Body_Door_Steel_Regen" or id=="IA_Attach_Body_Panel_Steel_Regen" then return end
    local ok,known=pcall(hasEntry,path,t)
    if ok and known==false then return recipes[id],false end
    if ok then return nil,known end
end
function I.read(s,i,id,t)
    local list={}
    for n,j in ipairs(groups[G.slots[i][1]] or {i}) do
        local spec=s.gear[j]
        local installed=spec and spec~="-" and G.info(spec)
        local k=installed and G.path(spec):match("/(IA_[%w_]+)$")
        local h=Parts.pct(s,j)
        list[n]={slot=j,label=string.format("%02d / %s",n,G.slots[j][6]),icon=k and icons[k],
            name=installed and installed.name or "Не установлено",hp=h,selected=i==j}
    end
    local bp,known=lookup(G.path(s.gear[i]),id,t)
    return {rows=list,blueprint=bp,known=known}
end
return I
