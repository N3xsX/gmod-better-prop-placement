--thank you grok for making this

bppQuaternion = bppQuaternion or {}
bppQuaternion.__index = bppQuaternion

function bppQuaternion.new(w, x, y, z)
    local self = setmetatable({}, bppQuaternion)
    self.w = w or 1
    self.x = x or 0
    self.y = y or 0
    self.z = z or 0
    return self
end

function bppQuaternion:Conjugate()
    return bppQuaternion.new(self.w, -self.x, -self.y, -self.z)
end

function bppQuaternion:Normalize()
    local len = math.sqrt(self.w ^ 2 + self.x ^ 2 + self.y ^ 2 + self.z ^ 2)
    if len > 0 then
        self.w = self.w / len
        self.x = self.x / len
        self.y = self.y / len
        self.z = self.z / len
    end
    return self
end

function bppQuaternion:RotateVector(vec)
    local qvec = bppQuaternion.new(0, vec.x, vec.y, vec.z)
    local res = self * qvec * self:Conjugate()
    return Vector(res.x, res.y, res.z)
end

function bppQuaternion:__mul(other)
    return bppQuaternion.new(
        self.w * other.w - self.x * other.x - self.y * other.y - self.z * other.z,
        self.w * other.x + self.x * other.w + self.y * other.z - self.z * other.y,
        self.w * other.y - self.x * other.z + self.y * other.w + self.z * other.x,
        self.w * other.z + self.x * other.y - self.y * other.x + self.z * other.w
    )
end

function bppQuaternion.FromAxisAngle(axis, angle)
    angle = math.rad(angle) / 2
    local sin = math.sin(angle)
    local cos = math.cos(angle)
    axis:Normalize()
    return bppQuaternion.new(cos, axis.x * sin, axis.y * sin, axis.z * sin):Normalize()
end

function bppQuaternion:ToAngle()
    local f = self:RotateVector(Vector(1, 0, 0))
    local l = self:RotateVector(Vector(0, 1, 0))
    local u = self:RotateVector(Vector(0, 0, 1))

    local xy = math.sqrt(f.x * f.x + f.y * f.y)
    local pitch, yaw, roll
    if xy > 0.001 then
        yaw = math.deg(math.atan2(f.y, f.x))
        pitch = math.deg(math.atan2(-f.z, xy))
        roll = math.deg(math.atan2(l.z, u.z))
    else
        yaw = math.deg(math.atan2(-l.x, l.y))
        pitch = math.deg(math.atan2(-f.z, xy))
        roll = 0
    end

    return Angle(pitch, yaw, roll)
end

function bppQuaternion.FromBasis(bx, by, bz)
    local m00, m10, m20 = bx.x, bx.y, bx.z
    local m01, m11, m21 = by.x, by.y, by.z
    local m02, m12, m22 = bz.x, bz.y, bz.z
    local trace = m00 + m11 + m22
    local w, x, y, z

    if trace > 0 then
        local s = math.sqrt(trace + 1) * 2
        w = 0.25 * s
        x = (m21 - m12) / s
        y = (m02 - m20) / s
        z = (m10 - m01) / s
    elseif m00 > m11 and m00 > m22 then
        local s = math.sqrt(1 + m00 - m11 - m22) * 2
        w = (m21 - m12) / s
        x = 0.25 * s
        y = (m01 + m10) / s
        z = (m02 + m20) / s
    elseif m11 > m22 then
        local s = math.sqrt(1 + m11 - m00 - m22) * 2
        w = (m02 - m20) / s
        x = (m01 + m10) / s
        y = 0.25 * s
        z = (m12 + m21) / s
    else
        local s = math.sqrt(1 + m22 - m00 - m11) * 2
        w = (m10 - m01) / s
        x = (m02 + m20) / s
        y = (m12 + m21) / s
        z = 0.25 * s
    end

    return bppQuaternion.new(w, x, y, z):Normalize()
end

function bppQuaternion.FromAngle(ang)
    local cy = math.cos(math.rad(ang.y) * 0.5)
    local sy = math.sin(math.rad(ang.y) * 0.5)
    local cp = math.cos(math.rad(ang.p) * 0.5)
    local sp = math.sin(math.rad(ang.p) * 0.5)
    local cr = math.cos(math.rad(ang.r) * 0.5)
    local sr = math.sin(math.rad(ang.r) * 0.5)

    return bppQuaternion.new(
        cr * cp * cy + sr * sp * sy,
        sr * cp * cy - cr * sp * sy,
        cr * sp * cy + sr * cp * sy,
        cr * cp * sy - sr * sp * cy
    ):Normalize()
end

function bppQuaternion.FromVectors(fromVec, toVec)
    fromVec:Normalize()
    toVec:Normalize()
    local dot = fromVec:Dot(toVec)
    if dot >= 1 then return bppQuaternion.new(1, 0, 0, 0) end
    if dot <= -1 then
        local axis = fromVec:Cross(Vector(1, 0, 0))
        if axis:LengthSqr() < 0.01 then axis = fromVec:Cross(Vector(0, 1, 0)) end
        axis:Normalize()
        return bppQuaternion.FromAxisAngle(axis, 180)
    end
    local angle = math.deg(math.acos(dot))
    local axis = fromVec:Cross(toVec)
    return bppQuaternion.FromAxisAngle(axis, angle)
end

function bppQuaternion.Slerp(q1, q2, t)
    q1 = q1:Normalize()
    q2 = q2:Normalize()

    local dot = q1.w * q2.w + q1.x * q2.x + q1.y * q2.y + q1.z * q2.z

    if dot < 0 then
        q2 = bppQuaternion.new(-q2.w, -q2.x, -q2.y, -q2.z)
        dot = -dot
    end

    if dot > 0.9995 then
        return bppQuaternion.new(
            q1.w + t * (q2.w - q1.w),
            q1.x + t * (q2.x - q1.x),
            q1.y + t * (q2.y - q1.y),
            q1.z + t * (q2.z - q1.z)
        ):Normalize()
    end

    local theta_0 = math.acos(dot)
    local theta = theta_0 * t
    local sin_theta = math.sin(theta)
    local sin_theta_0 = math.sin(theta_0)

    local s0 = math.cos(theta) - dot * sin_theta / sin_theta_0
    local s1 = sin_theta / sin_theta_0

    return bppQuaternion.new(
        (q1.w * s0) + (q2.w * s1),
        (q1.x * s0) + (q2.x * s1),
        (q1.y * s0) + (q2.y * s1),
        (q1.z * s0) + (q2.z * s1)
    ):Normalize()
end