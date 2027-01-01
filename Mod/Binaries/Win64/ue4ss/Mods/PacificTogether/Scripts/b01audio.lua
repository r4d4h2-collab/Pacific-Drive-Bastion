-- Use the game's attached event dispatcher. It owns the Wwise component.
-- In this UE4SS build Ak delegates and AkGameObject.SetRTPCValue are unsafe.
local X,C=require("b01mesh"),require("common")
local M={}
local Motor=require("b01motor")
M.travel=Motor.travel
local function post(a,name)
    local lib=StaticFindObject("/Script/AkAudio.Default__AkGameplayStatics")
    if not X.valid(lib) or not X.valid(a.actor) then return false end
    -- PostEventByName is void in Pacific Drive. A successful call must never
    -- post a second time just because it has no playing ID.
    local ok,err=pcall(function()lib:PostEventByName(name,a.actor,true) end)
    if a.probe or not ok then C.log("PT|B01 audio %s %s",name,ok and "posted" or tostring(err)) end
    return ok
end
local function stopMotor(a)
    if a.crank then post(a,"veh_startUp_stop");a.crank=nil end
    if a.probe and a.player then C.log("PT|B01 motor signal peak=%s",tostring(a.peak)) end
    Motor.close(a)
    if a.reserve then post(a,"obj_int_gasPumpEngine_lp_stop");a.reserve=nil end
    a.failed=false;a.lastPlaying=nil
end
function M.stop(ctx)
    local a=ctx.audio
    if not a then return end
    stopMotor(a)
    if a.shift then post(a,"veh_shiftStick_stop") end
    ctx.audio=nil
end
function M.update(ctx,s,d,t,driver,engine)
    if ctx.muteAudio then return end
    local key,drive,run=not not (d.key or d.startToken),not not d.drive,not not d.running
    local a=ctx.audio
    if not a then
        a={actor=ctx.actor,key=key,drive=drive,probe=ctx.probe}
        ctx.audio=a
    end
    if a.drive~=drive then
        if a.shift then post(a,"veh_shiftStick_stop") end
        post(a,drive and "veh_shiftStick_drive" or "veh_shiftStick_park")
        a.shift=t+.16
        a.drive=drive
    elseif a.shift and t>=a.shift then
        post(a,"veh_shiftStick_stop");post(a,"sfx_car_gear_shift_end")
        a.shift=nil
    end
    if a.key~=key then
        post(a,key and "sfx_car_keys_turn_on" or "sfx_car_keys_turn_off")
        if key then post(a,"veh_startUp_start");a.crank=d.startToken and math.huge or t+.28
        elseif a.crank then post(a,"veh_startUp_stop");a.crank=nil end
        a.key=key
    end
    if a.crank==math.huge and not d.startToken then a.crank=t+.12 end
    if a.crank and t>=a.crank then post(a,"veh_startUp_stop");a.crank=nil end
    if run and not a.running then
        if a.crank then post(a,"veh_engineStartUp") end
    elseif not run and a.running then
        stopMotor(a);post(a,"veh_engineShutDown")
    end
    if run and not a.failed then
        local ok,err=pcall(Motor.update,ctx,a,s,t,driver,engine)
        if not ok then
            Motor.close(a);a.failed=true
            C.log("PT|B01 motor fallback %s",tostring(err))
            local root="/Game/WwiseAudio/Events/Props/props_interactables/"
            local function ev(n)return X.asset(root..n.."."..n) end
            if ev("obj_int_gasPumpEngine_lp_start") and ev("obj_int_gasPumpEngine_lp_stop") then
                a.reserve=post(a,"obj_int_gasPumpEngine_lp_start")
            end
        end
    end
    a.running=run
end
return M
