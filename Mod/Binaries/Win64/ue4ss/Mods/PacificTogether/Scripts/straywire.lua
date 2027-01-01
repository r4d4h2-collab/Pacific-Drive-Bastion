-- One bounded, ordered JPEG stream per connection. Only the ten logbook slots
-- are addressable. No image paths, filesystem operations or desktop capture.
local M={}
local PART,LIMIT=2016,131072
local chars="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local enc,dec={},{}
for i=0,63 do enc[i]=chars:sub(i+1,i+1);dec[chars:byte(i+1)]=i end
local function encode(data)
    local s={}
    for i=1,#data,3 do
        local a,b,c=data:byte(i,i+2)
        local n=(a<<16)|((b or 0)<<8)|(c or 0)
        s[#s+1]=enc[n>>18]..enc[(n>>12)&63]..(b and enc[(n>>6)&63] or "=")..(c and enc[n&63] or "=")
    end
    return table.concat(s)
end
local function decode(data,length)
    local pad=(-length)%3
    if #data~=(length+pad)//3*4 or pad>0 and data:sub(-pad)~=string.rep("=",pad) then return end
    local out={}
    for i=1,#data,4 do
        local a,b,c,d=data:byte(i,i+3)
        a,b,c,d=dec[a],dec[b],dec[c],dec[d]
        if i+3==#data then
            if pad>=1 then d=0 end
            if pad==2 then c=0 end
        end
        if not (a and b and c and d) then return end
        local n=(a<<18)|(b<<12)|(c<<6)|d
        out[#out+1]=string.char(n>>16,(n>>8)&255,n&255)
    end
    return table.concat(out):sub(1,length)
end
local function checksum(s,last)
    local v=0xffffffff
    for i=1,last do
        v=v~s:byte(i)
        for _=1,8 do v=(v>>1)~((-(v&1))&0xedb88320) end
    end
    return v~0xffffffff
end
-- Current game output is baseline 8-bit, 500x500, 4:2:0, no EXIF, one scan.
-- Accept only that encoder's fixed JFIF/table layout, even on a trusted session.
local function header(b)
    if #b<623 or b:sub(1,11)~="\255\216\255\224\0\16JFIF\0" then return false end
    if b:sub(159,177)~="\255\192\0\17\8\1\244\1\244\3\1\34\0\2\17\1\3\17\1" then return false end
    if b:sub(610,611)~="\255\218" then return false end
    return checksum(b,623)==0xe0fc6811
end
function M.valid(b)
    if type(b)~="string" or #b<1024 or #b>LIMIT or b:sub(-2)~="\255\217" or not header(b) then return false end
    -- Reject a second scan, extra marker, unescaped marker byte or trailing data.
    return not b:sub(624,-3):find("\255[^\0]") and b:byte(-3)~=255
end
function M.packet(token,k,id,bytes,n)
    local start=(n-1)*PART+1
    if start>#bytes then return end
    return string.format("%s|%d|%d|%d|%d|%s",token,k,id,n,#bytes,encode(bytes:sub(start,start+PART-1))),start+PART>#bytes
end
function M.parse(token,msg)
    if type(msg)~="string" or #msg>2800 then return end
    local map,k,id,n,len,part=msg:match("^([^|]+)|(%d+)|(%d+)|(%d+)|(%d+)|([A-Za-z0-9+/=]+)$")
    if not map or map~=token then return end
    k,id,n,len=tonumber(k),tonumber(id),tonumber(n),tonumber(len)
    if k<1 or k>10 or id<0 or id>999999 or n<1 or n>66 or len<1024 or len>LIMIT or (n-1)*PART>=len then return end
    return {k=k,id=id,n=n,len=len,part=part}
end
function M.append(bucket,m,t)
    if m.n==1 then bucket.rx={k=m.k,id=m.id,len=m.len,n=1,parts={},expires=t+25} end
    local r=bucket.rx
    if not r or t>r.expires or m.n~=r.n or m.k~=r.k or m.id~=r.id or m.len~=r.len then return end
    local data=decode(m.part,math.min(PART,m.len-PART*(m.n-1)))
    if not data or (m.n==1 and not header(data)) then bucket.rx=nil;return end
    r.parts[m.n]=data
    r.n=m.n+1
    if m.n*PART>=m.len then
        bucket.rx=nil
        local b=table.concat(r.parts)
        if #b==m.len and M.valid(b) then return b end
    end
end
function M.store(entry,bytes)
    if #entry.CompressedImageData~=0 or not M.valid(bytes) then return false end
    local data={}
    for i=1,#bytes,512 do
        local block={bytes:byte(i,math.min(#bytes,i+511))}
        for j,v in ipairs(block) do data[i+j-1]=v end
    end
    entry.CompressedImageRes={X=500,Y=500}
    entry.CompressedImageData=data
    return #entry.CompressedImageData==#bytes
end
-- Read only a small budget of reflected uint8 properties per game tick.
function M.gather(job,entry)
    local data=entry.CompressedImageData
    local n=#data
    if n<1024 or n>LIMIT or (job.length and n~=job.length) then return false end
    job.length=n
    job.parts=job.parts or {}
    local first=1+#job.parts*PART
    local last=math.min(n,first+PART-1)
    local bytes={}
    for i=first,last do bytes[#bytes+1]=string.char(data[i]) end
    local block=table.concat(bytes)
    if first==1 and not header(block) then return false end
    job.parts[#job.parts+1]=block
    if last==n then
        local b=table.concat(job.parts)
        return M.valid(b) and b or false
    end
end
return M
