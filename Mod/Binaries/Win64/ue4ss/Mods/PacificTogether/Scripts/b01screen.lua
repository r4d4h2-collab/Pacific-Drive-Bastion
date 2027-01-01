local U,C,X,D=require("UEHelpers"),require("common"),require("b01mesh"),require("b01control")
local S={}
local Monitor,Parts=require('b01monitor'),require('b01parts')
local valid,vec,col=X.valid,X.vec,X.col
local dark,green,mint,gold,red,black=col(.002,.012,.009),col(.02,.13,.09),col(.45,1,.72),col(1,.59,.12),col(1,.17,.03),col(.001,.002,.001)
local odoColours={}
for i=0,16 do
    local glow=i/16
    odoColours[i]=col(.45*glow,glow,.72*glow)
end
local function plane(ctx,pc,pos,width,w,h,yaw)
    local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local widget=lib:Create(pc,StaticFindObject("/Script/UMG.UserWidget"),pc)
    assert(valid(widget) and valid(widget.WidgetTree))
    local tree=widget.WidgetTree
    local function make(cls)
        ctx.uid=(ctx.uid or 0)+1
        return StaticConstructObject(StaticFindObject("/Script/UMG."..cls),tree,FName("B01Dash"..ctx.uid))
    end
    local root=make("CanvasPanel");tree.RootWidget=root
    local function item(cls,x,y,a,b,parent)
        local o=make(cls)
        local slot=(parent or root):AddChildToCanvas(o)
        slot:SetPosition({X=x,Y=y});slot:SetSize({X=a,Y=b});o:SetVisibility(3)
        return o,slot
    end
    local function rect(x,y,a,b,c)
        local o=item("Border",x,y,a,b);o:SetBrushColor(c);return o
    end
    local function label(x,y,a,b,sz,c,str)
        local o=item("TextBlock",x,y,a,b)
        local f=o.Font;f.Size=sz
        if ctx.font then f.FontObject=ctx.font end
        o:SetFont(f);o:SetJustification(1)
        local last,colour
        local function set(v,tint)
            if last~=v then o:SetText(FText(v));last=v end
            if colour~=(tint or c) then colour=tint or c;o:SetColorAndOpacity({SpecifiedColor=colour,ColorUseRule=0}) end
        end
        set(str or "")
        return set
    end
    local function bind()
        root:SetVisibility(3);widget:SetVisibility(3)
        local c=X.component(ctx,"UMG.WidgetComponent",pos,X.rot(yaw or 180))
        c:SetRelativeScale3D(vec(width/w,width/w,width/w))
        c:SetWidgetSpace(0);c:SetDrawSize({X=w,Y=h});c:SetWidget(widget)
        c:SetCollisionEnabled(0)
        assert(valid(c:GetUserWidgetObject()),"B01 screen binding")
        pcall(function() c:SetWindowFocusable(false);c:SetRedrawTime(.085) end)
        c:SetVisibility(true,false)
        return c
    end
    return rect,label,item,bind
end
S.plane=plane
function S.build(ctx,pc)
    ctx.font=X.asset("/Game/UI/Fonts/Font_Headset_Default.Font_Headset_Default")
    local p={};ctx.ui=p
    local rect,label,item,bind=plane(ctx,pc,vec(228.66,1,137.6),39.16,800,600)
    rect(0,0,800,600,dark)
    local clip=item("CanvasPanel",0,0,800,409);clip:SetClipping(1)
    p.img,p.imgSlot=item("Image",0,0,800,409,clip);p.img:SetVisibility(1)
    -- Local heading-up plot when no live ARC map is being rendered.
    p.plot=item("CanvasPanel",0,0,800,409)
    local function mark(x,y,w,h,tint)
        local box,slot=item("Border",x,y,w,h,p.plot);box:SetBrushColor(tint);return box,slot
    end
    for i=-6,6 do mark(399+i*60,0,2,409,green) end
    for i=-3,3 do mark(0,203+i*60,800,2,green) end
    for i=0,35 do
        local v=i*math.pi/18
        mark(398+147*math.cos(v),202+147*math.sin(v),4,4,col(.035,.31,.22))
    end
    mark(389,188,22,32,mint);mark(392,182,16,6,mint);mark(396,175,8,7,mint)
    mark(392,202,16,6,dark)
    p.dot,p.blip=mark(0,0,21,21,gold)
    p.plot:SetVisibility(1)
    p.title=label(10,18,780,58,33,gold)
    p.drive=label(8,97,784,72,41,mint)
    p.engine=label(10,191,780,59,32,mint)
    p.fluids=label(10,265,780,60,30,mint)
    p.temps=label(10,339,780,58,28,mint)
    rect(0,412,800,3,green)
    p.diagnostic=label(5,423,790,52,26,mint)
    p.read=label(6,481,788,51,25,mint)
    p.bars={}
    for i=1,16 do p.bars[i]=rect(13+13*(i-1),547,10,31,green) end
    p.field=label(225,535,564,62,31,mint)
    p.screen=bind()
    rect,label,item,bind=plane(ctx,pc,vec(234.35,-54,121.67),13.3,480,100)
    rect(0,0,480,100,black)
    p.odometer=label(5,2,470,96,60,mint);p.odo=bind()
    local ok,err=pcall(function()
        local m=Monitor
        local a,b,_,build=plane(ctx,pc,vec(m.x,m.y,m.z),m.width,800,620,180+m.yaw)
        local view=m.layout(a,b)
        view.case,view.tris=m.housing(ctx,X)
        view.screen=build();p.monitor=view
    end)
    if not ok then C.log("PT|B01 status build %s",tostring(err)) end
    if not ctx.atlas then
        p.fallback={}
        local function mark(x,y,w,h,size,txt)
            local set=label(x,y,w,h,size,gold,txt)
            p.fallback[#p.fallback+1]=function(tint)set(txt,tint)end
        end
        -- Instrument graduations stay readable even if runtime PNG decoding is unavailable.
        for i,k in ipairs({{-63.15,131.76,15.46,160,"КМ/Ч"},{-44.85,131.76,15.46,80,"×100"},
           {-76.37,126.42,8.2,100,"БАК"},{-31.63,126.42,8.2,130,"°C"}}) do
            rect,label,item,bind=plane(ctx,pc,vec(233.61,k[1],k[2]),k[3],420,420)
            rect(0,0,420,420,black)
            local n=i>2 and 2 or 8
            for j=0,n do
                local angle=math.rad(i>2 and (210+120*j/n) or (142+256*j/n))
                mark(166+158*math.cos(angle),184+158*math.sin(angle),88,54,24,
                    tostring(i==4 and (20+55*j) or math.floor(j*k[4]/n)))
            end
            mark(90,238,240,64,28,k[5]);bind()
        end
        rect,label,item,bind=plane(ctx,pc,vec(219.19,1,107.54),10,300,224)
        rect(0,0,300,224,gold);label(2,54,296,105,58,black,"ПОЛЕ");bind()
    end
end
local function release(p)
    local c=p.source and C.resolve(p.source)
    if c and p.oldTick~=nil and c["Widget Tick Mode"]==2 and c["Frame Interval"]==3 then
        c["Widget Tick Mode"],c["Frame Interval"]=p.oldTick,p.oldInterval
    end
    p.source,p.oldTick,p.rt,p.nextMap=nil,nil,nil,nil
end
function S.release(ctx)
    if ctx and ctx.ui then pcall(release,ctx.ui) end
end
local function mirror(p,t)
    if t<(p.nextMap or 0) then return p.rt~=nil end
    p.nextMap=t+.5
    local c=p.source and C.resolve(p.source)
    if not c then
        p.rt=nil
        local world=U.GetWorld():GetFullName()
        for _,s in ipairs(FindAllOf("BP_Carpart_Internal_GobblerScreen_C") or {}) do
            if valid(s) and s:GetWorld():GetFullName()==world and valid(s.BP_InteractCameraComponent) then
                c=s.BP_InteractCameraComponent
                p.source=C.lease(c)
                p.oldTick,p.oldInterval=c["Widget Tick Mode"],c["Frame Interval"]
                c["Widget Tick Mode"],c["Frame Interval"]=2,3
                break
            end
        end
    end
    if not c then return false end
    local rt=c:GetWidgetRenderTarget()
    if not valid(rt) or rt.SizeX<=0 or rt.SizeY<=0 then p.rt=nil;return false end
    local sc=FindFirstOf("UMG_GobblerScreen_C")
    local ms=valid(sc) and valid(sc.Minimap) and sc.Minimap.InitialMapSize
    if p.garage and (not ms or ms.X<=0 or ms.Y<=0) then return false end
    local x=ms and ms.X>0 and ms.X or rt.SizeX
    local y=ms and ms.Y>0 and ms.Y or rt.SizeY
    local scale=math.min(800/x,409/y)
    local id=rt:GetAddress().."/"..x.."/"..y
    if p.rt~=id then
        p.img:SetBrushResourceObject(rt)
        p.imgSlot:SetPosition({X=(800-x*scale)/2,Y=(409-y*scale)/2})
        p.imgSlot:SetSize({X=scale*rt.SizeX,Y=scale*rt.SizeY})
        p.rt=id
    end
    return true
end
local function locator(p,a)
    local car=require("car").theCar(true)
    if not valid(car) then return end
    local q=car:K2_GetActorLocation()
    local h=math.rad(a.yaw)
    local x,y=(q.X-a.x)/100,(q.Y-a.y)/100
    local dist=math.sqrt(x*x+y*y)
    local scale=math.min(12,178/math.max(.01,dist))
    local along=x*math.cos(h)+y*math.sin(h)
    local side=y*math.cos(h)-x*math.sin(h)
    p.blip:SetPosition({X=390+side*scale,Y=194-along*scale})
    return string.format("УНИВЕРСАЛ   %.0f М",dist),scale<12
end
function S.update(ctx,a,d,t,localDriver,truck)
    local p=ctx.ui
    if not p or t<(p.next or 0) then return end
    p.next=t+.12
    local parts=truck or a
    local supply=a.battery>0 and Parts.power(parts)
    local power=supply and not (a.tripped or a.trip==1)
    if p.monitor and not p.monitor.offline then
        local ok,err=pcall(Monitor.update,p.monitor,parts,d,t,supply)
        if not ok then p.monitor.offline=true;C.log("PT|B01 status update %s",tostring(err)) end
    end
    local glow=ctx.instruments and ctx.instruments.glow or 0
    local brightness=math.floor(glow*16+.5)
    p.odometer(brightness>0 and string.format("%06d.%d",math.floor(a.km)%1000000,math.floor(a.km*10)%10) or "",odoColours[brightness])
    if p.fallback and p.brightness~=brightness then
        p.brightness=brightness
        local tone=math.max(.11,glow)
        local tint=col(tone,.59*tone,.12*tone)
        for _,set in ipairs(p.fallback) do set(tint) end
    end
    if power~=p.on then p.on=power;p.screen:SetVisibility(power,false) end
    p.garage=(a.map or ""):find("Garage",1,true)~=nil
    local service=localDriver and ctx.page==true
    local use=power and localDriver and not service
    local ok,map=false,false
    if use then ok,map=pcall(mirror,p,t)
    elseif p.source then pcall(release,p) end
    if not power then return end
    local show=ok and map or false
    if p.visible~=show then p.visible=show;p.img:SetVisibility(show and 3 or 1) end
    local plot=not service and not show
    if p.plotted~=plot then p.plotted=plot;p.plot:SetVisibility(plot and 3 or 1) end
    if service then
        p.title("Б-01    •    ДИАГНОСТИКА")
        p.drive(string.format("%s    %d КМ/Ч    %d ОБ/МИН",D.gear(a),math.floor(math.abs(a.v or 0)*.036+.5),math.floor(a.rpm or 0)))
        local engine=Parts.pct(parts,5)
        p.engine(string.format("МОТОР %s    НАДДУВ %d%%",engine>=0 and engine.."%" or "-",math.floor((a.boost or 0)*100)))
        p.fluids(string.format("БАК %d%%    АНТИФРИЗ %d%%",math.ceil(a.fuel),math.ceil(a.fluid or 100)))
        p.temps(string.format("МОТОР %d°C   ВПУСК %d°C   АКБ %d/200",math.floor(a.temp or 22),math.floor(a.air or 22),math.ceil(a.battery*2)))
        local warn=D.warn(a,parts)
        p.diagnostic(warn~="" and warn or "СИСТЕМЫ В НОРМЕ",warn~="" and red or mint)
        p.read(string.format("%d Л.С.    %.3f %s/С",math.floor(a.shaftHp or 0),a.motorFlow or 0,a.batteryDrive and "ЕД" or "Л"))
    else
        local found,range,far=pcall(locator,p,a)
        p.dot:SetVisibility(plot and found and range and 3 or 1)
        p.title("");p.drive("");p.engine("");p.fluids("");p.temps("")
        p.diagnostic(show and "АРК   /   КАРТА УНИВЕРСАЛА" or
            (p.garage and "ГАРАЖ   /   БЛИЖНИЙ ОБЗОР" or "АРК   /   БЛИЖНИЙ ОБЗОР"))
        p.read(found and range and (range..(show and "" or far and "   •   ЗА ШКАЛОЙ" or "   •   СЕТКА 5 М"))
            or (show and "СВЯЗЬ УСТАНОВЛЕНА" or "Б-01   •   ПОИСК СИГНАЛА"),gold)
    end
    local n=math.ceil(a.battery*.16)
    if n~=p.charge then
        for i,b in ipairs(p.bars) do b:SetBrushColor(i>n and green or n<=2 and red or mint) end
        p.charge=n
    end
    local mode=d.field and (d.power<1 and "ПУСК" or d.pushing and "СДВИГ" or "ПОЛЕ") or "ВЫКЛ"
    p.field(string.format("%s   %d М   %s",mode,D.radii[d.mode],D.timer(a)),d.field and gold or mint)
end
return S
