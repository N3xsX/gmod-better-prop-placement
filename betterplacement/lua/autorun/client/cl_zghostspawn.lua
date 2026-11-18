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

local old = notification.AddLegacy
local snd = surface.PlaySound
local mute = false
local tm = 0
notification.AddLegacy = function(t, ty, l)
    if t == "#spawnmenu.error.hook" or t == "spawnmenu.error.hook" then
        mute = true
        tm = SysTime() + .1
        return
    end
    return old(t, ty, l)
end
surface.PlaySound = function(s)
    if mute and SysTime() <= tm then
        mute = false
        return
    end
    mute = false
    return snd(s)
end

CreateClientConVar("cl_bpp_enable", "1", true, true)
CreateClientConVar("cl_bpp_enable_ragdoll", "1", true, true)
CreateClientConVar("cl_bpp_enable_ent", "1", true, true)

local axisColors = {
    X = Color(200, 50, 50),
    Y = Color(0, 200, 0),
    Z = Color(0, 200, 255)
}

local Binds = {}
local BindList = {}
local function MakeBind(name, label, k1, k2, hold)
    k2 = k2 or KEY_NONE
    local bind = {
        name = name,
        label = label,
        hold = hold,
        cv1 = CreateClientConVar("bpp_bind_" .. name .. "_1", tostring(k1), true, false),
        cv2 = CreateClientConVar("bpp_bind_" .. name .. "_2", tostring(k2), true, false),
        defaults = { k1, k2 },
    }
    Binds[name] = bind
    BindList[#BindList + 1] = bind
    return bind
end

MakeBind("place", "Place", MOUSE_LEFT)
MakeBind("keep", "Continuous placing (hold)", KEY_LSHIFT, KEY_NONE, true)
MakeBind("cancel", "Cancel", MOUSE_RIGHT)
MakeBind("rot_mode", "Rotation mode", KEY_R)
MakeBind("rot_step", "Rotation step", KEY_R, KEY_LSHIFT)
MakeBind("rot_reset", "Reset rotation", KEY_R, KEY_LALT)
MakeBind("axis_up", "Move along axis (+)", KEY_E)
MakeBind("axis_down", "Move along axis (-)", KEY_C)
MakeBind("axis_switch", "Switch axis", KEY_E, KEY_LSHIFT)
MakeBind("axis_reset", "Reset current axis", KEY_E, KEY_LALT)
MakeBind("axis_reset_all", "Reset all axes", KEY_C, KEY_LALT)
MakeBind("scale_up", "Scale up", KEY_EQUAL)
MakeBind("scale_down", "Scale down", KEY_MINUS)
MakeBind("scale_reset", "Reset scale", KEY_0)
MakeBind("freeze", "Toggle freeze", KEY_F)
MakeBind("weld", "Toggle auto weld", KEY_G)
MakeBind("collision", "Toggle collision check", MOUSE_MIDDLE)
MakeBind("snap", "Toggle surface snap", KEY_T)
MakeBind("gizmo", "Toggle gizmo", KEY_P)
MakeBind("hud", "Toggle HUD", KEY_9)

local function IsMenuOpen()
    if gui.IsGameUIVisible() or gui.IsConsoleVisible() or vgui.CursorVisible() then return true end
    local ply = LocalPlayer()
    return IsValid(ply) and ply:IsTyping()
end

local function IsComboDown(k1, k2)
    if IsMenuOpen() then return false end
    if k1 == KEY_NONE then return k2 ~= KEY_NONE and input.IsButtonDown(k2) end
    if k2 == KEY_NONE then return input.IsButtonDown(k1) end
    return input.IsButtonDown(k1) and input.IsButtonDown(k2)
end

local function BindKeys(bind)
    local keys = {}
    local k1, k2 = bind.cv1:GetInt(), bind.cv2:GetInt()
    if k1 ~= KEY_NONE then keys[#keys + 1] = k1 end
    if k2 ~= KEY_NONE and k2 ~= k1 then keys[#keys + 1] = k2 end
    return keys
end

local function IsStrictSubset(a, b)
    if #a == 0 or #b <= #a then return false end
    for _, ka in ipairs(a) do
        local found = false
        for _, kb in ipairs(b) do
            if ka == kb then found = true break end
        end
        if not found then return false end
    end
    return true
end

local function IsBindHeld(name)
    local bind = Binds[name]
    return bind ~= nil and IsComboDown(bind.cv1:GetInt(), bind.cv2:GetInt())
end

local rawLast = {}
local pressed = {}

local function PollBinds(sync)
    local downNow = {}
    local keysOf = {}
    for _, b in ipairs(BindList) do
        downNow[b] = IsComboDown(b.cv1:GetInt(), b.cv2:GetInt())
        keysOf[b] = BindKeys(b)
    end

    table.Empty(pressed)
    if not sync then
        for _, b in ipairs(BindList) do
            if not b.hold and downNow[b] and not rawLast[b] then
                local suppressed = false
                for _, o in ipairs(BindList) do
                    if o ~= b and not o.hold and downNow[o] and IsStrictSubset(keysOf[b], keysOf[o]) then
                        suppressed = true
                        break
                    end
                end
                if not suppressed then pressed[b.name] = true end
            end
        end
    end

    for _, b in ipairs(BindList) do rawLast[b] = downNow[b] end
end

local function Pressed(name)
    return pressed[name] == true
end

local keyDisplayNames = {
    [MOUSE_LEFT] = "LMB",
    [MOUSE_RIGHT] = "RMB",
    [MOUSE_MIDDLE] = "MMB",
    [MOUSE_4] = "MOUSE 4",
    [MOUSE_5] = "MOUSE 5",
    [MOUSE_WHEEL_UP] = "WHEEL UP",
    [MOUSE_WHEEL_DOWN] = "WHEEL DOWN",
    [KEY_EQUAL] = "+",
}

local function KeyName(k)
    return keyDisplayNames[k] or string.upper(input.GetKeyName(k) or tostring(k))
end

local function BindText(bind)
    local keys = BindKeys(bind)
    if #keys == 0 then return "NONE" end
    local names = {}
    for i, k in ipairs(keys) do names[i] = KeyName(k) end
    return table.concat(names, "+")
end

local function BindHints(names)
    local out = {}
    for _, n in ipairs(names) do
        local b = Binds[n]
        if b then out[#out + 1] = BindText(b) end
    end
    if #out == 0 then return nil end
    return "[" .. table.concat(out, " / ") .. "]"
end

local hullCache = {}
local maxVERTS = 3 * 40000

local sampleDirs = {
    Vector(1, 0, 0), Vector(-1, 0, 0), Vector(0, 1, 0), Vector(0, -1, 0), Vector(0, 0, 1), Vector(0, 0, -1),
    Vector(1, 1, 1), Vector(1, 1, -1), Vector(1, -1, 1), Vector(1, -1, -1), Vector(-1, 1, 1), Vector(-1, 1, -1), Vector(-1, -1, 1), Vector(-1, -1, -1),
}

local function BuildHull(mdl, ent)
    local cached = hullCache[mdl]
    if cached then return cached end

    local verts, n = {}, 0
    local ok, meshes = pcall(util.GetModelMeshes, mdl)
    if ok and istable(meshes) then
        for _, mesh in ipairs(meshes) do
            local list = mesh.verticies or mesh.triangles
            if istable(list) then
                for i = 1, #list do
                    local p = list[i].pos
                    if p then
                        verts[n + 1], verts[n + 2], verts[n + 3] = p.x, p.y, p.z
                        n = n + 3
                    end
                end
            end
            if n > maxVERTS then break end
        end
    end

    if n < 9 or n > maxVERTS then
        local mins, maxs = ent:GetModelBounds()
        verts, n = {}, 0
        for _, x in ipairs({ mins.x, maxs.x }) do
            for _, y in ipairs({ mins.y, maxs.y }) do
                for _, z in ipairs({ mins.z, maxs.z }) do
                    verts[n + 1], verts[n + 2], verts[n + 3] = x, y, z
                    n = n + 3
                end
            end
        end
    end

    local minX, minY, minZ = math.huge, math.huge, math.huge
    local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
    for i = 1, n, 3 do
        local x, y, z = verts[i], verts[i + 1], verts[i + 2]
        if x < minX then minX = x end
        if y < minY then minY = y end
        if z < minZ then minZ = z end
        if x > maxX then maxX = x end
        if y > maxY then maxY = y end
        if z > maxZ then maxZ = z end
    end
    local center = Vector((minX + maxX) * 0.5, (minY + maxY) * 0.5, (minZ + maxZ) * 0.5)
    local samples = {}
    for _, dir in ipairs(sampleDirs) do
        local best, bx, by, bz = -math.huge, 0, 0, 0
        for i = 1, n, 3 do
            local x, y, z = verts[i], verts[i + 1], verts[i + 2]
            local d = x * dir.x + y * dir.y + z * dir.z
            if d > best then best, bx, by, bz = d, x, y, z end
        end
        samples[#samples + 1] = Vector(bx, by, bz)
    end

    local hull = { verts = verts, n = n, center = center, samples = samples }
    hullCache[mdl] = hull
    return hull
end

local function SupportMin(hull, quat, dir)
    local d = quat:Conjugate():RotateVector(dir)
    local dx, dy, dz = d.x, d.y, d.z
    local v = hull.verts
    local m = math.huge
    for i = 1, hull.n, 3 do
        local p = v[i] * dx + v[i + 1] * dy + v[i + 2] * dz
        if p < m then m = p end
    end
    return m
end

local function GetEffectiveScale()
    if IsValid(ghost) and ghost.class == "prop_ragdoll" then return 1 end
    return ghostScale
end

local function RemoveGhost()
    if IsValid(ghost) then ghost:Remove() end
    ghost = nil
end

net.Receive("bppstart", function()
    local mdl = net.ReadString()
    RemoveGhost()
    ghost = ClientsideModel(mdl)
    ghost.class = net.ReadString()
    ghost:SetRenderMode(RENDERMODE_TRANSALPHA)
    ghost:SetColor(Color(255, 255, 255, 150))
    ghost:SetMoveType(MOVETYPE_NONE)
    ghost.hull = BuildHull(mdl, ghost)
    PollBinds(true)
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

local function SnapBaseQuat(n, ply)
    local fwd = Angle(0, ply:EyeAngles().y, 0):Forward()
    local w = math.Clamp((math.abs(n.z) - 0.5) / 0.4, 0, 1)
    local ref = v001 * (1 - w) + fwd * w
    ref = ref - n * ref:Dot(n)
    if ref:LengthSqr() < 1e-6 then
        ref = fwd - n * fwd:Dot(n)
        if ref:LengthSqr() < 1e-6 then ref = v100 - n * v100:Dot(n) end
    end
    ref:Normalize()
    local y = n:Cross(ref)
    y:Normalize()
    return bppQuaternion.FromBasis(ref, y, n)
end

local lastTraceTime = 0
local padding = 3
local surfaceGap = 0.5

hook.Add("Think", "bppthink", function()
    if not IsValid(ghost) then return end

    local ply = LocalPlayer()
    local tr = ply:GetEyeTrace()

    if tr.Hit then
        local hull = ghost.hull
        local scale = GetEffectiveScale()
        local n = tr.HitNormal:GetNormalized()

        local baseQuat
        if snapToGround then
            baseQuat = SnapBaseQuat(n, ply)
        else
            baseQuat = bppQuaternion.FromAngle(Angle(0, ply:EyeAngles().y, 0))
        end

        local finalQuat = baseQuat * rotationQuat
        finalQuat:Normalize()

        local pos
        if snapToGround or math.abs(n.z) > 0.1 then
            pos = tr.HitPos - n * (SupportMin(hull, finalQuat, n) * scale)
        else
            local mz = SupportMin(hull, finalQuat, v001) * scale
            local mn = SupportMin(hull, finalQuat, n) * scale
            pos = tr.HitPos - n * mn - v001 * mz
        end

        pos = pos + n * surfaceGap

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

            local c = hull.center
            local worldCenter = pos + finalQuat:RotateVector(c * scale)

            for _, s in ipairs(hull.samples) do
                local dir = (s - c) * scale
                local len = dir:Length()
                if len > padding then
                    dir = dir * (1 - padding / len)
                    local worldPoint = worldCenter + finalQuat:RotateVector(dir)
                    local trProbe = util.TraceLine({
                        start = worldCenter,
                        endpos = worldPoint,
                        filter = ply
                    })

                    local color = trProbe.Hit and Color(255, 0, 0, 100) or Color(0, 255, 0, 100)
                    debugoverlay.Sphere(worldPoint, 1, 0.1, color, true)

                    if trProbe.Hit then
                        ghost.lastBlocked = true
                        break
                    end
                end
            end
        end

        ghost.invalid = (ghost.lastBlocked or tooFar) and collisionCheck
        if ghost.invalid then
            ghost:SetColor(Color(255, 50, 50, 150))
        else
            ghost:SetColor(Color(255, 255, 255, 150))
        end

        ghost.targetPos = pos
        ghost.targetAng = finalQuat:ToAngle()

        if not ghost.lastPos then ghost.lastPos = pos end
        if not ghost.lastQuat then ghost.lastQuat = finalQuat end

        local alpha = 1 - math.exp(-FrameTime() * 12)
        local smoothPos = LerpVector(alpha, ghost.lastPos, pos)
        local smoothQuat = bppQuaternion.Slerp(ghost.lastQuat, finalQuat, alpha)

        ghost:SetPos(smoothPos)
        ghost:SetAngles(smoothQuat:ToAngle())
        if ghost.appliedScale ~= scale then
            ghost:SetModelScale(scale)
            ghost.appliedScale = scale
        end
        ghost.lastPos = smoothPos
        ghost.lastQuat = smoothQuat
    end
end)

local currentStepIndex = 3
local step = rotationSteps[currentStepIndex]
local currentAxisIndex = 1

local function AdjustScale(newScale)
    ghostScale = newScale
    if ghost.class ~= "prop_physics" and not notiSend then
        notification.AddLegacy("#notification.scale_warning", NOTIFY_GENERIC, 5)
        surface.PlaySound("buttons/button17.wav")
        notiSend = true
    end
end

hook.Add("Think", "bppinputs", function()
    if not IsValid(ghost) then return end

    PollBinds()

    --general
    if Pressed("place") then
        if not ghost.invalid then
            net.Start("bppspawn")
            net.WriteString(ghost.class)
            net.WriteVector(ghost.targetPos or ghost:GetPos())
            net.WriteAngle(ghost.targetAng or ghost:GetAngles())
            net.WriteString(ghost:GetModel())
            net.WriteFloat(GetEffectiveScale())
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

            if not IsBindHeld("keep") then
                RemoveGhost()
                return
            end
        else
            surface.PlaySound("buttons/button10.wav")
        end
    end
    if Pressed("cancel") then
        RemoveGhost()
        return
    end

    --rotation
    if Pressed("rot_mode") then
        if rotationMode == "yaw" then
            rotationMode = "pitch"
        elseif rotationMode == "pitch" then
            rotationMode = "roll"
        else
            rotationMode = "yaw"
        end
        lastModeSwitch = CurTime()
    end
    if Pressed("rot_reset") then
        rotationQuat = bppQuaternion.new()
    end
    if Pressed("rot_step") then
        currentStepIndex = currentStepIndex + 1
        if currentStepIndex > #rotationSteps then
            currentStepIndex = 1
        end
        step = rotationSteps[currentStepIndex]
    end

    --axis
    if Pressed("axis_switch") then
        currentAxisIndex = currentAxisIndex + 1
        if currentAxisIndex > #axes then currentAxisIndex = 1 end
        activeAxis = axes[currentAxisIndex]
        lastAxisSwitch = CurTime()
    end
    if Pressed("axis_up") then axisOffsets[activeAxis] = axisOffsets[activeAxis] + axisStep end
    if Pressed("axis_down") then axisOffsets[activeAxis] = axisOffsets[activeAxis] - axisStep end
    if Pressed("axis_reset") then axisOffsets[activeAxis] = 0 end
    if Pressed("axis_reset_all") then
        for k, _ in pairs(axisOffsets) do
            axisOffsets[k] = 0
        end
    end

    --scaling
    if ghost.class ~= "prop_ragdoll" then
        if Pressed("scale_up") then AdjustScale(math.min(ghostScale + scaleStep, 5)) end
        if Pressed("scale_down") then AdjustScale(math.max(ghostScale - scaleStep, 0.1)) end
        if Pressed("scale_reset") then ghostScale = 1 end
    end

    --settings
    if Pressed("freeze") then ghostFreeze = not ghostFreeze end
    if Pressed("collision") then collisionCheck = not collisionCheck end
    if Pressed("snap") then snapToGround = not snapToGround end
    if Pressed("gizmo") then showGizmo = not showGizmo end
    if Pressed("hud") then showHUD = not showHUD end
    if Pressed("weld") then autoWeld = not autoWeld end
end)

local lastScrollTime = 0
local function ApplyScroll(delta)
    if not IsValid(ghost) or delta == 0 then return end

    if CurTime() - lastScrollTime < 0.03 then return end
    lastScrollTime = CurTime()

    local stepAmount = step * math.Clamp(delta, -1, 1)

    local deltaQuat
    if rotationMode == "yaw" then
        deltaQuat = bppQuaternion.FromAxisAngle(Vector(0, 0, 1), stepAmount)
    elseif rotationMode == "pitch" then
        deltaQuat = bppQuaternion.FromAxisAngle(Vector(1, 0, 0), stepAmount)
    elseif rotationMode == "roll" then
        deltaQuat = bppQuaternion.FromAxisAngle(Vector(0, 1, 0), stepAmount)
    end

    rotationQuat = rotationQuat * deltaQuat
    rotationQuat:Normalize()
end

hook.Add("InputMouseApply", "bpprotate", function(cmd)
    if not IsValid(ghost) then return end
    ApplyScroll(cmd:GetMouseWheel())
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
    local q = ghost.lastQuat or bppQuaternion.FromAngle(ghost:GetAngles())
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
local hintColor = Color(255, 0, 255)
hook.Add("HUDPaint", "bpphud", function()
    if not IsValid(ghost) then return end
    local x, y = 30, ScrH() / 5
    if not showHUD then
        local textX = x
        surface.SetFont("CloseCaption_Bold")
        local hint = BindHints({ "hud" })
        if hint then
            draw.SimpleText(hint, "CloseCaption_Bold", textX, y + 250, hintColor, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            textX = textX + surface.GetTextSize(hint .. " ")
        end
        draw.SimpleText("#hud.show", "CloseCaption_Bold", textX, y + 250, color_white, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        return
    end

    local on = language.GetPhrase("hud.on")
    local off = language.GetPhrase("hud.off")

    local hudGroups = {
        {
            title = "#hud.actions.title",
            options = {
                {text = "#hud.actions.place", color = color_white, binds = { "place" }},
                {text = "#hud.actions.continuous", color = color_white, binds = { "keep" }},
                {text = "#hud.actions.cancel", color = color_white, binds = { "cancel" }},
            }
        },
        {
            title = "#hud.rotation.title",
            options = {
                {
                    text = "#hud.rotation.mode",
                    color = color_white,
                    suffix = string.upper(rotationMode),
                    suffixColor = axisColors[rotationAxisMap[rotationMode]] or color_white,
                    binds = { "rot_mode" }
                },
                {
                    text = "#hud.rotation.step",
                    color = color_white,
                    suffix = step .. "°",
                    suffixColor = Color(100, 255, 100),
                    binds = { "rot_step" }
                },
                {text = "#hud.rotation.reset", color = color_white, binds = { "rot_reset" }},
            }
        },
        {
            title = "#hud.axis.title",
            options = {
                {text = "#hud.axis.move", color = color_white, binds = { "axis_up", "axis_down" }},
                {
                    text = "#hud.axis.switch",
                    color = color_white,
                    suffix = axes[currentAxisIndex],
                    suffixColor = axisColors[axes[currentAxisIndex]] or color_white,
                    binds = { "axis_switch" }
                },
                {text = "#hud.axis.reset_current", color = color_white, binds = { "axis_reset" }},
                {text = "#hud.axis.reset_all", color = color_white, binds = { "axis_reset_all" }},
            }
        },
    }

    if ghost.class ~= "prop_ragdoll" then
        table.insert(hudGroups, {
            title = "#hud.scaling.title",
            options = {
                {text = language.GetPhrase("hud.scaling.adjust") .. ghostScale, color = color_white, binds = { "scale_up", "scale_down" }},
                {text = "#hud.scaling.reset", color = color_white, binds = { "scale_reset" }},
            }
        })
    end

    table.insert(hudGroups, {
        title = "#hud.settings.title",
        options = {
            {text = language.GetPhrase("hud.settings.freeze") .. (ghostFreeze and on or off), color = ghostFreeze and Color(100,255,100) or Color(255,100,100), binds = { "freeze" }},
            {text = language.GetPhrase("hud.settings.weld") .. (autoWeld and on or off), color = autoWeld and Color(100,255,100) or Color(255,100,100), binds = { "weld" }},
            {text = language.GetPhrase("hud.settings.collision") .. (collisionCheck and on or off), color = collisionCheck and Color(100,255,100) or Color(255,100,100), binds = { "collision" }},
            {text = language.GetPhrase("hud.settings.snap") .. (snapToGround and on or off), color = snapToGround and Color(100,255,100) or Color(255,100,100), binds = { "snap" }},
            {text = language.GetPhrase("hud.settings.gizmo") .. (showGizmo and on or off), color = showGizmo and Color(100,255,100) or Color(255,100,100), binds = { "gizmo" }},
            {text = "#hud.hide", color = color_white, binds = { "hud" }}
        }
    })

    for _, group in ipairs(hudGroups) do
        draw.SimpleText(group.title, "CloseCaption_Bold", x, y, headerColor)
        y = y + 24
        for _, opt in ipairs(group.options) do
            local textX = x + 10
            surface.SetFont("CloseCaption_Bold")
            local hint = opt.binds and BindHints(opt.binds)
            if hint then
                draw.SimpleText(hint, "CloseCaption_Bold", textX, y, hintColor)
                textX = textX + surface.GetTextSize(hint .. " ")
            end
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

    local glowCol
    if ghost.invalid then
        glowCol = Color(255, 0, 0)
    else
        glowCol = Color(0, 255, 0)
    end

    halo.Add({ ghost }, glowCol, 1, 1, 1, true, false)
end)

hook.Add("OnSpawnMenuOpen", "bppcancelonmenu", function()
    RemoveGhost()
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

    if bind == "invprev" then
        ApplyScroll(1)
    elseif bind == "invnext" then
        ApplyScroll(-1)
    end

    if not allowedBinds[bind] then
        return true
    end
end)

hook.Add("PopulateToolMenu", "bppsettingsmenu", function()
    spawnmenu.AddToolMenuOption("Utilities", "Prop Placement", "bpp_settings", "Ghost Preview", "", "", function(panel)
        panel:ClearControls()

        panel:CheckBox("Enable ghost preview", "cl_bpp_enable")
        panel:CheckBox("Ghost preview for ragdolls", "cl_bpp_enable_ragdoll")
        panel:CheckBox("Ghost preview for entities", "cl_bpp_enable_ent")

        panel:Help("Key bindings. Every action has two slots: fill one for a single key, both for a combo (e.g. R + LALT). Mouse buttons work too")

        local binders = {}

        for _, bind in ipairs(BindList) do
            local row = vgui.Create("DPanel")
            row:SetTall(24)
            row:SetPaintBackground(false)

            local reset = vgui.Create("DButton", row)
            reset:SetText("R")
            reset:SetTooltip("Reset to default")
            reset:SetWide(24)
            reset:Dock(RIGHT)

            local b2 = vgui.Create("DBinder", row)
            b2:SetWide(64)
            b2:Dock(RIGHT)
            b2:DockMargin(4, 0, 4, 0)
            b2:SetValue(bind.cv2:GetInt())
            b2.OnChange = function(_, num) bind.cv2:SetInt(num) end

            local b1 = vgui.Create("DBinder", row)
            b1:SetWide(64)
            b1:Dock(RIGHT)
            b1:SetValue(bind.cv1:GetInt())
            b1.OnChange = function(_, num) bind.cv1:SetInt(num) end

            local lbl = vgui.Create("DLabel", row)
            lbl:SetText(bind.label)
            lbl:SetDark(true)
            lbl:Dock(FILL)

            reset.DoClick = function()
                bind.cv1:SetInt(bind.defaults[1])
                bind.cv2:SetInt(bind.defaults[2])
                b1:SetValue(bind.defaults[1])
                b2:SetValue(bind.defaults[2])
            end

            binders[#binders + 1] = { bind = bind, b1 = b1, b2 = b2 }
            panel:AddItem(row)
        end

        local resetAll = panel:Button("Reset all bindings to default")
        resetAll.DoClick = function()
            for _, entry in ipairs(binders) do
                entry.bind.cv1:SetInt(entry.bind.defaults[1])
                entry.bind.cv2:SetInt(entry.bind.defaults[2])
                entry.b1:SetValue(entry.bind.defaults[1])
                entry.b2:SetValue(entry.bind.defaults[2])
            end
        end
    end)
end)
