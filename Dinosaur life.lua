--[[=========================================================
  DinoLife Hub v3.3 | Dinosaur Life | place 75541741887441
  COMPLETE build - replace the whole file with this.

  CONFIRMED from your spy report (the game's own code):
   - Kill Aura  : AttackHandlerRemoteEvent(target Humanoid)
                  + optional SpecialAttackRemoteEvent_PounceAttack(hum, bone)
                  bone learned from MobileActionsMount / watching your attacks
   - Inf Stats  : local freeze every frame + optional official save
                  SaveCharacterStatsRemoteEvent(char, stat, 100)
   - Auto Eat   : AskServerToStartOrStopCarryingRemoteEvent(carcass)
                  -> plants/prompts/eating remotes as fallback
   - Auto Water : AskServerToSetSubStateRemoteFunction("Drinking") -> nil
   - Auto Rest  : rest prompts + "Resting"/"Sleeping"/"Sitting" substates
   - Attack sounds via ReplicateEffectsRemoteEvent
   - Tools     : Dump Everything (1 button, copies) + Record 60s (auto copy)

  VERSION 3.3 -> header + status bar + console.
  If you do NOT see v3.3, Delta cached the old file (use ?v=3.3).
  Risky toggles are never auto-enabled from a saved config.
=========================================================]]

local VERSION = "3.3"

local Players = game:GetService("Players")
local RS = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local RepStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local GuiService = game:GetService("GuiService")
local VirtualUser = game:GetService("VirtualUser")
local LP = Players.LocalPlayer
local env = (typeof(getgenv) == "function" and getgenv()) or _G

local VIM
pcall(function() VIM = game:GetService("VirtualInputManager") end)

if env.__DinoHub3Unload then pcall(env.__DinoHub3Unload) end

local alive = true
local conns = {}
local function track(c) conns[#conns + 1] = c return c end

---------------- config ----------------
local DEFAULTS = {
	AntiAFK = true,
	Fly = false, FlySpeed = 30, CapLegit = true,
	TravelSpeed = 30,
	AutoEat = false, AutoWater = false, AutoRest = false,
	EatDrinkBelow = 40, StopFood = 90, StopWater = 90, RestBelow = 25, StopRest = 95,
	AutoQuest = false,
	AutoPickup = false, PickMeat = true, PickEggs = false, PickupRange = 10,
	KillAura = false, KASpecial = true, KASound = true, KARange = 12, KARate = 0.7,
	KAFriends = true, KAPlayersOnly = false, KAFace = false,
	AntiGrab = false,
	InfStamina = false, InfOxygen = false, InfFood = false, InfWater = false,
	InfServerSave = false,
	ESP = false, Chams = true, ShowName = true, ShowAnimal = true, ShowHealth = true,
	ShowDist = true, Tracers = false, ESPDist = 600, ESPTextSize = 12,
	CarnCol = { 255, 80, 80 }, HerbCol = { 90, 220, 110 }, OmniCol = { 255, 190, 70 },
	WorldESP = false, WMeat = true, WLeaves = false, WEggs = true, WZones = false,
	WDist = 600, WTextSize = 12,
	Fullbright = false, NoFog = false, CustomFOV = false, FOV = 80, FarZoom = false,
	UIScale = 1,
}
local RISKY = { KillAura = true, KASpecial = true, Fly = true, AntiGrab = true,
	InfStamina = true, InfOxygen = true, InfFood = true, InfWater = true, InfServerSave = true,
	AutoEat = true, AutoWater = true, AutoRest = true, AutoPickup = true, AutoQuest = true }
local Cfg = {}
for k, v in pairs(DEFAULTS) do
	if type(v) == "table" then Cfg[k] = { v[1], v[2], v[3] } else Cfg[k] = v end
end
local setters = {}

local LEGIT_SPEED = 32

---------------- confirmed names ----------------
local REM_ATTACK_MAIN = "AttackHandlerRemoteEvent"
local REM_ATTACK_SPECIAL = "SpecialAttackRemoteEvent_PounceAttack"
local REM_EFFECTS = "ReplicateEffectsRemoteEvent"
local REM_CARRY = "AskServerToStartOrStopCarryingRemoteEvent"
local REM_SAVE_STATS = "SaveCharacterStatsRemoteEvent"
local REM_SUBSTATE = "AskServerToSetSubStateRemoteFunction"
local EAT_REMOTES = { "StartEatingCarcassesRemotEvent", "VegetationEatingRemoteEvent", "InsectsEatingRemoteEvent" }
local REST_SUBS = { "Resting", "Sleeping", "Sitting", "Rest" }
local DRINK_SUB = "Drinking"
local GRAB_WORDS = { "grab", "escape", "struggle", "mash", "break free", "shake", "tap to", "bite back", "claw" }

---------------- status ----------------
local Status = { text = "ready", fn = nil }
function Status.set(t)
	Status.text = tostring(t)
	if Status.fn then pcall(Status.fn, Status.text) end
end

---------------- helpers ----------------
local function myModel()
	if LP.Character and LP.Character.Parent then return LP.Character end
	return workspace:FindFirstChild(LP.Name)
end

local function rootOf(m)
	if not m then return nil end
	if m:IsA("BasePart") then return m end
	local hrp = m:FindFirstChild("HumanoidRootPart")
	if hrp then return hrp end
	if m:IsA("Model") and m.PrimaryPart then return m.PrimaryPart end
	return m:FindFirstChildWhichIsA("BasePart", true)
end

local function posOf(inst)
	if not inst then return nil end
	if inst:IsA("BasePart") then return inst.Position end
	if inst:IsA("Attachment") then return inst.WorldPosition end
	if inst:IsA("Model") then
		local ok, cf = pcall(function() return inst:GetPivot() end)
		if ok then return cf.Position end
	end
	local bp = inst:FindFirstChildWhichIsA("BasePart", true)
	return bp and bp.Position or nil
end

local function treeWalk(root, maxNodes, maxDepth, cb)
	local nodes, stop = 0, false
	local function rec(node, depth)
		if stop or depth >= maxDepth or nodes >= maxNodes then return end
		for _, c in ipairs(node:GetChildren()) do
			if stop then return end
			nodes = nodes + 1
			if nodes % 400 == 0 then task.wait() end
			cb(c)
			rec(c, depth + 1)
		end
	end
	rec(root, 0)
	return nodes
end

local STAT_CAND = {
	Stamina = { "Stamina", "Energy" },
	Oxygen  = { "Oxygen", "Air" },
	Water   = { "Water", "Thirst", "Hydration" },
	Food    = { "Food", "Hunger", "Satiation" },
}
local function statOf(kind)
	local m = myModel()
	if not m then return nil end
	for _, n in ipairs(STAT_CAND[kind] or {}) do
		local v = m:GetAttribute(n)
		if type(v) == "number" then return v end
	end
	return nil
end

local friendCache = {}
local function isFriend(name)
	local c = friendCache[name]
	if c ~= nil then return c end
	local p = Players:FindFirstChild(name)
	local r = false
	if p then
		local ok, res = pcall(function() return LP:IsFriendsWith(p.UserId) end)
		r = (ok and res) and true or false
	end
	friendCache[name] = r
	return r
end

local function readScriptSource(name)
	local ps = LP:FindFirstChild("PlayerScripts")
	if not ps then return nil end
	local found
	treeWalk(ps, 900, 9, function(c)
		if not found and c.Name == name and (c:IsA("LocalScript") or c:IsA("ModuleScript") or c:IsA("Script")) then
			found = c
		end
	end)
	if found then
		local ok, src = pcall(function() return found.Source end)
		if ok and src then return src end
	end
	return nil
end

---------------- GUI roots ----------------
local container
do
	local ok, res = false, nil
	if typeof(gethui) == "function" then ok, res = pcall(gethui) end
	if not ok or not res then ok, res = pcall(function() return game:GetService("CoreGui") end) end
	container = (ok and res) or nil
end
local function mountTo(inst)
	local ok = false
	if container then ok = pcall(function() inst.Parent = container end) end
	if not ok then inst.Parent = LP:WaitForChild("PlayerGui") end
end

local gui = Instance.new("ScreenGui")
gui.Name = "DinoLifeHub3"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 10000
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
mountTo(gui)

local espFolder = Instance.new("Folder")
espFolder.Name = "DinoLifeESP3"
mountTo(espFolder)

local overlay = Instance.new("Frame")
overlay.Size = UDim2.new(1, 0, 1, 0)
overlay.BackgroundTransparency = 1
overlay.BorderSizePixel = 0
overlay.ZIndex = 1
overlay.Parent = gui

---------------- living animals ----------------
local liveCache = { t = -100, list = {} }
local FOLDER_WORDS = { "animal", "dino", "npc", "mob", "creature", "prey", "enemy", "beast" }

local function livingScan()
	if os.clock() - liveCache.t < 0.4 then return liveCache.list end
	local out, seen = {}, {}
	local me = myModel()
	treeWalk(workspace, 6000, 4, function(c)
		if c:IsA("Model") and not seen[c] and c ~= me and c.Name ~= LP.Name then
			seen[c] = true
			local hum = c:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 and hum:GetAttribute("IsDead") ~= true then
				local isPlayer = Players:FindFirstChild(c.Name) ~= nil
				local hasAttr = (c:GetAttribute("AnimalName") ~= nil
					or c:GetAttribute("AnimalType") ~= nil
					or c:GetAttribute("AnimalClass") ~= nil
					or c:GetAttribute("Species") ~= nil)
				local folderOk = false
				local anc, hops = c.Parent, 0
				while anc and not anc:IsA("Workspace") and hops < 3 do
					local pn = anc.Name:lower()
					for _, w in ipairs(FOLDER_WORDS) do
						if pn:find(w, 1, true) then folderOk = true break end
					end
					if folderOk then break end
					anc = anc.Parent
					hops = hops + 1
				end
				if isPlayer or hasAttr or folderOk then
					local r = rootOf(c)
					if r then out[#out + 1] = { model = c, hum = hum, root = r, name = c.Name, isPlayer = isPlayer } end
				end
			end
		end
	end)
	liveCache = { t = os.clock(), list = out }
	return out
end

---------------- remotes ----------------
local remoteCache = {}
local function findRemote(name)
	local r = remoteCache[name]
	if r and r.Parent then return r end
	for _, d in ipairs(RepStorage:GetDescendants()) do
		if d.Name == name and (d:IsA("RemoteEvent") or d:IsA("RemoteFunction")) then
			remoteCache[name] = d
			return d
		end
	end
	return nil
end

---------------- game UI (buttons + prompts) ----------------
local function visibleChain(obj)
	local c = obj
	while c and not c:IsA("LayerCollector") do
		if c:IsA("GuiObject") and not c.Visible then return false end
		c = c.Parent
	end
	if c and c:IsA("ScreenGui") and not c.Enabled then return false end
	return true
end

local function listButtons()
	local out = {}
	for _, root in ipairs({ LP:FindFirstChild("PlayerGui"), game:GetService("CoreGui") }) do
		if root then
			treeWalk(root, 1500, 8, function(d)
				if d:IsA("GuiButton") and not d:IsDescendantOf(gui) then
					local sg = d:FindFirstAncestorOfClass("ScreenGui")
					if sg and sg ~= gui and visibleChain(d) and d.AbsoluteSize.X > 4 and d.AbsoluteSize.Y > 4 then
						local txt = ""
						if d:IsA("TextButton") then txt = d.Text end
						if txt == "" then
							local tl = d:FindFirstChildWhichIsA("TextLabel", true)
							if tl then txt = tl.Text end
						end
						local par, gp = d.Parent, d.Parent and d.Parent.Parent
						out[#out + 1] = {
							btn = d, name = d.Name, text = txt,
							hay = ((sg and sg.Name or "") .. " " .. d.Name .. " " .. txt .. " "
								.. (par and par.Name or "") .. " " .. (gp and gp.Name or "")):lower(),
						}
					end
				end
			end)
		end
	end
	return out
end

local function tapButton(btn, hold)
	hold = hold or 0.15
	local ok = false
	if VIM then
		local pos = btn.AbsolutePosition + btn.AbsoluteSize / 2
		local y = pos.Y
		local sg = btn:FindFirstAncestorOfClass("ScreenGui")
		if sg and sg.IgnoreGuiInset == false then y = y + GuiService:GetGuiInset().Y end
		pcall(function() VIM:SendMouseButtonEvent(pos.X, y, 0, true, game, 0) end)
		task.wait(hold)
		pcall(function() VIM:SendMouseButtonEvent(pos.X, y, 0, false, game, 0) end)
		return true
	end
	if typeof(firesignal) == "function" then
		pcall(firesignal, btn.MouseButton1Down)
		task.wait(hold)
		ok = pcall(firesignal, btn.MouseButton1Up) or ok
		ok = pcall(firesignal, btn.MouseButton1Click) or ok
		ok = pcall(firesignal, btn.Activated) or ok
	end
	if not ok and typeof(getconnections) == "function" then
		for _, sn in ipairs({ "MouseButton1Down", "MouseButton1Click", "Activated" }) do
			local okc, cons = pcall(getconnections, btn[sn])
			if okc and type(cons) == "table" then
				for _, cc in ipairs(cons) do
					if pcall(function() cc:Fire() end) then ok = true end
				end
			end
		end
	end
	return ok
end

local KIND_PAT = {
	eat   = { "eat", "food", "meat", "graze", "vegetation", "grass", "plant", "devour", "feed", "grab" },
	drink = { "drink", "water", "thirst", "hydrate" },
	rest  = { "rest", "sleep", "lay", "nap", "sit" },
}
local function promptMatching(kind, rootPos)
	local best, bestD
	local words = KIND_PAT[kind]
	treeWalk(workspace, 9000, 8, function(c)
		if c:IsA("ProximityPrompt") and c.Enabled and not c:IsDescendantOf(espFolder) then
			local par = c.Parent
			local hay = (c.ActionText .. " " .. c.ObjectText .. " " .. (par and par.Name or "")):lower()
			for _, w in ipairs(words) do
				if hay:find(w, 1, true) then
					local p = par and posOf(par)
					if p and rootPos then
						local d = (p - rootPos).Magnitude
						if d <= c.MaxActivationDistance + 4 and (not bestD or d < bestD) then
							best, bestD = c, d
						end
					end
					break
				end
			end
		end
	end)
	return best
end

---------------- kill aura (real confirmed combo) ----------------
local KA = { bone = "Capsule_Wrist L", boneHooked = false, lastMsg = "", lastMsgT = -100 }
local function kaStatus(msg)
	if os.clock() - KA.lastMsgT > 2.5 or KA.lastMsg ~= msg then
		KA.lastMsg, KA.lastMsgT = msg, os.clock()
		Status.set(msg)
	end
end

pcall(function()
	local src = readScriptSource("MobileActionsMount")
	if src then
		local b = src:match('["\'](Capsule[^"\']*)["\']')
		if b then KA.bone = b end
	end
end)

local function watchBone()
	if KA.boneHooked then return end
	local r = findRemote(REM_ATTACK_SPECIAL)
	if not r or not r.Parent then return end
	pcall(function()
		local old = r.FireServer
		r.FireServer = function(self, hum, bone, ...)
			if type(bone) == "string" and #bone < 60 then KA.bone = bone end
			return old(self, hum, bone, ...)
		end
		KA.boneHooked = true
	end)
end

local function faceTarget(pos)
	local m = myModel()
	local root = rootOf(m)
	if not root then return end
	local look = Vector3.new(pos.X, root.Position.Y, pos.Z)
	if (look - root.Position).Magnitude < 0.5 then return end
	root.CFrame = CFrame.lookAt(root.Position, look)
end

local function nearestKA(root, range)
	local best, bestD
	for _, e in ipairs(livingScan()) do
		local ok = e.isPlayer or not Cfg.KAPlayersOnly
		if ok and not (Cfg.KAFriends and e.isPlayer and isFriend(e.name)) then
			local d = (e.root.Position - root.Position).Magnitude
			if d <= range and (not bestD or d < bestD) then best, bestD = e, d end
		end
	end
	return best, bestD
end

local function attackSound(kind)
	if not Cfg.KASound then return end
	local m = myModel()
	if not m then return end
	local head = m:FindFirstChild("Head") or rootOf(m)
	if not head then return end
	local rem = findRemote(REM_EFFECTS)
	if not (rem and rem.Parent) then return end
	local info = {
		AnimalAge = m:GetAttribute("AnimalAge") or "Adult",
		AnimalName = m:GetAttribute("AnimalName") or "Dino",
		AnimalType = m:GetAttribute("AnimalType") or "LandDinos",
		PartRef = head,
	}
	local pos = nil
	if head:IsA("BasePart") then pos = head.Position end
	if not pos then local r0 = rootOf(m) if r0 then pos = r0.Position end end
	if pos then pcall(rem.FireServer, rem, kind, pos, info) end
end

local function killAuraTick()
	local root = rootOf(myModel())
	if not root then kaStatus("KA: no character") return end
	local best, bestD = nearestKA(root, math.min(Cfg.KARange, 40))
	if not best then kaStatus("KA: nobody in range " .. math.min(Cfg.KARange, 40)) return end
	if Cfg.KAFace then pcall(faceTarget, best.root.Position) end
	local main = findRemote(REM_ATTACK_MAIN)
	if not main or not main.Parent then
		kaStatus("KA: AttackHandlerRemoteEvent missing")
		return
	end
	local fired = 0
	attackSound("AttackSound")
	if pcall(main.FireServer, main, best.hum) then fired = fired + 1 end
	if Cfg.KASpecial then
		attackSound("SpecialAttackSound")
		local sp = findRemote(REM_ATTACK_SPECIAL)
		if sp and sp.Parent then
			if pcall(sp.FireServer, sp, best.hum, KA.bone) then fired = fired + 1 end
		end
	end
	kaStatus("KA: " .. best.name .. " (" .. math.floor(bestD) .. "m) fired=" .. fired
		.. (Cfg.KASpecial and (" bone=" .. KA.bone) or ""))
end

---------------- anti grab ----------------
local GRAB = { lastVim = 0, lastMsg = 0, presses = 0 }
local function antiGrabTick()
	local found = false
	for _, e in ipairs(listButtons()) do
		local hit = false
		for _, w in ipairs(GRAB_WORDS) do
			if e.hay:find(w, 1, true) then hit = true break end
		end
		if hit then
			found = true
			if typeof(firesignal) == "function" then
				pcall(firesignal, e.btn.MouseButton1Click)
				pcall(firesignal, e.btn.Activated)
			end
			if typeof(getconnections) == "function" then
				for _, sn in ipairs({ "MouseButton1Click", "Activated" }) do
					local okc, cons = pcall(getconnections, e.btn[sn])
					if okc and type(cons) == "table" then
						for _, cc in ipairs(cons) do pcall(function() cc:Fire() end) end
					end
				end
			end
			if VIM and os.clock() - GRAB.lastVim > 0.25 then
				local pos = e.btn.AbsolutePosition + e.btn.AbsoluteSize / 2
				pcall(function() VIM:SendMouseButtonEvent(pos.X, pos.Y, 0, true, game, 0) end)
				task.wait(0.03)
				pcall(function() VIM:SendMouseButtonEvent(pos.X, pos.Y, 0, false, game, 0) end)
				GRAB.lastVim = os.clock()
			end
			GRAB.presses = GRAB.presses + 1
		end
	end
	if found and os.clock() - GRAB.lastMsg > 1.5 then
		GRAB.lastMsg = os.clock()
		Status.set("AntiGrab: escaping! (presses: " .. GRAB.presses .. ")")
	end
end

---------------- infinite stats ----------------
local Inf = { max = {}, model = nil, lastLog = 0, lastSave = 0, char = "StarterCharacter1", charHooked = false }

pcall(function()
	local src = readScriptSource("StatsSetupAndSavingHandler")
	if src then
		local n = src:match('SaveCharacterStatsRemoteEvent:FireServer%(%s*["\']([^"\']+)["\']')
		if n then Inf.char = n end
	end
end)

local function watchChar()
	if Inf.charHooked then return end
	local r = findRemote(REM_SAVE_STATS)
	if not r or not r.Parent then return end
	pcall(function()
		local old = r.FireServer
		r.FireServer = function(self, name, ...)
			if type(name) == "string" and #name < 40 then Inf.char = name end
			return old(self, name, ...)
		end
		Inf.charHooked = true
	end)
end

local function saveStat(name)
	local r = findRemote(REM_SAVE_STATS)
	if not (r and r.Parent) then return false end
	return pcall(r.FireServer, r, Inf.char, name, 100)
end

local function infStatsTick()
	local m = myModel()
	if not m then return end
	if Inf.model ~= m then Inf.model, Inf.max = m, {} end
	local targets = {}
	if Cfg.InfStamina then targets[#targets + 1] = "Stamina" end
	if Cfg.InfOxygen then targets[#targets + 1] = "Oxygen" end
	if Cfg.InfFood then targets[#targets + 1] = "Food" end
	if Cfg.InfWater then targets[#targets + 1] = "Water" end
	if #targets == 0 then return end
	local any = false
	for _, n in ipairs(targets) do
		local v = m:GetAttribute(n)
		if type(v) == "number" then
			any = true
			local mx = Inf.max[n] or 0
			if v > mx then mx = v Inf.max[n] = mx end
			if math.abs(v - mx) > 0.01 then
				pcall(function() m:SetAttribute(n, mx) end)
			end
		end
	end
	if Cfg.InfServerSave and #targets > 0 and os.clock() - Inf.lastSave > 15 then
		Inf.lastSave = os.clock()
		for _, n in ipairs(targets) do
			if saveStat(n) then any = true end
		end
	end
	if any and os.clock() - Inf.lastLog > 4 then
		Inf.lastLog = os.clock()
		Status.set("Inf stats: at max (char=" .. Inf.char .. (Cfg.InfServerSave and ", saving" or "") .. ")")
	end
end

---------------- fly + travel ----------------
local Move = { bv = nil, up = false, down = false, travel = nil }
local Zones = { list = {}, idx = 1 }

local function capped(v)
	if Cfg.CapLegit then return math.min(v, LEGIT_SPEED) end
	return math.min(v, 60)
end

local function flyStop()
	if Move.bv then Move.bv:Destroy() Move.bv = nil end
end

local function refreshZones()
	Zones.list = {}
	local z = workspace:FindFirstChild("MapZones")
	if z then
		for _, c in ipairs(z:GetChildren()) do
			local p = posOf(c)
			if p then Zones.list[#Zones.list + 1] = { name = c.Name, pos = p } end
		end
		table.sort(Zones.list, function(a, b) return a.name < b.name end)
	end
	if Zones.idx > #Zones.list then Zones.idx = 1 end
end

local function travelStart()
	refreshZones()
	local z = Zones.list[Zones.idx]
	if not z then Status.set("Travel: no zones found") return end
	local root = rootOf(myModel())
	if not root then Status.set("Travel: no character") return end
	Move.travel = { pos = z.pos, phase = "up", cruise = math.max(root.Position.Y, z.pos.Y) + 60, t = 0 }
	Status.set("Travel -> " .. z.name)
end

track(RS.Heartbeat:Connect(function(dt)
	if Cfg.Fly then
		local m = myModel()
		local root = rootOf(m)
		if root then
			if not Move.bv or Move.bv.Parent ~= root then
				flyStop()
				local bv = Instance.new("BodyVelocity")
				bv.MaxForce = Vector3.new(1e5, 1e5, 1e5)
				bv.Velocity = Vector3.zero
				bv.Parent = root
				Move.bv = bv
			end
			local hum = m and m:FindFirstChildOfClass("Humanoid")
			local dir = hum and hum.MoveDirection or Vector3.zero
			local sp = capped(Cfg.FlySpeed)
			local v = Vector3.zero
			if dir.Magnitude > 0.05 then v = dir.Unit * sp end
			if Move.up then v = v + Vector3.new(0, sp, 0) end
			if Move.down then v = v - Vector3.new(0, sp, 0) end
			Move.bv.Velocity = v
		end
	elseif Move.bv then
		flyStop()
	end

	local tv = Move.travel
	if tv then
		local root = rootOf(myModel())
		if not root then Move.travel = nil return end
		tv.t = tv.t + dt
		if tv.t > 180 then Move.travel = nil Status.set("Travel: timeout") return end
		local p = root.Position
		local goal
		if tv.phase == "up" then
			goal = Vector3.new(p.X, tv.cruise, p.Z)
			if math.abs(goal.Y - p.Y) < 1 then tv.phase = "move" end
		elseif tv.phase == "move" then
			goal = Vector3.new(tv.pos.X, tv.cruise, tv.pos.Z)
			local flat = Vector3.new(goal.X - p.X, 0, goal.Z - p.Z)
			if flat.Magnitude < 2 then tv.phase = "down" end
		else
			local rp = RaycastParams.new()
			rp.FilterType = Enum.RaycastFilterType.Exclude
			rp.FilterDescendantsInstances = { myModel() }
			local hit = workspace:Raycast(p, Vector3.new(0, -7, 0), rp)
			if hit then Move.travel = nil Status.set("Travel: arrived") return end
			goal = Vector3.new(p.X, p.Y - 100, p.Z)
		end
		local delta = goal - p
		local dist = delta.Magnitude
		if dist > 0.01 then
			local step = capped(Cfg.TravelSpeed) * dt
			root.CFrame = root.CFrame + delta.Unit * math.min(step, dist)
			root.AssemblyLinearVelocity = Vector3.zero
		end
	end
end))

local flyPad = Instance.new("Frame")
flyPad.Size = UDim2.fromOffset(70, 116)
flyPad.Position = UDim2.new(1, -92, 0.5, -20)
flyPad.BackgroundTransparency = 1
flyPad.Visible = false
flyPad.Parent = gui
do
	local function hold(text, y, key)
		local b = Instance.new("TextButton")
		b.Size = UDim2.fromOffset(70, 54)
		b.Position = UDim2.new(0, 0, 0, y)
		b.BackgroundColor3 = Color3.fromRGB(46, 90, 150)
		b.BackgroundTransparency = 0.25
		b.BorderSizePixel = 0
		b.Text = text
		b.TextColor3 = Color3.new(1, 1, 1)
		b.Font = Enum.Font.GothamBold
		b.TextSize = 14
		b.Parent = flyPad
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 10)
		c.Parent = b
		b.InputBegan:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
				Move[key] = true
			end
		end)
		b.InputEnded:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
				Move[key] = false
			end
		end)
	end
	hold("UP", 0, "up")
	hold("DOWN", 62, "down")
end

---------------- survival (real flows from the spy report) ----------------
local Surv = { busy = false, cool = {} }
local function cooled(kind) return os.clock() >= (Surv.cool[kind] or 0) end

local function setSubstate(s)
	local r = findRemote(REM_SUBSTATE)
	if r and r.Parent and r:IsA("RemoteFunction") then
		return pcall(function() r:InvokeServer(s) end)
	end
	return false
end
local function stopSubstate() setSubstate(nil) end

local function carcassModelNearby(root)
	local f = workspace:FindFirstChild("CarcassesStorageModel")
	if not f then return nil end
	local best, bestD
	for _, m in ipairs(f:GetChildren()) do
		if m:IsA("Model") then
			local p = posOf(m)
			if p then
				local d = (p - root.Position).Magnitude
				if d <= 12 and (not bestD or d < bestD) then best, bestD = m, d end
			end
		end
	end
	return best
end

local function carryToggle(model)
	local r = findRemote(REM_CARRY)
	if not (r and r.Parent and model) then return false end
	return pcall(r.FireServer, r, model)
end

local function eatTick(root)
	local f0 = statOf("Food")
	if f0 == nil or f0 >= Cfg.StopFood then return end
	local carcass = carcassModelNearby(root)
	if carcass and carryToggle(carcass) then
		Status.set("Auto Eat: carrying carcass...")
		local t0 = os.clock()
		while alive and Cfg.AutoEat and os.clock() - t0 < 14 do
			task.wait(0.7)
			local f = statOf("Food")
			if not f then break end
			if f >= Cfg.StopFood then break end
		end
		carryToggle(carcass)
		return
	end
	local prompt = promptMatching("eat", root.Position)
	if prompt and typeof(fireproximityprompt) == "function" then
		Status.set("Auto Eat: using prompt...")
		local t0 = os.clock()
		while alive and Cfg.AutoEat and os.clock() - t0 < 12 do
			pcall(fireproximityprompt, prompt)
			task.wait(1)
			local f = statOf("Food")
			if not f or f >= Cfg.StopFood then break end
		end
		return
	end
	for _, rn in ipairs(EAT_REMOTES) do
		local r = findRemote(rn)
		if r and r.Parent then
			local tries = { myModel() }
			if carcass then tries = { carcass, myModel() } end
			for _, a in ipairs(tries) do
				local ok = pcall(r.FireServer, r, a)
				if ok then Status.set("Auto Eat: remote " .. rn) task.wait(3) return end
			end
		end
	end
	Status.set("Auto Eat: nothing near (stand next to food)")
end

local function drinkTick(root)
	local w0 = statOf("Water")
	if w0 == nil or w0 >= Cfg.StopWater then return end
	local prompt = promptMatching("drink", root.Position)
	if prompt and typeof(fireproximityprompt) == "function" then
		Status.set("Auto Water: using prompt...")
		local t0 = os.clock()
		while alive and Cfg.AutoWater and os.clock() - t0 < 12 do
			pcall(fireproximityprompt, prompt)
			task.wait(1)
			local w = statOf("Water")
			if not w or w >= Cfg.StopWater then break end
		end
		return
	end
	if setSubstate(DRINK_SUB) then
		Status.set("Auto Water: Drinking...")
		local t0 = os.clock()
		while alive and Cfg.AutoWater and os.clock() - t0 < 15 do
			task.wait(0.7)
			local w = statOf("Water")
			if not w or w >= Cfg.StopWater then break end
		end
		stopSubstate()
	else
		Status.set("Auto Water: no water near?")
	end
end

local function restTick(root)
	local s0 = statOf("Stamina")
	if s0 == nil or s0 >= Cfg.StopRest then return end
	local prompt = promptMatching("rest", root.Position)
	if prompt and typeof(fireproximityprompt) == "function" then
		Status.set("Auto Rest: using prompt...")
		local t0 = os.clock()
		while alive and Cfg.AutoRest and os.clock() - t0 < 15 do
			pcall(fireproximityprompt, prompt)
			task.wait(1)
			local s = statOf("Stamina")
			if not s or s >= Cfg.StopRest then break end
		end
		return
	end
	for _, sub in ipairs(REST_SUBS) do
		if not (alive and Cfg.AutoRest) then return end
		if setSubstate(sub) then
			Status.set("Auto Rest: trying '" .. sub .. "'")
			local t0, v0, rising = os.clock(), statOf("Stamina") or 0, false
			while alive and Cfg.AutoRest and os.clock() - t0 < 12 do
				task.wait(0.7)
				local s = statOf("Stamina")
				if not s then break end
				if s >= Cfg.StopRest then break end
				if s > v0 + 0.3 then rising = true end
				if rising then
					while alive and Cfg.AutoRest and os.clock() - t0 < 40 do
						task.wait(0.7)
						local s2 = statOf("Stamina")
						if not s2 or s2 >= Cfg.StopRest then break end
					end
					break
				end
			end
			stopSubstate()
			Status.set("Auto Rest: '" .. sub .. "' " .. (rising and "works" or "no effect"))
			if rising then return end
		end
	end
	Status.set("Auto Rest: no rest spot near?")
end

local function survTick()
	if Surv.busy then return end
	Surv.busy = true
	task.spawn(function()
		pcall(function()
			local root = rootOf(myModel())
			if not root then return end
			local below = Cfg.EatDrinkBelow
			local water = statOf("Water")
			local food = statOf("Food")
			local stam = statOf("Stamina")
			if Cfg.AutoWater and water and water < below and cooled("Water") then
				Surv.cool.Water = os.clock() + 20
				drinkTick(root)
			elseif Cfg.AutoEat and food and food < below and cooled("Food") then
				Surv.cool.Food = os.clock() + 20
				eatTick(root)
			elseif Cfg.AutoRest and stam and stam < Cfg.RestBelow and cooled("Stamina") then
				Surv.cool.Stamina = os.clock() + 20
				restTick(root)
			end
		end)
		Surv.busy = false
	end)
end

---------------- quests / claim ----------------
local CLAIM_GUIS = { "QuestsScreenGui", "DailyLoginRewardsScreenGui", "QuestsGui", "DailyRewardsScreenGui" }
local claiming = false
local function claimAll()
	if claiming then return 0 end
	claiming = true
	local pressed = 0
	pcall(function()
		local pg = LP:FindFirstChild("PlayerGui")
		if not pg then return end
		for _, sg in ipairs(pg:GetChildren()) do
			if sg:IsA("ScreenGui") then
				local wanted = false
				for _, n in ipairs(CLAIM_GUIS) do
					if sg.Name == n then wanted = true break end
				end
				local hasClaim = false
				treeWalk(sg, 600, 8, function(d)
					if d.Name == "ClaimButton" and d:IsA("GuiButton") then hasClaim = true end
				end)
				if wanted or hasClaim then
					local was = sg.Enabled
					sg.Enabled = true
					task.wait(0.2)
					treeWalk(sg, 600, 8, function(d)
						if d.Name == "ClaimButton" and d:IsA("GuiButton") and visibleChain(d) then
							if tapButton(d, 0.1) then pressed = pressed + 1 end
							task.wait(0.3)
						end
					end)
					sg.Enabled = was
				end
			end
		end
	end)
	claiming = false
	return pressed
end

---------------- auto pickup ----------------
local grabbed = {}
local function pickupTick()
	if typeof(fireproximityprompt) ~= "function" then return end
	local root = rootOf(myModel())
	if not root then return end
	local folders = {}
	if Cfg.PickMeat then
		folders[#folders + 1] = "PickupableItemsFolder"
		folders[#folders + 1] = "CarcassesStorageModel"
	end
	if Cfg.PickEggs then folders[#folders + 1] = "PlayerEggNestsFolder" end
	local best, bestD
	for _, fname in ipairs(folders) do
		local f = workspace:FindFirstChild(fname)
		if f then
			treeWalk(f, 2500, 10, function(d)
				if d:IsA("ProximityPrompt") and d.Enabled then
					local p = posOf(d.Parent)
					if p then
						local dist = (p - root.Position).Magnitude
						local lim = math.min(Cfg.PickupRange, d.MaxActivationDistance)
						local last = grabbed[d]
						if dist <= lim and (not last or os.clock() - last > 4) and (not bestD or dist < bestD) then
							best, bestD = d, dist
						end
					end
				end
			end)
		end
	end
	if best then
		grabbed[best] = os.clock()
		pcall(fireproximityprompt, best)
	end
end

---------------- visuals ----------------
local orig = {}
local function applyVisuals()
	if Cfg.Fullbright then
		if not orig.fb then
			orig.fb = { Lighting.Brightness, Lighting.ClockTime, Lighting.Ambient, Lighting.OutdoorAmbient, Lighting.GlobalShadows }
		end
		Lighting.Brightness = 2
		Lighting.ClockTime = 14
		Lighting.Ambient = Color3.fromRGB(170, 170, 170)
		Lighting.OutdoorAmbient = Color3.fromRGB(170, 170, 170)
		Lighting.GlobalShadows = false
	elseif orig.fb then
		local o = orig.fb
		Lighting.Brightness, Lighting.ClockTime, Lighting.Ambient, Lighting.OutdoorAmbient, Lighting.GlobalShadows =
			o[1], o[2], o[3], o[4], o[5]
		orig.fb = nil
	end

	local atm = Lighting:FindFirstChildOfClass("Atmosphere")
	if Cfg.NoFog then
		if not orig.fog then
			orig.fog = { Lighting.FogEnd, Lighting.FogStart, atm and atm.Density or 0, atm and atm.Haze or 0 }
		end
		Lighting.FogEnd = 1e6
		Lighting.FogStart = 1e6
		if atm then atm.Density = 0 atm.Haze = 0 end
	elseif orig.fog then
		local o = orig.fog
		Lighting.FogEnd, Lighting.FogStart = o[1], o[2]
		if atm then atm.Density = o[3] atm.Haze = o[4] end
		orig.fog = nil
	end

	if Cfg.FarZoom then
		if not orig.zoom then orig.zoom = LP.CameraMaxZoomDistance end
		LP.CameraMaxZoomDistance = 400
	elseif orig.zoom then
		LP.CameraMaxZoomDistance = orig.zoom
		orig.zoom = nil
	end
end

track(RS.RenderStepped:Connect(function()
	if Cfg.CustomFOV then
		local cam = workspace.CurrentCamera
		if cam then cam.FieldOfView = Cfg.FOV end
	end
end))

track(LP.Idled:Connect(function()
	if Cfg.AntiAFK then
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new(0, 0))
		end)
	end
end))

---------------- ESP ----------------
local ESP = { objs = {}, tracked = {}, leaves = {}, leafT = -100 }
local function espClear(t)
	local o = ESP.objs[t]
	if o then
		if o.bb then o.bb:Destroy() end
		if o.hl then o.hl:Destroy() end
		ESP.objs[t] = nil
	end
end

local function espSet(target, adornee, text, color, size, chams)
	local o = ESP.objs[target]
	if not o then
		o = {}
		local bb = Instance.new("BillboardGui")
		bb.Name = "e"
		bb.AlwaysOnTop = true
		bb.Size = UDim2.fromOffset(200, 70)
		bb.StudsOffset = Vector3.new(0, 3, 0)
		bb.Parent = espFolder
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBold
		lbl.TextStrokeTransparency = 0.4
		lbl.Parent = bb
		o.bb, o.lbl = bb, lbl
		ESP.objs[target] = o
	end
	if o.bb.Adornee ~= adornee then o.bb.Adornee = adornee end
	if o.lbl.Text ~= text then o.lbl.Text = text end
	o.lbl.TextColor3 = color
	o.lbl.TextSize = size
	if chams then
		if not o.hl or not o.hl.Parent then
			if o.hl then o.hl:Destroy() end
			local h = Instance.new("Highlight")
			h.FillTransparency = 0.6
			h.OutlineTransparency = 0.15
			h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			local okp = pcall(function() h.Parent = target end)
			if not okp or not h.Parent then h.Adornee = target h.Parent = espFolder end
			o.hl = h
		end
		o.hl.FillColor = color
		o.hl.OutlineColor = color
	elseif o.hl then
		o.hl:Destroy()
		o.hl = nil
	end
end

local linePool = {}
local function getLineFrame(i)
	local f = linePool[i]
	if not f then
		f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.ZIndex = 2
		f.Visible = false
		f.Parent = overlay
		linePool[i] = f
	end
	return f
end

track(RS.RenderStepped:Connect(function()
	local n = 0
	if Cfg.ESP and Cfg.Tracers then
		local cam = workspace.CurrentCamera
		if cam then
			local vp = cam.ViewportSize
			local ox, oy = vp.X / 2, vp.Y
			for _, t in ipairs(ESP.tracked) do
				local r = t[1]
				if r.Parent then
					local p = cam:WorldToViewportPoint(r.Position)
					if p.Z > 0 then
						local dx, dy = p.X - ox, p.Y - oy
						local len = math.sqrt(dx * dx + dy * dy)
						if len > 4 then
							n = n + 1
							local f = getLineFrame(n)
							f.BackgroundColor3 = t[2]
							f.Position = UDim2.fromOffset((ox + p.X) / 2, (oy + p.Y) / 2)
							f.Size = UDim2.fromOffset(math.floor(len), 2)
							f.Rotation = math.deg(math.atan2(dy, dx))
							f.Visible = true
						end
					end
				end
			end
		end
	end
	for i = n + 1, #linePool do
		if linePool[i].Visible then linePool[i].Visible = false end
	end
end))

local LEAF_WORDS = { "leaf", "leaves", "bush", "berry", "fruit", "plant", "graze", "grass" }
local function dietColor(m)
	local d = "other"
	for _, v in pairs(m:GetAttributes()) do
		if type(v) == "string" then
			local s = v:lower()
			if s:find("carn", 1, true) then d = "carn" break end
			if s:find("herb", 1, true) then d = "herb" break end
			if s:find("omni", 1, true) then d = "omni" break end
		end
	end
	if d == "carn" then return Color3.fromRGB(Cfg.CarnCol[1], Cfg.CarnCol[2], Cfg.CarnCol[3]) end
	if d == "herb" then return Color3.fromRGB(Cfg.HerbCol[1], Cfg.HerbCol[2], Cfg.HerbCol[3]) end
	if d == "omni" then return Color3.fromRGB(Cfg.OmniCol[1], Cfg.OmniCol[2], Cfg.OmniCol[3]) end
	return Color3.fromRGB(235, 235, 245)
end

local function espTick()
	local want = {}
	local mm = myModel()
	local myRoot = mm and rootOf(mm)
	local origin = myRoot and myRoot.Position
	local tracked = {}

	if Cfg.ESP then
		for _, e in ipairs(livingScan()) do
			local m = e.model
			if m ~= mm then
				local d = origin and (e.root.Position - origin).Magnitude or 0
				if d <= Cfg.ESPDist then
					local parts = {}
					if Cfg.ShowName then parts[#parts + 1] = m.Name end
					if Cfg.ShowAnimal then
						local an = m:GetAttribute("AnimalName")
						if not an then an = m:GetAttribute("Species") end
						if an then parts[#parts + 1] = tostring(an) end
					end
					if Cfg.ShowHealth then
						parts[#parts + 1] = "HP " .. math.floor(e.hum.Health) .. "/" .. math.floor(e.hum.MaxHealth)
					end
					if Cfg.ShowDist then parts[#parts + 1] = math.floor(d) .. "m" end
					local c = dietColor(m)
					espSet(m, e.root, table.concat(parts, "\n"), c, Cfg.ESPTextSize, Cfg.Chams)
					want[m] = true
					tracked[#tracked + 1] = { e.root, c }
				end
			end
		end
	end
	ESP.tracked = tracked

	if Cfg.WorldESP then
		local function wList(folderName, filter, tag, color, limit)
			local f = workspace:FindFirstChild(folderName)
			if not f then return end
			local list = {}
			for _, it in ipairs(f:GetChildren()) do
				if (not filter) or it.Name:find(filter) then
					local p = posOf(it)
					if p then
						local d = origin and (p - origin).Magnitude or 0
						if d <= Cfg.WDist then list[#list + 1] = { it, d } end
					end
				end
			end
			table.sort(list, function(a, b) return a[2] < b[2] end)
			for i = 1, math.min(#list, limit) do
				local it = list[i][1]
				local adornee = rootOf(it)
				if adornee then
					espSet(it, adornee, tag .. "\n" .. math.floor(list[i][2]) .. "m", color, Cfg.WTextSize, false)
					want[it] = true
				end
			end
		end
		if Cfg.WMeat then
			wList("PickupableItemsFolder", "Meat", "Meat", Color3.fromRGB(255, 140, 140), 40)
			wList("CarcassesStorageModel", nil, "Carcass", Color3.fromRGB(220, 200, 120), 40)
		end
		if Cfg.WEggs then wList("PlayerEggNestsFolder", nil, "Nest/Egg", Color3.fromRGB(150, 200, 255), 40) end
		if Cfg.WZones then wList("MapZones", nil, "Zone", Color3.fromRGB(255, 255, 255), 40) end
		if Cfg.WLeaves then
			if os.clock() - ESP.leafT > 25 then
				ESP.leafT = os.clock()
				local found, seen, count = {}, {}, 0
				treeWalk(workspace, 20000, 10, function(c)
					if c:IsA("ProximityPrompt") then
						local par = c.Parent
						local hay = (c.ActionText .. " " .. c.ObjectText .. " " .. (par and par.Name or "")):lower()
						for _, w in ipairs(LEAF_WORDS) do
							if hay:find(w, 1, true) then
								local target = par
								if par and par:IsA("BasePart") and par.Parent and par.Parent:IsA("Model")
									and not par.Parent:FindFirstChildOfClass("Humanoid") then
									target = par.Parent
								end
								if not seen[target] and not target:FindFirstChildOfClass("Humanoid") then
									seen[target] = true
									found[#found + 1] = target
									count = count + 1
									if count >= 100 then return end
								end
								break
							end
						end
					end
				end)
				ESP.leaves = found
			end
			local list = {}
			for _, it in ipairs(ESP.leaves) do
				if it.Parent then
					local p = posOf(it)
					if p then
						local d = origin and (p - origin).Magnitude or 0
						if d <= Cfg.WDist then list[#list + 1] = { it, d } end
					end
				end
			end
			table.sort(list, function(a, b) return a[2] < b[2] end)
			for i = 1, math.min(#list, 30) do
				local it = list[i][1]
				local adornee = rootOf(it)
				if adornee then
					espSet(it, adornee, "Leaves\n" .. math.floor(list[i][2]) .. "m", Color3.fromRGB(120, 230, 120), Cfg.WTextSize, false)
					want[it] = true
				end
			end
		end
	end

	for t in pairs(ESP.objs) do
		if not want[t] or not t.Parent then espClear(t) end
	end
end

---------------- recorder (60s, auto copy) ----------------
local REC_SECS = 60
local recBtn = nil
local Rec = {
	on = false, deadline = 0, lines = {}, outMode = "none",
	hookedOut = {}, hookedIn = {}, attrLast = {}, seenUIs = {}, promptLast = {},
	lastUi = -100, lastPrompt = -100, lastDiscover = 0, lastShown = -1, ncHooked = false,
}

local function recFmt(v)
	if v == nil then return "nil" end
	local t = typeof(v)
	if t == "Instance" then return v.ClassName .. ":" .. tostring(v.Name) end
	if t == "Vector3" then return string.format("v3(%.0f,%.0f,%.0f)", v.X, v.Y, v.Z) end
	if t == "CFrame" then return "cframe" end
	if t == "EnumItem" then return tostring(v) end
	if t == "table" then
		local parts, n = {}, 0
		for k, vv in pairs(v) do
			n = n + 1
			if n > 5 then parts[#parts + 1] = "..." break end
			parts[#parts + 1] = tostring(k) .. "=" .. recFmt(vv)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	local s = tostring(v)
	if #s > 70 then s = s:sub(1, 66) .. "..." end
	return s
end

local function recJoin(args)
	local parts = {}
	for _, a in ipairs(args) do parts[#parts + 1] = recFmt(a) end
	return table.concat(parts, " , ")
end

local function recTS()
	local t = os.clock()
	return string.format("%02d:%02d.%02d", math.floor(t / 60) % 60, math.floor(t % 60), math.floor((t % 1) * 100))
end

function Rec.log(tag, text)
	if not Rec.on then return end
	Rec.lines[#Rec.lines + 1] = string.format("[%s] %-6s %s", recTS(), tag, text)
	if #Rec.lines > 400 then table.remove(Rec.lines, 1) end
end

local function recWrapOut(c)
	if Rec.hookedOut[c] then return end
	Rec.hookedOut[c] = true
	if c:IsA("RemoteEvent") then
		pcall(function()
			local old = c.FireServer
			local wrap = function(self, ...)
				Rec.log("OUT", "Ev:" .. tostring(c.Name) .. " <- " .. recJoin({ ... }))
				return old(self, ...)
			end
			if typeof(newcclosure) == "function" then wrap = newcclosure(wrap) end
			c.FireServer = wrap
			Rec.outMode = "instance"
		end)
	elseif c:IsA("RemoteFunction") then
		pcall(function()
			local old = c.InvokeServer
			local wrap = function(self, ...)
				Rec.log("OUT", "Fn:" .. tostring(c.Name) .. " <- " .. recJoin({ ... }))
				return old(self, ...)
			end
			if typeof(newcclosure) == "function" then wrap = newcclosure(wrap) end
			c.InvokeServer = wrap
			Rec.outMode = "instance"
		end)
	end
end

local function recHookIn(c)
	if c:IsA("RemoteEvent") and not Rec.hookedIn[c] then
		Rec.hookedIn[c] = true
		pcall(function()
			c.OnClientEvent:Connect(function(...)
				Rec.log("IN", "Ev:" .. tostring(c.Name) .. " -> " .. recJoin({ ... }))
			end)
		end)
	end
end

local function recDiscover()
	treeWalk(RepStorage, 20000, 12, function(c)
		if c:IsA("RemoteEvent") then
			recWrapOut(c)
			recHookIn(c)
		elseif c:IsA("RemoteFunction") then
			recWrapOut(c)
		end
	end)
	if Rec.outMode ~= "instance" and not Rec.ncHooked then
		pcall(function()
			if typeof(getrawmetatable) == "function" and typeof(getnamecallmethod) == "function"
				and typeof(hookmetamethod) == "function" then
				local mt = getrawmetatable(game)
				if mt and type(mt.__namecall) == "function" then
					local old = mt.__namecall
					hookmetamethod(game, "__namecall", function(self, ...)
						local m
						pcall(function() m = getnamecallmethod() end)
						if m == "FireServer" or m == "InvokeServer" then
							Rec.log("OUT", "NC " .. tostring(m) .. " " .. tostring(self.ClassName) .. ":"
								.. tostring(self.Name) .. " <- " .. recJoin({ ... }))
						end
						return old(self, ...)
					end)
					Rec.ncHooked = true
					Rec.outMode = "namecall"
				end
			end
		end)
	end
end

local function recAttrTick()
	local m = myModel()
	if not m then return end
	for name, v in pairs(m:GetAttributes()) do
		local interesting = name == "Stamina" or name == "Oxygen" or name == "Water" or name == "Food"
			or name == "MovementState" or name == "TargetSpeed" or name == "StaminaRanOut"
			or name == "GrowthPercentage" or name == "ShouldRun" or type(v) == "string"
		if interesting and name ~= "FacingDirection" then
			local last = Rec.attrLast[name]
			if last ~= nil and tostring(last) ~= tostring(v) then
				Rec.log("ATTR", tostring(name) .. " " .. tostring(last) .. " -> " .. tostring(v))
			end
			Rec.attrLast[name] = v
		end
	end
	local hum = m:FindFirstChildOfClass("Humanoid")
	if hum then
		local hp = math.floor(hum.Health)
		if Rec.attrLast.__hp and Rec.attrLast.__hp ~= hp then
			Rec.log("HP", Rec.attrLast.__hp .. " -> " .. hp)
		end
		Rec.attrLast.__hp = hp
	end
end

local function recUiTick()
	local pg = LP:FindFirstChild("PlayerGui")
	if not pg then return end
	for _, sg in ipairs(pg:GetChildren()) do
		if sg:IsA("ScreenGui") and sg.Enabled and not Rec.seenUIs[sg] then
			Rec.seenUIs[sg] = os.clock()
			Rec.log("UI+", "screen appeared: " .. sg.Name)
			local n = 0
			treeWalk(sg, 600, 8, function(d)
				if d:IsA("GuiButton") and n < 10 then
					n = n + 1
					Rec.log("UI", string.format("%s | %s text=%q (%dx%d @%d,%d)", sg.Name, d.Name,
						(d:IsA("TextButton") and d.Text or ""), d.AbsoluteSize.X, d.AbsoluteSize.Y,
						d.AbsolutePosition.X, d.AbsolutePosition.Y))
				end
			end)
		end
	end
	for _, e in ipairs(listButtons()) do
		for _, w in ipairs(GRAB_WORDS) do
			if e.hay:find(w, 1, true) then
				local key = e.name .. e.text
				local last = Rec.promptLast[key]
				if not last or os.clock() - last > 3 then
					Rec.promptLast[key] = os.clock()
					Rec.log("UI", "GRAB? @pos=" .. math.floor(e.btn.AbsolutePosition.X) .. ","
						.. math.floor(e.btn.AbsolutePosition.Y) .. " text=" .. string.format("%q", e.text)
						.. " name=" .. e.name)
				end
				break
			end
		end
	end
end

local function recPromptTick()
	local root = rootOf(myModel())
	if not root then return end
	treeWalk(workspace, 30000, 12, function(c)
		if c:IsA("ProximityPrompt") and c.Enabled then
			local par = c.Parent
			if par:IsA("BasePart") then
				local d = (par.Position - root.Position).Magnitude
				if d <= 40 then
					local key = par.Name .. c.ActionText
					if not Rec.promptLast[key] then
						Rec.promptLast[key] = true
						Rec.log("PROM", string.format("%s Action=%q Object=%q @%.0fm", par.Name, c.ActionText, c.ObjectText, d))
					end
				end
			end
		end
	end)
end

local function recFinish(manual)
	if not Rec.on then return end
	Rec.on = false
	local header = ("== DinoLife record (%ss) | %s =="):format(REC_SECS, manual and "stopped early" or "done")
	local text = header .. "\n" .. table.concat(Rec.lines, "\n")
	for i = 1, #text, 3000 do print(text:sub(i, i + 2999)) end
	local clip = (typeof(setclipboard) == "function") and setclipboard or toclipboard
	local copied = false
	if typeof(clip) == "function" then copied = pcall(clip, text) end
	if typeof(writefile) == "function" then pcall(writefile, "DinoLife_RecLog.txt", text) end
	if recBtn then recBtn.Text = "Record 60s (auto copy)" end
	Status.set("Record done: " .. #Rec.lines .. " events" .. (copied and " + COPIED" or " (console/file)") .. " - paste it to me")
end

local function recStart()
	if Rec.on then
		recFinish(true)
		return
	end
	Rec.on = true
	Rec.deadline = os.clock() + REC_SECS
	Rec.lines = {}
	Rec.attrLast = {}
	Rec.seenUIs = {}
	Rec.promptLast = {}
	Rec.lastShown = -1
	recDiscover()
	Rec.log("SPY", "recording started (" .. REC_SECS .. "s) | outMode=" .. Rec.outMode)
	if recBtn then recBtn.Text = "Recording... tap to stop" end
	Status.set("Recording " .. REC_SECS .. "s - attack, eat, drink, rest, get grabbed NOW")
end

---------------- UI library ----------------
local ONC = Color3.fromRGB(46, 150, 90)
local OFFC = Color3.fromRGB(70, 74, 98)
local BG = Color3.fromRGB(22, 22, 28)
local ROWC = Color3.fromRGB(32, 32, 42)
local TXT = Color3.fromRGB(235, 235, 245)
local ACC = Color3.fromRGB(0, 170, 150)

local function corner(p, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r or 6)
	c.Parent = p
	return c
end

local function isPress(i)
	return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end

local function makeDraggable(handle, target, onTap)
	local active, startPos, startUdim, moved
	handle.InputBegan:Connect(function(i)
		if isPress(i) then active, startPos, startUdim, moved = i, i.Position, target.Position, 0 end
	end)
	track(UIS.InputChanged:Connect(function(i)
		if not active then return end
		local same = (i == active) or (active.UserInputType == Enum.UserInputType.MouseButton1
			and i.UserInputType == Enum.UserInputType.MouseMovement)
		if same then
			local d = i.Position - startPos
			moved = math.max(moved, d.Magnitude)
			if moved > 8 then
				target.Position = UDim2.new(startUdim.X.Scale, startUdim.X.Offset + d.X, startUdim.Y.Scale, startUdim.Y.Offset + d.Y)
			end
		end
	end))
	track(UIS.InputEnded:Connect(function(i)
		if active and i == active then
			if moved <= 8 and onTap then onTap() end
			active = nil
		end
	end))
end

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(380, 360)
main.Position = UDim2.new(0, 40, 0, 40)
main.BackgroundColor3 = BG
main.BorderSizePixel = 0
main.Active = true
main.Visible = false
main.Parent = gui
corner(main, 10)

local uiScale = Instance.new("UIScale")
uiScale.Scale = Cfg.UIScale
uiScale.Parent = main

local header = Instance.new("TextLabel")
header.Size = UDim2.new(1, 0, 0, 28)
header.BackgroundColor3 = Color3.fromRGB(32, 32, 42)
header.BorderSizePixel = 0
header.Text = "  DinoLife Hub v" .. VERSION .. "  |  Dinosaur Life"
header.TextColor3 = TXT
header.Font = Enum.Font.GothamBold
header.TextSize = 12
header.TextXAlignment = Enum.TextXAlignment.Left
header.Parent = main
corner(header, 10)
makeDraggable(header, main, nil)

local hideBtn = Instance.new("TextButton")
hideBtn.Size = UDim2.fromOffset(26, 20)
hideBtn.Position = UDim2.new(1, -30, 0, 4)
hideBtn.BackgroundColor3 = Color3.fromRGB(150, 50, 50)
hideBtn.BorderSizePixel = 0
hideBtn.Text = "-"
hideBtn.TextColor3 = Color3.new(1, 1, 1)
hideBtn.Font = Enum.Font.GothamBold
hideBtn.TextSize = 14
hideBtn.Parent = header
corner(hideBtn, 5)
hideBtn.MouseButton1Click:Connect(function() main.Visible = false end)

local statusLbl = Instance.new("TextLabel")
statusLbl.Size = UDim2.new(1, -12, 0, 20)
statusLbl.Position = UDim2.new(0, 6, 1, -24)
statusLbl.BackgroundTransparency = 1
statusLbl.TextColor3 = Color3.fromRGB(160, 200, 255)
statusLbl.Font = Enum.Font.Code
statusLbl.TextSize = 10
statusLbl.TextXAlignment = Enum.TextXAlignment.Left
statusLbl.TextTruncate = Enum.TextTruncate.AtEnd
statusLbl.Text = "v" .. VERSION .. " ready - tap DL"
statusLbl.Parent = main
Status.fn = function(t) statusLbl.Text = tostring(t) end

local fab = Instance.new("TextButton")
fab.Size = UDim2.fromOffset(42, 42)
fab.Position = UDim2.new(0, 10, 0.5, -21)
fab.BackgroundColor3 = Color3.fromRGB(0, 130, 115)
fab.BorderSizePixel = 0
fab.Text = "DL"
fab.TextColor3 = Color3.new(1, 1, 1)
fab.Font = Enum.Font.GothamBold
fab.TextSize = 14
fab.Parent = gui
corner(fab, 21)
makeDraggable(fab, fab, function() main.Visible = not main.Visible end)

track(UIS.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Keyboard and not UIS:GetFocusedTextBox() then
		if input.KeyCode == Enum.KeyCode.RightShift then main.Visible = not main.Visible end
	end
end))

local pages, tabBtns = {}, {}
local TABS = { "Main", "Combat", "Visuals", "Settings" }

local function mkPage(name)
	local sf = Instance.new("ScrollingFrame")
	sf.Size = UDim2.new(1, -12, 1, -94)
	sf.Position = UDim2.new(0, 6, 0, 62)
	sf.BackgroundTransparency = 1
	sf.BorderSizePixel = 0
	sf.ScrollBarThickness = 3
	sf.ScrollBarImageColor3 = ACC
	sf.CanvasSize = UDim2.new(0, 0, 0, 0)
	sf.AutomaticCanvasSize = Enum.AutomaticSize.Y
	sf.Visible = false
	sf.Parent = main
	local l = Instance.new("UIListLayout")
	l.Padding = UDim.new(0, 5)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Parent = sf
	pages[name] = sf
	return sf
end

local function showTab(name)
	for n, p in pairs(pages) do p.Visible = (n == name) end
	for n, b in pairs(tabBtns) do b.BackgroundColor3 = (n == name) and ONC or OFFC end
end

for i, n in ipairs(TABS) do
	mkPage(n)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(0.25, -6, 0, 26)
	b.Position = UDim2.new((i - 1) * 0.25, 6, 0, 32)
	b.BackgroundColor3 = OFFC
	b.BorderSizePixel = 0
	b.Text = n
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 11
	b.Parent = main
	corner(b, 6)
	b.MouseButton1Click:Connect(function() showTab(n) end)
	tabBtns[n] = b
end

local CG = nil
local function group(title)
	local f = Instance.new("Frame")
	f.Size = UDim2.new(1, 0, 0, 0)
	f.AutomaticSize = Enum.AutomaticSize.Y
	f.BackgroundColor3 = Color3.fromRGB(28, 28, 36)
	f.BorderSizePixel = 0
	f.Parent = CG
	corner(f, 6)
	local tl = Instance.new("TextLabel")
	tl.Size = UDim2.new(1, -10, 0, 15)
	tl.Position = UDim2.new(0, 5, 0, 3)
	tl.BackgroundTransparency = 1
	tl.Text = title
	tl.TextColor3 = ACC
	tl.Font = Enum.Font.GothamBold
	tl.TextSize = 11
	tl.TextXAlignment = Enum.TextXAlignment.Left
	tl.Parent = f
	local l = Instance.new("UIListLayout")
	l.Padding = UDim.new(0, 3)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Parent = f
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 20)
	pad.PaddingBottom = UDim.new(0, 5)
	pad.PaddingLeft = UDim.new(0, 5)
	pad.PaddingRight = UDim.new(0, 5)
	pad.Parent = f
	CG = f
	return f
end

local function rowH(h)
	local r = Instance.new("Frame")
	r.Size = UDim2.new(1, 0, 0, h or 30)
	r.BackgroundColor3 = ROWC
	r.BorderSizePixel = 0
	r.Parent = CG
	corner(r, 5)
	return r
end

local function toggle(key, text, cb)
	local r = rowH(30)
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(1, -68, 1, 0)
	l.Position = UDim2.new(0, 8, 0, 0)
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextColor3 = TXT
	l.Font = Enum.Font.Gotham
	l.TextSize = 12
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Parent = r
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(56, 22)
	b.Position = UDim2.new(1, -62, 0.5, -11)
	b.BorderSizePixel = 0
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 11
	b.Parent = r
	corner(b, 5)
	local function paint()
		b.Text = Cfg[key] and "ON" or "OFF"
		b.BackgroundColor3 = Cfg[key] and ONC or OFFC
	end
	b.MouseButton1Click:Connect(function()
		Cfg[key] = not Cfg[key]
		paint()
		if cb then pcall(cb, Cfg[key]) end
	end)
	setters[key] = function(v)
		Cfg[key] = v and true or false
		paint()
		if cb then pcall(cb, Cfg[key]) end
	end
	paint()
end

local function stepper(key, text, mn, mx, step)
	local r = rowH(30)
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(1, -122, 1, 0)
	l.Position = UDim2.new(0, 8, 0, 0)
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextColor3 = TXT
	l.Font = Enum.Font.Gotham
	l.TextSize = 12
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Parent = r
	local function mk(txt, x)
		local b = Instance.new("TextButton")
		b.Size = UDim2.fromOffset(26, 22)
		b.Position = UDim2.new(1, x, 0.5, -11)
		b.BackgroundColor3 = OFFC
		b.BorderSizePixel = 0
		b.Text = txt
		b.TextColor3 = Color3.new(1, 1, 1)
		b.Font = Enum.Font.GothamBold
		b.TextSize = 14
		b.Parent = r
		corner(b, 5)
		return b
	end
	local minus = mk("-", -116)
	local plus = mk("+", -30)
	local val = Instance.new("TextLabel")
	val.Size = UDim2.fromOffset(54, 22)
	val.Position = UDim2.new(1, -88, 0.5, -11)
	val.BackgroundTransparency = 1
	val.TextColor3 = Color3.fromRGB(200, 230, 200)
	val.Font = Enum.Font.Code
	val.TextSize = 12
	val.TextXAlignment = Enum.TextXAlignment.Center
	val.Parent = r
	local function set(v)
		v = math.max(mn, math.min(mx, math.floor(v / step + 0.5) * step))
		Cfg[key] = v
		val.Text = (step < 1) and string.format("%.2f", v) or tostring(math.floor(v))
	end
	minus.MouseButton1Click:Connect(function() set(Cfg[key] - step) end)
	plus.MouseButton1Click:Connect(function() set(Cfg[key] + step) end)
	setters[key] = set
	set(Cfg[key])
end

local function button(text, fn, col)
	local r = rowH(30)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, -12, 0, 24)
	b.Position = UDim2.new(0, 6, 0.5, -12)
	b.BackgroundColor3 = col or Color3.fromRGB(58, 84, 128)
	b.BorderSizePixel = 0
	b.Text = text
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 12
	b.Parent = r
	corner(b, 6)
	b.MouseButton1Click:Connect(function() pcall(fn, b) end)
	return b
end

local function note(text, h)
	local r = rowH(h or 40)
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(1, -10, 1, 0)
	l.Position = UDim2.new(0, 5, 0, 0)
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextColor3 = Color3.fromRGB(190, 190, 205)
	l.Font = Enum.Font.Gotham
	l.TextSize = 11
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Center
	l.Parent = r
end

---------------- tabs build ----------------
do -- Main
	CG = pages.Main
	group("Movement")
	toggle("Fly", "Fly (capped speed)", function(on)
		flyPad.Visible = on
		if not on then Move.up, Move.down = false, false end
	end)
	stepper("FlySpeed", "Fly speed", 10, 50, 5)
	toggle("CapLegit", "Cap to legit speed", nil)

	group("Travel")
	local zoneBtn
	zoneBtn = button("Zone: (tap to load/next)", function(b)
		if #Zones.list == 0 then refreshZones() else Zones.idx = (Zones.idx % #Zones.list) + 1 end
		if Zones.idx > #Zones.list then Zones.idx = 1 end
		b.Text = (#Zones.list > 0) and ("Zone: " .. Zones.list[Zones.idx].name .. " (tap=next)") or "Zone: none found"
	end)
	button("GO to zone (slow, high path)", function()
		if #Zones.list == 0 then refreshZones() end
		if #Zones.list == 0 then Status.set("no zones found") else travelStart() end
	end, Color3.fromRGB(150, 95, 40))
	button("STOP travel", function() Move.travel = nil Status.set("travel stopped") end, Color3.fromRGB(150, 60, 60))
	stepper("TravelSpeed", "Travel speed", 10, 60, 5)

	group("Utility")
	toggle("AntiAFK", "Anti AFK")
	toggle("AutoQuest", "Auto Quest / Claim (60s)")
	button("Claim Quests + Daily now", function()
		Status.set("claiming...")
		task.spawn(function()
			local n = claimAll()
			Status.set("claim buttons pressed: " .. n)
		end)
	end)

	group("Auto Pickup")
	toggle("AutoPickup", "Auto Pickup")
	toggle("PickMeat", "Meat / Carcasses")
	toggle("PickEggs", "Eggs / Nests")
	stepper("PickupRange", "Pickup range", 4, 12, 1)

	group("Auto Eat / Drink / Rest")
	toggle("AutoEat", "Auto Eat (carcass + plants)")
	toggle("AutoWater", "Auto Water (Drinking)")
	toggle("AutoRest", "Auto Rest (rest states)")
	stepper("EatDrinkBelow", "Eat/Drink below %", 10, 80, 5)
	stepper("StopFood", "Stop when Food %", 50, 100, 5)
	stepper("StopWater", "Stop when Water %", 50, 100, 5)
	stepper("RestBelow", "Rest below (Stamina %)", 5, 60, 5)
	stepper("StopRest", "Stop Rest at %", 60, 100, 5)
	note("v3.3 uses the game's REAL flows from your spy report: carcass carrying for food, Drinking substate for water, rest states for stamina. Stand next to food/water while testing.")
end

do -- Combat
	CG = pages.Combat
	group("Kill Aura (real remote)")
	note("Confirmed from the game's own code: AttackHandlerRemoteEvent(target Humanoid) deals the damage. Pounce adds SpecialAttackRemoteEvent_PounceAttack(hum, real bone). No buttons, no clicks.", 60)
	toggle("KillAura", "Kill Aura")
	toggle("KASpecial", "Add Special (Pounce)")
	toggle("KASound", "Attack sounds (effects)")
	toggle("KAFace", "Face target while attacking")
	toggle("KAFriends", "Skip friends")
	toggle("KAPlayersOnly", "Players only")
	stepper("KARange", "KA range", 4, 40, 2)
	stepper("KARate", "KA delay (s)", 0.3, 2, 0.05)

	group("Infinite Stats")
	toggle("InfStamina", "Infinite Stamina")
	toggle("InfOxygen", "Infinite Oxygen")
	toggle("InfFood", "Infinite Food")
	toggle("InfWater", "Infinite Water")
	toggle("InfServerSave", "Server Save (official, risky)")
	note("Freezes your attributes every frame + optionally saves 100 via the game's own SaveCharacterStatsRemoteEvent every 15s. Keep ServerSave OFF normally.", 48)

	group("Anti-Grab")
	toggle("AntiGrab", "Auto Anti-Grab Escape")
	note("When a dino grabs you and the escape circle appears, AntiGrab presses it constantly (signals + real clicks) until you break free.")
end

do -- Visuals
	CG = pages.Visuals
	group("Player ESP")
	toggle("ESP", "Enable ESP")
	toggle("Chams", "Chams")
	toggle("ShowName", "Show Name")
	toggle("ShowAnimal", "Show Animal")
	toggle("ShowHealth", "Show Health")
	toggle("ShowDist", "Show Distance")
	toggle("Tracers", "Tracers")
	stepper("ESPDist", "ESP distance", 100, 2000, 100)
	stepper("ESPTextSize", "ESP text size", 10, 24, 1)

	group("World ESP")
	toggle("WorldESP", "Enable World ESP")
	toggle("WMeat", "Meat / Carcasses")
	toggle("WLeaves", "Edible Leaves")
	toggle("WEggs", "Eggs / Nests")
	toggle("WZones", "Zone Markers")
	stepper("WDist", "Max distance", 100, 2000, 100)
	stepper("WTextSize", "Text size", 10, 24, 1)

	group("Misc Visuals")
	toggle("Fullbright", "Fullbright", applyVisuals)
	toggle("NoFog", "No Fog", applyVisuals)
	toggle("CustomFOV", "Custom FOV")
	stepper("FOV", "FOV", 40, 120, 5)
	toggle("FarZoom", "Far Camera Zoom", applyVisuals)
end

---------------- save / load / panic / unload / dump ----------------
local CFG_FILE = "DinoLifeHub3_cfg.json"

local function saveCfg()
	if typeof(writefile) ~= "function" then Status.set("writefile unavailable") return end
	local ok, enc = pcall(function() return HttpService:JSONEncode(Cfg) end)
	if ok and pcall(writefile, CFG_FILE, enc) then Status.set("config saved") else Status.set("save failed") end
end

local function loadCfg(silent)
	if typeof(readfile) ~= "function" or typeof(isfile) ~= "function" then
		if not silent then Status.set("readfile unavailable") end
		return
	end
	local okf, exists = pcall(isfile, CFG_FILE)
	if not (okf and exists) then
		if not silent then Status.set("no saved config") end
		return
	end
	local ok, data = pcall(function() return HttpService:JSONDecode(readfile(CFG_FILE)) end)
	if not ok or type(data) ~= "table" then
		if not silent then Status.set("config unreadable") end
		return
	end
	for k, def in pairs(DEFAULTS) do
		local v = data[k]
		if type(def) == "table" then
			if type(v) == "table" and setters[k] then setters[k](v) end
		elseif type(v) == type(def) and setters[k] then
			if RISKY[k] then v = false end
			setters[k](v)
		end
	end
	if not silent then Status.set("config loaded (risky toggles stay off)") end
end

local function panic()
	for k in pairs(RISKY) do
		if setters[k] then setters[k](false) else Cfg[k] = false end
	end
	Move.travel = nil
	Move.up, Move.down = false, false
	flyStop()
	flyPad.Visible = false
end

local function unload()
	if not alive then return end
	alive = false
	Rec.on = false
	panic()
	Cfg.Fullbright, Cfg.NoFog, Cfg.FarZoom, Cfg.CustomFOV = false, false, false, false
	pcall(applyVisuals)
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	conns = {}
	for t in pairs(ESP.objs) do espClear(t) end
	pcall(function() espFolder:Destroy() end)
	pcall(function() gui:Destroy() end)
	env.__DinoHub3Unload = nil
end
env.__DinoHub3Unload = unload

local function finishDump(lines, title)
	local text = table.concat(lines, "\n")
	for i = 1, #text, 3000 do print(text:sub(i, i + 2999)) end
	local clip = (typeof(setclipboard) == "function") and setclipboard or toclipboard
	local copied = false
	if typeof(clip) == "function" then copied = pcall(clip, text) end
	if typeof(writefile) == "function" then pcall(writefile, title .. ".txt", text) end
	Status.set(title .. ": " .. #lines .. " lines" .. (copied and " + COPIED" or " (console/file)") .. " - paste it to me")
end

local function dumpAll()
	local lines = { "== DinoLife FULL dump (remotes + UI + prompts + stats) ==" }
	local n = 0

	lines[#lines + 1] = "-- REMOTES --"
	treeWalk(RepStorage, 15000, 12, function(c)
		if c:IsA("RemoteEvent") or c:IsA("RemoteFunction") then
			lines[#lines + 1] = string.format("%s %s | %s", c.ClassName, c.Name, c.Parent and c.Parent:GetFullName() or "?")
		end
	end)

	lines[#lines + 1] = "-- UI BUTTONS --"
	for _, e in ipairs(listButtons()) do
		local b = e.btn
		local sg = b:FindFirstAncestorOfClass("ScreenGui")
		lines[#lines + 1] = string.format("%s | name=%s text=%q pos=(%d,%d) size=(%d,%d)", sg and sg.Name or "?",
			e.name, e.text, b.AbsolutePosition.X, b.AbsolutePosition.Y, b.AbsoluteSize.X, b.AbsoluteSize.Y)
	end

	lines[#lines + 1] = "-- PROMPTS (250 studs) --"
	local root = rootOf(myModel())
	n = 0
	treeWalk(workspace, 30000, 12, function(c)
		if n >= 250 then return end
		if c:IsA("ProximityPrompt") and c.Enabled then
			local par = c.Parent
			if par then
				local p = posOf(par)
				if p then
					local d = root and (p - root.Position).Magnitude or 0
					if d <= 250 then
						n = n + 1
						lines[#lines + 1] = string.format("%s | Action=%q Object=%q | MaxDist=%.0f | %.0fm",
							par.Name, c.ActionText, c.ObjectText, c.MaxActivationDistance, d)
					end
				end
			end
		end
	end)

	lines[#lines + 1] = "-- STATS --"
	local m = myModel()
	if m then
		lines[#lines + 1] = "model: " .. m:GetFullName()
		for name, v in pairs(m:GetAttributes()) do
			lines[#lines + 1] = string.format("attr %s = %s (%s)", tostring(name), tostring(v), type(v))
		end
		local hum = m:FindFirstChildOfClass("Humanoid")
		if hum then
			lines[#lines + 1] = string.format("humanoid hp=%.0f/%.0f walk=%s", hum.Health, hum.MaxHealth, tostring(hum.WalkSpeed))
		end
	else
		lines[#lines + 1] = "no character model"
	end

	finishDump(lines, "DinoLife_FullDump")
end

do -- Settings
	CG = pages.Settings
	group("Config")
	button("Save config", saveCfg)
	button("Load config", function() loadCfg(false) end)
	note("Risky toggles (KA, Fly, Inf Stats, autos) are never auto-enabled on load.")

	group("Interface")
	stepper("UIScale", "UI Scale", 0.6, 1.4, 0.1)
	setters.UIScale = function(v)
		Cfg.UIScale = math.max(0.6, math.min(1.4, v))
		uiScale.Scale = Cfg.UIScale
	end
	note("Show/hide: tap the DL button (or RightShift on PC). The menu never opens by itself.")

	group("Tools")
	button("Dump Everything (copy)", dumpAll)
	recBtn = button("Record 60s (auto copy)", recStart)
	button("PANIC: risky features off", function()
		panic()
		Status.set("risky features off")
	end, Color3.fromRGB(150, 60, 60))
	button("Unload Hub", unload, Color3.fromRGB(110, 50, 50))
	note("Dump Everything: remotes + UI buttons + prompts + stats in ONE text, copied automatically.", 40)
	note("Record 60s: spy while you play. Attack, eat, drink, rest, get grabbed - everything is logged then auto-copied. Tap again to stop early.", 52)
	local function y(v) return (typeof(v) == "function") and "Y" or "n" end
	note("Executor: firesignal " .. y(firesignal) .. " | fireprompt " .. y(fireproximityprompt) .. " | getconnections "
		.. y(getconnections) .. " | gethui " .. y(gethui) .. " | writefile " .. y(writefile) .. " | VIM " .. ((VIM and "Y") or "n"), 40)
	note("v" .. VERSION .. " - Use at your own risk: nothing here is undetectable.")
end

---------------- loops ----------------
local function loop(interval, fn)
	task.spawn(function()
		while alive do
			local ok, e = pcall(fn)
			if not ok then warn("[DinoHub] " .. tostring(e)) task.wait(2) end
			task.wait(interval)
		end
	end)
end

loop(0.4, espTick)
loop(0.5, applyVisuals)
loop(0.7, survTick)
loop(1, function() if Cfg.AutoPickup then pickupTick() end end)
loop(2, function() if Cfg.AutoQuest then claimAll() end end)

track(RS.Stepped:Connect(function()
	if Cfg.InfStamina or Cfg.InfOxygen or Cfg.InfFood or Cfg.InfWater or Cfg.InfServerSave then
		pcall(infStatsTick)
	end
end))

task.spawn(function()
	while alive do
		if Cfg.KillAura then
			local ok, e = pcall(killAuraTick)
			if not ok then Status.set("KA error: " .. tostring(e)) end
		end
		task.wait(math.max(0.2, Cfg.KARate))
	end
end)

task.spawn(function()
	while alive do
		if Cfg.AntiGrab then pcall(antiGrabTick) end
		task.wait(0.07)
	end
end)

task.spawn(function()
	while alive do
		if Rec.on then
			pcall(recAttrTick)
			if os.clock() - Rec.lastUi > 0.5 then Rec.lastUi = os.clock() pcall(recUiTick) end
			if os.clock() - Rec.lastPrompt > 1.2 then Rec.lastPrompt = os.clock() pcall(recPromptTick) end
			if os.clock() - Rec.lastDiscover > 5 then Rec.lastDiscover = os.clock() pcall(recDiscover) end
			local left = Rec.deadline - os.clock()
			if left <= 0 then
				recFinish(false)
			elseif recBtn and math.floor(left) ~= Rec.lastShown then
				Rec.lastShown = math.floor(left)
				recBtn.Text = "Recording... " .. math.floor(left) .. "s left"
			end
		end
		task.wait(0.2)
	end
end)

---------------- boot ----------------
watchBone()
watchChar()
recDiscover()
showTab("Main")
loadCfg(true)
Status.set("v" .. VERSION .. " ready - tap DL to open")
print(("[DinoHub v%s] loaded | KA bone=%s | recorder outMode=%s | firesignal=%s fireprompt=%s gethui=%s writefile=%s VIM=%s"):format(
	VERSION, KA.bone, Rec.outMode,
	tostring(typeof(firesignal) == "function"),
	tostring(typeof(fireproximityprompt) == "function"),
	tostring(typeof(gethui) == "function"),
	tostring(typeof(writefile) == "function"),
	tostring(VIM ~= nil)
))
