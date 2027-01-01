-- Local geometry, one procedural section per material. X faces forward.
local M={}
local pi,cos,sin,sqrt=math.pi,math.cos,math.sin,math.sqrt
local function V(x,y,z)return {X=x,Y=y,Z=z}end
local function minus(a,b)return V(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
local function add(a,b)return V(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
local function mul(a,x)return V(a.X*x,a.Y*x,a.Z*x)end
local function cross(a,b)return V(a.Y*b.Z-a.Z*b.Y,a.Z*b.X-a.X*b.Z,a.X*b.Y-a.Y*b.X)end
local function unit(a)return mul(a,1/math.max(.00001,sqrt(a.X*a.X+a.Y*a.Y+a.Z*a.Z)))end
local palette={
    tar={.017,.024,.026},rubber={.05,.047,.039},bone={.61,.55,.40},olive={.135,.155,.108},
    enamel={.095,.25,.23},brass={.49,.255,.072},red={.56,.077,.03},iron={.19,.22,.21},
    ember={1,.135,.03,5},amber={1,.56,.08,5},mint={.19,1,.75,4},ice={.20,.62,1,3},
    fog={.63,1,.13,2},UV={.74,.27,1,5},dim={.12,.36,.45,.8},pink={1,.24,.56,5}}
M.palette=palette
local function group(list,name,pivot)
    local g={name=name,pivot=pivot or V(0,0,0),sections={}}
    list[#list+1]=g
    local function section(mat)
        if not g.sections[mat] then g.sections[mat]={v={},t={},n={}} end
        return g.sections[mat]
    end
    local function quad(mat,a,b,c,d)
        local sec=section(mat)
        local n=unit(cross(minus(b,a),minus(c,a)))
        local i=#sec.v
        for _,v in ipairs({a,b,c,d}) do sec.v[#sec.v+1]=minus(v,g.pivot);sec.n[#sec.n+1]=n end
        for _,v in ipairs({0,2,1,0,3,2,0,1,2,0,2,3}) do sec.t[#sec.t+1]=v+i end
    end
    local function rod(m,a,b,r,s,count)
        local w=unit(minus(b,a))
        local u=unit(cross(w,math.abs(w.Z)>.8 and V(0,1,0) or V(0,0,1)))
        local v=cross(w,u);count=count or 7;s=s or r
        local function edge(j)local t=2*pi*j/count;return add(mul(u,cos(t)),mul(v,sin(t)))end
        for j=1,count do
            local i,k=edge(j-1),edge(j)
            local x,y,z,t=add(a,mul(i,r)),add(a,mul(k,r)),add(b,mul(k,s)),add(b,mul(i,s))
            quad(m,x,y,z,t)
            quad(m,a,y,x,a);quad(m,b,t,z,b)
        end
    end
    local function box(m,x,y,z,sx,sy,sz)
        local t={}
        for i=0,7 do t[i]=V(x+(i%2-.5)*sx,y+((i>>1)%2-.5)*sy,z+((i>>2)-.5)*sz) end
        for _,f in ipairs({{0,2,3,1},{4,5,7,6},{0,1,5,4},{2,6,7,3},{1,3,7,5},{0,4,6,2}}) do
            quad(m,t[f[1]],t[f[2]],t[f[3]],t[f[4]])
        end
    end
    local function ring(m,x,y,z,r,width,axis,n,pct,start)
        local function at(j,rr)
            local a=2*pi*(j/n+(start or 0))
            local u,v=cos(a)*rr,sin(a)*rr
            if axis=="x" then return V(x,y+u,z+v) elseif axis=="y" then return V(x+u,y,z+v) end
            return V(x+u,y+v,z)
        end
        n=n or 28
        for j=0,math.floor(n*(pct or 1))-1 do
            quad(m,at(j,r-width),at(j,r),at(j+1,r),at(j+1,r-width))
        end
    end
    return box,rod,ring,section,quad
end
local function watcher(out)
    local box,rod,ring=group(out,"body")
    rod("rubber",V(0,0,83),V(0,0,151),10,11)
    rod("bone",V(0,0,98),V(0,0,139),13,23,9)
    rod("enamel",V(0,0,129),V(0,0,141),22,22,9)
    rod("bone",V(0,0,79),V(0,0,94),15,17,9)
    for _,side in ipairs({-1,1}) do
        local y=side
        rod("bone",V(0,22*y,136),V(4,26*y,101),8,5)
        rod("iron",V(4,26*y,106),V(4,26*y,98),5,5)
        rod("bone",V(4,26*y,98),V(8,25*y,69),6,3)
        box("rubber",8,25*y,63,9,5,14)
        for j=0,2 do box("bone",5+j*3,25*y,55,2,3,8-j) end
    end
    box("tar",-17,0,120,9,17,23);box("brass",-22,0,121,2,12,17)
    box("ember",-23.5,0,125,2,8,2)
    for j=-1,1 do box("iron",-23,j*4,117,3,2,6) end
    rod("iron",V(0,0,141),V(0,0,157),5,6)
    rod("bone",V(1,0,149),V(0,0,168),10,13,10)
    rod("bone",V(0,0,168),V(0,0,174),13,7,10)
    rod("tar",V(8,0,161),V(18,0,161),9,10,12)
    ring("amber",18.4,0,161,8,1.6,"x",18)
    rod("ember",V(18.5,0,161),V(20,0,161),3,2,10)
    for _,i in ipairs({-1,1}) do
        local b,r=group(out,i==-1 and "left" or "right",V(0,i*10,84))
        r("bone",V(0,i*10,84),V(4,i*11,48),9,6)
        r("rubber",V(4,i*11,49),V(4,i*11,40),6.2,6)
        r("bone",V(4,i*11,40),V(0,i*12,7),7,4)
        b("tar",5,i*12,5,21,12,10)
    end
end
local function mimic(out,guest,seated)
    local data=require("survivor_mesh")
    local groups={}
    for bone,b in pairs(data.bones) do
        local l=bone:sub(-2)=="_l"
        local leg=bone:match("^thigh") or bone:match("^calf") or bone:match("^foot") or bone:match("^ball")
        local arm=bone:find("arm") or bone:find("hand")
        local key=leg and (l and "left" or "right") or arm and (l and "elbow" or "arm") or "body"
        local hip=data.bones[l and "thigh_l" or "thigh_r"].at
        local knee=data.bones[l and "calf_l" or "calf_r"].at
        if not groups[key] then
            local a=leg and hip or arm and data.bones[l and "upperarm_l" or "upperarm_r"].at or {0,0,0}
            local _,_,_,section=group(out,key,V(a[2],-a[1],a[3]))
            groups[key]={sec=section,pivot=out[#out].pivot}
        end
        local g=groups[key]
        for _,s in ipairs(b.sections) do
            if s.part~=(guest and "glow1" or "glow2") then
                local mat=({[0]=guest and "mint" or "amber",guest and "olive" or "rubber","tar","iron","rubber","brass"})[s.mat] or "tar"
                local sec=g.sec(mat);local base=#sec.v
                for j=1,#s.v,3 do
                    local x,y,z=b.at[2]+s.v[j+1],-b.at[1]-s.v[j],b.at[3]+s.v[j+2]
                    local nx,ny,nz=s.n[j+1],-s.n[j],s.n[j+2]
                    if seated and leg then
                        if bone:match("^thigh") then x,z=hip[2]+hip[3]-z,hip[3]+x-hip[2];nx,nz=-nz,nx
                        else x,z=x+hip[3]-knee[3]+hip[2]-knee[2],z+hip[3]-knee[3] end
                    end
                    sec.v[#sec.v+1]=minus(V(x,y,z),g.pivot)
                    sec.n[#sec.n+1]=V(nx,ny,nz)
                end
                for _,idx in ipairs(s.t) do sec.t[#sec.t+1]=base+idx end
            end
        end
    end
end
local function wagon(out)
    local box,rod,ring,_,quad=group(out,"echo")
    local hull={{-271,-42},{-277,38},{-250,98},{81,97},{159,39},{266,22},{283,-39},{-271,-42}}
    for _,side in ipairs({-1,1}) do
        for i=1,#hull-1 do
            local p,q=hull[i],hull[i+1]
            rod("mint",V(p[1],side*93,p[2]),V(q[1],side*93,q[2]),2.4,2,4)
            if i~=1 then box("ice",p[1],0,p[2],3,185,3) end
        end
        for _,x in ipairs({-190,-63,46})do box("dim",x,side*93,65,6,4,65) end
        for _,x in ipairs({-150,185})do
            ring("ice",x,side*97,-35,39,5,"y",18)
            ring("dim",x,side*97,-35,24,9,"y",15)
        end
        for i=-3,2 do box("dim",0,side*92,i*10,540,2,2) end
        box("amber",277,side*73,4,4,31,16);box("ember",-275,side*81,5,5,23,27)
    end
    for i=-3,2 do box("dim",-271,0,i*10,4,180,3);box("dim",274,0,i*10,4,180,3)end
    for j=-3,3 do box("dim",-84,j*24,95,316,2,2) end
end
local function road(out,side,heights)
    local box,rod,ring=group(out,"road")
    local function node(i,s)
        local x=i*190
        return V(x,x*side*.36+s*248,(heights and heights[i+1]) or 0)
    end
    for i=0,10 do
        local a=node(i,0)
        for _,s in ipairs({-1,1}) do
            local p=node(i,s)
            box("iron",p.X,p.Y,p.Z+44,9,10,88)
            box("bone",p.X,p.Y,p.Z+72,12,14,28)
            box("amber",p.X-7,p.Y,p.Z+76,3,12,9)
            if i>0 then
                local b=node(i-1,s)
                rod("dim",add(p,V(0,0,7)),add(b,V(0,0,7)),2.5,2.5,4)
            end
        end
        box("dim",a.X,a.Y,a.Z+9,75,6,2)
    end
    local p=node(10,0)
    for i=0,3 do ring(i==1 and "mint" or "ice",p.X+i*18,p.Y,205+p.Z,296-i*19,5+i,"x",44,1) end
    for i=-3,3 do box("mint",p.X,p.Y+i*15,p.Z+405,6,4,565-math.abs(i)*122) end
end
function M.build(k,flags,side,heights)
    local out={}
    if k==0 then road(out,side,heights);return out end
    if k==1 then watcher(out);return out end
    if k==2 then mimic(out,flags&64~=0,flags&16~=0);return out end
    if k==6 then road(out,side,heights);return out end
    if k==9 then wagon(out);return out end
    local box,rod,ring=group(out,"body")
    if k==4 then
        rod("rubber",V(-24,0,10),V(24,0,10),11,17,10)
        for i=-2,2 do
            rod(i%2==0 and "brass" or "red",V(i*8,0,10),V(i*8+4,0,10),17,17,10)
            for _,s in ipairs({-1,1})do rod("tar",V(i*8,s*12,10),V(i*10,s*26,-2),3,1,5) end
        end
        rod("ember",V(24,0,10),V(28,0,10),9,6)
        box("amber",0,0,28,18,5,3)
        return out
    end
    local tint=({[3]="pink",[5]="ember",[7]="fog",[8]="amber",[10]="UV"})[k]
    local r=({[3]=1240,[5]=1450,[7]=1340,[8]=615,[10]=1480})[k]
    for i=1,20 do
        local a=i*pi/10
        local x,y=r*cos(a),r*sin(a)
        rod(tint,V(x,y,12),V(x,y,k==7 and 135 or 51),3,1,4)
        ring(tint,0,0,14,r,7,"z",100,.029,i/20)
    end
    if k==3 then
        rod("tar",V(0,0,0),V(0,0,236),14,3,8)
        for i=0,3 do
            box("iron",0,0,104+i*33,176-i*23,6,7)
            box(tint,0,0,109+i*33,166-i*23,4,2)
        end
        box("pink",0,0,237,8,8,13)
    elseif k==5 then
        for i=0,5 do ring(i%2==0 and "iron" or "ember",0,0,8+i*3,392-i*63,13,"z",38) end
    elseif k==7 then
        for i=0,19 do
            local a=i*pi*.31;local d=110+(i*317)%1010
            local x,y=d*cos(a),d*sin(a)
            rod("olive",V(x,y,-15),V(x+15,y,36+i%3*21),27,18,5)
            ring("fog",x+15,y,37+i%3*21,18,6,"z",10)
        end
    elseif k==8 then
        for i=0,2 do ring(tint,i*65-70,0,120,362-i*15,5,"x",42,.76,.856) end
        for i=0,9 do box("brass",i*23-95,0,7,9,470,3) end
    elseif k==10 then
        for i=0,4 do ring(tint,0,0,60+i*75,124+i*52,3,"z",32,.63,i*.2) end
    end
    local b,rd,rn=group(out,"spin")
    for i=1,17 do
        local a=i*2*pi/17
        local radius=(k==7 and 1110 or 380)*(1-.12*(i%4))
        local x,y=radius*cos(a),radius*sin(a)
        local z=k==5 and 49+37*(i%4) or 65+70*(i%5)
        b(i%3==0 and tint or "iron",x,y,z,14+i%4*4,9,14)
        rn(tint,0,0,z,radius,4,k==8 and "x" or "z",60,.07,i/17)
    end
    return out
end
return M
