-- Mounted props and displays for the station. Uses references from the local game.
local U,C,X,S=require("UEHelpers"),require("common"),require("b01mesh"),require("postshop")
local V,R,col,valid=X.vec,X.rot,X.col,X.valid
local Bank,Parts=require("b01bank"),require("b01parts")
local Scan,Pointer=require("b01scan"),require("b01pointer")
local M={}
local dark,dim,green,cream,yellow=col(.002,.012,.012),col(.026,.078,.073),col(.24,.91,.65),col(.86,.91,.73),col(1,.59,.13)
local stations="/Game/Gameplay/CarGarage/Stations/"
local props="/Game/Env/Generic/Props/"
local garage=props.."Clutter/Garage/"
local furniture=props.."Furniture/"
local function screens(ctx,pc,r)
    local plane=require("b01screen").plane
    ctx.font=X.asset("/Game/UI/Fonts/Font_Headset_Default.Font_Headset_Default")
    -- The stock monitor face is centred 24.28 cm to the side of the cabinet.
    local bar,label,_,bind=plane(ctx,pc,V(-242.28,-248.56,245.74),31,620,460,-90)
    bar(0,0,620,460,dark);bar(22,76,576,3,green);bar(22,373,576,2,dim)
    label(10,12,600,56,28,green,"Б-01    /    ДИАГНОСТИКА")
    r.header=label(10,104,600,64,28,cream)
    r.cause=label(4,192,612,62,28,green)
    r.effect=label(4,266,612,62,28,yellow)
    r.prompt=label(5,392,610,58,22,cream)
    r.screen=bind()
    local rect,word,_,show=plane(ctx,pc,V(117,-743,269),160,800,400,90)
    rect(0,0,800,400,dark);rect(18,73,764,3,green)
    word(0,12,800,48,29,green,"ПОСТ 07    /    ПИТАНИЕ Б-01")
    r.cell={}
    for i=1,4 do
        local x=21+(i-1)*191
        rect(x,100,184,184,dim)
        word(x,110,184,48,25,cream,"АКБ 0"..i)
        r.cell[i]=word(x,170,184,66,34,green)
        word(x,233,184,48,22,cream,"ИЗ 50")
    end
    r.bottom=word(10,315,780,62,26,yellow)
    r.board=show()
end
local function leverPose(r)
    if r.socket then
        r.lever:K2_SetRelativeLocationAndRotation(V(0,0,0),R(90,0,r.angle),false,{},true)
    else
        -- Same composed pose in the station's frame if the socket is missing.
        r.lever:K2_SetRelativeLocationAndRotation(r.pivot,R(-90,0,90+r.angle),false,{},true)
    end
end
local function cabin(ctx,r,box,fitting)
    local function put(dir,name,x,y,z,yaw,scale,angle)
        local m=assert(X.asset(dir..name.."."..name),name)
        return fitting(m,V(x,y,z),angle or R(yaw),V(scale or 1,scale or 1,scale or 1),true)
    end
    local charge=stations.."BatteryCharger/"
    local pump=stations.."GasPump/"
    r.diag=put(stations.."QuirkFixer/","SM_TinkerStation_01",-218,-239,92,-90)
    -- The stock highlight is a separate monitor shell. Do not cover the
    -- live screen or outline the entire cabinet and the bench under it.
    local ok,screen=pcall(put,stations.."QuirkFixer/","SM_TinkerStation_01_Highlight",-218,-239,92,-90)
    if ok then
        r.face=screen
        screen:SetVisibility(false,false);screen:SetCastShadow(false)
        if not pcall(function()screen:SetRenderInMainPass(false)end) then screen.bRenderInMainPass=false end
        if not pcall(function()screen:SetRenderInDepthPass(false)end) then
            pcall(function()screen.bRenderInDepthPass=false end)
        end
    end
    box(-226,-243,176,139,82,168)
    r.charger=put(charge,"SM_BatteryCharger",-24,-259,92,-90)
    box(-20,-258,179,174,108,174)
    -- BP_Garage_BatteryCharger uses the 01 socket and a 150-degree sweep.
    r.pivot=V(-36.431,-292.796,194.476)
    r.lever=put(charge,"SM_Battery_Charger_Switch",r.pivot.X,r.pivot.Y,r.pivot.Z,-90)
    local socket=FName("Battery_Charger_01_Switch")
    local attached,okSocket=pcall(function()
        return r.charger:DoesSocketExist(socket) and
            r.lever:K2_AttachToComponent(r.charger,socket,2,2,2,false)
    end)
    r.socket=attached and okSocket
    leverPose(r)
    r.pump=put(pump,"SM_GasPump_Upgrade_01",-149,-63,0,180)
    box(-149,-60,92,68,95,184)
    r.handle=put(pump,"SM_GasPump_Handle_Upgrade_01",-149,-15,113,0,1,R(180,-90))
    local function decor(...)
        local ok,err=pcall(put,...)
        if not ok then C.log("PT|post07 prop %s",tostring(err)) end
        return ok
    end
    if decor(furniture,"SM_Desk_Metal_01",117,-698,92,90) then
        box(113,-698,140,172,94,96)
        decor(garage,"SM_Welder_01",77,-702,192,12)
        decor(garage,"SM_Clutter_Garage_Pliers_01",114,-668,193,65)
        decor(garage,"SM_Clutter_Garage_Screwdrivers_01",145,-682,193,-12)
        decor(garage,"SM_Clutter_Garage_OilCan_01",179,-718,192,22)
        decor(garage,"SM_Toolbox_01_Body",138,-721,192,94)
    end
    if decor(props.."OfficeChair/","SM_Office_Chair",118,-592,92,-108,.91) then box(118,-592,132,52,54,79) end
    if decor(furniture,"SM_Office_FileCabinets_01b",-333,-643,92,-90) then
        box(-333,-643,166,45,51,148)
        decor(garage,"SM_Clutter_Garage_PaintCan_01",-329,-646,240,23)
    end
    -- Physical back of the old instrument desk, shelves and storage lockers.
    box(212,-375,140,69,310,96)
    box(-345,-418,197,49,301,210)
    box(-166,-704,205,272,88,225)
    X.light(ctx,"bench",V(124,-554,364),R(),276,col(1,.74,.46),530)
    X.light(ctx,"terminal",V(-203,-410,328),R(),263,col(.53,.87,.82),320)
    X.light(ctx,"pump",V(-134,-2,233),R(),218,col(1,.67,.39),280)
end
local function sound(ctx,event,kind)
    if ctx.site.probe then return end
    local p=S.points[kind] or {646,-350,102}
    local pos=V(ctx.site.x-64.5+p[1],ctx.site.y-260+p[2],ctx.site.z+p[3])
    local ak=StaticFindObject("/Script/AkAudio.Default__AkGameplayStatics")
    if valid(ak) then ak:PostEventAtLocationByName(event,pos,R(),U.GetWorldContextObject()) end
end
function M.init(ctx)
    ctx.sound=function(event,kind)pcall(sound,ctx,event,kind)end
end
local function hose(ctx,r,s,on)
    if not on then
        r.handle:K2_SetRelativeLocationAndRotation(V(-149,-15,113),R(180,-90),false,{},true)
        if r.hose then r.hose:SetVisibility(false,false) end
        return
    end
    if not s then return end
    local h=math.rad(s.yaw)
    local x=s.x-ctx.site.x+64.5+47*math.cos(h)+139*math.sin(h)
    local y=s.y-ctx.site.y+260+47*math.sin(h)-139*math.cos(h)
    local z=s.z-ctx.site.z+1
    r.handle:K2_SetRelativeLocationAndRotation(V(x,y,z),R(s.yaw+90,8),false,{},true)
    if not r.hose then r.hose=X.component(ctx,"ProceduralMeshComponent.ProceduralMeshComponent",V(0,0,0)) end
    local pts,nm,uv,colors,idx={},{},{},{},{}
    local function point(t)
        return V(-149+(x+149)*t,-15+(y+15)*t-42*math.sin(math.pi*t),
            math.max(3,105+(z-105)*t-88*math.sin(math.pi*t)))
    end
    for i=0,22 do
        local c=point(i/22)
        local p,q=point((i-1)/22),point((i+1)/22)
        local a=math.atan(q.Y-p.Y,q.X-p.X)
        local b=math.atan(q.Z-p.Z,math.sqrt((q.X-p.X)^2+(q.Y-p.Y)^2))
        for j=0,7 do
            local u,v=math.sin(j*math.pi/4),math.cos(j*math.pi/4)
            local n=V(-math.sin(a)*v-math.cos(a)*math.sin(b)*u,math.cos(a)*v-math.sin(a)*math.sin(b)*u,math.cos(b)*u)
            pts[#pts+1]=V(c.X+1.85*n.X,c.Y+1.85*n.Y,c.Z+1.85*n.Z)
            nm[#nm+1]=n;uv[#uv+1]={X=i/22,Y=j/8};colors[#colors+1]=col(.04,.052,.045)
            if i>0 then
                local l=(i-1)*8+j;local m=(i-1)*8+(j+1)%8
                for _,k in ipairs({l,l+8,m,m,l+8,m+8}) do idx[#idx+1]=k end
            end
        end
    end
    r.hose:CreateMeshSection_LinearColor(0,pts,idx,nm,uv,{},{},{},colors,{},false)
    r.hose:SetMaterial(0,ctx.color);r.hose:SetVisibility(true,false)
end
local function update(ctx,r,s,t)
    local site=ctx.site
    local charge=not not site.charge
    local fill=not not site.filling
    if r.charge~=charge then
        if charge or r.charge then ctx.sound("ui_garage_vehCharge_"..(charge and "start" or "stop"),"charge") end
        r.charge=charge
        X.light(ctx,"lever",V(-40,-325,207),R(),106,green,charge and 100 or 0)
    end
    local goal=charge and 80 or -70
    local dt=math.min(.1,t-(r.prev or t));r.prev=t
    if r.angle~=goal then
        r.angle=r.angle+math.max(-330*dt,math.min(330*dt,goal-r.angle))
        leverPose(r)
    end
    if fill~=r.fill and (s or not fill) then
        if fill or r.fill then
            ctx.sound("sfx_station_gasPump_fueling_machine_"..(fill and "start" or "stop"),"fuel")
        end
        r.fill=fill;hose(ctx,r,s,fill)
    end
    if t<(r.next or 0) then return end
    r.next=t+.18
    if not r.screen then
        local pc=U.GetPlayerController()
        if not valid(pc) then return end
        screens(ctx,pc,r)
    end
    local dock=s and S.docked(site,s)
    local q=dock and site.scan or 0
    local scanning=ctx.pending=="scan" or (ctx.pending or ""):find("fix",1,true)
    r.header(not dock and "НЕТ СВЯЗИ" or scanning and "ПРОВЕРКА..." or q==0 and "ОЖИДАНИЕ" or q==4 and "НОРМА" or "СТРАННОСТЬ",q>0 and q<4 and yellow or cream)
    r.cause(not dock and "ОТСЕК 01" or S.cause[q] or (q==4 and "Странностей нет" or "Цепи управления"))
    r.effect(S.effect[q] or "")
    r.prompt(not dock and "УСТАНОВИТЕ Б-01" or scanning and "ПРОВЕРКА ЦЕПЕЙ" or q==0 and "ЗАПУСТИТЬ ТЕСТ" or q==4 and "ТЕСТ ЗАВЕРШЁН" or "УСТРАНИТЬ")
    for i=1,4 do
        local healthy=dock and Parts.fixed(s,41+i)>0
        local n=healthy and Bank.get(s,i) or 0
        r.cell[i](not dock and "—" or healthy and string.format("%.1f",n):gsub("%.",",") or "ОТКАЗ",healthy and n>10 and green or yellow)
    end
    r.bottom(not dock and "НЕТ ПОДКЛЮЧЕНИЯ" or
        string.format("%s    /    БАК %d%%",charge and "ИДЁТ ЗАРЯД" or "СЕТЬ ГОТОВА",math.floor(s.fuel+.5)))
end
local function mark(c,on)
    if not valid(c) then return end
    c:SetCustomDepthStencilWriteMask(on and 2 or 0)
    c:SetCustomDepthStencilValue(on and 1 or 0)
    c:SetRenderCustomDepth(on)
end
-- Keep the station's scan and highlight independent of B-01's body panels.
-- Only scalar data and the projected marker's world position reach the HUD.
function M.focus(ctx,card,t)
    local r=ctx.room
    if not r then return end
    local ov=package.loaded.overlay
    local k=card and card.part.station
    local target=k=="charge" and r.lever or k=="scan" and (r.face or r.diag)
        or k=="fuel" and (ctx.site.filling and r.pump or r.handle) or nil
    if target~=r.mark then
        if r.mark then
            mark(r.mark,false)
            if r.mark==r.face then r.face:SetVisibility(false,false) end
        end
        r.mark=target
        if target then
            if target==r.face then r.face:SetVisibility(true,false) end
            mark(target,true)
        end
    end
    if card and target then
        card.pin=Pointer.center(target)
        r.focusAt=t
        if ov then ov.postCard=card end
        r.scanner=r.scanner or {complete=true}
        Scan.tick(r.scanner,{bayCard=card,bayHint=card.key},t)
    else
        if ov then ov.postCard=nil end
        if r.scanner then Scan.hide(r.scanner) end
        r.focusAt=nil
    end
end
function M.run(ctx,s,box,fitting)
    if ctx.stage~=3 or ctx.shopError then return end
    if not ctx.room then
        ctx.room={angle=-70}
        cabin(ctx,ctx.room,box,fitting)
    end
    local t=os.clock()
    if ctx.room.focusAt and t-ctx.room.focusAt>.20 then pcall(M.focus,ctx,nil,t) end
    update(ctx,ctx.room,s,t)
end
function M.close(ctx)
    pcall(M.focus,ctx,nil,0)
    if ctx.room and ctx.room.scanner then Scan.clear(ctx.room.scanner) end
    S.cancel(ctx)
    if ctx.room and ctx.room.fill then ctx.sound("sfx_station_gasPump_fueling_machine_stop","fuel") end
    if ctx.room and ctx.room.charge then ctx.sound("ui_garage_vehCharge_stop","charge") end
end
return M
