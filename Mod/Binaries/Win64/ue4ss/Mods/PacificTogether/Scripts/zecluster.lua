-- Local, non-interactive instruments. Each Lua mod gets its own instance.
-- The main wagon belongs to ZoneEngines. The second belongs to PacificTogether.
local M={}
local function v(x,y,z)return {X=x,Y=y,Z=z}end
local function rgb(r,g,b)return {R=r,G=g,B=b,A=1}end
local function clamp(n,lo,hi)return math.max(lo,math.min(hi,n))end
local function round(n)return math.floor(n+.5)end
local function live(o)return o and o:IsValid() and not o:HasAnyInternalFlags(EInternalObjectFlags.PendingKill)end
local function asset(path)
    local o=StaticFindObject(path)
    if not live(o) then pcall(LoadAsset,path);o=StaticFindObject(path) end
    if live(o) then return o end
end
local screen=rgb(.004,.012,.010)
local glass=rgb(.012,.029,.023)
local idle=rgb(.032,.067,.051)
local text=rgb(.80,.93,.58)
local mint=rgb(.18,.84,.57)
local amber=rgb(1,.48,.055)
local red=rgb(1,.10,.032)
local black=rgb(.002,.003,.003)
local function ink(o,c)o:SetColorAndOpacity({SpecifiedColor=c,ColorUseRule=0})end

-- Local axes of the panel are +X towards the driver, Y across the face,
-- Z up. Positions below are centimetres in the chassis coordinate system.
function M.mount(second)
    if second then return {x=110,y=-45.8,z=45.4,angle=16,width=31.2,height=356} end
    return {x=105.5,y=-51.5,z=51.65,angle=11,width=24,height=260}
end
-- Stepped steel enclosure, retaining strip, brass fasteners and dash brackets.
-- All sections are built once. The gauges are on a single separate world surface.
local palette={rgb(.035,.049,.043),rgb(.145,.173,.144),rgb(.009,.013,.012),rgb(.45,.24,.067),rgb(.29,.32,.28)}
local function geometry(m,second)
    local groups={}
    for i=1,#palette do groups[i]={v={},n={},t={}} end
    local function face(id,a,b,c,d)
        local g=groups[id]
        local x,y,z=b.X-a.X,b.Y-a.Y,b.Z-a.Z
        local u,w,h=c.X-a.X,c.Y-a.Y,c.Z-a.Z
        local nx,ny,nz=y*h-z*w,z*u-x*h,x*w-y*u
        local mag=math.sqrt(nx*nx+ny*ny+nz*nz)
        local normal=v(nx/mag,ny/mag,nz/mag)
        local n=#g.v
        for _,q in ipairs({a,b,c,d}) do g.v[#g.v+1]=q;g.n[#g.n+1]=normal end
        for _,k in ipairs({0,2,1,0,3,2}) do g.t[#g.t+1]=n+k end
    end
    local function box(id,x,y,z,dx,dy,dz)
        local a,b,c=dx*.5,dy*.5,dz*.5
        local p,q,r,s=v(x+a,y-b,z-c),v(x+a,y+b,z-c),v(x+a,y+b,z+c),v(x+a,y-b,z+c)
        local e,f,g,h=v(x-a,y-b,z-c),v(x-a,y+b,z-c),v(x-a,y+b,z+c),v(x-a,y-b,z+c)
        face(id,p,q,r,s);face(id,e,h,g,f);face(id,e,p,s,h);face(id,q,f,g,r)
        face(id,s,r,g,h);face(id,p,e,f,q)
    end
    local w,h=m.width/2,m.width*m.height/1920
    box(1,-1.45,0,0,2.38,2*w+1.24,2*h+1.04)
    box(3,-.17,0,0,.24,2*w+.42,2*h+.28)
    for _,side in ipairs({-1,1}) do
        box(2,-.12,0,side*(h+.32),.52,2*w+.76,.43)
        box(2,-.12,side*(w+.45),0,.52,.52,2*h+1.04)
        box(3,.16,0,side*(h+.09),.13,2*w,.09)
        for _,edge in ipairs({-1,1}) do
            local y,z=side*(w+.43),edge*(h-.17)
            box(4,.175,y,z,.105,.32,.32);box(3,.238,y,z,.04,.205,.048)
        end
        -- A horizontal return bends back to the top of the original status box.
        local angle=math.rad(m.angle)
        local sy=side*(second and 11.6 or 5.9)+(second and 0 or 1.8)
        local reach=second and 6.7 or 10.78
        local dz=(second and 38.18 or 44.85)-m.z
        local x=-reach*math.cos(angle)+dz*math.sin(angle)
        local z=reach*math.sin(angle)+dz*math.cos(angle)
        box(1,(x-1.6)/2,sy,-h+.18,math.abs(x+1.6)+.82,1.08,.54)
        box(2,x,sy,(z-h+.18)/2,.72,1.08,math.abs(z+h-.18)+.30)
        box(1,x,sy,z,1.32,1.65,.31)
        box(5,.16,side*(w-1.35),-h-.33, .045,1.48,.065)
    end
    for j=0,4 do box(3,-1.38,(j-2)*.86,h+.545,1.33,.36,.065) end
    return groups
end
M.geometry=geometry
local function component(ctx,cls)
    local mount=ctx.m
    local t={Rotation={X=0,Y=0,Z=0,W=1},Translation=v(0,0,0),Scale3D=v(1,1,1)}
    local c=ctx.actor:AddComponentByClass(StaticFindObject(cls),true,t,false)
    assert(live(c),"component unavailable "..cls)
    ctx.parts[#ctx.parts+1]=c
    c:SetVisibility(false,false)
    c:SetMobility(2)
    c:SetGenerateOverlapEvents(false);c:SetCollisionEnabled(0);c:SetCastShadow(false)
    c:K2_AttachToComponent(ctx.parent,FName("None"),2,2,2,false)
    c:K2_SetRelativeLocationAndRotation(v(mount.x,mount.y,mount.z),{Yaw=180,Pitch=mount.angle,Roll=0},false,{},true)
    return c
end
local function shell(ctx)
    local c=component(ctx,"/Script/ProceduralMeshComponent.ProceduralMeshComponent")
    local mat=assert(asset("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial"),"missing base material")
    for j,q in ipairs(geometry(ctx.m,ctx.second)) do
        c:CreateMeshSection_LinearColor(j-1,q.v,q.t,q.n,{},{},{},{},{},{},false)
        local mid=c:CreateDynamicMaterialInstance(j-1,mat,FName("ZE_Bezel_"..j))
        if live(mid) then mid:SetVectorParameterValue(FName("Color"),palette[j]) end
    end
    c:SetVisibility(true,false)
end
local function build(ctx,pc)
    local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local w=lib:Create(pc,StaticFindObject("/Script/UMG.UserWidget"),pc)
    assert(live(w) and live(w.WidgetTree),"missing instrument widget")
    ctx.widget=w
    local tree=w.WidgetTree
    local id=0
    local function make(name)
        id=id+1
        return StaticConstructObject(StaticFindObject("/Script/UMG."..name),tree,FName("ZEInstrument"..id))
    end
    local root=make("CanvasPanel");tree.RootWidget=root
    local function place(o,x,y,width,height)
        local slot=root:AddChildToCanvas(o)
        slot:SetPosition({X=x,Y=y});slot:SetSize({X=width,Y=height})
        return o
    end
    local function rect(x,y,width,height,c)
        local box=make("Border")
        box:SetBrushColor(c)
        return place(box,x,y,width,height)
    end
    local font=asset("/Game/UI/Fonts/Font_Headset_Default.Font_Headset_Default")
    local function label(str,x,y,width,height,size,c)
        local o=make("TextBlock")
        local f=o.Font;f.Size=size
        if font then f.FontObject=font end
        o:SetFont(f);o:SetText(FText(str));o:SetJustification(1);ink(o,c)
        return place(o,x,y,width,height)
    end
    local shift=ctx.second and 96 or 0
    rect(0,0,960,ctx.m.height,screen)
    ctx.gauges={}
    if ctx.second then
        ctx.speed=label("",6,9,306,78,48,text)
        ctx.trans=label("",308,7,640,45,29,mint)
        ctx.levels=label("",308,49,640,44,28,text)
        rect(10,91,940,3,idle)
    end
    for i,title in ipairs({"МОТОР","ВПУСК","АНТИФРИЗ","НАДДУВ"}) do
        local x=240*(i-1)
        rect(x+6,shift+6,228,130,glass)
        label(title,x+6,shift+6,228,41,27,mint)
        local g={bars={},colors={},value=label("",x+4,shift+41,232,79,51,text)}
        for j=1,12 do
            g.bars[j]=rect(x+13+(j-1)*18,shift+118,15,12,idle)
        end
        ctx.gauges[i]=g
    end
    -- Keep both live values on screen when the fault ticker takes over.
    rect(6,shift+142,445,62,glass)
    rect(457,shift+142,497,62,glass)
    label("МОЩН.",12,shift+153,146,45,28,mint)
    ctx.output=label("—",158,shift+143,167,61,41,text)
    label("л.с.",325,shift+153,120,45,28,mint)
    ctx.resource=label("ТОПЛ.",463,shift+153,139,45,28,mint)
    ctx.flow=label("—",602,shift+144,208,60,39,text)
    label("ед/с",810,shift+153,138,45,28,mint)
    ctx.tape=rect(6,shift+210,948,45,glass)
    ctx.notice=label("",10,shift+211,940,44,29,text)
    ctx.blank=rect(0,0,960,ctx.m.height,black)
    root:SetVisibility(3);w:SetVisibility(3)
    local screenPart=component(ctx,"/Script/UMG.WidgetComponent")
    ctx.screen=screenPart
    local sc=ctx.m.width/960
    screenPart:SetRelativeScale3D(v(sc,sc,sc))
    screenPart:SetWidgetSpace(0)
    screenPart:SetDrawSize({X=960,Y=ctx.m.height})
    screenPart:SetWidget(w)
    screenPart:SetCollisionEnabled(0)
    assert(live(screenPart:GetUserWidgetObject()),"instrument not bound")
    pcall(function()screenPart:SetWindowFocusable(false)end)
    pcall(function()screenPart:SetTickWhenOffscreen(false)end)
    pcall(function()screenPart:SetRedrawTime(.10)end)
    screenPart:SetVisibility(true,false)
    local ok,err=pcall(shell,ctx)
    if not ok then print("[ZECluster] housing "..tostring(err).."\n") end
end

local function fault(s)
    local f=0
    if (s.temp or 22)>110 then f=f|1 end
    if (s.rhp or 100)<50 then f=f|2 end
    if (s.limit or 1)<.99 then f=f|4 end
    if (s.fluid or 100)<=20 then f=f|8 end
    if s.jammed or ((s.m8 or 0)>0 and (s.h8 or 100)<=0) then f=f|16 end
    if s.tripped or ((s.m7 or 0)>0 and (s.h7 or 100)<=0) then f=f|32 end
    if (s.brakeT or 0)>190 then f=f|64 end
    return f
end
local function reading(n,scale,hi)
    return type(n)=="number" and n==n and n>=0 and n<math.huge and round(clamp(n*scale,0,hi)) or -1
end
function M.readings(s)
    return reading(s.shaftHp,1,9999),reading(s.motorFlow,1000,9999),s.batteryDrive and 1 or 0
end
function M.sample(s,on,level,status)
    local hpNow,flowMilli,cell=M.readings(s)
    return {on=on,hpNow=hpNow,flowMilli=flowMilli,cell=cell,temp=round(s.temp or 22),air=round(s.air or 22),fluid=round(clamp(s.fluid or 100,0,100)),
        boost=level and round(100*clamp(level,0,1)) or -1,flags=fault(s),status=status or ""}
end
local function warnLines(a)
    local list={}
    for i,word in ipairs({"ПЕРЕГРЕВ МОТОРА","ТЕЧЬ РАДИАТОРА","СБРОС НАДДУВА","МАЛО ОЖ","ЗАКЛИНИЛО","ЗАМЕНИ ПРЕДОХРАНИТЕЛЬ","ТОРМОЗА"}) do
        if a.flags&(1<<(i-1))~=0 then list[#list+1]=word end
    end
    return list
end
-- Keep the hot/low gauges highlighted while the secondary readouts rotate.
local function ticker(a,t)
    local msgs=warnLines(a)
    local pages={}
    local function page(line,alarm)
        if line~="" then pages[#pages+1]={line,alarm} end
    end
    local function wrap(line,alarm)
        local buf=""
        -- Lua's locale-dependent %s can match a continuation byte in Cyrillic.
        for word in line:gmatch("[^ ]+") do
            local joined=buf=="" and word or buf.." "..word
            if (utf8.len(joined) or 100)>34 then page(buf,alarm);buf=word else buf=joined end
        end
        page(buf,alarm)
    end
    local warning=""
    for _,msg in ipairs(msgs) do
        local both=warning=="" and msg or warning.." / "..msg
        if utf8.len(both)>34 then page(warning,true);warning=msg else warning=both end
    end
    page(warning,true)
    wrap(a.status,false)
    if #pages==0 then return "",false end
    local q=pages[1+math.floor(t/2.5)%#pages]
    return q[1],q[2] or q[1]:find("ПЕРЕГРЕВ",1,true)~=nil or q[1]:find("ПОСАДКА",1,true)~=nil
end
M.ticker=ticker
local function render(ctx,a,t)
    if ctx.power~=a.on then
        ctx.blank:SetVisibility(a.on and 1 or 3);ctx.power=a.on
    end
    if not a.on then return end
    local values={a.temp,a.air,a.fluid,a.boost}
    local ratio={(a.temp-20)/110,(a.air-20)/80,a.fluid/100,a.boost/100}
    local danger={a.flags&1~=0 and red or a.temp>=100 and amber or text,
        a.air>=82 and red or a.air>=66 and amber or text,
        a.fluid<=10 and red or a.flags&10~=0 and amber or text,
        a.boost<0 and idle or a.flags&4~=0 and amber or text}
    for i,g in ipairs(ctx.gauges) do
        local number=values[i]
        if g.num~=number or g.color~=danger[i] then
            local caption=i==4 and number<0 and "—" or (number..(i<3 and "°" or "%"))
            g.value:SetText(FText(caption));ink(g.value,danger[i])
            local steps=round(clamp(ratio[i],0,1)*12)
            for j=1,12 do
                local c=j>steps and idle or danger[i]==text and mint or danger[i]
                if g.colors[j]~=c then g.bars[j]:SetBrushColor(c);g.colors[j]=c end
            end
            g.num=number;g.color=danger[i]
        end
    end
    local power,flow,cell=a.hpNow or -1,a.flowMilli or -1,a.cell or 0
    if ctx.lastHp~=power then
        ctx.output:SetText(FText(power<0 and "—" or tostring(power)))
        ctx.lastHp=power
    end
    if ctx.lastFlow~=flow then
        local line=flow<0 and "—" or string.format("%d,%03d",flow//1000,flow%1000)
        ctx.flow:SetText(FText(line))
        ctx.lastFlow=flow
    end
    if ctx.cell~=cell then
        ctx.resource:SetText(FText(cell==1 and "АКБ" or "ТОПЛ."))
        ctx.cell=cell
    end
    if ctx.fault~=a.flags then ctx.fault=a.flags;ctx.at=t end
    local line,alert=ticker(a,t-ctx.at)
    if ctx.last~=line or ctx.alert~=alert then
        ctx.notice:SetText(FText(line))
        ctx.tape:SetBrushColor(alert and amber or glass)
        ink(ctx.notice,alert and black or text)
        ctx.last=line;ctx.alert=alert
    end
    if ctx.second then
        local speed=math.floor(math.abs(a.v)*.036)
        local gear=a.v<0 and "R" or "D"..a.trans
        local levels=string.format("БАК %d%%  АКБ %d%%  ОЖ %d%%",a.fuel,a.battery,a.fluid or 100)
        ctx.speed:SetText(FText(speed.." км/ч"))
        ctx.trans:SetText(FText(string.format("%s  %d об/мин  %.1f км",gear,a.rpm,a.km)))
        ctx.levels:SetText(FText(levels))
        ink(ctx.levels,math.min(a.fuel,a.battery,a.fluid or 100)<=20 and amber or text)
    end
end
-- The owner destroys its own components on map unload. Never call back into
-- actors from a previous world, and never write visual state to game saves.
local current,retry,reported=nil,0,false
local function cleanup()
    local ctx=current;current=nil
    if not ctx then return end
    for _,c in ipairs(ctx.parts) do
        pcall(function() if live(c) then c:DestroyComponent() end end)
    end
end
local function display(actor,parent,pc,a,t,second)
    if t<retry or not live(actor) or not live(parent) or not live(pc) then return false end
    local id=actor:GetAddress()
    if current and (current.id~=id or current.root~=parent:GetAddress()) then cleanup() end
    if current and (not live(current.screen) or not live(current.widget)) then cleanup() end
    if not current then
        current={id=id,root=parent:GetAddress(),parts={},actor=actor,parent=parent,m=M.mount(second),second=second}
        build(current,pc)
        print("[ZECluster] world instruments bound "..(second and "second" or "primary").."\n")
    end
    render(current,a,t)
    return a.on
end
function M.show(actor,parent,pc,a,t,second)
    local good,visible=pcall(display,actor,parent,pc,a,t,second)
    if good then return visible end
    if not reported then print("[ZECluster] "..tostring(visible).."\n");reported=true end
    cleanup();retry=t+6
    return false
end

-- ASCII only over the mod bridge. The text is host-generated and never used
-- to look up an object, execute a command, or change simulation values.
local function encode(a,legacy)
    if not a.on then return "0" end
    local hex=a.status:gsub(".",function(c)return string.format("%02x",string.byte(c))end)
    if legacy then return string.format("1,%d,%d,%d,%d,%d,%s",a.temp,a.air,a.fluid,a.boost,a.flags,hex) end
    return string.format("2,%d,%d,%d,%d,%d,%d,%d,%d,%s",a.temp,a.air,a.fluid,a.boost,a.flags,
        a.hpNow or -1,a.flowMilli or -1,a.cell or 0,hex)
end
local function decode(data)
    if data=="0" then return {on=false} end
    if type(data)~="string" or #data>940 then return end
    local t,i,f,b,m,p,r,c,hex=data:match("^2,(%d+),(%d+),(%d+),(%-?%d+),(%d+),(%-?%d+),(%-?%d+),([01]),([%da-f]*)$")
    if t then
        p,r,c=tonumber(p),tonumber(r),tonumber(c)
        if not p or not r or p< -1 or p>9999 or r< -1 or r>9999 then return end
    else
        t,i,f,b,m,hex=data:match("^1,(%d+),(%d+),(%d+),(%-?%d+),(%d+),([%da-f]*)$")
        p,r,c=-1,-1,0
    end
    t,i,f,b,m=tonumber(t),tonumber(i),tonumber(f),tonumber(b),tonumber(m)
    if not t or t>250 or i>250 or f>100 or not b or b< -1 or b>100 or m>127 or #hex%2~=0 then return end
    local str=hex:gsub("..",function(h)return string.char(tonumber(h,16))end)
    if not utf8.len(str) or str:find("[%z\1-\31\127]") then return end
    for word in str:gmatch("[^ ]+") do if utf8.len(word)>34 then return end end
    return {on=true,temp=t,air=i,fluid=f,boost=b,flags=m,status=str,hpNow=p,flowMilli=r,cell=c}
end
M.encode=encode;M.decode=decode
local oldValue,receivedAt,remote
function M.primary(actor,parent,pc,s,on,level,status,t,host)
    local a
    if host then
        a=M.sample(s,on,level,status)
        local data=encode(a)
        if data~=oldValue then
            pcall(function()Mod:SetSharedVariable("ZE_ClusterLocal",data)end)
            oldValue=data
        end
    else
        local value=Mod:GetSharedVariable("ZE_ClusterGuest")
        if value~=oldValue and type(value)=="string" then
            local packet=value:match("^%d+|(.*)$")
            remote=decode(packet);receivedAt=t;oldValue=value
        end
        a=remote and t-receivedAt<3.5 and remote or {on=false}
    end
    return M.show(actor,parent,pc,a,t,false)
end
local nextSend,lastData,lastSent,accepted,sequence=0,nil,-5,0,0
function M.connect(C,N)
    N.on("g.bay.gauges",function(_,msg)
        if C.netMode()~="client" or N.lifecycle()~="active" or not N.hostSupports("gauges1")
            or type(msg)~="string" or #msg>1024 then return end
        local epoch,seq,data=msg:match("^([^|]+)|(%d+)|([^|]+)$")
        seq=tonumber(seq)
        if epoch~=N.worldToken() or not seq or seq<=accepted or seq>2147483647 or not decode(data) then return end
        Mod:SetSharedVariable("ZE_ClusterGuest",seq.."|"..data)
        accepted=seq
    end)
end
function M.send(N,t,peers)
    if t<nextSend or #peers==0 then return end
    nextSend=t+.20
    local token=N.worldToken()
    if not token then return end
    local data=Mod:GetSharedVariable("ZE_ClusterLocal") or "0"
    if lastData==data and t-lastSent<1.3 then return end
    local decoded=decode(data)
    if not decoded then return end
    lastData=data;lastSent=t;sequence=sequence+1
    local old
    for _,pc in ipairs(peers) do
        if N.peerSupports(pc,"gauges1") then
            local payload=data
            if not N.peerSupports(pc,"gauges2") then old=old or encode(decoded,true);payload=old end
            N.toGuest(pc,"g.bay.gauges",token.."|"..sequence.."|"..payload)
        end
    end
end
function M.detach()
    current=nil;retry=0
end
function M.travel()
    M.detach()
    oldValue,receivedAt,remote=nil,nil,nil
    nextSend,lastData,lastSent,accepted,sequence=0,nil,-5,0,0
    pcall(function()Mod:SetSharedVariable("ZE_ClusterLocal","0");Mod:SetSharedVariable("ZE_ClusterGuest","")end)
end
return M
