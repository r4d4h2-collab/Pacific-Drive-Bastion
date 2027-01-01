-- Station 07. All scene objects belong to the garage world. The one guardrail opening is local to this world.
local C,U,N,I,X,L=require("common"),require("UEHelpers"),require("net"),require("b01input"),require("b01mesh"),require("postlogic")
local V,R,ok=X.vec,X.rot,X.valid
local Shop,Room=require('postshop'),require('postroom')
local M={logic=L,shop=Shop}
local dir="ue4ss/Mods/PacificTogether/Scripts/"
local binary,ctx,guest,guestStage,fail
-- RB_Garage has a second set of trees in instanced foliage. Sink only individual
-- trunks/shrubs whose bases are in the turnout. Do not remove/reorder any indices.
local settling=EInternalObjectFlags.PendingKill | (EInternalObjectFlags.AsyncLoading or 0) | (EInternalObjectFlags.Unreachable or 0)
local function live(o)return ok(o) and not o:HasAnyInternalFlags(settling) end
local plants={
    [2]="SM_Shrub_01_medium",[22]="SM_Oak_Medium_01",[23]="SM_Oak_Small_01",
    [25]="SM_Pine_Young_01",[29]="SM_Pine_Tall_01",[31]="SM_Pine_Tall_02_Dead",
    [4]="SM_Pine_Sappling_Dead",[6]="SM_Pine_Sappling_02"
}
local moved
local function garageWorld()
    return U.GetWorld():GetFullName():match("^World (.+%.RB_Garage)$")
end
local function lift(c,i,xf,z)
    local p,s,r=xf.Translation,xf.Scale3D,xf.Rotation
    return c:UpdateInstanceTransform(i,{Translation=V(p.X,p.Y,z),Scale3D=V(s.X,s.Y,s.Z),
        Rotation={X=r.X,Y=r.Y,Z=r.Z,W=r.W}},true,true,true)
end
local function restoreTree(entry)
    local c=C.resolve(entry.lease)
    if not c then return end
    local xf={}
    if c:GetInstanceTransform(entry.i,xf,true) then
        local p=xf.Translation
        if math.abs(p.X-entry.x)<1 and math.abs(p.Y-entry.y)<1 and math.abs(p.Z-entry.z+6000)<1 then
            lift(c,entry.i,xf,entry.z)
        end
    end
end
local function restoreTrees(travel)
    if moved and not travel then for _,e in ipairs(moved) do pcall(restoreTree,e) end end
    moved=nil
end
local function clearTrees()
    local world=garageWorld()
    if moved or not world then return end
    moved={}
    local prefix=world..":PersistentLevel.InstancedFoliageActor_0.FoliageInstancedStaticMeshComponent_"
    local function scan(c)
        local lease=assert(C.lease(c))
        local ids={}
        for _,id in ipairs(c:GetInstancesOverlappingSphere(V(490,4860,80),1710,true)) do ids[#ids+1]=id:get() end
        for _,i in ipairs(ids) do
            local xf={}
            if c:GetInstanceTransform(i,xf,true) then
                local p=xf.Translation
                local deck=p.X> -805 and p.X<1020 and p.Y>3800 and p.Y<5780
                local apron=p.X>=1020 and p.X<1850 and p.Y>4630 and p.Y<5580
                if (deck or apron) and p.Z> -75 and p.Z<200 then
                    local e={lease=lease,i=i,x=p.X,y=p.Y,z=p.Z}
                    if lift(c,i,xf,e.z-6000) then moved[#moved+1]=e end
                end
            end
        end
    end
    for id,name in pairs(plants) do
        local c=StaticFindObject(prefix..id)
        if live(c) and live(c.StaticMesh) and c.StaticMesh:GetFullName():match("%."..name.."$") then
            scan(c)
        end
    end
    C.log("PT|post07 cleared %d local plants",#moved)
end
function M.locate(trace)
    local good,why=pcall(clearTrees)
    if not good then restoreTrees(false);C.log("PT|post07 yard plants: %s",tostring(why)) end
    local site=L.locate(trace)
    if not site then restoreTrees(false) end
    return site
end
-- The near-side rail in RB_Garage spans the mouth of this turnout.
-- Match world, component type, mesh and spline pivot. Keep the pavement and far rail.
local opening
local function restoreRail(travel)
    local saved=opening
    opening=nil
    if not saved or travel then return end
    local c=C.resolve(saved.lease)
    if c then
        c:SetVisibility(saved.visible,false)
        c:SetCollisionEnabled(saved.collision)
    end
end
local function openRail()
    local world=garageWorld()
    if not world or opening then return end
    local prefix=world..":PersistentLevel.RoadSplineActor2"
    local function match(c)
        if not live(c) then return false end
        local path=c:GetFullName():match("^SplineMeshComponent (.+)$")
        if not path or path:sub(1,#prefix)~=prefix then return false end
        local mesh=c.StaticMesh
        if not live(mesh) or not mesh:GetFullName():match("%.SM_GuardRail_05$") then return false end
        local p=c:K2_GetComponentLocation()
        if math.abs(p.X-2555)>4 or math.abs(p.Y-4711)>4 or math.abs(p.Z+4)>4 then return false end
        opening={lease=assert(C.lease(c)),visible=c:IsVisible(),collision=c:GetCollisionEnabled()}
        c:SetCollisionEnabled(0)
        c:SetVisibility(false,false)
        return true
    end
    if match(StaticFindObject(prefix.."_1.SplineMesh_0_4_136")) then return end
    for _,c in ipairs(FindAllOf("SplineMeshComponent") or {}) do
        if match(c) then return end
    end
    C.log("PT|post07 driveway rail not matched")
end
function M.clear(travel)
    local ov=package.loaded.overlay
    if ov then ov.postCard=nil end
    restoreTrees(travel)
    pcall(restoreRail,travel)
    local old=ctx
    ctx,guest,guestStage,fail=nil,nil,nil,nil
    if not travel and old then
        pcall(Room.close,old)
        local o=C.resolve(old.lease)
        if o then pcall(function()o:K2_DestroyActor()end) end
    end
end
local function material(c)
    if ctx.texture then return ctx.texture end
    local lib=StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    local t=lib:ImportFileAsTexture2D(U.GetWorldContextObject(),dir.."Post07.png")
    assert(ok(t),"Post07.png")
    local base=assert(X.asset("/Game/Env/OutofDate/OldGasStation/Story/MI_GasStation_01_SheetDoc_01.MI_GasStation_01_SheetDoc_01"))
    local m=c:CreateDynamicMaterialInstance(0,base,FName("Post07Surface"))
    assert(ok(m))
    m:SetTextureParameterValue(FName("Diffuse 1"),t)
    m:SetScalarParameterValue(FName("MRO 1 Roughenss"),.72)
    m:SetScalarParameterValue(FName("MRO 1 Spec"),.29)
    ctx.texture=m;ctx.atlas=t
    return m
end
local function mesh()
    local c=X.component(ctx,"ProceduralMeshComponent.ProceduralMeshComponent",V(0,0,0))
    c:SetCastShadow(true)
    return c
end
local function section()
    local lo,hi,kind,n,m,p=string.unpack("<BBBI2I2",binary,ctx.next)
    assert(lo<=hi and hi<=3 and kind<=1 and n<=2700 and m<=2700 and m%3==0)
    local points,normal,tex,tint,idx={},{},{},{},{}
    for k=1,n do
        local x,y,z,nx,ny,nz,u,v,r,g,b
        x,y,z,nx,ny,nz,u,v,r,g,b,p=string.unpack("<fffi1i1i1I2I2BBB",binary,p)
        -- Mount the old floating notice board above the metal service desk.
        if x>118 and x<129 and y> -475 and y< -252 and z>180 and z<335 then
            x,y,z=117-(y+364)*.77,-748+(x-123),269+(z-257.1)*.63
            nx,ny=-ny,nx
        end
        points[k]=V(x,y,z);normal[k]=V(nx/127,ny/127,nz/127)
        tex[k]={X=u/65535,Y=v/65535};tint[k]=X.col((r/255)^2.2,(g/255)^2.2,(b/255)^2.2)
    end
    for k=1,m do idx[k],p=string.unpack("<I2",binary,p) end
    local key=lo*10+hi
    local band=ctx.bands[key]
    if not band then
        band={c=mesh(),lo=lo,hi=hi,i=0};ctx.bands[key]=band
    end
    local c=band.c
    c:CreateMeshSection_LinearColor(band.i,points,idx,normal,tex,{},{},{},tint,{},false)
    local mat=ctx.color
    if kind==1 then
        if not ctx.tile then
            local good,val=pcall(material,c)
            ctx.tile=good and val or ctx.color
            if not good then C.log("PT|post07 texture %s",tostring(val)) end
        end
        mat=ctx.tile
    end
    c:SetMaterial(band.i,mat)
    band.i=band.i+1;ctx.next=p
end
local function box(x,y,z,w,d,h,pitch)
    local c=X.component(ctx,"Engine.BoxComponent",V(x,y,z),R(0,pitch or 0,0))
    c:SetBoxExtent(V(w/2,d/2,h/2),false)
    c:SetCollisionObjectType(1)
    c:SetCollisionResponseToAllChannels(0)
    for _,id in ipairs({0,2,3,5,6}) do c:SetCollisionResponseToChannel(id,2) end
    c:SetCollisionEnabled(3)
    return c
end
-- Match the existing RB_Garage road in place. The scene owns only the components.
local function fitting(object,point,angle,scale,shadow)
    local c=X.component(ctx,"Engine.StaticMeshComponent",point,angle)
    assert(ok(object) and c:SetStaticMesh(object)~=false,"road fitting unavailable")
    c:SetCollisionEnabled(0)
    c:SetGenerateOverlapEvents(false)
    c:SetRelativeScale3D(scale)
    c:SetCastShadow(shadow)
    c:SetVisibility(true,false)
    return c
end
local function roadPart(path)
    local n=path:match("([^/]+)$")
    return assert(X.asset("/Game/Env/"..path.."."..n),n)
end
local function dimensions(site)
    -- Shoulder probe at X=1780. Slip the end under the near edge of the bend.
    local start=732.5
    local stop=site.length+64.5+300-.24*(site.y-5080)
    local drop=site.endz-site.z-4
    local a=math.atan(drop,stop-start)
    return start,stop,drop,a
end
local function decorate(start,stop,drop,a)
    local span=(stop-start)/math.cos(a)
    local slope=math.deg(a)
    local function onRoad(d,y,h)
        return V(start+d*math.cos(a)-h*math.sin(a),260+y,d*math.sin(a)+h*math.cos(a))
    end
    -- The crown is 30.75 cm above the source pivot. Flatten the crossfall to
    -- keep the six wheel contact points within 1 cm of the solid ramp.
    local function lane()
        local asset=roadPart("Road/SM_Road_Double_01")
        local c=fitting(asset,onRoad(-2,0,.7-30.75*.19),R(0,slope),V((span+2)/1000,.8,.19),false)
        ctx.lane=c
    end
    local good,why=pcall(lane)
    if not good then C.log("PT|post07 road fallback %s",tostring(why)) end
    -- Short weathered rails stop before the truck needs to swing out onto the road.
    local function rails()
        local prefix="Generic/Infrastructure/Railing/SM_GuardRail_"
        local main=roadPart(prefix.."01")
        local head,tail=roadPart(prefix.."Start_01"),roadPart(prefix.."End_01")
        local from,to=78,span-495
        local scale=(to-from)/1600
        if scale<.23 then return end
        ctx.rails={}
        for _,sign in ipairs({-1,1}) do
            local r=R(-sign*90,0,-sign*slope)
            local side=sign*382
            local mid=(from+to)/2
            local function segment(asset,d,k)
                return fitting(asset,onRoad(d,side,-3),r,V(.84,k,.88),true)
            end
            local body=segment(main,mid-sign*11*scale,scale)
            ctx.rails[#ctx.rails+1]=body
            local p=onRoad(mid,sign*400,40)
            box(p.X,p.Y,p.Z,to-from+28,44,90,slope)
            segment(head,mid-sign*((to-from)/2+811*.69),.69)
            segment(tail,mid+sign*(to-from)/2,.69)
        end
    end
    local fitted,err=pcall(rails)
    if not fitted then C.log("PT|post07 rails unavailable %s",tostring(err)) end
end
local function route(site)
    local start,stop,drop,a=dimensions(site)
    local length=stop-start
    decorate(start,stop,drop,a)
    -- Close the embankment with the station's weathered concrete. No coplanar
    -- black backing, duplicate triangles or shadow-casting slabs under the paint.
    local c=mesh()
    c:SetCastShadow(false)
    local pts,nm,uv,colors,idx={},{},{},{},{}
    local function quad(p,q,r,s,n,tx,ty,tint)
        local k=#pts
        for i,v in ipairs({p,q,r,s}) do
            pts[k+i]=v;nm[k+i]=n
            uv[k+i]={X=(tx+((i==2 or i==3) and 327 or 3))/2048,Y=(ty+(i>2 and 281 or 3))/2048}
            colors[k+i]=tint
        end
        for _,j in ipairs({0,2,1,0,3,2}) do idx[#idx+1]=k+j end
    end
    local function skirt(x,y,h,u,v,k)
        local d=math.sqrt((u-x)^2+(v-y)^2)
        local normal=V((v-y)/d,(x-u)/d,0)
        local count=math.ceil(d/320)
        local function point(j,low)
            local t=j/count
            return V(x+(u-x)*t,y+(v-y)*t,low and -180 or h+(k-h)*t)
        end
        for j=0,count-1 do
            quad(point(j+1,false),point(j,false),point(j,true),point(j+1,true),normal,1356,1452,X.col(.19,.21,.21))
        end
    end
    skirt(-734,-896,-3,732,-896,-3)
    skirt(732,-896,-3,732,776,-3)
    skirt(732,776,-3,-734,776,-3)
    skirt(-734,776,-3,-734,-896,-3)
    skirt(start,-105,-2,stop,-105,drop-2)
    skirt(stop,625,drop-2,start,625,-2)
    if not ctx.lane then
        local function vertex(s,y,h)return V(start+s*length,260+y,s*drop+h)end
        local function band(u,v,y,w,h,tx,ty,color)
            quad(vertex(u,y-w,h),vertex(v,y-w,h),vertex(v,y+w,h),vertex(u,y+w,h),
                V(-math.sin(a),0,math.cos(a)),tx,ty,color)
        end
        for i=0,3 do
            for j=-1,1 do
                band(i/4,(i+1)/4,j*244,122,.35,1018,1452,X.col(.16,.18,.19))
            end
            for _,side in ipairs({-1,1}) do
                band(i/4,(i+1)/4,side*12,4,1,1694,1160,X.col(.61,.39,.075))
                band(i/4,(i+1)/4,side*341,4.5,1,680,1160,X.col(.71,.7,.56))
            end
        end
    end
    c:CreateMeshSection_LinearColor(0,pts,idx,nm,uv,{},{},{},colors,{},false)
    if not ctx.tile then
        local good,m=pcall(material,c)
        if good then ctx.tile=m end
    end
    c:SetMaterial(0,ctx.tile or ctx.color);c:SetVisibility(true,false)
    box((start+stop)/2+math.sin(a)*9,260,drop/2-math.cos(a)*9,length/math.cos(a)+2,733,18,math.deg(a))
    box(-1,-60,-90,1468,1674,180)
    for _,y in ipairs({640,-120}) do
        for _,x in ipairs({400,-105,-610}) do box(x,y,263,38,38,525) end
        box(y==640 and -251 or -107,y,254,y==640 and 732 or 998,15,495)
    end
    box(-623,260,249,15,789,498)
    box(-105,260,536,1047,765,31)
    box(32,-480,46,822,596,92)
    box(-378,-477,243,21,602,319)
    box(-38,-768,241,679,20,302)
    box(-38,-184,242,680,20,302)
    box(300,-378,220,20,389,254)
    box(510,-350,64,92,336,128)
    for i=0,4 do box(459+i*32.2,-665,(77.6-i*15.2)/2,32.2,189,77.6-i*15.2) end
    ctx.door=box(313,-667,209,12,105,227)
end
local function update(stage)
    ctx.hidden=stage<0;stage=math.max(stage,0)
    if stage==ctx.stage then return end
    for _,band in pairs(ctx.bands) do band.c:SetVisibility(stage>=band.lo and stage<=band.hi,false) end
    ctx.door:SetCollisionEnabled(stage==0 and 3 or 0)
    if stage==3 and ctx.stage and ctx.stage<3 then ctx.sound("sfx_station_upgrade_install_spot","build") end
    ctx.stage=stage
    local level=stage==3 and 870 or 0
    for i,y in ipairs({559,-37,-358}) do
        X.light(ctx,'post'..i,V(i==3 and 190 or 473,y,i==3 and 296 or 498),R(),i==3 and 308 or 644,X.col(1,.73,.407),level)
    end
end
local function run(site,stage,s)
    if ctx and not C.resolve(ctx.lease) then ctx=nil end
    if not ctx then
        if not binary then
            local f=assert(io.open(dir.."post07.bin","rb"));binary=f:read("*a");f:close()
            assert(#binary==3528502 and binary:sub(1,6)=="POST01","Post07 data mismatch")
        end
        local actor=U.GetWorld():SpawnActor(StaticFindObject("/Script/Engine.CameraActor"),V(site.x-64.5,site.y-260,site.z),R(site.yaw))
        assert(ok(actor))
        ctx={lease=C.lease(actor),actor=actor,site=site,parts={},next=7,bands={}}
        ctx.parent=actor:K2_GetRootComponent();ctx.parent:SetMobility(2)
        ctx.color=assert(X.asset("/Game/Env/SharedMI/MI_VertexColor.MI_VertexColor"))
        Room.init(ctx)
        route(site);actor:SetActorEnableCollision(true)
        local clean,why=pcall(clearTrees)
        if not clean then C.log("PT|post07 guest plants: %s",tostring(why)) end
        local opened,err=pcall(openRail)
        if not opened then pcall(restoreRail,false);C.log("PT|post07 rail: %s",tostring(err)) end
        C.log("PT|post07 yard=%d %d %d road-end=%d",site.x,site.y,site.z,site.endz)
    end
    ctx.site=site
    if ctx.next<=#binary then section();return end
    update(stage)
    if not ctx.shopError then
        local success,msg=pcall(Room.run,ctx,s,box,fitting)
        if not success then ctx.shopError=true;C.log("PT|post07 workshop %s",tostring(msg)) end
    end
end
function M.pump(site,stage,s)
    if fail or not site or stage==nil then return end
    local good,why=pcall(run,site,stage,s)
    if not good then
        C.log("PT|post07 disabled on this map: %s",tostring(why))
        M.clear(false);fail=true
    end
end
N.on("g.post07",function(_,msg)
    if C.netMode()~="client" or N.lifecycle()~="active" then return end
    local p,s=L.parse(msg,N.worldToken())
    if p and (not guest or (p.rev>guest.rev and s>=guestStage)) then guest,guestStage=p,s end
end)
function M.client(s)
    if guest then M.pump(guest,guestStage,s) end
end
function M.hint(pc,t,busy,send,s)
    if not ctx or not ctx.stage then return end
    local text,card=Shop.hint(ctx,pc,t,busy,send,s)
    if card then card.key=text end
    if ctx.room and (card or ctx.room.mark) then
        local good,why=pcall(Room.focus,ctx,card,t)
        if not good and not ctx.focusWarn then
            ctx.focusWarn=true;C.log("PT|post07 focus %s",tostring(why))
        end
    end
    return text
end
-- Optional offscreen assembly check. Only armed by the installer's explicit test flag.
function M.check()
    local frame,waiting=0,0
    local site={x=41300,y=5090,z=18600,endz=18532,length=1530,yaw=0,probe=true}
    local sample={v=0,fuel=47,battery=50,cells={10,24,16,50},fixed={[44]=0}}
    L.park(site,sample)
    local function panelProof()
        local r=assert(ctx.room)
        local ptr,ids=require("b01pointer"),require("ids")
        local pc=U.GetPlayerController()
        for _,k in ipairs({"charge","scan","fuel"}) do
            local target=assert(({charge=r.lever,scan=r.face,fuel=r.handle})[k],k)
            local p=assert(ptr.center(target))
            local t=os.clock()
            local card=Shop.card(ctx,sample,k,k,"",k=="scan" and .5 or nil,p,t)
            card.key="test-"..k
            Room.focus(ctx,card,t)
            assert(r.mark==target and card.pin and target.bRenderCustomDepth and target.CustomDepthStencilValue==1,"highlight "..k)
            require("overlay").checkTruckCard(pc,card)
            local a=assert(C.resolve(assert(r.scanner.scanActive,k.." scanner").actor))
            assert(a:CanBeScanned() and ids.path(a:GetLogData().Archetype)==card.scan.path,k.." scan entry")
            C.log("PT|POST CHECK HUD %s pin=%.1f,%.1f,%.1f stencil=1 scan=%s",k,card.pin.X-site.x+64.5,
                card.pin.Y-site.y+260,card.pin.Z-site.z,card.scan.path)
            Room.focus(ctx,nil,t)
            assert(not target.bRenderCustomDepth and not r.scanner.scanActive and not r.mark,"focus release")
        end
        assert(not r.face:IsVisible(),"screen shell")
    end
    local function checkGrip(on)
        local r=assert(ctx.room)
        local p=assert(require("b01pointer").center(r.lever))
        local x,y,z=p.X-site.x+64.5,p.Y-site.y+260,p.Z-site.z
        C.log("PT|POST CHECK lever socket=%s angle=%.1f centre=%.1f,%.1f,%.1f",tostring(r.socket),r.angle,x,y,z)
        assert(math.abs(y-r.pivot.Y)<1 and math.abs(x-(on and -14.4 or -57.5))<2 and z>194,"lever rotation")
    end
    local function test()
        local w=U.GetWorld()
        if not ok(w) or U.GetGameplayStatics():GetCurrentLevelName(w,true):ToString()~="RB_MainMenu" then
            if frame>0 or waiting>80 then return end
            waiting=waiting+1
            return 950
        end
        frame=frame+1
        if frame==1 then C.log("PT|POST CHECK starting") end
        local stage=frame<90 and 0 or frame<96 and 1 or frame<101 and 2 or 3
        site.charge=frame>=102 and frame<=121;site.filling=frame>=102 and frame<=104;site.scan=site.charge and 1 or 0
        run(site,stage,sample)
        if frame>=84 and (frame==84 or frame==93 or frame==99 or frame==105) then
            assert(ctx.stage==stage and ctx.tile~=ctx.color and ctx.next==#binary+1)
            local count=0
            for _,group in pairs(ctx.bands) do
                count=count+group.i
                assert(ok(group.c) and group.c:IsVisible()==(group.lo<=stage and group.hi>=stage),"stage visibility")
            end
            assert(count==80)
            local function cast(x,y,z,offset)
                local hit={}
                local start=V(x,y,z+offset)
                if U.GetKismetSystemLibrary():LineTraceSingle(U.GetWorldContextObject(),start,V(x,y,z-105),0,false,{},0,hit,true,{},{},0) then return hit.ImpactPoint.Z end
            end
            local deck=assert(cast(site.x,site.y,site.z,100),"missing deck")
            local start,stop,drop=dimensions(site)
            local mid=assert(cast(site.x+(start+stop)*.5-64.5,site.y,site.z+drop*.5,100),"missing ramp")
            assert(math.abs(deck-site.z)<2 and math.abs(mid-(site.z+drop*.5))<2)
            assert(ok(ctx.lane) and ctx.lane:IsVisible() and ctx.lane:GetCollisionEnabled()==0,"asphalt missing")
            local surfaces={}
            for i=0,ctx.lane:GetNumMaterials()-1 do
                local m=ctx.lane:GetMaterial(i)
                assert(ok(m),"road surface")
                surfaces[m:GetFullName():match("%.([%w_]+)$")]=true
            end
            assert(surfaces.MI_Road_Double_01 and surfaces.MI_Roadline_White and surfaces.MI_Roadline_Yellow_01,"road materials")
            assert(ctx.rails and #ctx.rails==2 and ok(ctx.rails[1]) and ok(ctx.rails[2]),"rail pair")
            for _,r in ipairs({-150,0,150}) do
                for _,t in ipairs({.02,.25,.5,.75,.98}) do
                    local z=cast(site.x+668+(stop-start)*t,site.y+r,site.z+drop*t,140)
                    assert(z and math.abs(z-(site.z+drop*t))<2,"road step")
                end
            end
            if frame==84 then C.log("PT|POST CHECK road asphalt=1 yellow=1 white=1 rails=2 contact=15") end
            for _,dx in ipairs({-163,0,163}) do
                for _,dy in ipairs({-435,0,435,580}) do
                    local z=cast(site.x+dy,site.y+dx,site.z,430)
                    assert(z and math.abs(z-site.z)<2,"obstructed truck footprint")
                end
            end
            C.log("PT|POST CHECK stage=%d sections=%d deck=%.2f ramp=%.2f",stage,count,deck,mid)
        end
        if frame==101 then
            checkGrip(false);panelProof()
        elseif frame==104 then
            local r=assert(ctx.room,"missing workshop")
            for _,key in ipairs({"charger","diag","pump","lever","handle","screen","board"}) do
                assert(ok(r[key]) and r[key]:IsVisible(),"shop "..key)
            end
            assert(ok(r.hose) and r.hose:IsVisible() and r.angle> -70,"missing hose or lever travel")
            C.log("PT|POST CHECK shop charger=1 terminal=1 pump=1 panels=2 hose=1 lever=1")
        elseif frame==105 then
            assert(not ctx.room.hose:IsVisible(),"hose still deployed")
        elseif frame==121 then
            checkGrip(true)
        end
        if frame>=142 then checkGrip(false);M.clear(false);C.log("PT|POST CHECK PASS removed");return end
        return 34
    end
    local function nextTest()
        local good,delay=pcall(test)
        if not good then C.log("PT|POST CHECK ERROR %s",tostring(delay));pcall(M.clear,false);return end
        if delay then ExecuteInGameThreadWithDelay(delay,nextTest) end
    end
    ExecuteInGameThreadWithDelay(6900,nextTest)
end
return M
