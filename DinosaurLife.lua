--[[=========================================================
  DinoLife Hub v4.3 | Dinosaur Life | place 75541741887441
  COMPLETE build -> replace the whole file with this.

  v4.3 Fix:
   - Uses exact grab signals observed in record log:
     TriggerRagdollRemoteEvent, LatchedPlayersNotifyRemoteEvent,
     MovementDisabled, and ExitLatchScreenGui.
   - Targets ExitLatchScreenGui buttons & QTE ring/green timing
     reliably and restores movement immediately on release.
=========================================================]]

local VERSION = "4.3"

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
	KillAura = false, KAMode = 3, KASound = true, KAButton = false, KARange = 12, KARate = 0.7,
	KAFriends = true, KAPlayersOnly = false, KAUseWhitelist = false, KAFace = false,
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
local RISKY = { KillAura = true, Fly = true, AntiGrab = true,
	InfStamina = true, InfOxygen = true, InfFood = true, InfWater = true, InfServerSave = true,
	AutoEat = true, AutoWater = true, AutoRest = true, AutoPickup = true, AutoQuest = true }
local Cfg = {}
for k, v in pairs(DEFAULTS) do
	if type(v) == "table" then Cfg[k] = { v[1], v[2], v[3] } else Cfg[k] = v end
end
local setters = {}

local KA_MODES = { "M1", "Special", "M1+Special" }
local KAWhitelist = {}

local LEGIT_SPEED = 32

---------------- names taken from your spy report ----------------
local REM_ATTACK_MAIN = "AttackHandlerRemoteEvent"
local REM_ATTACK_SPECIAL = "SpecialAttackRemoteEvent_PounceAttack"
local REM_EFFECTS = "ReplicateEffectsRemoteEvent"
local REM_CARRY = "AskServerToStartOrStopCarryingRemoteEvent"
local REM_SAVE_STATS = "SaveCharacterStatsRemoteEvent"
local REM_SUBSTATE = "AskServerToSetSubStateRemoteFunction"
local EAT_REMOTES = { "StartEatingCarcassesRemotEvent", "VegetationEatingRemoteEvent", "InsectsEatingRemoteEvent" }
local REST_SUBS = { "Resting", "Sleeping", "Sitting", "Rest" }
local DRINK_SUB = "Drinking"
local GRAB_WORDS = { "grabbed", "escape", "struggle", "mash", "break free", "shake off", "tap to", "tap", "bite back", "pinned", "latch", "pounce", "exitlatch" }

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

local function treeWalk(root, maxNodes, maxDepth, cb, desc)
	local nodes, stop = 0, false
	local function rec(node, depth)
		if stop or depth >= maxDepth then return end
		for _, c in ipairs(node:GetChildren()) do
			if stop or nodes >= maxNodes then stop = true return end
			nodes = nodes + 1
			if nodes % 400 == 0 then task.wait() end
			if cb(c) == true then stop = true return end
			if (not desc) or desc(c) then rec(c, depth + 1) end
		end
	end
	rec(root, 0)
	return nodes
end

local function norm(s)
	s = tostring(s or "")
	s = s:gsub("(%l)(%u)", "%1 %2")
	return s:lower()
end

local function hasWord(hay, w)
	if w:find(" ", 1, true) then return hay:find(w, 1, true) ~= nil end
	return (" " .. hay .. " "):find("%f[%a]" .. w .. "%f[%A]") ~= nil
end

local function matchAny(hay, words)
	for _, w in ipairs(words) do
		if hasWord(hay, w) then return true end
	end
	return false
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

---------------- movement restore (instant after special / grab) ----------------
local MoveFix = { untilT = 0, ws = 16, jp = 50 }
local ATTRIB_LOCKS = { "MovementDisabled", "MovementLocked", "Frozen" }

local function captureBase()
	local m = myModel()
	if not m then return end
	local hum = m:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	local ok1, ws = pcall(function() return hum.WalkSpeed end)
	local ok2, jp = pcall(function() return hum.JumpPower end)
	if ok1 and ws > 0 and ws < 200 then MoveFix.ws = ws end
	if ok2 and jp > 0 and jp < 400 then MoveFix.jp = jp end
end

local function restoreMovement(deep)
	local m = myModel()
	if not m then return false end
	local fixed = false
	local function clearLocks(o)
		for _, an in ipairs(ATTRIB_LOCKS) do
			local ok, v = pcall(function() return o:GetAttribute(an) end)
			if ok and v == true then
				pcall(function() o:SetAttribute(an, false) end)
				fixed = true
			end
		end
	end
	if deep then
		clearLocks(m)
		for _, c in ipairs(m:GetChildren()) do clearLocks(c) end
	end
	local hum = m:FindFirstChildOfClass("Humanoid")
	if hum then
		if deep then clearLocks(hum) end
		local trying = (hum.MoveDirection and hum.MoveDirection.Magnitude or 0) > 0.1
		local okW, ws = pcall(function() return hum.WalkSpeed end)
		local okJ, jp = pcall(function() return hum.JumpPower end)
		if okW and ws <= 0 and (deep or trying) then
			pcall(function() hum.WalkSpeed = MoveFix.ws end)
			fixed = true
		end
		if okJ and jp <= 0 and (deep or trying) then
			pcall(function() hum.JumpPower = MoveFix.jp end)
			fixed = true
		end
		local st = hum:GetState()
		if st == Enum.HumanoidStateType.Seated or st == Enum.HumanoidStateType.Physics
			or st == Enum.HumanoidStateType.FallingDown or st == Enum.HumanoidStateType.Ragdoll
			or st == Enum.HumanoidStateType.GettingUp then
			if deep or trying then
				pcall(function() hum.Sit = false end)
				pcall(function() hum:ChangeState(Enum.HumanoidStateType.RunningNoPhysics) end)
				pcall(function() hum:ChangeState(Enum.HumanoidStateType.Running) end)
				fixed = true
			end
		end
		local okP, ps = pcall(function() return hum.PlatformStand end)
		if okP and ps == true then
			pcall(function() hum.PlatformStand = false end)
			fixed = true
		end
	end
	if deep then
		local function foreign(o)
			return o and o.Parent and (o.Parent ~= m and not o:IsDescendantOf(m))
		end
		for _, c in ipairs(m:GetDescendants()) do
			if c:IsA("Weld") or c:IsA("ManualWeld") or c:IsA("Glue") then
				if foreign(c.Part0) or foreign(c.Part1) then
					pcall(function() c:Destroy() end)
					fixed = true
				end
			elseif c:IsA("WeldConstraint") then
				if foreign(c.Part0) or foreign(c.Part1) then
					pcall(function() c:Destroy() end)
					fixed = true
				end
			elseif c:IsA("AlignPosition") or c:IsA("AlignOrientation") then
				local a0, a1 = c.Attachment0, c.Attachment1
				if (a0 and a0.Parent and not a0:IsDescendantOf(m)) or (a1 and a1.Parent and not a1:IsDescendantOf(m)) then
					pcall(function() c:Destroy() end)
					fixed = true
				end
			end
		end
	end
	return fixed
end

---------------- anti grab state (shared with KA) ----------------
local AG = {
	cache = {}, cacheT = -100, lastMsg = 0, presses = 0,
	since = nil, who = nil, attackerUntil = 0, lastDeep = -100,
	latchedUntil = 0, latchedWho = nil, ragdoll = false, lastTap = 0,
	wasGreen = false, ringSizeHist = {}, greenReady = false, ringReady = false,
	tapPos = nil,
}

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
local liveCache = { t = -100, list = {}, total = 0 }
local FOLDER_WORDS = { "animal", "dino", "npc", "mob", "creature", "prey", "enemy", "beast" }

local function resolvePlayerForModel(m)
	if not m then return nil end
	local direct = Players:FindFirstChild(m.Name)
	if direct then return direct end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character == m or p.DisplayName == m.Name then
			return p
		end
	end
	for _, attr in ipairs({ "PlayerName", "OwnerName", "Owner", "Username" }) do
		local v = m:GetAttribute(attr)
		if type(v) == "string" and #v > 0 then
			local byAttr = Players:FindFirstChild(v)
			if byAttr then return byAttr end
			for _, p in ipairs(Players:GetPlayers()) do
				if p.Name:lower() == v:lower() or p.DisplayName:lower() == v:lower() then
					return p
				end
			end
		end
	end
	return nil
end

local function livingEntry(c, me, out, seen)
	if seen[c] or c == me or c.Name == LP.Name or not c:IsA("Model") then return end
	local hum = c:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 or hum:GetAttribute("IsDead") == true then return end
	local plr = resolvePlayerForModel(c)
	if plr == LP then return end
	seen[c] = true
	local r = rootOf(c)
	if not r then return end
	out[#out + 1] = {
		model = c,
		hum = hum,
		root = r,
		name = c.Name,
		player = plr,
		isPlayer = plr ~= nil,
	}
end

local function livingScan()
	if os.clock() - liveCache.t < 0.3 then return liveCache.list end
	local out, seen = {}, {}
	local me = myModel()
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LP then
			local m = p.Character
			if not (m and m.Parent) then m = workspace:FindFirstChild(p.Name) end
			if m then livingEntry(m, me, out, seen) end
		end
	end
	local kids = workspace:GetChildren()
	for _, c in ipairs(kids) do
		if c:IsA("Model") then
			if c:GetAttribute("AnimalName") ~= nil or c:GetAttribute("AnimalType") ~= nil or c:GetAttribute("PlayerName") ~= nil then
				livingEntry(c, me, out, seen)
			end
		elseif c:IsA("Folder") then
			local pn = c.Name:lower()
			for _, w in ipairs(FOLDER_WORDS) do
				if pn:find(w, 1, true) then
					for _, m in ipairs(c:GetChildren()) do livingEntry(m, me, out, seen) end
					break
				end
			end
		end
	end
	liveCache.list, liveCache.t, liveCache.total = out, os.clock(), #kids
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

local SKIP_GUIS = { Cmdr = true, TouchGui = true, ProximityPrompts = true, ModelViewerCameraScreen = true }
local function listButtons()
	local out = {}
	local pg = LP:FindFirstChild("PlayerGui")
	if not pg then return out end
	for _, sg in ipairs(pg:GetChildren()) do
		if sg:IsA("ScreenGui") and sg ~= gui and sg.Enabled and not SKIP_GUIS[sg.Name] and sg.Name:sub(1, 6) ~= "Topbar" then
			treeWalk(sg, 500, 8, function(d)
				if d:IsA("GuiButton") and visibleChain(d) and d.AbsoluteSize.X > 4 and d.AbsoluteSize.Y > 4 then
					local txt = ""
					if d:IsA("TextButton") then txt = d.Text end
					if txt == "" then
						local tl = d:FindFirstChildWhichIsA("TextLabel", true)
						if tl then txt = tl.Text end
					end
					local par, gp = d.Parent, d.Parent and d.Parent.Parent
					out[#out + 1] = {
						btn = d, name = d.Name, text = txt, screen = sg.Name,
						hay = norm(sg.Name) .. " " .. norm(d.Name) .. " " .. norm(txt) .. " "
							.. norm(par and par.Name) .. " " .. norm(gp and gp.Name),
					}
				end
			end)
		end
	end
	return out
end

local function pressSignals(btn)
	local ok = false
	if typeof(firesignal) == "function" then
		local a = pcall(firesignal, btn.MouseButton1Click)
		local b = pcall(firesignal, btn.Activated)
		ok = a or b
	end
	if not ok and typeof(getconnections) == "function" then
		for _, sn in ipairs({ "MouseButton1Click", "Activated" }) do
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

local function vimClickAt(x, y, quick)
	if not VIM then return false end
	pcall(function() VIM:SendMouseButtonEvent(x, y, 0, true, game, 0) end)
	if not quick then task.wait(0.05) end
	pcall(function() VIM:SendMouseButtonEvent(x, y, 0, false, game, 0) end)
	return true
end

local function vimClick(btn, quick)
	if not VIM then return false end
	local pos = btn.AbsolutePosition + btn.AbsoluteSize / 2
	local y = pos.Y
	local sg = btn:FindFirstAncestorOfClass("ScreenGui")
	if sg and sg.IgnoreGuiInset == false then y = y + GuiService:GetGuiInset().Y end
	return vimClickAt(pos.X, y, quick)
end

local function tapButton(btn)
	if pressSignals(btn) then return true end
	return vimClick(btn, false)
end

local PPS = game:GetService("ProximityPromptService")
local Shown, Seen, SeenCount = {}, {}, 0
track(PPS.PromptShown:Connect(function(p)
	Shown[p] = os.clock()
	if not Seen[p] and SeenCount < 3000 then
		SeenCount = SeenCount + 1
		local par = p.Parent
		Seen[p] = { a = p.ActionText, o = p.ObjectText, p = par and par.Name or "?" }
	end
end))
track(PPS.PromptHidden:Connect(function(p) Shown[p] = nil end))

local function shownList()
	local out = {}
	for p in pairs(Shown) do
		if p.Parent and p.Enabled then out[#out + 1] = p else Shown[p] = nil end
	end
	return out
end

local KIND_PAT = {
	eat   = { "eat", "eating", "food", "meat", "carcass", "graze", "grazing", "vegetation", "grass",
		"plant", "plants", "bush", "berry", "berries", "fruit", "leaf", "leaves", "devour", "feed", "insect", "insects" },
	drink = { "drink", "drinking", "water", "thirst", "hydrate" },
	rest  = { "rest", "resting", "sleep", "sleeping", "nap", "lay", "sit", "sitting" },
}
local function promptMatching(kind, rootPos)
	local best, bestD
	local words = KIND_PAT[kind]
	for _, c in ipairs(shownList()) do
		local par = c.Parent
		local hay = norm(c.ActionText) .. " " .. norm(c.ObjectText) .. " " .. norm(par and par.Name)
		if matchAny(hay, words) then
			local p = par and posOf(par)
			local d = (p and rootPos) and (p - rootPos).Magnitude or 0
			if not bestD or d < bestD then best, bestD = c, d end
		end
	end
	return best
end

---------------- kill aura ----------------
local KA = { bone = "Capsule_Tail 6", lastMsg = "", lastMsgT = -100, btn = nil }
local function kaStatus(msg)
	if os.clock() - KA.lastMsgT > 2.5 or KA.lastMsg ~= msg then
		KA.lastMsg, KA.lastMsgT = msg, os.clock()
		Status.set(msg)
	end
end

local function faceTarget(pos)
	local root = rootOf(myModel())
	if not root then return end
	local look = Vector3.new(pos.X, root.Position.Y, pos.Z)
	if (look - root.Position).Magnitude < 0.5 then return end
	root.CFrame = CFrame.lookAt(root.Position, look)
end

local function collectCandidates(entry)
	local names = {}
	local function add(s)
		if type(s) == "string" then
			s = s:match("^%s*(.-)%s*$")
			if #s > 0 then names[#names + 1] = s:lower() end
		end
	end
	add(entry.name)
	if entry.model then
		add(entry.model.Name)
		for _, a in ipairs({ "PlayerName", "OwnerName", "Owner", "Username", "DisplayName" }) do
			add(entry.model:GetAttribute(a))
		end
	end
	if entry.player then
		add(entry.player.Name)
		add(entry.player.DisplayName)
	end
	return names
end

local function whitelisted(entry)
	if not Cfg.KAUseWhitelist or #KAWhitelist == 0 then return false end
	local cands = collectCandidates(entry)
	for _, w in ipairs(KAWhitelist) do
		local wl = tostring(w):match("^%s*(.-)%s*$"):lower()
		if #wl > 0 then
			for _, cand in ipairs(cands) do
				if cand == wl then return true end
				if #wl >= 4 and cand:find(wl, 1, true) then return true end
			end
		end
	end
	return false
end

local function nearestKA(root, range)
	local best, bestD, skippedWhite = nil, nil, 0
	for _, e in ipairs(livingScan()) do
		local ok = e.isPlayer or not Cfg.KAPlayersOnly
		if ok and not (Cfg.KAFriends and e.isPlayer and isFriend(e.name)) then
			if whitelisted(e) then
				skippedWhite = skippedWhite + 1
			else
				local d = (e.root.Position - root.Position).Magnitude
				if d <= range and (not bestD or d < bestD) then best, bestD = e, d end
			end
		end
	end
	return best, bestD, skippedWhite
end

local function attackSound(kind)
	local m = myModel()
	if not m then return end
	local head = m:FindFirstChild("Head") or rootOf(m)
	if not head or not head:IsA("BasePart") then return end
	local rem = findRemote(REM_EFFECTS)
	if not (rem and rem.Parent) then return end
	local info = {
		AnimalAge = m:GetAttribute("AnimalAge") or "Adult",
		AnimalName = m:GetAttribute("AnimalName") or "Dino",
		AnimalType = m:GetAttribute("AnimalType") or "LandDinos",
		PartRef = head,
	}
	pcall(rem.FireServer, rem, kind, head.Position, info)
end

local function hitEffect(pos)
	local rem = findRemote(REM_EFFECTS)
	if not (rem and rem.Parent) then return end
	pcall(rem.FireServer, rem, "AttackHitEffect", pos, { HitSize = Vector3.zero, HitCFrame = CFrame.new(pos), RefPos = pos })
end

local function boneOf(targetModel, root)
	local best, bestD
	for _, d in ipairs(targetModel:GetDescendants()) do
		if d:IsA("BasePart") and d.Name:sub(1, 8) == "Capsule_" then
			local dist = (d.Position - root.Position).Magnitude
			if not bestD or dist < bestD then best, bestD = d.Name, dist end
		end
	end
	return best or KA.bone
end

local function findAttackButton()
	if KA.btn and KA.btn.Parent then return KA.btn end
	local pg = LP:FindFirstChild("PlayerGui")
	local sg = pg and pg:FindFirstChild("MobileActionsScreenGui")
	if sg then
		local b = sg:FindFirstChild("NormalAttackButton", true)
		if b and b:IsA("GuiButton") then
			KA.btn = b
			return b
		end
	end
	return nil
end

local function killAuraTick()
	local root = rootOf(myModel())
	if not root then kaStatus("KA: no character") return end
	local range = math.min(Cfg.KARange, 70)
	local best, bestD, skippedWhite = nearestKA(root, range)
	if not best then
		if skippedWhite > 0 then
			kaStatus("KA: skipped " .. skippedWhite .. " whitelisted nearby")
		else
			kaStatus("KA: nobody in range " .. range)
		end
		return
	end
	if Cfg.KAFace then pcall(faceTarget, best.root.Position) end

	local mode = Cfg.KAMode or 3
	local fired = 0

	if mode == 1 or mode == 3 then
		if Cfg.KAButton then
			local b = findAttackButton()
			if not b then kaStatus("KA: NormalAttackButton not found (mobile layout only)") return end
			if not vimClick(b, false) then pressSignals(b) end
			fired = fired + 1
		else
			local main = findRemote(REM_ATTACK_MAIN)
			if not main or not main.Parent then kaStatus("KA: AttackHandlerRemoteEvent missing") return end
			if Cfg.KASound then attackSound("AttackSound") end
			if pcall(main.FireServer, main, best.hum) then fired = fired + 1 end
			if Cfg.KASound then hitEffect(best.root.Position) end
		end
	end

	if mode == 2 or mode == 3 then
		local sp = findRemote(REM_ATTACK_SPECIAL)
		if sp and sp.Parent then
			local bone = boneOf(best.model, root)
			if Cfg.KASound then attackSound("SpecialAttackSound") end
			if pcall(sp.FireServer, sp, best.hum, bone) then
				fired = fired + 1
				AG.attackerUntil = os.clock() + 2.5
				MoveFix.untilT = os.clock() + 2.5
				restoreMovement(false)
				task.delay(0.1, function() restoreMovement(true) end)
				task.delay(0.5, function()
					restoreMovement(true)
					pcall(sp.FireServer, sp, "Cancel")
				end)
			end
		end
	end

	kaStatus("KA: " .. best.name .. " (" .. math.floor(bestD) .. "m) mode=" .. KA_MODES[mode] .. " fired=" .. fired)
end

---------------- anti grab & ExitLatchScreenGui QTE escape ----------------
local function isGreenColor(col)
	if typeof(col) ~= "Color3" then return false end
	return (col.G > 0.50) and (col.G > col.R + 0.14) and (col.G > col.B + 0.14)
end

local function hasGreenGradient(obj)
	local grad = obj:FindFirstChildWhichIsA("UIGradient", true)
	if grad and grad.Color then
		for _, kp in ipairs(grad.Color.Keypoints) do
			if isGreenColor(kp.Value) then return true end
		end
	end
	return false
end

local function inspectEscapeQTE()
	local buttons = {}
	local greenReady = false
	local ringReady = false
	local tapCenter = nil
	local exitGuiActive = false
	local pg = LP:FindFirstChild("PlayerGui")
	if not pg then return buttons, false, false, nil, false end

	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local now = os.clock()

	for _, sg in ipairs(pg:GetChildren()) do
		if sg:IsA("ScreenGui") and sg ~= gui and sg.Enabled and not SKIP_GUIS[sg.Name] and sg.Name:sub(1, 6) ~= "Topbar" then
			local scr = tostring(sg.Name or "")
			local isExitLatch = (scr == "ExitLatchScreenGui") or (scr:find("ExitLatch", 1, true) ~= nil)
			local isEscapeGui = isExitLatch
				or scr:find("SpecialAttack", 1, true) ~= nil
				or scr:find("Latch", 1, true) ~= nil
				or scr:find("Pin", 1, true) ~= nil
				or scr:find("Grab", 1, true) ~= nil

			if isExitLatch then
				treeWalk(sg, 250, 7, function(d)
					if d:IsA("GuiObject") and visibleChain(d) and d.AbsoluteSize.X > 6 and d.AbsoluteSize.Y > 6 then
						exitGuiActive = true
						return true
					end
				end)
			end

			treeWalk(sg, 550, 9, function(d)
				if not visibleChain(d) then return end

				if d:IsA("GuiObject") then
					local sz = d.AbsoluteSize
					local pos = d.AbsolutePosition
					local cx = pos.X + sz.X * 0.5
					local cy = pos.Y + sz.Y * 0.5
					local nearBottomCenter = (math.abs(cx - vp.X * 0.5) < vp.X * 0.28) and (cy > vp.Y * 0.42)

					if (isEscapeGui or nearBottomCenter) and sz.X > 8 and sz.X < 500 and sz.Y > 8 and sz.Y < 500 then
						local col
						if d:IsA("ImageLabel") or d:IsA("ImageButton") then
							col = d.ImageColor3
						end
						if (not col or not isGreenColor(col)) and d.BackgroundTransparency < 0.95 then
							col = d.BackgroundColor3
						end
						if isGreenColor(col) or hasGreenGradient(d) then
							greenReady = true
						end

						local diag = math.sqrt(sz.X * sz.X + sz.Y * sz.Y)
						if diag > 16 and diag < 450 then
							local hist = AG.ringSizeHist[d]
							if not hist then
								hist = { lastD = diag, lastT = now, shrinking = false, minD = diag }
								AG.ringSizeHist[d] = hist
							else
								if diag < hist.lastD - 1.2 then
									hist.shrinking = true
									hist.minD = math.min(hist.minD, diag)
								elseif diag > hist.lastD + 8 then
									hist.shrinking = false
									hist.minD = diag
								end
								hist.lastD = diag
								hist.lastT = now
							end

							if hist.shrinking and diag <= 72 then
								ringReady = true
							end
						end
					end
				end

				local txt = ""
				if d:IsA("TextButton") or d:IsA("TextLabel") then
					txt = tostring(d.Text or "")
				end
				if txt == "" and d:IsA("GuiObject") then
					local tl = d:FindFirstChildWhichIsA("TextLabel", true)
					if tl then txt = tostring(tl.Text or "") end
				end

				local txtLow = txt:lower():gsub("^%s+", ""):gsub("%s+$", "")
				local isTapWord = (txtLow == "tap") or (txtLow:sub(1, 7) == "tap to ")

				if (isTapWord or isExitLatch) and d:IsA("GuiObject") and d.AbsoluteSize.X > 4 and d.AbsoluteSize.Y > 4 then
					local p = d.AbsolutePosition + d.AbsoluteSize * 0.5
					local yOff = (sg.IgnoreGuiInset == false) and GuiService:GetGuiInset().Y or 0
					tapCenter = Vector2.new(p.X, p.Y + yOff)
				end

				if d:IsA("GuiButton") and d.AbsoluteSize.X > 4 and d.AbsoluteSize.Y > 4 then
					local par, gp = d.Parent, d.Parent and d.Parent.Parent
					local hay = norm(sg.Name) .. " " .. norm(d.Name) .. " " .. norm(txt) .. " "
						.. norm(par and par.Name) .. " " .. norm(gp and gp.Name)
					if isEscapeGui or isTapWord or matchAny(hay, GRAB_WORDS) then
						buttons[#buttons + 1] = {
							btn = d, name = d.Name, text = txt, screen = sg.Name, hay = hay
						}
					end
				end
			end)
		end
	end

	for obj, h in pairs(AG.ringSizeHist) do
		if now - h.lastT > 2 then
			AG.ringSizeHist[obj] = nil
		end
	end

	return buttons, greenReady, ringReady, tapCenter, exitGuiActive
end

local function findEscapeButtons()
	local btns = inspectEscapeQTE()
	return btns
end

local function grabState()
	local m = myModel()
	if m then
		if m:GetAttribute("IsWeldedToPlayer") == true then
			return true, tostring(m:GetAttribute("NetworkOwnerPlayerName") or "?")
		end
		if m:GetAttribute("MovementDisabled") == true and (AG.ragdoll or os.clock() < AG.latchedUntil) then
			return true, tostring(AG.latchedWho or "latched")
		end
	end
	if os.clock() < AG.latchedUntil then
		return true, tostring(AG.latchedWho or "latched")
	end
	if AG.ragdoll then
		return true, tostring(AG.latchedWho or "pounced")
	end
	local escBtns, greenReady, ringReady, tapCenter, exitGuiActive = inspectEscapeQTE()
	if exitGuiActive or #escBtns > 0 or greenReady or ringReady or tapCenter ~= nil then
		return true, tostring(AG.latchedWho or "ExitLatch")
	end
	return false, nil
end

local function releaseLatchRemote()
	local sp = findRemote(REM_ATTACK_SPECIAL)
	if sp and sp.Parent and sp:IsA("RemoteEvent") then
		pcall(sp.FireServer, sp, "Stop")
		pcall(sp.FireServer, sp, "Cancel")
		pcall(sp.FireServer, sp, "Escape")
		pcall(sp.FireServer, sp, "BreakFree")
	end
end

-- Listen to exact grab/latch/ragdoll events observed in record log
task.spawn(function()
	for _ = 1, 20 do
		if not alive then return end
		local latchEv = findRemote("LatchedPlayersNotifyRemoteEvent")
		if latchEv and latchEv:IsA("RemoteEvent") then
			track(latchEv.OnClientEvent:Connect(function(payload)
				if os.clock() < AG.attackerUntil then return end
				local active = false
				local who = nil
				if type(payload) == "table" then
					for _, v in pairs(payload) do
						active = true
						if typeof(v) == "Instance" then
							who = v.Name
						elseif type(v) == "table" and v.Name then
							who = tostring(v.Name)
						elseif v ~= nil then
							who = tostring(v)
						end
					end
				elseif payload ~= nil and payload ~= false then
					active = true
					who = tostring(payload)
				end
				if active then
					AG.latchedUntil = os.clock() + 3.5
					if who then AG.latchedWho = who end
				else
					AG.latchedUntil = 0
					AG.ragdoll = false
					restoreMovement(true)
				end
			end))
		end

		local ragEv = findRemote("TriggerRagdollRemoteEvent")
		if ragEv and ragEv:IsA("RemoteEvent") then
			track(ragEv.OnClientEvent:Connect(function(state)
				if os.clock() < AG.attackerUntil then return end
				AG.ragdoll = (state == true)
				if state == true then
					AG.latchedUntil = math.max(AG.latchedUntil, os.clock() + 3.0)
				else
					AG.latchedUntil = 0
					restoreMovement(true)
				end
			end))
		end

		local spEv = findRemote(REM_ATTACK_SPECIAL)
		if spEv and spEv:IsA("RemoteEvent") then
			track(spEv.OnClientEvent:Connect(function(action, ...)
				if os.clock() < AG.attackerUntil then return end
				local act = tostring(action or ""):lower()
				if act == "latch" or act == "pounce" or act == "pin" or act == "start" then
					AG.latchedUntil = os.clock() + 3.0
				elseif act == "stop" or act == "cancel" or act == "unlatch" or act == "end" then
					AG.latchedUntil = 0
					AG.ragdoll = false
					restoreMovement(true)
				end
			end))
		end

		if latchEv and ragEv and spEv then break end
		task.wait(1.5)
	end
end)

local function antiGrabTick()
	if os.clock() < AG.attackerUntil then return end

	local grabbed, who = grabState()

	if not grabbed and AG.since then
		AG.since = nil
		AG.latchedWho = nil
		AG.wasGreen = false
		AG.ringSizeHist = {}
		releaseLatchRemote()
		restoreMovement(true)
		task.delay(0.15, function() restoreMovement(true) end)
		task.delay(0.4, function() restoreMovement(true) end)
		Status.set("AntiGrab: escaped from " .. (AG.who or "grab") .. " - movement restored")
		AG.who = nil
		return
	end
	if not grabbed then
		AG.wasGreen = false
		return
	end

	if not AG.since then
		AG.since = os.clock()
		AG.who = who
		Status.set("POUNCED/GRABBED by " .. tostring(who) .. " - watching QTE...")
	end

	if os.clock() - AG.cacheT > 0.08 then
		AG.cacheT = os.clock()
		local btns, greenReady, ringReady, tapCenter, exitGuiActive = inspectEscapeQTE()
		AG.cache = btns
		AG.greenReady = greenReady
		AG.ringReady = ringReady
		AG.exitGuiActive = exitGuiActive
		if tapCenter then AG.tapPos = tapCenter end
	end

	local hitWindow = AG.greenReady or AG.ringReady or AG.exitGuiActive
	local canPress = hitWindow and (os.clock() - AG.lastTap > 0.24)

	if canPress then
		AG.lastTap = os.clock()
		local pressed = false
		for _, e in ipairs(AG.cache) do
			local b = e.btn
			if b.Parent and visibleChain(b) then
				local s1 = pressSignals(b)
				local s2 = vimClick(b, true)
				if s1 or s2 then pressed = true end
				AG.presses = AG.presses + 1
			end
		end
		if not pressed and VIM then
			local pt = AG.tapPos
			if not pt then
				local cam = workspace.CurrentCamera
				local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
				pt = Vector2.new(vp.X * 0.5, vp.Y * 0.88)
			end
			if vimClickAt(pt.X, pt.Y, true) then
				AG.presses = AG.presses + 1
			end
		end
		Status.set("AntiGrab: TAP HIT! (" .. AG.presses .. " hits) [" .. tostring(who) .. "]")
	elseif os.clock() - AG.lastMsg > 1.8 then
		AG.lastMsg = os.clock()
		local stateLabel = AG.greenReady and "GREEN" or (AG.ringReady and "RING-READY" or (AG.exitGuiActive and "EXITLATCH" or "waiting"))
		Status.set("AntiGrab: " .. stateLabel .. " from " .. tostring(who))
	end
end

---------------- infinite stats ----------------
local Inf = { max = {}, model = nil, lastLog = 0, lastSave = 0, char = "eli1" }

local function saveStat(name)
	local r = findRemote(REM_SAVE_STATS)
	if not (r and r.Parent) then return false end
	local m = myModel()
	local cn = (m and m:GetAttribute("CharacterName")) or Inf.char
	return pcall(r.FireServer, r, tostring(cn), name, 100)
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
			local mx = math.max(100, Inf.max[n] or 0, v)
			Inf.max[n] = mx
			if math.abs(v - mx) > 0.01 then
				pcall(function() m:SetAttribute(n, mx) end)
			end
		end
	end
	if Cfg.InfServerSave and os.clock() - Inf.lastSave > 15 then
		Inf.lastSave = os.clock()
		for _, n in ipairs(targets) do
			if saveStat(n) then any = true end
		end
	end
	if any and os.clock() - Inf.lastLog > 4 then
		Inf.lastLog = os.clock()
		Status.set("Inf stats: holding max (char=" .. Inf.char .. (Cfg.InfServerSave and ", saving" or "") .. ")")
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
			if i.UserInputType == Enum.UserInputType.MouseButton1 or tostring(i.UserInputType):find("Touch") then
				Move[key] = true
			end
		end)
		b.InputEnded:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or tostring(i.UserInputType):find("Touch") then
				Move[key] = false
			end
		end)
	end
	hold("UP", 0, "up")
	hold("DOWN", 62, "down")
end

---------------- survival ----------------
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

local function fireNamed(name, ...)
	local r = findRemote(name)
	if r and r.Parent then return pcall(r.FireServer, r, ...) end
	return false
end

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

local function waitStat(kind, stopAt, maxSecs, flag)
	local t0 = os.clock()
	while alive and Cfg[flag] and os.clock() - t0 < maxSecs do
		task.wait(0.7)
		local v = statOf(kind)
		if not v or v >= stopAt then return true end
	end
	return false
end

local function eatTick(root)
	local f0 = statOf("Food")
	if f0 == nil or f0 >= Cfg.StopFood then return end
	local carcass = carcassModelNearby(root)
	if carcass then
		local m = myModel()
		fireNamed("SetFoodTypeRemoteEvent", (m and m:GetAttribute("FoodType")) or "Meat")
		if setSubstate("Eating") then
			fireNamed("StartEatingCarcassesRemotEvent", carcass)
			Status.set("Auto Eat: eating " .. carcass.Name)
			waitStat("Food", Cfg.StopFood, 25, "AutoEat")
			stopSubstate()
			return
		end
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
	Status.set("Auto Eat: no carcass within 12 studs (plant eating was not recorded yet)")
end

local function drinkTick(root)
	local w0 = statOf("Water")
	if w0 == nil or w0 >= Cfg.StopWater then return end
	if setSubstate(DRINK_SUB) then
		Status.set("Auto Water: Drinking...")
		local t0, rose = os.clock(), false
		while alive and Cfg.AutoWater and os.clock() - t0 < 20 do
			task.wait(0.7)
			local w = statOf("Water")
			if not w or w >= Cfg.StopWater then break end
			if w > w0 + 0.5 then rose = true end
			if not rose and os.clock() - t0 > 4 then break end
		end
		stopSubstate()
		if not rose then Status.set("Auto Water: water did not rise (stand in / next to water)") end
	else
		Status.set("Auto Water: remote missing")
	end
end

local function restTick(root)
	local s0 = statOf("Stamina")
	if s0 == nil or s0 >= Cfg.StopRest then return end
	Status.set("Auto Rest: Resting...")
	local t0, rose = os.clock(), false
	while alive and Cfg.AutoRest and os.clock() - t0 < 40 do
		fireNamed("SendCurrentStateToServerRemoteEvent", "Resting")
		task.wait(1.2)
		local s = statOf("Stamina")
		if not s or s >= Cfg.StopRest then break end
		if s > s0 + 0.5 then rose = true end
		if not rose and os.clock() - t0 > 5 then break end
	end
	fireNamed("SendCurrentStateToServerRemoteEvent", "Idling")
	Status.set("Auto Rest: done")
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
			if sg:IsA("ScreenGui") and sg ~= gui then
				local wanted = false
				for _, n in ipairs(CLAIM_GUIS) do
					if sg.Name == n then wanted = true break end
				end
				if wanted then
					local was = sg.Enabled
					sg.Enabled = true
					task.wait(0.25)
					treeWalk(sg, 600, 8, function(d)
						if d.Name == "ClaimButton" and d:IsA("GuiButton") and visibleChain(d) then
							if tapButton(d) then pressed = pressed + 1 end
							task.wait(0.4)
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
local function inFolder(inst, fname)
	local f = workspace:FindFirstChild(fname)
	return f ~= nil and inst:IsDescendantOf(f)
end

local function pickupTick()
	if typeof(fireproximityprompt) ~= "function" then return end
	local root = rootOf(myModel())
	if not root then return end
	local best, bestD
	for _, d in ipairs(shownList()) do
		local par = d.Parent
		local okFolder = false
		if par then
			if Cfg.PickMeat and (inFolder(par, "PickupableItemsFolder") or inFolder(par, "CarcassesStorageModel")) then okFolder = true end
			if Cfg.PickEggs and inFolder(par, "PlayerEggNestsFolder") then okFolder = true end
		end
		if okFolder then
			local p = posOf(par)
			if p then
				local dist = (p - root.Position).Magnitude
				local lim = math.min(Cfg.PickupRange, d.MaxActivationDistance)
				local last = grabbed[d]
				if dist <= lim and (not last or os.clock() - last > 4) and (not bestD or dist < bestD) then
					best, bestD = d, dist
				end
			end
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
			h.Adornee = target
			h.Parent = espFolder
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

local LEAF_WORDS = { "leaf", "leaves", "bush", "berry", "berries", "fruit", "plant", "graze", "grass" }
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

ESP.diagT = -100
local function espTick()
	local want = {}
	local mm = myModel()
	local myRoot = mm and rootOf(mm)
	local origin = myRoot and myRoot.Position
	local tracked = {}
	local drawn = 0

	if Cfg.ESP then
		local list = livingScan()
		for _, e in ipairs(list) do
			local m = e.model
			if m ~= mm and m.Parent then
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
					drawn = drawn + 1
				end
			end
		end
		if os.clock() - ESP.diagT > 4 then
			ESP.diagT = os.clock()
			Status.set(("ESP: %d drawn / %d animals found / %d players (distance cap %d)%s"):format(
				drawn, #list, #Players:GetPlayers() - 1, Cfg.ESPDist, myRoot and "" or " | no own root"))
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
			local list = {}
			for p, info in pairs(Seen) do
				local par = p.Parent
				if par and matchAny(norm(info.a) .. " " .. norm(info.o) .. " " .. norm(info.p), LEAF_WORDS) then
					local target = par
					if par:IsA("BasePart") and par.Parent and par.Parent:IsA("Model")
						and not par.Parent:FindFirstChildOfClass("Humanoid") then
						target = par.Parent
					end
					local pos = posOf(target)
					if pos then
						local d = origin and (pos - origin).Magnitude or 0
						if d <= Cfg.WDist then list[#list + 1] = { target, d } end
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
	on = false, deadline = 0, lines = {}, attrLast = {}, seenUIs = {}, promptSeen = {},
	recent = {}, inConns = {}, lastUi = -100, lastPrompt = -100, lastShown = -1, hook = "none",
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
	for i = 1, (args.n or #args) do parts[#parts + 1] = recFmt(args[i]) end
	return table.concat(parts, " , ")
end

local function recTS()
	local t = os.clock()
	return string.format("%02d:%02d.%02d", math.floor(t / 60) % 60, math.floor(t % 60), math.floor((t % 1) * 100))
end

function Rec.log(tag, text)
	if not Rec.on then return end
	local key = tag .. text
	local t = os.clock()
	local last = Rec.recent[key]
	if last and t - last < 1 then return end
	Rec.recent[key] = t
	Rec.lines[#Rec.lines + 1] = string.format("[%s] %-6s %s", recTS(), tag, text)
	if #Rec.lines > 500 then table.remove(Rec.lines, 1) end
end

local REC_NOISE = { BodyRotationReplicationHandlerRemoteEvent = true, ReplicateCameraPositionUnreliableRemoteEvent = true }
local REC_QUIET = { EmoteSound = true, AttackSound = true, SpecialAttackSound = true, DeathSound = true, WaterSplashEffect = true }
local function recOnCall(m, self, args)
	if not Rec.on then return end
	local nm = tostring(self.Name)
	if REC_NOISE[nm] then return end
	Rec.log("OUT", (m == "FireServer" and "Ev:" or "Fn:") .. nm .. " <- " .. recJoin(args))
	if nm == REM_SAVE_STATS and type(args[1]) == "string" and #args[1] < 40 then Inf.char = args[1] end
	if nm == REM_ATTACK_SPECIAL and type(args[2]) == "string" and #args[2] < 60 then KA.bone = args[2] end
end

local function recInstallHook()
	env.__DinoRecFn = recOnCall
	if env.__DinoRecHooked then return true end
	if typeof(hookmetamethod) ~= "function" or typeof(getnamecallmethod) ~= "function" then return false end
	local old
	local wrapper = function(self, ...)
		local m = getnamecallmethod()
		if (m == "FireServer" or m == "InvokeServer") and typeof(self) == "Instance" then
			local fn = env.__DinoRecFn
			if fn then
				local mine = false
				if typeof(checkcaller) == "function" then mine = checkcaller() end
				if not mine then task.spawn(fn, m, self, table.pack(...)) end
			end
		end
		return old(self, ...)
	end
	if typeof(newcclosure) == "function" then wrapper = newcclosure(wrapper) end
	local ok, res = pcall(hookmetamethod, game, "__namecall", wrapper)
	if not ok then return false end
	old = res
	env.__DinoRecHooked = true
	return true
end

local function recConnectIn()
	for _, c in ipairs(Rec.inConns) do pcall(function() c:Disconnect() end) end
	Rec.inConns = {}
	local n = 0
	treeWalk(RepStorage, 15000, 12, function(c)
		if n < 400 and c:IsA("RemoteEvent") then
			n = n + 1
			local ok, cn = pcall(function()
				return c.OnClientEvent:Connect(function(...)
					local a = table.pack(...)
					local nm = tostring(c.Name)
					local skip = (nm == "EmoteSoundEarlyStopRemoteEvent")
						or (nm == "ReplicateEffectsRemoteEvent" and REC_QUIET[a[1]] == true)
					if not skip then Rec.log("IN", "Ev:" .. nm .. " -> " .. recJoin(a)) end
				end)
			end)
			if ok and cn then Rec.inConns[#Rec.inConns + 1] = cn end
		end
	end)
end

local function recAttrTick()
	local m = myModel()
	if not m then return end
	for name, v in pairs(m:GetAttributes()) do
		if name ~= "FacingDirection" then
			local last = Rec.attrLast[name]
			if last == nil then
				Rec.attrLast[name] = v
			elseif type(v) == "number" and type(last) == "number" then
				if math.abs(v - last) >= 2 then
					Rec.log("ATTR", tostring(name) .. " " .. string.format("%.1f -> %.1f", last, v))
					Rec.attrLast[name] = v
				end
			elseif tostring(last) ~= tostring(v) then
				Rec.log("ATTR", tostring(name) .. " " .. tostring(last) .. " -> " .. tostring(v))
				Rec.attrLast[name] = v
			end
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
		if sg:IsA("ScreenGui") and sg ~= gui and sg.Enabled and not Rec.seenUIs[sg] then
			Rec.seenUIs[sg] = os.clock()
			Rec.log("UI+", "screen appeared: " .. sg.Name)
			local n = 0
			treeWalk(sg, 600, 8, function(d)
				if d:IsA("GuiButton") and n < 10 then
					n = n + 1
					Rec.log("UI", string.format("%s | %s text=%q (%.0fx%.0f @%.0f,%.0f)", sg.Name, d.Name,
						(d:IsA("TextButton") and d.Text or ""), d.AbsoluteSize.X, d.AbsoluteSize.Y,
						d.AbsolutePosition.X, d.AbsolutePosition.Y))
				end
			end)
		end
	end
	for _, e in ipairs(listButtons()) do
		if matchAny(e.hay, GRAB_WORDS) or hasWord(e.hay, "grab") then
			Rec.log("UI", string.format("GRAB? name=%s text=%q @%.0f,%.0f", e.name, e.text,
				e.btn.AbsolutePosition.X, e.btn.AbsolutePosition.Y))
		end
	end
end

local function recPromptTick() end
track(PPS.PromptShown:Connect(function(p)
	if not Rec.on then return end
	local par = p.Parent
	Rec.log("PROM", string.format("%s Action=%q Object=%q hold=%.2f", par and par.Name or "?", p.ActionText, p.ObjectText, p.HoldDuration))
end))
track(PPS.PromptTriggered:Connect(function(p)
	if not Rec.on then return end
	local par = p.Parent
	Rec.log("PROM!", string.format("TRIGGERED %s Action=%q", par and par.Name or "?", p.ActionText))
end))

local function recFinish(manual)
	if not Rec.on then return end
	Rec.on = false
	env.__DinoRecFn = nil
	for _, c in ipairs(Rec.inConns) do pcall(function() c:Disconnect() end) end
	Rec.inConns = {}
	local header = ("== DinoLife record (%ss) | %s | hook=%s =="):format(REC_SECS, manual and "stopped early" or "done", Rec.hook)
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
	Rec.lines, Rec.attrLast, Rec.seenUIs, Rec.promptSeen, Rec.recent = {}, {}, {}, {}, {}
	Rec.lastShown = -1
	Rec.hook = recInstallHook() and "namecall" or "none"
	Rec.on = true
	Rec.deadline = os.clock() + REC_SECS
	task.spawn(function() pcall(recConnectIn) end)
	Rec.log("SPY", "recording started (" .. REC_SECS .. "s) | outgoing hook=" .. Rec.hook)
	if recBtn then recBtn.Text = "Recording... tap to stop" end
	if Rec.hook == "none" then
		Status.set("Recording (no outgoing hook on this executor: only incoming/UI/stats)")
	else
		Status.set("Recording " .. REC_SECS .. "s - attack, eat, drink, rest, get grabbed NOW")
	end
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
	if not i or not i.UserInputType then return false end
	if i.UserInputType == Enum.UserInputType.MouseButton1 then return true end
	return tostring(i.UserInputType):find("Touch") ~= nil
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
	l.Padding = UDim.new(0, 6)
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

local PAGE, CG = nil, nil
local function group(title)
	local f = Instance.new("Frame")
	f.Size = UDim2.new(1, -4, 0, 0)
	f.AutomaticSize = Enum.AutomaticSize.Y
	f.BackgroundColor3 = Color3.fromRGB(28, 28, 36)
	f.BorderSizePixel = 0
	f.Parent = PAGE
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

local function stepper(key, text, mn, mx, step, cb)
	local r = rowH(46)

	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(1, -122, 0, 16)
	l.Position = UDim2.new(0, 8, 0, 3)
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
		b.Size = UDim2.fromOffset(26, 20)
		b.Position = UDim2.new(1, x, 0, 1)
		b.BackgroundColor3 = OFFC
		b.BorderSizePixel = 0
		b.Text = txt
		b.TextColor3 = Color3.new(1, 1, 1)
		b.Font = Enum.Font.GothamBold
		b.TextSize = 14
		b.ZIndex = 6
		b.Parent = r
		corner(b, 5)
		return b
	end
	local minus = mk("-", -116)
	local plus = mk("+", -30)

	local val = Instance.new("TextLabel")
	val.Size = UDim2.fromOffset(54, 20)
	val.Position = UDim2.new(1, -88, 0, 1)
	val.BackgroundTransparency = 1
	val.TextColor3 = Color3.fromRGB(200, 230, 200)
	val.Font = Enum.Font.Code
	val.TextSize = 12
	val.TextXAlignment = Enum.TextXAlignment.Center
	val.ZIndex = 6
	val.Parent = r

	local track_ = Instance.new("Frame")
	track_.Size = UDim2.new(1, -16, 0, 8)
	track_.Position = UDim2.new(0, 8, 0, 29)
	track_.BackgroundColor3 = OFFC
	track_.BorderSizePixel = 0
	track_.ZIndex = 2
	track_.Parent = r
	corner(track_, 4)

	local fill = Instance.new("Frame")
	fill.Size = UDim2.new(0, 0, 1, 0)
	fill.BackgroundColor3 = ACC
	fill.BorderSizePixel = 0
	fill.ZIndex = 3
	fill.Parent = track_
	corner(fill, 4)

	local knob = Instance.new("Frame")
	knob.Size = UDim2.fromOffset(14, 14)
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Position = UDim2.new(0, 0, 0.5, 0)
	knob.BackgroundColor3 = TXT
	knob.BorderSizePixel = 0
	knob.ZIndex = 4
	knob.Parent = track_
	corner(knob, 7)

	local hit = Instance.new("TextButton")
	hit.Size = UDim2.new(1, -8, 0, 30)
	hit.Position = UDim2.new(0, 4, 0, 14)
	hit.BackgroundTransparency = 1
	hit.Text = ""
	hit.ZIndex = 5
	hit.Parent = r

	local function paint()
		local v = Cfg[key]
		local rel = (mn == mx) and 0 or math.clamp((v - mn) / (mx - mn), 0, 1)
		fill.Size = UDim2.new(rel, 0, 1, 0)
		knob.Position = UDim2.new(rel, 0, 0.5, 0)
	end

	local function set(v, fire)
		v = math.max(mn, math.min(mx, math.floor(v / step + 0.5) * step))
		Cfg[key] = v
		val.Text = (step < 1) and string.format("%.2f", v) or tostring(math.floor(v))
		paint()
		if fire and cb then pcall(cb, v) end
	end

	local function fromX(x)
		local ax = track_.AbsolutePosition.X
		local aw = math.max(1, track_.AbsoluteSize.X)
		local rel = math.clamp((x - ax) / aw, 0, 1)
		set(mn + rel * (mx - mn), true)
	end

	local function sfOf(obj)
		return obj:FindFirstAncestorOfClass("ScrollingFrame")
	end

	local dragging = false
	hit.InputBegan:Connect(function(i)
		if isPress(i) then
			dragging = true
			local sf = sfOf(r)
			if sf then sf.ScrollingEnabled = false end
			fromX(i.Position.X)
		end
	end)
	track(UIS.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or tostring(i.UserInputType):find("Touch")) then
			fromX(i.Position.X)
		end
	end))
	track(UIS.InputEnded:Connect(function(i)
		if dragging and isPress(i) then
			dragging = false
			local sf = sfOf(r)
			if sf then sf.ScrollingEnabled = true end
		end
	end))

	minus.MouseButton1Click:Connect(function() set(Cfg[key] - step, true) end)
	plus.MouseButton1Click:Connect(function() set(Cfg[key] + step, true) end)

	setters[key] = function(v) set(tonumber(v) or Cfg[key], true) end
	set(Cfg[key], true)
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
	local r = rowH(h or 44)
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
	PAGE = pages.Main
	group("Movement")
	toggle("Fly", "Fly (capped speed)", function(on)
		flyPad.Visible = on
		if not on then Move.up, Move.down = false, false end
	end)
	stepper("FlySpeed", "Fly speed", 10, 50, 5)
	toggle("CapLegit", "Cap to legit speed", nil)

	group("Travel")
	button("Zone: (tap to load/next)", function(b)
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
	note("Built from the remote NAMES in your spy report; the real argument shapes are unverified. Stand next to food/water while testing and send me a Record log if it does nothing.", 60)
end

do -- Combat
	PAGE = pages.Combat
	group("Kill Aura")
	note("Remote mode copies your own recorded attack (sound, AttackHandler, hit effect). Range goes up to 70 but the server checks the target is inside your REAL hitbox, so faraway targets may not take damage. Button mode presses the game's own attack button instead. Not verified.", 96)
	toggle("KillAura", "Kill Aura")
	toggle("KAButton", "Use game's attack BUTTON (mobile)")
	toggle("KASound", "Mimic game effects (sound/hit)")
	toggle("KAFace", "Face target while attacking")
	toggle("KAFriends", "Skip friends")
	toggle("KAPlayersOnly", "Players only")
	stepper("KARange", "KA range (max 70)", 4, 70, 1)
	stepper("KARate", "KA delay (s)", 0.3, 2, 0.05)
	note("v4.3: after your Special Attack the game locks your movement for 3-4s - the hub clears that lock instantly and restores WalkSpeed/JumpPower.", 44)

	group("Attack Mode")
	local modeBtn
	local function refreshMode()
		if modeBtn then modeBtn.Text = "Attack mode: " .. KA_MODES[Cfg.KAMode or 3] .. " (tap to change)" end
	end
	modeBtn = button("Attack mode: M1+Special (tap to change)", function()
		Cfg.KAMode = ((Cfg.KAMode or 3) % 3) + 1
		refreshMode()
		Status.set("KA mode: " .. KA_MODES[Cfg.KAMode])
	end)
	setters.KAMode = function(v)
		Cfg.KAMode = math.max(1, math.min(3, math.floor(tonumber(v) or 3)))
		refreshMode()
	end
	refreshMode()
	note("M1 = normal attack only. Special = pounce only (pins target, sends Cancel after 0.5s). M1+Special = both in one tick.", 44)

	group("Kill Aura Whitelist")
	toggle("KAUseWhitelist", "Enable whitelist (skip these)")
	do
		local r = rowH(30)
		local box = Instance.new("TextBox")
		box.Size = UDim2.new(1, -152, 0, 24)
		box.Position = UDim2.new(0, 6, 0.5, -12)
		box.BackgroundColor3 = Color3.fromRGB(20, 20, 26)
		box.TextColor3 = TXT
		box.PlaceholderText = "Type 1-3 letters..."
		box.PlaceholderColor3 = Color3.fromRGB(140, 140, 155)
		box.Text = ""
		box.Font = Enum.Font.Gotham
		box.TextSize = 12
		box.ClearTextOnFocus = false
		box.Parent = r
		corner(box, 5)

		local add = Instance.new("TextButton")
		add.Size = UDim2.fromOffset(64, 24)
		add.Position = UDim2.new(1, -142, 0.5, -12)
		add.BackgroundColor3 = Color3.fromRGB(46, 120, 90)
		add.BorderSizePixel = 0
		add.Text = "ADD"
		add.TextColor3 = Color3.new(1, 1, 1)
		add.Font = Enum.Font.GothamBold
		add.TextSize = 11
		add.Parent = r
		corner(add, 5)

		local clr = Instance.new("TextButton")
		clr.Size = UDim2.fromOffset(64, 24)
		clr.Position = UDim2.new(1, -72, 0.5, -12)
		clr.BackgroundColor3 = Color3.fromRGB(150, 60, 60)
		clr.BorderSizePixel = 0
		clr.Text = "CLEAR"
		clr.TextColor3 = Color3.new(1, 1, 1)
		clr.Font = Enum.Font.GothamBold
		clr.TextSize = 11
		clr.Parent = r
		corner(clr, 5)

		local res = Instance.new("Frame")
		res.Size = UDim2.new(1, 0, 0, 0)
		res.AutomaticSize = Enum.AutomaticSize.Y
		res.BackgroundColor3 = Color3.fromRGB(20, 20, 26)
		res.BorderSizePixel = 0
		res.Visible = false
		res.Parent = CG
		corner(res, 5)
		local rl = Instance.new("UIListLayout")
		rl.Padding = UDim.new(0, 2)
		rl.SortOrder = Enum.SortOrder.LayoutOrder
		rl.Parent = res

		local addedHdr = Instance.new("TextLabel")
		addedHdr.Size = UDim2.new(1, -6, 0, 16)
		addedHdr.BackgroundTransparency = 1
		addedHdr.Text = "Added Whitelist (0):"
		addedHdr.TextColor3 = Color3.fromRGB(160, 220, 190)
		addedHdr.Font = Enum.Font.GothamBold
		addedHdr.TextSize = 11
		addedHdr.TextXAlignment = Enum.TextXAlignment.Left
		addedHdr.Parent = CG

		local addedList = Instance.new("Frame")
		addedList.Size = UDim2.new(1, 0, 0, 0)
		addedList.AutomaticSize = Enum.AutomaticSize.Y
		addedList.BackgroundColor3 = Color3.fromRGB(22, 22, 30)
		addedList.BorderSizePixel = 0
		addedList.Visible = false
		addedList.Parent = CG
		corner(addedList, 5)
		local al = Instance.new("UIListLayout")
		al.Padding = UDim.new(0, 2)
		al.SortOrder = Enum.SortOrder.LayoutOrder
		al.Parent = addedList

		local function rebuildAddedList()
			for _, c in ipairs(addedList:GetChildren()) do
				if c:IsA("Frame") then c:Destroy() end
			end
			addedHdr.Text = "Added Whitelist (" .. #KAWhitelist .. "):"
			addedList.Visible = #KAWhitelist > 0
			for idx, name in ipairs(KAWhitelist) do
				local item = Instance.new("Frame")
				item.Size = UDim2.new(1, -4, 0, 24)
				item.BackgroundColor3 = ROWC
				item.BorderSizePixel = 0
				item.Parent = addedList
				corner(item, 4)

				local nl = Instance.new("TextLabel")
				nl.Size = UDim2.new(1, -68, 1, 0)
				nl.Position = UDim2.new(0, 6, 0, 0)
				nl.BackgroundTransparency = 1
				nl.Text = name
				nl.TextColor3 = TXT
				nl.Font = Enum.Font.Gotham
				nl.TextSize = 11
				nl.TextXAlignment = Enum.TextXAlignment.Left
				nl.TextTruncate = Enum.TextTruncate.AtEnd
				nl.Parent = item

				local unadd = Instance.new("TextButton")
				unadd.Size = UDim2.fromOffset(58, 18)
				unadd.Position = UDim2.new(1, -62, 0.5, -9)
				unadd.BackgroundColor3 = Color3.fromRGB(150, 60, 60)
				unadd.BorderSizePixel = 0
				unadd.Text = "UNADD"
				unadd.TextColor3 = Color3.new(1, 1, 1)
				unadd.Font = Enum.Font.GothamBold
				unadd.TextSize = 10
				unadd.Parent = item
				corner(unadd, 4)

				unadd.MouseButton1Click:Connect(function()
					local removed = KAWhitelist[idx]
					table.remove(KAWhitelist, idx)
					rebuildAddedList()
					if removed then
						Status.set("KA whitelist: removed " .. tostring(removed))
					end
				end)
			end
		end

		local function refreshPicks()
			for _, c in ipairs(res:GetChildren()) do
				if c:IsA("TextButton") then c:Destroy() end
			end
			local q = box.Text:gsub("^%s+", ""):gsub("%s+$", ""):lower()
			if #q == 0 then
				res.Visible = false
				return
			end
			local matches, count = {}, 0
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= LP and count < 8 then
					local nm = p.Name
					local dn = p.DisplayName
					if nm:lower():find(q, 1, true) or (dn and dn:lower():find(q, 1, true)) then
						count = count + 1
						matches[#matches + 1] = p
					end
				end
			end
			res.Visible = #matches > 0
			for _, p in ipairs(matches) do
				local labelText = (p.DisplayName and p.DisplayName ~= p.Name)
					and (p.Name .. " (" .. p.DisplayName .. ")")
					or p.Name
				local pb = Instance.new("TextButton")
				pb.Size = UDim2.new(1, -4, 0, 22)
				pb.BackgroundColor3 = ROWC
				pb.BorderSizePixel = 0
				pb.Text = labelText
				pb.TextColor3 = TXT
				pb.Font = Enum.Font.Gotham
				pb.TextSize = 11
				pb.TextTruncate = Enum.TextTruncate.AtEnd
				pb.Parent = res
				corner(pb, 4)
				pb.MouseButton1Click:Connect(function()
					box.Text = p.Name
					Status.set("Selected " .. p.Name .. " - tap ADD")
				end)
			end
		end

		box:GetPropertyChangedSignal("Text"):Connect(refreshPicks)

		add.MouseButton1Click:Connect(function()
			local n = box.Text:gsub("^%s+", ""):gsub("%s+$", "")
			if #n > 0 then
				local exact = Players:FindFirstChild(n)
				if exact and exact ~= LP then
					n = exact.Name
				else
					for _, p in ipairs(Players:GetPlayers()) do
						if p ~= LP and (p.Name:lower() == n:lower() or p.DisplayName:lower() == n:lower()) then
							n = p.Name
							break
						end
					end
				end
				for _, w in ipairs(KAWhitelist) do
					if w:lower() == n:lower() then
						if not Cfg.KAUseWhitelist and setters.KAUseWhitelist then setters.KAUseWhitelist(true) end
						Status.set("KA whitelist: " .. n .. " already added (whitelist ON)")
						return
					end
				end
				KAWhitelist[#KAWhitelist + 1] = n
				if not Cfg.KAUseWhitelist and setters.KAUseWhitelist then
					setters.KAUseWhitelist(true)
				end
				box.Text = ""
				res.Visible = false
				rebuildAddedList()
				Status.set("KA whitelist ON + added " .. n .. " (" .. #KAWhitelist .. " total)")
			end
		end)

		clr.MouseButton1Click:Connect(function()
			local n = #KAWhitelist
			KAWhitelist = {}
			rebuildAddedList()
			Status.set("KA whitelist cleared (" .. n .. " removed)")
		end)
	end
	note("Adding a player automatically turns Enable whitelist ON. Matches Player.Name, DisplayName, and model attributes.", 48)

	group("Infinite Stats")
	toggle("InfStamina", "Infinite Stamina")
	toggle("InfOxygen", "Infinite Oxygen")
	toggle("InfFood", "Infinite Food")
	toggle("InfWater", "Infinite Water")
	toggle("InfServerSave", "Server Save (official, risky)")
	note("Holds your attributes at 100 on your screen every frame. Server Save also sends 100 through the game's own save remote every 15s - keep it OFF normally.", 60)

	group("Anti-Grab")
	toggle("AntiGrab", "ExitLatch QTE + green/ring escape", function() AG.cache = {} AG.ringSizeHist = {} end)
	note("Detects ExitLatchScreenGui, ragdoll/latch events, and green/shrinking QTE timing to tap out and restore movement.", 52)
end

do -- Visuals
	PAGE = pages.Visuals
	group("Player ESP")
	toggle("ESP", "Enable ESP")
	toggle("Chams", "Chams")
	toggle("ShowName", "Show Name")
	toggle("ShowAnimal", "Show Animal")
	toggle("ShowHealth", "Show Health")
	toggle("ShowDist", "Show Distance")
	toggle("Tracers", "Tracers")
	stepper("ESPDist", "ESP distance (max 5000)", 100, 5000, 100)
	stepper("ESPTextSize", "ESP text size", 10, 24, 1)
	note("v4.3: distance cap raised to 5000 studs. Huge distances draw many billboards - lower it on weak devices.", 36)

	group("World ESP")
	toggle("WorldESP", "Enable World ESP")
	toggle("WMeat", "Meat / Carcasses")
	toggle("WLeaves", "Edible Leaves")
	toggle("WEggs", "Eggs / Nests")
	toggle("WZones", "Zone Markers")
	stepper("WDist", "Max distance (max 5000)", 100, 5000, 100)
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
		if type(def) ~= "table" and type(v) == type(def) and setters[k] then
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
	env.__DinoRecFn = nil
	for _, c in ipairs(Rec.inConns) do pcall(function() c:Disconnect() end) end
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
		lines[#lines + 1] = string.format("%s | name=%s text=%q pos=(%.0f,%.0f) size=(%.0f,%.0f)", sg and sg.Name or "?",
			e.name, e.text, b.AbsolutePosition.X, b.AbsolutePosition.Y, b.AbsoluteSize.X, b.AbsoluteSize.Y)
	end

	lines[#lines + 1] = "-- PROMPTS SEEN SO FAR (walk next to food / water / carcasses first) --"
	local pseen, pcount = {}, 0
	for _, info in pairs(Seen) do
		local key = info.p .. "|" .. info.a .. "|" .. info.o
		if not pseen[key] and pcount < 250 then
			pseen[key] = true
			pcount = pcount + 1
			lines[#lines + 1] = string.format("%s | Action=%q Object=%q", info.p, info.a, info.o)
		end
	end
	lines[#lines + 1] = "-- GRAB STATE --"
	do
		local g, who = grabState()
		lines[#lines + 1] = "grabbed=" .. tostring(g) .. " by=" .. tostring(who)
	end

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
	PAGE = pages.Settings
	group("Config")
	button("Save config", saveCfg)
	button("Load config", function() loadCfg(false) end)
	note("Risky toggles (KA, Fly, Inf Stats, autos) are never auto-enabled on load.", 36)

	group("Interface")
	stepper("UIScale", "UI Scale", 0.6, 1.4, 0.1, function(v) uiScale.Scale = v end)
	note("Show/hide: tap the DL button (or RightShift on PC). The menu never opens by itself.", 36)

	group("Tools")
	button("Dump Everything (copy)", function()
		Status.set("dumping...")
		task.spawn(function() pcall(dumpAll) end)
	end)
	recBtn = button("Record 60s (auto copy)", recStart)
	button("PANIC: risky features off", function()
		panic()
		Status.set("risky features off")
	end, Color3.fromRGB(150, 60, 60))
	button("Unload Hub", unload, Color3.fromRGB(110, 50, 50))
	note("Dump Everything: remotes + UI buttons + prompts + stats in ONE text, copied automatically.", 40)
	note("Record 60s: installs the outgoing-call hook only now. Attack, eat, drink, rest, get grabbed while it runs; the log is auto-copied. Tap again to stop early. If the game crashes on this button, do not use it on this executor.", 76)
	local function y(v) return (typeof(v) == "function") and "Y" or "n" end
	note("Executor: firesignal " .. y(firesignal) .. " | fireprompt " .. y(fireproximityprompt) .. " | getconnections "
		.. y(getconnections) .. " | gethui " .. y(gethui) .. " | writefile " .. y(writefile) .. " | VIM " .. ((VIM and "Y") or "n"), 44)
	note("v" .. VERSION .. " - Use at your own risk: nothing here is undetectable.", 30)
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

do
	local nextClaim = 0
	loop(2, function()
		if Cfg.AutoQuest and os.clock() >= nextClaim then
			nextClaim = os.clock() + 60
			claimAll()
		end
	end)
end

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
		task.wait(0.05)
	end
end)

task.spawn(function()
	while alive do
		if Rec.on then
			pcall(recAttrTick)
			if os.clock() - Rec.lastUi > 0.8 then Rec.lastUi = os.clock() pcall(recUiTick) end
			if os.clock() - Rec.lastPrompt > 3 then Rec.lastPrompt = os.clock() pcall(recPromptTick) end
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

task.spawn(function()
	while alive do
		pcall(captureBase)
		if os.clock() < MoveFix.untilT + 0.5 then
			pcall(restoreMovement, os.clock() < MoveFix.untilT)
		else
			pcall(restoreMovement, false)
		end
		task.wait(0.25)
	end
end)

---------------- boot ----------------
showTab("Main")
loadCfg(true)
Status.set("v" .. VERSION .. " ready - tap DL to open")
print(("[DinoHub v%s] loaded | KA max 70 | ESP max 5000 | sliders=on | antigrap=ExitLatch+QTE | firesignal=%s fireprompt=%s gethui=%s writefile=%s VIM=%s | no hooks installed"):format(
	VERSION,
	tostring(typeof(firesignal) == "function"),
	tostring(typeof(fireproximityprompt) == "function"),
	tostring(typeof(gethui) == "function"),
	tostring(typeof(writefile) == "function"),
	tostring(VIM ~= nil)
))
