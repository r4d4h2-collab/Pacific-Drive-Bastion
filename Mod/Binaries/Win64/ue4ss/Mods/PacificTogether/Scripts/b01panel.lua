-- Per-truck instrument lighting. World-space paper dials are visible in
-- ambient light when off. No scene scans, polling input or separate HUD.
local M={}
-- IDs match rebuild.py. The same geometry with +32 uses its printed finish.
local printed={[1]=6,[11]=2,[12]=2,[13]=7,[14]=6,[15]=2,[16]=7,[17]=6,[18]=6,[19]=6,[20]=6}
local red={3.5,.075,.025}
local amber={2.75,1.08,.055}
local green={.12,2.38,.83}
local colors={
    [1]={1.84,1.61,1.42},[11]={2.26,1.96,1.43},
    [12]=red,[13]=amber,[14]=green,[15]=red,[16]=amber,[17]=green,
    [18]={1.25,1.15,1},[19]={1.25,1.12,.92},[20]={1.54,1.36,1.08}
}
function M.base(id)return printed[id-32] end
function M.emits(id)return colors[id]~=nil end
function M.begin(ctx)
    ctx.instruments={level=0,rows={},values={},cache={},dirty=true}
end
function M.skip(ctx,id)
    return printed[id-32] and ctx.instruments.single
end
function M.bind(ctx,c,i,id)
    local p=ctx.instruments
    if colors[id] then
        local r=p.rows[id] or {};p.rows[id]=r
        r[#r+1]={c=c,slot=i};p.dirty=true
        -- Both members are made before their parent part becomes visible.
        if p.single then return end
        if p.single==nil then
            local ok=pcall(function() c:SetMeshSectionVisible(i,false) end)
            p.single=not ok
        else
            c:SetMeshSectionVisible(i,false)
        end
    elseif printed[id-32] then
        local rows=p.rows[id-32];local row=rows[#rows]
        assert(row.c==c and row.slot+1==i,"B01 dial pairing")
        row.paired=true;p.dirty=true
    end
end
local function paint(ctx,p,id,level)
    local value=math.floor(level*64+.5)
    if not p.dirty and p.cache[id]==value then return end
    local mid=ctx.finishes[id]
    if not mid then return end
    local visible=value>0
    if visible or p.single then
        local rgb=colors[id]
        local scale=p.single and math.max(id>=12 and id<=17 and .014 or .08,value/64) or value/64
        mid:SetVectorParameterValue(FName("TintColorAndOpacity"),{R=rgb[1]*scale,G=rgb[2]*scale,B=rgb[3]*scale,A=1})
    end
    if p.dirty or ((p.cache[id] or 0)>0)~=visible then
        for _,r in ipairs(p.rows[id]) do
            if r.paired then
                r.c:SetMeshSectionVisible(r.slot+1,not visible)
                r.c:SetMeshSectionVisible(r.slot,visible)
            end
        end
    end
    p.cache[id]=value
end
function M.step(ctx,a,d,t,dt)
    local p=ctx.instruments
    local power=(a.battery or 0)>0 and not a.tripped and a.trip~=1
    local live=power and d.key and d.running or false
    local starting=power and d.startToken~=nil and not live
    if live and not p.live then p.check=t+.38 end
    if not live then p.check=nil end
    p.live=live
    local desired=live and 1 or starting and .32 or 0
    local step=math.max(0,dt)*(desired>p.level and 3.8 or 2.9)
    p.level=math.max(p.level-step,math.min(p.level+step,desired))
    local value=p.level*p.level*(3-2*p.level)
    local test=starting or (p.check and t<p.check)
    local v=p.values
    v[1],v[11]=value,value
    -- Lenses from left to right. At key-on the driver can check all six.
    local function lamp(on)return test and (starting and .5 or 1) or live and on and 1 or 0 end
    local electric=a.batteryDrive or a.cell==1 or a.engine=="Riteg" or a.engine=="Electric" or a.engine=="Pulse"
    v[12]=lamp(not electric and (a.fuel or 100)<10)
    v[13]=lamp((a.battery or 100)<8)
    v[14]=lamp(d.lights)
    v[15]=lamp((a.temp or 22)>110 or (a.fluid or 100)<=20)
    v[16]=lamp(not d.drive)
    v[17]=lamp(d.field)
    v[18]=power and d.radio and 1 or value
    v[19]=power and d.field and 1 or value
    v[20]=power and d.lights and math.max(.6,value) or value
    for id in pairs(p.rows) do paint(ctx,p,id,v[id]) end
    p.dirty=false
    p.glow=value
end
return M
