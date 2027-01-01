-- Pacific Together: the native ULogBook owns discovery, acknowledgement and layout.
-- The expedition bit mask remains a per-slot receipt and a host->guest catch-up channel.
local C=require("common")
local M={}
local state
local paths={
    "/Game/PacificTogether/Logbook/LOG_Hazard_PT_Observer.LOG_Hazard_PT_Observer",
    "/Game/PacificTogether/Logbook/LOG_Hazard_PT_Replica.LOG_Hazard_PT_Replica",
    "/Game/PacificTogether/Logbook/LOG_Hazard_PT_Jammer.LOG_Hazard_PT_Jammer",
    "/Game/PacificTogether/Logbook/LOG_Hazard_PT_FuelLeech.LOG_Hazard_PT_FuelLeech",
    "/Game/PacificTogether/Logbook/LOG_Hazard_PT_MagneticPit.LOG_Hazard_PT_MagneticPit",
    "/Game/PacificTogether/Logbook/LOG_Hazard_PT_Mirage.LOG_Hazard_PT_Mirage",
    "/Game/PacificTogether/Logbook/LOG_Hazard_PT_CorrosiveFog.LOG_Hazard_PT_CorrosiveFog",
    "/Game/PacificTogether/Logbook/LOG_Hazard_PT_Loop.LOG_Hazard_PT_Loop",
    "/Game/PacificTogether/Logbook/LOG_Hazard_PT_Echo.LOG_Hazard_PT_Echo",
    "/Game/PacificTogether/Logbook/LOG_Hazard_PT_GravityRift.LOG_Hazard_PT_GravityRift",
}
local byPath={}
for k,path in ipairs(paths) do byPath[path]=1<<(k-1) end
local function live(o)
    return o and o:IsValid() and not o:HasAnyInternalFlags(EInternalObjectFlags.PendingKill)
end
local function flag(obj)
    if live(obj) then
        local name=obj:GetFullName()
        return byPath[name:match("^%S+ (.+)$")] or 0
    end
    return 0
end
local function book()
    local pm=C.first("BP_ProgressionManager_C")
    if not live(pm) then return end
    local b=pm.LogBook
    if live(b) then return b end
end
-- Resolve only our own native assets. No UObject is retained across ticks.
function M.entry(k)
    if not paths[k] or not state or state.mask & (1<<(k-1))==0 then return end
    local b=book()
    if not b then return end
    local obj=StaticFindObject(paths[k])
    if not live(obj) or flag(obj)~=(1<<(k-1)) then return end
    local ok,entry=pcall(function()return b:FindEntry(obj)end)
    if ok and live(entry) and flag(entry.DataObject)==1<<(k-1) then return b,obj,entry end
    local entries=b.Entries
    for i=1,#entries do
        if flag(entries[i].DataObject)==1<<(k-1) then return b,obj,entries[i] end
    end
end
local function inventory(b)
    local list=b.Entries
    local mask=0
    for i=1,#list do
        mask=mask | flag(list[i].DataObject)
    end
    return mask
end
-- Custom logbook packages have no entries in the vanilla AssetRegistry.
-- Same direct soft-path loader used for the co-op player assets in PT 0.9.8.5.
-- Called from the game thread only. No UObject survives in a Lua cache.
function M.loadObject(path)
    local item=StaticFindObject(path)
    if live(item) then return item end
    local ok,obj=pcall(function()
        local sys=StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if not live(sys) then return end
        local ref=sys:Conv_SoftObjPathToSoftObjRef(sys:MakeSoftObjectPath(path))
        return sys:LoadAsset_Blocking(ref)
    end)
    if ok and live(obj) then return obj end
    item=StaticFindObject(path)
    if live(item) then return item end
    -- Compatibility with builds where only the registered loader is available.
    local loaded,value=pcall(LoadAsset,path)
    if loaded and live(value) then return value end
    item=StaticFindObject(path)
    if live(item) then return item end
end
local function asset(path,bit)
    local item=M.loadObject(path)
    if not live(item) or flag(item)~=bit or not item:GetFullName():match("^LogBookDataGeneric ") then
        return nil
    end
    return item
end

-- A controller scan can add a native entry before the mod next polls Entries.
function M.changed()
    state.check=0;state.rescan=0
end
function M.data(k)
    if paths[k] then return asset(paths[k],1<<(k-1)) end
end
local hooked=false
local nextWarning=-1
local function warn(t,msg)
    if t<nextWarning then return end
    nextWarning=t+15
    C.log("PT|nativebook %s",tostring(msg))
end
function M.reset(delay)
    state={mask=0,wanted=-1,ready=(delay and os.clock()+delay or 0),
        check=0,attempt=0,probe=0,attach=0,backoff={},count=-1}
end
M.reset()

-- Some builds cache the list of loggable objects before loose add-on packages load.
-- FillList converts hazard data objects directly into the native BlueprintTreeView.
-- If an unlocked object is absent there, add just that object, preserving sorting,
-- each existing row, the normal selection logic, and the original details widget.
local function completeList(w,mask)
    if not live(w) or w.SelectedCategory:ToString():lower()~="hazard" then return end
    local tree=w.LogbookEntriesTree
    if not live(tree) then return end
    local shown=tree:GetListItems()
    if not shown then return end
    local seen=0
    for i=1,#shown do seen=seen | flag(shown[i]) end
    local missing=mask & ~seen
    if missing==0 then return end
    local added=0
    for k,path in ipairs(paths) do
        local bit=1<<(k-1)
        if missing & bit~=0 then
            local item=StaticFindObject(path)
            if flag(item)==bit then
                tree:AddItem(item)
                added=added+1
            end
        end
    end
    if added>0 then
        local current=tree:GetListItems()
        local confirmed=0
        for i=1,#current do confirmed=confirmed | flag(current[i]) end
        if confirmed & missing==missing then
            C.log("PT|nativebook completed hazard list +%d",added)
            local total,known=tonumber(w.totalEntryCount),tonumber(w.totalUnlockedCount)
            if total and known and total+added==#current then
                w.totalEntryCount=total+added
                w.totalUnlockedCount=known+added
                w:UpdateTotalUnlockedText()
            end
        end
    end
end
local function onFill(ctx)
    if state.mask==0 then return end
    -- Do not edit the list during the Blueprint traversal.
    pcall(function() state.widget=C.lease(ctx:get()) end)
end
local function service(t)
    if state.mask==0 then return end
    if not hooked and t>=state.attach then
        state.attach=t+2
        hooked=pcall(RegisterHook,"/Game/UI/LogBook/UMG_LogBook_Main.UMG_LogBook_Main_C:FillList",onFill)
        state.inspect=true
    end
    if state.widget then
        local handle=state.widget
        state.widget=nil
        local w=C.resolve(handle)
        if w then completeList(w,state.mask) end
    end
    if state.inspect and t>=state.probe then
        state.inspect=false
        state.probe=t+1
        for _,w in ipairs(FindAllOf("UMG_LogBook_Main_C") or {}) do
            if live(w) and w:IsVisible() then completeList(w,state.mask) end
        end
    end
end
function M.menu(t)
    local ok,err=pcall(service,t)
    if not ok then warn(t,err) end
end

-- Re-read the authoritative Entries array before and after each request. A
-- successful Lua call alone is not proof of registration. Never send text,
-- asset paths from a peer, or a guessed vanilla unlock tag to AddEntry.
local function sync(t,bits)
    if t<state.ready then return 0 end
    if bits==state.wanted and t<state.check then return state.mask end
    local b=book()
    if not b then state.ready=t+1;return 0 end
    local id=C.identity(b)
    if not id then return 0 end
    if id~=state.owner or #b.Entries~=state.count or bits~=state.wanted or t>=state.rescan then
        if id~=state.owner then
            state.owner=id;state.backoff={};state.attempt=0
        end
        local observed=inventory(b)
        if observed~=state.mask then state.inspect=true end
        state.mask=observed;state.count=#b.Entries;state.rescan=t+45
    end
    state.wanted=bits
    local pending=bits & ~state.mask
    state.check=t+(pending==0 and 4 or .35)
    if pending==0 or t<state.attempt then return state.mask end
    for k,path in ipairs(paths) do
        local bit=1<<(k-1)
        if pending & bit~=0 and t>=(state.backoff[k] or 0) then
            state.attempt=t+.45
            state.backoff[k]=t+12
            local item=asset(path,bit)
            if not item then
                warn(t,"missing PacificTogetherHazards_P.pak or "..path)
                break
            end
            -- Loading a package can trigger other listeners, including co-op restoration.
            b=book()
            if not b or id~=C.identity(b) then return 0 end
            local found=inventory(b)
            if found & bit==0 then
                b:AddEntry(item)
                found=inventory(b)
            end
            state.mask=found;state.count=#b.Entries;state.inspect=true
            if found & bit~=0 then
                state.backoff[k]=nil
                C.log("PT|nativebook registered %s",path)
            else
                warn(t,"entry pending "..path)
            end
            break
        end
    end
    return state.mask
end
function M.sync(t,bits)
    local ok,mask=pcall(sync,t,bits)
    if ok then return mask end
    state.ready=t+2
    warn(t,mask)
    return 0
end
return M
