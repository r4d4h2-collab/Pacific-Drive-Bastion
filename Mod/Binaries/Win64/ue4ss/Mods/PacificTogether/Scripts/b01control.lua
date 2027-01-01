local Bank=require("b01bank")
-- Bastion B-01. Host-owned switches and dynamics. The old file format keeps charge as a percentage.
local Lids=require("b01hatch")
local Parts=require("b01parts")
local D={radii={40,80,120},rates={.1,.4,1.2}}
-- One calibration for the driver, camera, wheel and interaction rays (centimetres).
-- The mesh origin lies 434 cm behind the nose and 72 cm above ground.
D.eye={x=166,y=-54,z=176,yaw=6,pitch=-8}
D.driver={x=179,y=D.eye.y,z=91}
D.columnLift=7.5
D.swing=.38
local abs,min,max=math.abs,math.min,math.max
local function limit(x,a,b)return max(a,min(b,x))end
local keys={"key","drive","lights","beam","wipers","field","radio","lamp","wash","horn","running","pushing"}
local allowed={mode=true,next=true,prev=true,volup=true,voldown=true}
for i=1,10 do allowed[keys[i]]=true end
function D.init(s)
    if not s.b01 then s.b01={mode=2,power=0,seq=0} end
    return s.b01
end
local function cancel(d)
    d.startToken,d.startCS,d.startTime=nil,nil,nil
end
function D.leave(s)
    local d=D.init(s)
    -- A seat transition releases momentary controls only. Detents belong to the truck.
    d.horn=false;d.wash=false;d.hornEnd=0;d.washEnd=0
    d.nextCommand=nil;cancel(d)
end
function D.park(s)
    D.leave(s);Lids.reset(s)
    local d=D.init(s)
    d.key,d.drive,d.running=false,false,false
    s.shaftHp,s.motorFlow,s.rpm,s.boost=0,0,0,0
end
function D.stop(s)
    if s then s.b01=nil end
end
function D.intact(s,i)
    local spec=(s.gear or {})[i]
    return spec and spec~="-" and (tonumber(spec:match(":h([%d%.eE+%-]+)")) or 1)>0
end
local function supply(s)
    local electric=s.engine=="Riteg" or s.engine=="Electric" or s.engine=="Pulse"
    return Parts.power(s) and ((electric and s.battery>0) or (not electric and s.fuel>0 and Parts.fixed(s,41)>0))
end
local function ready(s)
    return not s.tripped and not s.jammed and s.battery>=.125 and (s.power or 0)>0 and supply(s)
end
-- The driver requests one draw per press. Only the host chooses a duration
-- and commits ignition. Nothing is debited while cranking.
function D.starter(s,msg,t)
    local action,num=msg:match("^key:(%a+):([1-9]%d?)$")
    local token=tonumber(num)
    if not token or token>63 then return false end
    local d=D.init(s)
    if action=="down" then
        if d.startToken or d.key or not ready(s) then return false end
        d.startToken,d.startTime=token,t
        local cs=math.random(50,150)
        if cs==d.lastCS then cs=50+(cs-50+math.random(1,100))%101 end
        d.startCS,d.lastCS=cs,cs
        return true
    end
    if d.startToken~=token then return false end
    if action=="cancel" then cancel(d);return true end
    if action~="run" or t-d.startTime+.00001<d.startCS*.01 then return false end
    local expired=t-d.startTime>4
    cancel(d)
    if expired or d.key or not ready(s) then return false end
    d.nextCommand=nil
    return D.command(s,"key",t)
end
function D.command(s,k,t,radio)
    if not allowed[k] then return false end
    local d=D.init(s)
    if t<(d.nextCommand or 0) then return false end
    d.nextCommand=t+.115
    local power=s.battery>0 and not s.tripped and Parts.power(s)
    if k=="drive" then
        -- P cuts throttle and engages the normal braking model, even at speed.
        -- Never zero velocity here. Returning to D releases the brake.
        d.drive=not d.drive
        if not d.drive and s.lim and s.lim.on then s.lim.landing=true end
    elseif k=="key" then
        cancel(d)
        if d.key and s.lim and s.lim.on then s.lim.landing=true;return false end
        if not d.key then
            if not ready(s) then return false end
            Bank.flow(s,-.25)
        end
        d.key=not d.key
    elseif k=="mode" then d.mode=d.mode%3+1
    elseif k=="radio" or k=="next" or k=="prev" or k=="volup" or k=="voldown" then
        if not power or not radio then return false end
        local ok,state=pcall(radio,k)
        if not ok or state==nil then return false end
        d.radio=state
    elseif k=="wash" or k=="horn" then
        if not power then return false end
        d[k.."End"]=t+(k=="wash" and 2.4 or .45);d[k]=true
    else
        if not d[k] and (not power or (k=="field" and Parts.fixed(s,40)<=0)) then return false end
        d[k]=not d[k]
        if k=="beam" and d.beam then d.lights=true end
        if k=="lights" and not d.lights then d.beam=false end
    end
    return true
end
function D.input(s,k)
    local d=D.init(s)
    return {gas=d.drive and d.key and (k.gas or 0) or 0,turn=k.turn or 0,
        brake=not d.drive or k.brake or (not d.key and (k.gas or 0)*(s.v or 0)<0),park=not d.drive or k.park,ignition=d.key==true}
end
function D.update(s,t,dt)
    local d=D.init(s)
    if d.startToken and (not ready(s) or t-d.startTime>4) then cancel(d) end
    d.horn=t<(d.hornEnd or 0);d.wash=t<(d.washEnd or 0)
    if (s.power or 0)<=0 or not supply(s) then d.key=false end
    d.running=d.key and (s.rpm or 0)>0 or false
    local rate=(d.lights and (d.beam and .096 or .056) or 0)+(d.lamp and .012 or 0)
        +((d.wipers or d.wash) and .024 or 0)+(d.radio and .014 or 0)+(d.horn and .06 or 0)
    if s.tripped or Parts.fixed(s,40)<=0 or s.battery<=0 or not Parts.power(s) then d.field=false end
    local prior=d.power
    d.power=limit(prior+dt*(d.field and .5 or -1/1.5),0,1)
    local cost=rate*dt
    if d.field then cost=cost+D.rates[d.mode]*max(0,dt-2*(1-prior)) end
    Bank.flow(s,-cost)
    if s.battery<=0 or s.tripped then
        for i=3,10 do d[keys[i]]=false end
        d.hornEnd=0;d.washEnd=0
    end
    if Parts.fixed(s,40)<=0 or s.battery<=0 or not Parts.power(s) or s.tripped then d.power=0 end
    d.pushing=false
    return d.power*D.radii[d.mode]
end
-- Extend negotiated bay4 state with bounded integers only. Sequence/world checks stay in bay2.
function D.encode(s,doors,lids,starter)
    local d=D.init(s);local mask=0
    for i,k in ipairs(keys) do if d[k] then mask=mask|(1<<(i-1)) end end
    if doors then mask=mask+(d.left and 4096 or 0)+(d.right and 8192 or 0) end
    if lids then
        for _,q in ipairs(Lids.list) do if d[q.id] then mask=mask+q.bit end end
    end
    -- Low 18 bits retain all switches and hatches. The optional upper
    -- bits encode a 6-bit request id and a 7-bit duration code.
    if starter and d.startToken then
        mask=mask | (d.startToken<<25) | ((d.startCS-49)<<18)
    end
    return string.format(",%d,%d,%d",mask,d.mode,math.floor(d.power*1000+.5))
end
function D.decode(a)
    local bits,mode,level=a.b01bits,a.b01mode,a.b01power
    if not bits or not mode or not level or bits%1~=0 or mode%1~=0 or level%1~=0 or
       bits<0 or bits>2147483647 or mode<1 or mode>3 or level<0 or level>1000 then return false end
    local d={mode=mode,power=level/1000,left=(bits & 4096)~=0,right=(bits & 8192)~=0}
    for i,k in ipairs(keys) do d[k]=(bits & (1<<(i-1)))~=0 end
    for _,q in ipairs(Lids.list) do d[q.id]=(bits & q.bit)~=0 end
    if bits>262143 then
        local token,cs=bits>>25,((bits>>18)&127)+49
        if d.key or token<1 or cs<50 or cs>150 then return false end
        d.startToken,d.startCS=token,cs
    end
    a.b01=d
    return true
end
function D.angles(a)
    local d=D.init(a)
    local temp=a.temp or 22
    return {Speed_needle=256*limit(abs(a.v or 0)*.036/160,0,1),
        RPM_needle=256*limit((a.rpm or 0)/8000,0,1),
        Fuel_needle=-94+1.2*limit(a.fuel or 0,0,100),
        Coolant_needle=-13+120*limit((temp-20)/110,0,1),
        Steering_wheel=154*limit(a.wheelAngle or 0,-1,1),
        Ignition_key=d.startToken and 83 or d.key and 63 or 0,LIM_Radius=(d.mode-2)*48}
end
function D.warn(a,s)
    s=s or a
    local d=D.init(a)
    if not Parts.power(s) then return "ОТКАЗ БАТАРЕЙ" end
    if Parts.fixed(s,40)<=0 then return "ОБРЫВ КАТУШКИ" end
    if Parts.fixed(s,41)<=0 and not a.batteryDrive then return "ОТКАЗ БАКА" end
    if s.gear and not D.intact(s,5) then return "НЕТ ДВИГАТЕЛЯ" end
    if a.tripped or a.trip==1 then return "ПРЕДОХРАНИТЕЛЬ" end
    if a.jammed or a.jam==1 then return "ДВИГАТЕЛЬ • КЛИН" end
    if (a.temp or 22)>110 then return "ПЕРЕГРЕВ" end
    if (a.fluid or 100)<=20 then return "АНТИФРИЗ" end
    if (a.battery or 100)<8 then return "ЗАРЯД АКБ" end
    if (a.fuel or 100)<10 and not a.batteryDrive then return "МАЛО ТОПЛИВА" end
    if d.key and not d.running then return "НЕТ ЗАПУСКА" end
    return ""
end
function D.timer(a)
    local d=D.init(a)
    local sec=math.ceil(2*a.battery/D.rates[d.mode])
    return string.format("%02d:%02d",sec//60,sec%60)
end
function D.gear(a)
    if not D.init(a).drive then return "P" end
    return (a.v or 0)<-1 and "R" or "D"..(a.trans or 1)
end
-- Positions in centimetres, converted from the original mesh origins. Back bogies use the original two rear service slots.
local points={[5]={339,0,83},[6]={348,0,125},[7]={321,-119,65},[8]={321,119,65},[9]={-247,-122,63},[10]={-247,122,63},
 [11]={-426,0,105},[12]={202,-116,105},[13]={202,116,105},[14]={19,-126,6},[15]={19,126,6},
 [16]={422,0,9},[17]={-422,0,9},[18]={405,-92,68},[19]={405,92,68},
 [20]={323,-124,-14},[21]={323,124,-14},[22]={-252,-122,-14},[23]={-252,122,-14}}
function D.point(i,x,y,z)
    local p=points[i]
    if p then return p[1],p[2],p[3] end
    return 339+(x-204)*1.12,y*1.1,z+53
end
local zones={
 {"key","Зажигание",204,93,193,5,7},{"beam","Дальний свет",203,98.75,204,1.92,5},
 {"lights","Фары",203,94.89,204,1.92,5},{"wipers","Дворники",203,91.03,204,1.92,5},
 {"wash","Омыватель",203,87.17,204,1.92,5},{"horn","Клаксон",230,54,197+D.columnLift,6,6},
 {"drive","Селектор P / D",234,0,182,6,7},{"mode","Радиус поля",216,11.6,178.46,5.6,6.1},
 {"field","Стабилизатор",215,-1,179.54,6.6,6.1},{"lamp","Свет в кабине",214,-13.21,179,4.7,6},
 {"radio","Радио",201,-38.14,174.38,4,5},{"prev","Назад",201,-44.3,174,2,4},
 {"next","Вперёд",201,-47.64,174,1.67,4},{"voldown","Тише",201,-54.32,174,2.4,4},
 {"volup","Громче",201,-57.66,174,1.67,4},{"next","Следующая станция",201,-63.86,174,4,6},
 {"map","АРК • карта",205,-1,209.6,20,15},{"page","АРК • диагностика",208,-24,208,2.25,12},
 {"lamp","Подсветка",208,-12,228,7,2.4}}
D.zones=zones
function D.focus(yaw,pitch)
    local h=math.rad(yaw);local r=math.rad(pitch)
    if math.cos(h)<=.1 then return end
    if yaw>46 and yaw<65 then
        local m=require("b01monitor")
        local k=math.rad(m.yaw)
        local c,s=math.cos(k),math.sin(k)
        local dx,dy=m.x-D.eye.x,m.y-D.eye.y
        local t=(dx*c+dy*s)/math.cos(h-k)
        local u=t*math.sin(h-k)+dx*s-dy*c
        local v=D.eye.z+t*math.tan(r)-m.z
        if abs(u)<=18.5 and abs(v)<=14.8 then return "monitor","Б-01 • состояние узлов" end
    end
    for _,q in ipairs(zones) do
        local x=434-D.eye.x-q[3]
        if abs(-D.eye.y-x*math.tan(h)-q[4])<=q[6] and abs(72+D.eye.z+x*math.tan(r)/math.cos(h)-q[5])<=q[7] then return q[1],q[2] end
    end
end
return D
