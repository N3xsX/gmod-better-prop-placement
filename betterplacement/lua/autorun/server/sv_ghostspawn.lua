util.AddNetworkString("bppstart")
util.AddNetworkString("bppspawn")
util.AddNetworkString("bppsetscale")

local enableBPP = CreateConVar("sv_bpp_enable", "1", { FCVAR_ARCHIVE }, "", 0, 1)

local function spawnEntity(ply, model, class)
    if not enableBPP:GetBool() then return true end
    if not tobool(ply:GetInfoNum("cl_bpp_enable", 1)) then return true end
    if not IsValid(ply) or not ply:IsPlayer() then return true end
    local wep = ply:GetActiveWeapon()
    if IsValid(wep) and wep:GetClass() == "gmod_tool" then
        return true
    end
    net.Start("bppstart")
    net.WriteString(model)
    net.WriteString(class)
    net.Send(ply)
    return false
end

hook.Add("PlayerSpawnProp", "bpppropspawn", function(ply, model)
    return spawnEntity(ply, model, "prop_physics")
end)

hook.Add("PlayerSpawnRagdoll", "bppragdollspawn", function(ply, model)
    if not tobool(ply:GetInfoNum("cl_bpp_enable_ragdoll", 1)) then return true end
    return spawnEntity(ply, model, "prop_ragdoll")
end)

hook.Add("PlayerSpawnSENT", "bppentityspawn", function(ply, class)
    if not tobool(ply:GetInfoNum("cl_bpp_enable_ent", 1)) then return true end
    local ent = ents.Create(class)
    if not IsValid(ent) then return end
    ent:Spawn()
    local model = ent:GetModel()
    ent:Remove()
    if not model then return true end
    return spawnEntity(ply, model, class)
end)

/*hook.Add("PlayerSpawnNPC", "bppnpcspawn", function(ply, class)
    local ent = ents.Create(class)
    if not IsValid(ent) then return end
    ent:Spawn()
    local model = ent:GetModel()
    ent:Remove()
    if not model then return true end
    return spawnEntity(ply, model, class)
end)*/

hook.Add("LoadGModSave", "bppdisableonsave", function()
    hook.Remove("PlayerSpawnProp", "bpppropspawn")
    hook.Remove("PlayerSpawnRagdoll", "bppragdollspawn")
    hook.Remove("PlayerSpawnSENT", "bppentityspawn")
    timer.Simple(1, function()
        hook.Add("PlayerSpawnProp", "bpppropspawn", function(ply, model)
            return spawnEntity(ply, model, "prop_physics")
        end)
        hook.Add("PlayerSpawnRagdoll", "bppragdollspawn", function(ply, model)
            if not tobool(ply:GetInfoNum("cl_bpp_enable_ragdoll", 1)) then return true end
            return spawnEntity(ply, model, "prop_ragdoll")
        end)
        hook.Add("PlayerSpawnSENT", "bppentityspawn", function(ply, class)
            if not tobool(ply:GetInfoNum("cl_bpp_enable_ent", 1)) then return true end
            local ent = ents.Create(class)
            if not IsValid(ent) then return end
            ent:Spawn()
            local model = ent:GetModel()
            ent:Remove()
            if not model then return true end
            return spawnEntity(ply, model, class)
        end)
    end)
end)

---< parts of the code yoinked from NextKurome76TheSoldier's Collision Resizer Fix https://steamcommunity.com/sharedfiles/filedetails/?id=2197220204
local function IsValidPhysicsObject(physobj)
    return (TypeID(physobj) == TYPE_PHYSOBJ) and physobj:IsValid()
end

local function FindSizeHandler(ent)
    for _, handler in pairs(ents.FindByClass("sizehdl")) do
        if (handler:GetParent() == ent) then return handler end
    end
end

local function CreateSizeHandler(ent)
    if not IsValid(ent) then return end
    local handler = ents.Create("sizehdl")
    handler:SetPos(ent:GetPos())
    handler:SetAngles(ent:GetAngles())
    handler:SetModel("models/maxofs2d/cube_tool.mdl")
    handler:SetNoDraw(true)
    handler:DrawShadow(false)
    handler:SetNotSolid(true)
    handler:SetMoveType(MOVETYPE_NONE)
    handler:SetParent(ent)
    handler:SetTransmitWithParent(true)
    handler:Spawn()
    return handler
end

local function GetSizeHandler(ent)
    if not IsValid(ent) then return end
    local handler = FindSizeHandler(ent)
    if isentity(handler) and handler:IsValid() then return handler end
    return CreateSizeHandler(ent)
end

local function ResizeObject(ent, scale)
    local oldPhys = ent:GetPhysicsObject()
    local wasFrozen = IsValidPhysicsObject(oldPhys) and not oldPhys:IsMotionEnabled()

    ent:PhysicsInit(SOLID_VPHYSICS)
    local physobj = ent:GetPhysicsObject()
    if not IsValidPhysicsObject(physobj) then return false end
    local mass = physobj:GetMass()
    local physmesh = physobj:GetMeshConvexes()
    if not istable(physmesh) or #physmesh < 1 then return false end
    for _, convex in pairs(physmesh) do
        for poskey, postab in pairs(convex) do
            convex[poskey] = postab.pos * scale
        end
    end
    ent:PhysicsInitMultiConvex(physmesh)
    ent:EnableCustomCollisions(true)
    local physobj_new = ent:GetPhysicsObject()
    if IsValidPhysicsObject(physobj_new) then
        mass = mass * scale.x * scale.y * scale.z
        physobj_new:SetMass(math.Clamp(mass, 0.1, 50000))
        physobj_new:SetDamping(0, 0)
        if wasFrozen then
            physobj_new:EnableMotion(false)
        else
            physobj_new:Wake()
        end
    end
    return true
end
--->

local function SetScale(ent, scale)
    if not ent:IsValid() then return end
    local success = ResizeObject(ent, scale)
    if success then
        GetSizeHandler(ent):SetActualPhysicsScale(tostring(scale))
        if not game.SinglePlayer() then -- fixed scale in multiplayer
            ent:SetModelScale(scale.x)
        end
        net.Start("bppsetscale")
        net.WriteEntity(ent)
        net.WriteVector(scale)
        net.Broadcast()
    end
end

duplicator.RegisterEntityModifier("bpp_scale", function(ply, ent, data)
    if IsValid(ent) and data.scale then
        SetScale(ent, data.scale)
        ent.BPPScale = data.scale
        local phys = ent:GetPhysicsObject()
        if IsValid(phys) then
            phys:SetMass(data.mass or phys:GetMass())
            if data.damping then
                phys:SetDamping(unpack(data.damping))
            end
            if phys:IsMotionEnabled() then phys:Wake() end
        end
    end
end)

net.Receive("bppspawn", function(len, ply)
    local class = net.ReadString()
    local pos = net.ReadVector()
    local ang = net.ReadAngle()
    local mdl = net.ReadString()
    local scl = net.ReadFloat()
    local freeze = net.ReadBool()
    local doWeld = net.ReadBool()
    local targetEnt = doWeld and net.ReadEntity() or nil
    if not mdl then return end

    local ent = ents.Create(class)
    if not IsValid(ent) then return end
    ent:SetModel(mdl)
    ent:SetPos(pos)
    ent:SetAngles(ang)
    ent:Spawn()

    if class == "prop_physics" then
        hook.Run("PlayerSpawnedProp", ply, mdl, ent)
    elseif class == "prop_ragdoll" then
        hook.Run("PlayerSpawnedRagdoll", ply, mdl, ent)
    else
        hook.Run("PlayerSpawnedSENT", ply, ent)
    end

    if scl ~= 1 then
        local scale = Vector(scl, scl, scl)
        SetScale(ent, scale)
        local phys = ent:GetPhysicsObject()
        local mass = IsValid(phys) and phys:GetMass() or 1
        local dm1, dm2 = IsValid(phys) and phys:GetDamping() or 0, 0
        duplicator.StoreEntityModifier(ent, "bpp_scale", {
            scale = scale,
            mass = mass,
            damping = { dm1, dm2 }
        })
    end

    if freeze then
        local phys = ent:GetPhysicsObject()
        if IsValid(phys) then
            phys:EnableMotion(false)
        end
    end

    if doWeld and IsValid(targetEnt) then
        constraint.Weld(ent, targetEnt, 0, 0, 0, true, false)
    end

    cleanup.Add(ply, "props", ent)
    undo.Create(class)
    undo.AddEntity(ent)
    undo.SetPlayer(ply)
    undo.Finish()
end)