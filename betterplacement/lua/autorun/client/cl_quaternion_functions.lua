--thank you grok for making this

bppQuaternion = bppQuaternion or {}
bppQuaternion.__index = bppQuaternion

-- Create a new quaternion. Defaults to identity (no rotation) if no parameters are provided
function bppQuaternion.new(w, x, y, z)
    local self = setmetatable({}, bppQuaternion)
    self.w = w or 1
    self.x = x or 0
    self.y = y or 0
    self.z = z or 0
    return self
end

-- Return the conjugate of the quaternion (inverse rotation for unit quaternions)
function bppQuaternion:Conjugate()
    return bppQuaternion.new(self.w, -self.x, -self.y, -self.z)
end

-- Normalize the quaternion to unit length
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

-- Rotate a vector by this quaternion
function bppQuaternion:RotateVector(vec)
    local qvec = bppQuaternion.new(0, vec.x, vec.y, vec.z)
    local res = self * qvec * self:Conjugate() -- Rotate: q * v * q^-1
    return Vector(res.x, res.y, res.z)
end

-- Quaternion multiplication (combines rotations)
function bppQuaternion:__mul(other)
    return bppQuaternion.new(
        self.w * other.w - self.x * other.x - self.y * other.y - self.z * other.z,
        self.w * other.x + self.x * other.w + self.y * other.z - self.z * other.y,
        self.w * other.y - self.x * other.z + self.y * other.w + self.z * other.x,
        self.w * other.z + self.x * other.y - self.y * other.x + self.z * other.w
    )
end

-- Create a quaternion from an axis and an angle in degrees
function bppQuaternion.FromAxisAngle(axis, angle)
    angle = math.rad(angle) / 2
    local sin = math.sin(angle)
    local cos = math.cos(angle)
    axis:Normalize()
    return bppQuaternion.new(cos, axis.x * sin, axis.y * sin, axis.z * sin):Normalize()
end

local function copysign(x, y)
    if y >= 0 then
        return math.abs(x)
    else
        return -math.abs(x)
    end
end

-- Convert quaternion to Euler angles (pitch, yaw, roll) in degrees
function bppQuaternion:ToAngle()
    local sinr_cosp = 2 * (self.w * self.x + self.y * self.z)
    local cosr_cosp = 1 - 2 * (self.x ^ 2 + self.y ^ 2)
    local roll = math.deg(math.atan2(sinr_cosp, cosr_cosp))

    local sinp = 2 * (self.w * self.y - self.z * self.x)
    local pitch
    if math.abs(sinp) >= 1 then
        pitch = math.deg(copysign(math.pi / 2, sinp))
    else
        pitch = math.deg(math.asin(sinp))
    end

    local siny_cosp = 2 * (self.w * self.z + self.x * self.y)
    local cosy_cosp = 1 - 2 * (self.y ^ 2 + self.z ^ 2)
    local yaw = math.deg(math.atan2(siny_cosp, cosy_cosp))

    return Angle(pitch, yaw, roll)
end

-- Create a quaternion from Euler angles (Angle object)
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

-- Create a quaternion that rotates from one vector to another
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