-- Host simulation. Distances in cm, clock in unpaused seconds. No UObjects in history.
local M={}
local abs,min,max,sqrt=math.abs,math.min,math.max,math.sqrt
local function point(x,y,z,yaw)return {x=x,y=y,z=z,yaw=yaw or 0}end
local function copy(p)return point(p.x,p.y,p.z,p.yaw)end
local function offset(p,f,r,h)
    local t=math.rad(p.yaw)
    return point(p.x+math.cos(t)*f-math.sin(t)*r,p.y+math.sin(t)*f+math.cos(t)*r,p.z+h,p.yaw)
end
local function dist(a,b)return sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)end
local function face(a,b)return math.deg(math.atan(b.y-a.y,b.x-a.x))end
local function diff(a,b)return (a-b+180)%360-180 end
M.point,M.offset,M.dist,M.face=point,offset,dist,face
-- id, field notes, effect radius, duration
M.types={
 {"Наблюдатель","Свет гонит его прочь. Пока напарник держит луч, подойдите к спине.",1800,57},
 {"Двойник","Запаздывает на два с лишним удара. Подойдите вдвоём или осветите его.",650,43},
 {"Глушитель","На частоте АРДА — тишина. Выкатитесь за кольцо, чтобы вернуть связь.",1320,41},
 {"Пиявка","Проверьте уровень топлива. Отцепите паразита у бака или сбросьте на скорости.",640,47},
 {"Магнитная яма","Тянет кузов к центру. Пройдите по касательной, не тормозите внутри.",1530,41},
 {"Мираж","У ложного съезда нет отметки на карте. Проверьте отражатели вдоль обочины.",1800,54},
 {"Коррозионный туман","Разъедает наружный металл. Длительная остановка опаснее проезда.",1450,46},
 {"Петля","Возвращает на уже пройденный отрезок. Медленно пересеките кольцо один раз.",680,45},
 {"Эхо","Повторяет траекторию универсала с опозданием. Столкнуться с ним нельзя.",800,36},
 {"Гравитационный разлом","Снижает вес машины. Сбросьте скорость перед выездом из поля.",1580,44}
}
local function sample(list,t,p)
    p.t=t;list[#list+1]=p
    while #list>1 and (list[1].t<t-14 or #list>176) do table.remove(list,1) end
end
local function past(history,time)
    for i=#history,1,-1 do if history[i].t<=time then return history[i] end end
end
-- Cone is conservative for observation, strict for a directed light or a scan.
local function sees(env,p,q,deg,limit)
    local d=dist(p,q)
    if d>limit then return false end
    if d<1 then return true end
    local pitch=math.rad(p.pitch or 0)
    local dot=math.cos(pitch)*math.cos(math.rad(p.yaw-face(p,q)))*
        sqrt((p.x-q.x)^2+(p.y-q.y)^2)/d+math.sin(pitch)*(q.z-p.z)/d
    return dot>=math.cos(math.rad(deg)) and env.clear(p,q,p)
end
M.sees=sees
local function observed(env,q)
    if env.blind then return true end
    for _,p in ipairs(env.players) do
        if dist(p,q)<580 or sees(env,p,q,75,12500) then return true end
    end
    return false
end
local function stable(env,q)
    for _,c in ipairs(env.cars) do if c.shield and dist(c,q)<1800 then return true end end
    return false
end
function M.new(seed)
    return {time=0,next=16,serial=0,seed=math.floor(seed or 42)%2147483647,
        learn={},wheels={},bag={1,2,3,4,5,6,7,8,9,10},first=true,journal=0,blocks=0}
end
local function random(s,n)
    s.seed=(s.seed*48271+19)%2147483647
    return 1+s.seed%n
end
local function learn(s,env,dt)
    for _,p in ipairs(env.players) do
        local a=s.learn[p.id] or {hist={},walk=0,lamp=0,stops=0}
        s.learn[p.id]=a
        if a.last and s.time-a.last>.5 then a.hist={} end
        a.last=s.time
        local prev=a.hist[#a.hist]
        local speed=prev and dist(p,prev)/max(.04,dt) or 0
        a.walk=min(120,a.walk+((not p.seat and speed>60) and dt or 0))
        a.lamp=min(120,a.lamp+(p.light and dt or 0))
        a.stops=min(120,a.stops+(speed<25 and dt or 0))
        local samplePos=copy(p)
        samplePos.light=p.light;samplePos.use=p.use;samplePos.seat=p.seat
        samplePos.moving=speed>60;samplePos.pitch=p.pitch
        sample(a.hist,s.time,samplePos)
    end
    for id,a in pairs(s.learn) do if s.time-a.last>25 then s.learn[id]=nil end end
    for _,c in ipairs(env.cars) do
        local h=s.wheels[c.id] or {}
        local last=h[#h]
        if last and (dist(c,last)>1800 or s.time-last.t>1) then h={} end
        s.wheels[c.id]=h
        local k=copy(c);k.safe=c.safe;k.speed=c.speed
        sample(h,s.time,k)
    end
end
-- Weighted draw without replacement. A quiet walker attracts the watcher,
-- sprinting through junctions favors fields; repeated stops attract leeches.
local function choose(s,c)
    if #s.bag==0 then for i=1,10 do s.bag[i]=i end end
    local walk,lamp,still=0,0,0
    for _,a in pairs(s.learn) do
        walk=walk+a.walk;lamp=lamp+a.lamp;still=still+a.stops
    end
    local fast=c.speed>1000
    local w={walk>lamp and 8 or 3,walk>6 and 8 or 3,lamp>5 and 6 or 2,still>14 and 6 or 2,
        fast and 5 or 2,3,3,fast and 6 or 1,fast and 7 or 1,fast and 6 or 2}
    local total=0
    for _,k in ipairs(s.bag) do total=total+w[k] end
    local n=random(s,total)
    for i,k in ipairs(s.bag) do
        n=n-w[k]
        if n<=0 then return table.remove(s.bag,i) end
    end
end
local function find(list,id)
    for _,p in ipairs(list) do if p.id==id then return p end end
end
local function cameraTarget(env,c)
    local who,score=nil,-1e6
    for _,p in ipairs(env.players) do
        local x=(p.seat and -2000 or 0)+(p.guest and 700 or 0)-dist(p,c)*.12
        if x>score then who,score=p,x end
    end
    return who
end
function M.start(s,env,id,c,q)
    local p=cameraTarget(env,c)
    if not p then return end
    s.serial=s.serial+1
    local e={kind=id,id=s.serial,anchor=copy(q),pos=copy(q),born=s.time,car=c.id,subject=p.id,
        flags=0,road=0,step=0,untilTime=s.time+M.types[id][4],contact={},hold={},lift=0}
    if id==1 or id==2 then e.pos.yaw=face(q,p) end
    if id==6 then e.road=1 end
    s.event=e;s.first=false
    return e
end
local function spawn(s,env)
    local cars=env.cars
    local c=cars[1]
    if #cars==2 and (cars[2].speed>200 and c.speed<200 or cars[2].speed>=c.speed*.6 and random(s,2)==2) then c=cars[2] end
    if not c then return end
    local p=cameraTarget(env,c)
    if not p then return end
    local id=s.pending or (s.first and ((s.journal & 1)==0 and 1 or choose(s,c)) or choose(s,c))
    s.pending=id
    local figure=id==1 or id==2
    local ref=figure and not p.seat and p or c
    local side=random(s,2)==2 and 1 or -1
    local forward=math.min(6800,math.max(1750,c.speed*2.7))
    if id==8 then forward=max(forward,4300) end
    if id==9 then forward=100 end
    if ref==p then forward=1750 end
    for i=1,4 do
        local lateral=figure and (870+i*130) or (id==6 and 760 or 95*i)
        local guess=offset(ref,forward*(1-(i-1)*.09),side*lateral,0)
        if id==9 then guess=copy(c) end
        local q=env.floor(guess)
        if q and abs(q.z-ref.z)<600 and (not figure or env.clear(offset(q,0,0,10),offset(q,0,0,197))) then
            q.yaw=ref.yaw
            if id==6 then q.yaw=q.yaw+side*21 end
            local e=M.start(s,env,id,c,q)
            if id==1 then
                for j,k in ipairs(s.bag)do if k==1 then table.remove(s.bag,j);break end end
            end
            s.pending=nil
            return e
        end
        side=-side
    end
    s.next=s.time+1.5
end
local function notice(s,id,txt,life)
    s.msg=txt;s.msgEnd=s.time+(life or 3);s.forId=id
end
local function held(e,p,dt,enabled)
    if not enabled or not p.interact or p.seat then e.hold[p.id]=nil;return 0 end
    e.hold[p.id]=(e.hold[p.id] or 0)+dt
    return e.hold[p.id]
end
local function retreat(env,e,yaw,step)
    local from=copy(e.pos);from.yaw=yaw
    local dest=env.floor(offset(from,step,0,0))
    if dest and abs(dest.z-from.z)<80 and env.clear(offset(from,0,0,80),offset(dest,0,0,80)) then
        e.pos=dest;dest.yaw=yaw;return true
    end
end
local function changeRoad(s,env,e,dt)
    local a=e.anchor
    -- Check the extents of BOTH layouts. No shift if a view packet is missing.
    local locked=false
    for _,x in ipairs({0,475,950,1425,1900}) do
        for _,r in ipairs({-1,1}) do
            local q=offset(a,x,r*x*.36,95)
            if stable(env,q) or observed(env,q) then locked=true;break end
        end
        if locked then break end
    end
    e.lock=locked
    e.hidden=locked and 0 or (e.hidden or 0)+dt
    if e.hidden>1.6 and s.time>=(e.shift or 0) then
        e.road=e.road==1 and -1 or 1
        e.shift=s.time+9;e.hidden=0
    end
end
local function watcher(s,env,e,dt)
    local eyes=offset(e.pos,0,0,156)
    local beam,lit,near=nil,0,nil
    for _,p in ipairs(env.players) do
        if not near or dist(p,eyes)<dist(near,eyes) then near=p end
        if p.light and sees(env,p,eyes,17,2600) then lit=lit+1;beam=p end
    end
    if not near then return end
    if lit>0 then
        e.flee=s.time+1.6;e.away=face(beam,e.pos);e.light=(e.light or 0)+dt*lit
        if not e.startle then e.startle=s.time+.65 end
        if lit>=2 then e.flags=4 else e.flags=2 end
    else
        e.flags=0;e.startle=nil;e.light=max(0,(e.light or 0)-dt*.4)
    end
    local behind=false
    for _,p in ipairs(env.players) do
        local at=offset(e.pos,-14,0,121)
        local can=abs(diff(face(e.pos,p),e.pos.yaw))>106 and sees(env,p,at,38,170) and not p.seat
        if can then
            behind=behind or p.interact
            e.prompt=p.id
            if held(e,p,dt,true)>=.65 then
                s.blocks=min(999,s.blocks+1);env.save(s)
                notice(s,nil,"АРДА  /  Блок памяти извлечён. Всего блоков   "..s.blocks,4)
                e.done=true;return
            end
        else held(e,p,dt,false) end
    end
    if s.time<(e.flee or 0) then
        e.flags=e.flags | 8
        if s.time>=(e.startle or 0) and not behind then
            if not retreat(env,e,e.away,dt*(lit>=2 and 690 or 445)) then
                retreat(env,e,e.away+85,dt*360)
            end
        end
        if e.light>3.6 and not behind then e.done=true end
    elseif not observed(env,eyes) and not behind and not stable(env,e.pos) and not stable(env,near)
        and s.time>(e.moveAt or 0) and dist(near,e.pos)>760 then
        local q=env.floor(offset(near,-610,340,0))
        if q and not stable(env,q) and not observed(env,offset(q,0,0,140)) and env.clear(offset(q,0,0,95),near,near) then
            q.yaw=face(q,near);e.pos=q;e.moveAt=s.time+6
        end
    end
    if not e.done then changeRoad(s,env,e,dt) end
end
local function double(s,env,e,dt,c)
    local subject=find(env.players,e.subject)
    if not subject then e.done=true;return end
    local hist=s.learn[e.subject].hist
    local mimic=past(hist,s.time-2.4)
    local close,lit=0,0
    for _,p in ipairs(env.players) do
        local head=offset(e.pos,0,0,142)
        if not p.seat and dist(p,head)<490 and env.clear(p,head,p) then close=close+1 end
        if p.light and sees(env,p,head,15,2000) then lit=lit+1 end
    end
    e.expose=close>=2 and (e.expose or 0)+dt*3 or lit>0 and (e.expose or 0)+dt*lit or 0
    if e.expose>=1.7 then
        notice(s,nil,"Двойник рассыпался. Сигнал напарника настоящий.")
        e.done=true;return
    end
    if e.seat then
        if c.passenger or c.speed>1500 or s.time>e.seat then
            e.done=true;notice(s,nil,"Пассажирский сигнал пропал.");return
        end
        e.pos=offset(c,46,46,-104);e.flags=16 | (subject.guest and 64 or 0)
        return
    end
    if not mimic then return end
    local walk=0
    if e.prev and dist(e.prev,mimic)<210 and not mimic.seat then
        local dx,dy=mimic.x-e.prev.x,mimic.y-e.prev.y
        if dx*dx+dy*dy>1 then
            if retreat(env,e,math.deg(math.atan(dy,dx)),min(65,sqrt(dx*dx+dy*dy))) then walk=8 end
        end
    end
    e.prev=mimic;e.pos.yaw=mimic.yaw
    e.flags=walk | (mimic.use and 32 or 0) | (mimic.light and 2 or 0) | (subject.guest and 64 or 0)
    if c.id==1 and not c.passenger and c.speed<75 and s.time-e.born>4 and dist(e.pos,c)<2200
        and (mimic.seat or s.time-e.born>11) then
        local door=offset(c,46,144,-70)
        if dist(e.pos,door)<180 then
            e.seat=s.time+13;e.flags=16 | (subject.guest and 64 or 0);e.pos=offset(c,46,46,-104)
        elseif not observed(env,offset(e.pos,0,0,130)) or mimic.seat then
            retreat(env,e,face(e.pos,door),dt*245);e.flags=e.flags | 8
        end
    end
end
local function loop(s,env,e,c)
    if c.speed>2000 or not c.safe or e.triggered then return end
    local h=s.wheels[c.id]
    for i=#h,1,-1 do
        local prev=h[i]
        local d=dist(prev,c)
        if prev.safe and d>=2650 and d<5350 and s.time-prev.t>1 and abs(prev.z-c.z)<480 and env.safe(prev,c,env) then
            if env.warp(c,prev) then
                e.triggered=true;s.wheels[c.id]={};e.untilTime=s.time+2.0
                if c.follow then e.flags=128;e.pos=copy(prev) end
                notice(s,nil,"Петля  /  Снова тот же поворот…")
            end
            return
        end
    end
end
function M.forces(c,k,pos,dt)
    local d=dist(c,pos)
    if d>=M.types[k][3] or abs(c.z-pos.z)>=490 then return end
    if k==5 and d>60 then
        local f=math.min(1,(M.types[k][3]-d)/760)*dt*535/d
        c.fx=(pos.x-c.x)*f;c.fy=(pos.y-c.y)*f
    elseif k==10 then c.lighten=min(.48,(M.types[k][3]-d)/1400) end
end
local function fields(s,env,e,c,dt)
    local k=e.kind
    local d=dist(c,e.pos)
    local inside=d<M.types[k][3] and abs(c.z-e.pos.z)<490
    if k==4 and inside and not e.attached and not c.electric then e.attached=c.id;e.bite=s.time end
    if k==4 and e.attached==c.id then
        e.pos=offset(c,-161,106,-6);e.flags=1
        for _,p in ipairs(env.players) do
            local can=c.speed<40 and not p.seat and sees(env,p,e.pos,26,225)
            if can then e.prompt=p.id end
            if held(e,p,dt,can)>=.85 then e.done=true;notice(s,nil,"Пиявка снята");return end
        end
        e.fast=c.speed>1890 and (e.fast or 0)+dt or 0
        if e.fast>2 or s.time-e.bite>22 then e.done=true;return end
        c.fuelLoss=.235*dt
    elseif inside and s.time-e.born>1 then
        if k==3 then c.jam=true;c.drain=c.drain+.24*dt
        elseif k==5 or k==10 then M.forces(c,k,e.pos,dt)
        elseif k==7 then
            local a=e.contact[c.id] or {total=0,next=0};e.contact[c.id]=a
            if s.time>=a.next and a.total<12 then
                c.rust=min(1.5,12-a.total);a.total=a.total+c.rust;a.next=s.time+.8
            end
        elseif k==8 then loop(s,env,e,c)
        end
    end
end
function M.tick(s,env,dt)
    s.time=s.time+dt
    learn(s,env,dt)
    for _,c in ipairs(env.cars) do
        c.drain,c.fuelLoss,c.rust,c.fx,c.fy,c.lighten,c.shield,c.jam=0,0,0,0,0,0,false,false
    end
    if not s.event and s.time>=s.next then spawn(s,env) end
    local e=s.event
    if not e then return end
    local c=find(env.cars,e.car)
    local k=e.kind
    if not c or (e.attached and not find(env.cars,e.attached)) then e.done=true end
    e.prompt=nil
    if not e.done then
        if k==1 or k==6 then
            for _,v in ipairs(env.cars) do
                if v.power>.02 and v.speed<65 and (dist(v,e.pos)<1850 or dist(v,e.anchor)<3700) then
                    v.shield=true;v.drain=v.drain+.062*dt
                end
            end
        end
        if e.after then
            changeRoad(s,env,e,dt)
            if not e.lock and e.hidden>.7 then s.event=nil;s.next=s.time+9+random(s,12) end
            return
        end
        if k==1 then watcher(s,env,e,dt)
        elseif k==2 then double(s,env,e,dt,c)
        elseif k==6 then changeRoad(s,env,e,dt)
        elseif k==9 then
            local node=past(s.wheels[c.id],s.time-2.55)
            if node then e.pos=copy(node) else e.flags=128 end
            if node then e.flags=0 end
        else for _,v in ipairs(env.cars) do fields(s,env,e,v,dt) end end
        local distant=true
        for _,p in ipairs(env.players)do
            if dist(p,e.pos)<14900 or e.road~=0 and dist(p,e.anchor)<14900 then distant=false;break end
        end
        e.far=distant and (e.far or 0)+dt or 0
        if s.time>e.untilTime or (e.far>2.5 and not env.blind) then
            local locked=(k==6 or k==1) and (e.lock or observed(env,e.anchor) or observed(env,offset(e.anchor,1700,e.road*600,90)))
            if not locked and not (k==1 and observed(env,offset(e.pos,0,0,130))) then e.done=true end
        end
    end
    if e.done and k==1 and e.road~=0 and c then
        e.after=true;e.done=nil;e.flags=128;e.prompt=nil;e.hidden=0;e.shift=math.huge
    elseif e.done then
        s.event=nil;s.next=s.time+9+random(s,12)
    end
end
return M
