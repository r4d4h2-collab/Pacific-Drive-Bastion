-- Physical units in the four fixed batteries. Public battery is the percentage
-- of the original 200-unit bus available to consumers. Never rebalance a bank
-- on load, repair, changing driver, or receiving the next position packet.
local Parts=require("b01parts")
local B={}
local min,max,abs=math.min,math.max,math.abs
local function live(s,i)return Parts.fixed(s,41+i)>0 end
local function current(s)
    local total,mask=0,0
    for i=1,4 do
        if live(s,i) then total=total+s.cells[i];mask=mask | (1<<(i-1)) end
    end
    s.battery=total*.5
    s.busLast=s.battery;s.busMask=mask
end
local function distribute(s,amount)
    local a=s.cells
    local charge=amount>0
    for pass=1,4 do
        if abs(amount)<1.e-10 then break end
        local n=0
        for i=1,4 do
            if live(s,i) and (charge and a[i]<50 or not charge and a[i]>0) then n=n+1 end
        end
        if n==0 then break end
        local share=amount/n
        for i=1,4 do
            if live(s,i) then
                local old=a[i]
                local new=max(0,min(50,old+share))
                if new<1e-10 then new=0 elseif new>50-1e-10 then new=50 end
                amount=amount-(new-old);a[i]=new
            end
        end
    end
end
function B.sync(s)
    if not s.cells then
        local v=min(50,max(0,(s.battery or 100)*.5))
        s.cells={v,v,v,v}
    elseif s.busLast and s.battery and s.battery~=s.busLast then
        -- Compatibility with external consumers still writing a percentage.
        distribute(s,(s.battery-s.busLast)*2)
    end
    current(s)
    return s.cells
end
function B.flow(s,amount)
    B.sync(s)
    if amount~=0 then distribute(s,amount);current(s) end
end
function B.full(s)
    s.cells={50,50,50,50};current(s)
end
function B.get(s,i)
    if not live(s,i) then return 0 end
    return s.cells and s.cells[i] or (s.battery or 100)*.5
end
function B.add(s,i,n)
    if not i or i%1~=0 or i<1 or i>4 or not live(s,i) or not(n>0) then return 0 end
    local a=B.sync(s)
    local old=a[i]
    a[i]=min(50,old+n)
    current(s)
    if old<a[i] then s.bankChanged=true end
    return a[i]-old
end
function B.pack(s)
    local a=B.sync(s)
    return string.format("%.6f,%.6f,%.6f,%.6f",a[1],a[2],a[3],a[4])
end
function B.parse(str)
    if not str or #str>45 then return end
    local a={}
    for token in (str..","):gmatch("([^,]*),") do
        local v=tonumber(token)
        if #a>=4 or not token:match("^%d+%.?%d*$") or not v or v<0 or v>50 then return end
        a[#a+1]=v
    end
    if #a==4 then return a end
end
function B.load(s,str)
    s.cells=B.parse(str)
    s.busLast=nil
    B.sync(s)
end
function B.wire(s)
    local a=B.sync(s)
    return string.format(",%d,%d,%d,%d",math.floor(a[1]*100+.5),math.floor(a[2]*100+.5),
        math.floor(a[3]*100+.5),math.floor(a[4]*100+.5))
end
return B
