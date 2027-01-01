-- Pick the visible truck triangles locally. No physics collision or custom traces
-- on the player's pawn or the stock car. Small batches skip most of the mesh.
local index=require("b01index")
local L=require("b01hatch")
local K={}
local min,max,abs,rad,sin,cos=math.min,math.max,math.abs,math.rad,math.sin,math.cos
local pack,unpack=string.pack,string.unpack
local function bounds()
    return {1e5,1e5,1e5,-1e5,-1e5,-1e5}
end
local function grow(q,x,y,z)
    q[1],q[2],q[3]=min(q[1],x),min(q[2],y),min(q[3],z)
    q[4],q[5],q[6]=max(q[4],x),max(q[5],y),max(q[6],z)
end
function K.section(ctx,q,slot,v,indices)
    -- The filler shares a component with the straps and tank. Keep just the cap
    -- triangles in its own local frame for the custom-depth pass.
    if q.k=="Aux_tank_L" then
        local at=index[q.w]
        local function inside(p)
            local x,z=p.X+at[3]-47,p.Z+at[5]-1
            return p.Y+at[4]<-123.9 and x*x+z*z<10.15^2
        end
        local cap=ctx.capPoints or {}
        for j=1,#indices,3 do
            local a,b,c=v[indices[j]+1],v[indices[j+1]+1],v[indices[j+2]+1]
            if inside(a) and inside(b) and inside(c) then
                for _,p in ipairs({a,b,c}) do
                    cap[#cap+1]={p.X+at[3]-47,p.Y+at[4]+128.6,p.Z+at[5]-1}
                end
            end
        end
        ctx.capPoints=cap
    end
    if not slot or slot<6 or slot>23 then return end
    ctx.picking=ctx.picking or {}
    local key=q.w
    local part=ctx.picking[key]
    if not part then
        part=bounds();part.slot=slot;ctx.picking[key]=part
    end
    local block,buffer
    for i=1,#indices,3 do
        if not block then block=bounds();buffer={} end
        local a,b,c=v[indices[i]+1],v[indices[i+1]+1],v[indices[i+2]+1]
        grow(block,a.X,a.Y,a.Z);grow(block,b.X,b.Y,b.Z);grow(block,c.X,c.Y,c.Z)
        buffer[#buffer+1]=pack("<fffffffff",a.X,a.Y,a.Z,b.X-a.X,b.Y-a.Y,b.Z-a.Z,c.X-a.X,c.Y-a.Y,c.Z-a.Z)
        if #buffer==24 or i+2==#indices then
            grow(part,block[1],block[2],block[3]);grow(part,block[4],block[5],block[6])
            block[7]=table.concat(buffer);part[#part+1]=block;block=nil
        end
    end
end
local function intersects(b,x,y,z,ix,iy,iz,t)
    local ax,bx=(b[1]-x)*ix,(b[4]-x)*ix
    local ay,by=(b[2]-y)*iy,(b[5]-y)*iy
    local az,bz=(b[3]-z)*iz,(b[6]-z)*iz
    return max(1,min(ax,bx),min(ay,by),min(az,bz))<=min(t,max(ax,bx),max(ay,by),max(az,bz))+.001
end
local function inv(n)return abs(n)<1e-8 and 1e8 or 1/n end
local function cast(part,x,y,z,u,v,w,near)
    local ix,iy,iz=inv(u),inv(v),inv(w)
    if not intersects(part,x,y,z,ix,iy,iz,near) then return near end
    for j=7,#part do
        local q=part[j]
        if intersects(q,x,y,z,ix,iy,iz,near) then
            local s=q[7]
            for i=1,#s,36 do
                local a,b,c,ex,ey,ez,fx,fy,fz=unpack("<fffffffff",s,i)
                local px,py,pz=v*fz-w*fy,w*fx-u*fz,u*fy-v*fx
                local det=ex*px+ey*py+ez*pz
                if abs(det)>1e-7 then
                    local tx,ty,tz=x-a,y-b,z-c
                    local m=(tx*px+ty*py+tz*pz)/det
                    if m>=-.00001 and m<=1.00001 then
                        local ax,ay,az=ty*ez-tz*ey,tz*ex-tx*ez,tx*ey-ty*ex
                        local n=(u*ax+v*ay+w*az)/det
                        if n>=-.00001 and m+n<=1.00001 then
                            local t=(fx*ax+fy*ay+fz*az)/det
                            if t>1 and t<near then near=t end
                        end
                    end
                end
            end
        end
    end
    return near
end
local function transform(x,y,z,u,v,w,pose)
    local h,p,r=rad(pose[1]),rad(pose[2]),rad(pose[3])
    local ch,sh,cp,sp,cr,sr=cos(h),sin(h),cos(p),sin(p),cos(r),sin(r)
    local a,b,c=ch*x+sh*y,-sh*x+ch*y,z-pose[4]
    local f,g=ch*u+sh*v,-sh*u+ch*v
    local d,e=cp*c-sp*a,cp*w-sp*f
    return cp*a+sp*c,cr*b-sr*d,sr*b+cr*d,cp*f+sp*w,cr*g-sr*e,sr*g+cr*e
end
function K.ray(ctx,s,o,dx,dy,dz)
    if not ctx or not ctx.complete or not ctx.picking then return end
    local x,y,z,u,v,w=L.localRay(s,o,dx,dy,dz)
    local hit,depth,mesh=nil,238
    for name,key in pairs(ctx.active) do
        local part=ctx.picking[key]
        -- _Flat has separate deformed triangles but shares the installed wheel pivot.
        local pos=part and (index[key] or (key==name.."_Flat" and index[name]))
        if pos and ctx.done[key] and s.gear[part.slot]~="-" then
            local a,b,c,f,g,h=x-pos[3],y-pos[4],z-pos[5],u,v,w
            local pose=ctx.pose[name]
            if pose then a,b,c,f,g,h=transform(a,b,c,f,g,h,pose) end
            local d=cast(part,a,b,c,f,g,h,depth)
            if d<depth then hit,depth,mesh=part.slot,d,name end
        end
    end
    local leaf,axle
    if hit then
        for _,q in ipairs(L.list) do if q.mesh==mesh then leaf=q end end
        if hit==22 or hit==23 then axle=index[mesh][3] end
    end
    return hit,leaf,axle,depth
end
return K
