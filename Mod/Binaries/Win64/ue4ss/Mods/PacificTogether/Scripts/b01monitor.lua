-- B-01 prototype. Permanently mounted, independent of the ARC route screen.
local Parts=require("b01parts")
local Bank=require("b01bank")
local M={x=225.4,y=51,z=134.5,yaw=24,width=34}
local function grey(v)return {R=v,G=v,B=v,A=1} end
local black,shade,grid,edge,steel,paper,white=grey(.002),grey(.009),grey(.025),grey(.095),grey(.235),grey(.48),grey(.79)
local levels={grey(.015),grey(.043),grey(.09),grey(.15),grey(.21),grey(.27),grey(.32),grey(.39),grey(.46),grey(.54),grey(.65)}
local function border(rect,x,y,w,h,c,b)
    rect(x,y,w,h,c);rect(x+b,y+b,w-b-b,h-b-b,black)
end
local keys={5,24,25,26,27,28,29,30,32,33,34,35,36,37,38,39}
local tags={"МОТОР","ТУРБО","ПРИВОД","РАД.","ИНТЕР.","КПП","ДИФФ.","ПОДВ.","ДИСКИ","КОЛОД.","ПРЕД.","МАСЛО","КОМПР.","УСТАН.","ВОДА","ТОПКА"}
local function band(v)
    return v<0 and 0 or v==0 and 1 or v<=20 and 2 or v<=50 and 3 or v<100 and 4 or 5
end
M.band=band
-- Pixels in a single 800 x 620 world-space widget. No textures generated per frame.
function M.layout(rect,label)
    local p={tiles={},rows={},life={},opened={},ports={},active={}}
    rect(0,0,800,620,black)
    border(rect,5,5,790,610,edge,2)
    rect(17,17,125,49,paper)
    label(17,19,125,45,26,black,"Б-01")
    label(154,18,345,48,25,white,"КОНТРОЛЬ УЗЛОВ")
    p.count=label(513,21,266,43,20,paper)
    rect(18,76,764,3,steel)
    rect(311,87,2,438,edge)
    for i=0,10 do rect(25+27*i,89,1,434,grid) end
    for i=0,16 do rect(24,90+27*i,271,1,grid) end
    -- Front faces upwards. Separate pads for each light, fender, hatch, axle and bank.
    local function tile(id,x,y,w,h,mark)
        local a=p.tiles[id] or {};p.tiles[id]=a
        rect(x,y,w,h,steel)
        local cell=rect(x+2,y+2,w-4,h-4,black)
        local f=math.min(19,math.floor((h-1)*.63),math.floor((w-3)*.65))
        local set=label(x,y+math.max(0,math.floor((h-f*1.52)/2)),w,h,f,white)
        a[#a+1]={cell=cell,set=set,mark=mark or ""}
    end
    -- Stepped silhouette and chassis rails.
    rect(88,105,144,106,edge);rect(76,197,168,287,edge)
    rect(83,203,154,276,black);rect(99,114,122,82,black)
    rect(102,181,116,24,grid)
    tile(16,87,94,146,18)
    tile(18,80,115,31,20);tile(19,209,115,31,20)
    tile(6,114,116,92,76)
    tile(5,134,137,52,39,"М")
    for j=0,1 do
        local x=j==0 and 42 or 248
        local f=j==0 and 80 or 210
        local b=j==0 and 77 or 213
        tile(20+j,x,142,30,57)
        tile(7+j,f,139,30,57)
        tile(12+j,j==0 and 73 or 209,207,38,65)
        tile(14+j,j==0 and 71 or 222,284,27,87)
        tile(9+j,b,383,30,97)
        tile(22+j,x,380,30,45);tile(22+j,x,435,30,45)
        for k=0,1 do
            local q=46+j+2*k
            tile(q,j==0 and 23 or 276,k==0 and 214 or 352,21,22)
        end
    end
    tile(11,110,455,100,28)
    tile(17,78,488,164,18)
    -- Cab windscreen, divider, bench seats and doghouse.
    rect(114,205,92,19,steel);rect(158,205,4,19,black)
    for _,x in ipairs({116,168}) do
        rect(x,233,36,31,edge);rect(x+3,236,30,16,black)
        rect(x+7,258,22,3,steel)
    end
    rect(83,276,154,4,paper)
    tile(41,104,286,45,83,"Б")
    -- Health is the grey number tile. Charge is a separate ten-segment strip.
    p.banks={}
    for n=1,4 do
        local y=286+(4-n)*21
        tile(41+n,155,y,20,19,tostring(n))
        rect(176,y,42,19,black)
        local strip={}
        for j=1,10 do strip[j]=rect(177+(j-1)*4,y+3,3,13,grid) end
        p.banks[n]=strip
    end
    tile(40,113,384,94,64,"ЛИМ")
    -- Cast ribs on bonnet, tread steps and bolt heads, cut into the phosphor.
    for j=0,1 do
        local x=j==0 and 42 or 248
        for _,w in ipairs({{142,57},{380,45},{435,45}}) do
            local y,h=w[1],w[2]
            for _,off in ipairs({0,h-4}) do
                rect(x-1,y+off,6,4,black);rect(x+25,y+off,6,4,black)
            end
            for _,off in ipairs({6,12,h-14,h-8}) do rect(x+3,y+off,24,2,edge) end
        end
        rect(j==0 and 79 or 214,252,11,4,grid)
        rect(j==0 and 130 or 185,125,5,5,steel)
    end
    for k=0,6 do rect(143+5*k,118,2,10,edge) end
    rect(125,181,70,3,grid)
    for k=0,4 do
        rect(120,387+k*3,80,1,edge);rect(120,431+k*3,80,1,edge)
    end
    for k=0,2 do rect(115,460+k*8,90,2,grid) end
    -- Side pins show a raised lid without hiding its health.
    for i,v in pairs({[6]={150,85,20,6},[12]={61,214,6,47},[13]={253,214,6,47},
        [14]={60,295,6,64},[15]={254,295,6,64}}) do
        p.ports[i]=rect(v[1],v[2],v[3],v[4],black)
    end
    -- Module rack. A missing option has no bar. Values are percentages of each part's own maximum.
    for n,id in ipairs(keys) do
        local x=329+(n>8 and 230 or 0)
        local y=90+((n-1)%8)*54
        rect(x,y+49,219,1,edge)
        local name=label(x+4,y,130,38,19,paper)
        local value=label(x+136,y,84,38,20,white)
        local segs={}
        for k=1,10 do segs[k]=rect(x+7+(k-1)*21,y+37,18,6,grid) end
        p.rows[id]={name=name,tag=tags[n],value=value,segs=segs}
    end
    rect(18,531,764,3,steel)
    p.ann=rect(18,546,175,53,paper)
    p.code=label(19,551,173,46,22,black)
    p.alert=label(198,549,477,50,24,white)
    p.pct=label(675,549,106,50,24,white)
    return p
end
local function display(p,i,h,flash)
    local b=band(h)
    local fill=h<0 and shade or h==0 and black or levels[math.min(11,math.ceil(h/10)+1)]
    if flash then fill=white end
    if p.tiles[i] then
        local fg=(h>50 or flash) and black or white
        for _,q in ipairs(p.tiles[i]) do
            q.cell:SetBrushColor(fill)
            q.set(h<0 and "-" or h==0 and "X" or h<=20 and "!" or q.mark,h<0 and edge or fg)
        end
    end
    if p.rows[i] then
        local row=p.rows[i]
        row.name(row.tag,h<0 and edge or flash and white or paper)
        row.value(h<0 and "-" or h==0 and "X" or h.."%",h<0 and edge or white)
        for k,v in ipairs(row.segs) do v:SetBrushColor(flash and white or h<=0 and grid or k<=math.ceil(h/10) and (b<=2 and white or paper) or grid) end
    end
end
local required={[5]=true,[20]=true,[21]=true,[22]=true,[23]=true}
local function port(d,i)
    return (i==6 and d.hood) or (i==12 and d.left) or (i==13 and d.right)
        or (i==14 and (d.fuelF or d.fuelR)) or (i==15 and d.battery) or false
end
function M.update(p,s,d,t,powered)
    if p.on~=powered then p.on=powered;p.screen:SetVisibility(powered,false) end
    if not powered then return end
    if not s.gear then
        p.count("НЕТ СВЯЗИ");p.alert("ПОИСК СИГНАЛА");p.code("ОЖИДАНИЕ");p.pct("")
        return
    end
    local faults,low,mounted,bad=0,{},0,0
    local strongest,loss=nil,0
    for i=5,49 do
        if i~=31 then
            local h=Parts.pct(s,i)
            local old=p.life[i]
            if h>=0 then mounted=mounted+1 end
            if old and h>old then
                p.active[i]=nil
                if p.last==i then p.last=nil end
            end
            if old and old>0 and (h<0 or h<old) then
                local delta=old-math.max(0,h)
                if h<0 or delta>=2 or h==0 or band(h)~=band(old) then
                    p.active[i]=t+2.6
                    if delta>loss then strongest,loss=i,delta end
                end
            end
            local flashing=p.active[i] and t<p.active[i] and math.floor(t*4)%2==1 or false
            if old~=h or flashing~=p["lit"..i] then
                display(p,i,h,flashing)
                p.life[i],p["lit"..i]=h,flashing
            end
            if h>=0 and h<100 or h<0 and required[i] then
                low[#low+1]=i
                if h<=50 then faults=faults+1 end
                if h<=0 then bad=bad+1 end
            end
            if p.ports[i] then
                local open=h>=0 and port(d,i)
                if open~=p.opened[i] then
                    p.opened[i]=open;p.ports[i]:SetBrushColor(open and white or black)
                end
            end
        end
    end
    for n=1,4 do
        local strip=p.banks[n]
        local value=math.min(10,math.ceil(Bank.get(s,n)/5))
        if strip.level~=value then
            strip.level=value
            for j=1,10 do strip[j]:SetBrushColor(j<=value and white or grid) end
        end
    end
    if strongest then p.last=strongest end
    p.count(string.format("УЗЛЫ %02d  СБОЙ %02d",mounted,bad))
    local id=p.last and t<(p.active[p.last] or 0) and p.last
    if not id and #low>0 then
        table.sort(low,function(a,b)return p.life[a]<p.life[b] or (p.life[a]==p.life[b] and a<b) end)
        local n=bad>0 and bad or faults>0 and faults or #low
        id=low[1+math.floor(t/2.5)%n]
    end
    local h=id and p.life[id]
    local code,notice,pct="НОРМА","УЗЛЫ ИСПРАВНЫ",""
    if id then
        code=h<0 and "СНЯТО" or h==0 and "ОТКАЗ" or h<=20 and "КРИТИЧ." or h<=50 and "РЕМОНТ" or "ИЗНОС"
        notice=Parts.names[id];pct=h<0 and "-" or h.."%"
    elseif d.hood or d.left or d.right or d.battery or d.fuelF or d.fuelR then
        code="ОТКРЫТО"
        notice=Parts.names[d.hood and 6 or d.left and 12 or d.right and 13 or d.battery and 15 or 14]
    end
    if code~=p.state then p.ann:SetBrushColor(id and white or paper);p.state=code end
    p.code(code);p.alert(notice);p.pct(pct);p.focus=id
end
-- Angled metal binnacle. Build once on the same actor as the dash; its rear
-- stops flush against the glove compartment instead of floating above the radio.
function M.housing(ctx,X)
    local v,n,u,c,idx={},{},{},{},{}
    local function face(a,b,d,e,color)
        local ab,ad={},{}
        for j=1,3 do ab[j]=b[j]-a[j];ad[j]=d[j]-a[j] end
        local x=ab[3]*ad[2]-ab[2]*ad[3]
        local y=ab[1]*ad[3]-ab[3]*ad[1]
        local z=ab[2]*ad[1]-ab[1]*ad[2]
        local l=math.sqrt(x*x+y*y+z*z)
        local k=#v
        for j,p in ipairs({a,b,d,e}) do
            v[#v+1]=X.vec(p[1],p[2],p[3])
            n[#n+1]=X.vec(x/l,y/l,z/l)
            u[#u+1]={X=(j==2 or j==3) and 1 or 0,Y=j>2 and 0 or 1}
            c[#c+1]=color
        end
        for _,q in ipairs({0,1,2,0,2,3}) do idx[#idx+1]=k+q end
    end
    local function rim(x,w,h,cut,back)
        local t=math.rad(M.yaw)
        local points={}
        for _,yz in ipairs({{-w+cut,-h},{w-cut,-h},{w,-h+cut},{w,h-cut},{w-cut,h},{-w+cut,h},{-w,h-cut},{-w,-h+cut}}) do
            local y,z=yz[1],yz[2]
            local dx=x
            if back then
                dx=(237-M.x)*math.cos(t)+y*math.sin(t)
                y=-(237-M.x)*math.sin(t)+y*math.cos(t)
            end
            points[#points+1]={dx,y,z}
        end
        return points
    end
    local function join(a,b,tint)
        for k=1,8 do
            local j=k%8+1
            face(a[k],a[j],b[j],b[k],tint)
        end
    end
    local outer=rim(.50,19.1,15.38,1.58)
    local front=rim(-.29,18.55,14.83,1.11)
    local lip=rim(-.30,17.42,13.61,.71)
    local inner=rim(.14,17,13.17,.54)
    join(rim(0,18.2,15,1.6,true),outer,grey(.049))
    join(outer,front,grey(.19));join(front,lip,grey(.084));join(lip,inner,grey(.035))
    face({.15,-17.1,-13.3},{.15,17.1,-13.3},{.15,17.1,13.3},{.15,-17.1,13.3},black)
    for _,y in ipairs({-17.82,17.82}) do
        for _,z in ipairs({-13.88,13.88}) do
            local function cap(x,w,h,tint)
                face({x,y-w,z-h},{x,y+w,z-h},{x,y+w,z+h},{x,y-w,z+h},tint)
            end
            cap(-.35,.27,.27,grey(.32));cap(-.39,.19,.05,grey(.01))
        end
    end
    local mesh=X.component(ctx,"ProceduralMeshComponent.ProceduralMeshComponent",X.vec(M.x,M.y,M.z),X.rot(M.yaw))
    mesh:SetCastShadow(false)
    mesh:CreateMeshSection_LinearColor(0,v,idx,n,u,{},{},{},c,{},false)
    mesh:SetMaterial(0,ctx.paint);mesh:SetVisibility(true,false)
    return mesh,#idx//3
end
return M
