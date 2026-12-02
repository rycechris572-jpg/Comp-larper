-- Check for table that is shared between executions.
if not shared then
	return warn("No shared, no script.")
end

loadstring("getfenv().LPH_NO_VIRTUALIZE = function(...) return ... end")()
getfenv().PP_SCRAMBLE_NUM = function(...) return ... end
getfenv().PP_SCRAMBLE_STR = function(...) return ... end
getfenv().PP_SCRAMBLE_RE_NUM = function(...) return ... end

-- Module table.
local CompLarper = {}

-- Session counters.
CompLarper.stats = { startedAt = os.clock(), blocks = 0, m1s = 0, punishes = 0, cancels = 0, stops = 0, hits = 0, damage = 0 }

-- Constants.
local BLOCK_KEY = Enum.KeyCode.F
local TOGGLE_KEY = Enum.KeyCode.RightShift
local COLORS = {
	bg = Color3.fromRGB(14, 10, 30),
	side = Color3.fromRGB(22, 14, 42),
	card = Color3.fromRGB(36, 22, 62),
	frost = Color3.fromRGB(176, 158, 222),
	accent = Color3.fromRGB(255, 150, 120),
	accentDark = Color3.fromRGB(170, 70, 130),
	text = Color3.fromRGB(235, 240, 248),
	dim = Color3.fromRGB(190, 175, 215),
	off = Color3.fromRGB(64, 48, 98),
	good = Color3.fromRGB(110, 231, 160),
	now = Color3.fromRGB(250, 224, 110),
	bad = Color3.fromRGB(255, 105, 125),
	warn = Color3.fromRGB(255, 180, 100),
	ink = Color3.fromRGB(10, 12, 18),
}
local DASH_TYPES = {
	["10480793962"] = "RIGHT",
	["10480796021"] = "LEFT",
	["10491993682"] = "BACK",
	["10479335397"] = "FRONT",
}
local UPPERCUT_IDS = { ["10503381238"] = true, ["13379003796"] = true }
-- Seed animation ids from memory; unverified. Learn buttons add the real ones.
local SEED_IDS = {
	barrage = { ["10466974800"] = true },
	shove = { ["10471336737"] = true },
}
local ACTION_PRIORITIES = {
	[Enum.AnimationPriority.Action] = true,
	[Enum.AnimationPriority.Action2] = true,
	[Enum.AnimationPriority.Action3] = true,
	[Enum.AnimationPriority.Action4] = true,
}
local REACTION_STATES = {
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.PlatformStanding] = true,
	[Enum.HumanoidStateType.Dead] = true,
}
-- Enemies in these states are skipped, from the ignore list.
local ENEMY_IGNORE = { "DoingEmote", "CancelEmote", "CancelEmote2", "BeingLaunched", "Freeze" }
-- Animation names of blocks and hit reactions; these are never attacks.
local DEFENSIVE_WORDS = { "block", "guard", "stun", "react", "hurt", "flinch", "recoil", "ragdoll", "getup", "knock" }
local COUNTER_NAMES = { "Counter", "HunterCounter", "AtomicCounter" }
-- Features that can be toggled with a rebindable key.
local TOGGLE_BINDS = {
	{ setting = "autoBlock", key = "keyAutoBlock", title = "Auto Block" },
	{ setting = "consecBlock", key = "keyConsecBlock", title = "Consec Block" },
	{ setting = "frontBlock", key = "keyFrontBlock", title = "Front Dash Block" },
	{ setting = "shoveM1", key = "keyShoveM1", title = "Shove M1" },
	{ setting = "catchEnabled", key = "keySideDashM1", title = "Side Dash M1" },
	{ setting = "bdcCatch", key = "keyBackdashM1", title = "Backdash Cancel M1" },
	{ setting = "autoEvasive", key = "keyEvasive", title = "Auto Evasive" },
	{ setting = "punishBlock", key = "keyPunishBlock", title = "Punish M1" },
	{ setting = "punishConsec", key = "keyPunishConsec", title = "Punish Consec" },
	{ setting = "sideBoost", key = "keySideBoost", title = "Side Dash Boost" },
}
-- Swings at or under this length count as M1s for Punish Blocked M1.
local M1_MAX_LENGTH = 1.0
local EVASIVE_KEYS = { Back = Enum.KeyCode.S, Left = Enum.KeyCode.A, Right = Enum.KeyCode.D }
local SMOOTH = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local QUICK = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- Services.
local playersService = game:GetService("Players")
local runService = game:GetService("RunService")
local lightingService = game:GetService("Lighting")
local userInputService = game:GetService("UserInputService")
local tweenService = game:GetService("TweenService")
local statsService = game:GetService("Stats")
local httpService = game:GetService("HttpService")
local coreGuiService = game:GetService("CoreGui")

-- Bot.
-- Only the fields the Combat and Dashes engine reads; Bot.* helpers live further down.
local Bot = {
	swings = setmetatable({}, { __mode = "k" }),
	backs = setmetatable({}, { __mode = "k" }),
	dashMemory = setmetatable({}, { __mode = "k" }),
	selfLastM1 = nil,
	armed = nil,
	anticipateAt = 0,
	lastAction = nil,
	lastUppercut = nil,
	expectDash = nil,
	boosting = false,
	popups = {},
}

-- State.
local localPlayer = playersService.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local connections = {}
local logLines = {}
local seenTracks = setmetatable({}, { __mode = "k" })
local ownSeen = setmetatable({}, { __mode = "k" })
local lastTime = setmetatable({}, { __mode = "k" })
local ownTime = setmetatable({}, { __mode = "k" })
local watched = setmetatable({}, { __mode = "k" })
local enemyHealth = setmetatable({}, { __mode = "k" })
local enemyHurtAt = setmetatable({}, { __mode = "k" })
local enemyBlockedAt = setmetatable({}, { __mode = "k" })
local lastMoveEnd = setmetatable({}, { __mode = "k" })
local counterSeen = setmetatable({}, { __mode = "k" })
local moves = {}
local dashes = {}
local uiRefreshers = {}
local friendCache = {}
-- Learned animations and move timings survive re-executes.
local learned = shared.CompLarperLearned or { barrage = {}, shove = {}, uppercut = {} }
shared.CompLarperLearned = learned
learned.back = learned.back or {}
learned.front = learned.front or {}
learned.left = learned.left or {}
learned.right = learned.right or {}
learned.m1 = learned.m1 or {}
-- Measured dash speeds per dash kind survive re-executes.
local dashSpeeds = shared.CompLarperSpeeds or {}
shared.CompLarperSpeeds = dashSpeeds
local moveData = shared.CompLarperMoves or {}
shared.CompLarperMoves = moveData
local remoteCache = nil
local heldBlocks = 0
local blockHoldUntil = 0
local blockUntil = 0
local pingAverage = nil
local pingDeviation = 0
local pingSampledAt = 0
local frameTime = 1 / 60
local punishLockedUntil = 0
local bindCapture = nil
local blockDown = false
local nextEvasiveAt = 0
local ragdollSince = nil
local m1ButtonCache = nil
local evasiveLockedUntil = 0
local ownActionUntil = 0
local ownReactUntil = 0
local lockState = nil
local alignOrientation = nil
local alignAttachment = nil
local techBusy = false
local learning = nil
local labRun = nil
local labDummy = nil
local boundHumanoid = nil
local lastHealth = 0
local gui = nil
local holder = nil
local presetStatus = "No preset action yet"

local Settings = {
	friendCheck = false,
	autoBlock = false,
	blockRate = 100,
	blockAfterMode = "Auto",
	blockAfter = 0.06,
	blockHoldMode = "Auto",
	frontRate = 100,
	catchRate = 100,
	bdcRate = 100,
	punishRate = 100,
	shoveRate = 100,
	evasiveChance = 100,
	blockFull = true,
	broadDetect = true,
	m1Method = "Remote+Mobile",
	adaptiveBlock = true,
	blockRange = 22,
	blockHold = 0.35,
	blockLead = 0.1,
	faceCheck = false,
	selfGrace = 0.1,
	blockTail = 0.25,
	blockPredict = true,
	blockApproach = 0.25,
	blockPingTail = true,
	catchRetry = true,
	catchPreFace = true,
	catchSkipBlock = true,
	autoTune = true,
	drawPattern = true,
	keyDrawPattern = "None",
	drawFit = true,
	drawTurn = 60,
	drawSteer = 50,
	drawName = "",
	drawOnUppercut = false,
	drawDelay = 0,
	drawAutoDelay = true,
	fpsPreset = "Off",
	fpsVfxColor = "Theme",
	fpsVfxSize = 100,
	fpsVfxStyle = "Burst",
	fpsDashTrail = true,
	fxCracks = true,
	fxFlash = true,
	fxCombo = true,
	fxAfterimage = true,
	fxDust = true,
	fxSpeedLines = true,
	fxDashPop = true,
	fxBlock = true,
	fxOutline = true,
	fxWarnRing = true,
	fxEmote = true,
	fxEmoteStyle = "Random",
	fxAmbient = "Off",
	autoEvasive = false,
	uppercutMacro = false,
	evasiveMode = "Ragdoll",
	evasiveDirection = "Back",
	evasiveBlock = false,
	evasiveRate = 0.06,
	consecBlock = false,
	consecChance = 100,
	consecRange = 18,
	shoveM1 = false,
	shoveDelay = 0.07,
	shoveRange = 15,
	catchEnabled = false,
	catchVisual = true,
	catchFace = true,
	catchYield = true,
	punishUppercut = false,
	hitCounter = true,
	dangerAlert = true,
	escapeDash = false,
	escapeHits = 2,
	wakeupBlock = true,
	wakeupTime = 0.4,
	lowHealthSafe = false,
	lowHealthPct = 30,
	punishReblock = true,
	catchReblock = true,
	catchRecover = 0.3,
	catchReblockTime = 0.45,
	catchPing = true,
	catchRange = 30,
	catchReach = 10,
	catchSmart = true,
	catchSpeed = 60,
	blockShove = false,
	blockFov = 360,
	blockFace = true,
	dashPredict = true,
	predictRange = 28,
	predictReach = 11,
	predictTail = 0.5,
	catchOffset = 0.05,
	catchDelay = 0.2,
	catchLock = 1.5,
	catchZones = true,
	catchCloseRange = 15,
	catchCloseDelay = 0,
	catchFarDelay = 0.3,
	catchAccurate = true,
	lagComp = true,
	lagMax = 300,
	lagJitter = 1,
	punishBlock = false,
	punishConsec = false,
	punishRange = 18,
	punishOffset = 0.03,
	sideBoost = false,
	boostLength = 1.65,
	keyAutoBlock = "None",
	keyConsecBlock = "None",
	keyFrontBlock = "None",
	keyShoveM1 = "None",
	keySideDashM1 = "None",
	keyBackdashM1 = "None",
	keyEvasive = "None",
	keyPunishBlock = "None",
	keyPunishConsec = "None",
	keySideBoost = "None",
	bdcCatch = false,
	bdcRange = 25,
	bdcReach = 12,
	bdcDelay = 0,
	frontBlock = true,
	frontRange = 30,
	frontM1 = true,
	frontM1Range = 30,
	frontMaxHold = 0,
	frontTail = 0.4,
	frontLane = 9,
	frontLead = 0.15,
	bdcWindow = 0.4,
	counterBait = true,
	counterPunish = false,
	debugConsole = false,
	presetSlot = "Slot 1",
	labPing = 60,
	labDryRun = true,
	hookWindow = 0.5,
	dashPredictor = true,
	dashAnticipate = true,
	predictLead = 0.03,
	uiTransparency = 0.35,
	animatedBg = true,
	uiTheme = "Blossom",
	bgDim = 0.3,
	uiScale = 1,
	toasts = true,
	autoSave = true,
	keyMenu = TOGGLE_KEY.Name,
	keyPanic = "None",
	spinModel = true,
}

---Connect a signal and track it for detach.
---@param signal RBXScriptSignal
---@param callback function
local function connect(signal, callback)
	local connection = signal:Connect(callback)
	table.insert(connections, connection)
	return connection
end

---Create an instance with properties in one call.
---@param className string
---@param properties table
---@param parent Instance?
local function newInstance(className, properties, parent)
	local instance = Instance.new(className)
	for key, value in pairs(properties) do
		instance[key] = value
	end
	instance.Parent = parent
	return instance
end

---Play a smooth tween on an instance.
---@param instance Instance
---@param properties table
---@param info TweenInfo?
local function tween(instance, properties, info)
	tweenService:Create(instance, info or SMOOTH, properties):Play()
end

---Add a line to the debug log.
---@param text string
local function log(text)
	table.insert(logLines, string.format("%5.1f  %s", os.clock() % 1000, text))
	if #logLines > 60 then
		table.remove(logLines, 1)
	end

	if Settings.debugConsole then
		print("[CompLarper] " .. text)
	end
end

---Get the current ping in milliseconds.
---@return number
local function getPing()
	local ok, value = pcall(function()
		return statsService.Network.ServerStatsItem["Data Ping"]:GetValue()
	end)

	return ok and value or 0
end

---Get the ping used for timing; the lab can simulate a different one.
---@return number
function CompLarper.effectivePing()
	if labRun then
		return Settings.labPing
	end

	return getPing()
end

---Sample ping and frame time so timing uses a smoothed value plus jitter.
---@param delta number
function CompLarper.updateLag(delta)
	frameTime = frameTime * 0.9 + math.clamp(delta, 0.002, 0.1) * 0.1

	local now = os.clock()
	if now - pingSampledAt < 0.1 then
		return
	end
	pingSampledAt = now

	local ping = getPing()
	if ping <= 0 then
		return
	end

	if not pingAverage then
		pingAverage = ping
		return
	end

	pingDeviation = pingDeviation * 0.9 + math.abs(ping - pingAverage) * 0.1
	pingAverage = pingAverage * 0.9 + ping * 0.1
end

---Seconds to send an input early: the round trip (the animation we see is half a
---ping old and the input needs half a ping to arrive), plus jitter and one frame.
---@return number
local function getLead()
	if labRun then
		return Settings.labPing / 1000
	end

	if not Settings.lagComp then
		return getPing() / 1000
	end

	local base = pingAverage or getPing()
	local milliseconds = math.min(base + pingDeviation * Settings.lagJitter, Settings.lagMax)
	return milliseconds / 1000 + frameTime
end

---Roll a feature's rate: true when it should react to this trigger.
---@param rate number 0 to 100
---@return boolean
function CompLarper.roll(rate)
	if rate >= 100 then
		return true
	end

	return rate > 0 and math.random() * 100 < rate
end

---Random reaction slop in seconds that grows as a rate drops below 100.
---@param rate number 0 to 100
---@param maximum number Slop at 0%.
---@return number
function CompLarper.slop(rate, maximum)
	return (1 - math.clamp(rate, 0, 100) / 100) * maximum * math.random()
end

---How close an enemy will be by the time their swing lands, given how fast they close in.
---@param enemyRoot BasePart
---@param myRoot BasePart
---@return number
function CompLarper.reachDistance(enemyRoot, myRoot)
	local offset = myRoot.Position - enemyRoot.Position
	local distance = offset.Magnitude
	if not Settings.blockPredict or distance < 0.1 then
		return distance
	end

	-- Closing speed along the line between us; dashing in with an M1 makes the range grow.
	local relative = (enemyRoot.AssemblyLinearVelocity - myRoot.AssemblyLinearVelocity) * Vector3.new(1, 0, 1)
	local closing = relative:Dot(offset.Unit)
	if closing <= 4 then
		return distance
	end

	return distance - math.min(closing * Settings.blockApproach, 16)
end

---Extra block time that covers the half ping the server is ahead of the animation we see.
---@return number
function CompLarper.pingTail()
	if not Settings.blockPingTail then
		return 0
	end

	return getLead() * 0.5
end

-- What the script has learned about our own timing; survives re-executes like the timings.
CompLarper.tune = shared.CompLarperTune or {
	blockBonus = 0,
	blockClean = 0,
	late = 0,
	catchBonus = 0,
	catchClean = 0,
	catchHits = 0,
	catchWhiffs = 0,
}
shared.CompLarperTune = CompLarper.tune

---Read one tuned timing bonus, or zero while Auto Tune is off.
---@param key string
---@return number
function CompLarper.tuneValue(key)
	return Settings.autoTune and CompLarper.tune[key] or 0
end

---Learn from a block: a hit that got through unblocked moves the block earlier, clean blocks relax it.
---@param late boolean
function CompLarper.tuneBlock(late)
	local tune = CompLarper.tune
	if late then
		tune.blockBonus = math.min(tune.blockBonus + 0.015, 0.12)
		tune.blockClean = 0
		tune.late += 1
		return
	end

	tune.blockClean += 1
	if tune.blockClean >= 8 then
		tune.blockClean = 0
		tune.blockBonus = math.max(tune.blockBonus - 0.005, 0)
	end
end

---Forget everything learned about our timing.
function CompLarper.resetTune()
	for key in pairs(CompLarper.tune) do
		CompLarper.tune[key] = 0
	end
end

-- Timings per animation and the timing log survive re-executes.
CompLarper.timings = shared.CompLarperTimings or {}
shared.CompLarperTimings = CompLarper.timings
CompLarper.timingLog = {}

---Add a line to the timing log.
---@param text string
function CompLarper.timeLog(text)
	table.insert(CompLarper.timingLog, string.format("%6.2f  %s", os.clock() % 1000, text))
	if #CompLarper.timingLog > 80 then
		table.remove(CompLarper.timingLog, 1)
	end
end

---Record a seen enemy animation in the timings table.
---@param ctx table
---@return string
function CompLarper.noteTiming(ctx)
	local key = ctx.id or ("name:" .. ctx.track.Name)
	local row = CompLarper.timings[key]
	if not row then
		row = { seen = 0 }
		CompLarper.timings[key] = row
	end

	row.id = ctx.id
	row.name = ctx.track.Name
	row.kind = ctx.kind
	row.length = ctx.track.Length
	row.moveKey = ctx.id or "0"
	row.lastAt = os.clock()
	row.seen += 1

	CompLarper.timeLog(string.format("%s %s len %.2fs d=%d", ctx.kind, ctx.id or ctx.track.Name, ctx.track.Length, ctx.distance))
	return key
end

---Text for the animation timings list: length, learned hit frame and our block timing.
---@return string
function CompLarper.timingText()
	local rows = {}
	for _, row in pairs(CompLarper.timings) do
		table.insert(rows, row)
	end

	table.sort(rows, function(a, b)
		return (a.lastAt or 0) > (b.lastAt or 0)
	end)

	local lines = {}
	for index = 1, math.min(#rows, 30) do
		local row = rows[index]
		local data = moveData[row.moveKey]
		local hit = data and data.hit and string.format("%.2fs x%d", data.hit, data.hits) or "-"
		local block = row.blockAt and string.format("%.2fs", row.blockAt) or "-"
		table.insert(lines, string.format("%-7s %-11s len %.2fs hit %s block %s seen %d", row.kind, (row.id or row.name):sub(1, 11), row.length or 0, hit, block, row.seen))
	end

	return #lines > 0 and table.concat(lines, "\n") or "No animations seen yet"
end

---Text for the timing logger: the latest lines.
---@return string
function CompLarper.timingLogText()
	local log = CompLarper.timingLog
	if #log == 0 then
		return "Nothing logged yet"
	end

	return table.concat(log, "\n", math.max(#log - 24, 1), #log)
end

---Record an event while a lab test is running.
---@param name string
---@param data table?
local function labEvent(name, data)
	if labRun then
		table.insert(labRun.events, { name = name, t = os.clock() - labRun.t0, data = data or {} })
	end
end

---Get our character, root and humanoid.
---@return Model?, BasePart?, Humanoid?
local function getMe()
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return character, root, humanoid
end

---Check whether a character belongs to a friend.
---@param character Model
---@return boolean
local function isFriend(character)
	local player = playersService:GetPlayerFromCharacter(character)
	if not player then
		return false
	end

	if friendCache[player.UserId] == nil then
		friendCache[player.UserId] = false
		task.spawn(function()
			local ok, result = pcall(function()
				return localPlayer:IsFriendsWith(player.UserId)
			end)
			friendCache[player.UserId] = ok and result == true
		end)
	end

	return friendCache[player.UserId] == true
end

---Check whether a character is whitelisted or a skipped friend.
---@param character Model
---@return boolean
local function isIgnored(character)
	local player = playersService:GetPlayerFromCharacter(character)
	if player and Settings["wl_" .. player.Name] then
		return true
	end

	return Settings.friendCheck and isFriend(character)
end

---Get the character's input remote that the game's own controls fire.
---@return RemoteEvent?
local function getRemote()
	local character = localPlayer.Character
	if remoteCache and remoteCache.Parent and character and remoteCache:IsDescendantOf(character) then
		return remoteCache
	end

	remoteCache = nil
	local found = character and character:FindFirstChild("Communicate", true)
	if found and found:IsA("RemoteEvent") then
		remoteCache = found
	end

	return remoteCache
end

---Fire the game's own listeners of an input signal with a synthetic input.
---@param signal RBXScriptSignal
---@param inputType Enum.UserInputType
---@param state Enum.UserInputState
---@return boolean
local function fireInputListeners(signal, inputType, state)
	if not getconnections then
		return false
	end

	local fakeInput = {
		UserInputType = inputType,
		UserInputState = state,
		KeyCode = Enum.KeyCode.Unknown,
		Position = Vector3.zero,
		Delta = Vector3.zero,
		IsModifierKeyDown = function()
			return false
		end,
	}

	local fired = 0
	for _, connection in ipairs(getconnections(signal)) do
		local callback = connection.Function
		-- Engine connections have no Lua function; skip them and our own.
		if callback and not (isexecutorclosure and isexecutorclosure(callback)) then
			fired += 1
			task.spawn(function()
				pcall(function()
					connection:Fire(fakeInput, false)
				end)
			end)
		end
	end

	return fired > 0
end

---Find an on-screen M1 button.
---@return GuiButton?
local function findM1Button()
	if m1ButtonCache and m1ButtonCache.Parent then
		return m1ButtonCache
	end

	for _, descendant in ipairs(playerGui:GetDescendants()) do
		if descendant:IsA("GuiButton") then
			local name = descendant.Name:lower()
			if name == "m1" or name:find("attack", 1, true) or name:find("click", 1, true) then
				m1ButtonCache = descendant
				return descendant
			end
		end
	end

	return nil
end

---Fire the signals of a gui button the way a tap would.
---@param button GuiButton
---@param down boolean
local function pressButton(button, down)
	local names = down and { "MouseButton1Down", "InputBegan", "Activated", "MouseButton1Click" } or { "MouseButton1Up", "InputEnded" }
	for _, signalName in ipairs(names) do
		for _, connection in ipairs(getconnections(button[signalName])) do
			task.spawn(function()
				pcall(function()
					connection:Fire({
						UserInputType = Enum.UserInputType.Touch,
						UserInputState = down and Enum.UserInputState.Begin or Enum.UserInputState.End,
						KeyCode = Enum.KeyCode.Unknown,
						Position = Vector3.zero,
					})
				end)
			end)
		end
	end
end

---Send an M1 with a specific method.
---@param method string
---@param reason string?
---@return boolean
local function sendM1(method, reason)
	CompLarper.lastM1At = os.clock()
	local tag = string.format("%s (%s)", method, reason or "?")

	if method == "Remote+Mobile" or method == "Remote" then
		local remote = getRemote()
		if not remote then
			log("M1 FAILED: no Communicate remote " .. tag)
			return false
		end

		local mobile = method == "Remote+Mobile"
		remote:FireServer(mobile and { Goal = "LeftClick", Mobile = true } or { Goal = "LeftClick" })
		task.delay(0.06, function()
			local current = getRemote()
			if current then
				current:FireServer(mobile and { Goal = "LeftClickRelease", Mobile = true } or { Goal = "LeftClickRelease" })
			end
		end)
	elseif method == "Signal" then
		if not fireInputListeners(userInputService.InputBegan, Enum.UserInputType.MouseButton1, Enum.UserInputState.Begin) then
			log("M1 FAILED: no input listeners " .. tag)
			return false
		end

		task.delay(0.06, function()
			fireInputListeners(userInputService.InputEnded, Enum.UserInputType.MouseButton1, Enum.UserInputState.End)
		end)
	else
		local button = getconnections and findM1Button()
		if not button then
			log("M1 FAILED: no M1 button found " .. tag)
			return false
		end

		pressButton(button, true)
		task.delay(0.06, function()
			pressButton(button, false)
		end)
	end

	log("M1 sent via " .. tag)
	return true
end

---Send an M1 with the selected method.
---@param reason string?
---@return boolean
local function clickM1(reason)
	if labRun then
		labEvent("M1", { reason = reason })
		if Settings.labDryRun then
			log("M1 (dry run) " .. tostring(reason))
			return true
		end
	end

	local sent = sendM1(Settings.m1Method, reason)
	if sent then
		CompLarper.stats.m1s += 1
	end

	return sent
end

---Keep block held for at least a duration; overlapping requests extend it.
---@param duration number
---@return boolean
local function requestBlock(duration)
	if labRun then
		labEvent("BLOCK", { duration = duration })
		if Settings.labDryRun then
			return true
		end
	end

	if not getRemote() then
		log("block FAILED: no Communicate remote")
		return false
	end

	blockUntil = math.max(blockUntil, os.clock() + duration)
	blockHoldUntil = blockUntil
	return true
end

---Start holding block until releaseBlock is called.
---@return boolean
local function holdBlock()
	if labRun then
		labEvent("HOLD")
		if Settings.labDryRun then
			return true
		end
	end

	if not getRemote() then
		log("block hold FAILED: no Communicate remote")
		return false
	end

	heldBlocks += 1
	return true
end

---Let go of one held block.
local function releaseBlock()
	if labRun then
		labEvent("RELEASE")
	end

	heldBlocks = math.max(heldBlocks - 1, 0)
end

---Hold block for a duration, defaulting to the Hold Time setting.
---@param duration number?
---@return boolean
local function pressBlock(duration)
	return requestBlock(duration or Settings.blockHold)
end

---Press or release the block key so it matches what has been requested.
function CompLarper.updateBlockController()
	local now = os.clock()
	local want = now < blockUntil or heldBlocks > 0
	if heldBlocks > 0 then
		blockHoldUntil = now + 0.2
	end

	if want == blockDown then
		return
	end

	local remote = getRemote()
	if not remote then
		blockDown = false
		return
	end

	blockDown = want
	CompLarper.blockPressedAt = now
	remote:FireServer({ Goal = want and "KeyPress" or "KeyRelease", Key = BLOCK_KEY })
	if want then
		CompLarper.stats.blocks += 1
		log("block down")
	end
end

---Check the game's cooldown display for a move or dash.
---@param name string
---@return boolean
local function isOnCooldown(name)
	local bar = playerGui:FindFirstChild("Bar")
	local magic = bar and bar:FindFirstChild("MagicHealth")
	local cooldowns = magic and magic:FindFirstChild("cdholder")
	local entry = cooldowns and cooldowns:FindFirstChild(name, true)
	local template = entry and entry:FindFirstChild("template")
	local fill = template and template:FindFirstChild("Fill")

	return fill ~= nil and fill.Size.Y.Scale > 0.01
end

---Hold block and dash away to dodge a move.
---@return boolean
function CompLarper.pressEvasive()
	local now = os.clock()
	if now < evasiveLockedUntil or not CompLarper.roll(Settings.evasiveChance) then
		return false
	end

	local remote = getRemote()
	if not remote then
		log("evasive FAILED: no Communicate remote")
		return false
	end

	evasiveLockedUntil = now + 1
	requestBlock(0.4)
	task.delay(0.04, function()
		local current = getRemote()
		if current then
			current:FireServer({ Dash = EVASIVE_KEYS[Settings.evasiveDirection], Key = Enum.KeyCode.Q, Goal = "KeyPress" })
		end
	end)

	log("evasive sent (" .. Settings.evasiveDirection .. ")")
	return true
end

---Check whether we are ragdolled or knocked down.
---@param character Model
---@param humanoid Humanoid
---@return boolean
local function isRagdolled(character, humanoid)
	if character:FindFirstChild("Ragdoll") or character:GetAttribute("Ragdoll") then
		return true
	end

	return REACTION_STATES[humanoid:GetState()] == true
end

---Spam dash while ragdolled so the ragdoll gets cancelled.
function CompLarper.updateEvasive()
	local character, _, humanoid = getMe()
	local active = Settings.autoEvasive and Settings.evasiveMode ~= "Consec"
	if not active or not character or not humanoid or humanoid.Health <= 0 or not isRagdolled(character, humanoid) then
		ragdollSince = nil
		return
	end

	local now = os.clock()
	if not ragdollSince then
		ragdollSince = now
		CompLarper.ragdollSkip = not CompLarper.roll(Settings.evasiveChance)
		log("ragdolled: spamming dash")
	end

	-- Stop after a while so a long knockdown does not spam forever.
	if CompLarper.ragdollSkip or now - ragdollSince > 4 or now < nextEvasiveAt then
		return
	end

	local remote = getRemote()
	if not remote then
		return
	end

	nextEvasiveAt = now + Settings.evasiveRate
	if Settings.evasiveBlock then
		requestBlock(0.15)
	end
	remote:FireServer({ Dash = EVASIVE_KEYS[Settings.evasiveDirection], Key = Enum.KeyCode.Q, Goal = "KeyPress" })
end

---Get the numeric asset id of an animation track.
---@param track AnimationTrack
---@return string?
local function getTrackId(track)
	local animation = track.Animation
	local id = animation and animation.AnimationId
	return id and id:match("%d+")
end

---Decide whether an animation track just started a new play.
---Games replay one track object, so a seen track can still start again.
---@param seen table
---@param times table
---@param track AnimationTrack
---@param fromEvent boolean
---@return boolean
local function isNewPlay(seen, times, track, fromEvent)
	local now = os.clock()
	local seenAt = seen[track]
	local position = track.TimePosition
	local previous = times[track]
	times[track] = position

	if not seenAt then
		seen[track] = now
		return fromEvent or position <= 0.35
	end

	if fromEvent then
		-- The poll and the event can report the same play a frame apart.
		if now - seenAt < 0.05 then
			return false
		end

		seen[track] = now
		return true
	end

	-- Polled: the track restarted if its time went backwards.
	if previous and position < previous - 0.05 and track.IsPlaying then
		seen[track] = now
		return position <= 0.35
	end

	return false
end

---Check whether a character is mid counter.
---@param character Model
---@return boolean
local function isCountering(character)
	for _, name in ipairs(COUNTER_NAMES) do
		if character:FindFirstChild(name) then
			return true
		end
	end

	return false
end

---Check whether a character looks like it is blocking.
---@param character Model
---@return boolean
local function isBlocking(character)
	if character:GetAttribute("Blocking") or character:FindFirstChild("Blocking") then
		return true
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return false
	end

	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		if track.Name:lower():find("block", 1, true) and track.WeightCurrent > 0.1 then
			return true
		end
	end

	return false
end

---While block should be held, make sure the game still has it held.
---The game can drop block on its own when the screen is touched, so press it again.
function CompLarper.resyncBlock()
	if not blockDown then
		return
	end

	local now = os.clock()
	local character = localPlayer.Character
	if not character then
		return
	end

	local holding = isBlocking(character)
	if holding then
		-- The block signal works for us, so a missing one later means it was dropped.
		CompLarper.blockSignal = true
		return
	end

	if not CompLarper.blockSignal or now - (CompLarper.blockPressedAt or 0) < 0.2 then
		return
	end

	local remote = getRemote()
	if remote then
		CompLarper.blockPressedAt = now
		remote:FireServer({ Goal = "KeyPress", Key = BLOCK_KEY })
		log("block resync: pressed again")
	end
end

---Remove the orientation constraint used by the lock.
local function releaseAlign()
	if alignOrientation then
		alignOrientation:Destroy()
		alignOrientation = nil
	end

	if alignAttachment then
		alignAttachment:Destroy()
		alignAttachment = nil
	end
end

---Get the orientation constraint, creating it if needed.
---@param myRoot BasePart
---@return AlignOrientation
function CompLarper.getAlign(myRoot)
	if alignOrientation and alignOrientation.Parent == myRoot and alignAttachment and alignAttachment.Parent == myRoot then
		return alignOrientation
	end

	releaseAlign()
	alignAttachment = newInstance("Attachment", { Name = "CompLarperAlign" }, myRoot)
	alignOrientation = newInstance("AlignOrientation", {
		Mode = Enum.OrientationAlignmentMode.OneAttachment,
		Attachment0 = alignAttachment,
		RigidityEnabled = false,
		MaxTorque = 1e9,
		MaxAngularVelocity = math.huge,
		Responsiveness = 80,
	}, myRoot)

	return alignOrientation
end

---Release the character lock and give rotation back to the game.
local function stopLock()
	releaseAlign()

	if not lockState then
		return
	end

	local humanoid = lockState.humanoid
	if humanoid and humanoid.Parent and lockState.autoRotate ~= nil then
		humanoid.AutoRotate = lockState.autoRotate
	end

	lockState = nil
end

---Lock our character onto a target for the configured time.
---@param targetRoot BasePart
---@param force boolean? Keep locking even when Lock Target is off.
local function startLock(targetRoot, force)
	if lockState then
		lockState.force = force or lockState.force
		lockState.root = targetRoot
		lockState.expires = os.clock() + Settings.catchLock
		return
	end

	local _, _, humanoid = getMe()
	lockState = {
		force = force,
		root = targetRoot,
		expires = os.clock() + Settings.catchLock,
		humanoid = humanoid,
		autoRotate = humanoid and humanoid.AutoRotate,
	}

	-- Stop the game turning the character back while locked.
	if humanoid then
		humanoid.AutoRotate = false
	end
end

---Turn the character at the target's predicted position.
---@param myRoot BasePart
---@param snap boolean
local function updateLock(myRoot, snap)
	if not lockState then
		return
	end

	if (not Settings.catchFace and not lockState.force) or os.clock() > lockState.expires or not lockState.root.Parent then
		return stopLock()
	end

	-- Aim where the target will be once our input reaches the server.
	local lead = (Settings.catchPing and getLead() or 0) + 0.03
	local predicted = lockState.root.Position + lockState.root.AssemblyLinearVelocity * lead
	local direction = (predicted - myRoot.Position) * Vector3.new(1, 0, 1)
	if direction.Magnitude < 0.1 then
		return
	end

	local goal = CFrame.lookAt(myRoot.Position, myRoot.Position + direction)
	if snap then
		myRoot.CFrame = goal
	end

	-- A constraint turns us without rewriting position, so walking still works.
	CompLarper.getAlign(myRoot).CFrame = goal
end

---Keep the character lock tracking its target every frame.
function CompLarper.updateLockFrame()
	local _, myRoot = getMe()
	if not myRoot then
		return stopLock()
	end

	-- The tech turns the character itself.
	if not techBusy then
		updateLock(myRoot, false)
	end
end

---Stretch a box adornment into a line between two world positions.
---@param adornment BoxHandleAdornment
---@param myRoot BasePart
---@param startPosition Vector3
---@param endPosition Vector3
local function setLine(adornment, myRoot, startPosition, endPosition)
	local length = (endPosition - startPosition).Magnitude
	if length < 0.05 then
		adornment.Visible = false
		return
	end

	adornment.Visible = true
	adornment.Adornee = myRoot
	adornment.Size = Vector3.new(adornment.Size.X, adornment.Size.Y, length)
	adornment.CFrame = myRoot.CFrame:ToObjectSpace(CFrame.lookAt((startPosition + endPosition) / 2, endPosition))
end

---Build the timing rings, line and card for a tracked dash.
---@param entry table
---@param myRoot BasePart
function CompLarper.createVisual(entry, myRoot)
	local flat = CFrame.new(0, -2.9, 0) * CFrame.Angles(math.rad(90), 0, 0)

	local target = newInstance("CylinderHandleAdornment", {
		Adornee = entry.root,
		Height = 0.12,
		Radius = 2.6,
		InnerRadius = 2.2,
		CFrame = flat,
		Color3 = COLORS.accent,
		Transparency = 0.35,
		AlwaysOnTop = true,
		ZIndex = 1,
	}, holder)

	local ring = newInstance("CylinderHandleAdornment", {
		Adornee = entry.root,
		Height = 0.12,
		Radius = 7,
		InnerRadius = 6.65,
		CFrame = flat,
		Color3 = COLORS.accentDark,
		Transparency = 0.1,
		AlwaysOnTop = true,
		ZIndex = 2,
	}, holder)

	local baseLine = newInstance("BoxHandleAdornment", {
		Adornee = myRoot,
		Size = Vector3.new(0.2, 0.05, 1),
		Color3 = COLORS.accentDark,
		Transparency = 0.55,
		AlwaysOnTop = true,
		ZIndex = 1,
	}, holder)

	local progressLine = newInstance("BoxHandleAdornment", {
		Adornee = myRoot,
		Size = Vector3.new(0.3, 0.08, 1),
		Color3 = COLORS.accent,
		Transparency = 0.05,
		AlwaysOnTop = true,
		ZIndex = 3,
	}, holder)

	local billboard = newInstance("BillboardGui", {
		Adornee = entry.root,
		Size = UDim2.fromOffset(170, 44),
		StudsOffset = Vector3.new(0, 4.2, 0),
		AlwaysOnTop = true,
	}, holder)

	local card = newInstance("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(10, 10, 10),
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
	}, billboard)
	newInstance("UICorner", { CornerRadius = UDim.new(1, 0) }, card)
	local stroke = newInstance("UIStroke", { Color = COLORS.accent, Transparency = 0.3, Thickness = 1.5 }, card)

	local label = newInstance("TextLabel", {
		Position = UDim2.fromOffset(0, 5),
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
	}, card)

	local track = newInstance("Frame", {
		Position = UDim2.new(0.1, 0, 0, 30),
		Size = UDim2.new(0.8, 0, 0, 6),
		BackgroundColor3 = COLORS.off,
		BorderSizePixel = 0,
	}, card)
	newInstance("UICorner", { CornerRadius = UDim.new(1, 0) }, track)

	local fill = newInstance("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = COLORS.accent,
		BorderSizePixel = 0,
	}, track)
	newInstance("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)

	entry.visual = {
		baseLine = baseLine,
		progressLine = progressLine,
		target = target,
		ring = ring,
		billboard = billboard,
		stroke = stroke,
		label = label,
		fill = fill,
	}
end

---Update the rings, line and card for the time left until the M1.
---@param entry table
---@param remaining number
---@param myRoot BasePart
function CompLarper.updateVisual(entry, remaining, myRoot)
	local visual = entry.visual
	local alpha = math.clamp(remaining / math.max(entry.delay or 0.2, 0.01), 0, 1)
	local counter = entry.countering
	local now = remaining <= 0.04 and not counter
	local radius = 2.6 + (7 - 2.6) * alpha
	local color = counter and COLORS.bad or (now and COLORS.now or COLORS.accent)

	-- Inner radius first so it never exceeds the radius while shrinking.
	visual.ring.InnerRadius = math.max(radius - 0.35, 0)
	visual.ring.Radius = radius
	visual.ring.Color3 = counter and COLORS.bad or (now and COLORS.now or COLORS.accentDark)

	visual.target.InnerRadius = now and 0 or 2.2
	visual.target.Color3 = color
	visual.target.Transparency = now and 0.15 or 0.35

	visual.stroke.Color = color
	visual.fill.BackgroundColor3 = color
	visual.fill.Size = UDim2.fromScale(1 - alpha, 1)
	visual.label.TextColor3 = counter and COLORS.bad or (now and COLORS.now or COLORS.text)
	if counter then
		visual.label.Text = string.format("%s  COUNTER", entry.kind)
	elseif now then
		visual.label.Text = string.format("%s  M1 NOW", entry.kind)
	else
		visual.label.Text = string.format("%s  M1 in %.2fs", entry.kind, remaining)
	end

	-- Ground line from us to them; the bright part fills as the M1 window nears.
	local ground = Vector3.new(0, -2.9, 0)
	local startPosition = myRoot.Position + ground
	local endPosition = entry.root.Position + ground
	local progress = startPosition:Lerp(endPosition, 1 - alpha)

	setLine(visual.baseLine, myRoot, startPosition, endPosition)
	setLine(visual.progressLine, myRoot, startPosition, progress)
	visual.baseLine.Color3 = counter and COLORS.bad or (now and COLORS.now or COLORS.accentDark)
	visual.progressLine.Color3 = color
end

---Destroy the visual of a tracked dash.
---@param entry table
local function destroyVisual(entry)
	local visual = entry.visual
	if not visual then
		return
	end

	visual.baseLine:Destroy()
	visual.progressLine:Destroy()
	visual.target:Destroy()
	visual.ring:Destroy()
	visual.billboard:Destroy()
	entry.visual = nil
end

---Check whether an animation track has finished.
---@param track AnimationTrack
---@param elapsed number
---@return boolean
local function trackEnded(track, elapsed)
	if not track.IsPlaying then
		return true
	end

	local length = track.Length
	if length > 0 and elapsed > length + 0.5 then
		return true
	end

	return elapsed > 6
end

---Hold block while a front dash is aimed at us and about to arrive, let go if it veers off.
---@param entry table
---@param myRoot BasePart
function CompLarper.updateFront(entry, myRoot)
	local now = os.clock()
	local offset = (myRoot.Position - entry.root.Position) * Vector3.new(1, 0, 1)
	local distance = offset.Magnitude
	local look = entry.root.CFrame.LookVector * Vector3.new(1, 0, 1)

	-- Aimed means we sit inside the lane their dash runs down.
	local aimed = distance < 6
	if not aimed and look.Magnitude > 0.1 and distance > 0.1 then
		local along = look.Unit:Dot(offset)
		local lateral = math.sqrt(math.max(distance * distance - along * along, 0))
		aimed = along > 0 and lateral <= Settings.frontLane
	end

	if aimed then
		entry.aimedAt = now
	end

	-- Closing speed over a short window, other players only update a few times a second.
	local history = entry.history
	if not history then
		history = {}
		entry.history = history
	end

	table.insert(history, { t = now, distance = distance })
	while #history > 2 and now - history[1].t > 0.15 do
		table.remove(history, 1)
	end

	local closing = 0
	local oldest = history[1]
	if oldest and now - oldest.t >= 0.03 then
		closing = (oldest.distance - distance) / (now - oldest.t)
	end

	if aimed then
		entry.peakSpeed = math.max(entry.peakSpeed or 0, closing)
	end

	-- Seconds until the dash is inside hit range; assume a fast dash until one is measured.
	local speed = math.max(closing, dashSpeeds.FRONT or 0, 40)
	local eta = math.max(distance - Settings.predictReach, 0) / speed

	if not entry.holding then
		if entry.rolled and aimed and eta <= getLead() + Settings.frontLead - entry.slop and holdBlock() then
			entry.holding = true

			-- Face them so the block covers the hit.
			if Settings.blockFace then
				startLock(entry.root, true)
				updateLock(myRoot, true)
			end

			log(string.format("front dash: holding block (arrives in %.2fs)", eta))
			CompLarper.timeLog(string.format("front dash block, arrives in %.2fs", eta))
		end
	elseif now - (entry.aimedAt or 0) > 0.25 then
		entry.holding = false
		releaseBlock()
		log("front dash: veered off, block released")
	end
end

---Release held blocks and M1 when a front dash ends close to us.
---@param entry table
---@param silent boolean?
---Check whether an enemy is in the middle of a move at us right now.
---@param root BasePart
---@return boolean
function CompLarper.enemySwinging(root)
	local now = os.clock()
	for _, entry in pairs(moves) do
		if entry.root == root and entry.threat and now - entry.startedAt <= math.min(entry.length or 0.6, 1.5) + 0.15 then
			return true
		end
	end

	return false
end

function CompLarper.onDashEnded(entry, silent)
	if entry.holding then
		entry.holding = false

		-- Keep blocking a moment longer: the M1 usually comes right after the dash.
		if not silent then
			requestBlock(Settings.frontTail)
		end
		releaseBlock()
	end

	if silent or entry.kind ~= "FRONT" or not Settings.frontM1 or not entry.rolled or not entry.root.Parent then
		return
	end

	local _, myRoot = getMe()
	if not myRoot or (entry.root.Position - myRoot.Position).Magnitude > Settings.frontM1Range then
		return
	end

	if Settings.counterBait and isCountering(entry.root.Parent) then
		return
	end

	if Settings.catchFace then
		startLock(entry.root, true)
		updateLock(myRoot, true)
	end
	clickM1("front dash end")
end

---Remove a tracked dash and its visual.
---@param track AnimationTrack
---@param silent boolean? Skip the end-of-dash M1.
local function untrackDash(track, silent)
	local entry = dashes[track]
	if entry then
		destroyVisual(entry)

		-- Remember how fast this kind of dash really is.
		local peak = entry.peakSpeed or 0
		if not silent and peak > 20 and peak < 200 then
			local previous = dashSpeeds[entry.kind]
			dashSpeeds[entry.kind] = previous and (previous * 0.7 + peak * 0.3) or peak
		end

		CompLarper.onDashEnded(entry, silent)
	end
	dashes[track] = nil
end

---Start tracking a dash in range.
---@param ctx table
local function onDashTrack(ctx)
	local kind = ctx.kind
	local enabled, range
	if kind == "BACK" then
		enabled, range = Settings.bdcCatch, Settings.bdcRange
	elseif kind == "FRONT" then
		enabled, range = Settings.autoBlock and Settings.frontBlock, Settings.frontRange
	else
		enabled = Settings.catchEnabled or Settings.catchVisual or Settings.catchFace or Settings.dashPredict
		range = math.max(Settings.catchRange, Settings.dashPredict and Settings.predictRange or 0)
	end

	if not enabled or ctx.distance > range then
		return
	end

	-- A backdash cancel is a move followed right away by a back dash. The move
	-- can register on either side of the dash animation, so check both orders.
	local cancel = false
	local cancelFrom = nil
	if kind == "BACK" then
		local now = os.clock()
		local swing = Bot.swings[ctx.root]
		if swing and now - swing.at <= math.min(swing.length, 5) + Settings.bdcWindow then
			cancel = true
			cancelFrom = swing.kind
		end

		if labRun ~= nil and ctx.character == labDummy then
			cancel = true
		end

		if not cancel then
			-- Their move may still be about to play: wait for it.
			ctx.seenAt = ctx.seenAt or now
			Bot.backs[ctx.root] = ctx
			return
		end

		Bot.backs[ctx.root] = nil
		CompLarper.timeLog(string.format("backdash cancel from %s, d=%d", cancelFrom or "lab", ctx.distance))
	end

	local entry = {
		root = ctx.root,
		kind = kind,
		range = range,
		startedAt = ctx.seenAt or os.clock(),
		t0 = ctx.t0,
		fired = false,
		bdc = cancel,
		bdcFrom = cancelFrom,
	}

	-- The rate decides how often we react and how late we are when we do.
	local rate = (kind == "BACK" and Settings.bdcRate) or (kind == "FRONT" and Settings.frontRate) or Settings.catchRate
	entry.rolled = CompLarper.roll(rate)
	entry.slop = CompLarper.slop(rate, 0.1)
	entry.notBefore = entry.startedAt + entry.slop

	if dashes[ctx.track] then
		untrackDash(ctx.track, true)
	end
	dashes[ctx.track] = entry

	-- A dash we saw coming starts with the predictor already armed.
	local armed = Bot.armed
	entry.armed = Settings.dashAnticipate and armed ~= nil and armed.root == ctx.root and os.clock() < armed.untilAt
	if kind == "RIGHT" or kind == "LEFT" then
		Bot.noteSideDash(ctx.root)
	end

	if kind == "FRONT" then
		-- Judge the dash right away, the per frame update keeps watching it.
		local _, myRoot = getMe()
		if myRoot then
			CompLarper.updateFront(entry, myRoot)
		end
	elseif Settings.catchFace then
		startLock(ctx.root)
	end

	-- Already inside reach: M1 now instead of waiting for the next frame.
	if kind ~= "FRONT" and Settings.catchSmart and entry.rolled and entry.slop < 0.02 then
		local reach = kind == "BACK" and Settings.bdcReach or Settings.catchReach
		local autoM1 = (kind == "BACK" and Settings.bdcCatch) or (kind ~= "BACK" and Settings.catchEnabled)
		local flat = Vector3.new(ctx.offset.X, 0, ctx.offset.Z).Magnitude
		local _, myRoot = getMe()

		-- A cancel moves away from us, so judge where they will be when the M1 lands.
		if kind == "BACK" then
			flat += (dashSpeeds.BACK or Settings.catchSpeed) * math.clamp(getLead() + Settings.catchOffset, 0, 0.4)
		end

		if autoM1 and myRoot and flat <= reach + (entry.armed and 2 or 0) and not (Settings.counterBait and isCountering(ctx.character)) and not (Settings.catchSkipBlock and kind ~= "BACK" and isBlocking(ctx.character)) then
			entry.fired = true
			entry.shots = 1
			entry.firedAt = os.clock()
			if Settings.catchFace then
				updateLock(myRoot, true)
			end
			clickM1(string.format("%s dash d=%d (instant)", kind, flat))
			CompLarper.timeLog(string.format("%s M1 sent instantly, d=%.1f", entry.bdc and "BDC" or kind, flat))
		end
	end
end

-- Position samples per enemy root, used to see a back dash by movement alone.
CompLarper.motion = setmetatable({}, { __mode = "k" })

---A backdash cancel can cut the back dash animation, leaving only the move playing.
---So also watch enemies that just swung: a fast move backwards right after counts as the cancel.
function CompLarper.watchBackMotion()
	if not Settings.bdcCatch then
		return
	end

	local _, myRoot = getMe()
	if not myRoot then
		return
	end

	local now = os.clock()
	for root, swing in pairs(Bot.swings) do
		local window = math.min(swing.length, 5) + Settings.bdcWindow
		if not root.Parent or now - swing.at > window then
			continue
		end

		-- Sample their position, keeping about a fifth of a second.
		local history = CompLarper.motion[root]
		if not history then
			history = {}
			CompLarper.motion[root] = history
		end

		table.insert(history, { t = now, position = root.Position })
		while #history > 2 and now - history[1].t > 0.2 do
			table.remove(history, 1)
		end

		if swing.motionDone or #history < 2 then
			continue
		end

		local oldest = history[1]
		local dt = now - oldest.t
		if dt < 0.05 then
			continue
		end

		local velocity = (root.Position - oldest.position) / dt
		local reported = root.AssemblyLinearVelocity
		if reported.Magnitude > velocity.Magnitude then
			velocity = reported
		end

		local flatVelocity = Vector3.new(velocity.X, 0, velocity.Z)
		local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
		local minimum = math.max((dashSpeeds.BACK or 60) * 0.55, 28)
		if flatVelocity.Magnitude < minimum or look.Magnitude < 0.1 then
			continue
		end

		-- A back dash goes against the way they face; knockback from our own hits does not count.
		local character = root.Parent
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local backwards = flatVelocity.Unit:Dot(look.Unit) <= -0.6
		local hurt = humanoid and now - (enemyHurtAt[humanoid] or 0) < 0.5
		if not backwards or hurt or not humanoid or humanoid.Health <= 0 or character:FindFirstChild("Ragdoll") then
			continue
		end

		-- A real back dash track for this enemy already covers it.
		local covered = false
		for _, entry in pairs(dashes) do
			if entry.root == root and entry.kind == "BACK" and now - entry.startedAt < 0.8 then
				covered = true
				break
			end
		end

		swing.motionDone = true
		if covered then
			continue
		end

		local offset = myRoot.Position - root.Position
		onDashTrack({
			character = character,
			root = root,
			humanoid = humanoid,
			track = { IsPlaying = true, Length = 0.45, Speed = 1, Name = "BDC motion" },
			kind = "BACK",
			offset = offset,
			distance = offset.Magnitude,
			t0 = 0,
			seenAt = now,
		})
	end
end

-- Front dashes seen by movement, so one is only reported once.
CompLarper.frontSeen = setmetatable({}, { __mode = "k" })
CompLarper.frontMotion = setmetatable({}, { __mode = "k" })

---A front dash is spotted by movement when its animation id is not known:
---an enemy suddenly moving fast straight at us the way they face.
function CompLarper.watchFrontMotion()
	if not (Settings.autoBlock and Settings.frontBlock) then
		return
	end

	local myCharacter, myRoot = getMe()
	if not myRoot then
		return
	end

	local now = os.clock()
	local container = workspace:FindFirstChild("Live") or workspace
	for _, character in ipairs(container:GetChildren()) do
		if character == myCharacter or not character:IsA("Model") then
			continue
		end

		local root = character:FindFirstChild("HumanoidRootPart")
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not (root and humanoid and humanoid.Health > 0) then
			continue
		end

		local offset = myRoot.Position - root.Position
		local flatOffset = Vector3.new(offset.X, 0, offset.Z)
		if flatOffset.Magnitude > Settings.frontRange * 1.3 or flatOffset.Magnitude < 3 then
			CompLarper.frontMotion[root] = nil
			continue
		end

		local history = CompLarper.frontMotion[root]
		if not history then
			history = {}
			CompLarper.frontMotion[root] = history
		end

		table.insert(history, { t = now, position = root.Position })
		while #history > 2 and now - history[1].t > 0.2 do
			table.remove(history, 1)
		end

		local oldest = history[1]
		local dt = now - oldest.t
		if dt < 0.05 or now - (CompLarper.frontSeen[root] or 0) < 1.2 then
			continue
		end

		local velocity = (root.Position - oldest.position) / dt
		local reported = root.AssemblyLinearVelocity
		if reported.Magnitude > velocity.Magnitude then
			velocity = reported
		end

		local flatVelocity = Vector3.new(velocity.X, 0, velocity.Z)
		local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
		local minimum = math.max((dashSpeeds.FRONT or 70) * 0.6, 42)
		if flatVelocity.Magnitude < minimum or look.Magnitude < 0.1 then
			continue
		end

		-- Fast, the way they face and toward us; knockback and ragdolls do not qualify.
		local forward = flatVelocity.Unit:Dot(look.Unit) >= 0.7
		local toward = flatVelocity.Unit:Dot(flatOffset.Unit) >= 0.8
		local hurt = now - (enemyHurtAt[humanoid] or 0) < 0.5
		if not forward or not toward or hurt or isRagdolled(character, humanoid) or isIgnored(character) then
			continue
		end

		-- A real front dash track for this enemy already covers it.
		local covered = false
		for _, entry in pairs(dashes) do
			if entry.root == root and entry.kind == "FRONT" and now - entry.startedAt < 1 then
				covered = true
				break
			end
		end

		CompLarper.frontSeen[root] = now
		if covered then
			continue
		end

		CompLarper.timeLog(string.format("front dash seen by movement, d=%d", flatOffset.Magnitude))
		onDashTrack({
			character = character,
			root = root,
			humanoid = humanoid,
			track = { IsPlaying = true, Length = 0.5, Speed = 1, Name = "Front motion" },
			kind = "FRONT",
			offset = offset,
			distance = offset.Magnitude,
			t0 = 0,
			seenAt = now,
		})
	end
end

---Run the dash timing, visuals and auto M1 every frame.
function CompLarper.updateDashes()
	local _, myRoot = getMe()
	if not myRoot then
		for track in pairs(dashes) do
			untrackDash(track, true)
		end
		return
	end

	-- Lead the M1 by half the ping so it lands on time.
	local lead = Settings.catchPing and (getLead() / 2) or 0
	Bot.anticipate(myRoot)

	for track, entry in pairs(dashes) do
		local distance = (entry.root.Position - myRoot.Position).Magnitude
		local elapsed = os.clock() - entry.startedAt + entry.t0
		local ended = not entry.root.Parent or trackEnded(track, elapsed)
		if ended or distance > entry.range * 1.5 then
			if ended and elapsed < 0.1 then
				log("dash track ended instantly; IsPlaying may be unreliable")
			end
			untrackDash(track, not ended)
			continue
		end

		if entry.kind == "FRONT" then
			CompLarper.updateFront(entry, myRoot)
			if entry.holding then
				blockHoldUntil = os.clock() + 0.2

				-- Max hold of 0 means hold until the dash ends.
				if Settings.frontMaxHold > 0 and elapsed > Settings.frontMaxHold then
					entry.holding = false
					releaseBlock()
				end
			end
			continue
		end

		local reach = entry.kind == "BACK" and Settings.bdcReach or Settings.catchReach
		local flatOffset = (entry.root.Position - myRoot.Position) * Vector3.new(1, 0, 1)
		local flatDistance = flatOffset.Magnitude

		-- Estimate how fast they are moving. Other players only update a few times
		-- a second, so measure over a short window instead of frame to frame.
		local now = os.clock()
		local history = entry.history
		if not history then
			history = {}
			entry.history = history
		end

		table.insert(history, { t = now, position = entry.root.Position })
		while #history > 2 and now - history[1].t > 0.18 do
			table.remove(history, 1)
		end

		local velocity = Vector3.zero
		local oldest = history[1]
		if oldest and now - oldest.t >= 0.04 then
			velocity = (entry.root.Position - oldest.position) / (now - oldest.t)
		end

		local reported = entry.root.AssemblyLinearVelocity
		if reported.Magnitude > velocity.Magnitude then
			velocity = reported
		end

		local flatVelocity = Vector3.new(velocity.X, 0, velocity.Z)
		entry.peakSpeed = math.max(entry.peakSpeed or 0, flatVelocity.Magnitude)

		-- Before their speed is measured, assume the dash goes the way the animation says.
		if flatVelocity.Magnitude < 8 and elapsed < 0.3 then
			local cframe = entry.root.CFrame
			local direction = nil
			if entry.kind == "RIGHT" then
				direction = cframe.RightVector
			elseif entry.kind == "LEFT" then
				direction = -cframe.RightVector
			elseif entry.kind == "BACK" then
				direction = -cframe.LookVector
			end

			local flatDirection = direction and Vector3.new(direction.X, 0, direction.Z)
			if flatDirection and flatDirection.Magnitude > 0.1 then
				velocity = flatDirection.Unit * (dashSpeeds[entry.kind] or Settings.catchSpeed)
			end
		end

		-- Dashes run at a constant speed, so trust the measured dash speed over
		-- replicated positions that only update a few times a second.
		local knownSpeed = Settings.catchAccurate and dashSpeeds[entry.kind]
		if knownSpeed and knownSpeed > 10 then
			local measured = Vector3.new(velocity.X, 0, velocity.Z)
			local cframe = entry.root.CFrame
			local facing = (entry.kind == "RIGHT" and cframe.RightVector) or (entry.kind == "LEFT" and -cframe.RightVector) or (entry.kind == "BACK" and -cframe.LookVector) or nil
			local animDirection = facing and Vector3.new(facing.X, 0, facing.Z)

			local direction = nil
			if measured.Magnitude > 8 then
				direction = measured.Unit
			elseif animDirection and animDirection.Magnitude > 0.1 then
				direction = animDirection.Unit
			end

			if direction then
				velocity = direction * (measured.Magnitude * 0.35 + knownSpeed * 0.65)
			end
		end

		-- The animation we see is half a ping old and our M1 takes half a ping to
		-- arrive, so look a full ping ahead, plus the M1's own startup (the offset).
		local lookahead = (Settings.catchPing and getLead() or 0) + Settings.catchOffset + CompLarper.tuneValue("catchBonus") + (Settings.dashPredictor and Settings.predictLead or 0)
		local relativeVelocity = (velocity - myRoot.AssemblyLinearVelocity) * Vector3.new(1, 0, 1)

		-- A dash stops, so never predict movement past its end.
		local duration = track.Length > 0 and track.Length or 0.4
		local travel = math.min(lookahead, math.max(duration - elapsed, 0))
		local predictedDistance = (flatOffset + relativeVelocity * travel).Magnitude
		local sideDash = entry.kind == "RIGHT" or entry.kind == "LEFT"
		local remainingDash = math.max(duration - elapsed, 0)
		local armBonus = entry.armed and 2 or 0

		-- Predictor: walk the whole dash path. M1 if they will be in reach, block if they
		-- will only get near enough to hit us, and send it a ping early.
		if Settings.dashPredictor and Settings.dashPredict and sideDash and not entry.predicted and flatDistance <= Settings.predictRange then
			local canCatch = Settings.catchEnabled and entry.rolled and Bot.pathIntercept(flatOffset, relativeVelocity, remainingDash, reach + armBonus)
			local threat = Bot.pathIntercept(flatOffset, relativeVelocity, remainingDash, Settings.predictReach)
			if threat and not canCatch and threat <= math.max(lookahead, 0) + 0.15 + (entry.armed and 0.1 or 0) then
				entry.predicted = true

				if Settings.blockFace then
					startLock(entry.root, true)
					updateLock(myRoot, true)
				end

				pressBlock(math.max(remainingDash, 0.2) + Settings.predictTail)
				log(string.format("side dash predictor: block in %.2fs", threat))
			end
		end

		-- Side dash prediction for blocking: work out the closest they will come
		-- along the dash, and have block up before they get there. Auto M1 catch
		-- handles side dashes itself when it is on.
		if not Settings.dashPredictor and Settings.dashPredict and (entry.kind == "RIGHT" or entry.kind == "LEFT") and not entry.predicted and not Settings.catchEnabled and flatDistance <= Settings.predictRange then
			local path = relativeVelocity * remainingDash
			local pathLength = path.Magnitude
			local closestAlong = pathLength > 0.1 and math.clamp(-flatOffset:Dot(path) / (pathLength * pathLength), 0, 1) or 0
			local closest = (flatOffset + path * closestAlong).Magnitude

			if flatDistance <= Settings.predictReach or closest <= Settings.predictReach then
				entry.predicted = true

				if Settings.blockFace then
					startLock(entry.root, true)
					updateLock(myRoot, true)
				end

				pressBlock(math.max(remainingDash, 0.2) + Settings.predictTail)
				log(string.format("side dash predicted: block (closest %.1f studs)", closest))
			end
		end

		-- How long until the M1 should go out, for the timing card.
		local closing = flatDistance > 0.1 and -flatOffset:Dot(relativeVelocity) / flatDistance or 0
		local eta = 0
		if flatDistance > reach then
			eta = closing > 1 and math.max((flatDistance - reach) / closing - lookahead, 0) or math.huge
		end

		local delay, remaining
		if Settings.catchSmart then
			if not entry.baseDelay then
				entry.baseDelay = math.clamp(eta < math.huge and eta + lookahead or 0.3, 0.15, 0.6)
			end

			delay = entry.baseDelay
			remaining = eta < math.huge and eta or delay
		else
			delay = Settings.catchDelay
			if entry.kind == "BACK" then
				delay = Settings.bdcDelay
			elseif Settings.catchZones then
				delay = flatDistance <= Settings.catchCloseRange and Settings.catchCloseDelay or Settings.catchFarDelay
			end

			remaining = delay - elapsed
		end
		entry.delay = delay
		entry.countering = Settings.counterBait and isCountering(entry.root.Parent)

		if Settings.catchVisual then
			if not entry.visual then
				CompLarper.createVisual(entry, myRoot)
			end
			CompLarper.updateVisual(entry, remaining, myRoot)
		else
			destroyVisual(entry)
		end

		-- Smart timing fires as soon as they are, or will be when the M1 lands,
		-- inside hit reach. A target already inside reach gets hit at once.
		local autoM1 = ((entry.kind == "BACK" and Settings.bdcCatch) or (entry.kind ~= "BACK" and Settings.catchEnabled)) and entry.rolled and os.clock() >= entry.notBefore
		local timeOk = Settings.catchSmart or remaining <= lead
		local interceptTime = Settings.dashPredictor and Bot.pathIntercept(flatOffset, relativeVelocity, remainingDash, reach + armBonus) or nil
		local inReach = flatDistance <= reach or predictedDistance <= reach or (interceptTime ~= nil and interceptTime <= math.max(lookahead, 0))
		-- Turn toward them a moment early so the M1 is already aimed when it goes out.
		if autoM1 and Settings.catchFace and Settings.catchPreFace and not entry.fired and not entry.faced and remaining <= 0.25 then
			entry.faced = true
			startLock(entry.root, true)
		end

		-- A first M1 that whiffed gets one more try while they are still dashing in reach.
		local retry = Settings.catchRetry and entry.fired and entry.shots == 1 and now - (entry.firedAt or now) >= 0.28 and remainingDash > 0.05
		local guarded = Settings.catchSkipBlock and entry.kind ~= "BACK" and isBlocking(entry.root.Parent)
		if autoM1 and (not entry.fired or retry) and not entry.countering and not guarded and timeOk and inReach then
			entry.fired = true
			entry.firedAt = now
			entry.shots = (entry.shots or 0) + 1

			if Settings.lowHealthSafe and CompLarper.lowHealth() then
				entry.shots = nil
				CompLarper.timeLog(string.format("%s M1 skipped: low health", entry.kind))
			elseif Settings.catchYield and Settings.autoBlock and CompLarper.enemySwinging(entry.root) then
				-- They are swinging at us: block instead of trading an M1 into it.
				entry.shots = nil
				CompLarper.timeLog(string.format("%s M1 skipped: enemy swinging, blocking", entry.kind))
			else
				if Settings.catchFace then
					updateLock(myRoot, true)
				end

				-- A held block turns the M1 into a block.
				CompLarper.dropBlock()
				clickM1(string.format("%s dash d=%d", entry.kind, flatDistance))
				local catchTarget, catchAt = entry.root.Parent, os.clock()
				task.delay(0.55, function()
					CompLarper.noteCatch(catchTarget, catchAt)
				end)
				CompLarper.timeLog(string.format("%s M1 sent %.2fs into the dash, d=%.1f", entry.bdc and "BDC" or entry.kind, elapsed, flatDistance))

				-- Once the swing ends, put block back up for the enemy coming back to M1.
				if Settings.catchReblock and Settings.autoBlock then
					local enemyRoot = entry.root
					task.delay(Settings.catchRecover, function()
						local _, currentRoot = getMe()
						if currentRoot and enemyRoot.Parent and (enemyRoot.Position - currentRoot.Position).Magnitude <= Settings.blockRange then
							requestBlock(Settings.catchReblockTime)
						end
					end)
				end
			end
		end
	end
end

---Store when in a move we got hit, and whether it went through our block.
---@param id string
---@param hitTime number
---@param pierced boolean
function CompLarper.learnMove(id, hitTime, pierced)
	local data = moveData[id]
	if not data then
		data = { hits = 0, pierce = 0 }
		moveData[id] = data
	end

	data.hit = data.hit and (data.hit * 0.7 + hitTime * 0.3) or hitTime
	data.hits += 1
	if pierced then
		data.pierce += 1
	end

	CompLarper.timeLog(string.format("hit by %s at %.2fs %s", id, hitTime, pierced and "(through block)" or "(unblocked)"))
end

---Attribute damage we take to the nearest recent move and learn from it.
---@param health number
local function onHealthChanged(health)
	local drop = lastHealth - health
	lastHealth = health
	if drop < 0.5 then
		return
	end

	CompLarper.stats.hits += 1
	CompLarper.stats.damage += drop

	-- Hit again right after a hit: dash out before the rest of the string lands.
	if Settings.escapeDash then
		local now = os.clock()
		local recent = {}
		for _, at in ipairs(Bot.hitTimes or {}) do
			if now - at < 1.2 then
				table.insert(recent, at)
			end
		end

		table.insert(recent, now)
		Bot.hitTimes = recent

		if #recent >= Settings.escapeHits then
			Bot.hitTimes = {}
			if CompLarper.pressEvasive() then
				CompLarper.timeLog(string.format("escape dash after %d hits", #recent))
			end
		end
	end

	local bestEntry
	for _, entry in pairs(moves) do
		if entry.near and (not bestEntry or entry.startedAt > bestEntry.startedAt) then
			bestEntry = entry
		end
	end

	if not bestEntry then
		return
	end

	local elapsed = os.clock() - bestEntry.startedAt + bestEntry.t0
	if elapsed < 0.03 then
		return
	end

	local pierced = os.clock() < blockHoldUntil
	CompLarper.learnMove(bestEntry.id, elapsed, pierced)
	if Settings.autoTune and Settings.autoBlock and bestEntry.handled and bestEntry.rolled and not pierced and not bestEntry.hitUs then
		CompLarper.tuneBlock(true)
	end
	bestEntry.hitUs = true
end

---Check whether a catch M1 landed and nudge the catch lookahead: whiffs lead further, hits relax it.
---@param character Model
---@param firedAt number
function CompLarper.noteCatch(character, firedAt)
	if not Settings.autoTune or not character or not character.Parent then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or isBlocking(character) or isCountering(character) then
		return
	end

	local tune = CompLarper.tune
	if (enemyHurtAt[humanoid] or 0) >= firedAt then
		tune.catchHits += 1
		tune.catchClean += 1
		if tune.catchClean >= 6 then
			tune.catchClean = 0
			tune.catchBonus = math.max(tune.catchBonus - 0.003, 0)
		end
	else
		tune.catchWhiffs += 1
		tune.catchClean = 0
		tune.catchBonus = math.min(tune.catchBonus + 0.01, 0.08)
	end
end

---Follow the current character's humanoid for damage learning.
---@param humanoid Humanoid
function CompLarper.bindHealth(humanoid)
	if humanoid == boundHumanoid then
		return
	end

	boundHumanoid = humanoid
	lastHealth = humanoid.Health
	connect(humanoid.HealthChanged, onHealthChanged)
end

---Seconds until a swing's animation ends, or nil when that cannot be predicted.
---@param track AnimationTrack
---@param entry table
---@param elapsed number
---@return number?
function CompLarper.punishRemaining(track, entry, elapsed)
	local length = entry.length or 0
	if track.Looped or length <= 0 then
		return nil
	end

	-- Real time since the swing began; a blocked swing can freeze its animation, so never wait on that alone.
	local byClock = math.max(length - elapsed, 0)
	if track.Speed <= 0.01 then
		return byClock
	end

	local position = track.IsPlaying and track.TimePosition or elapsed
	return math.min(math.max(length - position, 0) / track.Speed, byClock)
end

---Check whether a "move" from this enemy is really the reaction to our own M1.
---@param entry table
---@return string?
function CompLarper.punishBlocker(entry)
	local now = os.clock()
	local ownM1 = math.max(Bot.selfLastM1 or 0, CompLarper.lastM1At or 0)
	if now - ownM1 < 0.6 then
		return "our own M1"
	end

	local character = entry.root.Parent
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		local hurtAt = enemyHurtAt[humanoid] or 0
		if now - hurtAt < 0.6 or hurtAt > entry.startedAt then
			return "enemy hit"
		end
	end

	return nil
end

---Check whether a punish M1 may go out against this enemy right now.
---@param entry table
---@return boolean, string?
function CompLarper.canPunish(entry)
	if entry.hitUs then
		return false, "we were hit"
	end

	local blocker = CompLarper.punishBlocker(entry)
	if blocker then
		return false, blocker
	end

	if not entry.root.Parent then
		return false, "enemy gone"
	end

	local _, myRoot = getMe()
	local character = entry.root.Parent
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not myRoot or not humanoid or humanoid.Health <= 0 then
		return false, "no target"
	end

	local flat = ((entry.root.Position - myRoot.Position) * Vector3.new(1, 0, 1)).Magnitude
	if flat > Settings.punishRange then
		return false, string.format("out of range %.0f", flat)
	end

	-- An M1 into a counter or a block is wasted.
	if isCountering(character) then
		return false, "countering"
	end

	if isBlocking(character) then
		return false, "blocking"
	end

	return true
end

---Let go of block right now, so an M1 sent next is not eaten by a held block.
local function dropBlock()
	for _, other in pairs(moves) do
		if other.holding then
			other.holding = false
			releaseBlock()
		end
	end

	blockUntil = 0
	blockHoldUntil = 0

	if blockDown then
		blockDown = false
		local remote = getRemote()
		if remote then
			remote:FireServer({ Goal = "KeyRelease", Key = BLOCK_KEY })
		end
	end
end

CompLarper.dropBlock = dropBlock

---Face the enemy and send the punish M1. A temporary no keeps retrying for a moment.
---@param entry table
---@param why string
local function firePunish(entry, why)
	local now = os.clock()

	-- A punish for a swing that ended a while ago would land on their next move instead.
	if now - entry.startedAt + (entry.t0 or 0) > (entry.length or 0.6) + 0.4 then
		entry.punishFired = true
		CompLarper.timeLog("punish skipped: too late")
		return
	end

	entry.punishUntil = entry.punishUntil or (now + 0.3)

	local ok, reason = CompLarper.canPunish(entry)
	if now < punishLockedUntil then
		ok, reason = false, "cooldown"
	end

	if not ok then
		-- Retry on the next frames while the window is open.
		if now < entry.punishUntil and reason ~= "we were hit" and reason ~= "enemy gone" and reason ~= "enemy hit" and reason ~= "our own M1" then
			entry.punishFired = false
			entry.punishRetry = reason
			return
		end

		entry.punishFired = true
		log(string.format("punish skipped (%s: %s)", why, reason or "?"))
		CompLarper.timeLog(string.format("punish skipped: %s", reason or "?"))
		return
	end

	entry.punishFired = true
	local _, myRoot = getMe()
	punishLockedUntil = now + 0.2
	if Settings.catchFace then
		startLock(entry.root, true)
		updateLock(myRoot, true)
	end
	if Settings.lowHealthSafe and CompLarper.lowHealth() then
		CompLarper.timeLog("punish skipped: low health")
		return
	end

	-- Auto block holds F through the swing; an M1 with block down only blocks.
	dropBlock()
	CompLarper.stats.punishes += 1
	clickM1(string.format("punish %s (%s)", entry.punish, why))
	CompLarper.timeLog(string.format("punish M1 sent (%s)", why))

	-- Back up with block once the punish swing ends, so a quick answer is blocked.
	if Settings.punishReblock and Settings.autoBlock then
		local enemyRoot = entry.root
		task.delay(Settings.catchRecover, function()
			local _, currentRoot = getMe()
			if currentRoot and enemyRoot.Parent and (enemyRoot.Position - currentRoot.Position).Magnitude <= Settings.blockRange then
				requestBlock(Settings.catchReblockTime)
			end
		end)
	end
end

---Evasive out of an uppercut launch, then turn and M1 the enemy.
function CompLarper.updateUppercutMacro()
	if not Settings.uppercutMacro or CompLarper.uppercutBusy then
		return
	end

	local character, myRoot, humanoid = getMe()
	local launch = Bot.lastUppercut
	if not character or not myRoot or not humanoid or humanoid.Health <= 0 or not launch then
		return
	end

	local now = os.clock()
	if now - launch.at > 1 or launch.distance > 16 or now < (CompLarper.uppercutCooldown or 0) then
		return
	end

	if not isRagdolled(character, humanoid) then
		return
	end

	CompLarper.uppercutBusy = true
	CompLarper.uppercutCooldown = now + 2
	Bot.lastUppercut = nil
	CompLarper.timeLog("uppercut macro: launched, evading")

	task.spawn(function()
		local startedAt = os.clock()

		-- Dash out until the ragdoll is gone.
		while os.clock() - startedAt < 1.5 and isRagdolled(character, humanoid) and humanoid.Health > 0 do
			local remote = getRemote()
			if remote then
				requestBlock(0.15)
				remote:FireServer({ Dash = EVASIVE_KEYS[Settings.evasiveDirection], Key = Enum.KeyCode.Q, Goal = "KeyPress" })
			end
			task.wait(0.06)
		end

		-- Then catch them with an M1 if they are still in reach.
		local enemyRoot = launch.root
		local _, currentRoot = getMe()
		if currentRoot and enemyRoot and enemyRoot.Parent and humanoid.Health > 0 then
			local flat = Vector3.new(enemyRoot.Position.X - currentRoot.Position.X, 0, enemyRoot.Position.Z - currentRoot.Position.Z).Magnitude
			if flat <= Settings.catchReach + 6 then
				startLock(enemyRoot, true)
				updateLock(currentRoot, true)
				dropBlock()
				clickM1("uppercut escape")
				CompLarper.timeLog(string.format("uppercut macro: M1 sent, d=%.1f", flat))
			else
				CompLarper.timeLog(string.format("uppercut macro: enemy too far (d=%.1f)", flat))
			end
		end

		CompLarper.uppercutBusy = false
	end)
end

---Mark a move so an M1 goes out when it ends.
---@param entry table
---@param kind string
local function armPunish(entry, kind)
	local blocker = CompLarper.punishBlocker(entry)
	if blocker then
		CompLarper.timeLog(string.format("punish not armed (%s)", blocker))
		return
	end

	if not CompLarper.roll(Settings.punishRate) then
		log("punish skipped: rate roll")
		return
	end

	entry.punish = kind
	entry.punishFired = false
	entry.punishUntil = nil
	entry.punishSlop = CompLarper.slop(Settings.punishRate, 0.1)
	CompLarper.timeLog(string.format("punish armed (%s)", kind))
end

---Register an enemy attack animation and start any move-specific reaction.
---@param ctx table
function CompLarper.onThreatTrack(ctx)
	local humanoid = ctx.humanoid
	local now = os.clock()

	-- The uppercut macro needs to know who launched us.
	if ctx.kind == "UPPERCUT" then
		Bot.lastUppercut = { root = ctx.root, at = now, distance = ctx.distance }
	end

	-- Remember every real move (M1, shove, consec, uppercut, unknown long moves) so a back
	-- dash right after one reads as a backdash cancel. Hit reactions are not moves.
	local isMove = now - (enemyHurtAt[humanoid] or 0) >= 0.3 and not ctx.character:FindFirstChild("Ragdoll")
	if isMove then
		Bot.swings[ctx.root] = { at = now, length = ctx.track.Length, kind = ctx.kind }
	end

	-- Back dash first, move right after: still a backdash cancel.
	local pending = Bot.backs[ctx.root]
	if pending and isMove then
		Bot.backs[ctx.root] = nil
		local _, myRoot = getMe()
		if myRoot and pending.root.Parent and pending.track.IsPlaying and now - pending.seenAt <= Settings.bdcWindow then
			pending.offset = myRoot.Position - pending.root.Position
			pending.distance = pending.offset.Magnitude
			onDashTrack(pending)
		end
	end

	-- Hit reactions look like attacks, so skip enemies that were just hit,
	-- are ragdolled, or reacting to our own attack.
	local knownM1 = ctx.id and learned.m1[ctx.id]
	local reason = nil
	if now < ownActionUntil and not knownM1 then
		reason = "our own attack"
	elseif now - (enemyHurtAt[humanoid] or 0) < 0.3 then
		reason = "just hurt"
	elseif ctx.character:FindFirstChild("Ragdoll") then
		reason = "ragdolled"
	elseif ctx.kind == "ATTACK" and now < ownReactUntil and not knownM1 then
		reason = "reaction to our attack"
	end

	if reason then
		log(string.format("%s %s ignored (%s)", ctx.character.Name, ctx.kind, reason))
		labEvent("IGNORED", { reason = reason })
		return
	end

	-- Enemies facing away are not swinging at us.
	local facing = not Settings.faceCheck or ctx.distance < 8 or ctx.root.CFrame.LookVector:Dot(ctx.offset.Unit) >= -0.1

	-- Our own view cone: 360 blocks attackers from every direction.
	local _, myRoot = getMe()
	if facing and myRoot and Settings.blockFov < 359 then
		local toEnemy = Vector3.new(-ctx.offset.X, 0, -ctx.offset.Z)
		local ourLook = Vector3.new(myRoot.CFrame.LookVector.X, 0, myRoot.CFrame.LookVector.Z)
		if toEnemy.Magnitude > 0.1 and ourLook.Magnitude > 0.1 then
			local angle = math.deg(math.acos(math.clamp(ourLook.Unit:Dot(toEnemy.Unit), -1, 1)))
			facing = angle <= Settings.blockFov / 2
		end
	end

	local entry = {
		id = ctx.id or "0",
		name = ctx.track.Name,
		kind = ctx.kind,
		root = ctx.root,
		startedAt = now,
		t0 = ctx.t0,
		length = ctx.track.Length,
		near = ctx.distance <= Settings.blockRange + 6,
		threat = facing and (ctx.distance <= Settings.blockRange or (myRoot and CompLarper.reachDistance(ctx.root, myRoot) <= Settings.blockRange)) and (ctx.kind ~= "SHOVE" or Settings.blockShove),
		handled = false,
		timingKey = ctx.timingKey,
		rolled = CompLarper.roll(Settings.blockRate),
		slop = CompLarper.slop(Settings.blockRate, 0.12),
	}
	-- A new swing from the same enemy means the window is gone.
	for otherTrack, other in pairs(moves) do
		if other.root == ctx.root and other.punish and not other.punishFired and otherTrack ~= ctx.track then
			other.punishFired = true
			log("punish cancelled: they swung again")
		end
	end

	local previous = moves[ctx.track]
	if previous and previous.holding then
		previous.holding = false
		releaseBlock()
	end
	moves[ctx.track] = entry
	labEvent("THREAT", { threat = entry.threat, distance = ctx.distance })

	CompLarper.fxEvent("threat", ctx, entry)

	-- Flash a warning for the moves that hurt most, even with auto block off.
	if Settings.dangerAlert and entry.threat and (ctx.kind == "UPPERCUT" or ctx.kind == "BARRAGE") then
		Bot.popup(ctx.kind == "UPPERCUT" and "UPPERCUT!" or "CONSEC!", COLORS.bad, 0.22)
	end

	if ctx.kind == "BARRAGE" and Settings.punishConsec and ctx.distance <= Settings.punishRange + 8 then
		armPunish(entry, "consec")
	end

	-- A missed uppercut leaves them open for a long time: M1 as it ends.
	if ctx.kind == "UPPERCUT" and Settings.punishUppercut and ctx.distance <= Settings.punishRange + 8 then
		armPunish(entry, "uppercut")
	end

	if ctx.kind == "BARRAGE" and Settings.consecBlock and ctx.distance <= Settings.consecRange then
		if math.random() * 100 < Settings.consecChance and holdBlock() then
			entry.holding = true
			entry.handled = true
			log("consec: holding block")
		end
	elseif ctx.kind == "SHOVE" and Settings.shoveM1 and ctx.distance <= Settings.shoveRange and CompLarper.roll(Settings.shoveRate) then
		local targetRoot = ctx.root
		log("shove seen: M1 queued")
		task.delay(Settings.shoveDelay + CompLarper.slop(Settings.shoveRate, 0.1), function()
			local _, myRoot = getMe()
			if myRoot and targetRoot.Parent then
				if Settings.catchFace then
					startLock(targetRoot, true)
					updateLock(myRoot, true)
				end
				clickM1("shove")
			end
		end)
	end
end

---Check whether an enemy's move can reach us right now.
---@param root BasePart
---@param kind string
---@param strict boolean? Also require them to face us.
---@return boolean
function CompLarper.canThreaten(root, kind, strict)
	local _, myRoot = getMe()
	if not myRoot or not root.Parent then
		return false
	end

	local offset = myRoot.Position - root.Position
	local distance = offset.Magnitude
	if distance > Settings.blockRange and CompLarper.reachDistance(root, myRoot) > Settings.blockRange then
		return false
	end

	if kind == "SHOVE" and not Settings.blockShove then
		return false
	end

	local flat = Vector3.new(offset.X, 0, offset.Z)
	if flat.Magnitude < 0.1 then
		return true
	end

	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if look.Magnitude > 0.1 then
		local facing = look.Unit:Dot(flat.Unit)
		if strict and facing < 0.2 then
			return false
		end

		if Settings.faceCheck and distance >= 8 and facing < -0.1 then
			return false
		end
	end

	if Settings.blockFov < 359 then
		local ourLook = Vector3.new(myRoot.CFrame.LookVector.X, 0, myRoot.CFrame.LookVector.Z)
		if ourLook.Magnitude > 0.1 then
			local angle = math.deg(math.acos(math.clamp(ourLook.Unit:Dot((-flat).Unit), -1, 1)))
			if angle > Settings.blockFov / 2 then
				return false
			end
		end
	end

	return true
end

---Block or evade due attacks and release finished holds.
function CompLarper.updateThreats()
	local _, _, myHumanoid = getMe()
	if myHumanoid then
		CompLarper.bindHealth(myHumanoid)
	end

	-- Lead the reaction by our setting plus half the ping.
	local lead = Settings.blockLead + CompLarper.effectivePing() / 2000 + CompLarper.tuneValue("blockBonus")

	for track, entry in pairs(moves) do
		local elapsed = os.clock() - entry.startedAt + entry.t0

		if not entry.root.Parent or trackEnded(track, elapsed) then
			if entry.holding then
				entry.holding = false
				releaseBlock()
			end

			-- They cancelled the move early: do not stay stuck in block for the rest of it.
			if entry.blockEnd and blockUntil == entry.blockEnd and (entry.length or 0) > 0 and elapsed < entry.length - 0.12 and not entry.hitUs then
				local keep = os.clock() + math.max(Settings.blockTail * 0.5, 0.1)
				local chained = false
				for otherTrack, other in pairs(moves) do
					if otherTrack ~= track then
						chained = chained or other.root == entry.root
						if other.blockEnd and other.blockEnd > keep then
							keep = other.blockEnd
						end
					end
				end

				-- A new swing from the same enemy keeps the block, so a string never drops it.
				if not chained and keep < blockUntil then
					blockUntil = keep
					blockHoldUntil = keep
					log("block cut short: move cancelled")
				end
			end

			-- Late fallback for swings whose end could not be predicted.
			if entry.punish and not entry.punishFired then
				entry.punishUntil = 0
				firePunish(entry, "move ended")
			end

			if entry.root.Parent and not entry.hitUs then
				lastMoveEnd[entry.root] = os.clock()
				if Settings.autoTune and Settings.autoBlock and entry.threat and entry.handled and entry.rolled then
					CompLarper.tuneBlock(false)
				end
			end
			moves[track] = nil
			continue
		end

		-- Send the punish early enough that it arrives as the swing ends.
		if entry.punish and not entry.punishFired and elapsed > 0.15 then
			local remaining = CompLarper.punishRemaining(track, entry, elapsed)
			if remaining and remaining <= getLead() + Settings.punishOffset - (entry.punishSlop or 0) then
				firePunish(entry, "timed")
			end
		end

		if entry.holding then
			blockHoldUntil = os.clock() + 0.2
			if elapsed > 4 then
				entry.holding = false
				releaseBlock()
			end
		end

		-- A move that started out of range can still come for us: check again early on.
		if not entry.threat and not entry.handled and elapsed < 0.7 and CompLarper.canThreaten(entry.root, entry.kind, true) then
			entry.threat = true
			log(string.format("%s: late threat, now in range", entry.kind))
		end

		if entry.threat and not entry.handled then
			-- Learned hit timing is only trusted after a few hits, and never delays the block past 0.6s.
			local data = moveData[entry.id]
			local hitTime = Settings.adaptiveBlock and data and data.hits >= 3 and data.hit

			-- Block After: Auto learns it, Ping waits your average ping, Fixed uses the slider.
			local ready
			local sinceSeen = os.clock() - entry.startedAt
			if Settings.blockAfterMode == "Ping" then
				ready = sinceSeen >= (pingAverage or getPing()) / 1000 + entry.slop
			elseif Settings.blockAfterMode == "Fixed" then
				ready = sinceSeen >= Settings.blockAfter + entry.slop
			elseif hitTime then
				ready = elapsed >= math.min(hitTime - lead, 0.6) + entry.slop
			else
				ready = sinceSeen >= entry.slop
			end

			if ready then
				entry.handled = true

				-- Consec moves get dodged when evasive covers them.
				local evaded = false
				if Settings.autoEvasive and Settings.evasiveMode ~= "Ragdoll" and entry.kind == "BARRAGE" then
					evaded = CompLarper.pressEvasive()
				end

				if not evaded and Settings.autoBlock and not entry.rolled then
					log("block skipped: rate roll")
				end

				if not evaded and Settings.autoBlock and entry.rolled then
					-- Face the attacker so the block covers the hit.
					if Settings.blockFace and entry.root.Parent then
						local _, myRoot = getMe()
						if myRoot then
							startLock(entry.root, true)
							updateLock(myRoot, true)
						end
					end

					-- Hold through the whole move so a late hit frame is still blocked.
					local duration = Settings.blockHold
					if Settings.blockHoldMode == "Fixed" then
						duration = Settings.blockHold
					elseif hitTime then
						duration = math.max(hitTime - elapsed + 0.3, Settings.blockHold)
					elseif Settings.blockFull then
						duration = math.clamp((entry.length or 0.5) - elapsed + 0.1, Settings.blockHold, 1.4)
					end

					local tail = Settings.blockTail + CompLarper.pingTail()
					local expectedEnd = os.clock() + duration + tail
					pressBlock(duration + tail)

					-- Remember our own block end so a cancelled move can shorten it.
					if blockUntil <= expectedEnd + 0.001 then
						entry.blockEnd = blockUntil
					end

					-- Log when the block went down after the animation was seen.
					local row = entry.timingKey and CompLarper.timings[entry.timingKey]
					if row then
						row.blockAt = row.blockAt and (row.blockAt * 0.7 + sinceSeen * 0.3) or sinceSeen
					end
					CompLarper.timeLog(string.format("block %d ms after %s [%s %s], hold %.2fs (%s/%s)", math.floor(sinceSeen * 1000), entry.kind, tostring(entry.name), tostring(entry.id), duration, Settings.blockAfterMode, Settings.blockHoldMode))

					-- Blocked an M1: punish it when the swing ends.
					if Settings.punishBlock and entry.kind == "ATTACK" and (learned.m1[entry.id] or (entry.length or 0) <= M1_MAX_LENGTH) then
						armPunish(entry, "block")
					end
				end
			end
		end
	end
end
---Find the closest living enemy inside a stud range.
---@param myRoot BasePart
---@param range number
---@return BasePart?
local function getNearestTarget(myRoot, range)
	local targetRoot, closest = nil, range
	local container = workspace:FindFirstChild("Live") or workspace

	for _, character in ipairs(container:GetChildren()) do
		if character == myRoot.Parent or not character:IsA("Model") or isIgnored(character) then
			continue
		end

		local root = character:FindFirstChild("HumanoidRootPart")
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not (root and humanoid and humanoid.Health > 0) then
			continue
		end

		local distance = (root.Position - myRoot.Position).Magnitude
		if distance <= closest then
			targetRoot, closest = root, distance
		end
	end

	return targetRoot
end

---Check whether our health is at or under the safe mode threshold.
---@return boolean
function CompLarper.lowHealth()
	local _, _, humanoid = getMe()
	if not humanoid or humanoid.MaxHealth <= 0 then
		return false
	end

	return humanoid.Health / humanoid.MaxHealth * 100 <= Settings.lowHealthPct
end

---Hold block for a moment when we get up from a knockdown with an enemy close,
---since that is when people hit you.
function CompLarper.updateWakeup()
	if not Settings.wakeupBlock or not Settings.autoBlock then
		return
	end

	local character, myRoot, humanoid = getMe()
	if not character or not myRoot or not humanoid or humanoid.Health <= 0 then
		return
	end

	local ragdolled = isRagdolled(character, humanoid)
	local wasRagdolled = CompLarper.wasRagdolled
	CompLarper.wasRagdolled = ragdolled

	if wasRagdolled and not ragdolled and getNearestTarget(myRoot, Settings.blockRange + 4) then
		requestBlock(Settings.wakeupTime)
		CompLarper.timeLog("wakeup block")
	end
end

---Handle one of our own animation tracks: grace window, learning and tech trigger.
---@param track AnimationTrack
---@param fromEvent boolean
local function onOwnTrack(track, fromEvent)
	if not isNewPlay(ownSeen, ownTime, track, fromEvent) then
		return
	end

	local id = getTrackId(track)

	-- Learn mode: our own next move becomes the chosen move.
	if learning then
		-- Dashes use any one-shot animation; moves need an action priority.
		local broad = learning == "back" or learning == "front"
		local priority = track.Priority
		local accepted = id
			and (
				ACTION_PRIORITIES[priority]
				or (broad and not track.Looped and track.Length > 0.1 and priority ~= Enum.AnimationPriority.Core and priority ~= Enum.AnimationPriority.Idle)
			)

		-- An M1 must never be learned as the uppercut or every swing would tech.
		if accepted and learning == "uppercut" and (learned.m1[id] or track.Length <= M1_MAX_LENGTH or os.clock() - (CompLarper.lastM1At or 0) < 0.5) then
			log(string.format("learn: skipped %s, looks like an M1 (%.2fs)", track.Name, track.Length))
			return
		end

		if accepted then
			learned[learning][id] = true
			if learning == "uppercut" then
				learned.m1[id] = nil
				CompLarper.timeLog("uppercut learned: " .. id)
			end
			log(string.format("learned %s = %s (%s)", learning, id, track.Name))

			-- The M1 string keeps learning for a few seconds to catch every swing.
			if learning ~= "m1" then
				learning = nil
			end
		elseif fromEvent then
			log(string.format("learn: skipped %s (priority %s)", track.Name, tostring(track.Priority)))
		end
		return
	end

	-- Our own dash teaches the dash animation ids, so enemies' dashes are recognised.
	local expected = Bot.expectDash
	if expected and fromEvent and id and os.clock() - expected.at < 0.6 then
		local known = DASH_TYPES[id] or learned.back[id] or learned.front[id] or learned.left[id] or learned.right[id]
		local priority = track.Priority
		local recentM1 = os.clock() - math.max(CompLarper.lastM1At or 0, Bot.selfLastM1 or 0) < 1
		if not known and not recentM1 and not learned.m1[id] and not track.Looped and track.Length > 0.1 and track.Length < 1.5 and priority ~= Enum.AnimationPriority.Core and priority ~= Enum.AnimationPriority.Idle then
			local bucket = ({ FRONT = learned.front, BACK = learned.back, LEFT = learned.left, RIGHT = learned.right })[expected.kind]
			bucket[id] = true
			Bot.expectDash = nil
			log(string.format("auto learned %s dash = %s (%s)", expected.kind, id, track.Name))
			CompLarper.timeLog(string.format("learned %s dash id %s", expected.kind, id))
		end
	end

	local ownDash = id and (DASH_TYPES[id] or (learned.back[id] and "BACK") or (learned.front[id] and "FRONT") or (learned.left[id] and "LEFT") or (learned.right[id] and "RIGHT"))
	if ownDash then
		Bot.onOwnDash(ownDash, track)
	end

	if not ACTION_PRIORITIES[track.Priority] then
		return
	end

	-- Our own uppercut: follow it with Q and the pattern.
	if id and (UPPERCUT_IDS[id] or learned.uppercut[id]) and not learned.m1[id] and track.Length > M1_MAX_LENGTH then
		CompLarper.tech("my uppercut", track)
	end

	-- Our own M1 swings teach the M1 ids, so the same swing from an enemy is always blocked.
	if fromEvent and id and not ownDash and os.clock() - (CompLarper.lastM1At or 0) < 0.35 and track.Length <= M1_MAX_LENGTH and not learned.m1[id] and not UPPERCUT_IDS[id] and not learned.uppercut[id] and not learned.barrage[id] and not learned.shove[id] then
		learned.m1[id] = true
		CompLarper.timeLog("learned M1 id " .. id)
	end

	ownActionUntil = os.clock() + Settings.selfGrace
	-- Their reaction to our hit arrives a ping later, so unknown animations stay ignored longer.
	ownReactUntil = os.clock() + 0.2 + CompLarper.effectivePing() / 1000

	if not ownDash then
		Bot.lastAction = track
	end
end

---Hook and poll our own animator.
function CompLarper.scanOwn()
	local _, _, humanoid = getMe()
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end

	if not watched[animator] then
		watched[animator] = true
		connect(animator.AnimationPlayed, function(track)
			onOwnTrack(track, true)
		end)
	end

	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		onOwnTrack(track, false)
	end
end

---Work out what an enemy animation is.
---@param track AnimationTrack
---@param id string?
---@return string?
function CompLarper.classify(track, id)
	if id then
		if DASH_TYPES[id] then
			return DASH_TYPES[id]
		end

		-- A known M1 is never a dash, even if its id got learned as one.
		if learned.m1[id] then
			return "ATTACK"
		end

		if learned.back[id] then
			return "BACK"
		end

		if learned.front[id] then
			return "FRONT"
		end

		if learned.left[id] then
			return "LEFT"
		end

		if learned.right[id] then
			return "RIGHT"
		end

		if UPPERCUT_IDS[id] or learned.uppercut[id] then
			return "UPPERCUT"
		end

		if learned.barrage[id] or SEED_IDS.barrage[id] then
			return "BARRAGE"
		end

		if learned.shove[id] or SEED_IDS.shove[id] then
			return "SHOVE"
		end

		if learned.m1[id] then
			return "ATTACK"
		end
	end

	local name = track.Name:lower()
	for _, word in ipairs(DEFENSIVE_WORDS) do
		if name:find(word, 1, true) then
			return nil
		end
	end

	if name:find("consecutive", 1, true) or name:find("barrage", 1, true) or name:find("machine gun", 1, true) then
		return "BARRAGE"
	end

	if name:find("shove", 1, true) then
		return "SHOVE"
	end

	-- Broad detection counts any one-shot move; walking and idling loop.
	if Settings.broadDetect then
		local priority = track.Priority
		if not track.Looped and track.Length > 0.1 and priority ~= Enum.AnimationPriority.Core and priority ~= Enum.AnimationPriority.Idle then
			return "ATTACK"
		end
	elseif ACTION_PRIORITIES[track.Priority] then
		return "ATTACK"
	end

	return nil
end

---Handle one enemy animation track.
---@param character Model
---@param track AnimationTrack
---@param fromEvent boolean
local function onEnemyTrack(character, track, fromEvent)
	if not isNewPlay(seenTracks, lastTime, track, fromEvent) then
		return
	end

	local _, myRoot = getMe()
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not (myRoot and root and humanoid and humanoid.Health > 0) then
		return
	end

	if isIgnored(character) then
		return
	end

	for _, name in ipairs(ENEMY_IGNORE) do
		if character:FindFirstChild(name) then
			return
		end
	end

	local id = getTrackId(track)
	local kind = CompLarper.classify(track, id)
	if not kind then
		return
	end

	-- A blocking enemy (their auto block answering our M1) is not attacking us.
	if kind == "ATTACK" and (isBlocking(character) or os.clock() - (enemyBlockedAt[humanoid] or 0) < 0.25) then
		return
	end

	local offset = myRoot.Position - root.Position
	local distance = offset.Magnitude
	if distance == 0 then
		return
	end

	if kind ~= "ATTACK" or distance <= Settings.blockRange + 6 then
		log(string.format("%s %s id=%s d=%d", character.Name, kind, tostring(id), distance))
	end

	if labRun and character == labDummy then
		labEvent("DETECT", { kind = kind, distance = distance })
	end

	local ctx = {
		character = character,
		root = root,
		humanoid = humanoid,
		track = track,
		id = id,
		kind = kind,
		offset = offset,
		distance = distance,
		t0 = track.TimePosition,
	}
	ctx.timingKey = CompLarper.noteTiming(ctx)

	if kind == "RIGHT" or kind == "LEFT" or kind == "BACK" or kind == "FRONT" then
		onDashTrack(ctx)
	else
		CompLarper.onThreatTrack(ctx)
	end
end

---Check whether any feature needs to watch enemy animations.
---@return boolean
function CompLarper.needsScan()
	return Settings.autoBlock
		or Settings.autoEvasive
		or Settings.uppercutMacro
		or Settings.adaptiveBlock
		or Settings.consecBlock
		or Settings.shoveM1
		or Settings.catchEnabled
		or Settings.catchVisual
		or Settings.catchFace
		or Settings.bdcCatch
		or Settings.frontBlock
		or Settings.counterBait
		or Settings.counterPunish
		or Settings.punishBlock
		or Settings.punishConsec
end

---Hook and poll every enemy animator in range.
function CompLarper.scanEnemies()
	local myCharacter, myRoot = getMe()
	if not myRoot or not CompLarper.needsScan() then
		return
	end

	local now = os.clock()
	local container = workspace:FindFirstChild("Live") or workspace

	for _, character in ipairs(container:GetChildren()) do
		if character == myCharacter or not character:IsA("Model") then
			continue
		end

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
		if not animator then
			continue
		end

		-- Track recent damage so hit reactions are not mistaken for attacks.
		local previousHealth = enemyHealth[humanoid]
		if previousHealth and humanoid.Health < previousHealth - 0.01 then
			enemyHurtAt[humanoid] = now
			CompLarper.fxEvent("hurt", humanoid, character)

			-- Count our own hits: they got hurt just after our M1, close to us.
			local _, myRoot = getMe()
			local enemyRoot = character:FindFirstChild("HumanoidRootPart")
			if Settings.hitCounter and myRoot and enemyRoot and now - (CompLarper.lastM1At or 0) < 0.6 and (enemyRoot.Position - myRoot.Position).Magnitude <= 16 then
				Bot.hitCount = (now - (Bot.hitAt or 0) < 1.6) and (Bot.hitCount or 0) + 1 or 1
				Bot.hitAt = now
				Bot.popup(string.format("%d HIT%s", Bot.hitCount, Bot.hitCount > 1 and "S" or ""), COLORS.good, 0.3)
			end
		end
		enemyHealth[humanoid] = humanoid.Health

		if isBlocking(character) then
			enemyBlockedAt[humanoid] = now
		end

		if not watched[animator] then
			watched[animator] = true
			connect(animator.AnimationPlayed, function(track)
				onEnemyTrack(character, track, true)
			end)
		end

		for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
			onEnemyTrack(character, track, false)
		end
	end
end

---Pause M1s into counters and punish the endlag when a counter ends.
function CompLarper.updateCounterBait()
	if not (Settings.counterBait or Settings.counterPunish) then
		table.clear(counterSeen)
		return
	end

	local myCharacter, myRoot = getMe()
	if not myRoot then
		return
	end

	local container = workspace:FindFirstChild("Live") or workspace
	for _, character in ipairs(container:GetChildren()) do
		if character == myCharacter or not character:IsA("Model") or isIgnored(character) then
			continue
		end

		local root = character:FindFirstChild("HumanoidRootPart")
		if not root then
			continue
		end

		if (root.Position - myRoot.Position).Magnitude > Settings.catchRange then
			counterSeen[character] = nil
			continue
		end

		if isCountering(character) then
			counterSeen[character] = true
		elseif counterSeen[character] then
			counterSeen[character] = nil

			if Settings.counterPunish then
				if Settings.catchFace then
					startLock(root, true)
				end
				task.delay(0.08, function()
					local _, currentRoot = getMe()
					if currentRoot and root.Parent then
						if Settings.catchFace then
							updateLock(currentRoot, true)
						end
						clickM1("counter punish")
					end
				end)
			end
		end
	end
end

---Our own dash just started: stretch side dashes.
---@param kind string
---@param track AnimationTrack
function Bot.onOwnDash(kind, track)
	CompLarper.fxEvent("dash")
	if Settings.sideBoost and (kind == "LEFT" or kind == "RIGHT") then
		Bot.boostDash(kind, track)
	end
end

---Stretch a side dash: once the game's own dash ends, keep pushing along it.
---@param kind string
---@param track AnimationTrack
function Bot.boostDash(kind, track)
	local character, myRoot, humanoid = getMe()
	if Bot.boosting or not (character and myRoot and humanoid) or Settings.boostLength <= 1.01 then
		return
	end

	local cframe = myRoot.CFrame
	local side = kind == "RIGHT" and cframe.RightVector or -cframe.RightVector
	local direction = Vector3.new(side.X, 0, side.Z)
	if direction.Magnitude < 0.1 then
		return
	end
	direction = direction.Unit

	Bot.boosting = true
	task.spawn(function()
		local length = track.Length > 0 and track.Length or 0.4
		local speed = dashSpeeds[kind] or Settings.catchSpeed
		local startedAt = os.clock()
		local endAt = startedAt + length * Settings.boostLength

		while os.clock() < endAt and myRoot.Parent and humanoid.Health > 0 do
			runService.Heartbeat:Wait()
			if isRagdolled(character, humanoid) then
				break
			end

			-- The game's own dash covers the first stretch.
			if os.clock() - startedAt >= length then
				local velocity = myRoot.AssemblyLinearVelocity
				myRoot.AssemblyLinearVelocity = Vector3.new(direction.X * speed, velocity.Y, direction.Z * speed)
			end
		end

		Bot.boosting = false
	end)
end

---Flash a short message on screen; a new one at the same height replaces the old.
---@param text string
---@param color Color3
---@param height number Screen height as a 0-1 scale.
function Bot.popup(text, color, height)
	if not gui then
		return
	end

	local previous = Bot.popups[height]
	if previous then
		previous:Destroy()
	end

	local label = newInstance("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, height),
		Size = UDim2.fromOffset(280, 30),
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = color,
		TextTransparency = 1,
		TextStrokeTransparency = 0.5,
		Font = Enum.Font.GothamBlack,
		TextSize = 20,
	}, gui)
	Bot.popups[height] = label

	tween(label, { TextTransparency = 0, Position = UDim2.fromScale(0.5, height - 0.02) }, QUICK)
	task.delay(0.9, function()
		if not label.Parent then
			return
		end

		tween(label, { TextTransparency = 1, TextStrokeTransparency = 1 })
		task.delay(0.3, function()
			label:Destroy()
		end)
	end)
end

---Flip a feature from its toggle key and show the result.
---@param bind table
function Bot.toggle(bind)
	Settings[bind.setting] = not Settings[bind.setting]

	local refresh = uiRefreshers[bind.setting]
	if refresh then
		refresh(true)
	end

	local on = Settings[bind.setting]
	Bot.popup(string.format("%s %s", bind.title, on and "ON" or "OFF"), on and COLORS.good or COLORS.bad, 0.12)
	log(string.format("%s toggled %s", bind.title, on and "on" or "off"))
end

---Time until a point moving at a velocity first comes within a radius, or nil if it never does.
---@param offset Vector3 Flat offset from us to them.
---@param velocity Vector3 Flat velocity relative to us.
---@param remaining number Seconds the movement lasts.
---@param radius number
---@return number?
function Bot.pathIntercept(offset, velocity, remaining, radius)
	if offset.Magnitude <= radius then
		return 0
	end

	-- Solve |offset + velocity * t| = radius for the first time they get inside.
	local a = velocity:Dot(velocity)
	if a < 1e-4 then
		return nil
	end

	local b = 2 * offset:Dot(velocity)
	local c = offset:Dot(offset) - radius * radius
	local discriminant = b * b - 4 * a * c
	if discriminant < 0 then
		return nil
	end

	local time = (-b - math.sqrt(discriminant)) / (2 * a)
	if time < 0 or time > remaining then
		return nil
	end

	return time
end

---Remember a side dash so chained dashes can be expected.
---@param root BasePart
function Bot.noteSideDash(root)
	local now = os.clock()
	local record = Bot.dashMemory[root]
	if not record or now - record.last > 3 then
		record = { count = 0, last = now }
		Bot.dashMemory[root] = record
	end

	record.count += 1
	record.last = now
end

---Guess that the nearest enemy is about to side dash, before the animation reaches us.
---Chained dashes, a just-finished move and fast sideways movement all raise the score.
---@param myRoot BasePart
function Bot.anticipate(myRoot)
	local now = os.clock()
	if not Settings.dashAnticipate or not Settings.dashPredictor or now - Bot.anticipateAt < 0.05 then
		return
	end

	Bot.anticipateAt = now
	local root = getNearestTarget(myRoot, Settings.predictRange)
	if not root then
		Bot.armed = nil
		return
	end

	local offset = (root.Position - myRoot.Position) * Vector3.new(1, 0, 1)
	if offset.Magnitude < 0.1 then
		return
	end

	local score = 0
	local record = Bot.dashMemory[root]
	if record and now - record.last < 2.5 then
		score += 0.35 + 0.1 * math.min(record.count, 3)
	end

	local endedAt = lastMoveEnd[root]
	if endedAt and now - endedAt < Settings.hookWindow + 0.3 then
		score += 0.4
	end

	local velocity = root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
	local direction = offset.Unit
	local sideways = (velocity - direction * velocity:Dot(direction)).Magnitude
	if sideways > 8 then
		score += 0.3
	end

	if score >= 0.5 then
		Bot.armed = { root = root, untilAt = now + 0.4 }
	elseif Bot.armed and (Bot.armed.root ~= root or now > Bot.armed.untilAt) then
		Bot.armed = nil
	end
end

---Handle one remote the game fires: our own M1s and dashes teach the engine.
---@param remote Instance
function Bot.onRemote(remote, ...)
	if remote.Name ~= "Communicate" then
		return
	end

	local args = ...
	if type(args) ~= "table" then
		return
	end

	if args.Goal == "LeftClick" then
		Bot.selfLastM1 = os.clock()
	end

	if args.Dash and args.Goal == "KeyPress" then
		local dashKinds = { [Enum.KeyCode.W] = "FRONT", [Enum.KeyCode.S] = "BACK", [Enum.KeyCode.A] = "LEFT", [Enum.KeyCode.D] = "RIGHT" }
		local kind = dashKinds[args.Dash]
		Bot.expectDash = kind and { kind = kind, at = os.clock() } or nil
	end
end

---Decide whether a call the game itself made should be dropped.
---Touching the screen makes the game release or re-press block, which flickers
---auto block, so those are swallowed while auto block is holding it.
---@param remote Instance
---@return boolean
function Bot.filterRemote(remote, ...)
	if remote.Name ~= "Communicate" then
		return false
	end

	local args = ...
	if type(args) ~= "table" or args.Key ~= BLOCK_KEY then
		return false
	end

	if args.Goal ~= "KeyRelease" and args.Goal ~= "KeyPress" then
		return false
	end

	return blockDown and (os.clock() < blockUntil or heldBlocks > 0)
end

---Hook FireServer once so we can see the game's own input remote calls.
function Bot.installHook()
	-- An older hook from a previous execute reads CompLarperRecord; silence it so calls are not counted twice.
	shared.CompLarperRecord = nil
	shared.CompLarperRecord2 = Bot.onRemote
	shared.CompLarperFilter = Bot.filterRemote

	if shared.CompLarperHooked2 or not (hookmetamethod and getnamecallmethod and newcclosure) then
		return
	end

	local old
	old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		local method = getnamecallmethod()
		local record = shared.CompLarperRecord2
		local filter = shared.CompLarperFilter
		if filter and method == "FireServer" and not checkcaller() then
			local ok, drop = pcall(filter, self, ...)
			if ok and drop then
				return
			end

			if setnamecallmethod then
				setnamecallmethod(method)
			end
		end

		if record and method == "FireServer" and not checkcaller() then
			pcall(record, self, ...)
			if setnamecallmethod then
				setnamecallmethod(method)
			end
		end

		return old(self, ...)
	end))
	shared.CompLarperHooked2 = true
end

---Handle key presses: bind capture, the window key and the feature toggle keys.
---@param input InputObject
---@param processed boolean
function Bot.onKey(input, processed)
	-- Taps and clicks carry KeyCode.Unknown; only real keyboard keys may bind or toggle.
	if input.UserInputType ~= Enum.UserInputType.Keyboard or input.KeyCode == Enum.KeyCode.Unknown then
		return
	end

	-- A keybind row is waiting for its key.
	if bindCapture then
		bindCapture(input.KeyCode)
		return
	end

	if processed then
		return
	end

	local code = input.KeyCode
	if code.Name == Settings.keyMenu then
		CompLarper.toggleWindow()
		return
	end

	if Settings.keyPanic ~= "None" and code.Name == Settings.keyPanic then
		CompLarper.panic()
		return
	end

	if code == Enum.KeyCode.K and userInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
		CompLarper.focusSearch()
		return
	end

	if Settings.keyDrawPattern ~= "None" and Settings.keyDrawPattern ~= "Unknown" and code.Name == Settings.keyDrawPattern then
		CompLarper.startPattern()
		return
	end

	for _, bind in ipairs(TOGGLE_BINDS) do
		local bound = Settings[bind.key]
		if bound ~= "None" and bound ~= "Unknown" and bound == code.Name then
			Bot.toggle(bind)
			break
		end
	end
end

---Drop dash ids that were wrongly learned from M1 animations.
function Bot.cleanLearned()
	for _, bucket in ipairs({ learned.back, learned.front, learned.left, learned.right }) do
		for id in pairs(bucket) do
			if learned.m1[id] then
				bucket[id] = nil
			end
		end
	end
end

---Reset toggle keybinds that were saved as Unknown, which every screen tap matches.
function Bot.cleanBinds()
	for _, bind in ipairs(TOGGLE_BINDS) do
		if Settings[bind.key] == "Unknown" then
			Settings[bind.key] = "None"
			local refresh = uiRefreshers[bind.key]
			if refresh then
				refresh(true)
			end
		end
	end
end


-- Interface state.
local infoRows = {}
local pages = {}
local tabButtons = {}
local orders = setmetatable({}, { __mode = "k" })
local activeTab = nil
local window = nil
local launcher = nil
local activeDrag = nil
local infoAccumulator = 0
local glass = {}
local particles = {}
local backdrop = nil
local backdropFx = nil
local backdropGradient = nil
local sidebarFrame = nil
local lastTransparency = nil

-- Everything the premium layer adds lives in one table to stay under the local limit.
local UI = {
	themes = {
		{ name = "Blossom", accent = Color3.fromRGB(255, 158, 190), dark = Color3.fromRGB(190, 90, 140) },
		{ name = "Sunset", accent = Color3.fromRGB(255, 150, 120), dark = Color3.fromRGB(170, 70, 130) },
		{ name = "Teal", accent = Color3.fromRGB(94, 234, 212), dark = Color3.fromRGB(45, 140, 128) },
		{ name = "Violet", accent = Color3.fromRGB(167, 139, 250), dark = Color3.fromRGB(99, 80, 170) },
		{ name = "Rose", accent = Color3.fromRGB(251, 113, 133), dark = Color3.fromRGB(160, 62, 80) },
		{ name = "Amber", accent = Color3.fromRGB(251, 191, 36), dark = Color3.fromRGB(150, 110, 20) },
		{ name = "Azure", accent = Color3.fromRGB(96, 165, 250), dark = Color3.fromRGB(52, 100, 170) },
	},
	themeNames = { "Blossom", "Sunset", "Teal", "Violet", "Rose", "Amber", "Azure" },
	theme = "Blossom",
	themed = {},
	sections = {},
	sectionOf = setmetatable({}, { __mode = "k" }),
	pageNames = setmetatable({}, { __mode = "k" }),
	tabOrder = {},
	badges = {},
	toasts = {},
	toastCount = 0,
	hudAccumulator = 0,
	hudFrames = 0,
	saveAccumulator = 0,
	autoWasOn = false,
	snapshot = nil,
	query = "",
	open = true,
	token = 0,
	defaults = {},
	refreshList = {},
	decor = {},
	makers = {},
	homeUpdaters = {},
	homeReady = false,
	homeTick = 0,
	angle = 0,
	favApplied = nil,
	autosavePath = "CompLarper/Auto.json",
	-- Collapsed sections survive re-executes.
	collapsed = shared.CompLarperCollapsed or {},
}
shared.CompLarperCollapsed = UI.collapsed

-- Defaults come from the untouched settings so right click can restore them.
for key, value in pairs(Settings) do
	UI.defaults[key] = value
end

---Round a number to four decimals so slider steps carry no float noise.
---@param value number
---@return number
local function roundValue(value)
	return math.floor(value * 10000 + 0.5) / 10000
end

---Check whether an input is a click or a tap.
---@param input InputObject
---@return boolean
local function isPointer(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

---Check whether an input moves the pointer or a finger.
---@param input InputObject
---@return boolean
local function isPointerMove(input)
	return input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch
end

---Next layout order inside a parent.
---@param parent Instance
---@return number
local function nextOrder(parent)
	orders[parent] = (orders[parent] or 0) + 1
	return orders[parent]
end

---Count the animation ids learned for a move.
---@param name string
---@return number
local function countLearned(name)
	local count = 0
	for _ in pairs(learned[name]) do
		count += 1
	end

	return count
end

---Bind a color property to a theme key so theme changes recolor it.
---@param instance Instance
---@param property string
---@param key string?
---@return Instance
local function themeBind(instance, property, key)
	key = key or "accent"
	instance[property] = COLORS[key]
	table.insert(UI.themed, { instance = instance, property = property, key = key })
	return instance
end

---Give a gui object rounded corners.
---@param parent GuiObject
---@param radius number
local function corner(parent, radius)
	return newInstance("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

---Draw a thin themed outline around a gui object.
---@param parent GuiObject
---@param transparency number?
---@param thickness number?
local function outline(parent, transparency, thickness)
	local stroke = newInstance("UIStroke", {
		Transparency = transparency or 0.85,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)

	return themeBind(stroke, "Color")
end

---Slide a short message in from the corner of the screen.
---@param text string
---@param kind string? "good", "bad", "dim" or nil for the accent color.
local function notify(text, kind)
	local stack = UI.toastHolder
	if not Settings.toasts or not stack then
		return
	end

	local color = COLORS.accent
	if kind == "good" then
		color = COLORS.good
	elseif kind == "bad" then
		color = COLORS.bad
	elseif kind == "dim" then
		color = COLORS.dim
	end

	-- Keep the stack short; the oldest toast leaves early.
	if #UI.toasts >= 4 then
		local oldest = table.remove(UI.toasts, 1)
		if oldest.Parent then
			oldest:Destroy()
		end
	end

	UI.toastCount += 1
	local slot = newInstance("Frame", {
		Size = UDim2.fromOffset(240, 34),
		BackgroundTransparency = 1,
		LayoutOrder = UI.toastCount,
	}, stack)
	local card = newInstance("Frame", {
		Position = UDim2.fromOffset(260, 0),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = COLORS.bg,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
	}, slot)
	corner(card, 8)
	newInstance("UIStroke", { Color = color, Transparency = 0.6, Thickness = 1 }, card)
	corner(newInstance("Frame", {
		Position = UDim2.fromOffset(8, 6),
		Size = UDim2.new(0, 3, 1, -12),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
	}, card), 2)
	newInstance("TextLabel", {
		Position = UDim2.fromOffset(20, 0),
		Size = UDim2.new(1, -28, 1, 0),
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
	}, card)

	table.insert(UI.toasts, slot)
	tween(card, { Position = UDim2.fromOffset(0, 0) }, SMOOTH)

	task.delay(2.4, function()
		if not slot.Parent then
			return
		end

		tween(card, { Position = UDim2.fromOffset(260, 0) }, QUICK)
		task.wait(0.15)

		local index = table.find(UI.toasts, slot)
		if index then
			table.remove(UI.toasts, index)
		end
		slot:Destroy()
	end)
end

---Brighten a button while the pointer is over it.
---@param button GuiButton
---@param rest function Returns the resting color.
---@param amount number?
local function hover(button, rest, amount)
	connect(button.MouseEnter, function()
		tween(button, { BackgroundColor3 = rest():Lerp(Color3.new(1, 1, 1), amount or 0.12) }, QUICK)
	end)
	connect(button.MouseLeave, function()
		tween(button, { BackgroundColor3 = rest() }, QUICK)
	end)
end

---Default value of a setting.
---@param key string
---@return any
local function defaultOf(key)
	local value = UI.defaults[key]
	if value ~= nil then
		return value
	end

	-- Whitelist entries have no default row and start off.
	if type(Settings[key]) == "boolean" then
		return false
	end

	return Settings[key]
end

---Restore one setting to its default and refresh its control.
---@param key string
---@param title string
---@param refresh function
local function resetControl(key, title, refresh)
	local value = defaultOf(key)
	if Settings[key] == value then
		return
	end

	Settings[key] = value
	refresh(true)
	notify(title .. " reset", "dim")
end

---Reset a setting when any of the given objects is right clicked.
---@param targets GuiObject[]
---@param key string
---@param title string
---@param refresh function
local function bindReset(targets, key, title, refresh)
	for _, target in ipairs(targets) do
		connect(target.InputBegan, function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton2 then
				resetControl(key, title, refresh)
			end
		end)
	end
end

---Set the accent colors from a theme name.
---@param name string
---@return boolean
local function setThemeColors(name)
	for _, theme in ipairs(UI.themes) do
		if theme.name == name then
			COLORS.accent = theme.accent
			COLORS.accentDark = theme.dark
			UI.theme = name
			return true
		end
	end

	return false
end

---Show one page and highlight its tab.
---@param name string
---@param instant boolean? Skip the slide in.
local function selectTab(name, instant)
	if not pages[name] then
		return
	end

	local changed = activeTab ~= name
	activeTab = name
	for pageName, page in pairs(pages) do
		page.Visible = pageName == name
	end

	if changed and not instant then
		local page = pages[name]
		page.Position = UDim2.fromOffset(0, 12)
		tween(page, { Position = UDim2.fromOffset(0, 0) }, SMOOTH)
	end

	for buttonName, button in pairs(tabButtons) do
		local selected = buttonName == name
		tween(button, {
			BackgroundTransparency = selected and 0.05 or 1,
			BackgroundColor3 = COLORS.accent,
			TextColor3 = selected and COLORS.ink or COLORS.dim,
		}, QUICK)

		local bar = button:FindFirstChild("Bar")
		if bar then
			bar.BackgroundColor3 = COLORS.accent
			tween(bar, { Size = UDim2.fromOffset(3, selected and 16 or 0) }, QUICK)
		end
	end
end

---Switch the accent theme and recolor everything already built.
---@param name string
local function applyTheme(name)
	if not setThemeColors(name) then
		return
	end

	for index = #UI.themed, 1, -1 do
		local entry = UI.themed[index]
		if entry.instance.Parent then
			tween(entry.instance, { [entry.property] = COLORS[entry.key] }, SMOOTH)
		else
			table.remove(UI.themed, index)
		end
	end

	for _, refresh in pairs(uiRefreshers) do
		pcall(refresh, false)
	end

	if activeTab then
		selectTab(activeTab, true)
	end
end

---Update the changed dot and the pin of every row copy of a setting.
---@param key string
local function refreshDecor(key)
	local list = UI.decor[key]
	if not list then
		return
	end

	local modified = Settings[key] ~= defaultOf(key)
	for index = #list, 1, -1 do
		local entry = list[index]
		if entry.anchor.Parent then
			entry.dot.Visible = modified
		else
			table.remove(list, index)
		end
	end
end

---Chain a refresh onto a setting so every copy of its row stays in sync.
---@param key string
---@param refresh function
---@param anchor Instance The row; copies that left the tree are dropped.
local function register(key, refresh, anchor)
	local list = UI.refreshList[key]
	if not list then
		list = {}
		UI.refreshList[key] = list
	end

	table.insert(list, { fn = refresh, anchor = anchor })
	uiRefreshers[key] = function(animate)
		for index = #list, 1, -1 do
			local entry = list[index]
			if entry.anchor.Parent then
				entry.fn(animate)
			else
				table.remove(list, index)
			end
		end

		refreshDecor(key)
	end
end

---Add the changed from default dot to a setting row.
---@param row Frame
---@param key string
---@param title string
local function decorateRow(row, key, title)
	if key:sub(1, 3) == "wl_" then
		return
	end

	local dot = newInstance("Frame", {
		Position = UDim2.fromOffset(-8, 6),
		Size = UDim2.fromOffset(4, 4),
		BorderSizePixel = 0,
		Visible = false,
	}, row)
	themeBind(dot, "BackgroundColor3")
	corner(dot, 2)

	UI.decor[key] = UI.decor[key] or {}
	table.insert(UI.decor[key], { anchor = row, dot = dot })
	refreshDecor(key)
end

---Add a scrolling page to the window and a tab button for it.
---@param name string
---@param order number
---@param content Frame
---@param sidebar Frame
---@return ScrollingFrame
local function addPage(name, order, content, sidebar)
	local page = newInstance("ScrollingFrame", {
		Name = name,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Visible = false,
	}, content)
	themeBind(page, "ScrollBarImageColor3", "accentDark")
	newInstance("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, page)
	newInstance("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 10), PaddingRight = UDim.new(0, 6) }, page)
	pages[name] = page
	UI.pageNames[page] = name
	table.insert(UI.tabOrder, order == 0 and 1 or #UI.tabOrder + 1, name)

	local button = newInstance("TextButton", {
		Size = UDim2.fromOffset(0, 28),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = COLORS.accent,
		BackgroundTransparency = 1,
		Text = name,
		TextColor3 = COLORS.dim,
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		AutoButtonColor = false,
		LayoutOrder = order,
	}, sidebar)
	corner(button, 14)
	newInstance("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, button)
	outline(button, 0.7)
	UI.badges[name] = newInstance("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 8, 0, -2),
		Size = UDim2.fromOffset(22, 14),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.dim,
		Font = Enum.Font.GothamBold,
		TextSize = 10,
	}, button)
	tabButtons[name] = button

	-- Unselected tabs light up softly under the pointer.
	connect(button.MouseEnter, function()
		if activeTab ~= name then
			tween(button, { BackgroundTransparency = 0.93 }, QUICK)
		end
	end)
	connect(button.MouseLeave, function()
		if activeTab ~= name then
			tween(button, { BackgroundTransparency = 1 }, QUICK)
		end
	end)

	return page
end

---Show or hide the rows of a section from its collapsed flag and the search text.
---@param section table
local function refreshSection(section)
	local searching = UI.query ~= ""
	local titleHit = searching and section.title:lower():find(UI.query, 1, true) ~= nil
	local matches = 0

	for index = #section.rows, 1, -1 do
		local entry = section.rows[index]
		if not entry.row.Parent then
			table.remove(section.rows, index)
		else
			local match = not searching or titleHit or entry.text:find(UI.query, 1, true) ~= nil
			entry.row.Visible = match and (searching or not section.collapsed)
			if match then
				matches += 1
			end
		end
	end

	section.card.Visible = not searching or titleHit or matches > 0
	section.chevron.Text = section.collapsed and "+" or "–"
	section.matches = searching and matches or 0
end

---Start a collapsible card with a heading on a page.
---@param page ScrollingFrame
---@param title string
---@return Frame
local function addSection(page, title)
	local card = newInstance("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = COLORS.frost,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		LayoutOrder = nextOrder(page),
	}, page)
	corner(card, 12)
	CompLarper.frost(card)
	table.insert(glass, card)
	newInstance("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, card)

	-- The header stays at layout order 1; the whitelist rebuild depends on it.
	local header = newInstance("TextButton", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		LayoutOrder = nextOrder(card),
	}, card)
	corner(themeBind(newInstance("Frame", {
		Position = UDim2.fromOffset(10, 9),
		Size = UDim2.fromOffset(3, 12),
		BorderSizePixel = 0,
	}, header), "BackgroundColor3"), 2)
	themeBind(newInstance("TextLabel", {
		Position = UDim2.fromOffset(20, 0),
		Size = UDim2.new(1, -50, 1, 0),
		BackgroundTransparency = 1,
		Text = title:upper(),
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
	}, header), "TextColor3")
	local chevron = newInstance("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 0),
		Size = UDim2.fromOffset(20, 30),
		BackgroundTransparency = 1,
		Text = "–",
		TextColor3 = COLORS.dim,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
	}, header)

	local key = (UI.pageNames[page] or "?") .. "/" .. title
	local section = {
		card = card,
		title = title,
		page = UI.pageNames[page],
		rows = {},
		chevron = chevron,
		collapsed = UI.collapsed[key] == true,
		matches = 0,
	}
	table.insert(UI.sections, section)
	UI.sectionOf[card] = section

	connect(header.MouseButton1Click, function()
		section.collapsed = not section.collapsed
		UI.collapsed[key] = section.collapsed or nil
		refreshSection(section)
	end)

	return card
end

---Give a card a frosted glass look: a pale sheen from the top and a bright edge.
---@param card GuiObject
function CompLarper.frost(card)
	newInstance("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(176, 166, 204)),
		}),
		Rotation = 90,
	}, card)
	newInstance("UIStroke", {
		Color = Color3.new(1, 1, 1),
		Transparency = 0.68,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, card)
end

---Build a row with a title and a wrapped subtitle on the left; controls go on the right.
---@param card Frame
---@param title string
---@param subtitle string?
---@return Frame
local function createRow(card, title, subtitle)
	local row = newInstance("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(card),
	}, card)
	newInstance("UIPadding", {
		PaddingTop = UDim.new(0, 7),
		PaddingBottom = UDim.new(0, 7),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
	}, row)

	-- Hairline above each row; anchored to the top so the automatic size cannot feed back on it.
	newInstance("Frame", {
		Position = UDim2.fromOffset(0, -7),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
	}, row)

	local text = newInstance("Frame", {
		Name = "Body",
		Size = UDim2.new(1, -164, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, row)
	newInstance("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, text)
	newInstance("TextLabel", {
		Name = "Title",
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundTransparency = 1,
		Text = title,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		LayoutOrder = 1,
	}, text)

	if subtitle then
		newInstance("TextLabel", {
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Text = subtitle,
			TextColor3 = COLORS.dim,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			Font = Enum.Font.Gotham,
			TextSize = 10,
			LayoutOrder = 2,
		}, text)
	end

	local section = UI.sectionOf[card]
	if section then
		table.insert(section.rows, { row = row, text = (title .. " " .. (subtitle or "")):lower() })
		if section.collapsed or UI.query ~= "" then
			refreshSection(section)
		end
	end

	return row
end

---Add an on/off switch bound to a setting.
---@param card Frame
---@param title string
---@param subtitle string?
---@param key string
local function addSwitch(card, title, subtitle, key)
	UI.makers[key] = function(target)
		addSwitch(target, title, subtitle, key)
	end

	local row = createRow(card, title, subtitle)
	local pill = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(42, 22),
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = COLORS.off,
	}, row)
	corner(pill, 11)
	local knob = newInstance("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.fromOffset(18, 18),
		Position = UDim2.new(0, 2, 0.5, 0),
		BackgroundColor3 = COLORS.text,
		BorderSizePixel = 0,
	}, pill)
	corner(knob, 9)

	local function rest()
		return Settings[key] == true and COLORS.accent or COLORS.off
	end

	local function refresh(animate)
		local on = Settings[key] == true
		local position = on and UDim2.new(0, 22, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
		if animate then
			tween(pill, { BackgroundColor3 = rest() }, QUICK)
			tween(knob, { Position = position }, QUICK)
		else
			pill.BackgroundColor3 = rest()
			knob.Position = position
		end
	end

	refresh(false)
	register(key, refresh, row)
	decorateRow(row, key, title)
	hover(pill, rest, 0.1)
	bindReset({ row, pill }, key, title, refresh)
	connect(pill.MouseButton1Click, function()
		Settings[key] = not Settings[key]
		refresh(true)
		notify(title .. (Settings[key] and " enabled" or " disabled"), Settings[key] and "good" or "dim")
	end)
end

---Add a draggable slider bound to a numeric setting. Click the value to type one.
---@param card Frame
---@param title string
---@param subtitle string?
---@param key string
---@param min number
---@param max number
---@param step number
---@param suffix string?
local function addSlider(card, title, subtitle, key, min, max, step, suffix)
	UI.makers[key] = function(target)
		addSlider(target, title, subtitle, key, min, max, step, suffix)
	end

	local row = createRow(card, title, subtitle)
	local control = newInstance("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(150, 30),
		BackgroundTransparency = 1,
	}, row)
	local valueBox = newInstance("TextBox", {
		Size = UDim2.new(1, 0, 0, 13),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
		ClearTextOnFocus = false,
	}, control)
	local hit = newInstance("TextButton", {
		Position = UDim2.fromOffset(0, 14),
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
	}, control)
	local track = newInstance("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = COLORS.off,
		BorderSizePixel = 0,
	}, hit)
	corner(track, 3)
	local fill = newInstance("Frame", { Size = UDim2.fromScale(0, 1), BorderSizePixel = 0 }, track)
	themeBind(fill, "BackgroundColor3")
	corner(fill, 3)
	local knob = newInstance("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(12, 12),
		BackgroundColor3 = COLORS.text,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, track)
	corner(knob, 6)

	local function render()
		local current = Settings[key] or min
		local alpha = math.clamp((current - min) / (max - min), 0, 1)
		fill.Size = UDim2.fromScale(alpha, 1)
		knob.Position = UDim2.fromScale(alpha, 0.5)
		if step < 1 then
			valueBox.Text = string.format("%.2f", current) .. (suffix or "")
		else
			valueBox.Text = string.format("%d", math.floor(current + 0.5)) .. (suffix or "")
		end
	end

	---Snap a raw number to the slider step and range.
	local function snap(raw)
		return math.clamp(roundValue(min + math.floor((raw - min) / step + 0.5) * step), min, max)
	end

	local function setFromX(x)
		local alpha = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		Settings[key] = snap(min + (max - min) * alpha)
		render()
	end

	render()
	register(key, render, row)
	decorateRow(row, key, title)
	bindReset({ row, hit }, key, title, render)

	connect(hit.InputBegan, function(input)
		if isPointer(input) then
			activeDrag = setFromX
			setFromX(input.Position.X)
		end
	end)
	connect(hit.MouseEnter, function()
		tween(knob, { Size = UDim2.fromOffset(15, 15) }, QUICK)
	end)
	connect(hit.MouseLeave, function()
		tween(knob, { Size = UDim2.fromOffset(12, 12) }, QUICK)
	end)

	-- Typing an exact value.
	connect(valueBox.Focused, function()
		valueBox.Text = (valueBox.Text:gsub("[^%d%.%-]", ""))
	end)
	connect(valueBox.FocusLost, function()
		local number = tonumber((valueBox.Text:gsub("[^%d%.%-]", "")))
		if number then
			Settings[key] = snap(number)
		end
		render()
	end)
end

---Add a button that steps through a list of options; shift click goes back.
---@param card Frame
---@param title string
---@param subtitle string?
---@param key string
---@param options string[]
local function addCycle(card, title, subtitle, key, options)
	UI.makers[key] = function(target)
		addCycle(target, title, subtitle, key, options)
	end

	local row = createRow(card, title, subtitle)
	local button = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(120, 24),
		BackgroundColor3 = COLORS.off,
		Text = tostring(Settings[key]),
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
		AutoButtonColor = false,
	}, row)
	corner(button, 6)

	local function refresh()
		button.Text = tostring(Settings[key])
	end

	register(key, refresh, row)
	decorateRow(row, key, title)
	hover(button, function()
		return COLORS.off
	end)
	bindReset({ row, button }, key, title, refresh)
	connect(button.MouseButton1Click, function()
		local index = table.find(options, Settings[key]) or 0
		local direction = userInputService:IsKeyDown(Enum.KeyCode.LeftShift) and -1 or 1
		Settings[key] = options[(index - 1 + direction) % #options + 1]
		refresh()
	end)
end

---Add a key capture button bound to a setting. Backspace restores the default, Escape cancels.
---@param card Frame
---@param title string
---@param subtitle string?
---@param key string
local function addKeybind(card, title, subtitle, key)
	UI.makers[key] = function(target)
		addKeybind(target, title, subtitle, key)
	end

	local row = createRow(card, title, subtitle)
	local button = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(100, 24),
		BackgroundColor3 = COLORS.off,
		Text = tostring(Settings[key]),
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
		AutoButtonColor = false,
	}, row)
	corner(button, 6)

	local function refresh()
		local value = tostring(Settings[key])
		button.Text = value
		button.TextColor3 = value == "None" and COLORS.dim or COLORS.text
	end

	refresh()
	register(key, refresh, row)
	decorateRow(row, key, title)
	hover(button, function()
		return COLORS.off
	end)
	bindReset({ row }, key, title, refresh)
	connect(button.MouseButton1Click, function()
		button.Text = "press a key"
		button.TextColor3 = COLORS.accent
		bindCapture = function(code)
			bindCapture = nil
			if code == Enum.KeyCode.Escape then
				refresh()
				return
			end

			if code == Enum.KeyCode.Backspace then
				Settings[key] = defaultOf(key)
				refresh()
				return
			end

			Settings[key] = code.Name
			refresh()

			-- A key can only drive one feature; the older bind gives it up.
			for _, bind in ipairs(TOGGLE_BINDS) do
				if bind.key ~= key and Settings[bind.key] == code.Name then
					Settings[bind.key] = "None"
					local other = uiRefreshers[bind.key]
					if other then
						other(false)
					end
					notify(code.Name .. " moved from " .. bind.title, "dim")
				end
			end
		end
	end)
end

---Add a button row that runs a callback. A confirm button needs a second click within 2.5s.
---@param card Frame
---@param title string
---@param subtitle string?
---@param buttonText string
---@param callback function
---@param confirm boolean?
local function addAction(card, title, subtitle, buttonText, callback, confirm)
	local row = createRow(card, title, subtitle)
	local armed = false
	local button = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(80, 24),
		Text = buttonText,
		TextColor3 = COLORS.ink,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		AutoButtonColor = false,
	}, row)
	themeBind(button, "BackgroundColor3")
	corner(button, 6)

	local function rest()
		return armed and COLORS.warn or COLORS.accent
	end

	hover(button, rest, 0.18)
	connect(button.MouseButton1Click, function()
		if confirm and not armed then
			armed = true
			button.Text = "Sure?"
			tween(button, { BackgroundColor3 = COLORS.warn }, QUICK)
			task.delay(2.5, function()
				if armed and button.Parent then
					armed = false
					button.Text = buttonText
					tween(button, { BackgroundColor3 = COLORS.accent }, QUICK)
				end
			end)
			return
		end

		armed = false
		button.Text = buttonText
		button.BackgroundColor3 = Color3.new(1, 1, 1)
		tween(button, { BackgroundColor3 = COLORS.accent }, SMOOTH)
		callback()
	end)
end

---Add a read only row whose value refreshes while the window is open.
---@param card Frame
---@param title string
---@param getText function
local function addInfo(card, title, getText)
	local row = createRow(card, title)
	local label = newInstance("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(150, 16),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Font = Enum.Font.Gotham,
		TextSize = 11,
	}, row)

	table.insert(infoRows, { label = label, get = getText })
end

---Add a card holding a block of text that refreshes while its tab is open.
---@param page ScrollingFrame
---@param pageName string
---@param title string
---@param getText function
local function addTextCard(page, pageName, title, getText)
	local card = addSection(page, title)
	local label = newInstance("TextLabel", {
		Size = UDim2.new(1, -24, 0, 0),
		Position = UDim2.fromOffset(12, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.dim,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = Enum.Font.Code,
		TextSize = 11,
		LayoutOrder = nextOrder(card),
	}, card)
	newInstance("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 10) }, card)

	local section = UI.sectionOf[card]
	table.insert(section.rows, { row = label, text = title:lower() })
	if section.collapsed then
		refreshSection(section)
	end

	table.insert(infoRows, {
		label = label,
		get = function()
			return activeTab == pageName and getText() or label.Text
		end,
	})
end

---Apply the search text to every section, the tab badges and the empty message.
local function refreshSearch()
	local query = UI.query
	local perPage = {}
	local total = 0

	for _, section in ipairs(UI.sections) do
		refreshSection(section)
		perPage[section.page] = (perPage[section.page] or 0) + section.matches
		total += section.matches
	end

	for name, badge in pairs(UI.badges) do
		badge.Text = query ~= "" and tostring(perPage[name] or 0) or ""
	end

	if UI.emptyLabel then
		UI.emptyLabel.Visible = query ~= "" and total == 0
	end

	-- Jump to the first tab that has a hit when the current one has none.
	if query ~= "" and (perPage[activeTab] or 0) == 0 then
		for _, name in ipairs(UI.tabOrder) do
			if (perPage[name] or 0) > 0 then
				selectTab(name)
				break
			end
		end
	end
end

---Refresh every info row a few times a second while the window is shown.
---@param delta number
function CompLarper.updateInfo(delta)
	infoAccumulator += delta
	if infoAccumulator < 0.25 or not window or not window.Visible then
		return
	end
	infoAccumulator = 0

	for _, row in ipairs(infoRows) do
		if row.label.Parent then
			local ok, text = pcall(row.get)
			if ok and row.label.Text ~= tostring(text) then
				row.label.Text = tostring(text)
			end
		end
	end
end

---Pick a blossom pink for a bloom or petal.
---@param tone number 0 is the deepest pink, 1 the palest.
---@return Color3
function CompLarper.blossomColor(tone)
	return Color3.fromRGB(255, 140, 186):Lerp(Color3.new(1, 1, 1), 0.4 + tone * 0.45)
end

---Draw a line as a rotated bar centered between its two ends.
---@return Frame
---@param parent GuiObject
---@param x1 number
---@param y1 number
---@param x2 number
---@param y2 number
---@param thickness number
---@param color Color3
function CompLarper.addBar(parent, x1, y1, x2, y2, thickness, color)
	local dx, dy = x2 - x1, y2 - y1
	return newInstance("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset((x1 + x2) / 2, (y1 + y2) / 2),
		Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy) + 1, thickness),
		Rotation = math.deg(math.atan2(dy, dx)),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, parent)
end

---Grow a branch recursively and pile blossom clusters on the tips.
---@param tree table
---@param rng Random
---@param x number
---@param y number
---@param angle number
---@param length number
---@param thickness number
---@param depth number
function CompLarper.growBranch(tree, rng, x, y, angle, length, thickness, depth)
	local x2 = x + math.cos(angle) * length
	local y2 = y + math.sin(angle) * length
	CompLarper.addBar(tree.frame, x, y, x2, y2, thickness, tree.bark)

	if depth <= 1 then
		for _ = 1, 4 do
			local size = (20 + rng:NextNumber() * 26) * tree.scale
			local tone = rng:NextNumber()
			local bloom = newInstance("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(
					x2 + (rng:NextNumber() - 0.5) * 40 * tree.scale,
					y2 + (rng:NextNumber() - 0.5) * 32 * tree.scale
				),
				Size = UDim2.fromOffset(size, size),
				BackgroundColor3 = CompLarper.blossomColor(tone),
				BackgroundTransparency = 0.06 + rng:NextNumber() * 0.22 + tree.haze * 0.25,
				BorderSizePixel = 0,
				ZIndex = 0,
			}, tree.frame)
			corner(bloom, size)
			table.insert(UI.blooms, { frame = bloom, tone = tone })
		end
	end

	if depth == 0 then
		return
	end

	local count = depth > 2 and 2 or 3
	for index = 1, count do
		local spread = (index - (count + 1) / 2) * 0.5 + (rng:NextNumber() - 0.5) * 0.35
		local childLength = length * (0.7 + rng:NextNumber() * 0.12)
		CompLarper.growBranch(tree, rng, x2, y2, angle + spread, childLength, math.max(thickness * 0.68, 2), depth - 1)
	end
end

---Plant one blossom tree at the bottom of the backdrop.
---@param parent GuiObject
---@param xScale number
---@param scale number
---@param haze number 0 is a crisp foreground tree, 1 a faded distant one.
---@param seed number
function CompLarper.buildTree(parent, xScale, scale, haze, seed)
	local width, height = 340 * scale, 420 * scale
	local frame = newInstance("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(xScale, 0, 1.04, 0),
		Size = UDim2.fromOffset(width, height),
		BackgroundTransparency = 1,
		ZIndex = 0,
	}, parent)

	local rng = Random.new(seed)
	local tree = {
		frame = frame,
		scale = scale,
		haze = haze,
		bark = Color3.fromRGB(74, 40, 62):Lerp(Color3.fromRGB(210, 140, 180), haze),
	}
	local lean = (rng:NextNumber() - 0.5) * 0.2
	CompLarper.growBranch(tree, rng, width / 2, height, -math.pi / 2 + lean, 120 * scale, 14 * scale, 3)
	table.insert(UI.trees, { frame = frame, phase = seed })
end

---Add a soft fade to the top or bottom edge of the scene.
---@param parent GuiObject
---@param top boolean
function CompLarper.addShade(parent, top)
	local shade = newInstance("Frame", {
		AnchorPoint = Vector2.new(0, top and 0 or 1),
		Position = UDim2.fromScale(0, top and 0 or 1),
		Size = UDim2.fromScale(1, 0.32),
		BackgroundColor3 = Color3.fromRGB(70, 24, 66),
		BorderSizePixel = 0,
		ZIndex = 0,
	}, parent)
	newInstance("UIGradient", {
		Rotation = top and 90 or 270,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, shade)
end

---Build the blossom scene: sky, stars, sun and rays, hills, mist, trees, bokeh and petals.
---@param parent GuiObject
function CompLarper.buildScene(parent)
	UI.blooms, UI.trees, UI.stars, UI.mist, UI.hills, UI.rays, UI.bokeh = {}, {}, {}, {}, {}, {}, {}
	table.clear(particles)

	for index = 1, 46 do
		local size = index <= 8 and 4 or math.random(2, 3)
		local star = newInstance("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(math.random(), math.random() * 0.38),
			Size = UDim2.fromOffset(size, size),
			BackgroundColor3 = Color3.fromRGB(255, 244, 250),
			BackgroundTransparency = 0.6,
			BorderSizePixel = 0,
			ZIndex = 0,
		}, parent)
		corner(star, 4)
		table.insert(UI.stars, { frame = star, phase = math.random() * 6 })
	end

	-- Light rays fanning down from the sun.
	for index, angle in ipairs({ 30, 58, 84, 110, 138 }) do
		local length = 560
		local ray = newInstance("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.62, math.cos(math.rad(angle)) * length / 2, 0.36, math.sin(math.rad(angle)) * length / 2),
			Size = UDim2.fromOffset(length, 34 + index * 6),
			Rotation = angle,
			BackgroundColor3 = Color3.fromRGB(255, 236, 240),
			BorderSizePixel = 0,
			ZIndex = 0,
		}, parent)
		newInstance("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.82),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, ray)
		table.insert(UI.rays, { frame = ray, angle = angle, phase = index * 1.3 })
	end

	-- Sun: soft rings around a bright disc.
	UI.sun = {}
	for index = 5, 0, -1 do
		local size = 80 + index * 44
		local ring = newInstance("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.62, 0.36),
			Size = UDim2.fromOffset(size, size),
			BackgroundColor3 = Color3.fromRGB(255, 246, 240),
			BackgroundTransparency = index == 0 and 0.04 or 0.94,
			BorderSizePixel = 0,
			ZIndex = 0,
		}, parent)
		corner(ring, size)
		table.insert(UI.sun, { frame = ring, base = index == 0 and 0.04 or 0.94, index = index })
	end

	-- Hills fade into the mist toward their lower edge.
	for index = 1, 2 do
		local hill = newInstance("Frame", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(index == 1 and 0.3 or 0.72, 0.72 + index * 0.07),
			Size = UDim2.fromScale(1.1, 0.9),
			BackgroundColor3 = index == 1 and Color3.fromRGB(232, 146, 196) or Color3.fromRGB(204, 116, 174),
			BorderSizePixel = 0,
			ZIndex = 0,
		}, parent)
		corner(hill, 1000)
		newInstance("UIGradient", {
			Rotation = 90,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.18),
				NumberSequenceKeypoint.new(1, 0.7),
			}),
		}, hill)
		table.insert(UI.hills, hill)
	end

	for index = 1, 3 do
		local mist = newInstance("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(340, 18),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0.86,
			BorderSizePixel = 0,
			ZIndex = 0,
		}, parent)
		corner(mist, 9)
		table.insert(UI.mist, { frame = mist, x = index * 0.35, y = 0.54 + index * 0.1, speed = 0.01 + index * 0.004 })
	end

	CompLarper.buildTree(parent, 0.74, 0.62, 0.6, 11)
	CompLarper.buildTree(parent, 0.14, 1.2, 0, 5)
	CompLarper.buildTree(parent, 0.96, 1.05, 0, 23)

	-- Fallen petals on the ground.
	for _ = 1, 26 do
		local width = math.random(6, 11)
		local fallen = newInstance("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(math.random(), 0.93 + math.random() * 0.06),
			Size = UDim2.fromOffset(width, math.ceil(width * 0.55)),
			Rotation = math.random(0, 180),
			BackgroundColor3 = CompLarper.blossomColor(math.random()),
			BackgroundTransparency = 0.15 + math.random() * 0.3,
			BorderSizePixel = 0,
			ZIndex = 0,
		}, parent)
		corner(fallen, width)
	end

	for _ = 1, 16 do
		local size = math.random(22, 64)
		local orb = newInstance("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(size, size),
			BackgroundColor3 = Color3.fromRGB(255, 240, 246),
			BackgroundTransparency = 0.88 + math.random() * 0.07,
			BorderSizePixel = 0,
			ZIndex = 0,
		}, parent)
		corner(orb, size)
		table.insert(UI.bokeh, {
			frame = orb,
			x = math.random(),
			y = math.random(),
			speed = 0.006 + math.random() * 0.012,
			phase = math.random() * 6,
		})
	end

	-- Petals: small far ones drift slowly, big near ones fall faster.
	for index = 1, 38 do
		local near = index > 22
		local tone = math.random()
		local width = near and math.random(12, 18) or math.random(5, 8)
		local petal = newInstance("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(width, math.ceil(width * 0.6)),
			BackgroundColor3 = CompLarper.blossomColor(tone),
			BackgroundTransparency = near and 0.08 + math.random() * 0.2 or 0.45 + math.random() * 0.3,
			BorderSizePixel = 0,
			ZIndex = 0,
		}, parent)
		corner(petal, width)
		table.insert(particles, {
			frame = petal,
			tone = tone,
			x = math.random(),
			y = math.random(),
			speed = near and 0.07 + math.random() * 0.06 or 0.025 + math.random() * 0.03,
			sway = near and 0.04 or 0.02,
			phase = math.random() * 6,
			spin = math.random(20, near and 140 or 60),
		})
	end

	CompLarper.addShade(parent, true)
	CompLarper.addShade(parent, false)
end

---Set the sky gradient; the scene is always pink, whatever the accent theme.
function CompLarper.recolorScene()
	backdropGradient.Rotation = 90
	backdropGradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(206, 138, 196)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 172, 206)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 216, 218)),
	})
end

---Apply the card frost and animate the blossom scene while the window is open.
---@param delta number
function CompLarper.updateBackground(delta)
	if not backdrop or not window then
		return
	end

	local alpha = Settings.uiTransparency
	if alpha ~= lastTransparency then
		lastTransparency = alpha
		for _, card in ipairs(glass) do
			card.BackgroundTransparency = math.clamp(alpha + 0.15, 0, 0.95)
		end
	end

	UI.bgTint.BackgroundTransparency = 1 - Settings.bgDim

	local animate = Settings.animatedBg and window.Visible
	backdropFx.Visible = animate
	if not animate then
		return
	end

	local now = os.clock()
	for _, tree in ipairs(UI.trees) do
		tree.frame.Rotation = math.sin(now * 0.7 + tree.phase) * 1.1
	end

	for _, star in ipairs(UI.stars) do
		star.frame.BackgroundTransparency = 0.35 + 0.55 * (0.5 + 0.5 * math.sin(now * 1.3 + star.phase))
	end

	for _, ray in ipairs(UI.rays) do
		ray.frame.Rotation = ray.angle + math.sin(now * 0.25 + ray.phase) * 3
		ray.frame.BackgroundTransparency = 0.15 + 0.25 * (0.5 + 0.5 * math.sin(now * 0.5 + ray.phase))
	end

	local pulse = 0.5 + 0.5 * math.sin(now * 0.8)
	for _, ring in ipairs(UI.sun) do
		if ring.index > 0 then
			ring.frame.BackgroundTransparency = ring.base - 0.015 * pulse
		end
	end

	for _, mist in ipairs(UI.mist) do
		mist.x += delta * mist.speed
		if mist.x > 1.3 then
			mist.x = -0.3
		end

		mist.frame.Position = UDim2.fromScale(mist.x, mist.y)
	end

	for _, orb in ipairs(UI.bokeh) do
		orb.y -= delta * orb.speed
		if orb.y < -0.1 then
			orb.y = 1.1
			orb.x = math.random()
		end

		orb.frame.Position = UDim2.fromScale(orb.x + math.sin(now * 0.4 + orb.phase) * 0.02, orb.y)
	end

	for _, petal in ipairs(particles) do
		petal.y += delta * petal.speed
		petal.x += delta * (math.sin(now * 0.9 + petal.phase) * petal.sway - 0.01)
		if petal.y > 1.05 then
			petal.y = -0.05
			petal.x = math.random()
		end

		if petal.x < -0.05 then
			petal.x = 1.05
		end

		petal.frame.Position = UDim2.fromScale(petal.x, petal.y)
		petal.frame.Rotation = (now * petal.spin + petal.phase * 57) % 360
	end
end

---Stable text form of the saved settings, used to notice changes.
---@return string
local function settingsSnapshot()
	local keys = {}
	for key, value in pairs(Settings) do
		local kind = type(value)
		if kind == "boolean" or kind == "number" or kind == "string" then
			table.insert(keys, key)
		end
	end

	table.sort(keys)
	local parts = table.create(#keys)
	for index, key in ipairs(keys) do
		parts[index] = key .. "=" .. tostring(Settings[key])
	end

	return table.concat(parts, ";")
end

---Encode every plain setting as json.
---@return string
local function encodeSettings()
	local data = {}
	for key, value in pairs(Settings) do
		local kind = type(value)
		if kind == "boolean" or kind == "number" or kind == "string" then
			data[key] = value
		end
	end

	return httpService:JSONEncode(data)
end

---Copy decoded settings in when the key and type match.
---@param data table
---@param includeSlot boolean? Also restore the selected preset slot.
local function applyData(data, includeSlot)
	for key, value in pairs(data) do
		local current = Settings[key]
		local known = current ~= nil or (key:sub(1, 3) == "wl_" and type(value) == "boolean")
		if known and (includeSlot or key ~= "presetSlot") and (current == nil or type(current) == type(value)) then
			Settings[key] = value
		end
	end
end

---Get the file path of the selected preset slot.
---@return string
local function getPresetPath()
	return "CompLarper/" .. (Settings.presetSlot:gsub("%s", "_")) .. ".json"
end

---Save the current settings into the selected slot.
function CompLarper.savePreset()
	if not (writefile and makefolder) then
		presetStatus = "No file access"
		notify(presetStatus, "bad")
		return
	end

	pcall(makefolder, "CompLarper")
	local ok = pcall(writefile, getPresetPath(), encodeSettings())
	presetStatus = ok and ("Saved " .. Settings.presetSlot) or "Save failed"
	notify(presetStatus, ok and "good" or "bad")
end

---Load the selected slot back into the settings and refresh the controls.
function CompLarper.loadPreset()
	if not (readfile and isfile) then
		presetStatus = "No file access"
		notify(presetStatus, "bad")
		return
	end

	local path = getPresetPath()
	if not isfile(path) then
		presetStatus = "Nothing in " .. Settings.presetSlot
		notify(presetStatus, "dim")
		return
	end

	local ok, data = pcall(function()
		return httpService:JSONDecode(readfile(path))
	end)
	if not ok or type(data) ~= "table" then
		presetStatus = "Load failed"
		notify(presetStatus, "bad")
		return
	end

	applyData(data, false)
	Bot.cleanBinds()
	for _, refresh in pairs(uiRefreshers) do
		pcall(refresh, false)
	end

	presetStatus = "Loaded " .. Settings.presetSlot
	notify(presetStatus, "good")
end

---Restore the settings written by auto save before the window is built.
function CompLarper.autoLoad()
	-- Settings saved under the old Ren name still load the first time.
	local path = UI.autosavePath
	if readfile and isfile and not isfile(path) then
		for _, oldPath in ipairs({ "Clau" .. "dius/Auto.json", "Ren/Auto.json" }) do
			if isfile(oldPath) then
				path = oldPath
				break
			end
		end
	end

	if readfile and isfile and isfile(path) then
		local ok, data = pcall(function()
			return httpService:JSONDecode(readfile(path))
		end)
		if ok and type(data) == "table" then
			applyData(data, true)
		end
	end

	UI.autoWasOn = Settings.autoSave == true
	UI.snapshot = settingsSnapshot()
end

---Apply the menu scale and accent theme.
---@param delta number
function CompLarper.updateHud(delta)
	if UI.scale and UI.lastScale ~= Settings.uiScale then
		UI.lastScale = Settings.uiScale
		if UI.open then
			tween(UI.scale, { Scale = Settings.uiScale }, QUICK)
		end
	end

	if UI.theme ~= Settings.uiTheme then
		applyTheme(Settings.uiTheme)
	end
end

---Write the settings to disk a moment after they change.
---@param delta number
function CompLarper.updateAutosave(delta)
	UI.saveAccumulator += delta
	if UI.saveAccumulator < 3 then
		return
	end
	UI.saveAccumulator = 0

	if not (writefile and makefolder) then
		return
	end

	-- Turning auto save off still writes once so the choice is remembered.
	if Settings.autoSave then
		UI.autoWasOn = true
	elseif UI.autoWasOn then
		UI.autoWasOn = false
	else
		return
	end

	local snapshot = settingsSnapshot()
	if snapshot == UI.snapshot then
		return
	end

	UI.snapshot = snapshot
	pcall(makefolder, "CompLarper")
	pcall(writefile, UI.autosavePath, encodeSettings())
end

---Show or hide the window with a short scale animation.
function CompLarper.toggleWindow()
	if not window or not UI.scale then
		return
	end

	UI.open = not UI.open
	UI.token += 1
	local token = UI.token
	local target = Settings.uiScale

	if UI.open then
		CompLarper.setIsland(false)
		window.Visible = true
		UI.scale.Scale = target * 0.92
		tweenService:Create(UI.scale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = target }):Play()
		return
	end

	CompLarper.setIsland(true)
	tween(UI.scale, { Scale = target * 0.92 }, QUICK)
	task.delay(0.13, function()
		if UI.token == token and window then
			window.Visible = false
		end
	end)
end

---Center the window and restore its default size.
function CompLarper.resetWindow()
	if not window then
		return
	end

	tween(window, { Position = UDim2.fromScale(0.5, 0.5), Size = UI.defaultSize }, SMOOTH)
end

---Put the cursor in the search box.
function CompLarper.focusSearch()
	if not UI.open or not UI.searchBox then
		return
	end

	task.defer(function()
		UI.searchBox:CaptureFocus()
	end)
end

---Turn every combat feature off at once.
function CompLarper.disableAll()
	CompLarper.stopPattern()
	for _, bind in ipairs(TOGGLE_BINDS) do
		Settings[bind.setting] = false
	end
	Settings.uppercutMacro = false

	for _, refresh in pairs(uiRefreshers) do
		pcall(refresh, true)
	end

	notify("All features disabled", "bad")
	log("all features disabled")
end

---Disable everything and hide the window.
function CompLarper.panic()
	CompLarper.disableAll()
	if UI.open then
		CompLarper.toggleWindow()
	end
end

---Restore every setting to its default value.
function CompLarper.resetSettings()
	for key, value in pairs(UI.defaults) do
		if key ~= "presetSlot" then
			Settings[key] = value
		end
	end

	for key in pairs(Settings) do
		if key:sub(1, 3) == "wl_" then
			Settings[key] = false
		end
	end

	Bot.cleanBinds()
	for _, refresh in pairs(uiRefreshers) do
		pcall(refresh, false)
	end

	notify("Settings reset to defaults", "good")
end

---Build the Timing and Whitelist pages.
---@param content Frame
---@param sidebar Frame
local function buildSecondaryPages(content, sidebar)
	-- Timing.
	local timingPage = addPage("Timing", 3, content, sidebar)

	local blockTiming = addSection(timingPage, "Block Timing")
	addCycle(blockTiming, "Block After", "Auto learns it, Ping waits your average ping", "blockAfterMode", { "Auto", "Ping", "Fixed" })
	addSlider(blockTiming, "Fixed Block After", "Used when Block After is Fixed", "blockAfter", 0, 0.4, 0.01, "s")
	addCycle(blockTiming, "Hold", "Auto holds through the whole move", "blockHoldMode", { "Auto", "Fixed" })
	addSlider(blockTiming, "Hold Time", "Minimum time F is held, fixed hold length", "blockHold", 0.1, 1, 0.05, "s")
	addSlider(blockTiming, "Chain Tail", "Extra hold after a move", "blockTail", 0, 0.6, 0.05, "s")
	addInfo(blockTiming, "Avg Ping", function()
		return string.format("%d ms", math.floor(pingAverage or getPing()))
	end)

	local dashTiming = addSection(timingPage, "Dash Timing")
	addSwitch(dashTiming, "Smart Timing", "Predict arrival, skip fixed delays", "catchSmart")
	addSlider(dashTiming, "Timing Offset", "Fire earlier (+) or later (-)", "catchOffset", -0.15, 0.25, 0.01, "s")
	addSlider(dashTiming, "Hit Reach", "Side dash M1 only fires inside this", "catchReach", 4, 30, 1, " studs")
	addSlider(dashTiming, "Backdash Reach", "Backdash cancel M1 only fires inside this", "bdcReach", 4, 30, 1, " studs")
	addSlider(dashTiming, "Front Chain Tail", "Keep blocking after a front dash ends", "frontTail", 0, 0.8, 0.05, "s")

	local timingTools = addSection(timingPage, "Tools")
	addAction(timingTools, "Clear Logger", "Empty the timing log", "Clear", function()
		table.clear(CompLarper.timingLog)
	end)
	addAction(timingTools, "Clear Timings", "Forget every animation timing", "Clear", function()
		table.clear(CompLarper.timings)
	end)
	addTextCard(timingPage, "Timing", "Timing Logger", CompLarper.timingLogText)
	addTextCard(timingPage, "Timing", "Animation Timings", CompLarper.timingText)

	-- FPS Booster.
	local fpsPage = addPage("FPS Booster", 4, content, sidebar)
	local booster = addSection(fpsPage, "Booster")
	addCycle(booster, "Preset", "Low cuts effects, Potato adds grey sky, plain map and ground lines, Extreme also strips other players", "fpsPreset", { "Off", "Low", "Potato", "Extreme" })
	addInfo(booster, "Status", function()
		local fps = CompLarper.fps
		return fps.active and string.format("On  (%d instances handled)", fps.count) or "Off"
	end)

	local custom = addSection(fpsPage, "Custom VFX")
	addInfo(custom, "Active", function()
		return CompLarper.fps.flags.custom and CompLarper.fps.active and "Yes, on every preset above Off" or "No, pick a preset"
	end)
	addCycle(custom, "Style", "Pick a hit effect, or Random for a different one each hit", "fpsVfxStyle", { "Burst", "Shockwave", "Slash", "Stars", "Pillar", "Spiral", "Cross", "Glitch", "Random" })
	addSwitch(custom, "Dash Trail", "Neon streaks behind you while you dash", "fpsDashTrail")
	addAction(custom, "Preview Hit", "Play the hit effects in front of you", "Play", function()
		local _, root = getMe()
		if root then
			local position = root.Position + root.CFrame.LookVector * 6
			CompLarper.fxHit(position)
			CompLarper.fpsBurst(position + Vector3.new(0, 1, 0))
		end
	end)

	local extra = addSection(fpsPage, "Extra VFX")
	addSwitch(extra, "Hit Cracks", "Cracks spread over the ground under someone you hit", "fxCracks")
	addSwitch(extra, "Hit Flash", "White pulse when you land a hit, red when you get hit", "fxFlash")
	addSwitch(extra, "Combo Numbers", "A floating hit count over the target", "fxCombo")
	addSwitch(extra, "Afterimages", "Fading copies of you left behind when you dash", "fxAfterimage")
	addSwitch(extra, "Dash Pop", "A ring at your feet when you dash", "fxDashPop")
	addSwitch(extra, "Landing Dust", "A ring of dust when you land from a fall", "fxDust")
	addSwitch(extra, "Speed Lines", "Streaks at the screen edge while you dash", "fxSpeedLines")
	addSwitch(extra, "Block Bubble", "A shield bubble when you block, bigger on a timed block", "fxBlock")
	addSwitch(extra, "Attack Outline", "A pulsing outline on someone while they attack you", "fxOutline")
	addSwitch(extra, "Warning Ring", "Rings close in on your feet when an uppercut or consec starts", "fxWarnRing")
	addCycle(extra, "Ambient", "Weather around you", "fxAmbient", { "Off", "Petals", "Embers", "Snow" })

	local emotes = addSection(fpsPage, "Emote VFX")
	addSwitch(emotes, "Emote VFX", "Effects around you while you emote", "fxEmote")
	addCycle(emotes, "Emote Style", "Random picks a new one every emote", "fxEmoteStyle", { "Sparkles", "Rings", "Hearts", "Notes", "Fireflies", "Random" })
	addCycle(custom, "Colour", "Burst colour, Theme follows the menu", "fpsVfxColor", { "Theme", "White", "Pink", "Cyan", "Red", "Gold" })
	addSlider(custom, "Size", "How big the burst is", "fpsVfxSize", 50, 200, 10, "%")
	addAction(custom, "Test Burst", "Play one in front of you, needs the booster on", "Test", function()
		local _, root = getMe()
		if root and CompLarper.fps.active then
			CompLarper.fpsBurst(root.Position + root.CFrame.LookVector * 6 + Vector3.new(0, 1, 0))
		end
	end)

	-- Whitelist.
	local whitelistPage = addPage("Whitelist", 5, content, sidebar)
	local friends = addSection(whitelistPage, "Friends")
	addSwitch(friends, "Friend Check", "Skip Roblox friends", "friendCheck")

	local playersCard = addSection(whitelistPage, "Players")
	local function refreshWhitelist()
		for _, child in ipairs(playersCard:GetChildren()) do
			if child:IsA("GuiObject") and child.LayoutOrder > 1 then
				child:Destroy()
			end
		end
		orders[playersCard] = 1

		local added = false
		for _, player in ipairs(playersService:GetPlayers()) do
			if player ~= localPlayer then
				local key = "wl_" .. player.Name
				if Settings[key] == nil then
					Settings[key] = false
				end

				addSwitch(playersCard, player.Name, "Skipped by every feature", key)
				added = true
			end
		end

		if not added then
			createRow(playersCard, "No other players")
		end

		refreshSearch()
	end

	refreshWhitelist()
	connect(playersService.PlayerAdded, function()
		task.delay(0.3, refreshWhitelist)
	end)
	connect(playersService.PlayerRemoving, function()
		task.delay(0.3, refreshWhitelist)
	end)

end

---Build the island bar that shows while the menu is closed.
function CompLarper.buildIsland()
	local island = newInstance("Frame", {
		Name = "Island",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, -48),
		Size = UDim2.fromOffset(300, 36),
		BackgroundColor3 = Color3.fromRGB(8, 5, 20),
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Visible = false,
	}, gui)
	corner(island, 18)
	outline(island, 0.35, 1.5)
	UI.island = island
	UI.islandOpen = false

	UI.islandDot = newInstance("Frame", {
		Position = UDim2.fromOffset(14, 13),
		Size = UDim2.fromOffset(10, 10),
		BackgroundColor3 = COLORS.good,
		BorderSizePixel = 0,
	}, island)
	corner(UI.islandDot, 5)

	UI.islandStatus = newInstance("TextLabel", {
		Position = UDim2.fromOffset(30, 0),
		Size = UDim2.fromOffset(80, 36),
		BackgroundTransparency = 1,
		Text = "ARMED",
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
	}, island)

	themeBind(newInstance("TextLabel", {
		Position = UDim2.new(0.5, -60, 0, 0),
		Size = UDim2.fromOffset(120, 36),
		BackgroundTransparency = 1,
		Text = "COMP LARPER",
		Font = Enum.Font.GothamBlack,
		TextSize = 12,
	}, island), "TextColor3")

	UI.islandInfo = newInstance("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 0),
		Size = UDim2.fromOffset(110, 36),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
	}, island)

	-- Quick toggles, shown when the island is expanded.
	local chipRow = newInstance("Frame", {
		Position = UDim2.fromOffset(12, 44),
		Size = UDim2.new(1, -24, 0, 30),
		BackgroundTransparency = 1,
	}, island)
	newInstance("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, chipRow)

	UI.islandChips = {}
	for order, chip in ipairs({
		{ "Block", "autoBlock" },
		{ "Catch", "catchEnabled" },
		{ "Punish", "punishBlock" },
		{ "Evade", "autoEvasive" },
	}) do
		local button = newInstance("TextButton", {
			Size = UDim2.fromOffset(72, 28),
			Text = chip[1],
			Font = Enum.Font.GothamBold,
			TextSize = 12,
			AutoButtonColor = false,
			LayoutOrder = order,
		}, chipRow)
		corner(button, 14)

		local function paint()
			local on = Settings[chip[2]]
			button.BackgroundColor3 = on and COLORS.accent or COLORS.off
			button.TextColor3 = on and COLORS.ink or COLORS.text
		end

		paint()
		table.insert(UI.islandChips, { paint = paint })
		connect(button.MouseButton1Click, function()
			Bot.toggle({ setting = chip[2], title = chip[1] })
			paint()
		end)
	end

	local menuButton = newInstance("TextButton", {
		Size = UDim2.fromOffset(72, 28),
		BackgroundColor3 = COLORS.card,
		Text = "Menu",
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		AutoButtonColor = false,
		LayoutOrder = 9,
	}, chipRow)
	corner(menuButton, 14)
	outline(menuButton, 0.4)
	connect(menuButton.MouseButton1Click, CompLarper.toggleWindow)

	-- Tapping the top row expands or folds the island.
	local header = newInstance("TextButton", {
		Size = UDim2.new(1, 0, 0, 36),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = 3,
	}, island)
	connect(header.MouseButton1Click, function()
		UI.islandOpen = not UI.islandOpen
		tween(island, { Size = UDim2.fromOffset(UI.islandOpen and 420 or 300, UI.islandOpen and 84 or 36) }, SMOOTH)
	end)
end

---Slide the island in while the menu is closed and out while it is open.
---@param show boolean
function CompLarper.setIsland(show)
	local island = UI.island
	if not island then
		return
	end

	if show then
		UI.islandOpen = false
		island.Size = UDim2.fromOffset(300, 36)
		island.Position = UDim2.new(0.5, 0, 0, -48)
		island.Visible = true
		UI.islandAt = 0
		tween(island, { Position = UDim2.new(0.5, 0, 0, 12) }, SMOOTH)
		return
	end

	tween(island, { Position = UDim2.new(0.5, 0, 0, -48) }, QUICK)
	task.delay(0.15, function()
		if UI.open and island.Parent then
			island.Visible = false
		end
	end)
end

---Keep the island's status text and quick toggles current.
function CompLarper.updateIsland()
	if not UI.island or UI.open then
		return
	end

	local now = os.clock()
	if now - (UI.islandAt or 0) < 0.5 then
		return
	end

	UI.islandAt = now

	local on = 0
	for _, bind in ipairs(TOGGLE_BINDS) do
		if Settings[bind.setting] then
			on += 1
		end
	end

	UI.islandStatus.Text = Settings.autoBlock and "ARMED" or "IDLE"
	UI.islandDot.BackgroundColor3 = Settings.autoBlock and COLORS.good or COLORS.bad
	UI.islandInfo.Text = string.format("%d ms · %d ON", getPing(), on)

	for _, chip in ipairs(UI.islandChips) do
		chip.paint()
	end
end

---Build the whole CompLarper window.
function CompLarper.buildGui()
	-- The look is pink, so the accent follows it.
	Settings.uiTheme = "Blossom"
	setThemeColors(Settings.uiTheme)

	gui = newInstance("ScreenGui", {
		Name = "CompLarper",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 50,
	})
	gui.Parent = (gethui and gethui()) or coreGuiService
	holder = newInstance("Folder", { Name = "Holder" }, gui)
	CompLarper.buildIsland()

	local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local width = math.clamp(viewport.X - 24, 320, 860)
	local height = math.clamp(viewport.Y - 60, 260, 560)
	local sideWidth = width >= 560 and 140 or (width >= 480 and 118 or 84)

	window = newInstance("Frame", {
		Name = "Window",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(width, height),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = true,
	}, gui)
	corner(window, 12)
	outline(window, 0.7)
	UI.scale = newInstance("UIScale", { Scale = Settings.uiScale }, window)
	UI.lastScale = Settings.uiScale
	UI.defaultSize = UDim2.fromOffset(width, height)
	UI.open = true

	-- Soft drop shadow from three stacked layers.
	for layer = 1, 3 do
		local pad = layer * 5
		corner(newInstance("Frame", {
			Position = UDim2.fromOffset(-pad, 6 - pad),
			Size = UDim2.new(1, pad * 2, 1, pad * 2),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.84 + layer * 0.03,
			BorderSizePixel = 0,
			ZIndex = -1,
		}, window), 12 + pad)
	end

	-- Blossom backdrop: sky gradient, stars, sun, hills, trees and falling petals.
	backdrop = newInstance("Frame", {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 0,
	}, window)
	corner(backdrop, 12)
	backdropGradient = newInstance("UIGradient", { Rotation = 90 }, backdrop)
	backdropFx = newInstance("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 0,
	}, backdrop)
	CompLarper.buildScene(backdropFx)

	-- A dark veil keeps the text readable over the bright sky.
	UI.bgTint = newInstance("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(60, 24, 56),
		BackgroundTransparency = 1 - Settings.bgDim,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, backdrop)
	CompLarper.recolorScene()

	-- Title bar doubles as the drag handle; double click recenters.
	local titleBar = newInstance("Frame", {
		Size = UDim2.new(1, 0, 0, 38),
		BackgroundTransparency = 1,
		Active = true,
	}, window)
	themeBind(newInstance("TextLabel", {
		Position = UDim2.fromOffset(16, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "COMP LARPER",
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamBlack,
		TextSize = 18,
	}, titleBar), "TextColor3")
	newInstance("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -48, 0, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "Competitive Larper",
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Enum.Font.Gotham,
		TextSize = 11,
	}, titleBar)

	-- Accent line that fades out at both ends.
	local divider = newInstance("Frame", {
		Position = UDim2.fromOffset(8, 38),
		Size = UDim2.new(1, -16, 0, 1),
		BorderSizePixel = 0,
	}, window)
	themeBind(divider, "BackgroundColor3")
	newInstance("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0.35),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, divider)

	local closeButton = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(24, 24),
		BackgroundColor3 = COLORS.off,
		Text = "–",
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		AutoButtonColor = false,
	}, titleBar)
	corner(closeButton, 6)
	hover(closeButton, function()
		return COLORS.off
	end)
	connect(closeButton.MouseButton1Click, CompLarper.toggleWindow)

	local dragStart, windowStart = nil, nil
	local resizeStart, resizeSize, resizePosition = nil, nil, nil
	local lastTitleClick = 0
	connect(titleBar.InputBegan, function(input)
		if not isPointer(input) then
			return
		end

		local now = os.clock()
		if now - lastTitleClick < 0.3 then
			lastTitleClick = 0
			dragStart = nil
			tween(window, { Position = UDim2.fromScale(0.5, 0.5) }, SMOOTH)
			return
		end

		lastTitleClick = now
		dragStart = input.Position
		windowStart = window.Position
	end)

	-- Grip in the bottom right corner resizes the window.
	local grip = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -2, 1, -2),
		Size = UDim2.fromOffset(18, 18),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 5,
	}, window)
	for _, spot in ipairs({ { 12, 12 }, { 8, 12 }, { 12, 8 } }) do
		corner(newInstance("Frame", {
			Position = UDim2.fromOffset(spot[1], spot[2]),
			Size = UDim2.fromOffset(3, 3),
			BackgroundColor3 = COLORS.dim,
			BackgroundTransparency = 0.4,
			BorderSizePixel = 0,
			ZIndex = 5,
		}, grip), 2)
	end
	connect(grip.InputBegan, function(input)
		if isPointer(input) then
			resizeStart = input.Position
			resizeSize = Vector2.new(window.Size.X.Offset, window.Size.Y.Offset)
			resizePosition = window.Position
		end
	end)

	connect(userInputService.InputChanged, function(input)
		if not isPointerMove(input) then
			return
		end

		if dragStart then
			local moved = input.Position - dragStart
			window.Position = UDim2.new(windowStart.X.Scale, windowStart.X.Offset + moved.X, windowStart.Y.Scale, windowStart.Y.Offset + moved.Y)
		end

		if resizeStart then
			local scale = math.max(UI.scale.Scale, 0.1)
			local moved = input.Position - resizeStart
			local newWidth = math.clamp(resizeSize.X + moved.X / scale, 460, 1200)
			local newHeight = math.clamp(resizeSize.Y + moved.Y / scale, 320, 860)
			window.Size = UDim2.fromOffset(newWidth, newHeight)

			-- The window is centered on its anchor, so shift it to keep the top left fixed.
			local shiftX = (newWidth - resizeSize.X) * scale / 2
			local shiftY = (newHeight - resizeSize.Y) * scale / 2
			window.Position = UDim2.new(resizePosition.X.Scale, resizePosition.X.Offset + shiftX, resizePosition.Y.Scale, resizePosition.Y.Offset + shiftY)
		end

		if activeDrag then
			activeDrag(input.Position.X)
		end
	end)
	connect(userInputService.InputEnded, function(input)
		if isPointer(input) then
			dragStart = nil
			resizeStart = nil
			activeDrag = nil
		end
	end)

	-- Pill shaped tabs along the top, scrollable on small screens.
	local searchWidth = width >= 480 and 170 or 118
	local sidebar = newInstance("ScrollingFrame", {
		Position = UDim2.fromOffset(10, 44),
		Size = UDim2.new(1, -(searchWidth + 28), 0, 32),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.X,
	}, window)
	sidebarFrame = sidebar
	newInstance("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, sidebar)
	newInstance("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingLeft = UDim.new(0, 2) }, sidebar)

	-- Search bar above the pages.
	local searchFrame = newInstance("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 46),
		Size = UDim2.fromOffset(searchWidth, 28),
		BackgroundColor3 = COLORS.frost,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
	}, window)
	corner(searchFrame, 8)
	CompLarper.frost(searchFrame)
	table.insert(glass, searchFrame)
	UI.searchBox = newInstance("TextBox", {
		Position = UDim2.fromOffset(10, 0),
		Size = UDim2.new(1, -36, 1, 0),
		BackgroundTransparency = 1,
		Text = "",
		PlaceholderText = "Search",
		PlaceholderColor3 = COLORS.dim,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		Font = Enum.Font.Gotham,
		TextSize = 12,
	}, searchFrame)
	local clearButton = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1,
		Text = "×",
		TextColor3 = COLORS.dim,
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		AutoButtonColor = false,
	}, searchFrame)
	connect(clearButton.MouseButton1Click, function()
		UI.searchBox.Text = ""
	end)
	connect(UI.searchBox:GetPropertyChangedSignal("Text"), function()
		UI.query = UI.searchBox.Text:lower():match("^%s*(.-)%s*$")
		refreshSearch()
	end)

	local content = newInstance("Frame", {
		Position = UDim2.fromOffset(10, 84),
		Size = UDim2.new(1, -20, 1, -92),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
	}, window)
	UI.emptyLabel = newInstance("TextLabel", {
		Size = UDim2.fromScale(1, 0.4),
		BackgroundTransparency = 1,
		Text = "No settings match your search",
		TextColor3 = COLORS.dim,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		Visible = false,
	}, content)

	-- Combat.
	local combat = addPage("Combat", 1, content, sidebar)

	local block = addSection(combat, "Auto Block")
	addSwitch(block, "Auto Block", "Hold F when an attack starts", "autoBlock")
	addKeybind(block, "Toggle Key", "Backspace clears it", "keyAutoBlock")
	addSwitch(block, "Lock Target", "Turn at the attacker while blocking, off leaves your aim alone", "blockFace")
	addSlider(block, "Auto Block Rate", "100% blocks everything on time, lower misses more", "blockRate", 0, 100, 5, "%")
	addSwitch(block, "Predict Approach", "Count enemies dashing in as in range before they arrive", "blockPredict")
	addSlider(block, "Approach Time", "How far ahead to look when predicting the approach", "blockApproach", 0.1, 0.5, 0.05, "s")
	addSwitch(block, "Ping Hold Tail", "Hold block half a ping longer so late hits stay covered", "blockPingTail")
	addSwitch(block, "Auto Tune", "Learn from hits that got through and from catches that whiffed", "autoTune")
	addInfo(block, "Tuned Block Lead", function()
		local tune = CompLarper.tune
		return string.format("+%d ms  (%d late hits)", math.floor(tune.blockBonus * 1000 + 0.5), tune.late)
	end)
	addAction(block, "Reset Tuning", "Forget what block and catch have learned", "Reset", function()
		CompLarper.resetTune()
		notify("Tuning reset", "dim")
	end, true)
	addAction(block, "Whitelist", "Skip friends and chosen players", "Open", function()
		selectTab("Whitelist")
	end)

	block = addSection(combat, "Front Dash Block")
	addSwitch(block, "Front Dash Block", "Block bullet dashes aimed at you, M1 as they land", "frontBlock")
	addKeybind(block, "Toggle Key", "Backspace clears it", "keyFrontBlock")
	addSlider(block, "Front Dash Block Rate", "100% never misses a dash, lower misses more", "frontRate", 0, 100, 5, "%")
	addAction(block, "Learn Front Dash", "Then front dash yourself", "Learn", function()
		learning = "front"
		log("learning front dash: front dash now")
		notify("Learning front dash: front dash now")
	end)
	addInfo(block, "Learned", function()
		return learning == "front" and "waiting..." or (countLearned("front") .. " ids")
	end)

	block = addSection(combat, "Consec Block")
	addSwitch(block, "Consec Block", "Hold F during consecutive punches", "consecBlock")
	addKeybind(block, "Toggle Key", "Backspace clears it", "keyConsecBlock")
	addSlider(block, "Consec Block Rate", "100% reacts to every barrage, lower misses more", "consecChance", 0, 100, 5, "%")
	addAction(block, "Learn Consec", "Then use your own consec", "Learn", function()
		learning = "barrage"
		log("learning consec: use your consecutive punches now")
		notify("Learning consec: use your consecutive punches now")
	end)
	addInfo(block, "Learned", function()
		return learning == "barrage" and "waiting..." or (countLearned("barrage") .. " ids")
	end)

	block = addSection(combat, "Punish")
	addSwitch(block, "Punish Blocked M1", "Send a timed M1 back after blocking an M1", "punishBlock")
	addKeybind(block, "Toggle Key", "Backspace clears it", "keyPunishBlock")
	addSwitch(block, "Punish Consec", "Wait for a consec to end, then send a timed M1", "punishConsec")
	addKeybind(block, "Toggle Key", "Backspace clears it", "keyPunishConsec")
	addSwitch(block, "Punish Uppercut", "M1 when an uppercut misses and ends (off until you test it)", "punishUppercut")
	addSlider(block, "Punish Rate", "100% punishes every time, lower misses more", "punishRate", 0, 100, 5, "%")
	addAction(block, "Learn M1 String", "Then swing for 5 seconds", "Learn", function()
		learning = "m1"
		log("learning M1 string: swing now")
		notify("Learning M1 string: swing now")
		task.delay(5, function()
			if learning == "m1" then
				learning = nil
				log("M1 learning finished")
			end
		end)
	end)
	addInfo(block, "Learned M1", function()
		return learning == "m1" and "swing now..." or (countLearned("m1") .. " ids")
	end)

	local evade = addSection(combat, "Auto Evasive")
	addSwitch(evade, "Enabled", "Spams dash to cancel ragdoll", "autoEvasive")
	addSwitch(evade, "Uppercut Escape M1", "Dash out of a Saitama uppercut, then M1 the enemy", "uppercutMacro")
	addKeybind(evade, "Toggle Key", "Backspace clears it", "keyEvasive")
	addSlider(evade, "Auto Evasive Rate", "100% dashes out of every ragdoll, lower misses more", "evasiveChance", 0, 100, 5, "%")

	local shove = addSection(combat, "Shove Auto M1")
	addSwitch(shove, "Enabled", "M1 when a shove is seen", "shoveM1")
	addKeybind(shove, "Toggle Key", "Backspace clears it", "keyShoveM1")
	addSwitch(shove, "Also Block", "Block shoves too", "blockShove")
	addSlider(shove, "Shove M1 Rate", "100% punishes every shove, lower misses more", "shoveRate", 0, 100, 5, "%")
	addAction(shove, "Learn Move", "Then use your own shove", "Learn", function()
		learning = "shove"
		log("learning shove: use your shove now")
		notify("Learning shove: use your shove now")
	end)
	addInfo(shove, "Learned", function()
		return learning == "shove" and "waiting..." or (countLearned("shove") .. " ids")
	end)

	local survival = addSection(combat, "Survival")
	addSwitch(survival, "Wakeup Block", "Hold block as you get up from a knockdown with an enemy close", "wakeupBlock")
	addSlider(survival, "Wakeup Hold", "How long that block is held", "wakeupTime", 0.2, 1, 0.05, "s")
	addSwitch(survival, "Re-block After Punish", "Block again once your punish M1 ends", "punishReblock")
	addSwitch(survival, "Escape Dash", "Dash out when you get hit again right after a hit", "escapeDash")
	addSlider(survival, "Escape After", "Hits in a row before it dashes", "escapeHits", 2, 4, 1, "")
	addSwitch(survival, "Danger Alert", "Flash a warning when an uppercut or consec starts at you", "dangerAlert")
	addSwitch(survival, "Hit Counter", "Show a running count of the hits you land", "hitCounter")
	addSwitch(survival, "Low Health Safe Mode", "No catch or punish M1s while you are low, block only", "lowHealthSafe")
	addSlider(survival, "Safe Below", "Safe mode turns on at this health", "lowHealthPct", 10, 60, 5, "%")

	-- Dashes.
	local dashPage = addPage("Dashes", 2, content, sidebar)

	local input = addSection(dashPage, "M1 Input")
	addCycle(input, "M1 Method", "How M1s are sent", "m1Method", { "Remote+Mobile", "Remote", "Signal", "Button" })
	addAction(input, "Test M1", "Send one M1", "Test", function()
		clickM1("test")
	end)
	addSwitch(input, "Lag Compensation", "Send inputs early by ping, jitter and one frame", "lagComp")

	local side = addSection(dashPage, "Side Dash")
	addSwitch(side, "Auto M1", "M1 on a side dash", "catchEnabled")
	addKeybind(side, "Toggle Key", "Backspace clears it", "keySideDashM1")
	addSwitch(side, "Lock Target", "Turn at them for catch, punish and shove M1s, off leaves your aim alone", "catchFace")
	addSwitch(side, "Face Before Catch", "Turn at them just before the M1 so it is already aimed", "catchPreFace")
	addSwitch(side, "Retry On Whiff", "One more M1 while they are still dashing in reach", "catchRetry")
	addSwitch(side, "Skip Blocking Targets", "Do not M1 into someone who is already blocking", "catchSkipBlock")
	addInfo(side, "Tuned Catch Lead", function()
		local tune = CompLarper.tune
		return string.format("+%d ms  (%d hit, %d whiff)", math.floor(tune.catchBonus * 1000 + 0.5), tune.catchHits, tune.catchWhiffs)
	end)
	addSwitch(side, "Yield To Block", "Skip the catch M1 when they are already swinging at you", "catchYield")
	addSwitch(side, "Re-block After Catch", "Put block back up after the catch M1 for them coming back", "catchReblock")
	addSlider(side, "Recover Time", "Wait after the catch M1 before blocking again", "catchRecover", 0.1, 0.6, 0.01, "s")
	addSlider(side, "Re-block Hold", "How long that block is held", "catchReblockTime", 0.2, 1, 0.05, "s")
	addSlider(side, "Auto M1 Catch Rate", "100% catches every side dash on time, lower misses more", "catchRate", 0, 100, 5, "%")
	addSwitch(side, "Predict And Block", "Block side dashes that will reach you", "dashPredict")
	addSwitch(side, "Visualizer", "Rings and timing line", "catchVisual")

	local boost = addSection(dashPage, "Side Dash Boost")
	addSwitch(boost, "Boost", "Longer side dash", "sideBoost")
	addKeybind(boost, "Toggle Key", "Backspace clears it", "keySideBoost")

	local pattern = addSection(dashPage, "Draw Pattern")
	addSwitch(pattern, "Draw Pattern", "Dash along a path you drew, steering with the camera", "drawPattern")
	addKeybind(pattern, "Run Key", "Press to run the pattern, press again to cancel", "keyDrawPattern")
	addAction(pattern, "Pattern Editor", "Draw, save and pick your dash patterns", "Open", CompLarper.openDrawPad)
	addAction(pattern, "Run Pattern", "Run the active pattern at the nearest enemy", "Run", CompLarper.startPattern)
	addAction(pattern, "Learn My Uppercut", "Then uppercut yourself once so it is recognised", "Learn", function()
		learned.uppercut = {}
		learning = "uppercut"
		notify("Learning uppercut: use your uppercut now, not an M1")
	end)
	addSwitch(pattern, "Tech On Uppercut", "Press Q and run the pattern when you uppercut", "drawOnUppercut")
	addSwitch(pattern, "Auto Tech Delay", "Times the tech to the moment your uppercut lands, and learns it from every hit", "drawAutoDelay")
	addSlider(pattern, "Extra Delay", "Added on top of the auto delay (or the whole delay with auto off)", "drawDelay", 0, 300, 10, " ms")
	addInfo(pattern, "Learned Uppercut Hit", function()
		return shared.CompLarperHit and string.format("%.0f ms", shared.CompLarperHit * 1000) or "not learned yet"
	end)
	addSwitch(pattern, "Fit To Dash", "Scale the pattern so it fills your dash range", "drawFit")
	addSlider(pattern, "Turn Boost", "How hard the camera turns into each bend", "drawTurn", 0, 100, 5, "%")
	addSlider(pattern, "Steer Ahead", "How far ahead along the path the camera aims", "drawSteer", 0, 100, 5, "%")
	addInfo(pattern, "Active Pattern", function()
		local draw = CompLarper.draw
		return #draw.active > 0 and string.format("%s (%d points)", draw.activeName, #draw.active) or "none"
	end)

	local back = addSection(dashPage, "Backdash Cancel M1")
	addSwitch(back, "Enabled", "Perfectly timed M1 when someone backdash cancels", "bdcCatch")
	addKeybind(back, "Toggle Key", "Backspace clears it", "keyBackdashM1")
	addSlider(back, "Backdash Cancel M1 Rate", "100% punishes every cancel on time, lower misses more", "bdcRate", 0, 100, 5, "%")
	addAction(back, "Learn Backdash", "Then backdash yourself", "Learn", function()
		learning = "back"
		log("learning backdash: backdash now")
		notify("Learning backdash: backdash now")
	end)
	addInfo(back, "Learned", function()
		return learning == "back" and "waiting..." or (countLearned("back") .. " ids")
	end)

	local counters = addSection(dashPage, "Counters")
	addSwitch(counters, "Counter Bait", "No M1 into a counter", "counterBait")
	addSwitch(counters, "Counter Punish", "M1 when a counter ends", "counterPunish")

	buildSecondaryPages(content, sidebar)

	-- Small round button that brings the window back, mostly for touch.
	launcher = newInstance("TextButton", {
		Position = UDim2.fromOffset(12, 64),
		Size = UDim2.fromOffset(34, 34),
		BackgroundColor3 = COLORS.bg,
		Text = "R",
		Font = Enum.Font.GothamBlack,
		TextSize = 16,
		AutoButtonColor = false,
	}, gui)
	themeBind(launcher, "TextColor3")
	corner(launcher, 17)
	outline(launcher, 0.4)
	hover(launcher, function()
		return COLORS.bg
	end, 0.08)
	connect(launcher.MouseButton1Click, CompLarper.toggleWindow)


	-- Toast stack in the bottom right corner.
	UI.toastHolder = newInstance("Frame", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -16, 1, -16),
		Size = UDim2.fromOffset(240, 220),
		BackgroundTransparency = 1,
	}, gui)
	newInstance("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
	}, UI.toastHolder)

	-- Status HUD: fps, ping and the features that are currently on.
	selectTab("Combat", true)
	for name, button in pairs(tabButtons) do
		connect(button.MouseButton1Click, function()
			selectTab(name)
		end)
	end
end

-- Draw pattern: the pattern the player drew, the saved list and the run that is in progress.
CompLarper.draw = {
	points = {},
	strokes = {},
	bars = {},
	saved = {},
	active = {},
	activeName = "",
	selected = nil,
	reach = shared.CompLarperReach or 36,
	measured = shared.CompLarperReach ~= nil,
	enemyDist = 6,
	run = nil,
}

local PATTERN_FILE = "CompLarper/patterns.json"
local PAD_SIZE = 320
local PAD_RADIUS = 140

---Read the saved patterns from disk.
function CompLarper.loadPatterns()
	local draw = CompLarper.draw
	draw.saved = {}
	if not (isfile and readfile and isfile(PATTERN_FILE)) then
		return
	end

	local ok, data = pcall(function()
		return httpService:JSONDecode(readfile(PATTERN_FILE))
	end)
	if ok and type(data) == "table" then
		draw.saved = data
	end

	-- Bring back the pattern that was active last session.
	for _, entry in ipairs(draw.saved) do
		if entry.name == Settings.drawName then
			draw.active = entry.points
			draw.activeName = entry.name
		end
	end
end

---Write the saved patterns to disk.
function CompLarper.writePatterns()
	if not writefile then
		return
	end

	pcall(makefolder, "CompLarper")
	pcall(writefile, PATTERN_FILE, httpService:JSONEncode(CompLarper.draw.saved))
end

---Make a copy of a list of pattern points.
---@param points table
---@return table
function CompLarper.copyPoints(points)
	local copy = table.create(#points)
	for index, point in ipairs(points) do
		copy[index] = { x = point.x, y = point.y }
	end

	return copy
end

---Set the pattern that runs when the key is pressed.
---@param points table
---@param name string
function CompLarper.usePattern(points, name)
	local draw = CompLarper.draw
	if #points < 2 then
		notify("Draw a pattern first", "bad")
		return
	end

	draw.active = CompLarper.copyPoints(points)
	draw.activeName = name
	Settings.drawName = name
	notify("Pattern ready: " .. name, "good")
end

---Pad pixel position of a point in studs. The white dot is the center, up is toward the enemy.
---@param x number
---@param y number
---@return Vector2
function CompLarper.toPad(x, y)
	local scale = PAD_RADIUS / CompLarper.draw.reach
	return Vector2.new(PAD_SIZE / 2 + x * scale, PAD_SIZE / 2 - y * scale)
end

---Draw the segment that ends at point index on the pad.
---@param index number
function CompLarper.addSegment(index)
	local draw = CompLarper.draw
	local pad = UI.drawPad and UI.drawPad.pad
	if not pad then
		return
	end

	local from = index == 1 and Vector2.zero or Vector2.new(draw.points[index - 1].x, draw.points[index - 1].y)
	local to = draw.points[index]
	local a = CompLarper.toPad(from.X, from.Y)
	local b = CompLarper.toPad(to.x, to.y)
	local bar = CompLarper.addBar(pad, a.X, a.Y, b.X, b.Y, 3, COLORS.accent)
	bar.ZIndex = 3
	draw.bars[index] = bar
end

---Remove every pad segment after the first count points.
---@param count number
function CompLarper.truncatePattern(count)
	local draw = CompLarper.draw
	for index = #draw.points, count + 1, -1 do
		draw.points[index] = nil
		if draw.bars[index] then
			draw.bars[index]:Destroy()
			draw.bars[index] = nil
		end
	end
end

---Rebuild the grid, the dots and every segment for the current dash reach.
function CompLarper.refreshPad()
	local ui = UI.drawPad
	if not ui then
		return
	end

	local draw = CompLarper.draw
	ui.grid:ClearAllChildren()
	local steps = math.floor(draw.reach / 5)
	for step = -steps, steps do
		local offset = PAD_SIZE / 2 + step * 5 * (PAD_RADIUS / draw.reach)
		for _, vertical in ipairs({ true, false }) do
			newInstance("Frame", {
				Position = vertical and UDim2.fromOffset(offset, 0) or UDim2.fromOffset(0, offset),
				Size = vertical and UDim2.new(0, 1, 1, 0) or UDim2.new(1, 0, 0, 1),
				BackgroundColor3 = Color3.new(1, 1, 1),
				BackgroundTransparency = step == 0 and 0.85 or 0.94,
				BorderSizePixel = 0,
			}, ui.grid)
		end
	end

	local enemy = CompLarper.toPad(0, draw.enemyDist)
	ui.enemyDot.Position = UDim2.fromOffset(enemy.X, enemy.Y)

	for index, bar in pairs(draw.bars) do
		bar:Destroy()
		draw.bars[index] = nil
	end

	for index in ipairs(draw.points) do
		CompLarper.addSegment(index)
	end

	local source = draw.measured and "measured" or "estimated"
	ui.hint.Text = string.format("press and drag on the pad to draw from the white dot. hold shift for a straight line\none dash reaches %.1f studs (%s)", draw.reach, source)
end

---Rebuild the saved list.
function CompLarper.refreshSaved()
	local ui = UI.drawPad
	if not ui then
		return
	end

	local draw = CompLarper.draw
	for _, child in ipairs(ui.list:GetChildren()) do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end

	for index, entry in ipairs(draw.saved) do
		local selected = draw.selected == entry.name
		local button = newInstance("TextButton", {
			Size = UDim2.new(1, -4, 0, 26),
			BackgroundColor3 = selected and COLORS.accentDark or COLORS.off,
			BackgroundTransparency = selected and 0.2 or 0.5,
			Text = (entry.name == draw.activeName and "• " or "") .. entry.name,
			TextColor3 = COLORS.text,
			Font = Enum.Font.GothamMedium,
			TextSize = 12,
			AutoButtonColor = false,
			LayoutOrder = index,
		}, ui.list)
		corner(button, 6)
		connect(button.MouseButton1Click, function()
			draw.selected = entry.name
			CompLarper.truncatePattern(0)
			draw.strokes = {}
			draw.points = CompLarper.copyPoints(entry.points)
			ui.name.Text = entry.name
			CompLarper.refreshPad()
			CompLarper.refreshSaved()
		end)
	end
end

---Pointer position in screen pixels for a mouse or touch input.
---@param input InputObject
---@return Vector2
local function pointerPosition(input)
	if input.UserInputType == Enum.UserInputType.Touch then
		return Vector2.new(input.Position.X, input.Position.Y) + game:GetService("GuiService"):GetGuiInset()
	end

	return userInputService:GetMouseLocation()
end

---Where the pen is after the pointer moved: the end of the line plus the pointer's movement, held inside the dash circle.
---@param position Vector2
---@return number, number
local function penStuds(position)
	local draw = CompLarper.draw
	local scale = draw.reach / PAD_RADIUS
	local x = draw.penX + (position.X - draw.penFrom.X) * scale
	local y = draw.penY - (position.Y - draw.penFrom.Y) * scale
	local length = math.sqrt(x * x + y * y)
	if length > draw.reach then
		x, y = x * draw.reach / length, y * draw.reach / length
	end

	return x, y
end

---Add a point to the pattern and draw its segment.
---@param x number
---@param y number
function CompLarper.pushPoint(x, y)
	local draw = CompLarper.draw
	if #draw.points >= 240 then
		return
	end

	table.insert(draw.points, { x = x, y = y })
	CompLarper.addSegment(#draw.points)
end

---Follow a drag across the pad.
---@param input InputObject
function CompLarper.dragPattern(input)
	local draw = CompLarper.draw
	local x, y = penStuds(pointerPosition(input))

	if userInputService:IsKeyDown(Enum.KeyCode.LeftShift) or userInputService:IsKeyDown(Enum.KeyCode.RightShift) then
		-- Straight line: only the start of the stroke and the pointer count.
		CompLarper.truncatePattern(draw.strokes[#draw.strokes] or 0)
		CompLarper.pushPoint(x, y)
		return
	end

	local last = draw.points[#draw.points]
	local lastX, lastY = last and last.x or 0, last and last.y or 0
	if math.sqrt((x - lastX) ^ 2 + (y - lastY) ^ 2) >= 1.2 then
		CompLarper.pushPoint(x, y)
	end
end

---Build the draw pattern window once.
function CompLarper.buildDrawPad()
	local draw = CompLarper.draw
	local root = newInstance("Frame", {
		Name = "DrawPattern",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(600, 428),
		BackgroundColor3 = Color3.fromRGB(26, 14, 38),
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		Active = true,
		ZIndex = 20,
		Visible = false,
	}, gui)
	corner(root, 14)
	CompLarper.frost(root)
	local ui = { root = root }
	UI.drawPad = ui

	themeBind(newInstance("TextLabel", {
		Position = UDim2.fromOffset(18, 10),
		Size = UDim2.fromOffset(300, 28),
		BackgroundTransparency = 1,
		Text = "DRAW PATTERN",
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamBlack,
		TextSize = 16,
	}, root), "TextColor3")
	themeBind(newInstance("Frame", {
		Position = UDim2.fromOffset(16, 42),
		Size = UDim2.new(1, -32, 0, 2),
		BorderSizePixel = 0,
	}, root), "BackgroundColor3")

	local close = newInstance("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 8),
		Size = UDim2.fromOffset(30, 28),
		BackgroundTransparency = 1,
		Text = "X",
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamBold,
		TextSize = 16,
	}, root)
	connect(close.MouseButton1Click, function()
		root.Visible = false
	end)

	-- The pad: dash circle, 5 stud grid, the white start dot and the red enemy dot.
	local pad = newInstance("Frame", {
		Position = UDim2.fromOffset(16, 54),
		Size = UDim2.fromOffset(PAD_SIZE, PAD_SIZE),
		BackgroundColor3 = Color3.fromRGB(12, 7, 20),
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Active = true,
	}, root)
	corner(pad, 10)
	outline(pad, 0.6)
	ui.pad = pad
	ui.grid = newInstance("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, pad)

	local circle = newInstance("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(PAD_RADIUS * 2, PAD_RADIUS * 2),
		BackgroundTransparency = 1,
		ZIndex = 2,
	}, pad)
	corner(circle, PAD_RADIUS)
	newInstance("UIStroke", { Color = Color3.new(1, 1, 1), Transparency = 0.7, Thickness = 1 }, circle)

	newInstance("TextLabel", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -8, 1, -6),
		Size = UDim2.fromOffset(120, 14),
		BackgroundTransparency = 1,
		Text = "grid = 5 studs",
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Enum.Font.Code,
		TextSize = 11,
	}, pad)

	ui.enemyDot = newInstance("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(12, 12),
		BackgroundColor3 = Color3.fromRGB(255, 100, 112),
		BorderSizePixel = 0,
		ZIndex = 4,
	}, pad)
	corner(ui.enemyDot, 6)
	local startDot = newInstance("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 4,
	}, pad)
	corner(startDot, 7)

	-- Right panel.
	local function makeButton(text, position, size, callback)
		local button = newInstance("TextButton", {
			Position = position,
			Size = size,
			BackgroundColor3 = COLORS.off,
			BackgroundTransparency = 0.35,
			Text = text,
			TextColor3 = COLORS.text,
			Font = Enum.Font.GothamMedium,
			TextSize = 13,
			AutoButtonColor = true,
		}, root)
		corner(button, 8)
		outline(button, 0.7)
		connect(button.MouseButton1Click, callback)
		return button
	end

	newInstance("TextLabel", {
		Position = UDim2.fromOffset(352, 54),
		Size = UDim2.fromOffset(100, 16),
		BackgroundTransparency = 1,
		Text = "name",
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
	}, root)
	ui.name = newInstance("TextBox", {
		Position = UDim2.fromOffset(352, 74),
		Size = UDim2.fromOffset(232, 32),
		BackgroundColor3 = COLORS.off,
		BackgroundTransparency = 0.35,
		Text = "unsaved",
		TextColor3 = COLORS.text,
		ClearTextOnFocus = false,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
	}, root)
	corner(ui.name, 8)
	outline(ui.name, 0.7)

	makeButton("use", UDim2.fromOffset(352, 114), UDim2.fromOffset(112, 32), function()
		local name = draw.selected
		if #draw.points > 0 then
			name = ui.name.Text ~= "" and ui.name.Text or "unsaved"
			CompLarper.usePattern(draw.points, name)
		elseif name then
			for _, entry in ipairs(draw.saved) do
				if entry.name == name then
					CompLarper.usePattern(entry.points, name)
				end
			end
		else
			notify("Draw a pattern first", "bad")
		end

		CompLarper.refreshSaved()
	end)
	makeButton("save", UDim2.fromOffset(472, 114), UDim2.fromOffset(112, 32), function()
		if #draw.points < 2 then
			notify("Draw a pattern first", "bad")
			return
		end

		local name = ui.name.Text
		if name == "" or name == "unsaved" then
			name = "pattern " .. (#draw.saved + 1)
			ui.name.Text = name
		end

		local entry = { name = name, points = CompLarper.copyPoints(draw.points) }
		local replaced = false
		for index, existing in ipairs(draw.saved) do
			if existing.name == name then
				draw.saved[index] = entry
				replaced = true
			end
		end

		if not replaced then
			table.insert(draw.saved, entry)
		end

		draw.selected = name
		CompLarper.writePatterns()
		CompLarper.refreshSaved()
		notify("Pattern saved", "good")
	end)

	makeButton("flip", UDim2.fromOffset(352, 154), UDim2.fromOffset(72, 30), function()
		for _, point in ipairs(draw.points) do
			point.x = -point.x
		end

		CompLarper.refreshPad()
	end)
	makeButton("undo", UDim2.fromOffset(432, 154), UDim2.fromOffset(72, 30), function()
		local count = table.remove(draw.strokes)
		if count then
			CompLarper.truncatePattern(count)
		end
	end)
	makeButton("clear", UDim2.fromOffset(512, 154), UDim2.fromOffset(72, 30), function()
		CompLarper.truncatePattern(0)
		draw.strokes = {}
	end)

	newInstance("TextLabel", {
		Position = UDim2.fromOffset(352, 194),
		Size = UDim2.fromOffset(100, 16),
		BackgroundTransparency = 1,
		Text = "saved",
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
	}, root)
	ui.list = newInstance("ScrollingFrame", {
		Position = UDim2.fromOffset(352, 214),
		Size = UDim2.fromOffset(232, 114),
		BackgroundColor3 = Color3.fromRGB(12, 7, 20),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, root)
	corner(ui.list, 8)
	newInstance("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, ui.list)
	newInstance("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4) }, ui.list)

	makeButton("delete selected", UDim2.fromOffset(352, 338), UDim2.fromOffset(232, 32), function()
		for index, entry in ipairs(draw.saved) do
			if entry.name == draw.selected then
				table.remove(draw.saved, index)
				break
			end
		end

		draw.selected = nil
		CompLarper.writePatterns()
		CompLarper.refreshSaved()
	end)

	ui.hint = newInstance("TextLabel", {
		Position = UDim2.fromOffset(18, 380),
		Size = UDim2.fromOffset(566, 36),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = Enum.Font.Code,
		TextSize = 12,
	}, root)

	-- Drawing: press anywhere on the pad and drag; the pen starts at the end of your line,
	-- the white dot for the first stroke, and moves the way your finger or mouse moves.
	connect(pad.InputBegan, function(input)
		local kind = input.UserInputType
		if draw.drawing or (kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch) then
			return
		end

		local last = draw.points[#draw.points]
		draw.penX, draw.penY = last and last.x or 0, last and last.y or 0
		draw.penFrom = pointerPosition(input)
		draw.drawing = input
		table.insert(draw.strokes, #draw.points)
	end)
	connect(userInputService.InputChanged, function(input)
		local kind = input.UserInputType
		if draw.drawing and (kind == Enum.UserInputType.MouseMovement or input == draw.drawing) then
			CompLarper.dragPattern(input)
		end
	end)
	connect(userInputService.InputEnded, function(input)
		if draw.drawing and (input == draw.drawing or input.UserInputType == Enum.UserInputType.MouseButton1) then
			draw.drawing = nil
		end
	end)
end

---Open the draw pattern window.
function CompLarper.openDrawPad()
	if not gui then
		return
	end

	local draw = CompLarper.draw
	if not UI.drawPad or not UI.drawPad.root.Parent then
		CompLarper.buildDrawPad()
	end

	-- The red dot stays close to the white dot, like a real swing range.
	draw.enemyDist = 3.5

	UI.drawPad.root.Visible = true
	CompLarper.refreshPad()
	CompLarper.refreshSaved()
end

---Point at a distance along the running path.
---@param run table
---@param distance number
---@return Vector3
function CompLarper.pathPoint(run, distance)
	local points, cumulative = run.points, run.cumulative
	for index = run.segment, #points - 1 do
		if distance <= cumulative[index + 1] then
			local span = cumulative[index + 1] - cumulative[index]
			local alpha = span > 0.001 and (distance - cumulative[index]) / span or 1
			return points[index]:Lerp(points[index + 1], math.clamp(alpha, 0, 1))
		end
	end

	return points[#points]
end

---End the running pattern.
---@param reason string?
function CompLarper.stopPattern(reason)
	local draw = CompLarper.draw
	if not draw.run then
		return
	end

	local run = draw.run
	draw.run = nil
	pcall(runService.UnbindFromRenderStep, runService, "CompLarperPattern")
	if reason then
		log(string.format("pattern stopped: %s (worst miss %.1f studs)", reason, run.maxError or 0))
	end
end

---Signed angle from one flat direction to another, positive turning left.
---@param a Vector3
---@param b Vector3
---@return number
function CompLarper.angleTo(a, b)
	return math.atan2(a:Cross(b).Y, a:Dot(b))
end

---Resample a drawn path at an even spacing and smooth out the shake of the hand.
---@param points Vector3[]
---@param spacing number
---@return Vector3[]
function CompLarper.smoothPath(points, spacing)
	local result = { points[1] }
	local need = spacing
	for index = 2, #points do
		local a, b = points[index - 1], points[index]
		local length = (b - a).Magnitude
		local at = need
		while at <= length do
			table.insert(result, a:Lerp(b, at / length))
			at += spacing
		end

		need = at - length
	end

	local last = points[#points]
	if (result[#result] - last).Magnitude > 0.5 then
		table.insert(result, last)
	else
		result[#result] = last
	end

	-- Two light passes keep the shape but take out the kinks.
	for _ = 1, 2 do
		local copy = table.clone(result)
		for index = 2, #result - 1 do
			result[index] = (copy[index - 1] + copy[index] * 2 + copy[index + 1]) / 4
		end
	end

	return result
end

---Steer the camera along the pattern and dash forward until it is done.
---@param delta number
function CompLarper.updatePattern(delta)
	local draw = CompLarper.draw
	local run = draw.run
	if not run then
		return
	end

	local _, myRoot, humanoid = getMe()
	local camera = workspace.CurrentCamera
	local now = os.clock()
	if not (myRoot and humanoid and camera) or humanoid.Health <= 0 then
		CompLarper.stopPattern("lost character")
		return
	end

	if now - run.startedAt > 3.5 then
		CompLarper.stopPattern("timeout")
		return
	end

	local flat = Vector3.new(1, 0, 1)
	local position = myRoot.Position * flat
	local velocity = myRoot.AssemblyLinearVelocity * flat
	local speed = velocity.Magnitude

	-- Steer from where we will be when the camera turn lands, not where we are.
	local predicted = position + velocity * (getLead() * 0.5 + 0.016)
	local points, cumulative = run.points, run.cumulative
	local count = #points

	-- Progress along the path: the closest point within a window ahead, never going back.
	local window = run.progress + 14 + speed * 0.1
	local bestDistance, bestSegment, bestProgress = math.huge, run.segment, run.progress
	for index = run.segment, count - 1 do
		if cumulative[index] > window then
			break
		end

		local a, b = points[index], points[index + 1]
		local ab = b - a
		local lengthSquared = ab:Dot(ab)
		local alpha = lengthSquared > 0.0001 and math.clamp((predicted - a):Dot(ab) / lengthSquared, 0, 1) or 0
		local distance = (a + ab * alpha - predicted).Magnitude
		if distance < bestDistance then
			bestDistance, bestSegment, bestProgress = distance, index, cumulative[index] + math.sqrt(lengthSquared) * alpha
		end
	end

	run.segment = bestSegment
	run.progress = math.max(run.progress, bestProgress)
	run.maxError = math.max(run.maxError, bestDistance)
	-- Finished the moment the end of the line is reached, so the camera is handed back at once.
	local remaining = run.total - run.progress
	if remaining <= 4 or (predicted - points[count]).Magnitude < 5 then
		CompLarper.stopPattern("done")
		return
	end

	-- Stopped short of the end with no dash left that would help: let go, do not keep holding the camera.
	if run.dashes > 0 and speed < 10 and now - run.lastDash > 0.6 and (remaining < draw.reach * 0.6 or run.dashes >= 5) then
		CompLarper.stopPattern("done")
		return
	end

	if bestDistance > 30 and now - run.startedAt > 0.6 then
		CompLarper.stopPattern("lost the line")
		return
	end

	-- Pure pursuit: the dash heading follows the camera with a lag, so the camera is held ahead of
	-- the real heading by (turn rate the line needs) x (that lag). Steer Ahead is how far up the line we
	-- aim, Turn Boost is how much of the lag we lead by.
	local steer = Settings.drawSteer / 100
	local boost = Settings.drawTurn / 100
	local lookAhead = math.clamp(3 + steer * draw.reach * 0.4 + speed * 0.06, 3, math.max(3, remaining))
	local toAim = CompLarper.pathPoint(run, math.min(run.progress + lookAhead, run.total)) - predicted
	local look = camera.CFrame.LookVector * flat
	if toAim.Magnitude > 0.5 and look.Magnitude > 0.05 then
		look = look.Unit
		local aim = toAim.Unit
		local target = aim
		local lead = 0

		if speed > 30 then
			local heading = velocity.Unit
			local alpha = CompLarper.angleTo(heading, aim)
			local turnRate = speed * 2 * math.sin(math.clamp(alpha, -math.pi / 2, math.pi / 2)) / math.max(toAim.Magnitude, 2)
			local lag = 0.12 * (0.4 + 1.2 * boost)
			lead = math.clamp(turnRate * lag, -math.rad(100), math.rad(100))

			-- On straight stretches the gap between camera and dash is the steady offset, not the lag.
			if math.abs(turnRate) < 0.3 then
				local measured = CompLarper.angleTo(look, heading)
				run.offset = math.clamp(run.offset + (measured - run.offset) * 0.25, -1.2, 1.2)
			end

			target = (CFrame.Angles(0, lead, 0) * heading)
		end

		local angle = CompLarper.angleTo(look, target.Unit) - run.offset
		angle = math.atan2(math.sin(angle), math.cos(angle))
		run.error = CompLarper.angleTo(look, aim) - run.offset
		run.error = math.atan2(math.sin(run.error), math.cos(run.error))

		-- The lead already carries the bend, so most of the remaining angle is closed every frame.
		local share = 1 - (1 - (0.55 + 0.4 * boost)) ^ (delta * 60)
		local limit = math.rad(2400) * delta
		local step = math.clamp(angle * share, -limit, limit)
		local pivot = myRoot.Position
		camera.CFrame = CFrame.new(pivot) * CFrame.Angles(0, step, 0) * (CFrame.new(-pivot) * camera.CFrame)
	end

	-- Learn how far one dash really goes.
	if run.dashStart then
		run.peak = math.max(run.peak, speed)
		if run.peak > 30 and speed < 15 then
			local moved = (position - run.dashStart).Magnitude
			if moved > 8 and moved < 120 then
				draw.reach = draw.measured and (draw.reach * 0.6 + moved * 0.4) or moved
				draw.measured = true
				shared.CompLarperReach = draw.reach
			end

			run.dashStart = nil
		end
	end

	-- Dash forward again once the last dash is over and the camera points along the line.
	if run.dashes < 5 and remaining > 8 and now - run.lastDash >= 0.4 and speed < 22 then
		run.waitSince = run.waitSince or now
		local aligned = run.error ~= nil and math.abs(run.error) < 0.2
		if aligned or now - run.waitSince > 0.25 then
			local remote = getRemote()
			if remote then
				remote:FireServer({ Dash = Enum.KeyCode.W, Key = Enum.KeyCode.Q, Goal = "KeyPress" })
				run.dashes += 1
				run.lastDash = now
				run.dashStart = position
				run.peak = 0
				run.waitSince = nil
			end
		end
	end
end

---Watch the enemy after our uppercut and learn how long it takes to launch them.
---A miss with the tech already sent means it went out too early, so the delay grows.
---@param startedAt number
---@param teched boolean
function CompLarper.watchLaunch(startedAt, teched)
	local _, myRoot = getMe()
	local enemy = myRoot and getNearestTarget(myRoot, 14)
	if not enemy then
		return
	end

	local baseY = enemy.Position.Y
	task.spawn(function()
		while os.clock() - startedAt < 1.4 do
			runService.Heartbeat:Wait()
			if not enemy.Parent then
				return
			end

			if enemy.AssemblyLinearVelocity.Y > 25 or enemy.Position.Y - baseY > 3 then
				local measured = math.clamp(os.clock() - startedAt, 0.05, 1.2)
				shared.CompLarperHit = shared.CompLarperHit and (shared.CompLarperHit * 0.6 + measured * 0.4) or measured
				log(string.format("tech: uppercut launched them after %.0f ms (learned %.0f ms)", measured * 1000, shared.CompLarperHit * 1000))
				return
			end
		end

		-- Nothing launched. If the tech cancelled the swing, push the delay later.
		if teched then
			shared.CompLarperHit = math.min((shared.CompLarperHit or 0.25) + 0.05, 0.7)
			log(string.format("tech: no launch seen, delay raised to %.0f ms", shared.CompLarperHit * 1000))
		end
	end)
end

---Seconds to wait before the tech so it goes out after the uppercut lands.
---The learned time is a round trip (we see the launch a ping late), so the lead is taken off.
---@param track AnimationTrack?
---@return number
function CompLarper.techDelay(track)
	local delay = Settings.drawDelay / 1000
	if not Settings.drawAutoDelay then
		return delay
	end

	local hit = shared.CompLarperHit
	if hit then
		return delay + math.max(0, hit - getLead()) + 0.02
	end

	-- Nothing learned yet: a guess from the swing length until the first launch is seen.
	return delay + (track and track.Length * 0.35 or 0.25)
end

---Tech out of an uppercut: press Q and run the active pattern.
---@param reason string
---@param track AnimationTrack?
function CompLarper.tech(reason, track)
	local now = os.clock()
	if not (Settings.drawOnUppercut and Settings.drawPattern) or now < (CompLarper.techAt or 0) then
		return
	end

	CompLarper.techAt = now + 1.5
	local delay = CompLarper.techDelay(track)
	log(string.format("tech: %s, waiting %.0f ms", reason, delay * 1000))
	CompLarper.watchLaunch(now, true)
	task.delay(delay, function()
		CompLarper.startPattern(true)
	end)
end

---Start the active pattern toward the nearest enemy, or cancel it when it is already running.
---@param auto boolean? Started by a trigger: dash at once and never cancel a run.
function CompLarper.startPattern(auto)
	local draw = CompLarper.draw
	if not Settings.drawPattern then
		notify("Draw Pattern is off", "bad")
		return
	end

	if draw.run then
		if not auto then
			CompLarper.stopPattern("cancelled")
			notify("Pattern cancelled", "dim")
		end

		return
	end

	local pattern = draw.active
	if #pattern < 2 then
		-- No pattern drawn: a trigger still techs with a plain dash.
		if auto then
			local remote = getRemote()
			if remote then
				remote:FireServer({ Dash = EVASIVE_KEYS[Settings.evasiveDirection] or Enum.KeyCode.S, Key = Enum.KeyCode.Q, Goal = "KeyPress" })
			end
		else
			notify("Draw and use a pattern first", "bad")
		end

		return
	end

	local _, myRoot, humanoid = getMe()
	local camera = workspace.CurrentCamera
	if not (myRoot and humanoid and humanoid.Health > 0 and camera) then
		return
	end

	stopLock()

	-- Up on the pad is the way to the enemy; with nobody near it is where the camera looks.
	local flat = Vector3.new(1, 0, 1)
	local target = getNearestTarget(myRoot, 90)
	local facing = ((target and (target.Position - myRoot.Position)) or camera.CFrame.LookVector) * flat
	if facing.Magnitude < 0.1 then
		facing = Vector3.new(0, 0, -1)
	end

	local forward = facing.Unit
	local right = forward:Cross(Vector3.yAxis)

	-- Fit To Dash stretches the pattern so its farthest point sits on the dash circle.
	local farthest = 0
	for _, point in ipairs(pattern) do
		farthest = math.max(farthest, math.sqrt(point.x * point.x + point.y * point.y))
	end

	local scale = (Settings.drawFit and farthest > 0.5) and draw.reach / farthest or 1
	local origin = myRoot.Position * flat
	local raw = { origin }
	for _, point in ipairs(pattern) do
		table.insert(raw, origin + right * (point.x * scale) + forward * (point.y * scale))
	end

	-- Even spacing and no hand shake, so the camera follows the line and not the wobble.
	local points = CompLarper.smoothPath(raw, 2)
	local cumulative = { 0 }
	for index = 2, #points do
		cumulative[index] = cumulative[index - 1] + (points[index] - points[index - 1]).Magnitude
	end

	if cumulative[#cumulative] < 4 then
		notify("Pattern is too short", "bad")
		return
	end

	draw.run = {
		points = points,
		cumulative = cumulative,
		total = cumulative[#cumulative],
		segment = 1,
		progress = 0,
		dashes = 0,
		lastDash = 0,
		peak = 0,
		offset = 0,
		maxError = 0,
		startedAt = os.clock(),
	}

	-- A tech presses Q right away, even while flying, so turn onto the line first.
	if auto then
		local look = camera.CFrame.LookVector * flat
		local first = points[math.min(#points, 4)] - origin
		if look.Magnitude > 0.05 and first.Magnitude > 0.1 then
			local pivot = myRoot.Position
			camera.CFrame = CFrame.new(pivot) * CFrame.Angles(0, CompLarper.angleTo(look.Unit, first.Unit), 0) * (CFrame.new(-pivot) * camera.CFrame)
		end

		local remote = getRemote()
		if remote then
			remote:FireServer({ Dash = Enum.KeyCode.W, Key = Enum.KeyCode.Q, Goal = "KeyPress" })
			draw.run.dashes = 1
			draw.run.lastDash = os.clock()
			draw.run.dashStart = origin
		end
	end

	-- After the camera script, so our turn is the last word each frame.
	runService:BindToRenderStep("CompLarperPattern", Enum.RenderPriority.Camera.Value + 1, CompLarper.updatePattern)
	log(string.format("pattern started: %s, %d points, scale %.2f", draw.activeName, #pattern, scale))
end

-- FPS Booster state.
CompLarper.fps = {
	saved = setmetatable({}, { __mode = "k" }),
	moved = {},
	hooked = {},
	characters = setmetatable({}, { __mode = "k" }),
	connections = {},
	keys = { "fpsPreset" },
	flags = {},
	-- What each preset turns on.
	presets = {
		Off = {},
		Low = { vfx = true, custom = true },
		Potato = { vfx = true, custom = true, sky = true, strip = true, ground = true },
		Extreme = { vfx = true, custom = true, sky = true, strip = true, ground = true, extreme = true },
	},
	signature = "",
	token = 0,
	active = false,
	lastBurst = 0,
	lastLighting = 0,
	count = 0,
	lighting = nil,
	folder = nil,
	sky = nil,
	atmosphere = nil,
	colors = {
		White = Color3.fromRGB(255, 255, 255),
		Pink = Color3.fromRGB(255, 120, 190),
		Cyan = Color3.fromRGB(90, 220, 255),
		Red = Color3.fromRGB(255, 70, 70),
		Gold = Color3.fromRGB(255, 205, 80),
	},
	-- Classes whose effect is cut by No VFX, and the properties that do it.
	vfx = {
		ParticleEmitter = { Enabled = false, Transparency = NumberSequence.new(1) },
		Trail = { Enabled = false, Transparency = NumberSequence.new(1) },
		Beam = { Enabled = false, Transparency = NumberSequence.new(1) },
		Fire = { Enabled = false },
		Smoke = { Enabled = false, Opacity = 0 },
		Sparkles = { Enabled = false },
		PointLight = { Enabled = false },
		SpotLight = { Enabled = false },
		SurfaceLight = { Enabled = false },
		BloomEffect = { Enabled = false },
		BlurEffect = { Enabled = false },
		ColorCorrectionEffect = { Enabled = false },
		DepthOfFieldEffect = { Enabled = false },
		SunRaysEffect = { Enabled = false },
	},
	grey = Color3.fromRGB(150, 150, 150),
}

---Change a property and remember what it was so it can be put back.
---@param instance Instance
---@param property string
---@param value any
function CompLarper.fpsSet(instance, property, value)
	local saved = CompLarper.fps.saved
	local record = saved[instance]
	if not record then
		record = {}
		saved[instance] = record
	end

	if record[property] == nil then
		record[property] = instance[property]
	end

	instance[property] = value
end

---Whether an instance sits inside a player or NPC model.
---@param instance Instance
---@return boolean
function CompLarper.fpsIsCharacter(instance)
	local characters = CompLarper.fps.characters
	local parent = instance.Parent
	while parent and parent ~= workspace do
		if characters[parent] then
			return true
		end

		if parent:FindFirstChildOfClass("Humanoid") then
			characters[parent] = true
			return true
		end

		parent = parent.Parent
	end

	return false
end

---Make a burst part.
---@param size Vector3
---@param cframe CFrame
---@param color Color3
---@param shape Enum.PartType
---@return Part
function CompLarper.fpsPart(size, cframe, color, shape)
	local part = newInstance("Part", {
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Massless = true,
		Material = Enum.Material.Neon,
		Shape = shape,
		Size = size,
		CFrame = cframe,
		Color = color,
		Transparency = 0.1,
	}, CompLarper.vfxFolder())
	return part
end

---A flash with shards flying out.
---@param position Vector3
---@param scale number
function CompLarper.fpsShards(position, scale)
	local color = CompLarper.fpsColor()
	local fade = TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	local flash = CompLarper.fpsPart(Vector3.one * 1.5 * scale, CFrame.new(position), color, Enum.PartType.Ball)
	tweenService:Create(flash, fade, { Size = Vector3.one * 8 * scale, Transparency = 1 }):Play()
	task.delay(0.3, flash.Destroy, flash)

	for _ = 1, 8 do
		local direction = Vector3.new(math.random() - 0.5, math.random() * 0.8 - 0.1, math.random() - 0.5)
		if direction.Magnitude < 0.1 then
			direction = Vector3.yAxis
		end

		direction = direction.Unit
		local start = CFrame.lookAt(position, position + direction)
		local shard = CompLarper.fpsPart(Vector3.new(0.18, 0.18, 1.4) * scale, start, color, Enum.PartType.Block)
		local travel = (4 + math.random() * 4) * scale
		tweenService:Create(shard, fade, { CFrame = start + direction * travel, Transparency = 1 }):Play()
		task.delay(0.3, shard.Destroy, shard)
	end
end

---Pick the burst colour.
---@return Color3
function CompLarper.fpsColor()
	return CompLarper.fps.colors[Settings.fpsVfxColor] or COLORS.accent
end

---Flat rings that rush outward.
---@param position Vector3
---@param scale number
function CompLarper.fpsShockwave(position, scale)
	local color = CompLarper.fpsColor()
	for index = 1, 2 do
		local ring = CompLarper.fpsPart(Vector3.new(0.25, 1, 1), CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90)), color, Enum.PartType.Cylinder)
		local info = TweenInfo.new(0.3 + index * 0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		task.delay((index - 1) * 0.05, function()
			if ring.Parent then
				tweenService:Create(ring, info, { Size = Vector3.new(0.1, 13 * scale * index, 13 * scale * index), Transparency = 1 }):Play()
			end
		end)
		task.delay(0.55, ring.Destroy, ring)
	end
end

---Two thin blades that cross and thin out.
---@param position Vector3
---@param scale number
function CompLarper.fpsSlash(position, scale)
	local color = CompLarper.fpsColor()
	local base = CFrame.new(position) * CFrame.Angles(0, math.random() * math.pi, math.random() * math.pi)
	for index = 1, 2 do
		local cframe = base * CFrame.Angles(0, 0, math.rad(index == 1 and 35 or -35))
		local blade = CompLarper.fpsPart(Vector3.new(0.2, 0.2, 2 * scale), cframe, color, Enum.PartType.Block)
		tweenService:Create(blade, TweenInfo.new(0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.02, 0.02, 12 * scale),
			Transparency = 1,
		}):Play()
		task.delay(0.3, blade.Destroy, blade)
	end
end

---Small stars that float up and shrink.
---@param position Vector3
---@param scale number
function CompLarper.fpsStars(position, scale)
	local color = CompLarper.fpsColor()
	for _ = 1, 7 do
		local star = CompLarper.fpsPart(Vector3.one * 0.5 * scale, CFrame.new(position), color, Enum.PartType.Ball)
		local offset = Vector3.new((math.random() - 0.5) * 6, 2 + math.random() * 4, (math.random() - 0.5) * 6) * scale
		tweenService:Create(star, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			CFrame = CFrame.new(position + offset),
			Size = Vector3.one * 0.05,
			Transparency = 1,
		}):Play()
		task.delay(0.55, star.Destroy, star)
	end
end

---A white hot core under every burst so it reads as a hit.
---@param position Vector3
---@param scale number
function CompLarper.fpsCore(position, scale)
	local core = CompLarper.fpsPart(Vector3.one * 2.4 * scale, CFrame.new(position), Color3.new(1, 1, 1), Enum.PartType.Ball)
	core.Transparency = 0
	tweenService:Create(core, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.one * 0.3,
		Transparency = 1,
	}):Play()
	task.delay(0.2, core.Destroy, core)
end

---A tall beam that shoots up from the hit.
---@param position Vector3
---@param scale number
function CompLarper.fpsPillar(position, scale)
	local color = CompLarper.fpsColor()
	local beam = CompLarper.fpsPart(Vector3.new(2.2 * scale, 0.5, 2.2 * scale), CFrame.new(position), color, Enum.PartType.Block)
	tweenService:Create(beam, TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.2, 18 * scale, 0.2),
		CFrame = CFrame.new(position + Vector3.new(0, 7 * scale, 0)),
		Transparency = 1,
	}):Play()
	task.delay(0.36, beam.Destroy, beam)
	CompLarper.fpsShockwave(position, scale * 0.6)
end

---Cubes that wind up and away in a spiral.
---@param position Vector3
---@param scale number
function CompLarper.fpsSpiral(position, scale)
	local color = CompLarper.fpsColor()
	local cubes = {}
	for index = 1, 10 do
		cubes[index] = CompLarper.fpsPart(Vector3.one * 0.4 * scale, CFrame.new(position), color, Enum.PartType.Block)
	end

	local started = os.clock()
	task.spawn(function()
		while true do
			local alpha = (os.clock() - started) / 0.45
			if alpha >= 1 then
				break
			end

			for index, cube in ipairs(cubes) do
				local angle = index * 0.63 + alpha * 4.5
				local radius = (0.8 + alpha * 4) * scale
				cube.CFrame = CFrame.new(position + Vector3.new(math.cos(angle) * radius, alpha * 5 * scale, math.sin(angle) * radius))
				cube.Transparency = 0.1 + alpha * 0.9
				cube.Size = Vector3.one * 0.4 * scale * (1 - alpha * 0.8)
			end

			task.wait()
		end

		for _, cube in ipairs(cubes) do
			cube:Destroy()
		end
	end)
end

---An anime sparkle: a cross that faces the camera and snaps shut.
---@param position Vector3
---@param scale number
function CompLarper.fpsCross(position, scale)
	local color = CompLarper.fpsColor()
	local camera = workspace.CurrentCamera
	local base = CFrame.lookAt(position, camera and camera.CFrame.Position or position + Vector3.zAxis)
	for index = 1, 2 do
		local cframe = base * CFrame.Angles(0, 0, math.rad(index == 1 and 0 or 90) + math.rad(25))
		local arm = CompLarper.fpsPart(Vector3.new(9 * scale, 0.3, 0.3), cframe, index == 1 and color or Color3.new(1, 1, 1), Enum.PartType.Block)
		tweenService:Create(arm, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Size = Vector3.new(0.05, 0.05, 0.05),
			Transparency = 1,
		}):Play()
		task.delay(0.32, arm.Destroy, arm)
	end
end

---Blocky shards that fall apart, a glitchy hit.
---@param position Vector3
---@param scale number
function CompLarper.fpsGlitch(position, scale)
	local color = CompLarper.fpsColor()
	for index = 1, 7 do
		local size = (0.5 + math.random() * 1.1) * scale
		local offset = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 5 * scale
		local cube = CompLarper.fpsPart(Vector3.new(size, size * (0.3 + math.random()), size), CFrame.new(position + offset), index % 2 == 0 and Color3.new(1, 1, 1) or color, Enum.PartType.Block)
		tweenService:Create(cube, TweenInfo.new(0.1 + math.random() * 0.2, Enum.EasingStyle.Linear), {
			CFrame = CFrame.new(position + offset * 1.6),
			Transparency = 1,
		}):Play()
		task.delay(0.35, cube.Destroy, cube)
	end
end

---Chunky grid lines on the ground around you, flat and low detail on purpose.
function CompLarper.fpsGround()
	local fps = CompLarper.fps
	if not (fps.flags.ground and fps.folder and fps.folder.Parent) then
		return
	end

	local character, root = getMe()
	if not root then
		return
	end

	local spacing, half = 10, 7
	if not fps.grid then
		fps.grid = { x = {}, z = {}, key = "" }
		for index = 1, half * 2 + 1 do
			local lineX = CompLarper.fpsPart(Vector3.new(spacing * (half * 2), 0.06, 0.35), CFrame.new(0, -1000, 0), COLORS.accent, Enum.PartType.Block)
			local lineZ = CompLarper.fpsPart(Vector3.new(0.35, 0.06, spacing * (half * 2)), CFrame.new(0, -1000, 0), COLORS.accent, Enum.PartType.Block)
			lineX.Material, lineZ.Material = Enum.Material.SmoothPlastic, Enum.Material.SmoothPlastic
			lineX.Transparency, lineZ.Transparency = 0.45, 0.45
			fps.grid.x[index], fps.grid.z[index] = lineX, lineZ
		end
	end

	local now = os.clock()
	if now - (fps.lastGround or 0) < 0.1 then
		return
	end
	fps.lastGround = now

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character, fps.folder }
	local hit = workspace:Raycast(root.Position, Vector3.new(0, -40, 0), params)
	local height = (hit and hit.Position.Y or root.Position.Y - 3) + 0.08

	local centerX = math.floor(root.Position.X / spacing + 0.5) * spacing
	local centerZ = math.floor(root.Position.Z / spacing + 0.5) * spacing
	local key = string.format("%d,%d,%.1f", centerX, centerZ, height)
	if key == fps.grid.key then
		return
	end
	fps.grid.key = key

	for index = 1, half * 2 + 1 do
		local offset = (index - half - 1) * spacing
		fps.grid.x[index].CFrame = CFrame.new(centerX, height, centerZ + offset)
		fps.grid.z[index].CFrame = CFrame.new(centerX + offset, height, centerZ)
		fps.grid.x[index].Color = COLORS.accent
		fps.grid.z[index].Color = COLORS.accent
	end
end

---Play the chosen burst style.
---@param position Vector3
function CompLarper.fpsBurst(position)
	local fps = CompLarper.fps
	if not (fps.folder and fps.folder.Parent) then
		return
	end

	local now = os.clock()
	if now - fps.lastBurst < 0.04 then
		return
	end
	fps.lastBurst = now

	local scale = Settings.fpsVfxSize / 100
	local style = Settings.fpsVfxStyle
	if style == "Random" then
		style = ({ "Burst", "Shockwave", "Slash", "Stars", "Pillar", "Spiral", "Cross", "Glitch" })[math.random(1, 8)]
	end

	CompLarper.fpsCore(position, scale)
	if style == "Shockwave" then
		CompLarper.fpsShockwave(position, scale)
	elseif style == "Slash" then
		CompLarper.fpsSlash(position, scale)
	elseif style == "Stars" then
		CompLarper.fpsStars(position, scale)
	elseif style == "Pillar" then
		CompLarper.fpsPillar(position, scale)
	elseif style == "Spiral" then
		CompLarper.fpsSpiral(position, scale)
	elseif style == "Cross" then
		CompLarper.fpsCross(position, scale)
	elseif style == "Glitch" then
		CompLarper.fpsGlitch(position, scale)
	else
		CompLarper.fpsShards(position, scale)
	end
end

---Streaks that stay behind you while you dash.
function CompLarper.fpsDashTrail()
	local fps = CompLarper.fps
	if not (fps.flags.custom and Settings.fpsDashTrail and fps.folder and fps.folder.Parent) then
		return
	end

	local now = os.clock()
	if now - (fps.lastTrail or 0) < 0.03 then
		return
	end

	local _, root = getMe()
	if not root then
		return
	end

	local velocity = root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
	if velocity.Magnitude < 45 then
		return
	end

	fps.lastTrail = now
	local scale = Settings.fpsVfxSize / 100
	local streak = CompLarper.fpsPart(Vector3.new(0.6, 0.6, 4) * scale, CFrame.lookAt(root.Position, root.Position + velocity), CompLarper.fpsColor(), Enum.PartType.Block)
	tweenService:Create(streak, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.05, 0.05, 6 * scale),
		Transparency = 1,
	}):Play()
	task.delay(0.4, streak.Destroy, streak)
end

---Watch a humanoid and burst when it takes damage.
---@param humanoid Humanoid
function CompLarper.fpsHook(humanoid)
	local hooked = CompLarper.fps.hooked
	if hooked[humanoid] then
		return
	end

	local last = humanoid.Health
	hooked[humanoid] = humanoid.HealthChanged:Connect(function(health)
		if health < last - 0.5 and CompLarper.fps.flags.custom then
			local root = humanoid.RootPart or (humanoid.Parent and humanoid.Parent:FindFirstChild("HumanoidRootPart"))
			if root then
				CompLarper.fpsBurst(root.Position + Vector3.new(0, 1, 0))
			end
		end

		last = health
	end)
end

---Map parts always, other players' models only on Extreme, never your own.
---@param instance Instance
---@return boolean
function CompLarper.fpsStrippable(instance)
	if not CompLarper.fpsIsCharacter(instance) then
		return true
	end

	if not CompLarper.fps.flags.extreme then
		return false
	end

	local own = localPlayer.Character
	return not (own and instance:IsDescendantOf(own))
end

---Apply the enabled boosts to one instance.
---@param instance Instance
function CompLarper.fpsApply(instance)
	local fps = CompLarper.fps
	if instance.Parent == CompLarper.fx.folder or instance == fps.sky or instance == fps.atmosphere then
		return
	end

	fps.count += 1

	if fps.flags.vfx then
		local cut = fps.vfx[instance.ClassName]
		if cut then
			for property, value in pairs(cut) do
				CompLarper.fpsSet(instance, property, value)
			end
			return
		end
	end

	if fps.flags.custom and instance:IsA("Humanoid") then
		CompLarper.fpsHook(instance)
		return
	end

	if fps.flags.sky and instance.Parent == lightingService and (instance:IsA("Sky") or instance:IsA("Atmosphere")) then
		fps.moved[instance] = instance.Parent
		instance.Parent = nil
		return
	end

	if not fps.flags.strip then
		return
	end

	if instance:IsA("Decal") or instance:IsA("Texture") then
		CompLarper.fpsSet(instance, "Transparency", 1)
	elseif instance:IsA("SurfaceAppearance") then
		fps.moved[instance] = instance.Parent
		instance.Parent = nil
	elseif fps.flags.extreme and (instance:IsA("Shirt") or instance:IsA("Pants") or instance:IsA("ShirtGraphic")) then
		if not (localPlayer.Character and instance:IsDescendantOf(localPlayer.Character)) then
			CompLarper.fpsSet(instance, instance:IsA("Shirt") and "ShirtTemplate" or instance:IsA("Pants") and "PantsTemplate" or "Graphic", "")
		end
	elseif instance:IsA("BasePart") and not instance:IsA("Terrain") and CompLarper.fpsStrippable(instance) then
		if fps.flags.extreme and instance.Parent and instance.Parent:IsA("Accessory") then
			CompLarper.fpsSet(instance, "Transparency", 1)
		end

		CompLarper.fpsSet(instance, "Material", Enum.Material.SmoothPlastic)
		CompLarper.fpsSet(instance, "Reflectance", 0)
		CompLarper.fpsSet(instance, "CastShadow", false)
		if instance:IsA("MeshPart") then
			CompLarper.fpsSet(instance, "TextureID", "")
		end
	end
end

---Grey sky and flat lighting, re-applied because games keep changing it.
function CompLarper.fpsLighting()
	local fps = CompLarper.fps
	local grey = fps.grey

	if not fps.lighting then
		fps.lighting = {}
		for _, property in ipairs({
			"Ambient", "OutdoorAmbient", "ColorShift_Top", "ColorShift_Bottom", "FogColor",
			"GlobalShadows", "EnvironmentDiffuseScale", "EnvironmentSpecularScale",
		}) do
			fps.lighting[property] = lightingService[property]
		end
	end

	if fps.flags.sky then
		lightingService.Ambient = grey
		lightingService.OutdoorAmbient = grey
		lightingService.ColorShift_Top = Color3.new()
		lightingService.ColorShift_Bottom = Color3.new()
		lightingService.FogColor = grey
		lightingService.EnvironmentDiffuseScale = 0
		lightingService.EnvironmentSpecularScale = 0

		if not (fps.sky and fps.sky.Parent) then
			fps.sky = newInstance("Sky", {
				Name = "FpsGreySky",
				CelestialBodiesShown = false,
				StarCount = 0,
				SkyboxBk = "", SkyboxDn = "", SkyboxFt = "", SkyboxLf = "", SkyboxRt = "", SkyboxUp = "",
			}, lightingService)
		end

		if not (fps.atmosphere and fps.atmosphere.Parent) then
			fps.atmosphere = newInstance("Atmosphere", {
				Name = "FpsGreyAtmosphere",
				Density = 0.2,
				Offset = 1,
				Color = grey,
				Decay = grey,
				Glare = 0,
				Haze = 0,
			}, lightingService)
		end

		for _, child in ipairs(lightingService:GetChildren()) do
			if (child:IsA("Sky") or child:IsA("Atmosphere")) and child ~= fps.sky and child ~= fps.atmosphere then
				fps.moved[child] = lightingService
				child.Parent = nil
			end
		end
	end

	if fps.flags.strip then
		lightingService.GlobalShadows = false
	end
end

---Turn the booster on.
function CompLarper.fpsStart()
	local fps = CompLarper.fps
	fps.active = true
	fps.token += 1
	fps.count = 0
	local token = fps.token

	fps.folder = CompLarper.vfxFolder()

	CompLarper.fpsLighting()

	if fps.flags.strip then
		pcall(function()
			local terrain = workspace.Terrain
			CompLarper.fpsSet(terrain, "Decoration", false)
			CompLarper.fpsSet(terrain, "WaterWaveSize", 0)
			CompLarper.fpsSet(terrain, "WaterWaveSpeed", 0)
			CompLarper.fpsSet(terrain, "WaterReflectance", 0)
		end)

		pcall(function()
			local rendering = settings().Rendering
			fps.quality = fps.quality or rendering.QualityLevel
			rendering.QualityLevel = Enum.QualityLevel.Level01
		end)
	end

	local function onAdded(instance)
		pcall(CompLarper.fpsApply, instance)
	end
	table.insert(fps.connections, workspace.DescendantAdded:Connect(onAdded))
	table.insert(fps.connections, lightingService.DescendantAdded:Connect(onAdded))

	-- Sweep what already exists in batches so the game does not freeze.
	task.spawn(function()
		local processed = 0
		for _, root in ipairs({ lightingService, workspace }) do
			for _, instance in ipairs(root:GetDescendants()) do
				if fps.token ~= token then
					return
				end

				onAdded(instance)
				processed += 1
				if processed % 400 == 0 then
					task.wait()
				end
			end
		end
	end)

	log("fps booster on")
end

---Turn the booster off and put everything back.
function CompLarper.fpsStop()
	local fps = CompLarper.fps
	if not fps.active then
		return
	end

	fps.active = false
	fps.token += 1

	for _, connection in ipairs(fps.connections) do
		connection:Disconnect()
	end
	table.clear(fps.connections)

	for _, connection in pairs(fps.hooked) do
		connection:Disconnect()
	end
	table.clear(fps.hooked)

	for instance, record in pairs(fps.saved) do
		for property, value in pairs(record) do
			pcall(function()
				instance[property] = value
			end)
		end
	end
	table.clear(fps.saved)

	for instance, parent in pairs(fps.moved) do
		pcall(function()
			instance.Parent = parent
		end)
	end
	table.clear(fps.moved)

	for _, own in ipairs({ fps.sky, fps.atmosphere }) do
		pcall(own.Destroy, own)
	end
	fps.sky, fps.atmosphere, fps.folder, fps.grid = nil, nil, nil, nil

	if fps.lighting then
		for property, value in pairs(fps.lighting) do
			pcall(function()
				lightingService[property] = value
			end)
		end
		fps.lighting = nil
	end

	if fps.quality then
		pcall(function()
			settings().Rendering.QualityLevel = fps.quality
		end)
		fps.quality = nil
	end

	log("fps booster off")
end

---Per frame: restart when a switch changed, and hold the lighting.
---@param delta number
function CompLarper.updateFps(delta)
	local fps = CompLarper.fps
	fps.flags = fps.presets[Settings.fpsPreset] or fps.presets.Off
	local parts = {}
	for index, key in ipairs(fps.keys) do
		parts[index] = tostring(Settings[key])
	end

	local signature = table.concat(parts, ",")
	if signature ~= fps.signature then
		fps.signature = signature
		CompLarper.fpsStop()
		if next(fps.flags) then
			CompLarper.fpsStart()
		end
		return
	end

	if not fps.active then
		return
	end

	CompLarper.fpsDashTrail()
	CompLarper.fpsGround()

	local now = os.clock()
	if now - fps.lastLighting >= 1 then
		fps.lastLighting = now
		CompLarper.fpsLighting()
	end
end

-- Extra VFX state.
CompLarper.fx = {
	folder = nil,
	screen = nil,
	combo = 0,
	comboAt = 0,
	blocking = false,
	blockAt = 0,
	checkAt = 0,
	wasAir = false,
	fallSpeed = 0,
	lastHealth = nil,
	emoting = false,
	emoteStyle = "Sparkles",
	emoteAt = 0,
	emoteStartedAt = 0,
	alive = 0,
	petalAt = 0,
	lineAt = 0,
	outlines = {},
}

---The folder every custom effect part lives in.
---@return Folder
function CompLarper.vfxFolder()
	local fx = CompLarper.fx
	if not (fx.folder and fx.folder.Parent) then
		fx.folder = newInstance("Folder", { Name = "FpsVfx" }, workspace.CurrentCamera or workspace)
	end

	return fx.folder
end

---The screen layer for flashes and speed lines.
---@return ScreenGui
function CompLarper.fxScreen()
	local fx = CompLarper.fx
	if not (fx.screen and fx.screen.Parent) then
		fx.screen = newInstance("ScreenGui", {
			Name = "FxScreen",
			IgnoreGuiInset = true,
			ResetOnSpawn = false,
			DisplayOrder = -5,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		})
		fx.screen.Parent = (gethui and gethui()) or coreGuiService
	end

	return fx.screen
end

---Ground height under a position, ignoring characters and effects.
---@param position Vector3
---@param extra Instance?
---@return number
function CompLarper.fxGround(position, extra)
	local character = getMe()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { CompLarper.vfxFolder(), character, extra }
	local hit = workspace:Raycast(position, Vector3.new(0, -30, 0), params)
	return hit and hit.Position.Y + 0.06 or position.Y - 3
end

---Fade the whole screen with a colour for a moment.
---@param color Color3
---@param strength number
function CompLarper.fxPulse(color, strength)
	local frame = newInstance("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = color,
		BackgroundTransparency = 1 - strength,
		BorderSizePixel = 0,
	}, CompLarper.fxScreen())
	tweenService:Create(frame, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 }):Play()
	task.delay(0.22, frame.Destroy, frame)
end

---A word or symbol that floats up from a point.
---@param position Vector3
---@param text string
---@param color Color3
---@param size number
---@param rise number
---@param life number
function CompLarper.fxPopup(position, text, color, size, rise, life)
	local part = newInstance("Part", {
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Transparency = 1,
		Size = Vector3.one * 0.2,
		CFrame = CFrame.new(position),
	}, CompLarper.vfxFolder())
	local board = newInstance("BillboardGui", { Adornee = part, AlwaysOnTop = true, Size = UDim2.fromOffset(90, 50), LightInfluence = 0 }, part)
	local label = newInstance("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = color,
		TextStrokeTransparency = 0.3,
		Font = Enum.Font.GothamBlack,
		TextSize = size,
	}, board)

	local info = TweenInfo.new(life, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	tweenService:Create(part, info, { CFrame = CFrame.new(position + Vector3.new(0, rise, 0)) }):Play()
	tweenService:Create(label, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	task.delay(life + 0.05, part.Destroy, part)
end

---Cracks that spread over the ground and fade.
---@param position Vector3
---@param character Instance?
function CompLarper.fxCracks(position, character)
	local height = CompLarper.fxGround(position, character)
	local color = CompLarper.fpsColor()
	local fade = TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	for index = 1, 7 do
		local angle = index * (math.pi * 2 / 7) + math.random() * 0.5
		local length = 4 + math.random() * 5
		local cframe = CFrame.new(position.X, height, position.Z) * CFrame.Angles(0, angle, 0) * CFrame.new(0, 0, -length / 2)
		local dark = CompLarper.fpsPart(Vector3.new(0.35, 0.05, length), cframe, Color3.fromRGB(20, 20, 20), Enum.PartType.Block)
		dark.Material = Enum.Material.SmoothPlastic
		dark.Transparency = 0.05
		local glow = CompLarper.fpsPart(Vector3.new(0.12, 0.06, length), cframe * CFrame.new(0, 0.01, 0), color, Enum.PartType.Block)
		task.delay(0.2, function()
			if dark.Parent then
				tweenService:Create(dark, fade, { Transparency = 1 }):Play()
				tweenService:Create(glow, fade, { Transparency = 1 }):Play()
			end
		end)
		task.delay(1, dark.Destroy, dark)
		task.delay(1, glow.Destroy, glow)
	end
end

---Effects for a hit you landed on someone.
---@param position Vector3
---@param character Instance?
function CompLarper.fxHit(position, character)
	local fx = CompLarper.fx
	local now = os.clock()
	fx.combo = (now - fx.comboAt < 1.6) and fx.combo + 1 or 1
	fx.comboAt = now

	if Settings.fxFlash then
		CompLarper.fxPulse(Color3.new(1, 1, 1), 0.16)
	end

	if Settings.fxCombo then
		CompLarper.fxPopup(position + Vector3.new(0, 4, 0), fx.combo > 1 and ("x" .. fx.combo) or "HIT", CompLarper.fpsColor(), math.min(20 + fx.combo * 2, 40), 3, 0.7)
	end

	if Settings.fxCracks then
		CompLarper.fxCracks(position, character)
	end
end

---Ghost copies of your character that fade where you were.
function CompLarper.fxAfterimage()
	local character = getMe()
	if not character then
		return
	end

	local color = CompLarper.fpsColor()
	local fade = TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local made = 0
	for _, part in ipairs(character:GetDescendants()) do
		if made >= 18 then
			break
		end

		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" and part.Transparency < 0.9 then
			made += 1
			local shape = part:IsA("Part") and part.Shape or Enum.PartType.Block
			local ghost = CompLarper.fpsPart(part.Size, part.CFrame, color, shape)
			ghost.Transparency = 0.55
			tweenService:Create(ghost, fade, { Transparency = 1 }):Play()
			task.delay(0.45, ghost.Destroy, ghost)
		end
	end
end

---Effects for your own dash.
function CompLarper.fxDash()
	local _, root, humanoid = getMe()
	if not root then
		return
	end

	if Settings.fxDashPop then
		local feet = Vector3.new(root.Position.X, CompLarper.fxGround(root.Position), root.Position.Z)
		CompLarper.fpsShockwave(feet, 0.55)
		CompLarper.fpsCore(feet + Vector3.new(0, 1, 0), 0.5)
	end

	if Settings.fxAfterimage then
		for index = 0, 3 do
			task.delay(index * 0.06, CompLarper.fxAfterimage)
		end
	end
end

---A ring of dust when you land from a fall.
---@param position Vector3
function CompLarper.fxDust(position)
	local height = CompLarper.fxGround(position)
	local fade = TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	for index = 1, 10 do
		local angle = index * (math.pi * 2 / 10)
		local start = Vector3.new(position.X, height + 0.3, position.Z)
		local puff = CompLarper.fpsPart(Vector3.one * 0.6, CFrame.new(start), Color3.fromRGB(215, 215, 215), Enum.PartType.Ball)
		puff.Material = Enum.Material.SmoothPlastic
		puff.Transparency = 0.35
		tweenService:Create(puff, fade, {
			CFrame = CFrame.new(start + Vector3.new(math.cos(angle) * 6, 0.8, math.sin(angle) * 6)),
			Size = Vector3.one * 2,
			Transparency = 1,
		}):Play()
		task.delay(0.55, puff.Destroy, puff)
	end
end

---A shield bubble when you start blocking, bigger when it is a timed block.
---@param root BasePart
---@param perfect boolean
function CompLarper.fxBlock(root, perfect)
	local color = perfect and Color3.new(1, 1, 1) or CompLarper.fpsColor()
	local bubble = CompLarper.fpsPart(Vector3.one * 6, root.CFrame, color, Enum.PartType.Ball)
	bubble.Transparency = perfect and 0.45 or 0.7
	tweenService:Create(bubble, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.one * (perfect and 13 or 9),
		Transparency = 1,
	}):Play()
	task.delay(0.4, bubble.Destroy, bubble)

	if perfect then
		CompLarper.fxPulse(Color3.new(1, 1, 1), 0.12)
		CompLarper.fpsShards(root.Position, 1.2)
		CompLarper.fpsCore(root.Position, 1.2)
	end
end

---Pulse a coloured outline on someone who is attacking.
---@param character Model
---@param color Color3
---@param duration number
function CompLarper.fxOutline(character, color, duration)
	local fx = CompLarper.fx
	local old = fx.outlines[character]
	if old then
		old:Destroy()
	end

	local outline = newInstance("Highlight", {
		Adornee = character,
		FillTransparency = 1,
		OutlineColor = color,
		OutlineTransparency = 0,
		DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
	}, CompLarper.vfxFolder())
	fx.outlines[character] = outline
	tweenService:Create(outline, TweenInfo.new(0.16, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { OutlineTransparency = 0.75 }):Play()
	task.delay(duration, function()
		if fx.outlines[character] == outline then
			fx.outlines[character] = nil
		end
		outline:Destroy()
	end)
end

---Rings that close in on your feet when a big move is coming.
function CompLarper.fxWarnRing()
	local _, root = getMe()
	if not root then
		return
	end

	local height = CompLarper.fxGround(root.Position)
	for index = 0, 1 do
		task.delay(index * 0.22, function()
			local ring = CompLarper.fpsPart(Vector3.new(0.2, 16, 16), CFrame.new(root.Position.X, height, root.Position.Z) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(255, 70, 70), Enum.PartType.Cylinder)
			ring.Transparency = 0.2
			tweenService:Create(ring, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = Vector3.new(0.2, 5, 5), Transparency = 0.8 }):Play()
			task.delay(0.34, ring.Destroy, ring)
		end)
	end
end

---One edge streak for the speed lines.
function CompLarper.fxSpeedLine()
	local left = math.random() < 0.5
	local y = 0.08 + math.random() * 0.84
	local width = 0.08 + math.random() * 0.1
	local startX = left and 0.0 or 1 - width
	local line = newInstance("Frame", {
		Position = UDim2.fromScale(startX, y),
		Size = UDim2.new(width, 0, 0, 2),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
	}, CompLarper.fxScreen())
	tweenService:Create(line, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		Position = UDim2.fromScale(left and 0.3 or 0.7 - width, y),
		BackgroundTransparency = 1,
	}):Play()
	task.delay(0.25, line.Destroy, line)
end

---One tick of the emote effect around the character.
---@param root BasePart
---@param style string
function CompLarper.fxEmoteTick(root, style)
	local fx = CompLarper.fx
	local position = root.Position
	local feet = Vector3.new(position.X, position.Y - 2.5, position.Z)

	if style == "Rings" then
		local ring = CompLarper.fpsPart(Vector3.new(0.15, 3, 3), CFrame.new(feet) * CFrame.Angles(0, 0, math.rad(90)), CompLarper.fpsColor(), Enum.PartType.Cylinder)
		tweenService:Create(ring, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			CFrame = CFrame.new(feet + Vector3.new(0, 7, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Size = Vector3.new(0.15, 6, 6),
			Transparency = 1,
		}):Play()
		task.delay(1.05, ring.Destroy, ring)
	elseif style == "Hearts" or style == "Notes" then
		local symbols = style == "Hearts" and { "♥" } or { "♪", "♫" }
		local colors = style == "Hearts" and { Color3.fromRGB(255, 110, 170), Color3.fromRGB(255, 70, 110) } or { Color3.fromRGB(120, 220, 255), Color3.fromRGB(255, 220, 120) }
		local offset = Vector3.new((math.random() - 0.5) * 4, 1 + math.random(), (math.random() - 0.5) * 4)
		CompLarper.fxPopup(position + offset, symbols[math.random(1, #symbols)], colors[math.random(1, #colors)], 30, 5, 1.3)
	elseif style == "Fireflies" then
		local start = position + Vector3.new((math.random() - 0.5) * 8, math.random() * 3 - 1, (math.random() - 0.5) * 8)
		local fly = CompLarper.fpsPart(Vector3.one * 0.35, CFrame.new(start), Color3.fromRGB(200, 255, 120), Enum.PartType.Ball)
		tweenService:Create(fly, TweenInfo.new(2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
			CFrame = CFrame.new(start + Vector3.new((math.random() - 0.5) * 4, 2 + math.random() * 2, (math.random() - 0.5) * 4)),
			Transparency = 1,
		}):Play()
		task.delay(2.05, fly.Destroy, fly)
	else
		for _ = 1, 2 do
			local angle = math.random() * math.pi * 2
			local radius = 2.2 + math.random()
			local start = feet + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
			local spark = CompLarper.fpsPart(Vector3.one * 0.4, CFrame.new(start), math.random() < 0.5 and CompLarper.fpsColor() or Color3.new(1, 1, 1), Enum.PartType.Ball)
			tweenService:Create(spark, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				CFrame = CFrame.new(start + Vector3.new(-math.sin(angle) * 1.5, 6.5, math.cos(angle) * 1.5)),
				Size = Vector3.one * 0.05,
				Transparency = 1,
			}):Play()
			task.delay(0.95, spark.Destroy, spark)
		end
	end
end

---One drifting particle of the ambient weather.
---@param root BasePart
---@param kind string
function CompLarper.fxAmbientSpawn(root, kind)
	local fx = CompLarper.fx
	if fx.alive >= 30 then
		return
	end

	local center = root.Position
	local drift = Vector3.new((math.random() - 0.5) * 80, 0, (math.random() - 0.5) * 80)
	local part, goal, life
	if kind == "Embers" then
		local start = center + drift + Vector3.new(0, -4, 0)
		part = CompLarper.fpsPart(Vector3.one * 0.3, CFrame.new(start), Color3.fromRGB(255, 150 + math.random(0, 60), 60), Enum.PartType.Ball)
		goal = CFrame.new(start + Vector3.new((math.random() - 0.5) * 8, 22, (math.random() - 0.5) * 8))
		life = 3.5
	else
		local start = center + drift + Vector3.new(0, 24, 0)
		local snow = kind == "Snow"
		part = CompLarper.fpsPart(snow and Vector3.one * 0.35 or Vector3.new(0.5, 0.05, 0.35), CFrame.new(start) * CFrame.Angles(math.random() * 6, math.random() * 6, 0), snow and Color3.new(1, 1, 1) or Color3.fromRGB(255, 160, 205), snow and Enum.PartType.Ball or Enum.PartType.Block)
		goal = CFrame.new(start + Vector3.new((math.random() - 0.5) * 14, -28, (math.random() - 0.5) * 14)) * CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
		life = snow and 6 or 5
	end

	part.Transparency = 0.2
	fx.alive += 1
	tweenService:Create(part, TweenInfo.new(life, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { CFrame = goal, Transparency = 1 }):Play()
	task.delay(life + 0.05, function()
		fx.alive -= 1
		part:Destroy()
	end)
end

---Route a combat event to its effects. Never lets an effect error reach the combat code.
---@param name string
---@param first any
---@param second any
function CompLarper.fxEvent(name, first, second)
	pcall(function()
		if name == "dash" then
			CompLarper.fxDash()
		elseif name == "hurt" then
			local humanoid, character = first, second
			local _, myRoot = getMe()
			local root = character:FindFirstChild("HumanoidRootPart")
			if myRoot and root and os.clock() - (CompLarper.lastM1At or 0) < 0.6 and (root.Position - myRoot.Position).Magnitude <= 16 then
				CompLarper.fxHit(root.Position, character)
			end
		elseif name == "threat" then
			local ctx, entry = first, second
			if not (entry.threat and ctx.root) then
				return
			end

			if Settings.fxOutline and ctx.root.Parent then
				local color = ctx.kind == "UPPERCUT" and Color3.fromRGB(255, 60, 60) or Color3.fromRGB(255, 160, 60)
				CompLarper.fxOutline(ctx.root.Parent, color, math.clamp(entry.length or 0.7, 0.3, 1.2))
			end

			if Settings.fxWarnRing and (ctx.kind == "UPPERCUT" or ctx.kind == "BARRAGE") and ctx.distance <= 30 then
				CompLarper.fxWarnRing()
			end
		end
	end)
end

---Per frame: the effects that watch you instead of a combat event.
---@param delta number
function CompLarper.updateFx(delta)
	local fx = CompLarper.fx
	local character, root, humanoid = getMe()
	if not (character and root and humanoid) then
		fx.lastHealth = nil
		return
	end

	local now = os.clock()
	local any = Settings.fxFlash or Settings.fxBlock or Settings.fxDust or Settings.fxSpeedLines or Settings.fxEmote or Settings.fxAmbient ~= "Off"
	if not any then
		fx.lastHealth = humanoid.Health
		return
	end

	-- Red flash when you take damage.
	if Settings.fxFlash and fx.lastHealth and humanoid.Health < fx.lastHealth - 1 then
		CompLarper.fxPulse(Color3.fromRGB(255, 50, 50), 0.22)
	end
	fx.lastHealth = humanoid.Health

	-- Shield bubble on a new block, bigger when an attack is close.
	if Settings.fxBlock and now - fx.checkAt >= 0.05 then
		fx.checkAt = now
		local blocking = isBlocking(character)
		if blocking and not fx.blocking and now - fx.blockAt > 0.2 then
			fx.blockAt = now
			local perfect = false
			for _, entry in pairs(moves) do
				if entry.root and entry.root.Parent and (entry.root.Position - root.Position).Magnitude < 14 then
					perfect = true
					break
				end
			end
			CompLarper.fxBlock(root, perfect)
		end
		fx.blocking = blocking
	end

	-- Dust on a hard landing.
	local air = humanoid.FloorMaterial == Enum.Material.Air
	if air then
		fx.fallSpeed = math.min(fx.fallSpeed, root.AssemblyLinearVelocity.Y)
	else
		if fx.wasAir and fx.fallSpeed < -22 and Settings.fxDust then
			CompLarper.fxDust(root.Position)
		end
		fx.fallSpeed = 0
	end
	fx.wasAir = air

	-- Streaks at the screen edge while you move fast.
	if Settings.fxSpeedLines and now - fx.lineAt >= 0.03 and (root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude > 45 then
		fx.lineAt = now
		CompLarper.fxSpeedLine()
	end

	-- Emotes: the game marks them with a DoingEmote child.
	local emoting = Settings.fxEmote and character:FindFirstChild("DoingEmote") ~= nil
	if emoting and not fx.emoting then
		fx.emoteStartedAt = now
		fx.emoteStyle = Settings.fxEmoteStyle
		if fx.emoteStyle == "Random" then
			fx.emoteStyle = ({ "Sparkles", "Rings", "Hearts", "Notes", "Fireflies" })[math.random(1, 5)]
		end

		local feet = Vector3.new(root.Position.X, root.Position.Y - 2.5, root.Position.Z)
		CompLarper.fpsShockwave(feet, 0.7)
		CompLarper.fpsCore(feet + Vector3.new(0, 1, 0), 0.7)
	end
	fx.emoting = emoting

	if emoting and now - fx.emoteAt >= (fx.emoteStyle == "Rings" and 0.35 or 0.14) then
		fx.emoteAt = now
		CompLarper.fxEmoteTick(root, fx.emoteStyle)
	end

	-- Falling petals, rising embers or snow.
	local ambient = Settings.fxAmbient
	if ambient ~= "Off" and now - fx.petalAt >= 0.2 then
		fx.petalAt = now
		CompLarper.fxAmbientSpawn(root, ambient)
	end
end

---Remove every custom effect.
function CompLarper.fxStop()
	local fx = CompLarper.fx
	for _, own in ipairs({ fx.folder, fx.screen }) do
		pcall(own.Destroy, own)
	end
	fx.folder, fx.screen = nil, nil
	table.clear(fx.outlines)
end

---Per frame steps in the order they must run.
local STEPS = {
	"updateLag",
	"scanOwn",
	"scanEnemies",
	"updateThreats",
	"watchBackMotion",
	"watchFrontMotion",
	"updateDashes",
	"updateEvasive",
	"updateUppercutMacro",
	"updateWakeup",
	"updateBackground",
	"updateFps",
	"updateFx",
	"updateIsland",
	"updateBlockController",
	"resyncBlock",
	"updateCounterBait",
	"updateLockFrame",
	"updateHud",
	"updateAutosave",
	"updateInfo",
}
local stepErrors = {}

---Initialize the script.
function CompLarper.init()
	CompLarper.autoLoad()
	CompLarper.buildGui()
	CompLarper.loadPatterns()
	Bot.cleanBinds()
	Bot.cleanLearned()

	-- One failing step is logged once and must not stop the steps after it.
	connect(runService.Heartbeat, function(delta)
		for _, name in ipairs(STEPS) do
			local ok, err = pcall(CompLarper[name], delta)
			if not ok and not stepErrors[name] then
				stepErrors[name] = true
				log(string.format("step %s failed: %s", name, tostring(err)))
				warn(string.format("[CompLarper] %s failed: %s", name, tostring(err)))
			end
		end
	end)

	Bot.installHook()
	connect(userInputService.InputBegan, Bot.onKey)


	log("CompLarper loaded; input remote " .. (getRemote() and "found" or "missing"))
	notify(string.format("CompLarper loaded  •  %s opens the menu", Settings.keyMenu), "good")
end

---Tear everything down and restore touched state.
function CompLarper.detach()
	CompLarper.stopPattern()
	CompLarper.fpsStop()
	CompLarper.fxStop()
	-- Flush pending settings, but never before they were loaded.
	if UI.snapshot then
		UI.saveAccumulator = 3
		pcall(CompLarper.updateAutosave, 0)
	end

	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)

	for track in pairs(dashes) do
		untrackDash(track, true)
	end

	for _, entry in pairs(moves) do
		if entry.holding then
			entry.holding = false
			releaseBlock()
		end
	end
	table.clear(moves)
	table.clear(infoRows)

	if blockDown then
		local remote = getRemote()
		if remote then
			remote:FireServer({ Goal = "KeyRelease", Key = BLOCK_KEY })
		end
		blockDown = false
	end

	-- The namecall hook stays installed; silence what it reads.
	shared.CompLarperRecord2 = nil
	shared.CompLarperFilter = nil

	stopLock()

	if gui then
		gui:Destroy()
		gui = nil
	end
end

---@param error string
local function onInitializeError(error)
	warn("CompLarper failed to initialize.")
	warn(error)
	warn(debug.traceback())
	CompLarper.detach()
end

-- Retire older builds of this script if they are still loaded.
for _, oldName in ipairs({ "Ren", "Clau" .. "dius" }) do
	local legacy = rawget(shared, oldName)
	if legacy and type(legacy) == "table" and legacy.detach then
		pcall(legacy.detach)
		shared[oldName] = nil
	end
end

-- Shared-state singleton.
if shared.CompLarper then
	shared.CompLarper.detach()
end
shared.CompLarper = CompLarper

xpcall(CompLarper.init, onInitializeError)

