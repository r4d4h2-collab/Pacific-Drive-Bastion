local U=require("UEHelpers")
local pages=require("catalog")
local ui,cat,pos,busy=nil,1,1,false
local pressedAt
local HOLD=.5
local PAGE_ROWS=7
local function valid(x) return x and x:IsValid() and not x:HasAnyInternalFlags(EInternalObjectFlags.PendingKill) end
local function close()
    local u=ui;ui=nil;pressedAt=nil
    if u and valid(u.w) then u.w:RemoveFromParent() end
end
local cream={R=.883,G=.915,B=.646,A=1}
local muted={R=.53,G=.56,B=.36,A=1}
local ink={R=.008,G=.011,B=.009,A=1}
local amber={R=.98,G=.49,B=.084,A=1}
local function paint(t,c) t:SetColorAndOpacity({SpecifiedColor=c,ColorUseRule=0}) end
local function meter(v)
    local w=math.max(0,math.min(1,v))
    ui.fill:SetWidthOverride(432*w)
    ui.strip:SetVisibility(w>0 and 3 or 1)
end
local blueprints={
  ["IA_Attach_Engine_Coal1"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-19.ZE-NXT-19",{{"Установка","Под капотом"},{"Сторона","Водитель"},{"Ресурс","500"},{"Эффект","Топливо котла"},{"Энергия", "1 кЛИМ"}}},
  ["IA_Attach_Engine_HtwoO"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-18.ZE-NXT-18",{{"Установка","Под капотом"},{"Сторона","Водитель"},{"Ресурс","500"},{"Эффект","Питание котла"},{"Энергия", "1 кЛИМ"}}},
  ["IA_Attach_Engine_Stm01"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-17.ZE-NXT-17",{{"Установка","Под капотом"},{"Сторона","Водитель"},{"Ресурс","500"},{"Эффект","Вода + уголь"},{"Энергия", "4 кЛИМ"}}},
  ["IA_Attach_Engine_Hyb01"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-16.ZE-NXT-16",{{"Установка","Под капотом"},{"Сторона","Водитель"},{"Ресурс","500"},{"Эффект","Бензин / АКБ"},{"Энергия", "5 кЛИМ"}}},
  ["IA_Attach_Engine_Blow1"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-15.ZE-NXT-15",{{"Установка","Под капотом"},{"Сторона","Водитель"},{"Ресурс","500"},{"Эффект","До 60 км/ч"},{"Энергия", "4 кЛИМ"}}},
  ["IA_Attach_Engine_Lube1"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-14.ZE-NXT-14",{{"Установка","Под капотом"},{"Сторона","Водитель"},{"Ресурс","500"},{"Эффект","Ресурс по нагрузке"},{"Энергия", "1 кЛИМ"}}},
  ["IA_Attach_Engine_EFuse"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-13.ZE-NXT-13",{{"Установка","Под капотом"},{"Сторона","Водитель"},{"Ресурс","500"},{"Эффект","Защита цепей"},{"Энергия", "1 кЛИМ"}}},
  ["IA_Attach_Engine_BPads"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-12.ZE-NXT-12",{{"Установка","Под капотом"},{"Сторона","Пассажир"},{"Ресурс","500"},{"Эффект","Термостойкие"},{"Энергия", "2 кЛИМ"}}},
  ["IA_Attach_Engine_BDisc"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-11.ZE-NXT-11",{{"Установка","Под капотом"},{"Сторона","Пассажир"},{"Ресурс","500"},{"Эффект","Тормоза +26%"},{"Энергия", "2 кЛИМ"}}},
  ["IA_Attach_Engine_SLim4"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-10.ZE-NXT-10",{{"Установка","Под капотом"},{"Сторона","Пассажир"},{"Ресурс","500"},{"Эффект","End · полёт, Home · высота"},{"Энергия","7 кЛИМ"}}},
  ["IA_Attach_Engine_SDamp"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-09.ZE-NXT-09",{{"Установка","Под капотом"},{"Сторона","Пассажир"},{"Ресурс","500"},{"Эффект","Гашение качки"},{"Энергия", "3 кЛИМ"}}},
  ["IA_Attach_Engine_SPneu"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-08.ZE-NXT-08",{{"Установка","Под капотом"},{"Сторона","Пассажир"},{"Ресурс","500"},{"Эффект","Три высоты"},{"Энергия", "5 кЛИМ"}}},
  ["IA_Attach_Engine_SLift"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-07.ZE-NXT-07",{{"Установка","Под капотом"},{"Сторона","Пассажир"},{"Ресурс","500"},{"Эффект","Подъём 10 см"},{"Энергия", "3 кЛИМ"}}},
  ["IA_Attach_Engine_SCoil"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-06.ZE-NXT-06",{{"Установка","Под капотом"},{"Сторона","Пассажир"},{"Ресурс","500"},{"Эффект","Регулируемые"},{"Энергия", "2 кЛИМ"}}},
  ["IA_Attach_Engine_DLock"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-05.ZE-NXT-05",{{"Установка","Под капотом"},{"Сторона","Пассажир"},{"Ресурс","500"},{"Эффект","До 55 км/ч"},{"Энергия", "3 кЛИМ"}}},
  ["IA_Attach_Engine_GTrl1"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-04.ZE-NXT-04",{{"Установка","Под капотом"},{"Сторона","Пассажир"},{"Ресурс","500"},{"Эффект","Тяга до +38%"},{"Энергия", "4 кЛИМ"}}},
  ["IA_Attach_Engine_GSpt1"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-03.ZE-NXT-03",{{"Установка","Под капотом"},{"Сторона","Пассажир"},{"Ресурс","500"},{"Эффект","Разгон до +24%"},{"Энергия", "4 кЛИМ"}}},
  ["IA_Attach_Engine_GAut1"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-02.ZE-NXT-02",{{"Установка","Под капотом"},{"Сторона","Пассажир"},{"Ресурс","500"},{"Эффект","Экономия до 12%"},{"Энергия", "2 кЛИМ"}}},
  ["IA_Attach_Engine_GMan1"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-NXT-01.ZE-NXT-01",{{"Установка","Под капотом"},{"Сторона","Пассажир"},{"Ресурс","500"},{"Эффект","Пять передач"},{"Энергия", "1 кЛИМ"}}},
  ["IA_Attach_Engine_Frost"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-CLD-05.ZE-CLD-05",{{"Объём","5 л"},{"Подача","1 л/с"},{"Назначение","Радиатор Р-1 / Р-2"},{"Долив","Удерживай ЛКМ"},{"Шкала","Остаток жидкости"}}},
  ["IA_Attach_Engine_Rad01"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-CLD-01.ZE-CLD-01",{{"Установка","Под капотом"},{"Прочность","500"},{"Контур","Двигатель"},{"Ступень","I"},{"Монтаж","Заглуши мотор"}}},
  ["IA_Attach_Engine_Int01"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-CLD-02.ZE-CLD-02",{{"Установка","Под капотом"},{"Прочность","500"},{"Контур","Воздух Т-9"},{"Ступень","I"},{"Монтаж","Заглуши мотор"}}},
  ["IA_Attach_Engine_Rad02"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-CLD-03.ZE-CLD-03",{{"Установка","Под капотом"},{"Прочность","500"},{"Контур","Двигатель"},{"Ступень","II"},{"Монтаж","Заглуши мотор"}}},
  ["IA_Attach_Engine_Int02"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-CLD-04.ZE-CLD-04",{{"Установка","Под капотом"},{"Прочность","500"},{"Контур","Воздух Т-9"},{"Ступень","II"},{"Монтаж","Заглуши мотор"}}},

  ["IA_Attach_Engine_Boost"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-MTR-05.ZE-MTR-05",{{"Установка","На двигателе"},{"Прочность","500"},{"Назначение","Наддув"},{"Бонус к тяге","+15–40%"},{"Доп. расход","По нагрузке"},{"Монтаж","1,5 с"},{"Демонтаж","1,2 с"}},""},
  ["IA_Attach_Engine_Dizel"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-MTR-01.ZE-MTR-01",{{"Установка","Моторный отсек"},{"Прочность","400"},{"Мощность","210 л. с."},{"Пик тяги","до 35 км/ч"},{"Топливо при пике","0,079 ед./с"},{"С Т-9","0,091 ед./с"},{"Наддув","до +35%"}},""},
  ["IA_Attach_Engine_Rotor"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-MTR-02.ZE-MTR-02",{{"Установка","Моторный отсек"},{"Прочность","500"},{"Мощность","300 л. с."},{"Пик тяги","68 км/ч"},{"Топливо при пике","0,124 ед./с"},{"С Т-9","0,147 ед./с"},{"Наддув","до +40%"}},""},
  ["IA_Attach_Engine_Turbe"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-MTR-03.ZE-MTR-03",{{"Установка","Моторный отсек"},{"Прочность","600"},{"Мощность","450 л. с."},{"Пик тяги","80 км/ч"},{"Топливо при пике","0,166 ед./с"},{"С Т-9","0,182 ед./с"},{"Наддув","до +22%"}},""},
  ["IA_Attach_Engine_Pulse"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-MTR-04.ZE-MTR-04",{{"Установка","Моторный отсек"},{"Прочность","500"},{"Мощность","280 л. с."},{"Импульс","420 л. с."},{"АКБ при пике","0,748 ед./с"},{"С Т-9","0,798 ед./с"},{"Наддув","до +15%"}},""},
  ["IA_Attach_Engine_Riteg"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-MTR-06.ZE-MTR-06",{{"Установка","Моторный отсек"},{"Прочность","500"},{"Мощность","260 л. с."},{"В буре","380 л. с."},{"АКБ при пике","0,621 ед./с"},{"С Т-9","0,681 ед./с"},{"Наддув","до +20%"}},""},
  ["IA_Attach_Engine_AxFwd"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-AXL-01.ZE-AXL-01",{{"Установка","Модуль привода"},{"Прочность","500"},{"Ведущая ось","Передняя"},{"Режим","Постоянный"},{"Монтаж","1,5 с"},{"Демонтаж","1,2 с"}},""},
  ["IA_Attach_Engine_AxAwd"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-AXL-02.ZE-AXL-02",{{"Установка","Модуль привода"},{"Прочность","500"},{"Ведущие оси","Обе"},{"Режим","Постоянный"},{"Монтаж","1,5 с"},{"Демонтаж","1,2 с"}},""},
  ["IA_Attach_Engine_AxVar"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-AXL-03.ZE-AXL-03",{{"Установка","Модуль привода"},{"Прочность","500"},{"Ведущие оси","По сцеплению"},{"Режим","АВТО"},{"Монтаж","1,5 с"},{"Демонтаж","1,2 с"}},""},
  ["IA_Attach_Engine_AxRwd"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ZE-AXL-04.ZE-AXL-04",{{"Установка","Модуль привода"},{"Прочность","500"},{"Ведущая ось","Задняя"},{"Режим","Постоянный"},{"Монтаж","1,5 с"},{"Демонтаж","1,2 с"}},""},
  ["IA_Attach_Engine_SuperTurbo"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ENGINE-T3.ENGINE-T3",{{"Установка","Моторный отсек"},{"Прочность","600"},{"Питание","Топливо"},{"В движении","0,143 ед./с"},{"Холостой ход","0,01125 ед./с"}},""},
  ["IA_Attach_Engine_Speed"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ENGINE-T2.ENGINE-T2",{{"Установка","Моторный отсек"},{"Прочность","500"},{"Питание","Топливо"},{"В движении","0,104 ед./с"},{"Холостой ход","0,0105 ед./с"}},""},
  ["IA_Attach_Engine_Electric"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ENGINE-T3-ELECTRIC.ENGINE-T3-ELECTRIC",{{"Установка","Моторный отсек"},{"Прочность","500"},{"Питание","Электричество"},{"В движении","0,6 ед./с"},{"Холостой ход","0,0075 ед./с"}},""},
  ["IA_Attach_Engine_Basic"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ENGINE/ENGINE-BASIC.ENGINE-BASIC",{{"Установка","Моторный отсек"},{"Прочность","400"},{"Питание","Топливо"},{"В движении","0,065 ед./с"},{"Холостой ход","0,005 ед./с"}},""},
  ["IA_Attach_Wheel_Water"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/TIRE/WATER-TIRE.WATER-TIRE",{{"Установка","Колесо"},{"Прочность","250"},{"Профиль","Вода"}},""},
  ["IA_Attach_Wheel_Spare"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/TIRE/SPARE-TIRE.SPARE-TIRE",{{"Установка","Колесо"},{"Прочность","125"},{"Профиль","Аварийная"}},""},
  ["IA_Attach_Wheel_ResistFlat"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/TIRE/PUNCTURE-RESISTANT-TIRE.PUNCTURE-RESISTANT-TIRE",{{"Установка","Колесо"},{"Прочность","250"},{"Профиль","От проколов"},{"Проколы","−50%"}},""},
  ["IA_Attach_Wheel_Offroad"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/TIRE/OFFROAD-TIRE.OFFROAD-TIRE",{{"Установка","Колесо"},{"Прочность","250"},{"Профиль","Бездорожье"}},""},
  ["IA_Attach_Wheel_Basic"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/TIRE/SUMMER-TIRE.SUMMER-TIRE",{{"Установка","Колесо"},{"Прочность","175"},{"Профиль","Асфальт"}},""},
  ["IA_Attach_Wheel_Adaptive"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/TIRE/ADAPTIVE-TIRE.ADAPTIVE-TIRE",{{"Установка","Колесо"},{"Прочность","300"},{"Профиль","Универсальная"}},""},
  ["IA_Attach_Body_Panel_Steel_Resist_Radiation"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/PANEL/RADS-PANEL.RADS-PANEL",{{"Установка","Крыло / капот"},{"Прочность","60"},{"Радиация","−30%"}},""},
  ["IA_Attach_Body_Panel_Steel_Resist_Electric"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/PANEL/ELEC-PANEL.ELEC-PANEL",{{"Установка","Крыло / капот"},{"Прочность","60"},{"Электричество","−25%"}},""},
  ["IA_Attach_Body_Panel_Steel_Resist_Acid"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/PANEL/POISON-PANEL.POISON-PANEL",{{"Установка","Крыло / капот"},{"Прочность","60"},{"Кислота","−25%"}},""},
  ["IA_Attach_Body_Panel_Steel_Resist_Physical"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/PANEL/PHYS-PANEL.PHYS-PANEL",{{"Установка","Крыло / капот"},{"Прочность","65"},{"Взрывы","−20%"},{"Удары","−25%"}},""},
  ["IA_Attach_Body_Panel_Steel_Double"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/PANEL/HEAL-PANEL.HEAL-PANEL",{{"Установка","Крыло / капот"},{"Прочность","55"},{"Взрывы","−10%"},{"Удары","−20%"}},""},
  ["IA_Attach_Body_Panel_Steel_Basic"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/PANEL/STEEL-PANEL.STEEL-PANEL",{{"Установка","Крыло / капот"},{"Прочность","40"},{"Удары","−10%"}},""},
  ["IA_Attach_Body_Panel_Junk"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/PANEL/JUNK-PANEL.JUNK-PANEL",{{"Установка","Крыло / капот"},{"Прочность","30"},{"Удары","−5%"}},""},
  ["IA_Attach_Body_Panel_Titanium_Resist_Radiation"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-PNL-01.ZP-PNL-01",{{"Установка","Крыло / капот"},{"Прочность","90"},{"Материал","Титан"},{"Вариант","Радиация"}},"ТИТАН"},
  ["IA_Attach_Body_Panel_Titanium_Resist_Electric"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-PNL-02.ZP-PNL-02",{{"Установка","Крыло / капот"},{"Прочность","90"},{"Материал","Титан"},{"Вариант","Ток"}},"ТИТАН"},
  ["IA_Attach_Body_Panel_Titanium_Resist_Acid"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-PNL-03.ZP-PNL-03",{{"Установка","Крыло / капот"},{"Прочность","90"},{"Материал","Титан"},{"Вариант","Кислота"}},"ТИТАН"},
  ["IA_Attach_Body_Panel_Titanium_Resist_Physical"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-PNL-04.ZP-PNL-04",{{"Установка","Крыло / капот"},{"Прочность","90"},{"Материал","Титан"},{"Вариант","Удары"}},"ТИТАН"},
  ["IA_Attach_Body_Panel_Titanium_Double"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-PNL-05.ZP-PNL-05",{{"Установка","Крыло / капот"},{"Прочность","120"},{"Материал","Титан"},{"Вариант","Двойной слой"}},"ТИТАН"},
  ["IA_Attach_Body_Panel_Titanium_Basic"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-PNL-06.ZP-PNL-06",{{"Установка","Крыло / капот"},{"Прочность","60"},{"Материал","Титан"},{"Вариант","Стандарт"}},"ТИТАН"},
  ["IA_Attach_Body_Panel_Steel_Regen"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-PNL-07.ZP-PNL-07",{{"Установка","Крыло / капот"},{"Свойство","Саморемонт"},{"Креплений","5"}},"САМОРЕМОНТ"},
  ["IA_Attach_Body_Door_Steel_Resist_Radiation"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/DOOR/LEAD-SHIELD-DOOR.LEAD-SHIELD-DOOR",{{"Установка","Дверь / багажник"},{"Прочность","60"},{"Радиация","−20%"}},""},
  ["IA_Attach_Body_Door_Steel_Resist_Electric"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/DOOR/CAGED-STEEL-DOOR.CAGED-STEEL-DOOR",{{"Установка","Дверь / багажник"},{"Прочность","60"},{"Электричество","−15%"}},""},
  ["IA_Attach_Body_Door_Steel_Resist_Acid"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/DOOR/STEEL-FIBRE-DOOR.STEEL-FIBRE-DOOR",{{"Установка","Дверь / багажник"},{"Прочность","60"},{"Кислота","−15%"}},""},
  ["IA_Attach_Body_Door_Steel_Resist_Physical"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/DOOR/REINFORCED-DOOR.REINFORCED-DOOR",{{"Установка","Дверь / багажник"},{"Прочность","65"},{"Взрывы","−10%"},{"Удары","−15%"}},""},
  ["IA_Attach_Body_Door_Steel_Double"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/DOOR/PLATED-DOOR.PLATED-DOOR",{{"Установка","Дверь / багажник"},{"Прочность","55"},{"Взрывы","−5%"},{"Удары","−10%"}},""},
  ["IA_Attach_Body_Door_Steel_Basic"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/DOOR/STEEL-DOOR.STEEL-DOOR",{{"Установка","Дверь / багажник"},{"Прочность","40"},{"Удары","−5%"}},""},
  ["IA_Attach_Body_Door_Junk"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/DOOR/JUNK-DOOR.JUNK-DOOR",{{"Установка","Дверь / багажник"},{"Прочность","30"},{"Удары","−0%"}},""},
  ["IA_Attach_Body_Door_Titanium_Resist_Radiation"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-DOR-01.ZP-DOR-01",{{"Установка","Дверь / багажник"},{"Прочность","90"},{"Материал","Титан"},{"Вариант","Радиация"}},"ТИТАН"},
  ["IA_Attach_Body_Door_Titanium_Resist_Electric"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-DOR-02.ZP-DOR-02",{{"Установка","Дверь / багажник"},{"Прочность","90"},{"Материал","Титан"},{"Вариант","Ток"}},"ТИТАН"},
  ["IA_Attach_Body_Door_Titanium_Resist_Physical"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-DOR-04.ZP-DOR-04",{{"Установка","Дверь / багажник"},{"Прочность","90"},{"Материал","Титан"},{"Вариант","Удары"}},"ТИТАН"},
  ["IA_Attach_Body_Door_Titanium_Resist_Acid"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-DOR-03.ZP-DOR-03",{{"Установка","Дверь / багажник"},{"Прочность","90"},{"Материал","Титан"},{"Вариант","Кислота"}},"ТИТАН"},
  ["IA_Attach_Body_Door_Titanium_Double"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-DOR-05.ZP-DOR-05",{{"Установка","Дверь / багажник"},{"Прочность","120"},{"Материал","Титан"},{"Вариант","Двойной слой"}},"ТИТАН"},
  ["IA_Attach_Body_Door_Titanium_Basic"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-DOR-06.ZP-DOR-06",{{"Установка","Дверь / багажник"},{"Прочность","60"},{"Материал","Титан"},{"Вариант","Стандарт"}},"ТИТАН"},
  ["IA_Attach_Body_Door_Steel_Regen"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-DOR-07.ZP-DOR-07",{{"Установка","Дверь / багажник"},{"Свойство","Саморемонт"},{"Креплений","5"}},"САМОРЕМОНТ"},
  ["IA_Attach_Body_Bumper_Resist_Radiation"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BUMPER/RADS-BUMPER.RADS-BUMPER",{{"Установка","Бампер"},{"Прочность","60"},{"Радиация","−35%"}},""},
  ["IA_Attach_Body_Bumper_Resist_Electric"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BUMPER/ELE-BUMPER.ELE-BUMPER",{{"Установка","Бампер"},{"Прочность","60"},{"Электричество","−30%"}},""},
  ["IA_Attach_Body_Bumper_Resist_Acid"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BUMPER/ACID-BUMPER.ACID-BUMPER",{{"Установка","Бампер"},{"Прочность","60"},{"Кислота","−30%"}},""},
  ["IA_Attach_Body_Bumper_Junk"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BUMPER/JUNK-BUMPER.JUNK-BUMPER",{{"Установка","Бампер"},{"Прочность","45"},{"Удары","−10%"}},""},
  ["IA_Attach_Body_Bumper_Basic"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BUMPER/STEEL-BUMPER.STEEL-BUMPER",{{"Установка","Бампер"},{"Прочность","50"},{"Удары","−20%"}},""},
  ["IA_Attach_Body_Bumper_Resist_Physical"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BUMPER/PHYS-BUMPER.PHYS-BUMPER",{{"Установка","Бампер"},{"Прочность","75"},{"Взрывы","−25%"},{"Удары","−30%"}},""},
  ["IA_Attach_Body_Bumper_Basic2"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BUMPER/HEAL-BUMPER.HEAL-BUMPER",{{"Установка","Бампер"},{"Прочность","60"},{"Взрывы","−15%"},{"Удары","−25%"}},""},
  ["IA_Attach_Body_Bumper_Absorb"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BUMPER/POWERED-BUMPER.POWERED-BUMPER",{{"Установка","Бампер"},{"Прочность","90"},{"Взрывы","−35%"},{"Удары","−40%"}},""},
  ["IA_Attach_Body_Bumper_Magnet"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BUMPER/MAGNET-BUMPER.MAGNET-BUMPER",{{"Установка","Бампер"},{"Прочность","50"},{"Эффект","Магнитный"}},""},
  ["IA_Attach_Headlight_Spare"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/LIGHT/JUNK-LIGHT.JUNK-LIGHT",{{"Установка","Фара"},{"Прочность","35"},{"Яркость","150"},{"Дальность","12 м"}},""},
  ["IA_Attach_Headlight_Bright"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/LIGHT/BIO-LIGHT.BIO-LIGHT",{{"Установка","Фара"},{"Прочность","60"},{"Яркость","450"},{"Дальность","48 м"}},""},
  ["IA_Attach_Headlight_Basic"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/LIGHT/BASIC-LIGHT.BASIC-LIGHT",{{"Установка","Фара"},{"Прочность","50"},{"Яркость","300"},{"Дальность","24 м"}},""},
  ["IA_Attach_Headlight_ElectricResist"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/LIGHT/ELEC-LIGHT.ELEC-LIGHT",{{"Установка","Фара"},{"Прочность","60"},{"Электричество","−50%"},{"Яркость","300"},{"Дальность","24 м"}},""},
  ["IA_Attach_Headlight_PhysResist"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/LIGHT/PHYS-LIGHT.PHYS-LIGHT",{{"Установка","Фара"},{"Прочность","60"},{"Физический урон","−50%"},{"Яркость","300"},{"Дальность","24 м"}},""},
  ["IA_Attach_Util_Lights_FrontBackFacing"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/LIGHT/ROOF-ARRAY.ROOF-ARRAY",{{"Установка","Крыша"},{"Прочность","150"},{"Яркость","1200"},{"Дальность","28 м"}},""},
  ["IA_Attach_Util_Lights_SideFacing"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/LIGHT/SIDE-LIGHT.SIDE-LIGHT",{{"Установка","Боковая стойка"},{"Прочность","150"},{"Яркость","900"},{"Дальность","20 м"}},""},
  ["IA_Attach_Util_Lights_Aimable"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/LIGHT/ROOF-LIGHT.ROOF-LIGHT",{{"Установка","Крыша"},{"Прочность","150"},{"Яркость","320"},{"Дальность","32 м"}},""},
  ["IA_Attach_Fuel_Basic2"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/FUEL/LARGE-FUEL.LARGE-FUEL",{{"Установка","Заднее сиденье"},{"Прочность","250"},{"Объём бака","50 ед."}},""},
  ["IA_Attach_Fuel_Basic"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/FUEL/SMALL-FUEL.SMALL-FUEL",{{"Установка","Заднее сиденье"},{"Прочность","200"},{"Объём бака","25 ед."}},""},
  ["IA_Attach_Util_FuelSynthesizer"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/GENERATOR/FUEL-GENERATOR.FUEL-GENERATOR",{{"Установка","Боковая стойка"},{"Прочность","150"},{"АКБ за ед. топлива","1,05"},{"Синтез в секунду","0,06"}},""},
  ["IA_Attach_Util_FuelSmall"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/FUEL/SIDE-FUEL.SIDE-FUEL",{{"Установка","Боковая стойка"},{"Прочность","200"},{"Объём бака","15 ед."}},""},
  ["IA_Attach_Util_FuelLarge"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/FUEL/ROOF-FUEL.ROOF-FUEL",{{"Установка","Крыша"},{"Прочность","250"},{"Объём бака","75 ед."}},""},
  ["IA_Attach_Fuel_ResistLeak"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts_-_slots/CC_LEAK-RESIST-FUEL-TANK.CC_LEAK-RESIST-FUEL-TANK",{{"Установка","Заднее сиденье"},{"Прочность","200"},{"Объём бака","20 ед."},{"Кислота","−50%"},{"Физический урон","−50%"},{"Проколы","−50%"}},""},
  ["IA_Attach_Util_FuelSmall2"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-EQP-01.ZP-EQP-01",{{"Установка","Боковая стойка"},{"Объём бака","60 ед."},{"Креплений","4"}},"ОБОРУДОВАНИЕ"},
  ["IA_Attach_Battery_Large"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BATTERY/BATTERY-BIG.BATTERY-BIG",{{"Установка","Заднее сиденье"},{"Прочность","200"},{"Ёмкость АКБ","50 ед."}},""},
  ["IA_Attach_Battery_Basic"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BATTERY/BATTERY.BATTERY",{{"Установка","Заднее сиденье"},{"Прочность","150"},{"Ёмкость АКБ","30 ед."}},""},
  ["IA_Attach_Util_BatteryCharger_Wind"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/GENERATOR/WIND-GENERATOR.WIND-GENERATOR",{{"Установка","Боковая стойка"},{"Прочность","150"},{"Источник","Ветер"},{"Доп. заряд в сек.","0,1"}},""},
  ["IA_Attach_Util_BatteryCharger_Solar"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/GENERATOR/SUN-GENERATOR.SUN-GENERATOR",{{"Установка","Боковая стойка"},{"Прочность","150"},{"Источник","Солнце"},{"Темп зарядки","0,035"}},""},
  ["IA_Attach_Util_BatteryCharger_Rain"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/GENERATOR/RAIN-GENERATOR.RAIN-GENERATOR",{{"Установка","Боковая стойка"},{"Прочность","150"},{"Источник","Дождь"},{"Макс. заряд в сек.","0,135"}},""},
  ["IA_Attach_Util_BatteryCharger_Electric"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/GENERATOR/ELEC-GENERATOR.ELEC-GENERATOR",{{"Установка","Боковая стойка"},{"Прочность","200"},{"Источник","Молния"},{"Множитель урона","0,5"}},""},
  ["IA_Attach_Util_Extra_BatterySmall"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BATTERY/SIDE-BATTERY.SIDE-BATTERY",{{"Установка","Боковая стойка"},{"Прочность","150"},{"Ёмкость АКБ","35 ед."}},""},
  ["IA_Attach_Util_Extra_Battery"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BATTERY/BATTERY-ROOF.BATTERY-ROOF",{{"Установка","Крыша"},{"Прочность","200"},{"Ёмкость АКБ","75 ед."}},""},
  ["IA_Attach_Util_BatteryCharger_Anchor"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/MISC/BATTERY-GOBBLER.BATTERY-GOBBLER",{{"Установка","Боковая стойка"},{"Прочность","150"},{"Источник","Якоря"},{"Заряд за якорь","100"}},""},
  ["IA_Attach_Battery_Resist_Leak"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts_-_slots/CC_SEALED-BATTERY.CC_SEALED-BATTERY",{{"Установка","Заднее сиденье"},{"Прочность","150"},{"Ёмкость АКБ","30 ед."},{"Электричество","−25%"},{"Физический урон","−25%"},{"Проколы","−25%"}},""},
  ["IA_Attach_Battery_QuickCharge"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-EQP-02.ZP-EQP-02",{{"Установка","Заднее сиденье"},{"Прочность","200"},{"Ёмкость АКБ","75 ед."}},"ОБОРУДОВАНИЕ"},
  ["IA_Attach_Util_Storage_Small"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/STORAGE/SIDE-STORAGE.SIDE-STORAGE",{{"Установка","Боковая стойка"},{"Прочность","200"},{"Сетка","7 × 7"},{"Ячеек","49"}},""},
  ["IA_Attach_Util_Storage_Large"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/STORAGE/ROOF-STORAGE.ROOF-STORAGE",{{"Установка","Крыша"},{"Прочность","250"},{"Сетка","14 × 12"},{"Ячеек","168"}},""},
  ["IA_Attach_Util_Ability_PowerGrip"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/TIRE/POWER-GRIP-TIRE.POWER-GRIP-TIRE",{{"Установка","Колесо"},{"Прочность","300"},{"Функция","Усиление сцепления"}},""},
  ["IA_Attach_Util_Ability_TimeWarper"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/MANOUVER/TIME-MANOUVER.TIME-MANOUVER",{{"Установка","Крыша"},{"Прочность","250"},{"АКБ в секунду","1,25"}},""},
  ["IA_Attach_Util_Ability_Shield_Impact"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/SHIELD/BUMP-PHYS-SHIELD.BUMP-PHYS-SHIELD",{{"Установка","Бампер"},{"Прочность","70"},{"АКБ за ед. урона","0,01"},{"АКБ в секунду","0,35"},{"АКБ за запуск","0,25"}},""},
  ["IA_Attach_Util_Ability_ResourceScanner"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/MISC/SCANNER.SCANNER",{{"Установка","Крыша"},{"Прочность","200"},{"АКБ за запуск","3"}},""},
  ["IA_Attach_Util_Ability_BubbleShield"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/SHIELD/ROOF-RAD-SHIELD.ROOF-RAD-SHIELD",{{"Установка","Крыша"},{"Прочность","200"},{"АКБ в секунду","0,1"}},""},
  ["IA_Attach_Util_Ability_Boost"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/MANOUVER/BOOST-MANOUVER.BOOST-MANOUVER",{{"Установка","Бампер"},{"Прочность","50"},{"АКБ в секунду","1,5"},{"АКБ за запуск","0,25"}},""},
  ["IA_Attach_Util_Ability_AntiGravity"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/MANOUVER/GRAVITY-MANOUVER.GRAVITY-MANOUVER",{{"Установка","Крыша"},{"Прочность","250"},{"АКБ в секунду","2,5"}},""},
  ["IA_Attach_Util_Ability_Shield_Bracer"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/SHIELD/PHYS-WAVE-SHIELD.PHYS-WAVE-SHIELD",{{"Установка","Бампер"},{"Прочность","60"},{"АКБ за запуск","2"}},""},
  ["IA_Attach_Util_Ability_Jump"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/MANOUVER/JUMP-MANOUVER.JUMP-MANOUVER",{{"Установка","Заднее сиденье"},{"Прочность","250"},{"АКБ за запуск","1"}},""},
  ["IA_Attach_Util_Ability_Winch"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-EQP-03.ZP-EQP-03",{{"Установка","Передний бампер"},{"Назначение","Буксировка"},{"Креплений","1"}},"ОБОРУДОВАНИЕ"},
  ["IA_Attach_Util_Ability_Juke"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/MANOUVER/SIDE-THRUSTERS-MANOUVER.SIDE-THRUSTERS-MANOUVER",{{"Установка","Боковая стойка"},{"Прочность","200"},{"АКБ за запуск","1,25"},{"Перезарядка","0,85 с"}},""},
  ["IA_Attach_Util_Lifesaver"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/SHIELD/LIFESAVER.LIFESAVER",{{"Установка","Боковая стойка"},{"Прочность","250"},{"Назначение","Защита водителя"}},""},
  ["IA_Attach_Util_CarWarp"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-EQP-04.ZP-EQP-04",{{"Установка","Бампер"},{"Назначение","Перемещение"},{"Креплений","2"}},"ОБОРУДОВАНИЕ"},
  ["IA_Attach_Util_AutomaticGearbox"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/MANOUVER/PARKING-MANOUVER.PARKING-MANOUVER",{{"Установка","Заднее сиденье"},{"Прочность","200"},{"Назначение","Автопарковка"},{"Расход АКБ","0,05"}},""},
  ["IA_Attach_Util_Healer_Impact"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/BUMPER/HEAL-BUMPER.HEAL-BUMPER",{{"Установка","Бампер"},{"Ремонт","При ударе"},{"Креплений","2"}},""},
  ["IA_Attach_Util_Healer_Solar"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-EQP-05.ZP-EQP-05",{{"Установка","Крыша"},{"Ремонт","На солнце"},{"Креплений","2"}},"ОБОРУДОВАНИЕ"},
  ["IA_Attach_Util_LimRangeAntenna"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-EQP-06.ZP-EQP-06",{{"Установка","Боковая стойка"},{"Тип","ЛИМ-антенна"},{"Креплений","2"}},"ОБОРУДОВАНИЕ"},
  ["IA_Attach_Util_AnomalyHarvester"]={"/Game/UI/Icons/00_Item_Icons/Car_Parts/ZPARTS/ZP-EQP-07.ZP-EQP-07",{{"Установка","Боковая стойка"},{"Назначение","Сбор аномалий"},{"Креплений","4"}},"ОБОРУДОВАНИЕ"},
}

local partNotes={
    IA_Attach_Engine_Dizel={"Судя по тяге на низких оборотах,\nэтот дизель сняли с буксира.\nС груженым универсалом он\nсправляется играючи. А вот на\nшоссе начинает скучать по морю.","Тянет с места. После 35 км/ч\nприбавка плавно снижается."},
    IA_Attach_Engine_Rotor={"Вместо поршней в этом двигателе\nкрутится треугольник. Дайте ему\nкак следует раскрутиться, и вы\nудивитесь, как быстро он может\nопустошить бензобак.","Пик тяги при 68 км/ч. Прибавка\nисчезает к 165 км/ч."},
    IA_Attach_Engine_Turbe={"Нажмите на газ. Пока турбина\nраскручивается, у вас есть пара\nсекунд, чтобы разглядеть вон ту\nсосну у поворота. Всё, проехали.","Раскрутка за 2,4 с на полном газу.\nПик тяги при 80 км/ч."},
    IA_Attach_Engine_Pulse={"Отпустите педаль газа, сосчитайте\nдо пяти и вдавите ее в пол.\nЛИМ-двигатель на секунду с\nчетвертью превратит ваш универсал\nв снаряд. Цель выбирайте заранее.","Сбросьте газ на 5 с, затем нажмите\nпедаль больше чем на 80%."},
    IA_Attach_Engine_Riteg={"Чем громче трещит счетчик\nГейгера, тем быстрее заряжается\nаккумулятор. Даже при выключенном\nзажигании. В разгар бури\nу двигателя открывается второе\nдыхание. У вас вряд ли.","Заряд до 1 ед./с. В буре тяга\nрастёт 12 с, спадает за 8 с."},
    IA_Attach_Engine_Boost={"Выхлопные газы раскручивают\nтурбину, а та нагнетает в\nдвигатель побольше воздуха. Мотор\nохотно прибавляет в мощности\nи тут же требует добавки бензина.","Дополнительный расход штатного\nдвигателя с Т-9 до 24%."},
    IA_Attach_Engine_AxFwd={"Под капотом у вас несколько\nсотен килограммов железа.\nОчень кстати, если вся тяга\nприходится на передние колеса.\nПопробуйте теперь заставить их\nеще и поворачивать.",""},
    IA_Attach_Engine_AxRwd={"Передние колеса выбирают\nнаправление, задние толкают\nмашину вперед. На мокром асфальте\nу задних колес иногда появляются\nсобственные соображения насчет\nнаправления.",""},
    IA_Attach_Engine_AxAwd={"Обе оси постоянно получают\nтягу от двигателя. Если уж вам\nудастся застрять, то, по крайней\nмере, вы сможете закопаться\nсразу четырьмя колесами.",""},
    IA_Attach_Engine_AxVar={"Стоит одной паре колес\nзабуксовать, как автоматика\nна время отключает ее\nот двигателя. Всю работу придется\nвзять на себя второй паре.\nНадеемся, она еще на дороге.",""},
    IA_Attach_Engine_Rad01={"По тонким трубкам бежит\nгорячий антифриз, между ними\nгуляет ветер. На тот случай,\nесли ветер стихнет, а подъем\nвсе еще не закончится,\nпредусмотрен вентилятор.",""},
    IA_Attach_Engine_Rad02={"Как обеспечить встречный ветер\nмашине, которая еле тащится\nв гору? Установить второй\nвентилятор. Теперь под капотом\nдовольно прохладно даже\nна затяжном подъеме.",""},
    IA_Attach_Engine_Int01={"Воздух на выходе\nиз турбонагнетателя впору\nподавать прямо в салон. Этот\nтеплообменник остужает его\nпо пути в двигатель. Особенно\nхорошо работает на скорости.",""},
    IA_Attach_Engine_Int02={"В тесном лабиринте ребер и трубок\nгорячий воздух из Т-9 успевает\nкак следует остыть. Пригодится,\nесли вы привыкли отпускать педаль\nгаза только в гараже.",""},
    IA_Attach_Engine_Frost={"В этой канистре пять литров\nантифриза. В исправном радиаторе\nпосле заправки их тоже будет\nпять. В остальных случаях\nнедостающее количество ищите\nпод машиной.","Заглушите мотор и удерживайте\nЛКМ у радиатора."},
    IA_Attach_Engine_GMan1={"Пять передач и полная свобода\nвыбора. Угадаете с передачей —\nи машина поедет резвее, да\nеще и бензин сэкономите.\nНе угадаете — двигатель даст\nвам об этом знать.","Page Up / Page Down — смена передач"},
    IA_Attach_Engine_GAut1={"Сама переключает передачи\nи экономит бензин на шоссе.\nСвободной рукой можно\nпридерживать дверцу, которая\nпочему-то открывается всякий раз,\nкогда вы включаете радио.",""},
    IA_Attach_Engine_GSpt1={"Стрелка спидометра едва успевает\nза этой коробкой передач. Стрелка\nуказателя уровня топлива тоже\nне отстает. Правда, движется\nона в другую сторону.",""},
    IA_Attach_Engine_GTrl1={"Коробка с укороченными передачами\nи отличной тягой на малой\nскорости. Поможет вам забраться\nтуда, откуда потом придется\nкак-то спускаться.",""},
    IA_Attach_Engine_DLock={"Одно колесо прочно стоит\nна земле, а второе с увлечением\nмесит грязь. Знакомая картина?\nСамоблокирующийся дифференциал\nзаставит поработать и первое.",""},
    IA_Attach_Engine_SCoil={"Высоту и жесткость подвески\nможно подогнать под любую\nдорогу. Осталось только выяснить,\nбудет ли эта дорога на том же\nместе на обратном пути.","Home — высота, End — жесткость"},
    IA_Attach_Engine_SLift={"Всего десять сантиметров.\nПримерно столько отделяет\nприятный шелест травы\nпод днищем от душераздирающего\nскрежета о пень.",""},
    IA_Attach_Engine_SPneu={"Подкачайте немного воздуха,\nчтобы перебраться через завал,\nа на шоссе снова опустите\nкузов. Компрессор питается от\nаккумулятора. Имейте это в виду,\nвыбирая место для стоянки.","Home — высота подвески"},
    IA_Attach_Engine_SLim4={"Пока в аккумуляторе есть заряд,\nчетыре ЛИМ-излучателя удерживают\nваш универсал в воздухе. Если\nзаряд кончится, посадкой займется\nсила тяжести. Сажает она жестко.","Торможение вернет часть заряда.\nРаздельный ремонт излучателей."},
    IA_Attach_Engine_SDamp={"Исправный амортизатор позволяет\nвам прочувствовать каждую выбоину\nровно один раз. Особенно заметна\nразница при приземлении.",""},
    IA_Attach_Engine_BDisc={"Воздух проходит через каналы\nв тормозных дисках и уносит\nлишнее тепло. На затяжном\nспуске тормоза вам понадобятся\nи на втором повороте. Возможно,\nдаже на третьем.",""},
    IA_Attach_Engine_BPads={"Керамика прекрасно переносит\nжар. Вот почему из нее делают\nогнеупорные кирпичи, кофейные\nкружки и эти тормозные колодки.\nКолодки, впрочем, все равно\nпридется менять.",""},
    IA_Attach_Engine_EFuse={"При перегрузке тонкая проволочка\nвнутри предохранителя плавится\nпервой. Постарайтесь вспомнить,\nсколько стоила вся остальная\nпроводка, прежде чем ругать\nперегоревший блок.",""},
    IA_Attach_Engine_Lube1={"Масло из этого сменного картриджа\nне дает раскаленным деталям\nдвигателя намертво прикипеть друг\nк другу. Стоит ему закончиться,\nи у вас под капотом окажется\nодна большая деталь.",""},
    IA_Attach_Engine_Blow1={"Ремень соединяет компрессор\nс коленчатым валом, так что\nприбавку к тяге вы почувствуете,\nедва тронувшись с места.\nЗаодно вырастут расход топлива\nи температура под капотом.",""},
    IA_Attach_Engine_Hyb01={"Приберегите остатки бензина\nи проедьте часть пути\nна аккумуляторе. Когда заряд\nподойдет к концу, машина сама\nвернется на бензин. Вы ведь\nего приберегли?","Insert — бензин или аккумулятор"},
    IA_Attach_Engine_Stm01={"Подсоедините к котлу бак\nс водой, вставьте кассету с углем\nи дайте пару поработать вместо\nбензина. Кто бы мог подумать,\nчто на дороге вам так пригодится\nопыт машиниста?",""},
    IA_Attach_Engine_HtwoO={"Сменный бак с водой для парового\nкотла. Весь этот запас рано\nили поздно вылетит в трубу.\nТак и задумано.",""},
    IA_Attach_Engine_Coal1={"Сменная кассета с углем\nдля паровой установки.\nЧтобы подбросить уголька в топку,\nдостаточно нажать на газ. Старые\nпривычки так трудно искоренить.",""},
}
local function dataFor(item)
    return item and blueprints[item[2]:match("%.([^%.]+)$")]
end
local function setPicture(node,tex)
    if tex then
        local ok=pcall(function() node.img:SetBrushFromTexture(tex,false) end)
        if ok then node.cell:SetVisibility(3);node.alt:SetVisibility(1);return end
    end
    node.cell:SetVisibility(1);node.alt:SetVisibility(3)
end
-- Load at most one missing texture per tick, starting with the item under the cursor.
local function pictures()
    if not ui or not ui.pending then return end
    local task=table.remove(ui.pending,1)
    if not task then ui.pending=nil;return end
    local path=task.path
    local ok,tex=pcall(function()
        local a=StaticFindObject(path)
        if not valid(a) and LoadAsset then
            local result=LoadAsset(path)
            a=StaticFindObject(path)
            if not valid(a) and result and type(result)=="userdata" then a=result end
        end
        if valid(a) then return a end
    end)
    if ui and ui.requests and ui.requests[path]==task and ok and tex then
        ui.textures[path]=tex
        for _,node in ipairs(task.nodes) do setPicture(node,tex) end
    end
end
local function assign(node,item,number)
    local data=dataFor(item)
    node.alt:SetText(FText(string.format("%02d",number)))
    local path=data and data[1]
    local cached=path and ui.textures[path]
    if valid(cached) then setPicture(node,cached);return end
    setPicture(node,nil)
    if not path then return end
    local task=ui.requests[path]
    if not task then
        task={path=path,nodes={}}
        ui.requests[path]=task;ui.pending[#ui.pending+1]=task
    end
    task.nodes[#task.nodes+1]=node
end
local function detail(item)
    local d=dataFor(item)
    ui.pending={};ui.requests={}
    assign(ui.hero,item,pos)
    ui.part:SetText(FText(item[1]))
    local notes=partNotes[item[2]:match("%.([^%.]+)$")]
    ui.notes:SetVisibility(notes and 3 or 1)
    ui.blurb:SetText(FText(notes and notes[1] or ""))
    local tip=notes and notes[2] or ""
    ui.tip:SetText(FText(tip))
    ui.tip:SetVisibility(tip~="" and 3 or 1)
    ui.kind:SetText(FText(d and d[3]~="" and d[3] or "ДЕТАЛЬ"))
    for i,line in ipairs(ui.stats)do
        local pair=d and d[2][i]
        line.box:SetVisibility(pair and 3 or 1)
        if pair then
            line.k:SetText(FText(pair[1]));line.v:SetText(FText(pair[2]))
            paint(line.v,pair[1]=="Прочность" and amber or cream)
        end
    end
end


local function draw(status)
    local section=pages[cat];local list=section[2]
    local page=math.floor((pos-1)/PAGE_ROWS)+1
    local start=(page-1)*PAGE_ROWS
    ui.title:SetText(FText(section[1]=="Zone Engines" and "Двигатели Зоны" or section[1]))
    ui.number:SetText(FText(string.format("Раздел %02d/%02d",cat,#pages)))
    ui.index:SetText(FText(string.format("Деталь %d из %d",pos,#list)))
    ui.page:SetText(FText(string.format("Страница %d из %d",page,math.ceil(#list/PAGE_ROWS))))
    detail(list[pos])
    for i,r in ipairs(ui.rows) do
        local j=start+i
        local active=j==pos
        r.cell:SetVisibility(list[j] and 3 or 1)
        if list[j] then
            r.box:SetBrushColor(active and cream or {R=.08,G=.09,B=.06,A=i%2==1 and .48 or 0})
            assign(r.icon,list[j],j);paint(r.name,active and ink or cream)

            r.name:SetText(FText(list[j][1]))
        end
    end
    ui.msg:SetText(FText(status or ""))
    ui.msg:SetVisibility(status and 3 or 1)
    if status then paint(ui.msg,status:match("^В ") and cream or amber) end
    meter(0)
end
local function open(pc)
    local w=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):Create(pc,StaticFindObject("/Script/UMG.UserWidget"),pc)
    if not valid(w) or not valid(w.WidgetTree) then return end
    local tree=w.WidgetTree
    local id=0
    local function make(c)
        id=id+1
        return StaticConstructObject(StaticFindObject("/Script/UMG."..c),tree,FName("ZPCard"..id))
    end
    local function pad(x,y)return {Left=x,Top=y,Right=x,Bottom=y}end
    local function border(c,x,y,content)
        local b=make("Border");b:SetBrushColor(c);b:SetPadding(pad(x,y))
        if content then b:SetContent(content) end
        return b
    end
    local function size(t,x,y)
        local s=make("SizeBox")
        if x then s:SetWidthOverride(x) end
        if y then s:SetHeightOverride(y) end
        if t then s:SetContent(t) end
        return s
    end
    local fonts={}
    local function label(s,pt,c,kind)
        local t=make("TextBlock");local f=t.Font;f.Size=pt
        kind=kind or "Default"
        if fonts[kind]==nil then
            local n="Font_Headset_"..kind;local p="/Game/UI/Fonts/"..n.."."..n
            local o=StaticFindObject(p)
            if not valid(o) then pcall(LoadAsset,p);o=StaticFindObject(p) end
            fonts[kind]=valid(o) and o or false
        end
        if fonts[kind] then f.FontObject=fonts[kind] end
        t:SetFont(f);paint(t,c);t:SetText(FText(s))
        return t
    end
    local function add(row,t,gap)
        local sl=row:AddChildToHorizontalBox(t);sl:SetVerticalAlignment(2)
        if gap then sl:SetPadding({Left=gap,Right=0,Top=0,Bottom=0}) end
    end
    local function picture(side,pt)
        local img=make("Image")
        local alt=label("",pt,cream);alt:SetJustification(1)
        local stack=make("VerticalBox")
        local cell=size(img,side,side);stack:AddChildToVerticalBox(cell)
        stack:AddChildToVerticalBox(alt)
        -- Collapse the image's container as well when drawing the numeric fallback.
        local outer=make("HorizontalBox")
        local box=border(ink,1,1,size(stack,side,side))
        add(outer,box)
        return {img=img,cell=cell,alt=alt,box=outer}
    end
    local canvas=make("CanvasPanel");tree.RootWidget=canvas
    local col=make("VerticalBox")
    local function put(t,y)col:AddChildToVerticalBox(t):SetPadding(pad(0,y or 0)) end
    local function rule(h,y)put(size(border(cream,0,0),nil,h),y) end
    local function key(k)return border(cream,1,1,border(ink,5,1,label(k,13,cream)))end
    local function frame(content,width)
        return border(cream,2,2,border({R=.005,G=.008,B=.006,A=.98},16,12,size(content,width)))
    end
    local pair=make("HorizontalBox")
    local card=frame(col,432)
    pair:AddChildToHorizontalBox(card):SetVerticalAlignment(1)
    local info=make("VerticalBox")
    local right=pair:AddChildToHorizontalBox(frame(info,364))
    right:SetPadding({Left=10,Top=0,Right=0,Bottom=0});right:SetVerticalAlignment(1)
    local fit=make("ScaleBox");pcall(function() fit:SetStretch(2);fit:SetStretchDirection(1) end);fit:SetContent(pair)
    local slot=canvas:AddChildToCanvas(fit)
    slot:SetAnchors({Minimum={X=.025,Y=.05},Maximum={X=.975,Y=.95}})
    slot:SetOffsets({Left=0,Top=0,Right=0,Bottom=0})
    pcall(function() pair.Slot:SetHorizontalAlignment(1);pair.Slot:SetVerticalAlignment(2) end)
    local panel={w=w,rows={},stats={},textures={}}
    local function infoLine(child,y)info:AddChildToVerticalBox(child):SetPadding(pad(0,y or 0)) end
    infoLine(label("БАЗОВЫЕ ХАРАКТЕРИСТИКИ",14,cream,"Details"),3)
    infoLine(size(border(cream,0,0),nil,3),1);infoLine(size(border(cream,0,0),nil,1),1)
    local preview=make("HorizontalBox")
    panel.hero=picture(94,24)
    add(preview,border(muted,1,1,panel.hero.box))
    local caption=make("VerticalBox")
    panel.kind=label("",12,muted,"Details")
    panel.part=label("",18,cream,"Title")
    pcall(function() panel.part:SetWrapTextAt(246) end)
    caption:AddChildToVerticalBox(panel.kind)
    caption:AddChildToVerticalBox(panel.part):SetPadding({Left=0,Right=0,Top=4,Bottom=0})
    add(preview,size(caption,248),14);infoLine(preview,12)
    infoLine(size(border(muted,0,0),nil,1),2)
    for i=1,7 do
        local row=make("HorizontalBox")
        local k=label("",14,muted);local v=label("",14,cream);v:SetJustification(2)
        pcall(function() k:SetWrapTextAt(162);v:SetWrapTextAt(184) end)
        add(row,size(k,164));add(row,size(v,186))
        local box=border({R=.08,G=.09,B=.06,A=i%2==1 and .48 or 0},7,6,row)
        infoLine(box)
        panel.stats[i]={box=box,k=k,v=v}
    end

    -- Pre-wrap at Bedstead's fixed advance, even on builds without SetWrapTextAt.
    panel.notes=make("VerticalBox")
    panel.blurb=label("",13,cream)
    panel.tip=label("",12,muted)
    panel.notes:AddChildToVerticalBox(size(border(muted,0,0),nil,1)):SetPadding(pad(0,6))
    panel.notes:AddChildToVerticalBox(panel.blurb)
    panel.notes:AddChildToVerticalBox(panel.tip):SetPadding({Left=0,Right=0,Top=6,Bottom=0})
    infoLine(panel.notes)
    -- Keep counters in their own right-aligned cells. The wide Details
    -- lettering uses a different advance from the normal menu face.
    local function split(left,right,width,y)
        local line=make("HorizontalBox")
        right:SetJustification(2)
        add(line,size(left,width))
        add(line,size(right,432-width-12),12)
        put(line,y)
    end
    put(label("ГАРАЖ / ВЫДАЧА ДЕТАЛЕЙ",14,cream,"Details"),3)
    rule(3,1);rule(1,1)
    panel.title=label("",23,cream,"Title")
    panel.number=label("",13,cream)
    split(panel.title,panel.number,268,5)
    local list=make("VerticalBox");put(size(list,nil,34*PAGE_ROWS))
    for i=1,PAGE_ROWS do
        local row=make("HorizontalBox")
        local icon=picture(26,12)
        local name=label("",15,cream)
        add(row,icon.box);add(row,name,10)
        local box=border(ink,7,3,row)
        local cell=size(box,nil,34)
        list:AddChildToVerticalBox(cell)
        panel.rows[i]={icon=icon,name=name,box=box,cell=cell}
    end
    panel.index=label("",14,muted)
    panel.page=label("",14,cream)
    split(panel.index,panel.page,200,5)
    panel.msg=label("",13,muted)
    pcall(function() panel.msg:SetWrapTextAt(428) end)
    put(panel.msg)
    panel.strip=border(amber,0,0)
    panel.fill=size(panel.strip,0,4)
    local track=make("HorizontalBox");add(track,panel.fill)
    put(border({R=.22,G=.23,B=.15,A=1},0,0,track),4)
    local nav=make("HorizontalBox")
    add(nav,key("← →"));add(nav,label("Раздел",13,cream),5)
    add(nav,key("↑ ↓"),15);add(nav,label("Деталь",13,cream),5)
    add(nav,key("+"),15);add(nav,label("Закрыть",13,cream),5);put(nav,3)
    local act=make("HorizontalBox");add(act,key("Enter"))
    add(act,label("В рюкзак / Зажать 0,5 с — в руки",13,cream),7);put(act,3)
    ui=panel;draw();canvas:SetVisibility(3);w:SetVisibility(3);w:AddToViewport(18000)
end

local function give(pc,hand)
    local world=U.GetWorld()
    if not valid(world) or not valid(pc.Pawn) then return "Загрузите сохранение" end
    local sys=U.GetKismetSystemLibrary()
    if not (sys:IsStandalone(world) or sys:IsServer(world)) then return "Выдача доступна хосту" end
    local im=FindFirstOf("BP_InventoryManager_C")
    if not valid(im) then return "Инвентарь недоступен" end
    local target
    if hand then
        target=im.Inventory_PlayerHand
        if not valid(target) then return "Слот рук недоступен" end
        if target:GetNumItems()>0 then return "Руки заняты. Сначала уберите предмет" end
    else
        target=im.Inventory_Player
        if not valid(target) then return "Рюкзак недоступен" end
    end
    local item=pages[cat][2][pos];local path=item[2]
    local asset=StaticFindObject(path)
    if not valid(asset) then pcall(LoadAsset,path);asset=StaticFindObject(path) end
    if not valid(asset) then return "Деталь недоступна" end
    local lib=StaticFindObject("/Script/PenDriverInventory.Default__InventoryBlueprintLibrary")
    if not valid(lib) then return "Инвентарь недоступен" end
    local obj=lib:CreateItemInstance(world,asset,0)
    if not valid(obj) then return "Не удалось создать деталь" end
    if not target:AddItem(obj,true) then
        return hand and "Не удалось взять в руки" or "Не помещается в рюкзак"
    end
    return (hand and "В руках  " or "В рюкзаке  ")..item[1]
end
local function handle(key,pc)
    if key=="toggle" then if ui then close() else open(pc) end;return end
    if not ui then return end
    if key=="Left" or key=="Right" then
        cat=(cat-1+(key=="Right" and 1 or -1))%#pages+1;pos=1
    elseif key=="Up" or key=="Down" then
        pos=(pos-1+(key=="Down" and 1 or -1))%#pages[cat][2]+1
    elseif key=="Enter" or key=="Hand" then
        if busy then return end
        busy=true
        local ok,msg=pcall(give,pc,key=="Hand");busy=false
        if not ok then print("[ZoneParts] "..tostring(msg).."\n");msg="Ошибка выдачи" end
        draw(msg);return
    end
    draw()
end
local held={}
local keys={"Add","Equals","Up","Down","Left","Right","Enter"}
local function tick()
    local pc=U.GetPlayerController()
    if not valid(pc) or not valid(pc.Pawn) then if ui then close() end;return end
    if ui and (not valid(ui.w) or not ui.w:IsInViewport()) then ui=nil;pressedAt=nil end
    local action
    for i,k in ipairs(keys) do
        if i<=2 or ui then
            local down=pc:IsInputKeyDown({KeyName=FName(k)})
            if down and not held[k] then action=action or (i<=2 and "toggle" or k) end
            held[k]=down
        else held[k]=true end
    end
    if action=="Enter" then
        pressedAt=os.clock()
    elseif action then
        pressedAt=nil
        handle(action,pc)
    elseif ui and pressedAt then
        local elapsed=os.clock()-pressedAt
        local long=elapsed>=HOLD
        if not long and held.Enter then meter(elapsed/HOLD) end
        if long or not held.Enter then
            pressedAt=nil
            handle(long and "Hand" or "Enter",pc)
        end
    end
end
RegisterLoadMapPreHook(function() ui=nil;held={};busy=false;pressedAt=nil end)
RegisterLoadMapPostHook(function() ui=nil;held={};pressedAt=nil end)
local reported=false
LoopInGameThreadWithDelay(30,function()
    local ok,e=pcall(tick)
    if ok and ui and ui.pending then ok,e=pcall(pictures) end
    if not ok and not reported then print("[ZoneParts] "..tostring(e).."\n");reported=true end
end)
print("[ZoneParts] UI3.2 pagination ready\n")

