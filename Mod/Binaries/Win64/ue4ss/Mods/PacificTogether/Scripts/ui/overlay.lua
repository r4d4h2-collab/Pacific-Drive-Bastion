-- In-game overlay (M6): bottom right (the top right holds the quest list), a version label plus a session status line, and under it a short feed of what the mod
-- syncs ("<name> entered the car", "2 items taken from the trunk x3"). A UMG widget built from Lua (UserWidget ->
-- CanvasPanel -> VerticalBox -> TextBlocks), never hit-testable. The label shows from the main menu on, also in single
-- player; the feed only takes messages during a session. overlay.post(text, kind, key): kind picks the colour
-- ("info" default, "warn", "good"); lines with the same key that are still visible merge into one with a count.
local UEHelpers = require("UEHelpers")
local common = require("common")
local safety = require("safety")
local log = common.log

local M = {}
if os.getenv("PT_MUTATE") == "nooverlay" then
    function M.post() end
    function M.other() return "Player" end
    function M.nameOf() return "Player" end
    function M.progress() end
    function M.settled() return false end
    function M.hostPaused() end
    function M.transition() end
    function M.panel() end
    function M.hint() end
    function M.introVote() end
    return M
end

local LINES, LIFE, SETTLE = 5, 6, 6 -- visible lines, seconds a line lives, seconds into a session before loot-style chatter is allowed
local Z = 10000
-- linear RGB. The game's HUD draws everything in one cream (sRGB 241,245,209: health box, key boxes, prompts; sampled 2026-11-14),
-- so the mod does too: no teal or green accents, amber only for warnings, the status a little dimmer than the label.
local CREAM = { R = 0.883, G = 0.915, B = 0.646 }
local COLOR = {
    label = CREAM, status = { R = 0.66, G = 0.69, B = 0.49 }, card = CREAM, info = CREAM, good = CREAM,
    warn = { R = 0.87, G = 0.40, B = 0.08 }, dark = { R = 0.016, G = 0.017, B = 0.014 },
}
M.CREAM = CREAM
local PROG_W = 170 -- the song transfer bar's width
local LABEL_S = 10 -- s the version label shows after a map load (always in the main menu and with the F9 card open)

local function valid(o) return o ~= nil and o:IsValid() and not o:HasAnyInternalFlags(EInternalObjectFlags.PendingKill) end

-- a hot reload leaves the old widget in the viewport: take it out
for _, b in ipairs(FindAllOf("VerticalBox") or {}) do
    if b:IsValid() and b:GetFName():ToString() == "PTOverlayBox" then
        pcall(function() b:GetOuter():GetOuter():RemoveFromParent() end)
    end
end

local ui = nil -- { widget, label, status, lines = { TextBlock... }, cache = {} }
local feed = {} -- { text, kind, key, n, t0 }
local sessionSince, names, seen = nil, {}, {} -- session age; remote player names now / ever (host side)
local wasConnected, hostName, greeted = false, nil, false

-- the game's own HUD fonts (owner request 2026-10-31: the mod's text looked foreign; MediaBridgeRadio's cards use them)
local FONTS = { title = "/Game/UI/Fonts/Font_Headset_Title.Font_Headset_Title", body = "/Game/UI/Fonts/Font_Headset_Default.Font_Headset_Default",
    small = "/Game/UI/Fonts/Font_Headset_Details.Font_Headset_Details" }
local fontObjs = {}
local function fontOf(which)
    local p = FONTS[which or "body"]
    local o = fontObjs[p]
    if valid(o) then return o end
    o = StaticFindObject(p)
    if not valid(o) then pcall(LoadAsset, p); o = StaticFindObject(p) end
    fontObjs[p] = valid(o) and o or nil
    return fontObjs[p]
end
M.fontOf = fontOf

local function text(tree, name, size, kind, which, spacing, justify)
    local t = StaticConstructObject(StaticFindObject("/Script/UMG.TextBlock"), tree, FName(name))
    t:SetJustification(justify or 2) -- right
    t:SetShadowOffset({ X = 1, Y = 1 }) -- the HUD's text has a faint shadow at most
    t:SetShadowColorAndOpacity({ R = 0, G = 0, B = 0, A = 0.55 })
    local f = t.Font
    f.Size = size
    local fo = fontOf(which)
    if fo then f.FontObject = fo end
    if spacing then f.LetterSpacing = spacing end
    t:SetFont(f)
    t:SetColorAndOpacity({ SpecifiedColor = { R = COLOR[kind].R, G = COLOR[kind].G, B = COLOR[kind].B, A = 1 }, ColorUseRule = 0 })
    return t
end

local function createDash(n,tree,canvas)
    local seq=0
    local function make(k)
        seq=seq+1
        return StaticConstructObject(StaticFindObject("/Script/UMG."..k),tree,FName("BayDash"..seq))
    end
    local function border(col,child,x,y)
        local b=make("Border")
        b:SetBrushColor({R=col.R,G=col.G,B=col.B,A=1})
        b:SetPadding({Left=x,Right=x,Top=y,Bottom=y})
        if child then b:SetContent(child) end
        return b
    end
    local function size(child,width,height)
        local s=make("SizeBox");s:SetWidthOverride(width)
        if height then s:SetHeightOverride(height) end
        s:SetContent(child);return s
    end
    local function add(row,child)
        row:AddChildToHorizontalBox(child):SetVerticalAlignment(2)
    end
    local col=make("VerticalBox")
    local function line()
        local l=make("HorizontalBox")
        col:AddChildToVerticalBox(l):SetPadding({Left=0,Right=0,Top=2,Bottom=2})
        return l
    end
    local dash={bars={}}
    local row=line()
    dash.speed=text(tree,"BaySpeed",27,"label","title",nil,0)
    dash.drive=text(tree,"BayDrive",15,"label","body",nil,0)
    add(row,size(dash.speed,164));add(row,dash.drive)
    col:AddChildToVerticalBox(size(border(CREAM,nil,0,0),316,1))
    for i,label in ipairs({"ТОПЛИВО","АКБ","ОХЛАЖД."}) do
        row=line()
        local t=text(tree,"BayMeter"..i,14,"label","body",nil,0);t:SetText(FText(label))
        add(row,size(t,98))
        local ink=border(CREAM,nil,0,0)
        local fill=size(ink,0,7)
        local strip=make("HorizontalBox");add(strip,fill)
        add(row,border(COLOR.status,border(COLOR.dark,size(strip,146,7),2,2),1,1))
        local value=text(tree,"BayValue"..i,14,"label","body",nil,2)
        add(row,size(value,66))
        dash.bars[i]={fill=fill,ink=ink,t=value}
    end
    dash.odo=text(tree,"BayOdo",14,"status","body",nil,0)
    col:AddChildToVerticalBox(dash.odo)
    dash.frame=border(CREAM,border(COLOR.dark,col,12,9),1,1)
    local slot=canvas:AddChildToCanvas(dash.frame)
    slot:SetAnchors({Minimum={X=.025,Y=.79},Maximum={X=.025,Y=.79}})
    slot:SetAlignment({X=0,Y=1});slot:SetAutoSize(true)
    dash.frame:SetVisibility(1)
    n.dash=dash
end


local Signals=require("b01signals")
local function build()
    local pc = UEHelpers.GetPlayerController()
    if not valid(pc) then return end
    local w = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):Create(pc, StaticFindObject("/Script/UMG.UserWidget"), pc)
    if not valid(w) or not valid(w.WidgetTree) then return end
    local tree = w.WidgetTree
    local canvas = StaticConstructObject(StaticFindObject("/Script/UMG.CanvasPanel"), tree, FName("PTOverlayRoot"))
    local box = StaticConstructObject(StaticFindObject("/Script/UMG.VerticalBox"), tree, FName("PTOverlayBox"))
    tree.RootWidget = canvas
    local slot = canvas:AddChildToCanvas(box)
    -- bottom right, above the game's own key hints there (the top right holds the quest list)
    slot:SetAnchors({ Minimum = { X = 1, Y = 1 }, Maximum = { X = 1, Y = 1 } })
    slot:SetAlignment({ X = 1, Y = 1 })
    slot:SetPosition({ X = -18, Y = -240 }) -- playtest: -90 still overlapped the HUD there
    slot:SetAutoSize(true)
    local n = { widget = w, cache = {}, lines = {} }
    local function add(t) box:AddChildToVerticalBox(t):SetHorizontalAlignment(3) end -- right
    n.zone = text(tree, "PTStrayJournal", 15, "label", nil, nil, 0)
    local zs=canvas:AddChildToCanvas(n.zone)
    zs:SetAnchors({Minimum={X=0,Y=.5},Maximum={X=0,Y=.5}})
    zs:SetAlignment({X=0,Y=.5});zs:SetPosition({X=38,Y=0});zs:SetAutoSize(true)
    n.zone:SetVisibility(1)
    n.label = text(tree, "PTVersion", 18, "label"); add(n.label)
    n.status = text(tree, "PTStatus", 16, "status"); add(n.status)
    n.arc = text(tree, "PTArc", 16, "status"); n.arc:SetVisibility(1); add(n.arc) -- "ARC 3.0 / 7.0": the device sits behind the seats in co-op (D12)
    -- rescue.lua's menu: a card on the left like the game's own (cream frame, dark panel, spaced caps kicker, big title)
    local B = StaticFindObject("/Script/UMG.Border")
    local SB = StaticFindObject("/Script/UMG.SizeBox")
    local frame = StaticConstructObject(B, tree, FName("PTCardFrame"))
    local inner = StaticConstructObject(B, tree, FName("PTCardInner"))
    frame:SetBrushColor({ R = COLOR.card.R, G = COLOR.card.G, B = COLOR.card.B, A = 0.8 })
    frame:SetPadding({ Left = 2, Top = 2, Right = 2, Bottom = 2 })
    inner:SetBrushColor({ R = 0.012, G = 0.012, B = 0.01, A = 0.88 })
    inner:SetPadding({ Left = 26, Top = 18, Right = 30, Bottom = 22 })
    local col = StaticConstructObject(StaticFindObject("/Script/UMG.VerticalBox"), tree, FName("PTCardBox"))
    frame:SetContent(inner); inner:SetContent(col)
    n.kicker = text(tree, "PTCardKicker", 13, "card", "small", 600, 0); col:AddChildToVerticalBox(n.kicker)
    n.kicker:SetText(FText("PACIFIC TOGETHER " .. common.MOD_VERSION))
    n.title = text(tree, "PTCardTitle", 44, "card", "title", 60, 0)
    col:AddChildToVerticalBox(n.title):SetPadding({ Left = 0, Top = 6, Right = 0, Bottom = 8 })
    n.panel = text(tree, "PTPanel", 18, "card", "body", nil, 0); col:AddChildToVerticalBox(n.panel)
    local cs = canvas:AddChildToCanvas(frame)
    cs:SetAnchors({ Minimum = { X = 0, Y = 0.3 }, Maximum = { X = 0, Y = 0.3 } })
    cs:SetAlignment({ X = 0, Y = 0 })
    cs:SetPosition({ X = 42, Y = 0 })
    cs:SetAutoSize(true)
    frame:SetVisibility(1)
    n.card = frame
    -- heal.lua's key hint under the crosshair, as the HUD's own prompts: the key in a cream outline box, then the action
    local row = StaticConstructObject(StaticFindObject("/Script/UMG.HorizontalBox"), tree, FName("PTHintRow"))
    local keyFrame = StaticConstructObject(B, tree, FName("PTHintKeyFrame"))
    local keyInner = StaticConstructObject(B, tree, FName("PTHintKeyInner"))
    keyFrame:SetBrushColor({ R = CREAM.R, G = CREAM.G, B = CREAM.B, A = 1 })
    keyFrame:SetPadding({ Left = 1, Top = 1, Right = 1, Bottom = 1 }) -- the HUD's key boxes: a thin outline, dark inside
    keyInner:SetBrushColor({ R = 0.004, G = 0.012, B = 0.016, A = 0.9 })
    keyInner:SetPadding({ Left = 5, Top = 1, Right = 5, Bottom = 1 })
    n.hintKey = text(tree, "PTHintKey", 18, "label", "body", nil, 1)
    keyFrame:SetContent(keyInner); keyInner:SetContent(n.hintKey)
    row:AddChildToHorizontalBox(keyFrame):SetVerticalAlignment(2) -- centre
    n.hint = text(tree, "PTHint", 18, "label", "body", nil, 0)
    row:AddChildToHorizontalBox(n.hint):SetPadding({ Left = 10, Top = 0, Right = 0, Bottom = 0 })
    local hs = canvas:AddChildToCanvas(row)
    hs:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
    hs:SetAlignment({ X = 0.5, Y = 0 })
    hs:SetPosition({ X = 0, Y = 90 })
    hs:SetAutoSize(true)
    row:SetVisibility(1)
    n.hintRow, n.hintKeyBox, n.hintSlot = row, keyFrame, hs
    n.vote = text(tree, "PTIntroVote", 18, "label", "body", nil, 0)
    local vs = canvas:AddChildToCanvas(n.vote)
    vs:SetAnchors({ Minimum = { X=1,Y=1 }, Maximum = { X=1,Y=1 } })
    vs:SetAlignment({X=1,Y=1})
    vs:SetPosition({X=-40,Y=-40})
    vs:SetAutoSize(true)
    n.vote:SetVisibility(1)
    -- radiomusic.lua's song transfer: a line and a thin bar like the HUD's health bar (cream outline, cream fill), above the feed
    n.progText = text(tree, "PTProgText", 14, "status", "small"); add(n.progText)
    local pFrame = StaticConstructObject(B, tree, FName("PTProgFrame"))
    local pInner = StaticConstructObject(B, tree, FName("PTProgInner"))
    local pTrack = StaticConstructObject(SB, tree, FName("PTProgTrack"))
    local pFill = StaticConstructObject(SB, tree, FName("PTProgFill"))
    local pBar = StaticConstructObject(B, tree, FName("PTProgBar"))
    pFrame:SetBrushColor({ R = CREAM.R, G = CREAM.G, B = CREAM.B, A = 0.6 })
    pFrame:SetPadding({ Left = 1, Top = 1, Right = 1, Bottom = 1 })
    pInner:SetBrushColor({ R = 0.004, G = 0.012, B = 0.016, A = 0.85 })
    pInner:SetPadding({ Left = 2, Top = 2, Right = 2, Bottom = 2 })
    pTrack:SetWidthOverride(PROG_W); pTrack:SetHeightOverride(8) -- 5 read as one cream line in a small window (2026-11-14)
    pFill:SetWidthOverride(0); pFill:SetHeightOverride(8)
    pBar:SetBrushColor({ R = CREAM.R, G = CREAM.G, B = CREAM.B, A = 1 })
    pFrame:SetContent(pInner); pInner:SetContent(pTrack); pTrack:SetContent(pFill); pFill:SetContent(pBar)
    pcall(function() pFill.Slot:SetHorizontalAlignment(1) end) -- left (0 is Fill: the bar showed full at any progress)
    box:AddChildToVerticalBox(pFrame):SetHorizontalAlignment(3)
    n.progText:SetVisibility(1); pFrame:SetVisibility(1)
    n.progFrame, n.progFill = pFrame, pFill
    for i = 1, LINES do
        n.lines[i] = text(tree, "PTFeed" .. i, 16, "info")
        n.lines[i]:SetVisibility(1)
        add(n.lines[i])
    end
    n.banner = text(tree, "PTBanner", 30, "warn"); n.banner:SetVisibility(1); add(n.banner) -- last child: "Paused by host"
    pcall(createDash,n,tree,canvas)
    n.signalCanvas=canvas
    n.label:SetText(FText("Pacific Together " .. common.MOD_VERSION))
    n.builtAt = os.clock()
    local wd = UEHelpers.GetWorld() -- the widget lives as long as its world: the menu check holds for it
    n.menu = valid(wd) and UEHelpers.GetGameplayStatics():GetCurrentLevelName(wd, true):ToString() == "RB_MainMenu"
    -- nothing of it takes input or hit tests: the whole tree is HitTestInvisible
    box:SetVisibility(3); canvas:SetVisibility(3); w:SetVisibility(3)
    w:AddToViewport(Z)
    return n
end

local pausedAt, transitionOn = nil, false -- when the host last said it is paused (see M.hostPaused); a map transition hides the banner
local function set(t, key, value) -- only touch the widget when something changed
    if ui.cache[key] ~= value then ui.cache[key] = value; t:SetText(FText(value)) end
end

-- "%d" in the text is the running count of a coalesced burst, "{s}" its plural; without "%d" a repeat shows as "x3"
local function label(l)
    local t = l.fmt:gsub("{s}", l.n == 1 and "" or "s")
    local c, hit = t:gsub("%%d", tostring(l.n))
    if hit > 0 then return c end
    return l.n > 1 and (t .. "  x" .. l.n) or t
end

-- rescue.lua's menu, a few lines above the feed; nil hides it
local panelText
function M.panel(t) panelText = t end

local progText, progFrac
-- radiomusic.lua: "Receiving song: Name" and 0..1 while a custom song is on its way; nil hides it
function M.progress(t, frac) progText, progFrac = t, frac end

local hintText, introVote
function M.introVote(t) introVote=t end
function M.hint(t) hintText = t end -- a short key hint under the crosshair, "[H] Patch up Rex"; nil hides it

local nativeUI={}
local function clearNative()
    local prev=nativeUI
    nativeUI={}
    if valid(prev.root) then prev.root:RemoveFromParent() end
end

-- CraftingTier+1 from the installed CR_Attach recipes. An unset property is tier 1.
local cabTier={
    IA_Attach_Engine_Basic=0,
    IA_Attach_Wheel_Spare=0,
    IA_Attach_Body_Panel_Junk=0,
    IA_Attach_Body_Door_Junk=0,
    IA_Attach_Body_Bumper_Junk=0,
    IA_Attach_Headlight_Spare=0,
    IA_Attach_Wheel_Basic=1,
    IA_Attach_Body_Panel_Steel_Basic=1,
    IA_Attach_Body_Door_Steel_Basic=1,
    IA_Attach_Body_Bumper_Basic=1,
    IA_Attach_Headlight_Basic=1,
    IA_Attach_Wheel_Offroad=2,
    IA_Attach_Body_Panel_Steel_Resist_Radiation=2,
    IA_Attach_Body_Panel_Steel_Resist_Electric=2,
    IA_Attach_Body_Panel_Steel_Resist_Acid=2,
    IA_Attach_Body_Panel_Steel_Double=2,
    IA_Attach_Body_Door_Steel_Resist_Radiation=2,
    IA_Attach_Body_Door_Steel_Resist_Electric=2,
    IA_Attach_Body_Door_Steel_Resist_Acid=2,
    IA_Attach_Body_Door_Steel_Double=2,
    IA_Attach_Body_Door_Titanium_Resist_Acid=2,
    IA_Attach_Body_Bumper_Resist_Radiation=2,
    IA_Attach_Body_Bumper_Resist_Electric=2,
    IA_Attach_Body_Bumper_Resist_Acid=2,
    IA_Attach_Body_Bumper_Basic2=2,
    IA_Attach_Engine_Coal1=3,
    IA_Attach_Engine_HtwoO=3,
    IA_Attach_Engine_Stm01=3,
    IA_Attach_Engine_Hyb01=3,
    IA_Attach_Engine_Blow1=3,
    IA_Attach_Engine_Lube1=3,
    IA_Attach_Engine_EFuse=3,
    IA_Attach_Engine_BPads=3,
    IA_Attach_Engine_BDisc=3,
    IA_Attach_Engine_SDamp=3,
    IA_Attach_Engine_SPneu=3,
    IA_Attach_Engine_SLim4=3,
    IA_Attach_Engine_SLift=3,
    IA_Attach_Engine_SCoil=3,
    IA_Attach_Engine_DLock=3,
    IA_Attach_Engine_GTrl1=3,
    IA_Attach_Engine_GSpt1=3,
    IA_Attach_Engine_GAut1=3,
    IA_Attach_Engine_GMan1=3,
    IA_Attach_Engine_Int02=3,
    IA_Attach_Engine_Rad02=3,
    IA_Attach_Engine_Int01=3,
    IA_Attach_Engine_Rad01=3,
    IA_Attach_Engine_Boost=3,
    IA_Attach_Engine_Dizel=3,
    IA_Attach_Engine_Rotor=3,
    IA_Attach_Engine_Turbe=3,
    IA_Attach_Engine_Pulse=3,
    IA_Attach_Engine_Riteg=3,
    IA_Attach_Engine_AxFwd=3,
    IA_Attach_Engine_AxAwd=3,
    IA_Attach_Engine_AxVar=3,
    IA_Attach_Engine_AxRwd=3,
    IA_Attach_Engine_SuperTurbo=3,
    IA_Attach_Engine_Speed=3,
    IA_Attach_Engine_Electric=3,
    IA_Attach_Wheel_Water=3,
    IA_Attach_Wheel_ResistFlat=3,
    IA_Attach_Wheel_Adaptive=3,
    IA_Attach_Body_Panel_Steel_Resist_Physical=3,
    IA_Attach_Body_Panel_Titanium_Resist_Radiation=3,
    IA_Attach_Body_Panel_Titanium_Resist_Electric=3,
    IA_Attach_Body_Panel_Titanium_Resist_Acid=3,
    IA_Attach_Body_Panel_Titanium_Resist_Physical=3,
    IA_Attach_Body_Panel_Titanium_Double=3,
    IA_Attach_Body_Panel_Titanium_Basic=3,
    IA_Attach_Body_Panel_Steel_Regen=3,
    IA_Attach_Body_Door_Steel_Resist_Physical=3,
    IA_Attach_Body_Door_Titanium_Resist_Radiation=3,
    IA_Attach_Body_Door_Titanium_Resist_Electric=3,
    IA_Attach_Body_Door_Titanium_Resist_Physical=3,
    IA_Attach_Body_Door_Titanium_Double=3,
    IA_Attach_Body_Door_Titanium_Basic=3,
    IA_Attach_Body_Door_Steel_Regen=3,
    IA_Attach_Body_Bumper_Resist_Physical=3,
    IA_Attach_Body_Bumper_Absorb=3,
    IA_Attach_Body_Bumper_Magnet=3,
    IA_Attach_Headlight_Bright=3,
    IA_Attach_Headlight_ElectricResist=3,
    IA_Attach_Headlight_PhysResist=3,
}
-- The complete highlight widget reserves a second row and a glyph gutter even
-- without an inventory instance. Use its health widget in a bounded canvas.
local Pointer=require("b01pointer")
local function buildCabCard(p,pc)
    local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local w=lib:Create(pc,StaticFindObject("/Script/UMG.UserWidget"),pc)
    assert(valid(w) and valid(w.WidgetTree),"truck card")
    p.root=w;p.truck=true
    local tree=w.WidgetTree
    local serial=0
    local function make(cls)
        serial=serial+1
        return StaticConstructObject(StaticFindObject("/Script/UMG."..cls),tree,FName("CabPart"..serial))
    end
    local root=make("CanvasPanel");tree.RootWidget=root
    local ink={R=.002,G=.003,B=.002,A=.87}
    local black={R=.004,G=.006,B=.005,A=1}
    local cream={R=.883,G=.915,B=.646,A=1}
    local faded={R=.54,G=.57,B=.37,A=1}
    local font=StaticFindObject("/Game/UI/Fonts/Font_Headset_Default.Font_Headset_Default")
    local function place(parent,o,x,y,width,height)
        local slot=parent:AddChildToCanvas(o)
        slot:SetPosition({X=x,Y=y});slot:SetSize({X=width,Y=height})
        o:SetVisibility(3)
        return slot
    end
    local card=make("CanvasPanel")
    local anchor=place(root,card,0,112,482,168)
    anchor:SetAnchors({Minimum={X=.5,Y=.5},Maximum={X=.5,Y=.5}})
    anchor:SetAlignment({X=.5,Y=0})
    anchor:SetPosition({X=0,Y=112});anchor:SetSize({X=482,Y=168})
    local function box(parent,x,y,a,b,color)
        local o=make("Border")
        o:SetBrushColor(color)
        return o,place(parent,o,x,y,a,b)
    end
    local function text(parent,x,y,a,b,sz,color,center)
        local t=make("TextBlock");local f=t.Font;f.Size=sz
        if valid(font) then f.FontObject=font end
        t:SetFont(f);t:SetJustification(center and 1 or 0)
        t:SetColorAndOpacity({SpecifiedColor=color,ColorUseRule=0})
        local fit=make("ScaleBox")
        fit:SetClipping(1)
        pcall(function() fit:SetStretch(2);fit:SetStretchDirection(1) end)
        local inner=fit:SetContent(t)
        pcall(function()
            inner:SetHorizontalAlignment(center and 2 or 1)
            inner:SetVerticalAlignment(2)
        end)
        place(parent,fit,x,y,a,b)
        local prior
        return function(str)
            if prior~=str then t:SetText(FText(str));prior=str end
        end
    end
    local function game(path)
        local name=path:match("([^/]+)$")
        local cls=StaticFindObject("/Game/UI/"..path.."."..name.."_C")
        if valid(cls) then
            local u=lib:Create(pc,cls,pc)
            if valid(u) then return u end
        end
    end
    local function sprite(parent,x,y,a,b,tint)
        local img=make("Image")
        img:SetColorAndOpacity(tint)
        place(parent,img,x,y,a,b)
        img:SetVisibility(1)
        local previous,loaded
        return function(path)
            if path==previous then return loaded end
            previous=path
            loaded=pcall(function()
                assert(path)
                local tex=StaticFindObject(path)
                if not valid(tex) then pcall(LoadAsset,path);tex=StaticFindObject(path) end
                assert(valid(tex));img:SetBrushFromTexture(tex,false)
            end)
            img:SetVisibility(loaded and 3 or 1)
            return loaded
        end
    end
    -- All dimensions in Slate units. Neither the icon texture nor the controls
    -- can influence the header's geometry or push it away from the reticle.
    box(card,0,0,482,70,ink)
    box(card,0,0,2,70,cream)
    box(card,16,6,58,58,cream)
    box(card,19,9,52,52,black)
    box(card,20,10,50,50,cream)
    local icon=sprite(card,22,12,46,46,black)
    local missing=text(card,22,12,46,46,18,black,true)
    local title=text(card,85,9,276,30,16,cream,false)
    box(card,374,0,2,70,cream)
    local tier=text(card,381,9,94,23,14,faded,true)
    local percent=text(card,381,34,94,26,16,cream,true)
    local rail=make("CanvasPanel")
    place(card,rail,85,44,276,11)
    rail:SetClipping(1)
    local loadedBar,health=pcall(game,"CarEquipment/UMG_HealthBar")
    if loadedBar and health then
        p.info=health;place(rail,health,0,0,276,11)
    end
    local track=make("CanvasPanel")
    place(rail,track,0,0,276,11)
    box(track,0,0,276,11,cream);box(track,2,2,272,7,black)
    local fill,fillSlot=box(track,2,2,272,7,cream)
    local hold,holdSlot=box(card,0,72,482,3,cream)
    hold:SetVisibility(1)
    local actions=make("CanvasPanel")
    place(card,actions,0,79,482,48)
    local strip,stripSlot=box(actions,0,0,482,48,ink)
    local function cell()
        local node=make("CanvasPanel")
        local slot=place(actions,node,0,0,110,48)
        node:SetClipping(1)
        local line=box(node,0,9,2,30,cream)
        return {node=node,slot=slot,line=line}
    end
    local function cap(c,held)
        local n=c.node
        box(n,17,9,32,31,cream);box(n,19,11,28,27,black)
        if held then
            for i=0,3 do box(n,29+i,2+i,8-2*i,1,cream) end
        end
        c.key=text(n,20,11,26,27,14,cream,true)
        c.icon=sprite(n,60,8,33,33,cream)
        c.fallback=text(n,51,9,58,31,11,cream,true)
    end
    local function symbol(c,key,name,alt)
        c.key(key)
        local ok=c.icon("/Game/UI/Icons/HUD/"..name.."."..name)
        c.fallback(ok and "" or alt)
    end
    local enter,door,lid,mount,inspect=cell(),cell(),cell(),cell(),cell()
    box(lid.node,7,9,29,31,cream);box(lid.node,9,11,25,27,black)
    local lidKey=text(lid.node,10,11,23,27,14,cream,true)
    local lidVerb=text(lid.node,39,9,68,31,12,cream,true)
    cap(enter,false);cap(door,true);cap(inspect,false)
    symbol(inspect,"C","HUD-Scan","Осмотр")
    local fallback=make("CanvasPanel");place(mount.node,fallback,0,0,110,48)
    local backup={node=fallback};cap(backup,true)
    local ready,bind=pcall(game,"InputWidget/UMG_BindKeyIconPrompts")
    if ready and bind then
        p.bind=bind
        bind.ForHoldPress=true;bind.AlwaysVisible=true
        bind.ActionBind=FName("SwapEquipment")
        place(mount.node,bind,12,3,86,42)
        pcall(function()bind:SetListenForEvents(false)end)
    end
    local detail=make("CanvasPanel")
    place(card,detail,0,132,482,34)
    box(detail,0,0,482,34,ink)
    local desc=text(detail,8,2,466,30,13,cream,true)
    local function commands(part,action)
        local list={}
        for _,c in ipairs({enter,door,lid,mount,inspect}) do c.node:SetVisibility(1) end
        if part.hatch then
            lidKey(part.use);lidVerb(part.opened and "Закрыть" or "Открыть")
            list[#list+1]=lid
        elseif part.door then
            if part.doorSide=="left" or (not part.doorSide and part.slot==12) then
                symbol(enter,part.use,"HUD-Enter-Car","Сесть")
                list[#list+1]=enter
            end
            symbol(door,part.use,part.opened and "HUD-Car-Door-Closed" or "HUD-Car-Door-Open",part.opened and "Закрыть" or "Открыть")
            list[#list+1]=door
        end
        if action then
            local put=action=="ToolPrimaryUse"
            symbol(backup,put and "ЛКМ" or "R",put and "HUD-Install" or "HUD-Uninstall",part.verb)
            list[#list+1]=mount
        end
        list[#list+1]=inspect
        local start=(482-110*#list)/2
        stripSlot:SetPosition({X=start,Y=0});stripSlot:SetSize({X=110*#list,Y=48})
        for i,c in ipairs(list) do
            c.slot:SetPosition({X=start+110*(i-1),Y=0})
            c.line:SetVisibility(i>1 and 3 or 1);c.node:SetVisibility(3)
        end
    end
    -- All attachments are local to the same viewport widget. No manager-owned UMG widgets are reparented.
    local function dock(x,y,w,h,ax,ay,sx,sy)
        local node=make("CanvasPanel")
        local s=place(root,node,x,y,w,h)
        s:SetAnchors({Minimum={X=ax,Y=ay},Maximum={X=ax,Y=ay}})
        s:SetAlignment({X=sx,Y=sy})
        s:SetPosition({X=x,Y=y});s:SetSize({X=w,Y=h})
        node:SetVisibility(1)
        return node,s
    end
    local gold={R=1,G=.72,B=.01,A=1}
    local cyan={R=0,G=.76,B=1,A=1}
    local glass={R=.004,G=.006,B=.005,A=.72}
    p.pointer=Pointer.build(root,make,cream)
    local function buildGauge()
        local node,slotGauge=dock(0,112,350,100,.5,.5,.5,0)
        p.slotGauge=slotGauge
        p.gauge=node
        box(node,0,0,350,70,glass)
        box(node,0,0,2,70,cream);box(node,348,0,2,70,cream)
        local cap=sprite(node,14,13,44,44,cream)
        local label=text(node,71,5,264,31,16,cream,false)
        text(node,65,37,20,25,15,cream,true)("E")
        text(node,315,37,20,25,15,cream,true)("F")
        box(node,91,44,218,10,black)
        local bar,slot=box(node,91,44,218,10,gold)
        p.gaugeSlot=slot
        local progress,amount=box(node,0,70,350,3,cyan)
        p.chargeProgress=progress
        for _,x in ipairs({90,199,308}) do box(node,x,39,3,20,cream) end
        local foot=box(node,42,74,266,25,glass)
        local status=text(node,46,74,258,25,14,cream,true)
        local source
        return function(name,part)
            label(name);status(part.subtitle or "")
            progress:SetVisibility(part.charging and 3 or 1)
            if part.charging then amount:SetSize({X=350*math.max(0,math.min(1,part.charging)),Y=3}) end
            foot:SetVisibility(part.subtitle and 3 or 1)
            if source~=part.slot then
                source=part.slot
                local fuel=source==41
                cap(fuel and "/Game/UI/Icons/HUD/Gas-Cap.Gas-Cap" or nil)
                bar:SetBrushColor(fuel and gold or cyan)
            end
            slot:SetSize({X=218*math.max(0,math.min(100,part.level or 0))/100,Y=10})
        end
    end
    local function buildCompare()
        local group,slot=dock(25,0,310,350,0,.49,0,.5)
        p.comparison=group
        local rows={}
        local function row(i)
            local n=make("CanvasPanel")
            place(group,n,0,70*(i-1),310,66)
            box(n,0,0,310,66,glass)
            local a=box(n,0,0,3,66,cream)
            local b=box(n,307,0,3,66,cream)
            local tile=box(n,13,8,50,50,cream)
            local image=sprite(n,16,11,44,44,black)
            local plain=text(n,73,3,227,22,12,cream,false)
            local selected=text(n,73,3,227,22,12,gold,false)
            local model=text(n,73,41,227,21,11,faded,false)
            local number=text(n,250,22,52,21,12,cream,true)
            box(n,73,29,174,7,black)
            local line,fill=box(n,73,29,174,7,cream)
            return function(r)
                n:SetVisibility(r and 3 or 1)
                if not r then return end
                local col=r.selected and gold or (r.hp<0 and faded or cream)
                for _,obj in ipairs({a,b,tile,line}) do obj:SetBrushColor(col) end
                plain(r.selected and "" or r.label);selected(r.selected and r.label or "")
                image(r.icon);model(r.name)
                number(r.hp<0 and "—" or r.hp.."%")
                fill:SetSize({X=174*math.max(0,r.hp)/100,Y=7})
            end
        end
        return function(list)
            slot:SetSize({X=310,Y=#list*70})
            for i=1,math.max(#rows,#list) do
                if not rows[i] then rows[i]=row(i) end
                rows[i](list[i])
            end
        end
    end
    local function buildRecipe()
        local node=dock(-26,12,326,160,1,.5,1,0)
        p.recipe=node
        box(node,0,0,326,46,cream);box(node,2,2,322,42,{R=.012,G=.11,B=.19,A=1})
        local image=sprite(node,7,5,36,36,cream)
        local label=text(node,51,5,265,36,16,cream,false)
        local back,slot=box(node,12,46,302,114,glass)
        text(node,24,47,278,23,12,cyan,false)("ЧЕРТЁЖ   /   НЕ ИЗУЧЕНО")
        local lines={}
        for i=1,4 do lines[i]=text(node,24,70+(i-1)*21,278,21,13,cream,false) end
        return function(name,part,r)
            image(part.icon);label(name)
            local cost=r.cost or {}
            slot:SetSize({X=302,Y=28+21*#cost})
            for i=1,4 do lines[i](cost[i] or "") end
        end
    end
    -- Post 07 uses the short station header or the taller fuel header. Keep
    -- the controls below both, without vehicle tier, removal, or health UI.
    local function buildStation()
        local node,slot=dock(0,146,500,130,.5,.5,.5,0)
        p.post=node;p.postSlot=slot
        local function row(x,y,w,h)
            local o=make("CanvasPanel")
            return o,place(node,o,x,y,w,h)
        end
        local function journal(n,x,y)
            box(n,x,y,19,19,cream);box(n,x+1,y+1,17,17,black)
            local check=box(n,x+3,y+3,13,13,cream)
            text(n,x+27,y-4,106,26,14,cream,false)("ЖУРНАЛ")
            return check
        end
        local line=row(51,0,398,36)
        box(line,0,0,398,36,glass)
        box(line,0,3,2,30,cream);box(line,251,3,2,30,cream)
        local title=text(line,22,3,224,30,15,cream,false)
        local js=journal(line,267,9)
        local tank=row(0,0,500,70)
        box(tank,0,0,500,70,glass)
        box(tank,0,0,2,70,cream);box(tank,356,0,2,70,cream)
        box(tank,18,12,46,46,cream);box(tank,20,14,42,42,black)
        local nozzle=sprite(tank,23,17,36,36,cream)
        local fuelIcon=nozzle("/Game/UI/Icons/HUD/Gas-Cap.Gas-Cap")
        if not fuelIcon then text(tank,20,21,42,26,13,cream,true)("БАК") end
        text(tank,77,5,261,29,16,cream,false)("Бензоколонка")
        text(tank,77,34,17,26,14,cream,true)("E")
        text(tank,327,34,17,26,14,cream,true)("F")
        box(tank,99,42,218,10,black)
        local _,amount=box(tank,99,42,218,10,gold)
        for _,x in ipairs({98,206,315}) do box(tank,x,37,3,20,cream) end
        local jf=journal(tank,368,25)
        local controls,pos=row(0,44,500,52)
        local backdrop,backSlot=box(controls,0,0,500,52,glass)
        local _,progress=box(controls,0,0,1,3,gold)
        local use=make("CanvasPanel")
        local useSlot=place(controls,use,0,0,106,52)
        local function keycap(parent,x)
            box(parent,x+2,11,28,30,cream);box(parent,x,13,32,26,cream)
            box(parent,x+3,13,26,26,black);box(parent,x+2,14,28,24,black)
        end
        keycap(use,14)
        local press=text(use,16,13,28,26,15,cream,true)
        local hand=sprite(use,57,9,35,34,cream)
        local action=text(use,48,9,57,34,12,cream,true)
        local notice=make("CanvasPanel")
        local tipSlot=place(controls,notice,0,0,240,52)
        local tip=text(notice,6,10,228,31,13,cream,true)
        local journalKey=make("CanvasPanel")
        local bookSlot=place(controls,journalKey,0,0,106,52)
        box(journalKey,0,10,2,32,cream)
        keycap(journalKey,16)
        -- HeadsetAction (Tab) stays with the game's own input handler.
        local tab=text(journalKey,18,12,28,28,12,cream,true)
        local page=sprite(journalKey,58,8,35,36,cream)
        if not page("/Game/UI/Icons/HUD/HUD-Misc-Book.HUD-Misc-Book") then
            text(journalKey,51,9,55,34,11,cream,true)("Журнал")
        end
        return function(name,part,frac)
            local fuel=part.station=="fuel"
            line:SetVisibility(fuel and 1 or 3);tank:SetVisibility(fuel and 3 or 1)
            title(name)
            js:SetVisibility(part.known and 3 or 1);jf:SetVisibility(part.known and 3 or 1)
            amount:SetSize({X=218*math.min(100,math.max(0,part.level or 0))/100,Y=10})
            local active=part.use~=nil
            local msg=part.status or ""
            local extra=msg~="" and (active and 240 or 321) or 0
            local width=106+(active and 106 or 0)+extra
            local x=(500-width)/2
            pos:SetPosition({X=0,Y=fuel and 78 or 44})
            backSlot:SetPosition({X=x,Y=0});backSlot:SetSize({X=width,Y=52})
            use:SetVisibility(active and 3 or 1)
            if active then
                press(part.use)
                useSlot:SetPosition({X=x,Y=0})
                local iconName=fuel and not part.dispensing and "HUD-To-Hand" or "HUD-Interact"
                local loaded=hand("/Game/UI/Icons/HUD/"..iconName.."."..iconName)
                action(loaded and "" or "Действие")
            end
            bookSlot:SetPosition({X=x+width-106,Y=0})
            tab(part.headset or "Tab")
            notice:SetVisibility(extra>0 and 3 or 1)
            if extra>0 then tipSlot:SetPosition({X=x+(active and 106 or 0)+(extra-240)/2,Y=0}) end
            tip(msg)
            progress:SetPosition({X=x,Y=0})
            progress:SetSize({X=width*math.max(0,math.min(1,frac or 0)),Y=3})
            Pointer.bind(p.pointer,part,slot,146,fuel and 0 or 34)
        end
    end
    local gauge,compare,recipe,station
    local function focus(name,part)
        local info=part.inspect
        local bp=info and info.blueprint
        card:SetVisibility(part.meter and 1 or 3)
        if part.meter then
            gauge=gauge or buildGauge()
            gauge(name,part)
        end
        if info then
            compare=compare or buildCompare()
            compare(info.rows)
        end
        if bp then
            recipe=recipe or buildRecipe()
            recipe(name,part,bp)
        end
        if p.gauge then p.gauge:SetVisibility(part.meter and 3 or 1) end
        if p.comparison then p.comparison:SetVisibility(info and 3 or 1) end
        if p.recipe then p.recipe:SetVisibility(bp and 3 or 1) end
        if part.meter then
            Pointer.bind(p.pointer,part,p.slotGauge,112,part.subtitle and 1 or 30)
        else
            Pointer.bind(p.pointer,part,anchor,112,part.detail and 0 or 41)
        end
        return part.meter
    end
    function p.paint(name,action,progress,hp,part)
        p.station=part.station
        if p.post then p.post:SetVisibility(p.station and 3 or 1) end
        if p.station then
            card:SetVisibility(1)
            if p.gauge then p.gauge:SetVisibility(1) end
            if p.comparison then p.comparison:SetVisibility(1) end
            if p.recipe then p.recipe:SetVisibility(1) end
            station=station or buildStation()
            p.post:SetVisibility(3)
            station(name,part,progress)
            return
        end
        if focus(name,part) then return end
        if p.item~=part.id then
            p.item=part.id
            p.iconLoaded=icon(part.icon)
            missing(p.iconLoaded and "" or "?")
            local n=cabTier[part.id]
            tier(n and ("Tier "..n) or "")
        end
        title(name);percent(part.value or "")
        local value=hp and math.max(0,math.min(1,hp/100))
        if p.lastHealth~=value or not p.initialized then
            p.lastHealth=value;p.initialized=true
            rail:SetVisibility(value and 3 or 1)
            if value then
                local shown=p.info and pcall(function()p.info:SetPercent(value)end)
                if p.info then p.info:SetVisibility(shown and 3 or 1) end
                track:SetVisibility(shown and 1 or 3)
                if not shown then
                    fillSlot:SetSize({X=value*272,Y=7})
                    fill:SetBrushColor(value<=.2 and {R=1,G=.32,B=.06,A=1} or cream)
                end
            end
        end
        local held=action and progress and math.max(0,math.min(1,progress)) or nil
        local signature=table.concat({part.hatch or "",part.door or "",part.doorSide or "",part.use or "",action or "",part.opened and "1" or "0"},"|")
        if signature~=p.commands then commands(part,action);p.commands=signature end
        if p.bind and action then
            local ok=pcall(function()
                if p.action~=action then
                    bind.ActionBind=FName(action)
                    bind["Set Action Bind"](bind);bind["Set Show Hold"](bind)
                    bind["Set Bind Icon Visible"](bind,true)
                end
                bind["Set Held Percent"](bind,held or 0)
            end)
            if not ok then bind:SetVisibility(1);p.bind=nil end
        end
        p.action=action
        fallback:SetVisibility(p.bind and 1 or 3)
        hold:SetVisibility(held and 3 or 1)
        if held then holdSlot:SetSize({X=482*held,Y=3}) end
        detail:SetVisibility(part.detail and 3 or 1)
        if part.detail then desc(part.detail) end
    end
    root:SetVisibility(3);w:SetVisibility(3);w:AddToViewport(17000)
end
local function mountHUD(pc,title,action,progress,hp,part,outline)
    local panel=nativeUI
    if part then
        if not panel.truck or not valid(panel.root) or not panel.root:IsInViewport() then
            clearNative();panel=nativeUI
            buildCabCard(panel,pc)
        end
        panel.paint(title,action,progress,hp,part)
        return
    elseif panel.truck then
        clearNative();panel=nativeUI
    end
    if not valid(panel.root) or not panel.root:IsInViewport() then
        clearNative()
        panel=nativeUI
        local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        local root=lib:Create(pc,StaticFindObject("/Script/UMG.UserWidget"),pc)
        assert(valid(root) and valid(root.WidgetTree),"mount canvas")
        panel.root=root
        local tree=root.WidgetTree
        local seq=0
        local function make(c)
            seq=seq+1
            return StaticConstructObject(StaticFindObject("/Script/UMG."..c),tree,FName("BayHold"..seq))
        end
        local function game(path)
            local name=path:match("([^/]+)$")
            local cls=StaticFindObject("/Game/UI/"..path.."."..name.."_C")
            if not valid(cls) then return nil end
            local obj=lib:Create(pc,cls,pc)
            if valid(obj) then return obj end
        end
        local canvas=make("CanvasPanel");tree.RootWidget=canvas
        local row,col=make("HorizontalBox"),make("VerticalBox")
        local cream={R=.883,G=.915,B=.646,A=1}
        local ink={R=.008,G=.011,B=.009,A=.93}
        local function border(child,c,x,y)
            local b=make("Border")
            b:SetPadding({Left=x,Top=y,Right=x,Bottom=y});b:SetBrushColor(c)
            if child then b:SetContent(child) end
            return b
        end
        local function label(pt)
            local t=make("TextBlock");local f=t.Font;f.Size=pt
            local font=StaticFindObject("/Game/UI/Fonts/Font_Headset_Default.Font_Headset_Default")
            if valid(font) then f.FontObject=font end
            t:SetFont(f);t:SetColorAndOpacity({SpecifiedColor=cream,ColorUseRule=0})
            t:SetShadowOffset({X=1,Y=1});t:SetShadowColorAndOpacity({R=0,G=0,B=0,A=1})
            return t
        end
        local function line(width,height)
            local box=make("SizeBox")
            box:SetWidthOverride(width);box:SetHeightOverride(height)
            local strip=make("HorizontalBox");box:SetContent(strip)
            local fill=make("SizeBox");fill:SetWidthOverride(0);fill:SetHeightOverride(height)
            local paint=border(nil,cream,0,0);fill:SetContent(paint)
            strip:AddChildToHorizontalBox(fill)
            local frame=border(border(box,ink,2,2),cream,1,1)
            frame:SetVisibility(1)
            return function(value)
                frame:SetVisibility(value~=nil and 3 or 1)
                if value~=nil then
                    fill:SetWidthOverride(width*value)
                    paint:SetVisibility(value>0 and 3 or 1)
                    if height>4 then
                        paint:SetBrushColor(value<=.2 and {R=.92,G=.26,B=.05,A=1} or cream)
                    end
                end
            end,frame
        end
        local ok,bind=pcall(game,"InputWidget/UMG_BindKeyIconPrompts")
        if ok and bind then
            panel.bind=bind
            bind.ActionBind=FName(action or "ToolPrimaryUse")
            bind.ForHoldPress=true;bind.AlwaysVisible=true
            row:AddChildToHorizontalBox(bind):SetVerticalAlignment(2)
        end
        panel.key=label(16)
        local keys=make("VerticalBox")
        keys:AddChildToVerticalBox(border(border(panel.key,ink,7,3),cream,1,1)):SetHorizontalAlignment(2)
        local step,bar=line(53,3);panel.step=step
        keys:AddChildToVerticalBox(bar):SetPadding({Left=0,Top=3,Right=0,Bottom=0})
        panel.keys=keys;keys:SetVisibility(1)
        row:AddChildToHorizontalBox(keys):SetVerticalAlignment(2)
        local cell=row:AddChildToHorizontalBox(col)
        cell:SetVerticalAlignment(2);cell:SetPadding({Left=8,Top=0,Right=0,Bottom=0})
        local ready,info=pcall(game,"Inventory/ItemWidgets/HighlightWidget/UMG_HighlightWidget_BasicInfo_HUD")
        if ready and info then
            panel.info=info
            col:AddChildToVerticalBox(info)
        end
        panel.label=label(16)
        panel.caption=border(panel.label,ink,9,4);panel.caption:SetVisibility(1)
        col:AddChildToVerticalBox(panel.caption)
        local health,track=line(178,7);panel.health=health
        col:AddChildToVerticalBox(track):SetHorizontalAlignment(1)
        local slot=canvas:AddChildToCanvas(row)
        slot:SetAnchors({Minimum={X=.5,Y=.5},Maximum={X=.5,Y=.5}})
        slot:SetAlignment({X=.5,Y=0});slot:SetPosition({X=0,Y=62});slot:SetAutoSize(true)
        panel.pointer=Pointer.build(canvas,make,cream)
        panel.rowSlot=slot
        canvas:SetVisibility(3);root:SetVisibility(3);root:AddToViewport(17000)
        if panel.info then
            pcall(function() info:SetIconVisible(false) end)
            pcall(function() info:SetCriticalIconVisible(false) end)
            pcall(function() info:SetCheckboxVisible(false,false) end)
            pcall(function() info:SetBatteryFuelInfo(false) end)
        end
        if panel.bind then pcall(function() bind:SetListenForEvents(false) end) end
    end
    Pointer.bind(panel.pointer,outline,panel.rowSlot,62,0)
    local pct=hp and math.max(0,math.min(1,hp/100)) or nil
    local held=action and progress and math.max(0,math.min(1,progress)) or nil
    local bind=panel.bind
    if bind then
        local ok=pcall(function()
            if action and action~=panel.action then
                bind.ActionBind=FName(action)
                bind["Set Action Bind"](bind)
                bind["Set Show Hold"](bind)
                pcall(function() bind["Set Bind Icon Visible"](bind,true) end)
            end
            bind:SetVisibility(action and 3 or 1)
            bind["Set Held Percent"](bind,held or 0)
        end)
        if not ok then
            pcall(function() bind:SetVisibility(1) end)
            panel.bind=nil
        end
    end
    local manual=action and not panel.bind
    panel.keys:SetVisibility(manual and 3 or 1)
    if manual then panel.key:SetText(FText(action=="SwapEquipment" and "R" or "ЛКМ")) end
    panel.step(manual and held or nil)
    panel.action=action
    local info=panel.info
    if info and panel.text~=title then
        if not pcall(function() info:SetTitleText(FText(title)) end) then
            pcall(function() info:SetVisibility(1) end)
            panel.info=nil;info=nil
        end
    end
    if not info then
        panel.caption:SetVisibility(3)
        if panel.text~=title then panel.label:SetText(FText(title)) end
    end
    panel.text=title
    if panel.lastHealth~=pct or not panel.initialized then
        panel.initialized=true;panel.lastHealth=pct
        local ok=info and pcall(function()
            local group=info.HealthDurabilityBar
            assert(valid(group) and valid(group.HealthBar))
            group:SetVisibility(pct and 3 or 1)
            if not pct then return end
            if valid(info.HealthAndSEs) then info.HealthAndSEs:SetVisibility(3) end
            if valid(group.BreakBar) then group.BreakBar:SetVisibility(1) end
            group.HealthBar:SetVisibility(3)
            group.HealthBar:SetPercent(pct)
            pcall(function()
                local out={};group:GetHealthColor(pct,out)
                if out.Color then group.HealthBar:SetForegroundColor(out.Color) end
            end)
        end)
        if not ok and info then pcall(function() info.HealthDurabilityBar:SetVisibility(1) end) end
        panel.health(not ok and pct or nil)
    end
end

local function drawDash(a)
    local d=ui.dash
    if not d then return false end
    if not a then
        if d.on then d.frame:SetVisibility(1);d.on=false end
        return false
    end
    set(d.speed,"baySpeed",string.format("%d км/ч",math.floor(math.abs(a.v)*.036)))
    set(d.drive,"bayDrive",string.format("%s   %d об/мин",a.v<0 and "R" or "D"..a.trans,math.floor(a.rpm)))
    set(d.odo,"bayOdo",string.format("%.1f км   Наддув %d%%\nМотор %.0f°  Впуск %.0f°  ОЖ %.0f%%",a.km,math.floor(a.boost*100+.5),a.temp or 22,a.air or 22,a.fluid or 100)..(a.modules and a.modules~="" and ("\n"..a.modules) or ""))
    for i,v in ipairs({a.fuel,a.battery,a.fluid or 100}) do
        local bar=d.bars[i]
        local p=math.max(0,math.min(100,math.ceil(v)))
        if bar.p~=p then
            local c=p<=20 and COLOR.warn or CREAM
            bar.fill:SetWidthOverride(1.46*p);bar.ink:SetVisibility(p>0 and 3 or 1)
            bar.ink:SetBrushColor({R=c.R,G=c.G,B=c.B,A=1})
            bar.t:SetColorAndOpacity({SpecifiedColor={R=c.R,G=c.G,B=c.B,A=1},ColorUseRule=0})
            set(bar.t,"bayValue"..i,p.."%");bar.p=p
        end
    end
    if not d.on then d.frame:SetVisibility(3);d.on=true end
    return true
end
-- Called by the 16 ms vehicle loop, after all hinge and wheel transforms.
-- The slower inventory HUD loop still owns the labels, progress and input.
function M.trackTruck(part,component)
    local panel=nativeUI
    if panel.station then return end
    if not panel.on or not panel.pointer or not valid(panel.root) then return end
    local p=panel.pointer
    if not part or not valid(component) or not ui or ui.menu or transitionOn or not panel.root:IsInViewport() then
        Pointer.hide(p);return
    end
    local pc=UEHelpers.GetPlayerController()
    if not valid(pc) or pc.bShowMouseCursor then Pointer.hide(p);return end
    local ok,err=pcall(Pointer.follow,p,part,component,pc)
    if not ok then
        Pointer.hide(p)
        if not p.warned then p.warned=true;log("PT|B01 pointer %s",tostring(err)) end
    end
end
-- Explicit B01 title-world test, off-screen.
function M.checkTruckCard(pc,card)
    mountHUD(pc,card.title,card.action,card.progress,card.hp,card.part,card.outline)
    nativeUI.root:SetVisibility(1)
    if card.sample then
        local x,y,w,h=Pointer.project(pc,card.sample)
        local p=nativeUI.pointer
        assert(x and math.abs(x-w*.5)>3 and Pointer.draw(p,x,y,w,h),"project pointer")
        local v=p.dot.slot:GetPosition()
        assert(math.abs(v.X+7-x)<.05 and math.abs(v.Y+7-y)<.05,"pointer position")
        Pointer.hide(p)
    end
    local out={not not nativeUI.info,not not nativeUI.bind,not not nativeUI.iconLoaded}
    clearNative()
    return table.unpack(out)
end
local function updateBay(fallback)
    local a=M.bayDash
    if a and (M.bayHint~=a.key or os.clock()-a.time>.65) then M.bayDash=nil;a=nil end
    local ok,drawn=pcall(drawDash,a)
    if not ok and ui.dash then
        pcall(function() ui.dash.frame:SetVisibility(1) end)
        ui.dash=nil;log("PT|dashboard %s",tostring(drawn))
    elseif ok and drawn then fallback=a.action end
    local post=M.postCard
    local card=post and post.key==M.bayHint and os.clock()-post.time<.18 and post or M.bayCard
    if card and card.key==M.bayHint and os.clock()-card.time<.65 and os.clock()>=(ui.retryCard or 0) then
        local success,err=pcall(function()
            local pc=UEHelpers.GetPlayerController()
            assert(valid(pc))
            mountHUD(pc,card.title,card.action,card.progress,card.hp,card.part,card.outline)
            if card==post and nativeUI.pointer then
                local ptr=nativeUI.pointer
                if card.pin and not pc.bShowMouseCursor and not ui.menu and not transitionOn then
                    Pointer.draw(ptr,Pointer.project(pc,card.pin))
                else Pointer.hide(ptr) end
            end
            if not nativeUI.on then nativeUI.root:SetVisibility(3);nativeUI.on=true end
        end)
        if success then return nil end
        ui.retryCard=os.clock()+4
        pcall(clearNative)
        if not ui.cardError then log("PT|bay card fallback %s",tostring(err));ui.cardError=true end
    end
    if nativeUI.on then
        nativeUI.on=false;nativeUI.action=nil;nativeUI.initialized=false
        if nativeUI.pointer and valid(nativeUI.root) then pcall(Pointer.hide,nativeUI.pointer) end
        pcall(function() if valid(nativeUI.root) then nativeUI.root:SetVisibility(1) end end)
    end
    return fallback
end


local function signals(now,jam)
    local a=M.b01HUD
    if ui.menu or transitionOn or jam or (pausedAt and now-pausedAt<3) or (a and now-a.time>.35) then a=nil end
    local offset=a and a.driver and a.ignition and 128 or 90
    if (ui.hintY or 90)~=offset then
        ui.hintSlot:SetPosition({X=0,Y=offset});ui.hintY=offset
    end
    if not a and not ui.signals then return end
    local pc=UEHelpers.GetPlayerController()
    if not ui.signals and valid(pc) and not ui.signalsFailed then
        local ok,n=pcall(Signals.build,ui.widget.WidgetTree,ui.signalCanvas,pc,text,valid)
        if ok then ui.signals=n
        else ui.signalsFailed=true;log("PT|B01 signals build %s",tostring(n)) end
    end
    if ui.signals then Signals.update(ui.signals,a,pc,valid) end
end
-- Animate the small timer on driving frames. Bearing and distance use the slower HUD loop.
function M.refreshIgnition()
    if not ui or not ui.signals or ui.menu or transitionOn or not M.b01HUD then return end
    if not M.b01HUD.ignition and not ui.signals.visible then return end
    if not valid(ui.widget) or not ui.widget:IsInViewport() then return end
    local now=os.clock()
    if (M.strayJam and now<M.strayJam) or (pausedAt and now-pausedAt<3) then return end
    pcall(Signals.ignition,ui.signals,M.b01HUD.ignition)
end
local function render()
    local now = os.clock()
    local zone=M.strayText
    if zone and M.strayUntil and now>M.strayUntil then zone=nil end
    if ui.zone then
        set(ui.zone,"straytext",zone or "")
        local vis=zone and 3 or 1
        if ui.cache.strayVis~=vis then ui.zone:SetVisibility(vis);ui.cache.strayVis=vis end
    end
    local jam=M.strayJam and now<M.strayJam
    if jam then M.bayDash=nil end
    local ok,err=pcall(signals,now,jam)
    if not ok and not ui.signalError then ui.signalError=true;log("PT|B01 signals %s",tostring(err)) end
    local hintText = updateBay(jam and "АРДА   /   НЕТ СИГНАЛА" or M.bayHint or hintText)
    local vv = introVote and 3 or 1
    if ui.cache.vv ~= vv then ui.cache.vv = vv; ui.vote:SetVisibility(vv) end
    if introVote then set(ui.vote,"vote",introVote) end
    local hv = hintText and 3 or 1
    if ui.cache.hv ~= hv then ui.cache.hv = hv; ui.hintRow:SetVisibility(hv) end
    if hintText then
        local key, rest = hintText:match("^%[(.-)%]%s*(.*)$")
        set(ui.hintKey, "hintKey", key or "")
        local kv = key and 3 or 1
        if ui.cache.hkv ~= kv then ui.cache.hkv = kv; ui.hintKeyBox:SetVisibility(kv) end
        set(ui.hint, "hint", rest or hintText)
    end
    local gv = progText and 3 or 1
    if ui.cache.gv ~= gv then ui.cache.gv = gv; ui.progText:SetVisibility(gv); ui.progFrame:SetVisibility(gv) end
    if progText then
        local f = math.max(0, math.min(1, progFrac or 0))
        set(ui.progText, "prog", string.format("%s  %d%%", progText, math.floor(f * 100)))
        local w = math.floor(f * PROG_W + 0.5)
        if ui.cache.pw ~= w then ui.cache.pw = w; ui.progFill:SetWidthOverride(w) end
    end
    -- the version: in the main menu, shortly after a load and with the F9 card; the game's HUD has no standing labels
    local lv = (panelText or now - ui.builtAt < LABEL_S or ui.menu) and 3 or 1
    if ui.cache.lv ~= lv then ui.cache.lv = lv; ui.label:SetVisibility(lv) end
    local pnv = panelText and 3 or 1
    if ui.cache.pnv ~= pnv then ui.cache.pnv = pnv; ui.card:SetVisibility(pnv) end
    if panelText then
        -- first line the title (caps, the game's card style), the rest the body
        local head, body = panelText:match("^([^\n]*)\n?(.*)$")
        set(ui.title, "title", head:upper())
        set(ui.panel, "panel", body)
    end
    local pv = (pausedAt and now - pausedAt < 3 and not transitionOn) and 3 or 1
    if ui.cache.pv ~= pv then
        ui.cache.pv = pv
        ui.banner:SetVisibility(pv)
        if pv == 3 then ui.banner:SetText(FText("Хост поставил игру на паузу")) end
    end
    for i = #feed, 1, -1 do if now - feed[i].t0 > LIFE then table.remove(feed, i) end end
    for i, t in ipairs(ui.lines) do
        local l = feed[math.max(1, #feed - LINES + 1) + i - 1] -- newest at the bottom, the last LINES shown
        local vis = l and 3 or 1
        if ui.cache["v" .. i] ~= vis then ui.cache["v" .. i] = vis; t:SetVisibility(vis) end
        if l then
            set(t, "t" .. i, label(l))
            if ui.cache["k" .. i] ~= l.kind then
                ui.cache["k" .. i] = l.kind
                local c = COLOR[l.kind] or COLOR.info
                t:SetColorAndOpacity({ SpecifiedColor = { R = c.R, G = c.G, B = c.B, A = 1 }, ColorUseRule = 0 })
            end
            -- no fade: the per-tick SetRenderOpacity crashed the host right after a guest joined (playtest 2026-10-21,
            -- AV in PenDriverPro+0x3160a56 reading 0x178, the same crash as the hands-on bot's)
        end
    end
end

-- feed ------------------------------------------------------------------------------------------------------------

local function push(fmt, kind, key, n)
    local now = os.clock()
    for _, l in ipairs(feed) do
        if now - l.t0 <= LIFE and ((key and l.key == key) or (not key and l.fmt == fmt and now - l.t0 < 3)) then
            if key then l.n = l.n + (n or 1); l.fmt = fmt end
            l.t0 = now
            return
        end
    end
    feed[#feed + 1] = { fmt = fmt, kind = kind or "info", key = key, n = n or 1, t0 = now }
    if #feed > LINES * 2 then table.remove(feed, 1) end
end

-- messages only during a session: post("Rex took %d item{s} from the trunk", "info", "loot.trunk", 2)
-- Quiet feed (owner request 2026-10-30): the game never narrates, so the feed keeps only what a player cannot see and needs
-- (the partner's loading, their own backpack and items, a resync); the rest (entered the car, picked up, repaired, anomaly hits,
-- objectives the game's own HUD shows) goes to the log. Session lines (joined, left, connection) are pushed directly and stay.
-- Mutation loudfeed: everything shows.
local KEEP = { "to load", "did not load", "death crate", "Backpack", "were lost", "resynced", "Controls reset", "Host is ", "patched",
    "heal", "full health", "Performance check" }
local LOUD = os.getenv("PT_MUTATE") == "loudfeed"
function M.post(fmt, kind, key, n)
    if not safety.active() then return end
    if not LOUD then
        local keep = false
        for _, k in ipairs(KEEP) do if fmt:find(k, 1, true) then keep = true break end end
        if not keep then log("PT|feed (quiet) %s", os.getenv("PT_MUTATE") == "nofeedfmt" and fmt or label({ fmt = fmt, n = n or 1 })); return end
    end
    push(fmt, kind, key, n)
end

-- the host's world is paused (Esc menu): pause.lua tells us every second; the label lapses 3 s after the last word
function M.hostPaused(on) pausedAt = on and os.clock() or nil end
-- transition.lua: the guest is on the host's loading screen or faded out (the host's world is paused while it spawns: no banner)
function M.transition(on) transitionOn = on end

-- the other player's name as this side knows it
function M.other()
    if hostName then return hostName end
    local a = next(names)
    if a and next(names, a) then return "A player" end -- several guests: ov.nameOf(pc) names the one meant
    return a or "Player"
end

-- false until a few seconds into a session: the first full state sync is not news
function M.settled() return sessionSince ~= nil and os.clock() - sessionSince > SETTLE end

function M.state() -- for tests: what the widget should hold
    return { label = "Pacific Together " .. common.MOD_VERSION, status = ui and ui.cache.status or "", lines = #feed, hint = hintText }
end

-- status ----------------------------------------------------------------------------------------------------------

local function playerStates(w)
    local out = {}
    local gs = w.GameState
    if valid(gs) then
        local a = gs.PlayerArray
        for i = 1, #a do if valid(a[i]) then out[#out + 1] = a[i] end end
    end
    return out
end

local function realName(ps)
    local n = common.displayPlayerName(ps)
    return not n:find("PT|", 1, true) and n ~= "" and n or nil
end

-- one player's name (3-4 players): x = a controller, a character or a PlayerState.PlayerId; M.other() when unknown
function M.nameOf(x)
    local ps
    if type(x) == "number" then
        local w = UEHelpers.GetWorld()
        for _, p in ipairs(valid(w) and playerStates(w) or {}) do if p.PlayerId == x then ps = p end end
    elseif valid(x) then ps = x.PlayerState end
    return valid(ps) and realName(ps) or M.other()
end

-- ARC energy, in run maps during a session: the guest's values are the host's (guestact.lua g.act.arc)
local function arcText()
    local screen = common.first("BP_Carpart_Internal_GobblerScreen_C")
    if not screen then return "" end
    local c, m = {}, {}
    screen:GetAnchorCharge(c, m)
    return string.format("ARC %.1f / %.1f", c.CurrentCharge, m.MaxCharge)
end
local function arc(show)
    local ok, str = pcall(arcText)
    str = (show and ok) and str or ""
    set(ui.arc, "arc", str)
    local v = str == "" and 1 or 3
    if ui.cache.av ~= v then ui.cache.av = v; ui.arc:SetVisibility(v) end
end
local function isRu()
    local ok, lang = pcall(require, "lang")
    return ok and lang and lang.current and lang.current() == "ru"
end
local function status()
    local mode = common.netMode()
    local w = UEHelpers.GetWorld()
    local s = package.loaded["session"]
    local join = s and s.join
    local connected, str = false, ""
    if mode == "listen" and valid(w) then
        local cur, kept, ping = {}, {}, 0
        for _, ps in ipairs(playerStates(w)) do
            local pc = ps:GetOwner()
            if valid(pc) and not pc:IsLocalController() then
                local n = realName(ps)
                if n then
                    cur[n] = true; ping = math.max(ping, ps.Ping * 4)
                    -- announced once its character exists: the PlayerState shows up while the guest still loads the map, and the line expired unseen
                    if names[n] or valid(pc.Pawn) then kept[n] = true end
                end
            end
        end
        local count = 0
        for n in pairs(cur) do count = count + 1 end
        for n in pairs(kept) do
            if not names[n] then
                push(n .. (seen[n] and " rejoined" or " joined"), "good")
                seen[n] = true
            end
        end
        for n in pairs(names) do if not cur[n] then push(n .. " left", "warn") end end
        names = kept
        if count > 0 then connected, str = true, string.format("Host \194\183 %d guest%s \194\183 %d ms", count, count == 1 and "" or "s", ping) end
    elseif mode == "client" or (join and s and s.wanted()) then
        local mine = valid(w) and UEHelpers.GetPlayerController()
        local host
        if mode == "client" and valid(w) and valid(mine) and valid(mine.PlayerState) then
            for _, ps in ipairs(playerStates(w)) do
                if ps:GetFullName() ~= mine.PlayerState:GetFullName() and realName(ps) then host = ps end
            end
            if host then
                hostName = realName(host)
                connected, str = true, string.format("Guest \194\183 %s \194\183 %d ms", hostName, mine.PlayerState.Ping * 4)
            end
        end
        if not connected then str = "Joining " .. tostring(join or "the host") .. "\226\128\166" end
        -- once this side has a character: during the map load the line expired unseen
        if connected and not greeted and valid(mine) and valid(mine.Pawn) then push("Connected to " .. hostName, "good"); greeted = true end
        if not connected then greeted = false end
        if not connected and wasConnected then push("Connection lost, rejoining", "warn") end
    end
    if connected then sessionSince = sessionSince or os.clock() else sessionSince, hostName = nil, nil end
    wasConnected = connected
    set(ui.status, "status", str)
    local v = str == "" and 1 or 3
    if ui.cache.sv ~= v then ui.cache.sv = v; ui.status:SetVisibility(v) end
    arc(connected and valid(w) and not UEHelpers.GetGameplayStatics():GetCurrentLevelName(w, true):ToString():find("Garage", 1, true))
end

-- High-Z interactive Cancel / Return-to-Menu overlay (Z=25000, above LoadingScreen Z=20000) shown ONLY while
-- the guest is connecting, reconnecting, or waiting for host — guarantees the player can never get stuck on loading!
local cancelUI = nil
local cancelCursorOn = false
local function destroyCancelUI()
    if cancelUI then
        pcall(function() if valid(cancelUI.w) then cancelUI.w:RemoveFromParent() end end)
        cancelUI = nil
    end
    if cancelCursorOn then
        cancelCursorOn = false
        pcall(function()
            local pc = UEHelpers.GetPlayerController()
            if valid(pc) and not ui.menu then
                pc.bShowMouseCursor = false
                StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):SetInputMode_GameOnly(pc)
            end
        end)
    end
end
local function updateCancelUI()
    local s = package.loaded["session"]
    local tr = package.loaded["transition"]
    local cs = s and s.connectState and s.connectState() or nil
    local ts = tr and tr.state and tr.state() or nil
    local waiting = (cs and cs.active) or (ts and ts.phase == "load")
    if not waiting then
        if cancelUI then destroyCancelUI() end
        return
    end
    local pc = UEHelpers.GetPlayerController()
    if not valid(pc) then return end
    -- ESC key immediately cancels connecting / returns to main menu
    local escPressed = false
    pcall(function() escPressed = pc:WasInputKeyJustPressed({ KeyName = FName("Escape") }) == true end)
    if escPressed then
        destroyCancelUI()
        if s and s.cancelConnect then s.cancelConnect(isRu() and "Подключение отменено" or "Connection cancelled") end
        return
    end
    if not cancelUI or not valid(cancelUI.w) or not cancelUI.w:IsInViewport() then
        local w = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):Create(pc, StaticFindObject("/Script/UMG.UserWidget"), pc)
        if not valid(w) or not valid(w.WidgetTree) then return end
        local tree = w.WidgetTree
        local canvas = StaticConstructObject(StaticFindObject("/Script/UMG.CanvasPanel"), tree, FName("PTCancelRoot"))
        tree.RootWidget = canvas
        local B = StaticFindObject("/Script/UMG.Border")
        local frame = StaticConstructObject(B, tree, FName("PTCancelFrame"))
        local inner = StaticConstructObject(B, tree, FName("PTCancelInner"))
        frame:SetBrushColor({ R = CREAM.R, G = CREAM.G, B = CREAM.B, A = 0.85 })
        frame:SetPadding({ Left = 1, Top = 1, Right = 1, Bottom = 1 })
        inner:SetBrushColor({ R = 0.012, G = 0.014, B = 0.012, A = 0.90 })
        inner:SetPadding({ Left = 20, Top = 10, Right = 20, Bottom = 10 })
        local row = StaticConstructObject(StaticFindObject("/Script/UMG.HorizontalBox"), tree, FName("PTCancelRow"))
        local info = text(tree, "PTCancelInfo", 15, "info", "body", 60, 0)
        row:AddChildToHorizontalBox(info):SetVerticalAlignment(2)
        local btn = StaticConstructObject(StaticFindObject("/Script/UMG.Button"), tree, FName("PTCancelBtn"))
        local btnTxt = text(tree, "PTCancelBtnTxt", 14, "warn", "small", 200, 1)
        btnTxt:SetText(FText(isRu() and "[ESC]  ОТМЕНИТЬ" or "[ESC]  CANCEL"))
        btn:SetContent(btnTxt)
        btn:SetBackgroundColor({ R = 0.14, G = 0.06, B = 0.02, A = 0.95 })
        local bSlot = row:AddChildToHorizontalBox(btn)
        bSlot:SetVerticalAlignment(2); bSlot:SetPadding({ Left = 18, Top = 0, Right = 0, Bottom = 0 })
        frame:SetContent(inner); inner:SetContent(row)
        local slot = canvas:AddChildToCanvas(frame)
        slot:SetAnchors({ Minimum = { X = 0.5, Y = 1 }, Maximum = { X = 0.5, Y = 1 } })
        slot:SetAlignment({ X = 0.5, Y = 1 })
        slot:SetPosition({ X = 0, Y = -48 })
        slot:SetAutoSize(true)
        w:AddToViewport(25000)
        cancelUI = { w = w, info = info, btn = btn, lastStr = "" }
        if not cancelCursorOn then
            cancelCursorOn = true
            pcall(function() pc.bShowMouseCursor = true end)
        end
    end
    -- Check clickable button press
    local clicked = false
    pcall(function() clicked = valid(cancelUI.btn) and cancelUI.btn:IsPressed() == true end)
    if clicked then
        destroyCancelUI()
        if s and s.cancelConnect then s.cancelConnect(isRu() and "Подключение отменено" or "Connection cancelled") end
        return
    end
    local ru = isRu()
    local msg
    if cs and cs.active then
        local verb = cs.retrying and (ru and "Переподключение к хосту" or "Reconnecting to host") or (ru and "Подключение к хосту" or "Connecting to host")
        msg = string.format("%s...  %d / %d %s", verb, math.floor(cs.elapsed), math.floor(cs.max), ru and "с" or "s")
    else
        msg = ru and "Ожидание загрузки хоста..." or "Waiting for host to load..."
    end
    if cancelUI.lastStr ~= msg then
        cancelUI.lastStr = msg
        cancelUI.info:SetText(FText(msg))
    end
end

-- A map change frees the widget with its world, and a call on the dead handle crashed the game (AV in a guest's zone load):
-- let go of it before the load and build a fresh one once the new world is up.
local tick, loading = 0, nil
RegisterLoadMapPreHook(function()
    pcall(function() if ui then ui.widget:RemoveFromParent() end end)
    pcall(clearNative)
    nativeUI={};M.b01HUD=nil;M.bayCard=nil;M.postCard=nil;M.bayDash=nil;M.bayHint=nil
    destroyCancelUI()
    ui, loading = nil, os.clock()
end)
RegisterLoadMapPostHook(function() loading = nil end)

local function update()
    if loading and os.clock() - loading < 30 then return end
    if ui == nil or not valid(ui.widget) or not ui.widget:IsInViewport() then
        ui = build()
        log("PT|overlay built=%s", tostring(ui ~= nil))
        if not ui then return end
        tick = 0
    end
    tick = tick + 1
    if tick % 5 == 1 then status() end
    pcall(updateCancelUI)
    render()
end

LoopInGameThreadWithDelay(100, function()
    local ok, err = pcall(update)
    if not ok then log("PT|error overlay %s", tostring(err)) end
end)

return M
