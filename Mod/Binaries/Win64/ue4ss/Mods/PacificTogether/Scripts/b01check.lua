-- Explicit, one-shot integration check in the title world only. Never change the view, save or input.
local U,C,B,D,A,G=require("UEHelpers"),require("common"),require("b01"),require("b01control"),require("baystate"),require("baygear")
local X=require("b01mesh")
local valid=X.valid
local ctx,lease,state,age,reps,world,stage=nil,nil,nil,0,0,nil,"wait"
local function log(msg) C.log("PT|B01 CHECK %s",msg) end
local function dispose()
    if ctx and ctx.barrier then local a=C.resolve(ctx.barrier);if a then a:K2_DestroyActor() end;ctx.barrier=nil end
    if ctx and ctx.hudProbe then pcall(function() ctx.hudProbe:RemoveFromParent() end) end
    if ctx then pcall(B.cleanup,ctx,false) end
    if lease then
        local a=C.resolve(lease)
        if a then a:K2_DestroyActor() end
    end
    ctx=nil;lease=nil
end
local function current()
    local w=U.GetWorld()
    if not valid(w) then return end
    return U.GetGameplayStatics():GetCurrentLevelName(w,true):ToString(),w
end
-- Inspect the real spot components, and the two independent lens faces per side.
local function checkLights(t,lo1,lo2,hi1,hi2,report)
    for i,k in ipairs({"lamp1","lamp2","high1","high2"}) do
        local face=assert(t.lenses[k],k.." lens")
        local on=({lo1,lo2,hi1,hi2})[i]
        assert(face.c:IsMeshSectionVisible(face.slot)==on,k.." glass")
        local light=t.lights[k]
        if on or light then
            local c=assert(light,k).c
            assert(c:IsVisible()==on and (c.Intensity>0)==on,k.." visibility")
            if on and report then
                local p=c:K2_GetComponentLocation()
                local r=c:K2_GetComponentRotation()
                local x,y,z=p.X-ctx.offset[1],p.Y-ctx.offset[2],p.Z-18500
                local side=i%2==1 and -1 or 1
                local dist=(72+z)/math.tan(math.rad(-r.Pitch))
                local lateral=y+dist*math.sin(math.rad(r.Yaw))
                log(string.format("%s xyz=%.1f,%.1f,%.1f yaw=%.2f pitch=%.2f ground=%.1fm lateral=%.1fcm range=%.1fm cone=%.1f I=%.1f",
                    k,x,y,z,r.Yaw,r.Pitch,dist/100,lateral,c.AttenuationRadius/100,c.OuterConeAngle,c.Intensity))
                assert(x>428.7 and math.abs(y-side*(i<=2 and 101 or 78))<.2 and math.abs(z-71.5)<.2,k.." origin")
                assert(math.abs(dist-(i<=2 and 1820 or 5140))<30 and math.abs(lateral)<18,k.." aim")
                assert(c.AttenuationRadius>dist and not c.bUseInverseSquaredFalloff,k.." falloff")
            end
        end
    end
end
-- A small overhead capture, on a separate fixture belonging only to the
-- disposable menu actor. No player camera or viewport changes.
local function meter(t)
    local lib=StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    local fixture={actor=t.actor,parent=t.parent,parts={}}
    local floor=X.component(fixture,"ProceduralMeshComponent.ProceduralMeshComponent",X.vec(0,0,-72))
    local v,n,uv,color={},{},{},{}
    for i,p in ipairs({{1500,-500},{1500,500},{6100,500},{6100,-500}}) do
        v[i]=X.vec(p[1],p[2],0);n[i]=X.vec(0,0,1)
        uv[i]={X=.0625+p[2]*.00003,Y=.6875+(p[1]-3800)*.00001}
        color[i]=X.col(1,1,1)
    end
    floor:CreateMeshSection_LinearColor(0,v,{0,1,2,0,2,3},n,uv,{},{},{},color,{},false)
    floor:SetMaterial(0,assert(t.finishes[2]));floor:SetCastShadow(false);floor:SetVisibility(true,false)
    local cam=t.actor:AddComponentByClass(StaticFindObject("/Script/Engine.SceneCaptureComponent2D"),true,
        {Translation=X.vec(0,0,0),Scale3D=X.vec(1,1,1),Rotation={X=0,Y=0,Z=0,W=1}},false)
    assert(valid(cam),"meter camera")
    cam.bCaptureEveryFrame=false;cam.bCaptureOnMovement=false
    cam:K2_AttachToComponent(t.parent,FName("None"),2,2,2,false)
    local rt=lib:CreateRenderTarget2D(U.GetWorldContextObject(),64,64,6,X.col(0,0,0),false)
    assert(valid(rt),"meter target")
    cam.TextureTarget=rt;cam.CaptureSource=0
    return function(m)
        cam:K2_SetRelativeLocationAndRotation(X.vec(430+m*100,0,180),X.rot(0,-90),false,{},true)
        cam:CaptureScene()
        local px=lib:ReadRenderTargetRawPixel(U.GetWorldContextObject(),rt,32,32)
        return px.R*.213+px.G*.715+px.B*.072
    end
end
local function roadLightProof(t)
    local n=ctx.lightStep or 0
    if n==0 then
        local ok,read=pcall(meter,t)
        if ok then ctx.meter=read else log("meter unavailable "..tostring(read)) end
        assert(D.command(state,"lights",10000))
    else
        local low=n==2 or n==3 or n==4
        local high=n==3
        checkLights(t,low,low,high,high,high)
        if ctx.meter and n<=3 then
            local ok,a,b=pcall(function()return ctx.meter(18),ctx.meter(51) end)
            if ok then
                log(string.format("road meter %s 18m=%.6f 51m=%.6f",({"off","low","high"})[n],a,b))
            else log("meter read unavailable "..tostring(a));ctx.meter=nil end
        end
        if n==5 then
            local g=G.defaults()
            local test={lights=true,beam=true}
            local left=g[18]
            g[18]="-";B.lamps(t,test,{gear=g});checkLights(t,false,true,false,true)
            g[18]=left;g[19]="Light:h0";B.lamps(t,test,{gear=g});checkLights(t,true,false,true,false)
            B.lamps(t,state.b01,state);checkLights(t,false,false,false,false)
            log("headlights PASS off/low/high/low/off, 4 faces, aim and isolated failures")
            return true
        end
        assert(D.command(state,({"lights","beam","beam","lights"})[n],10000+n))
    end
    ctx.lightStep=n+1
end
-- Narrow posts beside the cab leave the truck silhouette AND old tip rays clear.
-- Only the middle of the open door can hit them. Never use the player's state.
local function drivingProof(w,t)
    local Impact,Parts=require("b01impact"),require("b01parts")
    local at=ctx.offset
    local block=w:SpawnActor(StaticFindObject("/Script/Engine.CameraActor"),X.vec(at[1],at[2],18500),X.rot())
    assert(valid(block),"strike fixture")
    ctx.barrier=assert(C.lease(block))
    local r=block:K2_GetRootComponent();r:SetMobility(2)
    local fixture={actor=block,parent=r,parts={}}
    for _,p in ipairs({{257,-169},{197,169}}) do
        local box=X.component(fixture,"Engine.BoxComponent",X.vec(p[1],p[2],135))
        box:SetBoxExtent(X.vec(5,5,55),false)
        box:SetCollisionObjectType(1);box:SetCollisionResponseToAllChannels(0)
        box:SetCollisionResponseToChannel(3,2);box:SetCollisionEnabled(1)
    end
    block:SetActorEnableCollision(true)
    local function trace(a,b)
        local h={}
        if U.GetKismetSystemLibrary():LineTraceSingle(U.GetWorldContextObject(),a,b,0,false,{t.actor},0,h,true,{},{},0) then return h.ImpactPoint end
    end
    for _,speed in ipairs({1200,-620}) do
        local a=A.fresh()
        a.gear=G.defaults();G.tune(a)
        a.x,a.y,a.z,a.v=at[1],at[2],18500,speed
        a.b01={drive=true,key=true,mode=1,power=0,travel={left=1,right=1}}
        local slot=speed>0 and 12 or 13
        local hp=Parts.raw(a.gear[slot])
        local contact
        local function blocked(s,yaw,travel,dest)
            assert(not Impact.sweep(s,dest,travel,trace,A.point),"line sweep touched fixture")
            contact=Impact.sweep(s,dest,travel,trace,A.point,t)
            return contact~=nil,contact
        end
        A.step(a,{turn=0,gas=0,ignition=true},.075,function()return 18500,0,0,0 end,blocked)
        assert(contact and contact.kind=="door" and contact.mounted==slot,"middle strike "..slot)
        local left=Parts.raw(a.gear[slot])
        assert(a.damaged and left<hp and a.v==0 and a.doorSound==slot,"door wear "..slot)
        for i=5,23 do if i~=slot then assert(a.gear[i]==G.defaults()[i],"collateral "..i) end end
        log(string.format("road hit slot=%d speed=%d time=%.3f hp=%.2f -> %.2f",slot,speed,contact.at,hp,left))
        local dest={x=at[1]+speed*.075,y=at[2],z=18500,yaw=0}
        a.x,a.y=at[1],at[2];a.b01.travel={left=0,right=0}
        assert(not Impact.sweep(a,dest,speed*.075,trace,A.point,t),"closed door hit")
    end
    block:SetActorEnableCollision(false);block:K2_DestroyActor();ctx.barrier=nil
    log("road door PASS left forward, right reverse, closed clearance, no collateral")
end
local function run()
    local name,w=current()
    if not ctx then
        reps=reps+1
        if name~="RB_MainMenu" or not valid(U.GetPlayerController()) then
            if reps%10==1 then log("waiting "..tostring(name)) end
            if reps>100 then log("expired");return end
            return 950
        end
        world=w:GetFullName()
        stage="input"
        local input=require("b01input")
        input.refresh()
        local function key(k)return (input.keys[k] or {}).normal or "-" end
        log("bindings use="..input.use.." C="..key("C").." Z="..key("Z").." X="..key("X").." U="..key("U").." axes="..input.throttle[1]..input.left[1]..input.brake[1]..input.right[1])
        assert(not input.scene(),"menu spawn allowed")
        local g={down=false}
        assert(not input.press(g,0,true,"left","enter","door"))
        assert(input.press(g,.1,false,"left","enter","door")=="enter")
        assert(not input.press(g,1,true,"left","enter","door"))
        assert(input.press(g,1.4,true,"left","enter","door")=="door")
        assert(not input.press(g,1.6,false,"left","enter","door"))
        log("tap/hold and title screen gate OK")
        stage="spawn"
        log("starting "..world)
        local a=w:SpawnActor(StaticFindObject("/Script/Engine.CameraActor"),X.vec(49000,49000,18500),X.rot())
        assert(valid(a),"test actor")
        lease=assert(C.lease(a))
        local root=a:K2_GetRootComponent();root:SetMobility(2)
        a:SetActorEnableCollision(false)
        state=A.fresh();state.gear=G.defaults();G.tune(state);state.map="RB_MainMenu";state.rpm=1700
        state.temp=73;state.v=1230;state.km=84.6;require("b01bank").load(state,"5,10,20,50");state.fuel=69;state.wheelAngle=.23
        local d=D.init(state);d.key=false;d.drive=false;d.running=false;d.mode=3;d.power=0
        d.field=true;d.lights=true;d.wipers=true;d.lamp=true
        ctx={inCab=true,lease=lease}
        stage="attach";B.attach(ctx,a,root,state);ctx.truck.muteDoors=true;ctx.truck.probe=true
        B.live(ctx,true)
        stage="collision"
        assert(#ctx.truck.solids==10,"incomplete hull")
        local c=ctx.truck.solids[1]
        log("attached solids="..#ctx.truck.solids.." pawn="..tostring(c:GetCollisionResponseToChannel(2)).." visibility="..tostring(c:GetCollisionResponseToChannel(3)).." enabled="..tostring(c:GetCollisionEnabled()))
        local ok,trace=pcall(function()
            local hit={}
            return U.GetKismetSystemLibrary():LineTraceSingleForObjects(U.GetWorldContextObject(),
                X.vec(48830,48700,18620),X.vec(48830,49300,18620),{1},false,{},0,hit,false,{},{},0)
        end)
        log("body dynamic trace="..tostring(trace))
        return 40
    end
    if name~="RB_MainMenu" or w:GetFullName()~=world then lease=nil;ctx=nil;log("world changed");return end
    assert(C.resolve(lease),"test actor gone")
    local t=ctx.truck;age=age+1;stage="mesh "..t.next
    state.spin=age*3;state.rpm=900+age*7
    local n=ctx.panelTick or 0
    if n==1 then state.b01.startToken=1 end
    if n==12 or n==46 then
        local d=state.b01
        d.startToken=nil
        d.key=n==12;d.drive=d.key;d.running=d.key
    end
    local ready=B.draw(ctx,state,state,os.clock(),false)
    if age==1 or age%50==0 then log("step "..age.." sections "..t.next.."/"..#t.queue) end
    if t.complete then
        stage="screens"
        assert(ready and valid(t.ui.screen) and valid(t.ui.odo),"screen binding")
        assert(valid(t.mesh.Speed_needle) and valid(t.mesh.Wheel_RR),"mesh objects")
        assert(not t.lightFail,"lamp setup")
        if not ctx.hudChecked then
            stage="HUD"
            local id="IA_Attach_Body_Door_Junk"
            local ok,info,bind,item=pcall(require("overlay").checkTruckCard,U.GetPlayerController(),
                {title="Кустарная дверь",hp=33,progress=.45,action="SwapEquipment",
                 part={slot=12,id=id,icon=require("b01icons")[id],value="33%",door="Сесть",use="E",verb="Снять",detail="Дверь"}})
            log("HUD ready="..tostring(ok).." native="..tostring(info).." bind="..tostring(bind).." icon="..tostring(item))
            assert(ok,"HUD init")
            stage="vehicle markers"
            local pc=U.GetPlayerController()
            local signals=require("b01signals")
            local probe=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):Create(pc,StaticFindObject("/Script/UMG.UserWidget"),pc)
            ctx.hudProbe=probe
            local tree=probe.WidgetTree
            local function widget(k,nm)
                return StaticConstructObject(StaticFindObject("/Script/UMG."..k),tree,FName(nm))
            end
            local canvas=widget("CanvasPanel","CompassTestCanvas")
            tree.RootWidget=canvas
            local function label(_,nm)return widget("TextBlock",nm) end
            local rows=signals.build(tree,canvas,pc,label,valid)
            assert(valid(rows.arrow) and valid(rows.carArrow) and valid(rows.wagon),"vehicle widgets")
            for i,q in ipairs({{100,0,270},{0,100,0},{-100,0,90},{0,-100,180}}) do
                local angle,m=signals.bearing({x=q[1],y=q[2],z=0},X.vec(0,0,0),0)
                assert(math.abs(angle-q[3])<.001 and m==1,"direction "..i)
                rows.arrow:SetRenderTransformAngle(angle)
                rows.carArrow:SetRenderTransformAngle((angle+180)%360)
            end
            local cls=require("ids").asset("/Game/UI/PlayerHUD/PlayerStatus/UMG_PlayerStatus_CarWarning.UMG_PlayerStatus_CarWarning_C")
            local pulse=StaticFindObject("/Game/UI/PlayerHUD/PlayerStatus/UMG_PlayerStatus_CarWarning.UMG_PlayerStatus_CarWarning_C:NudgeActive")
            log("compass truck and wagon arrows OK (270/0/90/180), stock pulse="..tostring(valid(cls) and valid(pulse)))
            local anchor=widget("CanvasPanel","EmptyCompassReference")
            local slot=canvas:AddChildToCanvas(anchor)
            slot:SetPosition({X=18,Y=121});slot:SetSize({X=324,Y=34})
            ctx.measure=anchor
            probe:AddToViewport(0);probe:SetVisibility(3)
            ctx.hudChecked=true
        end
        if not ctx.surfaceChecked then
            stage="wagon finish"
            for i=1,20 do assert(valid(t.finishes[i]),"surface "..i) end
            log("20 surfaces OK incl. 4 gauges, 4 needles and 6 lamps")
            ctx.surfaceChecked=true
        end
        stage="module monitor"
        local display=assert(t.ui.monitor,"no second screen")
        assert(valid(display.case) and valid(display.screen) and not display.offline and display.on,"monitor binding")
        if n==0 then
            stage="part focus"
            local H=require("b01outline")
            for _,q in ipairs({{12,"Door_L"},{17,"Bumper_R"},{11,"Roller_door"},{22,"Wheel_RL",-314},{42,"Battery_R_01"}}) do
                H.show(t,{slot=q[1],axle=q[3]})
                assert(t.outlined==t.mesh[q[2]],q[2])
                assert(t.outlined.bRenderCustomDepth and t.outlined.CustomDepthStencilValue==1,"depth readback")
            end
            H.clear(t)
            assert(not t.mesh.Door_L.bRenderCustomDepth and not t.mesh.Battery_R_01.bRenderCustomDepth,"clear outline")
            log("outline stencil 1 on door, bumper, shutter, rear wheel, battery and release OK")
            H.show(t,{slot=41})
            assert(t.neck and t.neck.bRenderInMainPass==false and t.neck.bRenderCustomDepth,"filler")
            H.show(t,{slot=24,pin={343,0,90}})
            assert(t.fitting.bRenderInMainPass==false and t.fitting.bRenderCustomDepth,"accessory")
            H.clear(t)
            local picked=require("b01pick").ray(t,{x=0,y=0,z=0,yaw=0,gear=state.gear},X.vec(-530,17,14),1,0,0)
            assert(picked==17,"mesh hit")
            log("rear bumper picked, hidden stencils OK, cap triangles="..(#t.capPoints//3))
            stage="part gauges"
            local hud=require("overlay")
            for _,i in ipairs({41,42,43,44,45}) do
                hud.checkTruckCard(U.GetPlayerController(),{title="Meter",part={meter=true,slot=i,level=i==41 and 77 or 2*state.cells[i-41],subtitle="Test",charging=i==43 and .65 or nil}})
            end
            local id="IA_Attach_Body_Door_Steel_Basic"
            local ico=require("b01icons")[id]
            local recipe=require("b01recipes")[id]
            local inspect={rows={},blueprint=recipe}
            for j=1,5 do inspect.rows[j]={label="Slot",icon=ico,name="Door",hp=j*20,selected=j==2} end
            hud.checkTruckCard(U.GetPlayerController(),{title="Door",hp=72,part={slot=12,id=id,icon=ico,inspect=inspect}})
            log("E-F and comparison HUD initialized")
            stage="component pointer"
            local Pointer=require("b01pointer")
            local center=Pointer.center
            ctx.startPoint=assert(center(t.mesh.Door_L),"door bounds")
            local hinge=t.mesh.Door_L:K2_GetComponentLocation()
            assert(math.abs(hinge.Z-ctx.startPoint.Z)>25,"door centre distinct from hinge")
            local a,b=center(t.mesh.TankCover_L_F),center(t.mesh.TankCover_L_R)
            local w,r=center(t.mesh.Wheel_ML),center(t.mesh.Wheel_RL)
            assert(math.abs(a.X-b.X)>45 and math.abs(w.X-r.X)>90,"separate leaf and wheel centres")
            assert(math.abs(center(t.mesh.Battery_R_04).X-center(t.mesh.Battery_R_01).X)>92,"individual battery centres")
            assert(center(t.neck) and center(t.fitting),"filler and fitting centres")
            local pc=U.GetPlayerController()
            local camera=pc.PlayerCameraManager
            local eye,rotation=camera:GetCameraLocation(),camera:GetCameraRotation()
            local yaw,pitch=math.rad(rotation.Yaw),math.rad(rotation.Pitch)
            local preview=X.vec(eye.X+300*math.cos(yaw)*math.cos(pitch)-36*math.sin(yaw),
                eye.Y+300*math.sin(yaw)*math.cos(pitch)+36*math.cos(yaw),eye.Z+300*math.sin(pitch))
            hud.checkTruckCard(pc,{title="Door",hp=72,sample=preview,part={slot=12,id=id,icon=ico}})
            hud.checkTruckCard(pc,{title="Port",sample=preview,part={slot=42,meter=true,level=25}})
            log("component bounds and projected dot readback OK on part and gauge")
            stage="stock references"
            local ids=require("ids")
            stage="stock scanner"
            do
                local scanner=require("b01scan")
                local now=os.clock()
                local point=X.vec(48574,49000,18619)
                local function active(i,p)
                    local req={key=i.."/cargo/0",point=p,path=G.path(state.gear[i])}
                    local card={key="scan",time=now,scan=req}
                    scanner.tick(t,{bayCard=card,bayHint=card.key},now)
                    local active=assert(t.scanActive,"target")
                    local actor=assert(C.resolve(active.actor))
                    local bounds=assert(C.resolve(active.box))
                    assert(actor:CanBeScanned() and ids.path(actor:GetLogData().Archetype)==req.path,"scanner item")
                    assert(bounds:GetCollisionEnabled()==1 and bounds:GetCollisionResponseToChannel(24)==2
                        and bounds:GetCollisionResponseToChannel(3)==0 and bounds:GetCollisionResponseToChannel(2)==0,"scanner query")
                    return actor,bounds
                end
                local actor,box=active(11,point)
                local function scan()
                    local hit={}
                    local found=U.GetKismetSystemLibrary():LineTraceSingle(U.GetWorldContextObject(),
                        X.vec(point.X-64,point.Y,point.Z),X.vec(point.X+40,point.Y,point.Z),4,false,{},0,hit,false,{},{},0)
                    return found and math.abs(hit.ImpactPoint.X-point.X+8)<.2
                end
                assert(scan(),"ScanTrace missed shutter")
                log("C shutter ScanTrace hit, CanBeScanned=true, "..ids.path(actor:GetLogData().Archetype))
                local again=active(11,point)
                assert(again:GetAddress()==actor:GetAddress(),"target changed while held")
                local wheel,bounds=active(20,X.vec(49323,48878,18486))
                assert(not scan() and box:GetCollisionEnabled()==0 and actor:GetAddress()~=wheel:GetAddress(),"old target still active")
                scanner.tick(t,{},now+.15)
                assert(bounds:GetCollisionEnabled()==0 and not t.scanActive,"scan lost")
                scanner.clear(t)
                log("C switched to wheel, old shutter and lost target disabled OK")
            end
            local can=ids.archetype("/Game/Gameplay/Inventory/Items/Tools/FuelCan/IA_Tool_Target_FuelCan")
            local pump=ids.archetype("/Game/Gameplay/CarGarage/Stations/GasPump/IA_Tool_Target_Garage_GasGarageHandle")
            local F=require("b01fuel")
            assert(can and pump and F.source(ids.path(can)) and F.source(ids.path(pump)).infinite,"fuel item sources")
            log("stock refuel sources OK")
            stage="cargo 12x12"
            local cargo=require("b01cargo")
            local owner,grid=cargo.attach(C.resolve(lease),ids)
            ctx.storage=assert(C.lease(owner))
            assert(ids.layout(grid,true)=="@","empty cargo")
            local ray=require("b01pick").ray(t,{x=0,y=0,z=0,yaw=0,gear=state.gear},X.vec(-590,66,119),1,0,0)
            assert(ray==11,"shutter target")
            hud.checkTruckCard(pc,{title="Грузовой отсек",hp=100,sample=preview,
                part={slot=11,id=id,icon=ico,hatch="cargo",door="Открыть",value="12 × 12",use="E"}})
            cargo.move(t,.35,true)
            log("science truck 12x12 empty storage, HUD and shutter pick OK")
            stage="individual batteries"
            local charger=require("b01charge")
            local root="/Game/Gameplay/Inventory/Items/Tools/BatteryCharger/"
            local kit=ids.archetype(root.."Consumable/IA_Tool_Target_BatteryCharger_Consumable")
            local plasma=ids.archetype(root.."IA_Tool_Target_BatteryCharger_Basic")
            assert(kit and plasma and charger.kind(ids.path(kit))=="kit" and charger.kind(ids.path(plasma))=="plasma","charger archetypes")
            for i,v in ipairs({1,2,4,10}) do assert(display.banks[i].level==v,"individual meter "..i) end
            assert(charger.apply(state,2,"kit",1)==30 and state.battery==57.5 and state.cells[1]==5,"targeted charge")
            log("bank 5/10/20/50, 4x HUD, both tool archetypes OK")
            stage="module monitor"
            local Parts=require("b01parts")
            local count=0
            for i=5,49 do
                if i~=31 then
                    assert(Parts.names[i] and (display.tiles[i] or display.rows[i]),"missing indicator "..i)
                    assert(display.life[i]==Parts.pct(state,i),"initial reading "..i)
                    count=count+1
                end
            end
            assert(count==44 and display.tris==82,"indicator count")
            log("modules 44 readings, physical case and world display OK")
            require("b01impact").apply(state,{kind="side",x=201,y=-119,z=99},1800)
        elseif n==10 then
            assert(display.life[12]<100 and display.life[13]==100 and display.focus==12,"left door")
            assert(display.banks[2].level==8 and display.banks[1].level==1 and display.banks[3].level==4 and display.banks[4].level==10,"bank refresh")
            log("recharged only #2, 5/40/20/50 OK")
            log("modules side test left="..display.life[12].." right="..display.life[13])
            require("b01impact").apply(state,{kind="side",x=40,y=138,z=4},2400)
        elseif n==36 then
            assert(display.life[44]<100 and display.life[42]==100 and display.life[43]==100 and display.life[45]==100,"battery 3")
            assert(display.life[41]==100 and display.life[14]==100,"opposite side")
            log("modules bank #3="..display.life[44].." opposite tank=100")
            state.fixed=nil;state.gear=G.defaults();G.tune(state)
        elseif n==62 then
            assert(display.life[44]==100 and display.life[12]==100,"monitor refresh")
            log("modules restored")
            if ctx.hudProbe then
                local ok,x,y,b=pcall(require("b01signals").bounds,ctx.measure,U.GetPlayerController())
                log("compass native row bounds="..tostring(ok).." x="..tostring(x).." y="..tostring(y).." end="..tostring(b))
                ctx.hudProbe:RemoveFromParent();ctx.hudProbe=nil;ctx.measure=nil
            end
            stage="cargo retention"
            local carrier=assert(C.resolve(ctx.storage),"lost cargo component")
            assert(require("ids").layout(carrier.Container,true)=="@","lost grid")
            assert(t.mesh.Roller_door.RelativeScale3D.Z>.99,"shutter close")
            log("cargo grid retained, shutter returned OK")
        end
        stage="illumination"
        local p=assert(t.instruments)
        assert(not t.panelFail and not p.single,"paired material setup")
        if n==0 or n==10 or n==36 or n==62 then
            local on=n==10 or n==36
            if n==10 then assert(p.glow>.16 and p.glow<.35,"cranking") else
                assert(p.glow==(on and 1 or 0),"dial brightness")
            end
            local count=0
            for id,rows in pairs(p.rows) do
                for _,r in ipairs(rows) do
                    local visible=r.c:IsMeshSectionVisible(r.slot)
                    local paper=r.c:IsMeshSectionVisible(r.slot+1)
                    assert(r.paired and visible~=paper and visible==(p.cache[id]>0),"material pair "..id)
                    if id==1 or id==11 then assert(visible==on,"gauge "..id) end
                    count=count+1
                end
            end
            assert(count==14,"surfaces "..count)
            if on then
                local tint=t.finishes[1]:K2_GetVectorParameterValue(FName("TintColorAndOpacity"))
                assert(math.abs(tint.R-1.84*p.cache[1]/64)<.02,"gauge tint")
                assert(t.lights.panel and t.lights.panel.level>0,"cabin glow")
            end
            if n==10 then for k=12,17 do assert(p.values[k]>0,"startup lamp "..k) end end
            if n==36 then
                assert(p.values[14]==1 and p.values[17]==1 and p.values[16]==0,"lamps after test")
                local a=t.audio
                assert(a and a.ready and a.player:IsPlaying() and not a.failed,"motor stream")
            end
            log(string.format("instruments %s pairs=%d glow=%.3f",({[0]="off",[10]="cranking",[36]="running",[62]="stopped"})[n],count,p.glow))
        end
        ctx.panelTick=n+1
        if n<62 then return 56 end
        stage="hinges"
        if not ctx.proofDone then
            local d=state.b01
            stage="sweep proof"
            if not ctx.proof then
                -- Do not let distant main-menu geometry substitute for a test obstacle.
                local function clear(x,y)
                    local hit={}
                    local found=U.GetKismetSystemLibrary():BoxTraceSingle(U.GetWorldContextObject(),
                        X.vec(x,y,18700),X.vec(x,y,18701),X.vec(460,296,300),X.rot(),0,false,{t.actor},0,hit,true,{},{},0)
                    if found then
                        local ok,what=pcall(function()
                            local a=hit.Actor:get()
                            return valid(a) and a:GetFullName() or "background"
                        end)
                        log("fixture overlap before placement at "..x.." "..y.." "..tostring(what))
                    end
                    return not found
                end
                for _,p in ipairs({{49000,49000},{-47000,48100},{-34500,-34100},{33200,-36000}}) do
                    if clear(p[1],p[2]) then ctx.offset=p;break end
                end
                local at=ctx.offset or {49000,49000};ctx.offset=at
                t.actor:K2_SetActorLocationAndRotation(X.vec(at[1],at[2],18500),X.rot(),false,{},true)
                ctx.startPoint=assert(require("b01pointer").center(t.mesh.Door_L))
                local block=w:SpawnActor(StaticFindObject("/Script/Engine.CameraActor"),X.vec(at[1],at[2],18500),X.rot())
                assert(valid(block),"proof actor")
                ctx.barrier=assert(C.lease(block))
                local r=block:K2_GetRootComponent();r:SetMobility(2)
                local fixture={actor=block,parent=r,parts={}}
                for _,p in ipairs({{167,-174,133},{368,0,213},{52,-174,-6},{-20,-174,-6},{22,185,-2},{-220,0,403}}) do
                    local box=X.component(fixture,"Engine.BoxComponent",X.vec(p[1],p[2],p[3]))
                    box:SetBoxExtent(X.vec(6,6,6),false)
                    box:SetCollisionObjectType(1);box:SetCollisionResponseToAllChannels(0)
                    box:SetCollisionResponseToChannel(3,2);box:SetCollisionEnabled(1)
                end
                block:SetActorEnableCollision(true)
                d.hood=true;d.left=true;d.fuelF=true;d.fuelR=true;d.battery=true;d.field=true;d.power=1
                ctx.proof=1;ctx.deadline=age+165
                return 32
            end
            assert(age<ctx.deadline,"blocked hinge timeout "..ctx.proof)
            assert(t.swing.ready and not t.swing.warned,"no sweep")
            if ctx.proof==1 then
                if d.jam.ring then ctx.ringBlocked=true end
                if not ctx.ringBlocked or not d.jam.left or not d.jam.hood or not d.jam.fuelF or not d.jam.fuelR or not d.jam.battery then
                    for _,k in ipairs({"left","hood","fuelF","fuelR","battery","ring"}) do
                        assert(d.travel[k]<.9999,"passed through obstacle "..k)
                    end
                    return 32
                end
                for _,k in ipairs({"left","hood","fuelF","fuelR","battery","ring"}) do
                    local c=t.swing.parts[k][1]
                    local p=c:K2_GetComponentLocation()
                    log(string.format("touch %s v=%.3f enabled=%s x=%.1f y=%.1f z=%.1f",k,d.travel[k],tostring(c:GetCollisionEnabled()),p.X-ctx.offset[1],p.Y-ctx.offset[2],p.Z-18500))
                end
                for _,k in ipairs({"left","hood","fuelF","fuelR","battery"}) do
                    local c=t.swing.parts[k][1]
                    assert(d.travel[k]>0 and d.travel[k]<1 and c:GetCollisionEnabled()==3,k.." jam")
                    local rot=c:K2_GetComponentRotation()
                    assert(math.abs(rot.Pitch)+math.abs(rot.Yaw)+math.abs(rot.Roll)>.15,k.." fixed body")
                end
                assert(not d.field and d.power==0 and t.swing.parts.ring[1]:GetCollisionEnabled()==3,"roof blocked")
                assert(not require("b01hatch").engineAccess(state),"engine through hood")
                log(string.format("sweep contact door=%.2f hood=%.2f fuel=%.2f/%.2f battery=%.2f ring=trip",d.travel.left,d.travel.hood,d.travel.fuelF,d.travel.fuelR,d.travel.battery))
                local block=assert(C.resolve(ctx.barrier))
                block:SetActorEnableCollision(false);block:K2_DestroyActor();ctx.barrier=nil
                ctx.proof=2
            elseif ctx.proof==2 then
                for _,k in ipairs({"left","hood","fuelF","fuelR","battery"}) do if d.travel[k]<1 then return 32 end end
                assert(require("b01hatch").engineAccess(state))
                d.left=false;d.hood=false;d.fuelF=false;d.fuelR=false;d.battery=false
                ctx.proof=3
            else
                for _,k in ipairs({"left","hood","fuelF","fuelR","battery","ring"}) do if d.travel[k]>0 then return 32 end end
                log("sweep PASS resumed after removal, closed all, solid coil")
                ctx.proofDone=true
            end
            return 32
        end
        if not ctx.sweep then
            assert(valid(t.mesh.Door_L) and valid(t.mesh.Door_R),"door models")
            stage="field hinge"
            local ring=t.mesh.LIM_Ring
            assert(valid(ring) and valid(t.mesh.LIM_Base),"roof components")
            local pitch=ring:K2_GetComponentRotation().Pitch
            local basePitch=t.mesh.LIM_Base:K2_GetComponentRotation().Pitch
            assert(math.abs(basePitch)<.2,"fixed base rotated")
            if math.abs(t.angles.LIM_Ring-state.b01.power)>.0001 then
                assert(age<800,"ring timeout")
                return 32
            end
            local expected=({0,-45,-90,-45,0})[(ctx.coilStep or 0)+1]
            assert(math.abs(pitch-expected)<.3,"roof pitch "..tostring(pitch))
            log(string.format("roof level %.2f pitch %.1f",state.b01.power,pitch))
            ctx.coilStep=(ctx.coilStep or 0)+1
            if ctx.coilStep<5 then
                state.b01.power=({.5,1,.5,0})[ctx.coilStep]
                return 32
            end
            state.b01.left=true;state.b01.right=true;ctx.sweep=1;ctx.since=age
            return 25
        end
        assert(age-ctx.since<120,"hinge timeout")
        local left=t.mesh.Door_L:K2_GetComponentRotation().Yaw
        local right=t.mesh.Door_R:K2_GetComponentRotation().Yaw
        if ctx.sweep==1 then
            if t.angles.Door_L<1 or t.angles.Door_R<1 then return 25 end
            assert(math.abs(left-61)<.25 and math.abs(right+61)<.25,"outward yaw")
            local after=assert(require("b01pointer").center(t.mesh.Door_L))
            local shift=math.sqrt((after.X-ctx.startPoint.X)^2+(after.Y-ctx.startPoint.Y)^2)
            assert(shift>28 and shift<140,"moving door anchor")
            log(string.format("doors open %.1f %.1f, marker centre moved %.1f cm",left,right,shift))
            stage="driving with doors open"
            drivingProof(w,t)
            state.b01.left=false;state.b01.right=false;ctx.sweep=2
            return 25
        end
        if t.angles.Door_L>0 or t.angles.Door_R>0 then return 25 end
        assert(math.abs(left)<.25 and math.abs(right)<.25,"doors shut")
        local wheel=t.mesh.Steering_wheel:K2_GetComponentLocation()
        assert(math.abs(wheel.Z-18500-125-D.columnLift)<.25,"column")
        local final=assert(require("b01pointer").center(t.mesh.Door_L))
        assert(math.abs(final.X-ctx.startPoint.X)<.3 and math.abs(final.Y-ctx.startPoint.Y)<.3,"restored door anchor")
        if not ctx.lightStep then log("doors shut, marker returned, steering height OK") end
        stage="headlights"
        if not roadLightProof(t) then return 160 end
        local v=t.mesh.Speed_needle:K2_GetComponentRotation()
        assert(math.abs(v.Roll)>5,"needle angle")
        log("PASS objects="..#t.parts.." groups="..#t.queue.." texture="..tostring(not not t.atlas).." speedRoll="..string.format("%.1f",v.Roll))
        dispose();log("removed");return
    end
    assert(age<560,"check timeout")
    return 32
end
local function probe()
    local good,delay=pcall(run)
    if not good then log("ERROR "..stage.." "..tostring(delay));pcall(dispose);return end
    if delay then ExecuteInGameThreadWithDelay(delay,probe) end
end
log("armed")
ExecuteInGameThreadWithDelay(6500,probe)
return true
