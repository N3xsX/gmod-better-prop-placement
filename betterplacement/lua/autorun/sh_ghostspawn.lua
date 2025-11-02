--part of the code yoinked from NextKurome76TheSoldier's Collision Resizer Fix https://steamcommunity.com/sharedfiles/filedetails/?id=2197220204
local function ValidPhysObj(obj)
    return TypeID(obj) == TYPE_PHYSOBJ and obj:IsValid()
end

local ENT = {
    Type = "anim",
    Spawnable = false,
    DisableDuplicator = true
}

local function ScalePhysics(ent, factor)
    ent:PhysicsInit(SOLID_VPHYSICS)
    local physObj = ent:GetPhysicsObject()
    if not ValidPhysObj(physObj) then return false end

    local convexMesh = physObj:GetMeshConvexes()
    if not istable(convexMesh) or #convexMesh < 1 then return false end

    for _, convex in pairs(convexMesh) do
        for key, vertex in pairs(convex) do
            convex[key] = vertex.pos * factor
        end
    end

    ent:PhysicsInitMultiConvex(convexMesh)
    ent:EnableCustomCollisions(true)
    return ValidPhysObj(ent:GetPhysicsObject())
end

if CLIENT then
    local PhysCache = {}

    local function PurgeInvalid(tbl)
        for key in pairs(tbl) do
            if not isentity(key) or not key:IsValid() then tbl[key] = nil end
        end
    end

    local function GeneratePhysData(ent)
        PurgeInvalid(PhysCache)
        local data = { Vector(1, 1, 1) }
        PhysCache[ent] = data
        return data
    end

    function ENT:Think()
        local parent = self:GetParent()
        if not isentity(parent) or not parent:IsValid() then return end

        local phys = parent:GetPhysicsObject()
        if not ValidPhysObj(phys) then return end

        phys:SetPos(parent:GetPos())
        phys:SetAngles(parent:GetAngles())
        phys:EnableMotion(false)
        phys:Sleep()
    end

    function ENT:UpdatePhysScale(ent)
        local data = PhysCache[ent]

        local function ApplyPhys(factor)
            if ScalePhysics(ent, factor) then
                local phys = ent:GetPhysicsObject()
                phys:SetPos(ent:GetPos())
                phys:SetAngles(ent:GetAngles())
                phys:EnableMotion(false)
                phys:Sleep()
            end
        end

        if data then
            ApplyPhys(data[1])
        elseif isfunction(self.GetActualPhysicsScale) then
            local scale = Vector(self:GetActualPhysicsScale())
            if scale ~= Vector(1, 1, 1) and scale ~= Vector(0, 0, 0) then
                data = GeneratePhysData(ent)
                data[1]:Set(scale)
                ApplyPhys(scale)
            end
        end
    end
end

function ENT:SetupDataTables()
    self:NetworkVar("String", 1, "ActualPhysicsScale", { KeyName = "actualphysicsscale" })
    if CLIENT then
        local parent = self:GetParent()
        if isentity(parent) and parent:IsValid() then
            self:UpdatePhysScale(parent)
        end
    end
end

scripted_ents.Register(ENT, "sizehdl")