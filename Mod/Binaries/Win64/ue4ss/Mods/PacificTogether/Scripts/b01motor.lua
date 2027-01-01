-- Local truck engine bed. The stock "veh_off" Wwise state is global and
-- silences veh_init_engine even on a different actor. Do not write to it.
-- One process-local player, with a speaker owned by the truck. Never touch the radio.
local X,U,C=require("b01mesh"),require("UEHelpers"),require("common")
local M={}
local path="ue4ss/Mods/ZoneEngines/Audio/"
local ids={Dizel=1,Turbe=2,Rotor=3,Pulse=4,Riteg=4,Electric=4,Speed=3,SuperTurbo=3,Basic=1}
-- SetMediaPlayer only holds a weak reference in a cooked build. A Lua handle
-- is not a GC reference. Keep precisely one transient decoder for B-01 across
-- worlds, with no Actor or World as its Outer. Close its stream at each travel.
local decoder
local function shared(class)
    if X.valid(decoder) then return decoder end
    local transient=StaticFindObject("/Engine/Transient")
    if not X.valid(transient) then transient=class:GetOuter() end
    assert(X.valid(transient),"media outer")
    local name="B01_EngineDecoder"
    local flags=0x40 | 0x80 -- RF_Transient | RF_MarkAsRootSet
    decoder=StaticConstructObject(class,transient,FName(name),flags)
    assert(X.valid(decoder),"media player")
    return decoder
end
function M.travel()
    if X.valid(decoder) then decoder:Close() end
end
local function open(ctx,a,voice,t)
    local p=assert(StaticFindObject("/Script/MediaAssets.MediaPlayer"))
    local k=assert(StaticFindObject("/Script/MediaAssets.MediaSoundComponent"))
    assert(X.valid(p) and X.valid(k),"no MediaAssets")
    local c=ctx.actor:AddComponentByClass(k,true,
        {Translation=X.vec(0,0,0),Scale3D=X.vec(1,1,1),Rotation={X=0,Y=0,Z=0,W=1}},false)
    assert(X.valid(c),"truck sound component")
    a.speaker=c
    c:K2_AttachToComponent(ctx.parent,FName("None"),2,2,2,false)
    c:K2_SetRelativeLocationAndRotation(X.vec(339,0,83),X.rot(),false,{},true)
    local player=shared(p)
    a.player=player
    c:SetVolumeMultiplier(0)
    c:SetMediaPlayer(player)
    if a.probe then pcall(function() c:SetEnableEnvelopeFollowing(true) end) end
    c:Start()
    player.PlayOnOpen=true
    player:SetLooping(true)
    assert(player:OpenFile(path..voice..".wav"),"opening ZoneEngines loop "..voice)
    a.voice=voice;a.opened=t;a.gain=0;a.lastPlaying=nil
    C.log("PT|B01 motor opening voice=%d",voice)
end
function M.close(a)
    local c,p=a.speaker,a.player
    a.speaker,a.player,a.voice,a.ready,a.gain,a.nextMix,a.peak=nil,nil,nil,nil,nil,nil,nil
    if c then pcall(function()if X.valid(c) then c:SetVolumeMultiplier(0);c:Stop() end end)end
    if p then pcall(function()if X.valid(p) then p:Close() end end)end
    if c then pcall(function()if X.valid(c) then c:DestroyComponent() end end)end
end
function M.gain(s,driver,dist)
    local load=math.max(0,math.min(1,((s.rpm or 850)-850)/3900))
    local near=driver and .83 or math.max(0,math.min(1,1-dist/6000))^2/(1+(dist/1250)^2)
    return (.30+.25*load+.06*math.min(1,math.abs(s.v or 0)/2500))*near
end
function M.update(ctx,a,s,t,driver,engine)
    if t<(a.nextMix or 0) then return end
    local voice=ids[engine or s.engine] or 1
    if a.voice and a.voice~=voice then M.close(a) end
    if a.player and (not X.valid(a.player) or not X.valid(a.speaker)) then
        if t-(a.lastRecovery or -100)<2 then error("repeated player loss") end
        a.lastRecovery=t
        C.log("PT|B01 motor reconnect player=%s speaker=%s",tostring(X.valid(a.player)),tostring(X.valid(a.speaker)))
        M.close(a)
    end
    if not a.player then open(ctx,a,voice,t) end
    a.nextMix=t+.06
    local c,p=a.speaker,a.player
    assert(X.valid(c) and X.valid(p),"engine player unavailable")
    if not p:IsPlaying() then
        if p:IsReady() then p:SetLooping(true);p:Play() end
        assert(t-(a.lastPlaying or a.opened)<2.5,"no playback")
        return
    end
    a.lastPlaying=t
    if not a.ready then
        a.ready=true;p:SetLooping(true)
        C.log("PT|B01 motor playing voice=%d looping=%s",voice,tostring(p:IsLooping()))
    end
    local dist=0
    if not driver and not a.probe then
        local pc=U.GetPlayerController()
        if X.valid(pc) and X.valid(pc.PlayerCameraManager) then
            local view=pc.PlayerCameraManager:GetCameraLocation()
            local at=ctx.actor:K2_GetActorLocation()
            dist=math.sqrt((at.X-view.X)^2+(at.Y-view.Y)^2+(at.Z-view.Z)^2)
        else dist=6000 end
    end
    local target=a.probe and .07 or M.gain(s,driver,dist)
    a.gain=a.gain+.45*(target-a.gain)
    if target==0 and a.gain<.002 then a.gain=0 end
    c:SetVolumeMultiplier(a.gain)
    if a.probe then
        pcall(function()
            local value=c:GetEnvelopeValue()
            a.peak=math.max(a.peak or 0,value)
        end)
    end
end
return M
