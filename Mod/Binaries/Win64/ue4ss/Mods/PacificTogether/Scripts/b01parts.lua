-- Raw :h tags have native hit points. The monitor and service cards use percentages.
-- Fixed equipment never occupies an inventory slot. IDs >=40 are local to B-01.
local M={}
local maximum={
    IA_Attach_Body_Panel_Steel_Regen=80,IA_Attach_Body_Door_Steel_Regen=80,
    IA_Attach_Engine_GMan1=500,IA_Attach_Engine_GAut1=500,IA_Attach_Engine_GSpt1=500,IA_Attach_Engine_GTrl1=500,IA_Attach_Engine_DLock=500,IA_Attach_Engine_SCoil=500,IA_Attach_Engine_SLift=500,IA_Attach_Engine_SPneu=500,IA_Attach_Engine_SLim4=500,IA_Attach_Engine_SDamp=500,IA_Attach_Engine_BDisc=500,IA_Attach_Engine_BPads=500,IA_Attach_Engine_EFuse=500,IA_Attach_Engine_Lube1=500,IA_Attach_Engine_Blow1=500,IA_Attach_Engine_Hyb01=500,IA_Attach_Engine_Stm01=500,IA_Attach_Engine_HtwoO=500,IA_Attach_Engine_Coal1=500,
    IA_Attach_Engine_Boost=500,
    IA_Attach_Engine_Dizel=400,
    IA_Attach_Engine_Rotor=500,
    IA_Attach_Engine_Turbe=600,
    IA_Attach_Engine_Pulse=500,
    IA_Attach_Engine_Riteg=500,
    IA_Attach_Engine_AxFwd=500,
    IA_Attach_Engine_Rad01=500,IA_Attach_Engine_Rad02=500,IA_Attach_Engine_Int01=500,IA_Attach_Engine_Int02=500,
    IA_Attach_Engine_AxAwd=500,
    IA_Attach_Engine_AxVar=500,
    IA_Attach_Engine_AxRwd=500,
    IA_Attach_Engine_SuperTurbo=600,
    IA_Attach_Engine_Speed=500,
    IA_Attach_Engine_Electric=500,
    IA_Attach_Engine_Basic=400,
    IA_Attach_Wheel_Water=250,
    IA_Attach_Wheel_Spare=125,
    IA_Attach_Wheel_ResistFlat=250,
    IA_Attach_Wheel_Offroad=250,
    IA_Attach_Wheel_Basic=175,
    IA_Attach_Wheel_Adaptive=300,
    IA_Attach_Body_Panel_Steel_Resist_Radiation=60,
    IA_Attach_Body_Panel_Steel_Resist_Electric=60,
    IA_Attach_Body_Panel_Steel_Resist_Acid=60,
    IA_Attach_Body_Panel_Steel_Resist_Physical=65,
    IA_Attach_Body_Panel_Steel_Double=55,
    IA_Attach_Body_Panel_Steel_Basic=40,
    IA_Attach_Body_Panel_Junk=30,
    IA_Attach_Body_Panel_Titanium_Resist_Radiation=90,
    IA_Attach_Body_Panel_Titanium_Resist_Electric=90,
    IA_Attach_Body_Panel_Titanium_Resist_Acid=90,
    IA_Attach_Body_Panel_Titanium_Resist_Physical=90,
    IA_Attach_Body_Panel_Titanium_Double=120,
    IA_Attach_Body_Panel_Titanium_Basic=60,
    IA_Attach_Body_Door_Steel_Resist_Radiation=60,
    IA_Attach_Body_Door_Steel_Resist_Electric=60,
    IA_Attach_Body_Door_Steel_Resist_Acid=60,
    IA_Attach_Body_Door_Steel_Resist_Physical=65,
    IA_Attach_Body_Door_Steel_Double=55,
    IA_Attach_Body_Door_Steel_Basic=40,
    IA_Attach_Body_Door_Junk=30,
    IA_Attach_Body_Door_Titanium_Resist_Radiation=90,
    IA_Attach_Body_Door_Titanium_Resist_Electric=90,
    IA_Attach_Body_Door_Titanium_Resist_Physical=90,
    IA_Attach_Body_Door_Titanium_Resist_Acid=90,
    IA_Attach_Body_Door_Titanium_Double=120,
    IA_Attach_Body_Door_Titanium_Basic=60,
    IA_Attach_Body_Bumper_Resist_Radiation=60,
    IA_Attach_Body_Bumper_Resist_Electric=60,
    IA_Attach_Body_Bumper_Resist_Acid=60,
    IA_Attach_Body_Bumper_Junk=45,
    IA_Attach_Body_Bumper_Basic=50,
    IA_Attach_Body_Bumper_Resist_Physical=75,
    IA_Attach_Body_Bumper_Basic2=60,
    IA_Attach_Body_Bumper_Absorb=90,
    IA_Attach_Body_Bumper_Magnet=50,
    IA_Attach_Headlight_Spare=35,
    IA_Attach_Headlight_Bright=60,
    IA_Attach_Headlight_Basic=50,
    IA_Attach_Headlight_ElectricResist=60,
    IA_Attach_Headlight_PhysResist=60,
}

M.maximum=maximum
M.names={}
for i,name in ipairs({
 "Двигатель","Капот","Левое крыло","Правое крыло","Щиток слева","Щиток справа","Задняя шторка",
 "Дверь слева","Дверь справа","Створки бака","Крышка АКБ","Бампер перед.","Бампер зад.",
 "Левая фара","Правая фара","Лев. переднее","Пр. переднее","Лев. тележка","Пр. тележка",
 "Турбина","Привод","Радиатор","Интеркулер","Коробка","Дифференциал","Подвеска"
}) do M.names[i+4]=name end
for i,name in ipairs({
 "Диски","Колодки","Предохранитель","Смазка","Компрессор","Установка","Водяной бак","Топка",
 "Катушка ЛИМ","Топл. бак","АКБ 1","АКБ 2","АКБ 3","АКБ 4",
 "ЛИМ пер. лев.","ЛИМ пер. прав.","ЛИМ зад. лев.","ЛИМ зад. прав."
}) do M.names[i+31]=name end
function M.max(spec)
    return spec and maximum[spec:match("/(IA_[%w_]+)")]
end
function M.raw(spec)
    if not spec or spec=="-" then return 0 end
    return tonumber(spec:match(":h([^:]+)")) or M.max(spec) or 100
end
function M.set(spec,h)
    local tag=string.format(":h%.5f",math.max(0,h))
    return spec:find(":h",1,true) and spec:gsub(":h[^:]+",tag) or spec..tag
end
function M.fixed(s,i)
    return s.fixed and s.fixed[i] or 100
end
function M.power(s)
    if not s.fixed then return true end
    for i=42,45 do if M.fixed(s,i)>0 then return true end end
    return false
end
function M.read(s,i)
    if i>=46 then
        local kit=s.gear and s.gear[30]
        if not kit or not kit:find("/IA_Attach_Engine_SLim4",1,true) then return nil end
        return s.pods and s.pods[i-45] or M.raw(kit)/5
    elseif i>=40 then return M.fixed(s,i) end
    local spec=s.gear and s.gear[i]
    if not spec or spec=="-" then return nil end
    local h=M.raw(spec)*100/(M.max(spec) or 100)
    if i>=28 and s.sourceSpec and s.sourceSpec[i-27]==spec then h=s["h"..(i-27)] or h end
    return math.max(0,math.min(100,h))
end
function M.pct(s,i)
    local h=M.read(s,i)
    if not h then return -1 end
    return h<=0 and 0 or h>=99.999 and 100 or math.min(99,math.ceil(h))
end
-- The secondary vehicle's otherwise empty L4 profile field. Old readers ignore it.
function M.pack(s)
    if not s.fixed then return "" end
    local v={}
    for i=40,45 do v[#v+1]=math.floor(M.fixed(s,i)*100+.5) end
    return table.concat(v,",")
end
function M.unpack(str)
    if not str or str=="" or str=="-" then return nil end
    if #str>35 then return false end
    local v,n={},40
    for num in (str..","):gmatch("([^,]*),") do
        if n>45 or not num:match("^%d+$") or tonumber(num)>10000 then return false end
        v[n]=tonumber(num)/100;n=n+1
    end
    if n~=46 then return false end
    return v
end
return M
