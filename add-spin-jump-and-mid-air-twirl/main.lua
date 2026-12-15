-- name: NSMBW Stick-Spin Jump & Mid-Air Twirl
-- description: Spin the analog stick on the ground for a Spin Jump, or mid-air for a fall-slowing Twirl!\nCredits: Idea & Concept: Hamza\nLua Scripting & Mod Design: Gemini

ACT_NSMBW_SPIN_JUMP = allocate_mario_action(ACT_GROUP_AIRBORNE | ACT_FLAG_AIR | ACT_FLAG_ALLOW_VERTICAL_WIND_ACTION)
ACT_NSMBW_MIDAIR_TWIRL = allocate_mario_action(ACT_GROUP_AIRBORNE | ACT_FLAG_AIR | ACT_FLAG_ALLOW_VERTICAL_WIND_ACTION)

local gCanMidairTwirl = {}
local gLastStickAngle = {}
local gStickSpinAccum = {}
local gStickIdleFrames = {}

local STICK_DEADZONE = 28.0
local SPIN_THRESHOLD = math.pi * 1.65
local RESET_FRAMES = 10

--- @param m MarioState
local function reset_player_state(m)
    local idx = m.playerIndex
    gCanMidairTwirl[idx] = true
    gLastStickAngle[idx] = nil
    gStickSpinAccum[idx] = 0
    gStickIdleFrames[idx] = 0
end

--- Custom Mist Swirl Behavior ("blue" for spin jump, "white" for mid-air twirl)
--- @param obj Object
local function bhv_mist_swirl_init(obj)
    obj.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    obj.oAnimState = 0
    obj.oFaceAngleYaw = obj.oMoveAngleYaw

    -- oBehParams2ndByte: 1 = white mid-air twirl mist, 0 = blue spin-jump mist
    if obj.oBehParams2ndByte == 1 then
        obj.oOpacity = 210
        obj_scale_xyz(obj, 0.50, 0.22, 0.50)
    else
        obj.oOpacity = 180
        obj_scale_xyz(obj, 0.45, 0.25, 0.45)
    end
end

--- @param obj Object
local function bhv_mist_swirl_loop(obj)
    obj.oTimer = obj.oTimer + 1
    obj.oFaceAngleYaw = obj.oFaceAngleYaw + 0x1800

    local grow = 0.09
    obj.header.gfx.scale.x = obj.header.gfx.scale.x + grow
    obj.header.gfx.scale.z = obj.header.gfx.scale.z + grow
    obj.header.gfx.scale.y = math.max(0.05, obj.header.gfx.scale.y * 0.94)
    obj.oPosY = obj.oPosY + 1.5

    if obj.oBehParams2ndByte == 1 then
        obj.oOpacity = math.max(0, 210 - (obj.oTimer * 14))
    else
        obj.oOpacity = math.max(0, 180 - (obj.oTimer * 13))
    end

    if obj.oTimer >= 15 or obj.oOpacity <= 0 then
        obj_mark_for_deletion(obj)
    end
end

id_bhvMistSwirl = hook_behavior(nil, OBJ_LIST_UNIMPORTANT, true, bhv_mist_swirl_init, bhv_mist_swirl_loop)

--- Spawns a mist puff around Mario ("blue" or "white")
--- @param m MarioState
--- @param yOffset number
--- @param yawOffset integer
--- @param mistType string
local function spawn_mist(m, yOffset, yawOffset, mistType)
    local mist = spawn_non_sync_object(
        id_bhvMistSwirl,
        E_MODEL_MIST,
        m.pos.x,
        m.pos.y + yOffset,
        m.pos.z,
        nil
    )
    if mist ~= nil then
        mist.oMoveAngleYaw = (m.marioObj.header.gfx.angle.y or m.faceAngle.y) + yawOffset
        mist.oBehParams2ndByte = (mistType == "white") and 1 or 0
    end
end

--- @param m MarioState
--- @return boolean
local function check_stick_spin(m)
    local idx = m.playerIndex
    local sx = m.controller.stickX
    local sy = m.controller.stickY
    local mag = math.sqrt(sx * sx + sy * sy)

    if mag < STICK_DEADZONE then
        gStickIdleFrames[idx] = (gStickIdleFrames[idx] or 0) + 1
        if gStickIdleFrames[idx] >= RESET_FRAMES then
            gLastStickAngle[idx] = nil
            gStickSpinAccum[idx] = 0
        end
        return false
    end

    gStickIdleFrames[idx] = 0
    local currentAngle = math.atan(sy, sx)

    if gLastStickAngle[idx] ~= nil then
        local delta = currentAngle - gLastStickAngle[idx]
        while delta > math.pi do delta = delta - (2 * math.pi) end
        while delta < -math.pi do delta = delta + (2 * math.pi) end

        if (gStickSpinAccum[idx] > 0 and delta < -0.2) or (gStickSpinAccum[idx] < 0 and delta > 0.2) then
            gStickSpinAccum[idx] = delta
        else
            gStickSpinAccum[idx] = gStickSpinAccum[idx] + delta
        end
    end

    gLastStickAngle[idx] = currentAngle

    if math.abs(gStickSpinAccum[idx]) >= SPIN_THRESHOLD then
        gStickSpinAccum[idx] = 0
        gLastStickAngle[idx] = nil
        return true
    end

    return false
end

--- Ground Spin Jump Action
--- @param m MarioState
local function act_nsmbw_spin_jump(m)
    m.actionTimer = m.actionTimer + 1
    m.twirlYaw = m.twirlYaw + 0x4200

    if m.actionTimer % 2 == 0 then
        spawn_mist(m, 18, m.actionTimer * 0x2000, "blue")
    end
    if m.actionTimer % 4 == 0 then
        spawn_non_sync_object(
            id_bhvSparkleSpawn,
            E_MODEL_NONE,
            m.pos.x, m.pos.y + 30, m.pos.z,
            nil
        )
    end

    local stepResult = common_air_action_step(m, ACT_DOUBLE_JUMP_LAND, CHAR_ANIM_TWIRL, AIR_STEP_CHECK_LEDGE_GRAB)
    if stepResult == AIR_STEP_LANDED then
        return true
    end

    m.marioObj.header.gfx.angle.y = m.faceAngle.y + m.twirlYaw

    if m.vel.y < -15.0 and m.actionTimer > 28 then
        return set_mario_action(m, ACT_FREEFALL, 0)
    end

    return false
end

--- Mid-Air Twirl Action (Slows Fall)
--- @param m MarioState
local function act_nsmbw_midair_twirl(m)
    m.actionTimer = m.actionTimer + 1
    m.twirlYaw = m.twirlYaw + 0x4800

    if m.actionTimer <= 22 then
        if m.vel.y < -6.0 then
            m.vel.y = -6.0
        end
        if m.actionTimer % 2 == 0 then
            spawn_mist(m, 35, m.actionTimer * 0x2800, "white")
            spawn_non_sync_object(
                id_bhvSparkleSpawn,
                E_MODEL_NONE,
                m.pos.x, m.pos.y + 40, m.pos.z,
                nil
            )
        end
    end

    local stepResult = common_air_action_step(m, ACT_FREEFALL_LAND, CHAR_ANIM_TWIRL, AIR_STEP_CHECK_LEDGE_GRAB)
    if stepResult == AIR_STEP_LANDED then
        return true
    end

    m.marioObj.header.gfx.angle.y = m.faceAngle.y + m.twirlYaw

    if m.actionTimer >= 25 then
        return set_mario_action(m, ACT_FREEFALL, 0)
    end

    return false
end

--- Main per-frame update hook
--- @param m MarioState
local function mario_update(m)
    local idx = m.playerIndex
    if gCanMidairTwirl[idx] == nil then
        reset_player_state(m)
    end

    if (m.action & ACT_GROUP_MASK) ~= ACT_GROUP_AIRBORNE and (m.action & ACT_GROUP_MASK) ~= ACT_GROUP_SUBMERGED then
        gCanMidairTwirl[idx] = true
    end

    if idx == 0 and check_stick_spin(m) then
        local actionGroup = (m.action & ACT_GROUP_MASK)

        -- 1. Grounded -> Trigger Spin Jump
        if actionGroup == ACT_GROUP_MOVING or actionGroup == ACT_GROUP_STATIONARY then
            m.vel.y = 52.0
            m.twirlYaw = 0
            spawn_mist(m, 12, 0, "blue")
            play_sound(SOUND_ACTION_TWIRL, m.marioObj.header.gfx.cameraToObject)
            play_character_sound(m, CHAR_SOUND_YAHOO_WAHA_YIPPEE)
            set_mario_action(m, ACT_NSMBW_SPIN_JUMP, 0)

        -- 2. Airborne -> Trigger Mid-Air Fall-Slowing Twirl
        elseif actionGroup == ACT_GROUP_AIRBORNE
            and m.action ~= ACT_NSMBW_SPIN_JUMP
            and m.action ~= ACT_NSMBW_MIDAIR_TWIRL
            and gCanMidairTwirl[idx] then

            gCanMidairTwirl[idx] = false
            m.twirlYaw = 0
            if m.vel.y < 4.0 then
                m.vel.y = 4.0
            end
            spawn_mist(m, 35, 0, "white")
            play_sound(SOUND_ACTION_TWIRL, m.marioObj.header.gfx.cameraToObject)
            set_mario_action(m, ACT_NSMBW_MIDAIR_TWIRL, 0)
        end
    end
end

local function on_level_init()
    djui_chat_message_create("NSMBW Spin Jump & Mid-Air Twirl | Idea: Hamza | Code: Gemini")
end

hook_mario_action(ACT_NSMBW_SPIN_JUMP, act_nsmbw_spin_jump)
hook_mario_action(ACT_NSMBW_MIDAIR_TWIRL, act_nsmbw_midair_twirl)
hook_event(HOOK_MARIO_UPDATE, mario_update)
hook_event(HOOK_ON_LEVEL_INIT, on_level_init)