local ghost
local ghostFreeze = false
local collisionCheck = true
local snapToGround = false
local showGizmo = false
local showHUD = true
local autoWeld = false
local notiSend = false

local rotationSteps = { 1, 15, 45, 90 }
local axisStep = 5
local scaleStep = 0.1

local axes = { "Z", "X", "Y" }
local axisOffsets = { X = 0, Y = 0, Z = 0 }
local activeAxis = "Z"

local ghostScale = 1

local lastModeSwitch = 0
local lastAxisSwitch = 0

local rotationMode = "yaw"
local rotationQuat = bppQuaternion.new()

local v100 = Vector(1, 0, 0)
local v010 = Vector(0, 1, 0)
local v001 = Vector(0, 0, 1)

CreateClientConVar("cl_bpp_enable", "1", true, true)
CreateClientConVar("cl_bpp_enable_ragdoll", "1", true, true)
CreateClientConVar("cl_bpp_enable_ent", "1", true, true)

local axisColors = {
    X = Color(200, 50, 50),
    Y = Color(0, 200, 0),
    Z = Color(0, 200, 255)
}

net.Receive("bppstart", function()
    local mdl = net.ReadString()
    if IsValid(ghost) then ghost:Remove() end
    ghost = ClientsideModel(mdl)
    ghost.class = net.ReadString()
    ghost:SetRenderMode(RENDERMODE_TRANSALPHA)
    ghost:SetColor(Color(255, 255, 255, 150))
    ghost:SetMoveType(MOVETYPE_NONE)
end)

net.Receive("bppsetscale", function()
    local ent = net.ReadEntity()
    local scale = net.ReadVector()
    if not IsValid(ent) or not util.IsValidModel(ent:GetModel()) then return end
    local min, max = ent:GetRenderBounds()
    local scaledMin, scaledMax = min * scale, max * scale
    if game.SinglePlayer() then
        local m = Matrix()
        m:Scale(scale)
        ent:EnableMatrix("RenderMultiply", m)
    end
    ent:SetRenderBounds(scaledMin, scaledMax)
    ent:DestroyShadow()
    ent:SetLOD(scale.x >= 4 or scale.y >= 4 or scale.z >= 4 and 0 or -1)
end)

local lastTraceTime = 0
local padding = 3
hook.Add("Think", "bppthink", function()
    if not IsValid(ghost) then return end

    local ply = LocalPlayer()
    local tr = ply:GetEyeTrace()

    if tr.Hit then
        local mins, maxs = ghost:OBBMins(), ghost:OBBMaxs()
        local ghostHeight = maxs.z - mins.z
        local matType = tr.MatType
        local pos
        local baseQuat
        local wallNormal = tr.HitNormal:GetNormalized()

        if snapToGround then
            --baseQuat = bppQuaternion.FromVectors(v001, tr.HitNormal:GetNormalized())
            local isFloorMaterial = false
            if matType == MAT_GRASS or matType == MAT_SAND or matType == MAT_SLOSH then -- someone smart assigned MAT_DIRT to plaster walls. genius
                isFloorMaterial = true
            end
            local qSnap = bppQuaternion.FromVectors(Vector(0, 0, 1), wallNormal)
            local localUp = qSnap:RotateVector(v010)
            local worldUp = Vector(0, 0, 1)
            local desired = (worldUp - wallNormal * worldUp:Dot(wallNormal))

            if desired:LengthSqr() < 1e-6 then
                local ref = Vector(1, 0, 0)
                if math.abs(wallNormal:Dot(ref)) > 0.99 then
                    ref = Vector(0, 1, 0)
                end
                desired = (ref - wallNormal * ref:Dot(wallNormal)):GetNormalized()
            end

            desired:Normalize()

            local flatness = math.deg(math.acos(math.Clamp(wallNormal:Dot(Vector(0, 0, 1)), -1, 1)))
            if isFloorMaterial then
                flatness = 0
            end

            local angleDeg = 0
            if flatness > 45 then
                local dot = localUp:Dot(desired)
                dot = math.Clamp(dot, -1, 1)
                local angleRad = math.acos(dot)
                local cross = localUp:Cross(desired)
                if cross:Dot(wallNormal) < 0 then
                    angleRad = -angleRad
                end
                angleDeg = math.deg(angleRad)
            end

            local qCorrection = bppQuaternion.FromAxisAngle(wallNormal, angleDeg)
            baseQuat = qCorrection * qSnap
            baseQuat:Normalize()

            if math.abs(wallNormal.z) < 0.9 and not isFloorMaterial then
                local qAlign = bppQuaternion.FromAxisAngle(wallNormal, 90)
                baseQuat = qAlign * baseQuat
                baseQuat:Normalize()
            end

            if wallNormal.z > 0.1 then
                pos = tr.HitPos - wallNormal * mins.z
            elseif wallNormal.z < -0.1 then
                pos = tr.HitPos + wallNormal * maxs.z
            else
                pos = tr.HitPos - wallNormal * mins.z
            end
        else
            baseQuat = bppQuaternion.FromAngle(Angle(0, LocalPlayer():EyeAngles().y, 0))

            if tr.HitNormal.z > 0.1 then
                pos = tr.HitPos - Vector(0, 0, mins.z)
            elseif tr.HitNormal.z < -0.1 then
                pos = tr.HitPos - Vector(0, 0, maxs.z)
            else
                pos = tr.HitPos - Vector(0, 0, mins.z)
                local offsetPercent = 0.3
                local wallOffset = ghostHeight * offsetPercent
                pos = pos + tr.HitNormal * wallOffset
            end
        end

        local finalQuat = baseQuat * rotationQuat
        finalQuat:Normalize()

        local offset = Vector(0, 0, 0)
        offset = offset + finalQuat:RotateVector(v100) * axisOffsets.X
        offset = offset + finalQuat:RotateVector(v010) * axisOffsets.Y
        offset = offset + finalQuat:RotateVector(v001) * axisOffsets.Z

        pos = pos + offset

        local tooFar = (ply:EyePos():DistToSqr(pos) > 2000 * 2000)
        ghost.tooFar = tooFar

        if not ghost.lastBlocked then ghost.lastBlocked = false end
        if collisionCheck and CurTime() - lastTraceTime >= 0.05 then
            lastTraceTime = CurTime()
            ghost.lastBlocked = false

            local corners = {
                Vector(mins.x + padding, mins.y + padding, mins.z + padding),
                Vector(maxs.x - padding, mins.y + padding, mins.z + padding),
                Vector(mins.x + padding, maxs.y - padding, mins.z + padding),
                Vector(maxs.x - padding, maxs.y - padding, mins.z + padding),
                Vector(mins.x + padding, mins.y + padding, maxs.z - padding),
                Vector(maxs.x - padding, mins.y + padding, maxs.z - padding),
                Vector(mins.x + padding, maxs.y - padding, maxs.z - padding),
                Vector(maxs.x - padding, maxs.y - padding, maxs.z - padding)
            }

            for _, corner in ipairs(corners) do
                local worldCorner = ghost:LocalToWorld(corner)
                local trCorner = util.TraceLine({
                    start = pos,
                    endpos = worldCorner,
                    filter = ply
                })

                local color = trCorner.Hit and Color(255, 0, 0, 100) or Color(0, 255, 0, 100)
                debugoverlay.Sphere(worldCorner, 1, 0.1, color, true)

                if trCorner.Hit then
                    ghost.lastBlocked = true
                    break
                end
            end
        end

        if (ghost.lastBlocked or tooFar) and collisionCheck then
            ghost:SetColor(Color(255, 50, 50, 150))
        else
            ghost:SetColor(Color(255, 255, 255, 150))
        end

        if not ghost.lastPos then
            ghost.lastPos = pos
        end

        if not ghost.lastQuat then
            ghost.lastQuat = finalQuat
        end

        local smoothPos = LerpVector(0.15, ghost.lastPos, pos)
        local smoothQuat = bppQuaternion.Slerp(ghost.lastQuat, finalQuat, 0.15)

        ghost:SetPos(smoothPos)
        ghost:SetAngles(smoothQuat:ToAngle())
        if ghost.class ~= "prop_ragdoll" then
            ghost:SetModelScale(ghostScale)
        end
        ghost.lastPos = smoothPos
        ghost.lastQuat = smoothQuat
    end
end)

local currentStepIndex = 3
local step = rotationSteps[currentStepIndex]
local lastKeys = {}
local currentAxisIndex = 1

local comboLast = {}

local function WasComboPressed(mainKey, modKey)
    local mainDown = input.IsKeyDown(mainKey)
    local modDown = not modKey or input.IsKeyDown(modKey)
    local comboName = tostring(mainKey) .. "_" .. tostring(modKey or 0)

    if mainDown and modDown and not comboLast[comboName] then
        comboLast[comboName] = true
        return true
    elseif not mainDown or (modKey and not modDown) then
        comboLast[comboName] = false
    end

    return false
end

local function WasPressed(key)
    local down = input.IsKeyDown(key)
    if down and not lastKeys[key] then
        lastKeys[key] = true
        return true
    elseif not down then
        lastKeys[key] = false
    end
    return false
end

local function WasMousePressed(key)
    local down = input.IsMouseDown(key)
    if down and not lastKeys[key] then
        lastKeys[key] = true
        return true
    elseif not down then
        lastKeys[key] = false
    end
    return false
end

hook.Add("Think", "bppinputs", function()
    if not IsValid(ghost) then return end

    --general
    if WasMousePressed(MOUSE_LEFT) then
        local col = ghost:GetColor()
        if not (col.r == 255 and col.g < 100) then
            net.Start("bppspawn")
            net.WriteString(ghost.class)
            net.WriteVector(ghost:GetPos())
            net.WriteAngle(ghost:GetAngles())
            net.WriteString(ghost:GetModel())
            net.WriteFloat(ghostScale)
            net.WriteBool(ghostFreeze)
            if autoWeld then
                local tr = LocalPlayer():GetEyeTrace()
                if IsValid(tr.Entity) then
                    net.WriteBool(true)
                    net.WriteEntity(tr.Entity)
                else
                    net.WriteBool(false)
                end
            else
                net.WriteBool(false)
            end
            net.SendToServer()

            if not input.IsKeyDown(KEY_LSHIFT) then
                ghost:Remove()
            end
        else
            surface.PlaySound("buttons/button10.wav")
        end
    end
    if WasMousePressed(MOUSE_RIGHT) then ghost:Remove() end

    --rotation
    if WasPressed(KEY_R) and not (input.IsKeyDown(KEY_LALT) or input.IsKeyDown(KEY_LSHIFT)) then
        if rotationMode == "yaw" then
            rotationMode = "pitch"
        elseif rotationMode == "pitch" then
            rotationMode = "roll"
        else
            rotationMode = "yaw"
        end
        lastModeSwitch = CurTime()
    end
    if WasComboPressed(KEY_R, KEY_LALT) then
        rotationQuat = bppQuaternion.new()
        ghost:SetAngles(rotationQuat:ToAngle())
    end
    if WasComboPressed(KEY_R, KEY_LSHIFT) then
        currentStepIndex = currentStepIndex + 1
        if currentStepIndex > #rotationSteps then
            currentStepIndex = 1
        end
        step = rotationSteps[currentStepIndex]
    end

    --axis
    if WasComboPressed(KEY_E, KEY_LSHIFT) then
        currentAxisIndex = currentAxisIndex + 1
        if currentAxisIndex > #axes then currentAxisIndex = 1 end
        activeAxis = axes[currentAxisIndex]
        lastAxisSwitch = CurTime()
    end
    if WasPressed(KEY_E) and not input.IsKeyDown(KEY_LSHIFT) then axisOffsets[activeAxis] = axisOffsets[activeAxis] + axisStep end
    if WasPressed(KEY_C) then axisOffsets[activeAxis] = axisOffsets[activeAxis] - axisStep end
    if WasComboPressed(KEY_E, KEY_LALT) then axisOffsets[activeAxis] = 0 end
    if WasComboPressed(KEY_C, KEY_LALT) then
        for k, _ in pairs(axisOffsets) do
            axisOffsets[k] = 0
        end
    end

    --scaling
    if WasPressed(KEY_EQUAL) then
        ghostScale = math.min(ghostScale + scaleStep, 5)
        if ghost.class ~= "prop_physics" and ghost.class ~= "prop_ragdoll" and not notiSend then
            notification.AddLegacy("#notification.scale_warning", NOTIFY_GENERIC, 5)
            surface.PlaySound("buttons/button17.wav")
            notiSend = true
        end
    end
    if WasPressed(KEY_MINUS) then
        ghostScale = math.max(ghostScale - scaleStep, 0.1)
        if ghost.class ~= "prop_physics" and ghost.class ~= "prop_ragdoll" and not notiSend then
            notification.AddLegacy("#notification.scale_warning", NOTIFY_GENERIC, 5)
            surface.PlaySound("buttons/button17.wav")
            notiSend = true
        end
    end
    if WasPressed(KEY_0) then ghostScale = 1 end

    --settings
    if WasPressed(KEY_F) then ghostFreeze = not ghostFreeze end
    if WasMousePressed(MOUSE_MIDDLE) then collisionCheck = not collisionCheck end
    if WasPressed(KEY_T) then snapToGround = not snapToGround end
    if WasPressed(KEY_P) then showGizmo = not showGizmo end
    if WasPressed(KEY_9) then showHUD = not showHUD end
    if WasPressed(KEY_G) then autoWeld = not autoWeld end
end)

local lastScrollTime = 0
hook.Add("InputMouseApply", "bpprotate", function(cmd)
    if not IsValid(ghost) then return end
    local delta = cmd:GetMouseWheel()
    if delta == 0 then return end

    if CurTime() - lastScrollTime < 0.03 then return end
    lastScrollTime = CurTime()

    local stepAmount = step * math.Clamp(delta, -1, 1)

    local deltaQuat
    if rotationMode == "yaw" then
        deltaQuat = bppQuaternion.FromAxisAngle(v001, stepAmount)
    elseif rotationMode == "pitch" then
        deltaQuat = bppQuaternion.FromAxisAngle(v100, stepAmount)
    elseif rotationMode == "roll" then
        deltaQuat = bppQuaternion.FromAxisAngle(v010, stepAmount)
    end

    rotationQuat = rotationQuat * deltaQuat
    rotationQuat:Normalize()
end)

local rotationAxisMap = {
    yaw = "Z",
    pitch = "X",
    roll = "Y"
}
local radius = 40
local segments = 64
local length = 80
local headSize = 12
hook.Add("PostDrawTranslucentRenderables", "bppgizmo", function()
    if not IsValid(ghost) then return end

    local pos = ghost:LocalToWorld(ghost:OBBCenter())
    local q = bppQuaternion.FromAngle(ghost:GetAngles())
    local right = q:RotateVector(v100)
    local forward = q:RotateVector(v010)
    local up = q:RotateVector(v001)

    render.SetColorMaterial()

    if showGizmo then
        render.DrawLine(pos, pos + right * 50, axisColors.X, false)
        render.DrawLine(pos, pos + forward * 50, axisColors.Y, false)
        render.DrawLine(pos, pos + up * 50, axisColors.Z, false)
    end

    if CurTime() - lastAxisSwitch <= 3 then
        local col = axisColors[activeAxis] or color_white
        local axisVec = activeAxis == "X" and right or activeAxis == "Y" and forward or up

        local startPos = pos - axisVec * length * 0.2
        local endPos = pos + axisVec * length

        render.DrawLine(startPos, endPos, col, false)

        local side1 = axisVec:Cross(v001)
        if side1:Length() < 0.01 then
            side1 = axisVec:Cross(v010)
        end
        side1:Normalize()

        local side2 = axisVec:Cross(side1)
        side2:Normalize()

        local tip = endPos
        local wing1 = tip - axisVec * headSize + side1 * (headSize * 0.5)
        local wing2 = tip - axisVec * headSize - side1 * (headSize * 0.5)
        local wing3 = tip - axisVec * headSize + side2 * (headSize * 0.5)
        local wing4 = tip - axisVec * headSize - side2 * (headSize * 0.5)

        render.DrawLine(tip, wing1, col, false)
        render.DrawLine(tip, wing2, col, false)
        render.DrawLine(tip, wing3, col, false)
        render.DrawLine(tip, wing4, col, false)
    end

    if CurTime() - lastModeSwitch <= 3 then
        local axis = rotationAxisMap[rotationMode]
        if axis then
            local normal = axis == "X" and right or axis == "Y" and forward or up
            local col = axisColors[axis] or color_white

            local v1 = normal:Cross(v001)
            if v1:Length() < 0.01 then v1 = normal:Cross(v010) end
            v1:Normalize()

            local v2 = normal:Cross(v1)
            v2:Normalize()

            for i = 0, segments - 1 do
                local a1 = (i / segments) * math.pi * 2
                local a2 = ((i + 1) / segments) * math.pi * 2
                local p1 = pos + v1 * math.cos(a1) * radius + v2 * math.sin(a1) * radius
                local p2 = pos + v1 * math.cos(a2) * radius + v2 * math.sin(a2) * radius
                render.DrawLine(p1, p2, col, false)
            end
        end
    end
end)

local headerColor = Color(255, 255, 0)
hook.Add("HUDPaint", "bpphud", function()
    if not IsValid(ghost) then return end
    local x, y = 30, ScrH() / 5
    if not showHUD then
        draw.SimpleText("#hud.show", "CloseCaption_Bold", x, y + 250, color_white, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        return
    end

    local on = language.GetPhrase("hud.on")
    local off = language.GetPhrase("hud.off")

    local hudGroups = {
        {
            title = "#hud.actions.title",
            options = {
                {text = "#hud.actions.place", color = color_white},
                {text = "#hud.actions.continuous", color = color_white},
                {text = "#hud.actions.cancel", color = color_white},
            }
        },
        {
            title = "#hud.rotation.title",
            options = {
                {text = "#hud.rotation.scroll", color = color_white},
                {
                    text = "#hud.rotation.mode",
                    color = color_white,
                    suffix = string.upper(rotationMode),
                    suffixColor = axisColors[rotationAxisMap[rotationMode]] or color_white
                },
                {
                    text = "#hud.rotation.step",
                    color = color_white,
                    suffix = step .. "°",
                    suffixColor = Color(100, 255, 100)
                },
                {text = "#hud.rotation.reset", color = color_white },
            }
        },
        {
            title = "#hud.axis.title",
            options = {
                {text = "#hud.axis.move", color = color_white },
                {
                    text = "#hud.axis.switch",
                    color = color_white,
                    suffix = axes[currentAxisIndex],
                    suffixColor = axisColors[axes[currentAxisIndex]] or color_white
                },
                {text = "#hud.axis.reset_current", color = color_white},
                {text = "#hud.axis.reset_all", color = color_white},
            }
        },
    }

    if ghost.class ~= "prop_ragdoll" then
        table.insert(hudGroups, {
            title = "#hud.scaling.title",
            options = {
                {text = language.GetPhrase("hud.scaling.adjust") .. ghostScale, color = color_white},
                {text = "#hud.scaling.reset", color = color_white},
            }
        })
    end

    table.insert(hudGroups, {
        title = "#hud.settings.title",
        options = {
            {text = language.GetPhrase("hud.settings.freeze") .. (ghostFreeze and on or off), color = ghostFreeze and Color(100,255,100) or Color(255,100,100)},
            {text = language.GetPhrase("hud.settings.weld") .. (autoWeld and on or off), color = autoWeld and Color(100,255,100) or Color(255,100,100)},
            {text = language.GetPhrase("hud.settings.collision") .. (collisionCheck and on or off), color = collisionCheck and Color(100,255,100) or Color(255,100,100)},
            {text = language.GetPhrase("hud.settings.snap") .. (snapToGround and on or off), color = snapToGround and Color(100,255,100) or Color(255,100,100)},
            {text = language.GetPhrase("hud.settings.gizmo") .. (showGizmo and on or off), color = showGizmo and Color(100,255,100) or Color(255,100,100)},
            {text = "#hud.hide", color = color_white}
        }
    })

    for _, group in ipairs(hudGroups) do
        draw.SimpleText(group.title, "CloseCaption_Bold", x, y, headerColor)
        y = y + 24
        for _, opt in ipairs(group.options) do
            local textX = x + 10
            draw.SimpleText(opt.text, "CloseCaption_Bold", textX, y, opt.color)
            textX = textX + surface.GetTextSize(opt.text)
            if opt.suffix then
                draw.SimpleText(opt.suffix, "CloseCaption_Bold", textX, y, opt.suffixColor)
            end
            y = y + 24
        end
        y = y + 5
    end

    if ghost.tooFar then
        local centerX, centerY = ScrW()/2, ScrH()/2 + 20
        draw.SimpleText("#hud.too_far", "Trebuchet24", centerX, centerY, Color(255,50,50), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
end)

hook.Add("PreDrawHalos", "bpphalo", function()
    if not IsValid(ghost) then return end

    local col = ghost:GetColor()
    local glowCol
    if col.r == 255 and col.g < 100 then
        glowCol = Color(255, 0, 0)
    else
        glowCol = Color(0, 255, 0)
    end

    halo.Add({ ghost }, glowCol, 1, 1, 1, true, false)
end)

hook.Add("OnSpawnMenuOpen", "bppcancelonmenu", function()
    if IsValid(ghost) then
        ghost:Remove()
    end
end)

local allowedBinds = {
    ["+forward"] = true,
    ["+back"] = true,
    ["+moveleft"] = true,
    ["+moveright"] = true,
    ["+jump"] = true,
    ["+duck"] = true,
    ["+speed"] = true,
    ["+walk"] = true,
    ["noclip"] = true,
    ["+menu"] = true,
    ["-menu"] = true,
    ["gmod_undo"] = true
}
hook.Add("PlayerBindPress", "bppblockbinds", function(ply, bind, pressed)
    if not IsValid(ghost) or not pressed then return end
    if not allowedBinds[bind] then
        return true
    end
end)
