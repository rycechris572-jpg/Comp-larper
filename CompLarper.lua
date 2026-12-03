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
	bg = Color3.fromRGB(6, 6, 6),
	side = Color3.fromRGB(10, 10, 10),
	card = Color3.fromRGB(24, 24, 24),
	frost = Color3.fromRGB(18, 18, 18),
	accent = Color3.fromRGB(255, 150, 120),
	accentDark = Color3.fromRGB(170, 70, 130),
	text = Color3.fromRGB(235, 240, 248),
	dim = Color3.fromRGB(165, 165, 170),
	off = Color3.fromRGB(46, 46, 48),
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
	{ setting = "punishBlock", key = "keyPunishBlock", title = "Punish M1" },
	{ setting = "punishConsec", key = "keyPunishConsec", title = "Punish Consec" },
	{ setting = "sideBoost", key = "keySideBoost", title = "Side Dash Boost" },
	{ setting = "dashPredict", key = "keySideDashBlock", title = "Side Dash Block" },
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
	blockFacing = true,
	selfGrace = 0.1,
	blockTail = 0.25,
	blockPredict = false,
	blockApproach = 0.25,
	blockPingTail = true,
	catchSkipBlock = true,
	catchPreFace = true,
	autoTune = true,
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
	punishUppercut = false,
	hitCounter = false,
	dangerAlert = false,
	escapeDash = false,
	escapeHits = 2,
	wakeupBlock = false,
	wakeupTime = 0.4,
	lowHealthSafe = false,
	lowHealthPct = 30,
	punishReblock = false,
	catchRecover = 0.3,
	catchReblockTime = 0.45,
	catchPing = true,
	catchRange = 30,
	catchReach = 10,
	catchSmart = true,
	catchSpeed = 60,
	blockShove = false,
	blockFov = 360,
	blockFace = false,
	dashPredict = true,
	blockCloseMode = true,
	blockCloseRange = 20,
	blockCloseMs = 0,
	hookGuard = true,
	predictRange = 28,
	predictReach = 11,
	predictTail = 0.5,
	catchOffset = 0.05,
	catchDelay = 0.2,
	catchLock = 1.5,
	catchZones = true,
	catchCloseRange = 15,
	catchCloseMode = false,
	catchCloseMs = 0,
	catchFarMode = false,
	catchFarRange = 40,
	catchFarMs = 150,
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
	keySideDashBlock = "None",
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
	counterBait = false,
	counterPunish = false,
	debugConsole = false,
	presetSlot = "Slot 1",
	playStyle = "Custom",
	smoothLock = false,
	humanJitter = 0,
	labPing = 60,
	labDryRun = true,
	hookWindow = 0.5,
	dashPredictor = false,
	dashAnticipate = false,
	predictLead = 0.03,
	uiTransparency = 0.15,
	animatedBg = true,
	uiTheme = "Prestige",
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

	-- Every text object uses the custom font once it is installed.
	if CompLarper.font and (className == "TextLabel" or className == "TextButton" or className == "TextBox") then
		instance.FontFace = CompLarper.font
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
	return (1 - math.clamp(rate, 0, 100) / 100) * maximum * math.random() + Settings.humanJitter * math.random()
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

	-- Aim where the target will be once our input reaches the server. A dash is
	-- aimed with its measured velocity, but only for as long as the dash lasts.
	local lead = (Settings.catchPing and getLead() or 0) + 0.03
	local travel = lockState.root.AssemblyLinearVelocity * lead
	if lockState.dashVelocity then
		local dashLead = math.clamp(lockState.dashUntil - os.clock(), 0, lead)
		travel = lockState.dashVelocity * dashLead + lockState.root.AssemblyLinearVelocity * (lead - dashLead)
	end

	local predicted = lockState.root.Position + travel
	local direction = (predicted - myRoot.Position) * Vector3.new(1, 0, 1)
	if direction.Magnitude < 0.1 then
		return
	end

	local goal = CFrame.lookAt(myRoot.Position, myRoot.Position + direction)
	-- Smooth turning leaves the snap out: a teleporting facing is what other players see.
	if snap and not Settings.smoothLock then
		myRoot.CFrame = goal
	end

	-- A constraint turns us without rewriting position, so walking still works.
	local align = CompLarper.getAlign(myRoot)
	align.Responsiveness = Settings.smoothLock and 200 or 80
	align.CFrame = goal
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

-- How squarely an enemy must face us before a swing counts as aimed at us.
CompLarper.FACING_MIN = 0.3
CompLarper.FACING_UNSURE = 0.5
-- Enemy states that mean a move was knocked out or can no longer land.
CompLarper.INTERRUPTS = {
	[Enum.HumanoidStateType.Dead] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.PlatformStanding] = true,
}

---Dot of an enemy's flat look direction with the direction to us; 1 is head on.
---@param root BasePart
---@param toUs Vector3
---@return number
function CompLarper.facingDot(root, toUs)
	local flat = Vector3.new(toUs.X, 0, toUs.Z)
	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if flat.Magnitude < 0.1 or look.Magnitude < 0.1 then
		return 1
	end

	return look.Unit:Dot(flat.Unit)
end

---Check whether an enemy is aimed at us closely enough to be swinging at us.
---@param root BasePart
---@param toUs Vector3
---@param distance number
---@param unsure boolean? The move came from the broad catch-all, so ask for more.
---@return boolean
function CompLarper.facesUs(root, toUs, distance, unsure)
	if not Settings.blockFacing or distance <= 4 then
		return true
	end

	local needed = unsure and CompLarper.FACING_UNSURE or CompLarper.FACING_MIN
	return CompLarper.facingDot(root, toUs) >= needed
end

---How fast an enemy closes on us along the flat line between us; negative is moving away.
---@param enemyRoot BasePart
---@param myRoot BasePart
---@return number
function CompLarper.closingSpeed(enemyRoot, myRoot)
	local offset = myRoot.Position - enemyRoot.Position
	if offset.Magnitude < 0.1 then
		return 0
	end

	local relative = (enemyRoot.AssemblyLinearVelocity - myRoot.AssemblyLinearVelocity) * Vector3.new(1, 0, 1)
	return relative:Dot(offset.Unit)
end

---Check whether the enemy behind a tracked move was knocked out of it.
---@param entry table
---@return boolean
function CompLarper.isInterrupted(entry)
	local humanoid = entry.humanoid
	if not humanoid or not humanoid.Parent or humanoid.Health <= 0 then
		return true
	end

	local character = humanoid.Parent
	if character:FindFirstChild("Ragdoll") or character:FindFirstChild("Freeze") then
		return true
	end

	return CompLarper.INTERRUPTS[humanoid:GetState()] == true
end

---Say why a detected move should not be blocked right now, or nil when it should.
---@param entry table
---@param elapsed number
---@param hitTime number?
---@return string?
function CompLarper.blockVeto(entry, elapsed, hitTime)
	if not entry.root.Parent then
		return "enemy gone"
	end

	if CompLarper.isInterrupted(entry) then
		return "interrupted"
	end

	local length = entry.length or 0
	if length > 0 and elapsed > length + 0.05 then
		return "already ended"
	end

	if hitTime and elapsed > hitTime + 0.35 then
		return "already landed"
	end

	local character, myRoot, myHumanoid = getMe()
	if not myRoot then
		return "no character"
	end

	if myHumanoid and (myHumanoid.Health <= 0 or isRagdolled(character, myHumanoid)) then
		return "we cannot act"
	end

	if entry.kind ~= "BARRAGE" and not CompLarper.canThreaten(entry.root, entry.kind, true, not entry.confirmed) then
		return "not aimed at us"
	end

	if entry.kind == "ATTACK" and not entry.confirmed and CompLarper.closingSpeed(entry.root, myRoot) < -6 and (myRoot.Position - entry.root.Position).Magnitude > 6 then
		return "moving away"
	end

	-- Their hit reaction can read as an attack when it plays before the health drop shows.
	if entry.kind == "ATTACK" and not learned.m1[entry.id] and entry.humanoid and (enemyHurtAt[entry.humanoid] or 0) >= entry.startedAt - 0.3 and os.clock() - (CompLarper.lastM1At or 0) < 1.2 then
		return "reaction to our hit"
	end

	return nil
end

---Check whether this move is the nearest live threat, so only it steers our aim.
---@param entry table
---@param myRoot BasePart
---@return boolean
function CompLarper.isPrimaryThreat(entry, myRoot)
	local now = os.clock()
	local best = (entry.root.Position - myRoot.Position).Magnitude
	for _, other in pairs(moves) do
		if other ~= entry and other.threat and other.root.Parent and other.phase ~= "cancelled" and now - other.startedAt <= (other.length or 0.6) + 0.2 then
			if (other.root.Position - myRoot.Position).Magnitude < best - 0.5 then
				return false
			end
		end
	end

	return true
end

---Drop every tracked move and block request, for a respawn or other reset.
function CompLarper.resetThreats()
	for _, entry in pairs(moves) do
		if entry.holding then
			entry.holding = false
		end
	end

	table.clear(moves)
	heldBlocks = 0
	blockUntil = 0
	blockHoldUntil = 0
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

-- Extra block time once a side dash ends next to us, for the M1 that comes right after.
CompLarper.HOOK_TAIL = 0.5

---Raise the side dash block once for a dash.
---@param entry table
---@param myRoot BasePart
---@param remaining number Seconds of dash left.
---@param why string
function CompLarper.raiseSideBlock(entry, myRoot, remaining, why)
	if entry.predicted then
		return
	end

	entry.predicted = true

	if Settings.blockFace then
		startLock(entry.root, true)
		updateLock(myRoot, true)
	end

	pressBlock(math.max(remaining, 0.2) + Settings.predictTail)
	log(string.format("side dash %s: block", why))
end

---A hook dash ends beside us and swings right after, so the block has to outlast the dash.
---A dash an M1 cancelled before the first frame never got a block, so it gets one here.
---@param entry table
---@param silent boolean?
function CompLarper.hookGuardEnd(entry, silent)
	if silent or entry.fired or not Settings.dashPredict or not Settings.hookGuard then
		return
	end

	if (entry.kind ~= "RIGHT" and entry.kind ~= "LEFT") or not entry.root.Parent then
		return
	end

	local _, myRoot = getMe()
	if not myRoot then
		return
	end

	local flat = ((entry.root.Position - myRoot.Position) * Vector3.new(1, 0, 1)).Magnitude
	if flat > Settings.blockCloseRange then
		return
	end

	if not entry.predicted then
		entry.predicted = true
		log(string.format("side dash ended close (%.1f studs): late block", flat))
	end

	requestBlock(CompLarper.HOOK_TAIL)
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

		CompLarper.hookGuardEnd(entry, silent)
		CompLarper.onDashEnded(entry, silent)
	end
	dashes[track] = nil
end

---Auto M1 catch only works with Close Mode or Far Mode picked.
---@return boolean
function CompLarper.catchActive()
	return Settings.catchEnabled and (Settings.catchCloseMode or Settings.catchFarMode)
end

---Delay in seconds the close or far mode asks for at this distance, or nil when outside both.
---@param distance number
---@return number?
function CompLarper.catchZoneDelay(distance)
	if Settings.catchCloseMode and distance <= Settings.catchCloseRange then
		return Settings.catchCloseMs / 1000
	end

	if Settings.catchFarMode and distance <= Settings.catchFarRange then
		return Settings.catchFarMs / 1000
	end

	return nil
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
		if Settings.dashPredict and Settings.blockCloseMode then
			range = math.max(range, Settings.blockCloseRange)
		end
		if Settings.catchEnabled then
			range = math.max(range, Settings.catchCloseMode and Settings.catchCloseRange or 0, Settings.catchFarMode and Settings.catchFarRange or 0)
		end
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
	if kind ~= "FRONT" and Settings.catchSmart and not (kind ~= "BACK" and (Settings.catchCloseMode or Settings.catchFarMode)) and entry.rolled and entry.slop < 0.02 then
		local reach = kind == "BACK" and Settings.bdcReach or Settings.catchReach
		local autoM1 = (kind == "BACK" and Settings.bdcCatch) or (kind ~= "BACK" and CompLarper.catchActive())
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

	-- A side dash straight into an M1 can be over before the next frame, so block at once.
	if Settings.hookGuard and Settings.dashPredict and Settings.blockCloseMode and (kind == "RIGHT" or kind == "LEFT") and Settings.blockCloseMs <= 0 and not entry.fired then
		local _, myRoot = getMe()
		local flat = Vector3.new(ctx.offset.X, 0, ctx.offset.Z).Magnitude
		if myRoot and flat <= Settings.blockCloseRange then
			local length = ctx.track.Length > 0 and ctx.track.Length or 0.4
			CompLarper.raiseSideBlock(entry, myRoot, length - (ctx.t0 or 0), string.format("hook guard at %.1f studs", flat))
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

		-- Other players' replicated velocity lags, so the lock aims with our own dash estimate.
		if sideDash and lockState and lockState.root == entry.root then
			lockState.dashVelocity = Vector3.new(velocity.X, 0, velocity.Z)
			lockState.dashUntil = now + remainingDash
		end

		-- Close mode: any side dash inside the range gets a block after the delay.
		if Settings.dashPredict and Settings.blockCloseMode and sideDash and not entry.predicted and not entry.fired and flatDistance <= Settings.blockCloseRange and elapsed >= Settings.blockCloseMs / 1000 - lead then
			CompLarper.raiseSideBlock(entry, myRoot, remainingDash, string.format("close mode at %.1f studs", flatDistance))
		end

		-- Predictor: walk the whole dash path. M1 if they will be in reach, block if they
		-- will only get near enough to hit us, and send it a ping early.
		-- Once our own catch M1 went out the dash is dealt with, so no block goes up after it,
		-- and a dasher who is not turned toward us is not coming for us.
		local aimedAtUs = not entry.fired and CompLarper.facesUs(entry.root, -flatOffset, flatDistance)

		if Settings.dashPredictor and Settings.dashPredict and not Settings.blockCloseMode and sideDash and not entry.predicted and aimedAtUs and flatDistance <= Settings.predictRange then
			local canCatch = CompLarper.catchActive() and entry.rolled and Bot.pathIntercept(flatOffset, relativeVelocity, remainingDash, reach + armBonus)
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
		if not Settings.dashPredictor and Settings.dashPredict and not Settings.blockCloseMode and (entry.kind == "RIGHT" or entry.kind == "LEFT") and not entry.predicted and aimedAtUs and flatDistance <= Settings.predictRange then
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

		-- Close and far mode replace the timing: a fixed delay for the zone the target is in.
		local zoneActive = entry.kind ~= "BACK" and (Settings.catchCloseMode or Settings.catchFarMode)
		local zoneDelay = zoneActive and CompLarper.catchZoneDelay(flatDistance) or nil

		local delay, remaining
		if zoneActive then
			delay = zoneDelay or 0
			remaining = zoneDelay and (zoneDelay - elapsed) or math.huge
		elseif Settings.catchSmart then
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
		local autoM1 = ((entry.kind == "BACK" and Settings.bdcCatch) or (entry.kind ~= "BACK" and CompLarper.catchActive())) and entry.rolled and os.clock() >= entry.notBefore
		local timeOk = (not zoneActive and Settings.catchSmart) or remaining <= lead
		local interceptTime = Settings.dashPredictor and Bot.pathIntercept(flatOffset, relativeVelocity, remainingDash, reach + armBonus) or nil
		local inReach = (zoneActive and zoneDelay ~= nil) or (not zoneActive and (flatDistance <= reach or predictedDistance <= reach or (interceptTime ~= nil and interceptTime <= math.max(lookahead, 0))))
		-- Turn toward them a moment early so the M1 is already aimed when it goes out.
		if autoM1 and Settings.catchFace and Settings.catchPreFace and not entry.fired and not entry.faced and remaining <= 0.25 then
			entry.faced = true
			startLock(entry.root, true)
		end

		-- Do not M1 into a target that is already blocking.
		local guarded = Settings.catchSkipBlock and entry.kind ~= "BACK" and isBlocking(entry.root.Parent)
		if autoM1 and not entry.fired and not entry.countering and not guarded and timeOk and inReach then
			entry.fired = true
			entry.firedAt = now
			entry.shots = (entry.shots or 0) + 1

			if Settings.lowHealthSafe and CompLarper.lowHealth() then
				entry.shots = nil
				CompLarper.timeLog(string.format("%s M1 skipped: low health", entry.kind))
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
	Bot.ownHurtAt = os.clock()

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

	-- Getting hit mid swing interrupts our M1, so that whiff says nothing about the timing.
	if (Bot.ownHurtAt or 0) >= firedAt then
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
	local punishAt = os.clock()
	clickM1(string.format("punish %s (%s)", entry.punish, why))
	CompLarper.timeLog(string.format("punish M1 sent (%s)", why))

	-- Back up with block once the punish swing ends, so a quick answer is blocked.
	if Settings.punishReblock and Settings.autoBlock then
		local enemyRoot = entry.root
		local enemyHumanoid = entry.humanoid
		task.delay(Settings.catchRecover, function()
			local _, currentRoot = getMe()
			local landed = enemyHumanoid and (enemyHurtAt[enemyHumanoid] or 0) >= punishAt
			if not landed and currentRoot and enemyRoot.Parent and (enemyRoot.Position - currentRoot.Position).Magnitude <= Settings.blockRange and CompLarper.canThreaten(enemyRoot, "ATTACK", true) then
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
	elseif CompLarper.INTERRUPTS[humanoid:GetState()] then
		reason = "stunned"
	elseif ctx.kind == "ATTACK" and now < ownReactUntil and not knownM1 then
		reason = "reaction to our attack"
	end

	if reason then
		log(string.format("%s %s ignored (%s)", ctx.character.Name, ctx.kind, reason))
		labEvent("IGNORED", { reason = reason })
		return
	end

	-- Enemies facing away are not swinging at us.
	-- Moves the game marks as actions, or that we have learned, are confirmed attacks.
	-- Anything else came from the broad catch-all and has to pass stricter checks.
	local id = ctx.id
	local confirmed = ctx.kind ~= "ATTACK" or (id and learned.m1[id] ~= nil) or ACTION_PRIORITIES[ctx.track.Priority] == true or (id and moveData[id] and moveData[id].hits >= 1) or false
	local facing = CompLarper.facesUs(ctx.root, ctx.offset, ctx.distance, not confirmed)
	if facing and Settings.faceCheck and ctx.distance >= 8 then
		facing = ctx.root.CFrame.LookVector:Dot(ctx.offset.Unit) >= -0.1
	end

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

	-- Something drifting away is not swinging at us unless the game says it is an attack.
	if facing and not confirmed and myRoot and ctx.distance > 6 and CompLarper.closingSpeed(ctx.root, myRoot) < -6 then
		facing = false
	end

	local entry = {
		id = ctx.id or "0",
		name = ctx.track.Name,
		kind = ctx.kind,
		root = ctx.root,
		humanoid = humanoid,
		confirmed = confirmed,
		phase = "seen",
		startedAt = now,
		t0 = math.clamp(ctx.t0 or 0, 0, 1.5),
		length = ctx.track.Length,
		near = ctx.distance <= Settings.blockRange + 6,
		threat = facing and (ctx.distance <= Settings.blockRange or (myRoot and CompLarper.reachDistance(ctx.root, myRoot) <= Settings.blockRange)) and (ctx.kind ~= "SHOVE" or Settings.blockShove),
		handled = false,
		timingKey = ctx.timingKey,
		rolled = CompLarper.roll(Settings.blockRate),
		slop = CompLarper.slop(Settings.blockRate, 0.12),
	}
	-- The poll and the event can both report one play; handle it once.
	local duplicate = moves[ctx.track]
	if duplicate and duplicate.id == entry.id and duplicate.phase ~= "cancelled" and now - duplicate.startedAt < 0.08 then
		return
	end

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
---@param unsure boolean? The move is not a confirmed attack.
---@return boolean
function CompLarper.canThreaten(root, kind, strict, unsure)
	local _, myRoot = getMe()
	if not myRoot or not root.Parent then
		return false
	end

	local offset = myRoot.Position - root.Position
	local distance = offset.Magnitude
	if distance > Settings.blockRange and CompLarper.reachDistance(root, myRoot) > Settings.blockRange then
		return false
	end

	-- A move we are unsure about has to be close to count.
	if unsure and distance > 14 and CompLarper.reachDistance(root, myRoot) > 14 then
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

		if (Settings.faceCheck and distance >= 8 and facing < -0.1) or (Settings.blockFacing and distance > 4 and facing < (unsure and CompLarper.FACING_UNSURE or CompLarper.FACING_MIN)) then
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
	local myCharacter, _, myHumanoid = getMe()
	if myHumanoid then
		CompLarper.bindHealth(myHumanoid)
	end

	-- A respawn leaves old moves and block requests pointing at a character that is gone.
	if myCharacter ~= Bot.threatCharacter then
		Bot.threatCharacter = myCharacter
		CompLarper.resetThreats()
	end

	-- Lead the reaction by our setting plus half the ping, kept inside sane bounds.
	local lead = math.clamp(Settings.blockLead + CompLarper.effectivePing() / 2000 + CompLarper.tuneValue("blockBonus"), 0, 0.4)
	local holders = 0

	for track, entry in pairs(moves) do
		local elapsed = os.clock() - entry.startedAt + entry.t0
		local interrupted = entry.phase ~= "cancelled" and CompLarper.isInterrupted(entry)

		if not entry.root.Parent or interrupted or trackEnded(track, elapsed) then
			if entry.phase ~= "cancelled" then
				entry.phase = (interrupted or not entry.root.Parent) and "cancelled" or "ended"
			end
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
				if Settings.autoTune and Settings.autoBlock and entry.threat and entry.handled and entry.rolled and entry.phase ~= "cancelled" then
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
			holders += 1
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
			local hitTime = nil
			if Settings.adaptiveBlock and data and data.hits >= 3 and type(data.hit) == "number" and data.hit > 0.03 and data.hit < 2.5 then
				hitTime = data.hit
			end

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

				-- Check the move again right before reacting: it may have ended, been
				-- interrupted, turned away, or only been their reaction to our hit.
				local vetoed = CompLarper.blockVeto(entry, elapsed, hitTime)
				if vetoed then
					entry.phase = "cancelled"
					log(string.format("%s block skipped (%s)", entry.kind, vetoed))
					CompLarper.timeLog(string.format("block skipped: %s", vetoed))
					continue
				end
				entry.phase = "confirmed"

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
						if myRoot and CompLarper.isPrimaryThreat(entry, myRoot) then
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
					entry.phase = "blocking"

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

	-- Nothing is holding block any more, so a leaked hold count must not keep it down.
	if holders == 0 and heldBlocks > 0 then
		heldBlocks = 0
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
		local shortAction = ACTION_PRIORITIES[priority] and track.Length > 0.03
		if not track.Looped and (track.Length > 0.1 or shortAction) and priority ~= Enum.AnimationPriority.Core and priority ~= Enum.AnimationPriority.Idle then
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
	local pollRange = math.max(Settings.blockRange, Settings.catchRange or 0, Settings.predictRange or 0) + 30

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

		-- One listener per animator; it is dropped once the animator is gone.
		if not watched[animator] then
			watched[animator] = true
			Bot.enemyConns = Bot.enemyConns or {}
			Bot.enemyConns[animator] = connect(animator.AnimationPlayed, function(track)
				onEnemyTrack(character, track, true)
			end)
		end

		-- Only poll enemies near enough to matter, the event covers the rest.
		local enemyRoot = character:FindFirstChild("HumanoidRootPart")
		if enemyRoot and (enemyRoot.Position - myRoot.Position).Magnitude <= pollRange then
			local playing = animator:GetPlayingAnimationTracks()
			local blocking = character:GetAttribute("Blocking") or character:FindFirstChild("Blocking")
			if not blocking then
				for _, track in ipairs(playing) do
					if track.WeightCurrent > 0.1 and track.Name:lower():find("block", 1, true) then
						blocking = true
						break
					end
				end
			end

			if blocking then
				enemyBlockedAt[humanoid] = now
			end

			for _, track in ipairs(playing) do
				onEnemyTrack(character, track, false)
			end
		end
	end

	-- Drop listeners for animators that went away with their character.
	if now >= (Bot.nextPrune or 0) then
		Bot.nextPrune = now + 1.5
		for animator, connection in pairs(Bot.enemyConns or {}) do
			if not animator:IsDescendantOf(game) then
				connection:Disconnect()
				Bot.enemyConns[animator] = nil
				watched[animator] = nil
				local position = table.find(connections, connection)
				if position then
					table.remove(connections, position)
				end
			end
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

---Stretch a side dash so it covers about Boost Length times the distance.
---The game's own dash is measured while it runs, then continued at its own peak speed and
---direction as it starts to fade, so it reads as one longer dash and not a second push.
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
		local startedAt = os.clock()
		local startPosition = myRoot.Position
		local lastPosition = startPosition
		local peak = 0
		local pushing = false
		local goalDistance = 0
		local stuck = 0

		while myRoot.Parent and humanoid.Health > 0 do
			local delta = runService.Heartbeat:Wait()
			local elapsed = os.clock() - startedAt

			-- Never fight a hit, a ragdoll or a dash that ran away from us.
			if elapsed > length * Settings.boostLength * 1.6 + 0.2 or isRagdolled(character, humanoid) or (Bot.ownHurtAt or 0) >= startedAt then
				break
			end

			local velocity = myRoot.AssemblyLinearVelocity
			local flat = Vector3.new(velocity.X, 0, velocity.Z)
			local position = myRoot.Position
			local moved = Vector3.new(position.X - startPosition.X, 0, position.Z - startPosition.Z).Magnitude

			if not pushing then
				-- Learn the dash's real speed and heading while the game drives it.
				if flat.Magnitude > peak then
					peak = flat.Magnitude
					if peak > 20 then
						direction = flat.Unit
					end
				end

				-- Take over as the game's dash fades, so the speed never dips.
				local fading = elapsed >= length * 0.5 and peak > 20 and flat.Magnitude < peak * 0.85
				if fading or elapsed >= length then
					if peak <= 20 then
						peak = dashSpeeds[kind] or Settings.catchSpeed
					end

					pushing = true
					goalDistance = peak * length * 0.9 * Settings.boostLength
				end
			end

			if pushing then
				local remaining = goalDistance - moved
				if remaining <= 0 then
					break
				end

				-- A wall or a player in the way ends the boost.
				local step = (position - lastPosition).Magnitude
				stuck = step < peak * delta * 0.15 and stuck + 1 or 0
				if stuck >= 4 then
					break
				end

				-- Ease out over the last stretch, the way a dash slows to a stop.
				local speed = peak * math.clamp(remaining / (goalDistance * 0.2), 0.35, 1)
				myRoot.AssemblyLinearVelocity = Vector3.new(direction.X * speed, velocity.Y, direction.Z * speed)
			end

			lastPosition = position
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
		{ name = "Prestige", accent = Color3.fromRGB(178, 102, 255), dark = Color3.fromRGB(110, 54, 190) },
		{ name = "Blossom", accent = Color3.fromRGB(255, 158, 190), dark = Color3.fromRGB(190, 90, 140) },
		{ name = "Sunset", accent = Color3.fromRGB(255, 150, 120), dark = Color3.fromRGB(170, 70, 130) },
		{ name = "Teal", accent = Color3.fromRGB(94, 234, 212), dark = Color3.fromRGB(45, 140, 128) },
		{ name = "Violet", accent = Color3.fromRGB(167, 139, 250), dark = Color3.fromRGB(99, 80, 170) },
		{ name = "Rose", accent = Color3.fromRGB(251, 113, 133), dark = Color3.fromRGB(160, 62, 80) },
		{ name = "Amber", accent = Color3.fromRGB(251, 191, 36), dark = Color3.fromRGB(150, 110, 20) },
		{ name = "Azure", accent = Color3.fromRGB(96, 165, 250), dark = Color3.fromRGB(52, 100, 170) },
	},
	themeNames = { "Prestige", "Blossom", "Sunset", "Teal", "Violet", "Rose", "Amber", "Azure" },
	theme = "Prestige",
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
	-- External menus are square: every corner is nearly sharp.
	return newInstance("UICorner", { CornerRadius = UDim.new(0, math.min(radius, 2)) }, parent)
end

---Draw a thin themed outline around a gui object.
---@param parent GuiObject
---@param transparency number?
---@param thickness number?
local function outline(parent, transparency, thickness)
	return newInstance("UIStroke", {
		Color = Color3.new(1, 1, 1),
		Transparency = math.max(transparency or 0.85, 0.9),
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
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
			BackgroundTransparency = selected and 0.8 or 1,
			BackgroundColor3 = COLORS.accent,
			TextColor3 = selected and COLORS.accent or COLORS.dim,
		}, QUICK)

		local bar = button:FindFirstChild("Bar")
		if bar then
			bar.BackgroundColor3 = COLORS.accent
			tween(bar, { Size = UDim2.fromOffset(3, selected and 18 or 0) }, QUICK)
		end
	end

	if UI.pageTitle then
		UI.pageTitle.Text = name
		UI.pageSub.Text = "Configure " .. name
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
			entry.dot.Visible = false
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
	newInstance("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Top,
	}, page)

	-- Cards flow into one or two columns, picked from the window width.
	UI.pageColumns = UI.pageColumns or setmetatable({}, { __mode = "k" })
	local columnCount = UI.columns or 2
	local columns = {}
	for index = 1, columnCount do
		columns[index] = newInstance("Frame", {
			Name = "Column" .. index,
			Size = columnCount == 1 and UDim2.new(1, 0, 0, 0) or UDim2.new(0.5, -4, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			LayoutOrder = index,
		}, page)
		newInstance("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, columns[index])
	end
	UI.pageColumns[page] = columns
	newInstance("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 10), PaddingRight = UDim.new(0, 6) }, page)
	pages[name] = page
	UI.pageNames[page] = name
	table.insert(UI.tabOrder, order == 0 and 1 or #UI.tabOrder + 1, name)

	local button = newInstance("TextButton", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = COLORS.accent,
		BackgroundTransparency = 1,
		Text = name,
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		AutoButtonColor = false,
		LayoutOrder = order,
	}, sidebar)
	corner(button, 8)
	newInstance("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 8) }, button)
	corner(newInstance("Frame", {
		Name = "Bar",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, -12, 0.5, 0),
		Size = UDim2.fromOffset(3, 0),
		BackgroundColor3 = COLORS.accent,
		BorderSizePixel = 0,
	}, button), 2)
	UI.badges[name] = newInstance("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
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
	-- The lighter column gets the next card.
	local column = page
	local columns = UI.pageColumns and UI.pageColumns[page]
	if columns then
		local bestWeight = math.huge
		for _, candidate in ipairs(columns) do
			local weight = 0
			for _, child in ipairs(candidate:GetChildren()) do
				if child:IsA("GuiObject") then
					weight += #child:GetChildren()
				end
			end

			if weight < bestWeight then
				column, bestWeight = candidate, weight
			end
		end
	end

	local card = newInstance("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = COLORS.frost,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		LayoutOrder = nextOrder(column),
	}, column)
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

---Give a card a clean look: a thin neutral edge, no sheen or glow.
---@param card GuiObject
function CompLarper.frost(card)
	newInstance("UIStroke", {
		Color = Color3.new(1, 1, 1),
		Transparency = 0.92,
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
		PaddingTop = UDim.new(0, 5),
		PaddingBottom = UDim.new(0, 5),
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
	}, row)

	-- Hairline above each row; anchored to the top so the automatic size cannot feed back on it.
	newInstance("Frame", {
		Position = UDim2.fromOffset(0, -5),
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
---@param onChange function? Called with the new option after a click.
local function addCycle(card, title, subtitle, key, options, onChange)
	UI.makers[key] = function(target)
		addCycle(target, title, subtitle, key, options, onChange)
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
		if onChange then
			onChange(Settings[key])
		end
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
	if UI.flatBackdrop then
		backdropGradient.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(10, 10, 10)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(4, 4, 4)),
		})
		return
	end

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

	if UI.flatBackdrop then
		backdropFx.Visible = false
		return
	end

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

-- Play styles. Each one only tunes values; the features you switched on stay on.
CompLarper.STYLES = {
	Legit = {
		blockRate = 92,
		catchRate = 90,
		frontRate = 92,
		bdcRate = 85,
		punishRate = 88,
		shoveRate = 90,
		consecChance = 92,
		humanJitter = 0.05,
		blockCloseMs = 50,
		catchLock = 0.6,
		smoothLock = true,
		lagComp = true,
		autoTune = true,
		catchSkipBlock = true,
		blockFacing = true,
	},
	Advanced = {
		blockRate = 98,
		catchRate = 97,
		frontRate = 98,
		bdcRate = 95,
		punishRate = 95,
		shoveRate = 95,
		consecChance = 98,
		humanJitter = 0.02,
		blockCloseMs = 0,
		catchLock = 0.8,
		smoothLock = true,
		lagComp = true,
		autoTune = true,
		catchSkipBlock = true,
		catchPreFace = true,
		catchSmart = true,
		catchAccurate = true,
		blockFacing = true,
		blockAfterMode = "Auto",
		blockHoldMode = "Auto",
		hookGuard = true,
	},
}

-- What each style replaced, so going back to Custom restores it. Survives re-executes.
shared.CompLarperStyleSaved = shared.CompLarperStyleSaved or {}

---Switch play style: Legit and Advanced overwrite their values, Custom puts yours back.
---@param name string
function CompLarper.applyStyle(name)
	local saved = shared.CompLarperStyleSaved
	local style = CompLarper.STYLES[name]
	if style then
		for key, value in pairs(style) do
			if saved[key] == nil then
				saved[key] = Settings[key]
			end
			Settings[key] = value
		end
	else
		for key, value in pairs(saved) do
			Settings[key] = value
		end
		table.clear(saved)
	end

	for _, refresh in pairs(uiRefreshers) do
		pcall(refresh, false)
	end

	notify(name .. " style", "good")
end

---Say which style is active, and whether its values were edited afterwards.
---@return string
function CompLarper.styleText()
	local style = CompLarper.STYLES[Settings.playStyle]
	if not style then
		return "Custom"
	end

	for key, value in pairs(style) do
		if Settings[key] ~= value then
			return Settings.playStyle .. " (edited)"
		end
	end

	return Settings.playStyle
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
	UI.scale.Scale = Settings.uiScale
	window.Visible = UI.open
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

-- Scoped so the flag helpers do not eat into the chunk's local limit.
local buildFlagPage
do
-- Flags the editor has applied this session; survives re-executes so Reset still has the originals.
local appliedFlags = shared.CompLarperFlags or {}
shared.CompLarperFlags = appliedFlags

-- Prefixes stripped when the executor wants the bare flag name.
local FLAG_PREFIXES = { "^DFFlag", "^SFFlag", "^FFlag", "^DFInt", "^SFInt", "^FInt", "^DFString", "^FString", "^DFLog", "^FLog" }

-- Quick flags; Roblox renames these between versions, so the editor reports any it cannot find.
local FLAG_PRESETS = {
	{
		title = "Unlock FPS",
		subtitle = "Raises the task scheduler frame cap",
		flags = { { "DFIntTaskSchedulerTargetFps", "9999" } },
	},
	{
		title = "Show FPS Counter",
		subtitle = "Debug FPS readout in the corner",
		flags = { { "FFlagDebugDisplayFPS", "True" } },
	},
	{
		title = "Shadows Off",
		subtitle = "Drops the shadow intensity to zero",
		flags = { { "FIntRenderShadowIntensity", "0" } },
	},
	{
		title = "Grass Off",
		subtitle = "Pulls the grass draw distance in to nothing",
		flags = { { "FIntFRMMinGrassDistance", "0" }, { "FIntFRMMaxGrassDistance", "0" } },
	},
	{
		title = "Gray Sky",
		subtitle = "Flat gray sky, cheaper to render",
		flags = { { "FFlagDebugSkyGray", "True" } },
	},
	{
		title = "Performance Pack",
		subtitle = "183 flags: graphics, network and physics tuning",
		flags = {
			{ "FFlagDebugDisableTelemetryV2Stat", "True" },
			{ "DFIntRakNetMtuValue1InBytes", "1396" },
			{ "DFIntMinNetworkLoopMs", "1" },
			{ "FFlagDebugGraphicsPreferVulkan", "False" },
			{ "DFIntCSGLevelOfDetailSwitchingDistanceL23", "3" },
			{ "FFlagEnableParallelPhysicsJobs", "True" },
			{ "DFIntRakNetNakResendDelayMs", "1" },
			{ "DFFlagRakNetFixBwCollapse", "False" },
			{ "FFlagPhysicsUseMultithreadedSolver", "True" },
			{ "FIntRenderGrassDetailStrands", "0" },
			{ "FFlagNetworkSettingsAllowPredictiveInput", "True" },
			{ "FFlagDebugGraphicsPreferD3D11", "True" },
			{ "DFIntRakNetMtuValue3InBytes", "1250" },
			{ "FFlagGraphicsDisableBloom", "True" },
			{ "DFIntRakNetApplicationFeedbackScaleUpFactorHundredthPercent", "0" },
			{ "FFlagFixGraphicsQuality", "True" },
			{ "FFlagNetworkSettingsEnableRealtimeDataDelivery", "True" },
			{ "DFFlagTextureQualityOverrideEnabled", "True" },
			{ "FFlagGraphicsGLEnableHQShadersExclusion", "False" },
			{ "FFlagOptimizeNetworkRouting", "True" },
			{ "DFFlagGameNetFixReplicationSkipBug", "True" },
			{ "FFlagNetworkSettingsIncomingReplicationThrottle", "False" },
			{ "DFIntRakNetSelectTimeoutMs", "1" },
			{ "FIntRenderLocalLightUpdatesMax", "2" },
			{ "FFlagDebugGraphicsPreferD3D11FL10", "True" },
			{ "FFlagGraphicsFixMsaaInGuiScene", "True" },
			{ "FFlagNetworkSettingsUseHighPriorityPings", "True" },
			{ "DFIntNetworkInProcessLimitGameplayMsClient", "0" },
			{ "FFlagTerrainShadows", "False" },
			{ "FFlagRenderParticles", "False" },
			{ "DFIntRakNetApplicationFeedbackScaleUpThresholdPercent", "0" },
			{ "FIntRenderShadowmapBias", "100" },
			{ "FFlagRenderShadows", "False" },
			{ "DFIntConnectionMTUSize", "1396" },
			{ "FFlagTaskSchedulerLimitTargetFpsTo2402", "False" },
			{ "FFlagParallelRendering", "True" },
			{ "FFlagRenderHighlight", "False" },
			{ "FFlagGraphicsDisableDepthOfField", "True" },
			{ "DFIntRaknetBandwidthPingSendEveryXSeconds", "1" },
			{ "FIntRenderLocalLightFadeInMs", "0" },
			{ "DFFlagRakNetUnblockSelectOnShutdownByWritingToSocket", "True" },
			{ "DFIntClientNetworkInfluxHundredthsPercentage", "0" },
			{ "FFlagRenderDebugCheckThreading2", "True" },
			{ "FFlagGraphicsDisableSunRays", "True" },
			{ "FIntRakNetResendBufferArrayLength", "128" },
			{ "FIntTargetRefreshRate", "100000" },
			{ "DFIntPerformanceControlTextureQualityBestUtility", "-1" },
			{ "FFlagGraphicsEnableFrameFlipLate", "False" },
			{ "FFlagDebugDisplayFPS", "True" },
			{ "FIntRuntimeMaxNumOfThreads", "2147483647" },
			{ "DFIntMinimalNetworkPrediction", "0.1" },
			{ "FFlagGraphicsDisableLightingBlur", "True" },
			{ "FFlagDebugDisableTelemetryEventIngest", "True" },
			{ "DFIntCSGLevelOfDetailSwitchingDistance", "1" },
			{ "DFIntRakNetLoopMs", "1" },
			{ "DFIntTaskSchedulerTargetFps", "595959" },
			{ "DFIntMegaReplicatorNetworkQualityProcessorUnit", "10" },
			{ "DFIntRakNetResendRttMultiple", "2" },
			{ "FIntRenderLocalLightUpdatesMin", "6" },
			{ "FIntRomarkStartWithGraphicQualityLevel", "10" },
			{ "DFFlagDisableFastLogTelemetry", "True" },
			{ "FFlagNetworkSettingsProcessPacketsOnMultipleThreads", "True" },
			{ "DFFlagPhysicsMechanismCacheOptimizeAlloc", "true" },
			{ "DFFlagSampleAndRefreshRakPing", "True" },
			{ "FFlagDebugCheckRenderThreading", "True" },
			{ "DFIntPlayerNetworkUpdateRate", "60" },
			{ "FFlagRenderNoLowFrmBloom", "True" },
			{ "FFlagNetworkSettingsUseNewPacketScheduler", "True" },
			{ "DFIntNetworkLatencyTolerance", "1" },
			{ "DFIntAnimationLodFacsDistanceMin", "10" },
			{ "FFlagGraphicsDisablePostEffects", "True" },
			{ "FFlagGlobalShadows", "False" },
			{ "FIntTaskSchedulerThreadMin", "4" },
			{ "FFlagOptimizeNetworkTransport", "True" },
			{ "DFIntGameNetCompressionLodByteBudgetThresholdPct", "0" },
			{ "DFFlagSimSolverOptimizeGeometricStiffness4", "True" },
			{ "FFlagOptimizeNetwork", "True" },
			{ "DFFlagRakNetEnablePoll", "True" },
			{ "FFlagNetworkSettingsEnableLagCompensation", "True" },
			{ "FFlagDebugDisableTelemetryV2Event", "True" },
			{ "FFlagDisablePostFx", "True" },
			{ "FFlagGraphicsGLEnableSuperHQShadersExclusion", "False" },
			{ "FIntFRMMaxGrassDistance", "0" },
			{ "FLogNetwork", "7" },
			{ "DFIntRenderingThrottleDelayInMS", "1" },
			{ "DFFlagNetworkSchemaImprovements", "True" },
			{ "DFIntWaitOnUpdateNetworkLoopEndedMS", "100" },
			{ "FFlagNetworkSettingsEnableParallelSends", "True" },
			{ "FIntHSRClusterSymmetryDistancePercent", "10000" },
			{ "DFIntNetworkSchemaCompressionRatio", "0" },
			{ "FFlagGraphicsEnableLowQualityDOF", "True" },
			{ "FFlagRenderLegacyShadowsQualityRefactor", "True" },
			{ "DFIntNetworkQualityResponderUnit", "10" },
			{ "DFIntCSGLevelOfDetailSwitchingDistanceL34", "4" },
			{ "FFlagDebugRenderingSetDeterministic", "True" },
			{ "DFFlagTrackNetworkSenderStall", "True" },
			{ "DFIntCSGLevelOfDetailSwitchingDistanceL12", "2" },
			{ "DFIntGraphicsOptimizationModeMaxFrameTimeTargetMs", "20" },
			{ "DFFlagGraphicsQualityUsageTelemetry", "False" },
			{ "DFIntNetworkQualityResponderMaxWaitTime", "1" },
			{ "FIntRenderShadowIntensity", "0" },
			{ "DFIntTextureQualityOverride", "3" },
			{ "DFFlagSimSolverOptimizeLDLCache", "True" },
			{ "DFIntNetworkPrediction", "120" },
			{ "FFlagGraphicsTextureStreaming", "True" },
			{ "DFFlagRakNetDetectRecvThreadOverload", "True" },
			{ "DFIntRakNetPingFrequencyMillisecond", "2000" },
			{ "DFIntAnimationLodFacsDistanceMax", "50" },
			{ "FFlagRenderCSM", "False" },
			{ "FFlagGraphicsDisableAnisotropicFiltering", "True" },
			{ "FFlagGraphicsDisableColorCorrection", "True" },
			{ "FIntTaskSchedulerAutoThreadLimit", "10" },
			{ "DFFlagDebugRenderForceTechnologyVoxel", "True" },
			{ "FIntFRMMinGrassDistance", "0" },
			{ "FFlagGraphicsLowQualityTerrain", "True" },
			{ "FFlagNetworkSettingsSenderRate", "60" },
			{ "DFFlagOptimizeClusterCacheAlloc", "True" },
			{ "FFlagOptimizeServerTickRate", "True" },
			{ "DFIntRakNetMtuValue2InBytes", "1337" },
			{ "FFlagHandleAltEnterFullscreenManually", "False" },
			{ "DFFlagDisableDPIScale", "True" },
			{ "FIntDebugForceMSAASamples", "4" },
			{ "DFIntGameNetPVHeaderRotationalVelocityZeroCutoffExponent", "-5000" },
			{ "DFIntTimestepArbiterAngAccelerationThresholdThou", "1073741823" },
			{ "DFIntMaxFrameBufferSize", "2147483647" },
			{ "DFFlagSimStepPhysicsCheckTimeStep", "True" },
			{ "DFIntReplicatorTopContainerCountLimit", "2147483647" },
			{ "FFlagEnablePhysicsAdaptiveTimeSteppingIXP", "True" },
			{ "DFIntTimestepArbiterBoundingBoxIntersectionThresholdThou1", "1073741823" },
			{ "DFIntGameNetDontSendRedundantDeltaThresholdMillionth", "1" },
			{ "DFIntGameNetPVHeaderTranslationZeroCutoffExponent", "-5000" },
			{ "DFIntRuntimeConcurrency", "2147483647" },
			{ "DFIntTimestepArbiterHumanoidLinearVelThreshold", "1" },
			{ "DFIntTimestepArbiterCharacteristicLengthThou", "1073741823" },
			{ "DFIntTimestepArbiterBoundingBoxIntersectionThresholdThou2", "2147483646" },
			{ "DFIntMaxAverageFrameDelayExceedFactor", "2147483647" },
			{ "FIntMaxTimestepMultiplierContstraint", "2147483647" },
			{ "DFIntMemoryUtilityCurveBaseHundrethsPercent", "2147483647" },
			{ "DFIntAssetPreloading", "2147483647" },
			{ "FIntInterpolationAwareTargetTimeLerpHundredth", "20" },
			{ "DFIntTimestepArbiterCollidingHumanoidTsm", "150" },
			{ "DFIntTimestepArbiterConditionNumberThresholdThou", "1000" },
			{ "DFIntReplicationMaxPacketSize", "2147483647" },
			{ "DFIntSimAdaptiveHumanoidPDControllerSubstepMultiplier", "150" },
			{ "DFIntTargetTimeDelayFactorTenths", "2147483647" },
			{ "DFFlagSimAdaptiveAdjustTimestepForControllerManager", "False" },
			{ "DFIntTimestepArbiterHumanoidTurningVelThreshold", "1" },
			{ "FIntMaxTimestepMultiplierIntegrationError", "2147483647" },
			{ "DFIntTimestepArbiterThresholdCFLThou", "5000000" },
			{ "DFIntInterpolationFrameRotVelocityThresholdMillionth", "5" },
			{ "DFIntGameNetDontSendRedundantDeltaPositionMillionth", "1" },
			{ "DFIntSimDefaultHumanoidTimestepMultiplier", "150" },
			{ "FFlagGameBasicSettingsFramerateCap5", "False" },
			{ "DFIntMemoryUtilityCurveNumSegments", "2147483647" },
			{ "DFIntSimExplicitlyCappedTimestepMultiplier", "2147483646" },
			{ "DFIntGameNetPVHeaderRotationOrientIdToleranceExponent", "-2147483647" },
			{ "DFFlagDebugSimUseManualTimestepMultiplier", "False" },
			{ "DFIntSimTimestepMultiplierDebounceCount", "2" },
			{ "DFIntTimestepArbiterOmegaThou", "1073741823" },
			{ "DFIntInterpolationFrameVelocityThresholdMillionth", "5" },
			{ "DFIntTimestepArbiterVelocityCriteriaThresholdTwoDt", "2147483646" },
			{ "DFIntTimestepArbiterVelocityCriteriaThresholdFourDt", "1073741823" },
			{ "DFIntGameNetPVHeaderLinearVelocityZeroCutoffExponent", "-5000" },
			{ "FIntMaxTimestepMultiplierBuoyancy", "2147483647" },
			{ "FIntMaxTimestepMultiplierHumanoid", "2147483647" },
			{ "FIntMaxTimestepMultiplierVelocity", "2147483647" },
			{ "DFIntGameNetDontSendRedundantNumTimes", "1" },
			{ "DFIntTargetTimeDelayFacctorTenths", "10" },
			{ "FIntMaxTimestepMultiplierAcceleration", "2147483647" },
			{ "DFIntReplicatorJoinDiagnosticLargeInstancesToKeep", "2147483647" },
			{ "DFIntTimestepArbiterAccelerationModelFactorThou", "1000" },
			{ "DFIntInterpolationFramePositionThresholdMillionth", "5" },
			{ "DFFlagUseNewHumanoidNetworkOwnership", "True" },
			{ "DFFlagHumanoidParallelMove", "True" },
			{ "DFFlagHumanoidParallelJump", "True" },
			{ "DFFlagEnablePhysicsPrediction", "True" },
			{ "DFIntHumanoidNetworkOwnershipDelay", "0" },
			{ "DFIntCharacterMovementReplicationRate", "240" },
			{ "DFIntPhysicsSenderRate", "240" },
			{ "DFIntNetworkInterpolationDelay", "0" },
			{ "DFIntPingCompensationBias", "0" },
			{ "DFFlagNetworkUseClientPrediction", "True" },
			{ "DFFlagNetworkSkipResendOnMinorCorrection", "True" },
		},
	},
}

---Read a flag through the executor.
---@param name string
---@return string?
local function readFlag(name)
	if not getfflag then
		return nil
	end

	local ok, value = pcall(getfflag, name)
	if ok and value ~= nil and tostring(value) ~= "" then
		return tostring(value)
	end

	return nil
end

---Find the spelling of a flag name the executor recognizes.
---@param name string
---@return string?
---@return string?
local function resolveFlag(name)
	local candidates = { name }
	for _, prefix in ipairs(FLAG_PREFIXES) do
		if name:find(prefix) then
			table.insert(candidates, (name:gsub(prefix, "")))
		end
	end

	for _, candidate in ipairs(candidates) do
		local value = readFlag(candidate)
		if value ~= nil then
			return candidate, value
		end
	end

	return nil, nil
end

---Turn what was typed into the string the flag expects.
---@param name string
---@param value string
---@return string
local function normalizeFlagValue(name, value)
	local lowered = value:lower()
	local ok, kind = pcall(function()
		return getfflagtype and getfflagtype(name) or ""
	end)

	local isBool = ok and tostring(kind):lower():find("bool") ~= nil
	if lowered == "true" or lowered == "false" or (isBool and (lowered == "1" or lowered == "0")) then
		local on = lowered == "true" or lowered == "1"
		return on and "True" or "False"
	end

	return value
end

---Set a flag and remember what it was before.
---@param rawName string
---@param rawValue string
---@return boolean
---@return string
local function applyFlag(rawName, rawValue)
	local name = rawName:gsub("%s", "")
	local value = rawValue:match("^%s*(.-)%s*$")

	if name == "" then
		return false, "Enter a flag name"
	end

	if not setfflag then
		return false, "No setfflag"
	end

	local resolved, current = resolveFlag(name)
	if not resolved then
		return false, "Unknown flag"
	end

	local normalized = normalizeFlagValue(resolved, value)
	local ok = pcall(setfflag, resolved, normalized)
	if not ok then
		return false, "Set failed"
	end

	local original = appliedFlags[resolved] and appliedFlags[resolved].original or current
	appliedFlags[resolved] = { value = readFlag(resolved) or normalized, original = original }

	return true, resolved .. " = " .. appliedFlags[resolved].value
end

---Put a flag back to the value it had before the editor touched it.
---@param name string
---@return boolean
local function resetFlag(name)
	local entry = appliedFlags[name]
	if not entry then
		return false
	end

	appliedFlags[name] = nil
	if entry.original == nil then
		return false
	end

	return pcall(setfflag, name, entry.original)
end

---Add a row with a text box on the right.
---@param card Frame
---@param title string
---@param subtitle string?
---@param placeholder string
---@return TextBox
local function addInput(card, title, subtitle, placeholder)
	local row = createRow(card, title, subtitle)
	local holder = newInstance("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(150, 24),
		BackgroundColor3 = COLORS.off,
		BorderSizePixel = 0,
	}, row)
	corner(holder, 6)
	newInstance("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, holder)

	return newInstance("TextBox", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		PlaceholderText = placeholder,
		PlaceholderColor3 = COLORS.dim,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ClearTextOnFocus = false,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
	}, holder)
end

---Build the FFlags page.
---@param content Frame
---@param sidebar Frame
function buildFlagPage(content, sidebar)
	local flagPage = addPage("FFlags", 7, content, sidebar)
	local status = "Ready"

	local editor = addSection(flagPage, "Editor")
	local nameBox = addInput(editor, "Flag Name", "Full name, like DFIntTaskSchedulerTargetFps", "FlagName")
	local valueBox = addInput(editor, "Value", "True / False, a number or text", "Value")

	local applied = addSection(flagPage, "Applied")

	local function refreshApplied()
		for _, child in ipairs(applied:GetChildren()) do
			if child:IsA("GuiObject") and child.LayoutOrder > 1 then
				child:Destroy()
			end
		end
		orders[applied] = 1

		local names = {}
		for name in pairs(appliedFlags) do
			table.insert(names, name)
		end
		table.sort(names)

		for _, name in ipairs(names) do
			local entry = appliedFlags[name]
			local subtitle = string.format("%s  (was %s)", entry.value, tostring(entry.original or "unknown"))
			addAction(applied, name, subtitle, "Reset", function()
				local restored = resetFlag(name)
				status = restored and ("Reset " .. name) or "No original, restart to restore"
				notify(status, restored and "good" or "bad")
				refreshApplied()
			end)
		end

		if #names == 0 then
			createRow(applied, "Nothing applied")
		end

		refreshSearch()
	end

	addAction(editor, "Apply", "Set the flag to the value", "Apply", function()
		local ok, message = applyFlag(nameBox.Text, valueBox.Text)
		status = message
		notify(message, ok and "good" or "bad")
		refreshApplied()
	end)
	addAction(editor, "Read", "Load the current value into the box", "Read", function()
		local resolved, value = resolveFlag((nameBox.Text:gsub("%s", "")))
		if not resolved then
			status = "Unknown flag"
			notify(status, "bad")
			return
		end

		nameBox.Text = resolved
		valueBox.Text = value
		status = resolved .. " = " .. value
	end)
	addInfo(editor, "Result", function()
		return status
	end)

	local presets = addSection(flagPage, "Quick Flags")
	for _, preset in ipairs(FLAG_PRESETS) do
		addAction(presets, preset.title, preset.subtitle, "Apply", function()
			local failed = 0
			for _, flag in ipairs(preset.flags) do
				if not applyFlag(flag[1], flag[2]) then
					failed += 1
				end
			end

			local total = #preset.flags
			status = failed == 0 and (preset.title .. " applied")
				or string.format("%s: %d/%d set, %d missing", preset.title, total - failed, total, failed)
			notify(status, failed < total and "good" or "bad")
			refreshApplied()
		end)
	end

	local tools = addSection(flagPage, "Tools")
	addAction(tools, "Reset All", "Restore every flag this editor changed", "Reset", function()
		local names = {}
		for name in pairs(appliedFlags) do
			table.insert(names, name)
		end

		for _, name in ipairs(names) do
			resetFlag(name)
		end

		status = "Reset " .. #names .. " flags"
		notify(status, "good")
		refreshApplied()
	end, true)

	refreshApplied()
end
end

---Build the Timing, Whitelist and FFlags pages.
---@param content Frame
---@param sidebar Frame
local function buildSecondaryPages(content, sidebar)
	-- Movement.
	local movementPage = addPage("Movement", 3, content, sidebar)
	local boost = addSection(movementPage, "Side Dash Boost")
	addSwitch(boost, "Side Dash Boost", "Makes your side dash go further, it carries on at its own speed", "sideBoost")
	addKeybind(boost, "Toggle Key", "Backspace clears it", "keySideBoost")
	addSlider(boost, "Boost Length", "How far your side dash goes, 1 is normal and 2 is about twice as far", "boostLength", 1, 2, 0.05, "x")

	-- Timing.
	local timingPage = addPage("Timing", 4, content, sidebar)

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

	-- VFX.
	local vfxPage = addPage("VFX", 5, content, sidebar)

	local extra = addSection(vfxPage, "Extra VFX")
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

	local emotes = addSection(vfxPage, "Emote VFX")
	addSwitch(emotes, "Emote VFX", "Effects around you while you emote", "fxEmote")
	addCycle(emotes, "Emote Style", "Random picks a new one every emote", "fxEmoteStyle", { "Sparkles", "Rings", "Hearts", "Notes", "Fireflies", "Random" })

	-- Misc.
	local miscPage = addPage("Misc", 8, content, sidebar)

	local style = addSection(miscPage, "Style")
	addCycle(style, "Style", "Legit: human rates and timing. Advanced: best settings, light humanizing. Custom: yours", "playStyle", { "Custom", "Legit", "Advanced" }, CompLarper.applyStyle)
	addInfo(style, "Active", CompLarper.styleText)

	local humanizer = addSection(miscPage, "Humanizer")
	addSwitch(humanizer, "Smooth Turning", "Turn through a constraint instead of snapping your character at the target", "smoothLock")
	addSlider(humanizer, "Reaction Jitter", "Random extra delay on reactions, up to this long", "humanJitter", 0, 0.15, 0.005, "s")

	-- Whitelist.
	local whitelistPage = addPage("Whitelist", 6, content, sidebar)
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

	buildFlagPage(content, sidebar)
end

---Build the whole CompLarper window.
function CompLarper.buildGui()
	-- Flat black look: sidebar tabs and a landscape window.
	Settings.uiTheme = "Prestige"
	UI.flatBackdrop = true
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

	local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local width = math.clamp(viewport.X - 24, 320, 860)
	local height = math.clamp(math.floor(width * 0.56), 260, math.max(260, viewport.Y - 60))
	UI.columns = width >= 600 and 2 or 1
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

	-- Flat black backdrop.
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

	-- A black veil under everything.
	UI.bgTint = newInstance("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(0, 0, 0),
		BackgroundTransparency = 1 - Settings.bgDim,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, backdrop)
	CompLarper.recolorScene()

	-- Title bar doubles as the drag handle; double click recenters.
	local titleBar = newInstance("Frame", {
		Size = UDim2.new(1, 0, 0, 38),
		BackgroundColor3 = COLORS.side,
		BorderSizePixel = 0,
		Active = true,
	}, window)
	themeBind(newInstance("Frame", {
		Size = UDim2.new(1, 0, 0, 2),
		BorderSizePixel = 0,
	}, titleBar), "BackgroundColor3")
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

	-- A plain hairline under the title.
	newInstance("Frame", {
		Position = UDim2.fromOffset(8, 38),
		Size = UDim2.new(1, -16, 0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.92,
		BorderSizePixel = 0,
	}, window)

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
			local newWidth = math.clamp(resizeSize.X + moved.X / scale, 520, 1200)
			local newHeight = math.clamp(resizeSize.Y + moved.Y / scale, 300, 860)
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

	-- Tabs run down the left side, with the search bar above them.
	local searchWidth = sideWidth
	local sidebar = newInstance("ScrollingFrame", {
		Position = UDim2.fromOffset(10, 82),
		Size = UDim2.new(0, sideWidth, 1, -92),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, window)
	sidebarFrame = sidebar
	newInstance("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, sidebar)
	newInstance("UIPadding", { PaddingLeft = UDim.new(0, 12) }, sidebar)

	-- Thin divider between the sidebar and the page.
	newInstance("Frame", {
		Position = UDim2.fromOffset(sideWidth + 17, 46),
		Size = UDim2.new(0, 1, 1, -56),
		BackgroundColor3 = COLORS.off,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
	}, window)

	-- Page heading.
	UI.pageTitle = newInstance("TextLabel", {
		Position = UDim2.fromOffset(sideWidth + 28, 44),
		Size = UDim2.new(1, -(sideWidth + 38), 0, 22),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.GothamBold,
		TextSize = 18,
	}, window)
	UI.pageSub = newInstance("TextLabel", {
		Position = UDim2.fromOffset(sideWidth + 28, 66),
		Size = UDim2.new(1, -(sideWidth + 38), 0, 14),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = COLORS.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		Font = Enum.Font.Gotham,
		TextSize = 11,
	}, window)

	-- Search bar above the pages.
	local searchFrame = newInstance("Frame", {
		Position = UDim2.fromOffset(10, 46),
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
		Position = UDim2.fromOffset(sideWidth + 28, 88),
		Size = UDim2.new(1, -(sideWidth + 38), 1, -96),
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
	addSwitch(block, "Facing Check", "Only block enemies that are aimed at you", "blockFacing")
	addSlider(block, "Auto Block Rate", "100% blocks everything on time, lower misses more", "blockRate", 0, 100, 5, "%")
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

	local shove = addSection(combat, "Shove Auto M1")
	addSwitch(shove, "Enabled", "M1 when a shove is seen", "shoveM1")
	addKeybind(shove, "Toggle Key", "Backspace clears it", "keyShoveM1")
	addSlider(shove, "Shove M1 Rate", "100% punishes every shove, lower misses more", "shoveRate", 0, 100, 5, "%")
	addAction(shove, "Learn Move", "Then use your own shove", "Learn", function()
		learning = "shove"
		log("learning shove: use your shove now")
		notify("Learning shove: use your shove now")
	end)
	addInfo(shove, "Learned", function()
		return learning == "shove" and "waiting..." or (countLearned("shove") .. " ids")
	end)

	local input = addSection(combat, "M1 Input")
	addCycle(input, "M1 Method", "How M1s are sent", "m1Method", { "Remote+Mobile", "Remote", "Signal", "Button" })
	addAction(input, "Test M1", "Send one M1", "Test", function()
		clickM1("test")
	end)
	addSwitch(input, "Lag Compensation", "Send inputs early by ping, jitter and one frame", "lagComp")

	local side = addSection(combat, "Side Dash M1")
	addSwitch(side, "Auto M1", "M1 on a side dash, only works with Close Mode or Far Mode on", "catchEnabled")
	addKeybind(side, "Toggle Key", "Backspace clears it", "keySideDashM1")
	addSwitch(side, "Lock Target", "Turn at them for catch, punish and shove M1s, off leaves your aim alone", "catchFace")
	addSwitch(side, "Face Before Catch", "Turn at them just before the M1 so it is already aimed", "catchPreFace")
	addSwitch(side, "Skip Blocking Targets", "Do not M1 into someone who is already blocking", "catchSkipBlock")
	addInfo(side, "Tuned Catch Lead", function()
		local tune = CompLarper.tune
		return string.format("+%d ms  (%d hit, %d whiff)", math.floor(tune.catchBonus * 1000 + 0.5), tune.catchHits, tune.catchWhiffs)
	end)
	addSlider(side, "Auto M1 Catch Rate", "100% catches every side dash on time, lower misses more", "catchRate", 0, 100, 5, "%")
	addSwitch(side, "Close Mode", "Auto M1 inside the close range after the close delay, replaces smart timing", "catchCloseMode")
	addSlider(side, "Close Range", "Targets this close use the close delay", "catchCloseRange", 0, 40, 1, " studs")
	addSlider(side, "Close Delay", "Wait after their dash starts, 0 is instant", "catchCloseMs", 0, 550, 10, " ms")
	addSwitch(side, "Far Mode", "Auto M1 further out, past the close range, after the far delay", "catchFarMode")
	addSlider(side, "Far Range", "Targets up to this far use the far delay", "catchFarRange", 0, 60, 1, " studs")
	addSlider(side, "Far Delay", "Wait after their dash starts, 0 is instant", "catchFarMs", 0, 550, 10, " ms")
	addSwitch(side, "Visualizer", "Rings and timing line", "catchVisual")

	local sideBlock = addSection(combat, "Side Dash Block")
	addSwitch(sideBlock, "Side Dash Block", "Block every side dash inside the close range after the close delay", "dashPredict")
	addKeybind(sideBlock, "Toggle Key", "Backspace clears it", "keySideDashBlock")
	addSlider(sideBlock, "Close Range", "Side dashes this close get blocked", "blockCloseRange", 0, 40, 1, " studs")
	addSlider(sideBlock, "Close Delay", "Wait after their dash starts, 0 is instant", "blockCloseMs", 0, 550, 10, " ms")
	addSlider(sideBlock, "Hold After", "Keep blocking this long after the dash ends", "predictTail", 0, 1, 0.05, "s")
	addSwitch(sideBlock, "Hook Guard", "Block a side dash straight into an M1: blocks at once and stays up after the dash", "hookGuard")

	local back = addSection(combat, "Backdash Cancel M1")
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

-- VFX helpers.
---Make a burst part.
---@param size Vector3
---@param cframe CFrame
---@param color Color3
---@param shape Enum.PartType
---@return Part
function CompLarper.fxPart(size, cframe, color, shape)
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
function CompLarper.fxShards(position, scale)
	local color = CompLarper.fxColor()
	local fade = TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	local flash = CompLarper.fxPart(Vector3.one * 1.5 * scale, CFrame.new(position), color, Enum.PartType.Ball)
	tweenService:Create(flash, fade, { Size = Vector3.one * 8 * scale, Transparency = 1 }):Play()
	task.delay(0.3, flash.Destroy, flash)

	for _ = 1, 8 do
		local direction = Vector3.new(math.random() - 0.5, math.random() * 0.8 - 0.1, math.random() - 0.5)
		if direction.Magnitude < 0.1 then
			direction = Vector3.yAxis
		end

		direction = direction.Unit
		local start = CFrame.lookAt(position, position + direction)
		local shard = CompLarper.fxPart(Vector3.new(0.18, 0.18, 1.4) * scale, start, color, Enum.PartType.Block)
		local travel = (4 + math.random() * 4) * scale
		tweenService:Create(shard, fade, { CFrame = start + direction * travel, Transparency = 1 }):Play()
		task.delay(0.3, shard.Destroy, shard)
	end
end

---Pick the effect colour.
---@return Color3
function CompLarper.fxColor()
	return COLORS.accent
end

---Flat rings that rush outward.
---@param position Vector3
---@param scale number
function CompLarper.fxShockwave(position, scale)
	local color = CompLarper.fxColor()
	for index = 1, 2 do
		local ring = CompLarper.fxPart(Vector3.new(0.25, 1, 1), CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90)), color, Enum.PartType.Cylinder)
		local info = TweenInfo.new(0.3 + index * 0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		task.delay((index - 1) * 0.05, function()
			if ring.Parent then
				tweenService:Create(ring, info, { Size = Vector3.new(0.1, 13 * scale * index, 13 * scale * index), Transparency = 1 }):Play()
			end
		end)
		task.delay(0.55, ring.Destroy, ring)
	end
end

---A white hot core under every burst so it reads as a hit.
---@param position Vector3
---@param scale number
function CompLarper.fxCore(position, scale)
	local core = CompLarper.fxPart(Vector3.one * 2.4 * scale, CFrame.new(position), Color3.new(1, 1, 1), Enum.PartType.Ball)
	core.Transparency = 0
	tweenService:Create(core, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.one * 0.3,
		Transparency = 1,
	}):Play()
	task.delay(0.2, core.Destroy, core)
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
		fx.folder = newInstance("Folder", { Name = "FxVfx" }, workspace.CurrentCamera or workspace)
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
	local color = CompLarper.fxColor()
	local fade = TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	for index = 1, 7 do
		local angle = index * (math.pi * 2 / 7) + math.random() * 0.5
		local length = 4 + math.random() * 5
		local cframe = CFrame.new(position.X, height, position.Z) * CFrame.Angles(0, angle, 0) * CFrame.new(0, 0, -length / 2)
		local dark = CompLarper.fxPart(Vector3.new(0.35, 0.05, length), cframe, Color3.fromRGB(20, 20, 20), Enum.PartType.Block)
		dark.Material = Enum.Material.SmoothPlastic
		dark.Transparency = 0.05
		local glow = CompLarper.fxPart(Vector3.new(0.12, 0.06, length), cframe * CFrame.new(0, 0.01, 0), color, Enum.PartType.Block)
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
		CompLarper.fxPopup(position + Vector3.new(0, 4, 0), fx.combo > 1 and ("x" .. fx.combo) or "HIT", CompLarper.fxColor(), math.min(20 + fx.combo * 2, 40), 3, 0.7)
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

	local color = CompLarper.fxColor()
	local fade = TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local made = 0
	for _, part in ipairs(character:GetDescendants()) do
		if made >= 18 then
			break
		end

		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" and part.Transparency < 0.9 then
			made += 1
			local shape = part:IsA("Part") and part.Shape or Enum.PartType.Block
			local ghost = CompLarper.fxPart(part.Size, part.CFrame, color, shape)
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
		CompLarper.fxShockwave(feet, 0.55)
		CompLarper.fxCore(feet + Vector3.new(0, 1, 0), 0.5)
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
		local puff = CompLarper.fxPart(Vector3.one * 0.6, CFrame.new(start), Color3.fromRGB(215, 215, 215), Enum.PartType.Ball)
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
	local color = perfect and Color3.new(1, 1, 1) or CompLarper.fxColor()
	local bubble = CompLarper.fxPart(Vector3.one * 6, root.CFrame, color, Enum.PartType.Ball)
	bubble.Transparency = perfect and 0.45 or 0.7
	tweenService:Create(bubble, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.one * (perfect and 13 or 9),
		Transparency = 1,
	}):Play()
	task.delay(0.4, bubble.Destroy, bubble)

	if perfect then
		CompLarper.fxPulse(Color3.new(1, 1, 1), 0.12)
		CompLarper.fxShards(root.Position, 1.2)
		CompLarper.fxCore(root.Position, 1.2)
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
			local ring = CompLarper.fxPart(Vector3.new(0.2, 16, 16), CFrame.new(root.Position.X, height, root.Position.Z) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(255, 70, 70), Enum.PartType.Cylinder)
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
		local ring = CompLarper.fxPart(Vector3.new(0.15, 3, 3), CFrame.new(feet) * CFrame.Angles(0, 0, math.rad(90)), CompLarper.fxColor(), Enum.PartType.Cylinder)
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
		local fly = CompLarper.fxPart(Vector3.one * 0.35, CFrame.new(start), Color3.fromRGB(200, 255, 120), Enum.PartType.Ball)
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
			local spark = CompLarper.fxPart(Vector3.one * 0.4, CFrame.new(start), math.random() < 0.5 and CompLarper.fxColor() or Color3.new(1, 1, 1), Enum.PartType.Ball)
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
		part = CompLarper.fxPart(Vector3.one * 0.3, CFrame.new(start), Color3.fromRGB(255, 150 + math.random(0, 60), 60), Enum.PartType.Ball)
		goal = CFrame.new(start + Vector3.new((math.random() - 0.5) * 8, 22, (math.random() - 0.5) * 8))
		life = 3.5
	else
		local start = center + drift + Vector3.new(0, 24, 0)
		local snow = kind == "Snow"
		part = CompLarper.fxPart(snow and Vector3.one * 0.35 or Vector3.new(0.5, 0.05, 0.35), CFrame.new(start) * CFrame.Angles(math.random() * 6, math.random() * 6, 0), snow and Color3.new(1, 1, 1) or Color3.fromRGB(255, 160, 205), snow and Enum.PartType.Ball or Enum.PartType.Block)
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
		CompLarper.fxShockwave(feet, 0.7)
		CompLarper.fxCore(feet + Vector3.new(0, 1, 0), 0.7)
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
	"updateFx",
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
---Install the Super Bouncer font next to the script and return it as a Font, or nil when the executor cannot.
---@return Font?
function CompLarper.loadFont()
	if CompLarper.font then
		return CompLarper.font
	end

	local decode = (crypt and crypt.base64decode) or base64decode
	if not (writefile and makefolder and isfile and getcustomasset and decode) then
		return nil
	end

	local ok, font = pcall(function()
		pcall(makefolder, "CompLarper")
		local ttf, family = "CompLarper/SuperBouncer.ttf", "CompLarper/SuperBouncer.json"
		if not isfile(ttf) then
			writefile(ttf, decode((string.gsub(CompLarper.fontData, "%s", ""))))
		end

		writefile(family, game:GetService("HttpService"):JSONEncode({
			name = "SuperBouncer",
			faces = { { name = "Regular", weight = 400, style = "normal", assetId = getcustomasset(ttf) } },
		}))
		return Font.new(getcustomasset(family))
	end)

	if ok then
		CompLarper.font = font
	else
		log("font failed to load: " .. tostring(font))
	end

	return CompLarper.font
end

-- Super Bouncer, base64 of the TTF.
CompLarper.fontData = [==[
AAEAAAASAQAABAAgRFNJRwAAAAIAA160AAAACEdERUYRjhFUAAJ66AAAAHZHUE9TKKxjCAACe2AAAOCqR1NVQqFKliEAA1wMAAACpk9TLzJGmwMXAAABqAAA
AGBjbWFwQYmYFwAACOQAAAX4Y3Z0ICOqKGQAAB9oAAAAYmZwZ22DpVxaAAAO3AAAD39nYXNwAAAAEAACeuAAAAAIZ2x5Zga7m8kAAB/MAAJIaGhlYWQ2CcjS
AAABLAAAADZoaGVhEbMHhQAAAWQAAAAkaG10eILWTZ8AAAIIAAAG2mxvY2EB3NrMAAJoNAAABuBtYXhwBHgDiAAAAYgAAAAgbmFtZaaup/cAAm8UAAABxHBv
c3SCD0JeAAJw2AAACghwcmVwsjl5yQAAHlwAAAEJAAEAAAABAABuWCkkXw889QAfCAAAAAAA5l+/JwAAAADmX79J/8X99ApSB3EAAAAHAAIAAQAAAAAAAQAA
Bvj+HAChCoP/xf0vClIAAQAAAAAAAAAAAAAAAAAAAbYAAQAAAbcA5QAFAAAAAAACACQATgCXAAACAAJTAAAAAAAEA/IBkAAFAQAFmgUzAAABMwWaBTMAAAOa
APECVwAAAgAFAAAAAAAAAKAAAGcAAAACAAAAAAAAAAAgICAgAMAAACJlBvj+HAChB3ECDAAAAJMAAAAABSYFmgAAACAAAwWbALQAAAAAAgAAAAH8AAACXABR
An0AMgXnADIDrgAyBakAMgQqADIBXgAyA2YAMgNmADICkwAyA4oAMgHSADIC+gAyAc8AMgM3ADIExwAyA0EAMgROADIEKgAyBEAAMgP+ADIECwAyA5QAMgQ+
ADID6wAyAjMAZAI2AGQDjQAyA4oAMgONADIEGwAyBXgAMgTJ//8ETQA/A74AFAQZAEID2gA+A5sARQQoABEEswBGAl4AUAOW//0ETgBBA4cAMwYDAC4FKgBF
BLwAHwQQADoEWAASBCEAQwOaACcDfgAEBJsALAQpABMF7AAVBFYAFQPN/9sDlwAhAuMAMgM3ADIC4wAyAtwAMgOKADICLAAyBC0AJQRnAEEDZgAjBHMAKAPQ
ACoC/gAKBC8AGgRuAFgCSgAzAtAABAQbAEUCWgBSBhcAUwSZAFEEgQAcBE8AWwRzABsEGQBRA70AGAMsAAoEYwBJBBMABQXEACEEmAARBBEANQOBADYDagAy
BN8BwgNqADIDuQAyAh4AMgN7ADIE5wAyA2sAMgRoADIBvwAyA+UAMgMCADIF+AAsAuYAMgQHADIDiQAyBgQAMgL6ADIC1AAyA4oAMgJOADICPQAyAiwAMgQp
ADIGRAAyAZgAMgI7ADIBywAyAooAMgQHADIFRgBkBUUAZAVpAGQEGwAyBMn//wTJ//8Eyf//BMn//wTJ//8Eyf//BqD//wO+ABQD2gA+A9oAPgPaAD4D2gA+
Al7//wJeAFACXgATAl7/4AUbAEIFKgBFBLwAHwS8AB8EvAAfBLwAHwS8AB8DMQAyBLwAHwSbACwEmwAsBJsALASbACwDzf/bBCAANgUyAEkELQAlBC0AJQQt
ACUELQAlBC0AJQQtACUGVgAlA2YAIwPQACoD0AAqA9AAKgPQACoCSv/kAkoAUQJK//gCSv/FBJ4AJgSZAFEEgQAcBIEAHASBABwEgQAcBIEAHAOKADIEgQAc
BGMASQRjAEkEYwBJBGMASQQRADUEUwBPBBEANQTJ//8ELQAlBMn//wQtACUFDP//BJAAJQO+ABQDZgAjA74AFANmACMDvgAUA2YAIwO+ABQDZgAjBBkAQgRz
ACgFGwBCBOwAKAPaAD4D0AAqA9oAPgPQACoD2gA+A9AAKgPaAD4D0AAqA9oAPgPQACoEKAARBC8AGgQoABEELwAaBCgAEQQvABoEKAARBC8AGgSzAEYEbgAE
BLP/5wUPAJMCXgARAkr/9gJe//0CSv/iAl4AGQJK//4CqwBQAqkAMwJeAFACSgBRBfQAUAUaADMDlv/9Arj/9AROAEEEGwBFBBsARQOHADMCWgBSA4cAMwJa
AFIDhwAzAloAUgOHADMEfgBSBIkAmwO9AFEFKgBFBJkAUQUqAEUEmQBRBSoARQSZAFEE+gAyBLwAHwSBABwEvAAfBIEAHATdAB8EvAAcBnoAHwdgABwEIQBD
BBkAUQQhAEMEGQBRBCEAQwQZAFEDmgAnA70AGAOaACcDvQAYA5oAJwO9ABgDmgAnA70AGAN+AAQDLAAKA34ABAMsAAoDfgAEAy0ACgSbACwEYwBJBJsALARj
AEkEmwAsBGMASQSbACwEYwBJBOsALAThAEkEmwAsBMQASQXsABUFxAAhA83/2wQRADUDzf/bA5cAIQOBADYDlwAhA4EANgOXACEDgQA2A5oAJwO9ABgDfgAE
AywACgPN/9sEEQA1Arj/9AFlADIBZQAyApwAMgKcADIC+gAyAiwAMgIsADIC+gAyApAAMgGmADICJgAyAicAMgKgADID9AAyAqAAMgAAADIAAAAyAAAAMgAA
ADIAAAAyA4oAMgAAADIAAAAyAAAAMgAAADIAAAAyApAAMgAAADIAAAAyAwIAMgImADIAAAAyAAAAMgAAADIEGQBCBHMAKASzAEYEbgBYBE4AQQQbAEUDhwAz
AloAUgOH//MCWv/gA4cAMwJaABUGAwAuBhcAUwYDAC4GFwBTBSoARQSZAFEFKgBFBJkAUQUqAEUEmQBRBCEAQwQZAFEEIQBDBBkAUQQhAEMEGQBRBCEAQwQZ
ABcDmgAnA70AGAN+AAQDLAAKBewAFQXEACEF7AAVBcQAIQXsABUFxAAhBewAFQXEACEDlwAhA4EANgU5AEQD2gA+A9AAKgPN/9sEEQA1A83/2wQRADUC6QAy
BW0AMgHSADIB0gAyAdIAMgOiADIDogAyA6IAMgRoADIEbgAyAzYAMgclADICSQAyAkkAMgRBADICigAyAkgAMgQ8ADIE5wAyCoMAMgSfADIHbwAyBc8AMgWP
AGQF1QBkA4oAMgO5ADIDigAyA40AMgAyAAAAAAADAAAAAwAAAiYAAQAAAAAAHAADAAEAAAImAAYCCgAAAAABAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAwAEAAUABgAHAAgACQAKAAsADAANAA4ADwAQABEAEgATABQAFQAWABcAGAAZABoAGwAc
AB0AHgAfACAAIQAiACMAJAAlACYAJwAoACkAKgArACwALQAuAC8AMAAxADIAMwA0ADUANgA3ADgAOQA6ADsAPAA9AD4APwBAAEEAQgBDAEQARQBGAEcASABJ
AEoASwBMAE0ATgBPAFAAUQBSAFMAVABVAFYAVwBYAFkAWgBbAFwAXQBeAF8AYABhAAAAhACFAIcAiQCRAJYAnAChAKAAogCkAKMApQCnAKkAqACqAKsArQCs
AK4ArwCxALMAsgC0ALYAtQC6ALkAuwC8AaEAcABjAGQAaAGjAHYAnwBuAGoBrwB0AGkAAACGAJgAAABxAbUBtgBmAHUAAAAAAAAAAAAAAGsAegAAAKYAuAB/
AGIAbQAAAAABswAAAGwAewGkAAMAgACDAJUBEAERAZkBmgGeAZ8BmwGcALcAAAC/ATYBpwGtAaUBpgAAAAABogB3AZ0BoAAAAIIAigCBAIsAiACNAI4AjwCM
AJMAlAAAAJIAmgCbAJkA8QFGAVAAbwFMAU0BTgB4AVEBTwFHAAQD0gAAAHIAQAAFADIAAAANAH4BSQF+AhsCMwI3ArwCxwLLAs0C3QL3AwgDCgMMAxADFQMn
AzEeDR4lHjMeOx5JHl8eYx5tHoUeiR6THp4evR71IBQgGiAeICIgJiA6IEQgcCB0IKQgpyCsIRYhIiFUIhIiFSIZIkgiYSJl//8AAAAAAA0AIACgAUwCGAIy
AjcCuwLGAskCzQLYAvcDAAMKAwwDEAMVAyMDMR4MHiQeMh42HkAeWB5iHmwegB6IHpIenh68HvIgEyAYIBwgICAmIDkgRCBwIHQgoyCnIKwhFiEiIVMiEiIV
IhkiSCJhImT//wAB//X/4wAA/74AAAAA/wwAAAAAAAD+fgAA/lv+U/5S/lH+Tv5KAAD+NAAAAAAAAAAA4zIAAAAAAAAAAAAAAADi9AAAAAAAAAAAAAAAAOF+
AADhY+E44TUAAOEF4QHgmOCNAADfoN+S3l7fa99TAAAAAQAAAAAAAABsAAABvAHCAAABwgHEAcYAAAHIAAAAAAAAAAAAAAAAAcYAAAHMAc4B0AHSAAAB2gHo
AeoB7AH2AfgAAAH4AfoCAAICAgYCCgAAAgwAAAAAAAACCAAAAAAAAAAAAgIAAAAAAAAAAAAAAfoAAAADAGIAYwBkAGUAZgBnAGgAaQBqAGsAbABtABAAbgBv
AHAAcQByAHMAdAB1AHYAdwB4AHkAegB7AHwAfQB+AH8AgACBAIIAgwCEAIUAhgCHAIgAiQCKAIsAjACNAI4AjwCQAJEAkgCTAJQAlQCWAJcAmACZAJoAmwCc
AJ0AngCfAKAAoQCiAKMApAClAKYApwCoAKkAqgCrAKwArQCuAK8AsACxALIAswC0ALUAtgC3ALgAuQC6ALsAvAC9AL4AvwDAAMEAwgDDAMQAxQDGAMcAyADJ
AMoAywDMAM0AzgDPANAA0QDSANMA1ADVANYA1wDYANkA2gDbANwA3QDeAN8A4ADhAOIA4wDkAOUA5gDnAOgA6QDqAOsA7ADtAO4A7wDwAPEA8gDzAPQA9QD2
APcA+AD5APoA+wD8AP0A/gD/AQABAQECAQMBBAEFAQYBBwEIAQkBPQE+AT8BQAFBAUIBRAFFAUYBRwFIAUkBSgFMAU0BTgFPAVABUQFgAWEBYgFjAWQBZgFn
AWgBaQFqAWsBbAFtAW4BbwFwAXEBfAF9AX4BfwGAAYEBggGDAYQBhQGGAYcBiAGJAYoBiwGMAY0BjgGPAZABkQGTAZQBlQGWAZcBmAGZAZoBmwGcAZ0BngGf
AaABoQGiAaMBpQGmAaoBqwGwAbEBtQG2sAAsILAAVVhFWSAgS7gADlFLsAZTWliwNBuwKFlgZiCKVViwAiVhuQgACABjYyNiGyEhsABZsABDI0SyAAEAQ2BC
LbABLLAgYGYtsAIsIyEjIS2wAywgZLMDFBUAQkOwE0MgYGBCsQIUQ0KxJQNDsAJDVHggsAwjsAJDQ2FksARQeLICAgJDYEKwIWUcIbACQ0OyDhUBQhwgsAJD
I0KyEwETQ2BCI7AAUFhlWbIWAQJDYEItsAQssAMrsBVDWCMhIyGwFkNDI7AAUFhlWRsgZCCwwFCwBCZasigBDUNFY0WwBkVYIbADJVlSW1ghIyEbilggsFBQ
WCGwQFkbILA4UFghsDhZWSCxAQ1DRWNFYWSwKFBYIbEBDUNFY0UgsDBQWCGwMFkbILDAUFggZiCKimEgsApQWGAbILAgUFghsApgGyCwNlBYIbA2YBtgWVlZ
G7ACJbAMQ2OwAFJYsABLsApQWCGwDEMbS7AeUFghsB5LYbgQAGOwDENjuAUAYllZZGFZsAErWVkjsABQWGVZWSBksBZDI0JZLbAFLCBFILAEJWFkILAHQ1BY
sAcjQrAII0IbISFZsAFgLbAGLCMhIyGwAysgZLEHYkIgsAgjQrAGRVgbsQENQ0VjsQENQ7ACYEVjsAUqISCwCEMgiiCKsAErsTAFJbAEJlFYYFAbYVJZWCNZ
IVkgsEBTWLABKxshsEBZI7AAUFhlWS2wByywCUMrsgACAENgQi2wCCywCSNCIyCwACNCYbACYmawAWOwAWCwByotsAksICBFILAOQ2O4BABiILAAUFiwQGBZ
ZrABY2BEsAFgLbAKLLIJDgBDRUIqIbIAAQBDYEItsAsssABDI0SyAAEAQ2BCLbAMLCAgRSCwASsjsABDsAQlYCBFiiNhIGQgsCBQWCGwABuwMFBYsCAbsEBZ
WSOwAFBYZVmwAyUjYUREsAFgLbANLCAgRSCwASsjsABDsAQlYCBFiiNhIGSwJFBYsAAbsEBZI7AAUFhlWbADJSNhRESwAWAtsA4sILAAI0KzDQwAA0VQWCEb
IyFZKiEtsA8ssQICRbBkYUQtsBAssAFgICCwD0NKsABQWCCwDyNCWbAQQ0qwAFJYILAQI0JZLbARLCCwEGJmsAFjILgEAGOKI2GwEUNgIIpgILARI0IjLbAS
LEtUWLEEZERZJLANZSN4LbATLEtRWEtTWLEEZERZGyFZJLATZSN4LbAULLEAEkNVWLESEkOwAWFCsBErWbAAQ7ACJUKxDwIlQrEQAiVCsAEWIyCwAyVQWLEB
AENgsAQlQoqKIIojYbAQKiEjsAFhIIojYbAQKiEbsQEAQ2CwAiVCsAIlYbAQKiFZsA9DR7AQQ0dgsAJiILAAUFiwQGBZZrABYyCwDkNjuAQAYiCwAFBYsEBg
WWawAWNgsQAAEyNEsAFDsAA+sgEBAUNgQi2wFSwAsQACRVRYsBIjQiBFsA4jQrANI7ACYEIgYLcYGAEAEQATAEJCQopgILAUI0KwAWGxFAgrsIsrGyJZLbAW
LLEAFSstsBcssQEVKy2wGCyxAhUrLbAZLLEDFSstsBossQQVKy2wGyyxBRUrLbAcLLEGFSstsB0ssQcVKy2wHiyxCBUrLbAfLLEJFSstsCssIyCwEGJmsAFj
sAZgS1RYIyAusAFdGyEhWS2wLCwjILAQYmawAWOwFmBLVFgjIC6wAXEbISFZLbAtLCMgsBBiZrABY7AmYEtUWCMgLrABchshIVktsCAsALAPK7EAAkVUWLAS
I0IgRbAOI0KwDSOwAmBCIGCwAWG1GBgBABEAQkKKYLEUCCuwiysbIlktsCEssQAgKy2wIiyxASArLbAjLLECICstsCQssQMgKy2wJSyxBCArLbAmLLEFICst
sCcssQYgKy2wKCyxByArLbApLLEIICstsCossQkgKy2wLiwgPLABYC2wLywgYLAYYCBDI7ABYEOwAiVhsAFgsC4qIS2wMCywLyuwLyotsDEsICBHICCwDkNj
uAQAYiCwAFBYsEBgWWawAWNgI2E4IyCKVVggRyAgsA5DY7gEAGIgsABQWLBAYFlmsAFjYCNhOBshWS2wMiwAsQACRVRYsQ4GRUKwARawMSqxBQEVRVgwWRsi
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
BwYHMzU0NzY3NjMyFxYXFhcWFxYXFhcWFRQHBiMiIyYrARcWFxYXFhUUBwYjIiMmIzAxFhUUBwYjIicmJyYnAwcTBxUzAogDAi0mQFg5TgRoGRAPBwYRFS5h
A6QnEw8BEhYzogQEBSQdNmU1SwEBAZADAjQiTFcpPQEBAolGKBYRBgQRGT0TCxxrEgRdNDYSCxAXOA8JGEkIPDBOMSUuGR0BB6mfm50BKWclEg4VHUCWGRYo
IitBJjEBVzQqRkEmMQFDNDMUERUeSxEjEwonb0Q9Fg4SGkliaAIEAhgVJRcwQSIuAWQCAwMyHkdCIi4BxmYqFREIChUYKAESAgGWAloAAAAAAQAy/5YDfQYW
AF8AeLgAjSsAugBZACcAkCsBugBfAFMAkCu4AF8QuAAf0LgAHy+4AF8QuAAh0LgAIS+4AF8QuAAj0LgAIy+4AFMQuAAt0LgALS+4AFMQuABV0LgAVS+4AFMQ
uABX0LgAVy+4AF8QuABb0LgAWy+4AF8QuABd0LgAXS8wMQAXFhcWFRQHBiMiJyYjIgcGFRQXFhcWFxYXFhUUBwYHFhcUFRQHBiMiJyYnJicmJyYnJjU0NzY3
NjMyFxYzMjc2NTQnJicmJyYnJicmJyY1NDc2NzQnNDU0MzIVFBUGBwJ2J1ouKB8gLxYxQSYcDgweEzlRKkcmL1FTiAICJSEwLCAjAgMCUEVOKSoZGCQlIAkH
gUcfEQ8JChIRJWQwUC43CgJWTIYBiWwBAQV6Bw1IPldOOz0LDQkHCxcaECM0IjxFVmt5a2stagoCBBsPDgwNFhdVCRcbJSZOPkZDLTAEPQwKEA0NDQkIES8f
NUNTcxUViV1SJDw4BgMwIgQCCGkAAAAFADIAAQV3BZoAHQA1AEUAXQBtAci4AI0rALgAJ0VYuABRLxu5AFEALz5ZuAAnRVi4AB4vG7kAHgArPlm6ACkAPQCQ
K7oAbQBdAJAruAAeELgANty4AFEQuABl3EEFANkAZQDpAGUAAl1BGwAIAGUAGABlACgAZQA4AGUASABlAFgAZQBoAGUAeABlAIgAZQCYAGUAqABlALgAZQDI
AGUADV0BugBpAEsAkCu6AFcAYQCQK7oAQQAjAJArugAvADkAkCtBBQDaACMA6gAjAAJdQRsACQAjABkAIwApACMAOQAjAEkAIwBZACMAaQAjAHkAIwCJACMA
mQAjAKkAIwC5ACMAyQAjAA1dQQUA2gA5AOoAOQACXUEbAAkAOQAZADkAKQA5ADkAOQBJADkAWQA5AGkAOQB5ADkAiQA5AJkAOQCpADkAuQA5AMkAOQANXUEb
AAYAVwAWAFcAJgBXADYAVwBGAFcAVgBXAGYAVwB2AFcAhgBXAJYAVwCmAFcAtgBXAMYAVwANXUEFANUAVwDlAFcAAl1BGwAGAGkAFgBpACYAaQA2AGkARgBp
AFYAaQBmAGkAdgBpAIYAaQCWAGkApgBpALYAaQDGAGkADV1BBQDVAGkA5QBpAAJdMDEABwYBAgcGIyInJicmNTQ3NhMANzYzMhcWFxYXFhUCJyYnJjU0NzY3
NjMyFxYXFhUUBwYHBiM2NzY1NCcmIyIHBhUUFxYzACcmJyY1NDc2NzYzMhcWFxYVFAcGBwYjNjc2NTQnJiMiBwYVFBcWMwS1EGL+yvdSDhwdLC8fJAuP5QEs
SxghFBoRHSISF81ESCgtLitKR1FTRUgpLDArS0dSMxweHRsnKBseHBso/NBESCktLypLRlJTRUgoLC8sS0dSNBsfHhsnJxweHRsnBNoZlv4S/naAFRYWHiMg
ERLkAWUB02ohDAgSFhIaHPsQIiRCSGNeRkAjISEjP0RaY0pEJiPIHSA2OCAeHiE4NSAdAnYhJEJJYl5HQCMhIiM/Q1pkSkQlI8gdIDU4IR0eITg1Hx0AAQAx
/6oD+QXxAHIA6rgAjSsAugAJAFkAkCu6AG4ANQCQK7gAbhC4AC3QuAAtL7gANRC4ADfQuAA3L7gANRC4ADnQuAA5LwG6AA8ABwCQK0EFANoABwDqAAcAAl1B
GwAJAAcAGQAHACkABwA5AAcASQAHAFkABwBpAAcAeQAHAIkABwCZAAcAqQAHALkABwDJAAcADV24AAcQuAAD0LgAAy+4AAcQuAAF0LgABS+4AA8QuAAL0LgA
Cy+4AA8QuAAN0LgADS+4AAcQuAA90LgADxC4AFPQuAAPELgAVdC4AFUvuAAPELgAV9C4AFcvuAAHELgAW9AwMRI3Njc0JyY1NDMyFRQHBgcWFxYXFhUUBwYH
BiMiJyYnJicmIyIHBhUUFxYXFhcWFxYVFAcGIyInJiMiBwYVFBcWMzI3Njc2NzYzMhcWFxYVFAcGBxYXFBUUIyI1NyYnJicmNTQ3Njc2NzY1NCcmJyYnJjVt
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
AC8AD7gAjSsAugALABcAkCswMSQnJicmNTQ3Njc2MzIXFhcWFRQHBgcGIxI3Njc2NTQnJicmIyIHBgcGFRQXFhcWMwHIeoFKUVRNhn6TlX2BSU9WTYh/lEMn
KhcaGRcpJi0tJykYGhkWKCcuUkdMi5nPx5SGSkVGSYWPvdGdj05LAaYbHDQ6TFA6Nh0cHB42PE9LODQdGwAAAQAyABADEAWLAC0AD7gAjSsAugAHABQAkCsw
MRI3Njc2NzYzMhcWFxYTEh0BBgcGIyInJicmNScQNzY1NCcmIyIHBiMiJyYnJjUyTgQLeE6ORUs0PAgODAoBPTRzTic6HiMBBgIEBAsIFygXKiciFhUEkjED
BkwpSS40Xqz+hv6rsic6FxUHChwjQWMBDbRDJhIHCAYLLCY8Oi8AAQAxAEkEHAVRAE8AJ7gAjSsAugBPACcAkCu4ACcQuAAj0LgAIy+4ACcQuAAl0LgAJS8w
MQAXFhcWFRQHBgcGBwYHBgcGFRQzMjc2MzIXFhcWFRQHBgcGBwYFBiMiJyYnJjU0NzY3Njc2NzY1NCcmIyIHBgcGIyInJicmNTQ3Njc2NzYzAqNmbT5EHBcx
HkgZDQUJGx4JFC0yKSQwFREIChUaKkH+tFgcbDxAHh0VFj4OJm4xVgwNFR0yNSUWJjM1MSAhDyROSWRgaAVRKSxRWntSSD5DKVMdDwYKHwgKAQIBAiggPz4v
PSMpBAUBARUYNzlmRC4zOw0iYzZfNBUMCx4gKxkjIjI0LSMiUTw5Hh4AAAAAAQAxAAcD+QWTAGEAO7gAjSsAugBhABsAkCu6AAkAOwCQK7gAOxC4ADfQuAA3
L7gAOxC4ADnQuAA5L7gACRC4AEPQuABDLzAxABcWFxYVFAcGBwYHBhUUFxYXFhcWFRQHBgcGIyInJicmNTQ3Njc2MzIXFhcWFxYzMjc2NTQnJiMiBwYjIicm
NTQ3Njc2NzY3NjU0JyYjIgcGBwYHBiMiJyYnJjU0NzY3NjMCdWJpPEE5EB0OBQgIBg9OKic5PW16n31paTw/HR0uMTUTEwsWGQ5PQjkjICswVRMdFAk8FhAM
DiE3KycWFSMeKyEbEBoSCg8PLyokGBU+PGJlagWTJylOVnZtVBceDwcKCAcFBAYgS0ddc2pzQ0shITo9SzQzMx8gCgYREwclGxkkKR0gAgItH0MvGBwBAhIQ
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
R0w2OzkzSkkzOTYxR0w2OzkzSgFEKi5OSiolKC1JSy0pA3cqLk5KKiUoLUlLLSkAAAIAZP7mAdMEuwAhADEALLgAjSsAugAiAAUAkCu4AAUQuAAp3AG6AAAA
EwCQK7gAABC4ACXQuAAlLzAxJAcGBwYjIicmJyY1NDc2NzY3NjU0JyYnJjU0NzYzMhcWFQIXFhUUBwYjIicmNTQ3NjMB0g8OFBszGhwwEhsOCBcYChAkQCku
OTNKZC0nbzM5NjFHTDY7OTNKFVtQPEgTHxEaFw8TCxYXDRUTGQYKJypASy0pQDdqBFgqLk5KKiUoLUlLLSkAAAABADIBNgNcBCQAKwAPuACNKwC6AAkAIwCQ
KzAxEjc2NzY3Njc2MzIXFhcWFRQHBgcGBwYVFBcWFxYXFhUUBwYjIickJyYnJjUyGzGyqk+FOAYGGhcOFBYgIzyTKDwpGlx1SxQaHSIFBv3tiQ4MDAMPChJL
SB82DwEkFzY9ISoLDBUyERgQDQ8LGiIZBiUvQ0QCpTYGNzg3AAIAMQGXA1gD5wAVAC8Aa7gAjSsAugAlABoAkCu6AA8AAwCQK7gADxC4AA3QuAANL7gAB9y4
AAXQuAAFL7gADxC4ABHQuAARL7gAGhC4ABbQuAAWL7gAGhC4ABjQuAAYL7gAJRC4ACPQuAAjL7gAJRC4ACfQuAAnLzAxAAcGIwYHBiMiJyY1NDckMzIXFhcW
FQMiJyYrASInJjU0NzY3NiEyFzIXFhUUBwYjA1gKDiHV4KFpGAwKMQGIyUgmIgwIaFOtq1JVIAwJBgoeYQFIZ2wbCwkIChQDKxkgAwwJMCc5bgENAgEuHT7+
PQMDJRs1OhgpAggBJx80OCIrAAEAMQE2A1wEJAArAA+4AI0rALoAIwAJAJArMDEABwYHBgcGBwYjIicmJyY1NDc2NzY3NjU0JyYnJicmNTQ3NjMyFwQXFhcW
FQNbGzGyqk+FOAYFGxcOExcgIzyTKDwpGlt2SxQaHSIFBgITiQ4MDAJLChJLSB82DwIlFzY9ISoLDBUyEBkQDQ8KGyIZBiUvQ0MBpTcFODc3AAAAAAIAMgAB
A+kFhAATAEoAGLgAjSsAuAAnRVi4AAcvG7kABwArPlkwMQAXFhUUBwYjIicmJyY1NDc2NzYzJicmNTQ3Njc2NzY1NCcmIyIHBgcGIyInJicmNTQ3Njc2MzIX
FhcWFRQHBgcGBwYdARQHBgcGIwJwOkE+N1I3MDMdIB4cMS81cS0zJxc7KxAZDQwVHDI0JRUlMjQxICAPNIyCnnhlaz1DKxpFRRosIx81NDYBbS81WVQwKxUV
Jys4OiwnFhVJGR01NEosVUAbLRoVCwwfHyoZIyEyMywiIndGQSgrUFh5P0EnSUooQkEFHxsZDg8AAAACADIAAQVHBYUAXwBvAeu4AI0rALgAJ0VYuABFLxu5
AEUAKz5ZugBRACsAkCu6ACEAXwCQK7oAbwAJAJArugATAGcAkCu4AEUQuAA33EEbAAcANwAXADcAJwA3ADcANwBHADcAVwA3AGcANwB3ADcAhwA3AJcANwCn
ADcAtwA3AMcANwANXUEFANYANwDmADcAAl24AFEQuABT0LgAUy8BugAxAEsAkCu6AGsADQCQK7oAGwBjAJArugBZACUAkCu4ABsQuAAX0LgAFy+4ABsQuAAZ
0LgAGS+4ABsQuAAd0EEFANoAJQDqACUAAl1BGwAJACUAGQAlACkAJQA5ACUASQAlAFkAJQBpACUAeQAlAIkAJQCZACUAqQAlALkAJQDJACUADV1BGwAGADEA
FgAxACYAMQA2ADEARgAxAFYAMQBmADEAdgAxAIYAMQCWADEApgAxALYAMQDGADEADV1BBQDVADEA5QAxAAJdQQUA2gBjAOoAYwACXUEbAAkAYwAZAGMAKQBj
ADkAYwBJAGMAWQBjAGkAYwB5AGMAiQBjAJkAYwCpAGMAuQBjAMkAYwANXUEbAAYAawAWAGsAJgBrADYAawBGAGsAVgBrAGYAawB2AGsAhgBrAJYAawCmAGsA
tgBrAMYAawANXUEFANUAawDlAGsAAl0wMQAnJiMiBwYHBiMiJyY1NDc2NzYzMhcWFRQHBhUUFRQXFjMyNzY1NCcmJyYjIgcGBwYVFBcWFxYzMjc2MzIXFhUU
BwYHBiMiJyYnJjU0NzY3NjMyFxYXFhcWFRQHBgcGIyQ3NjU0JyYjIgcGFRQXFjMDs0gbFBErIBIeGl00LyMmQUhaRjNFAgQGCyMsHBwgI0JLaYVpYDY1LC9Z
YoljcwcHKhsZDQ8bsZ3Nmo1NSVFVnq7sKSqhc2c2MiYoR0xi/uARHgkIECAdGwkLFAG8LREQDAUIQTtcUU1RMDUSGDMIKFcsAQIkDRcyMEdNQkoqL0M9aWRu
ZFFYMTUcAjs1RC8hIwo7ZVygmbK7oqxibAMNU0t7cIJxYWQ5PvkNF0ArEg4tKioVDA0AAAAC//8AXgTEBRYANwBHADu4AI0rALoAAAASAJArugBEABwAkCu4
ABwQuAAe0LgAHi+4ABIQuAAm0LgAJi+4AAAQuAA20LgANi8wMQEyFxYXFhcWFxYXFhUUBwYHBiMiJyYnJicmJyYjIgcGBwYHBgcGIyInJicmNTQ3NhM2NzY3
Njc2EzQnJiMiBwYVFBcWMzI3NgKeSS06HCZLQUVDGgYqJVxOM3AQAQEHBwwZHjY9HSYVFgkXMC9RMUZRJicGHnFOVBg/M1E0YQMnJigiARcPJSQTGQUWCw4i
LsKp2dB0GRQzHhsYFmcFCi8UIA8SBQURESRXJyUNDyAgORYbkgE21Ms7IBoJBv1/Cw2ftgcGGQkFCQwAAAAAAwA//+0EKAWmAC0APwBTAA+4AI0rALgARy+4
ABncMDEAFxYXFhcWFRQHBgcGFRQXFhcWFRQHBgcGIyInJicmJyYDAjU0NzY3Njc2MzYzEicmIyIHBhcUFRQXFjMyNzY1AhcWFxYXFjMyNzY1NCcmIyIHBhUC
VjI4IWU8ORkOHxYcXiklXVGceMFhOUooLQYMCw8pI0crZRQLT0FBFRcrMA4MAg0NHCwgHYgCBAUHCA0gNyMhISQ5HRIVBaUFBw0pZWFzRkUnOSYLExJAU0tr
tGdZIxwNESwzWrwBCwFo3FkvKBAKBQIF/nMdHx8eMgMCQiEjMCw2/hAJGy9BFB8nJjQ4KSwOECEAAQAUADoDqQUgACwAG7gAjSsAugAAACEAkCu4AAAQuAAC
0LgAAi8wMQEyFxYVFAcGKwEiBwYHBhUUFxYzMjc2MzIXFhcWFRQHBiMiJyYnJjU0NzY3NgKASk85DRQ7J2g8SSMnMzVmU3AGBSEbEhMUKaKSqoJ/RkdFSIeR
BSAMCJ51NFMPEi0xV04qKh0CPCdQUztTDzxQTo+RvauKkFBWAAIAQf/+A+cFgwAdADMAKbgAjSsAuAAnRVi4ABMvG7kAEwArPlm4ACdFWLgAFS8buQAVACs+
WTAxEjc2NzY3NjMyFxYXFhUUBwYHBiMiJyYnJicmJyY1JAcGFRQVFhUUFxYzMjc2NzY1NCcmI0IGAykgUE5IypOFR0NJToqYxlQmPyEoBw0IBwGZGBYBHBcc
LSIdEQ8gJD8EcX5EHhgNDWJanpSyvKauZW8GCSAlSZHg1tMaKylHEwwkjDIeGSslPjczWzxEAAAAAQA+AD8DvQVVAFcAD7gAjSsAugAKAEoAkCswMRM0NzY3
Njc2NzYzMhcWFxYVFAcGBwYHBgciByIHBhUUFxYzNjc2MzIXFhUUBwYHBgcGBwYVFBcWMzI3Njc2MzIXFhcWFRQHBgcGIyInJicCETQ3NjU0JyZACQwdLEct
VJXROSMyEB4SGT5EiTUaBgsfCwsKChhJKxgYKRkXDA0YKT1QEhgHCBYVV0glQCoqHxsPDVtntcR5UCYrCSEDAQEBBHkrHSQZIxILCA8KDyZFWEYnNggJCgQC
AQkJIx0MDAMNBy8qNyYaHQQICw4ICBgiEBQQDgUKLSU/NjR5FRgWGB8jWwFAASh7NBcZDhwdAAEARQAcA4gFlgBZACe4AI0rALoABwBNAJAruAAHELgABdC4
AAUvuAAHELgACdC4AAkvMDESNzY3Njc2MzIXFhcWFxYVBhUUBwYHBiMiJyYjIgcGBwYVBhUUFxYzMjM2MxcyFxYXFhUUFQYHBgcGKwEGBwYXBhUGFRQXFhUU
BwYHBiMiJyY1NDc2ETQnNCdMKS9aIEHXbi4sPSAcCQgBBgkgJE4XLFJLJQwIAwEBDA4gBggQHFQvFxUIBgEFCBseQUgnCgkBAQEBAhESMy1rWio6AwYBAQUO
Nz4EAgMKAQIbFy4hPwgQVB0vFBUBAhcPMA8HDwsmEhUBAQ8OHxcyAwVNHC0UFgELDB4OCBMYFy8wF1IjJg0MFh9RUDV/AdKKYS8jAAABABEAWAQABVoARABe
uACNKwC6AAYAPwCQKwG6ADsAIQCQK0EFANoAIQDqACEAAl1BGwAJACEAGQAhACkAIQA5ACEASQAhAFkAIQBpACEAeQAhAIkAIQCZACEAqQAhALkAIQDJACEA
DV0wMRM0NzY3NjMyFxYXFhUUBwYHIwYHBgcGFRQXFhcWMzI3NjU0JyYjIgcGIyInJjU0NzY3Njc2MzIXFhcWFRQHBiMiJyYnJhFLT5Cf1D85MBkXEhMnBVst
lUc+FRcoLTs6MjoODxYJEB4dOx0XIRtFJyw3I0srLRgYdnfjqoB2QT4Ct6qXoFxmDApHR1pKJSYBAQQQST9kQT1BJioWGScaFRcECTQqPTEaFRIKCAovMG5q
V79kZVlRjogAAQBG//4ETQWaAF4AbbgAjSsAuAAnRVi4AA4vG7kADgArPlm4ACdFWLgAEC8buQAQACs+WbgAJ0VYuAASLxu5ABIAKz5ZuAAnRVi4ABQvG7kA
FAArPlm4ACdFWLgALC8buQAsACs+WbgAJ0VYuAAuLxu5AC4AKz5ZMDEBMhcWFxYXFhMSFRQHBgcGBwYjIicmJyYnJicmJyYjIgcGBwYVFBcWFRQHBgcGIyIn
JicmNTQ3Njc0NzY3NjMyFzM3MhcWFxYXFhcWFRQHBhUUFxYzMjc2NzY3Njc2MwNwPB8tGR0DCQoJFxQwHVIyHjocHg0MBQIBAwkFTSIQEAQIAgEcGDAiQGcy
SAMFAgEBDgsoJCwECg8vIxgfFxoPDQMFAgEWEScsEh8BCwEBNiROBZoGCRkeOnv+fP535U4lIQwHBQMMDB8cPhxXoDEdCAcTJFUePjUWTSkjDAgbJWOd3HTp
uVdfOywZGAEBBQcREiMdJTZFIkREIh4MCAUJHPmQSBoRAAAAAAEAUABnAg4FIgAhAI64AI0rALoADAAeAJAruAAMELgACtC4AAovAboAFgACAJAruAACELgA
ANC4AAAvQRsABgAWABYAFgAmABYANgAWAEYAFgBWABYAZgAWAHYAFgCGABYAlgAWAKYAFgC2ABYAxgAWAA1dQQUA1QAWAOUAFgACXbgAFhC4ABLQuAASL7gA
FhC4ABTQuAAULzAxNyY1NBM2NzY3Njc2MzIXFhcWFxYXFhUQBwYHBgcGIyInJlICGAQBAyUfOiZEQB0jERAHBwQDDwUUFiE9RF81RewqPcoCDFMgOyEaCgYJ
Ch8eQUONiZr+tHMkGx0KEhkhAAH//AASA0oFnAA3ABi4AI0rALgAJ0VYuAADLxu5AAMALz5ZMDEANzYzMhcWFxYXEhUUBwYHBiMiJyYnJicmNTQ3Njc2MzIX
FhcWFxYXFhcWMzI3NjU0JyYnAicmNQFgVjplSCkyDRMWGyotVl6He2FeOjkMASslXDgbIBQYDQcLBgMJDQsNEAwMAQYSPw0BBWgfFRwiUG7u/uWkiWlwPEI/
PW9ujQsLQSMeFg4OECQULBkMHQ8OEhIaBwgpgAG0jQgIAAABAEEATgQxBUUATwAPuACNKwC6AAAARACQKzAxATIXFhUUBwYVFDMyNzY3Njc2NzY3NjMyFxYX
FhUUBwYHBgcGBwYHBhUUFxYXFhUUBwYHBiMiJwIjIhUUFxYVFAcGBwYjIicmNTQTEjc2NzYBNVw3NwUDDQcOChMTMCgLGRYZICZBQy81GWlhEAkBBA0EBhJ5
hBg3MUtKPEcckhcJAQIHCDsoSm4ySQcGBQJIOQVFHB45I005Ey0RDB0eRjkSJhIUHyEsMisfHnZaEAgCAw0FBwUIGaiHGSZDQz0oKDgBHh4IEy0pYS01FA0Q
GETDAXwBMaJBHxkAAAEAMwARA3cFnAAxACm4AI0rALgAJ0VYuAAGLxu5AAYALz5ZuAAnRVi4AAgvG7kACAAvPlkwMRM0NzY3Njc2MzIXFhcWExYXFhcWMzY3
Njc2MzIXFhcWFRQHBgcGBwYjIicmJyYnJicCMxsZNStSHxVIHiQEBxIJBQYKESpMHwwLESMzGBIOCRITJVaHt0pULioUEAkNEiAFCjYfHA4LBgIbH1KG/vyN
R1wjNwQLBAECNShtQjBEIyEGDxEXHhs+MGKJ6AGeAAAAAQAuAG8F0wUpAGQAP7gAjSsAugA3AEkAkCu4AEkQuAAP0LgADy+4ADcQuAAz0LgAMy+4ADcQuAA1
0LgANS+4AEkQuABH0LgARy8wMQAnJiMiBwYHBgcGBwYHBiMiJyYnJjU2ExI3Njc2MzIXFhcWFxYXFhcWMzI3Njc2NzY3Njc2MzYzMhcWFxYTFhMWFRQHBgcG
BwYjIicmJyYnJicmIyIHBgcGBwYjJyIjIicmJyYnAjgSIQ0IBAIEAQEKBwQrIkA/QUMmKwUoKhsKLig6ODIyDhooFzE2FiQNEhdkKQ0eGSkZNgYEOh09IyoK
ICUWIwMXEy0bTFkmOBcXBwQHEQgODxEdPxYOGhQiIQUKKREdDgMUAZMoRxYOLBMKa1A4GRQLDx8kOZsBXQFzXCMREA4OEyRKLF9sJ0A27HctGRQKBQUBBRIX
N7X+4qL+1hYSNBsYDAgKDRgZPR8+hjBNWLonFAgGAQQHFgQ0AAEARQAQBMYFlABPADO4AI0rALoAJQBHAJAruAAlELgAC9C4AAsvuABHELgAM9C4ADMvuABH
ELgASdC4AEkvMDE2NRATNDU2NzY3NjMyFxYXFhcWFxYXFjMyNzY1NCcmNTQ3Njc2MzIXFhcWFxYVEAMGBwYjIicmJwInJiMiFRQXFhUUBwYHBiMnIyInJicm
J0UMAiAdOi1QTSwxHyAXBhA5ITsZCwQEAQIBAT8va0wpLhUVAQIYCC4xaUosPBalTh0PFQcHFRMpH0E1JS8ZIxQWA/vqAQQB5woETSklDwsLDB8gPQ4rnEyH
GRU0KlxnNCgjQhkTCwwfIDybhv4e/vNoODkMECgBLKE7YSx0fTJKJSEMCQEFCBcaMgAAAgAfAGMEnQUyABcALQAPuACNKwC6AAwAAACQKzAxJSInJicmNTQ3
Njc2MzIXFhcWFRQHBgcGAzI3NjU0JyYnJiMiBwYHBhUUFxYXFgJRkn2FS1NWT4mBl5l/hEtRV1CLg4VWPj4eGy8tNDYvMR0fHRovLWNFSYeUycCQgkhDREeA
i7jKmIpNSAGXQURuSjcyGxkbHDQ6TUg3MxwaAAAAAAIAOv//A+gFmgAzAEUAdbgAjSsAuAAnRVi4AAAvG7kAAAAvPlm4ACdFWLgAGS8buQAZACs+WbgAJ0VY
uAAbLxu5ABsAKz5ZuAAnRVi4AB0vG7kAHQArPlm4ACdFWLgAHy8buQAfACs+WbgAJ0VYuAAhLxu5ACEAKz5ZuAAAELgANNwwMQAXFhcWFRQHBgcGBwYjIgcG
FRQXFhUUBwYHBgcGIyIjBiMiJyYnJicmJyYnJjU0NzY3NjMSBwYVFBcWFxYzMjc2NTQnJiMCaop7PzkyMlZbbwsUIhISBAgYFCoZPhAIAgMgEEQkMQYOCgYJ
CQYBKSdSUXY6DA4GAQkKFTIiHxocMAWaSUB0aoN7c3NJTgoBCgsmEjJcPEMjHQkGAgEBERg7gb5x6udpFBJvQT8cG/7JERI1THUoFBk8OUxHMTUAAAIAEf+9
BB8FVQAxAEcAZrgAjSsAugAAABkAkCsBugAyACsAkCu6AAUAPQCQK0EFANoAPQDqAD0AAl1BGwAJAD0AGQA9ACkAPQA5AD0ASQA9AFkAPQBpAD0AeQA9AIkA
PQCZAD0AqQA9ALkAPQDJAD0ADV0wMQAXFhcWFRQHBgcGFRQXFhcWFxYVFAcGBwYjIicmJyYnJiMiBwYjIicmJyY1NDc2NzYzAhcWFxYzMjc2NzY1NCcmIyIH
BgcGFQKedHpGTCIjQRQNCBgUCjkhITI3Ni4nKh4XEBMgBw4UDJp2aDs2TUZ6c4bAFhcpLj07LSgWFi0yVj4vLBgXBVVFSYOQvndtcFAZEQ0KBwwKBiQ8KzIx
HyMYGjQoDRABAWRZloqPz5iKSkf9aisvGh0eHDAtNE82PB0aLy01AAACAEMACwP8BasAOgBMABe4AI0rALoAAAAXAJAruAAXELgALNAwMQAXFhcWFRQHBgcG
FRQXFhcWFRQHBgcGIyInJicmJyYnJiMiFRQXFhUHBgcGIyInJicmJyY1EBM2NzYzEgcGFRQXFhcWMzI3NjU0JyYjAjl+iEtSJyxRIhosTFQrKDo6LTsuFBwQ
IiYQGw0UAQEBBDIlSGUiLxMRBQcNCE1OqDsNEQYGDAgTNR4bGhwuBaouMl9pll9jckkfFBEYKWNzOSwzLiEhMRQwHD5HGSpFEiwxFSNAGhMGCiEhUZXOASMB
GbRTVf6QIipzMBkXBwYuKj09Ky8AAAABACcALANyBYAASQAbuACNKwC6AEkAIQCQK7gASRC4AAHQuAABLzAxABcWFxYVFAcGIyInJiMiBwYVFBcWFxYXFhcW
FRQHBgcGIyInJicmNTQ3Njc2MzIXFjMyNzY1NCcmJyYnJicmJyYnJjU0NzY3NjMCTUVaLigfIC8WMUEmHA4MHhM5USpHJi83O2Rvi1deaDMqGRgkJSAJB4FH
HxEPCQoSESVkMFAuNwoCRj9xaIAFfwwNSD5XTjs9Cw0JBwsXGhAjNCI8RVZrYFxhOkAZHC8mTj5GQy0wBD0MChANDQ0JCBEvHzVDU3MVFXxXTyomAAAAAQAD
AAIDaAWkAEEAL7gAjSsAugBBAB0AkCu4AB0QuAAf0LgAHRC4ACHQuAAhL7gAQRC4AD/QuAA/LzAxABcWFxYXFhUUBwYHBgciIwYHBhUUFxYVFAcGBwYjIiMi
JyYnJicCNTQ3NjU0JyYjByInJisBIicmNTQ3Njc2NzYzAtImKBcYDQsPDCsZOwoEKQ4KFBQMDiUkTwoRUR4vFRcBCAgDCQoYEQweGgkIQSEaFBMkMM6rkAWj
CQobHDszQU40LQ8KAgIUDiRt+v5xUiUqDw8EBxgaOQEOpuhGGR0ZDQ8BAQFOPl5TMCoRGA8NAAAAAQAsAG4ETAUSADoAJ7gAjSsAugAAAA4AkCu4AAAQuAAY
0LgAGC+4AAAQuAAa0LgAGi8wMQEyFxYXFhUUBwYHBgcGIyAnJhESNzY3NjMyFzMWFxYXFhUUBwYVFBcWFxYzMjc2NzY1NCcmNTQ3Njc2A3ZUNjMEFQwNPkFr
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
BgA+AJArQQUA2gA+AOoAPgACXUEbAAkAPgAZAD4AKQA+ADkAPgBJAD4AWQA+AGkAPgB5AD4AiQA+AJkAPgCpAD4AuQA+AMkAPgANXTAxATIXFhcWFxQHBgcG
BwYHBgcGFRQXFjMyNzY3Njc2MzIXFhcWFRQHBgcGIyInJicmNTQ3Njc2ExQXFjMyNzY1NCcmIyIHBgIVYFFVMTYBFxgpLThyahoNDSQiNSw0HjsMBRARKCgk
FxgUQGlrdINteURMNDdqdCQXESo/GiQXGys0IR0FTicqTlZ2RkZJLTIEBwIBEA8YMxwbEgocBgMHJyM3NzAsGU8vMEFJi53inoGLTlX+biALCAoNJh0VFxoY
AAAAAQAK//UC5QWzAFMAD7gAjSsAugAFADQAkCswMRI3Njc2MzIXFhcWFRQHBgciByYHBhUWFxYzNzIXFhcWFxYVFAcGBwYHBhUUFxYVFAcGBwYjIicmJyYn
NTQnJicmJyY1NDc2NzY3MDM2NzY1NCcmNZYpL2JYcVEtKxIRExpDBwwxGRgBBQgYEjcdHA0LBAIdIFYTBwYGEgwOMChtRCErBxQJBAQTRhoTDw4cFSoBEgMF
AgUEsVBaLiobGTkyW0IfLAIBAQwOMyQOFgEPDiIePBoTQx0gCAIEBAsPLJKcZyYtDgwUGkO88RUKAwIBAzsrWDohHg8LCAQCAwgPHEIlAAIAGgAMA+cFggBF
AFkAbrgAjSsAugAGABYAkCu6AEIAUACQK7oARgA2AJArAboAVgA8AJArQRsABgBWABYAVgAmAFYANgBWAEYAVgBWAFYAZgBWAHYAVgCGAFYAlgBWAKYAVgC2
AFYAxgBWAA1dQQUA1QBWAOUAVgACXTAxATI3Njc2MzIXFhcWFRYVFAcGBwYHBiMiJyYnJjU0NzY3NjMyFxYXFhcWMzI3Njc2NTQjIgcGIyInJicmNTQ3Njc2
MzIXFgMyNzY3NjU0JyYjIgcGBwYVFBcWAlsUCBQgHU5aNTMDAQsUGDg/anWreWVvQBMfHSotJRANBAg7IDcrLCYfFBEQBwhESV9RTS4uNjRWWGAoPiUrHg0O
BAQICRouJiIUEiAlBTMOKgwLLi1MBw/jc7qIpXCAQ0kqLlgaJjA4NCQlCAMFIw4ZGRUjHxkZBCI1M1ZXZH9uaT8/Egv+AgwOIx5GPRQUGBUjIiIwHyMAAQBX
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
BwYHBiMiJyYnJgMCAyY1NDc2NzYzMhcWFxYXFhcWMzI3Njc2NzY3Njc2NzYC5jUWIxUYDgESECAbDAcIGhN1HCNYIzIHNiMSBhEVNDRrGT8fMx0jBRMUExIS
Dw4JBG89a1gyQw4xLCUYAS8hVDYnLRwhBQIIGBIgGw4MAwYEAgcQDxoVJyQE6AYJHyNIAQt9U54bHTMBfF1GBAkSGj7T/jj+3nwoEhcJCQMGEhUpkU1KS02T
PxcNFBtA1QE8AQcBBggIOxwTDwoNECINRttwyzgNrYkRQCIgDwsFBAABABEASwSVBSYAagAnuACNKwC6AAoAMwCQK7gAMxC4AEnQuABJL7gAChC4AGXQuABl
LzAxATI3Njc2NzY3NjMyFxYXFhcWFxYVFAcGBwYHBgcGBwYVFBcWHwEWFxYXFhcWFRQHBgcGIyInJicmJyYnJiMiBwYHBgcGBwYHBiMiJyYnJjU0NzY3NjU0
JyYnJicmNTQ3Njc2NzYzMhcWFxYCSgwSECIpFiUhGiYqNyIxBAcjDxkKKUMoTRcKDgQGBgQMAxlLSyM7HA4qKDw+NDQdLUFSFg0GBwUFBwQLBwQMH2QmIzk4
QDwpKhKIkRkUAgOtOhQkGzQtICsgQiEfKj4D+hgXMT0dMiMdIxUrAwYeEh4aERFBUzFXGgwPBwgGBggGDgMdTU4mQSgWGzA3MyMlJTlbcCcWBwoIBRIKBhMw
nDIuKyc7PDIfFpqTGBAOGAIF1FsgHSYiGRsZCxBBPUVlAAAAAAEANQAEA8UFawBPACm4AI0rALgAJ0VYuAAcLxu5ABwALT5ZuAAnRVi4AB4vG7kAHgAtPlkw
MRM0NzYzMhcWFRQHBhUUFxYzMjc2NTQnJjU0NzY3NjMyFxYXFhcWFRAHBiEiJyY1NDc2NzYzMhcWFxYXFjMyNzY1NCcmIyIHBgcGIyInJicmNREesaAGAQEB
DREsJQ8NCAchHTYtPUMiKgYGCQ1xhf7PkWRYFhYhJCQLCwsWPB40JUMjKgICBgcQKz01PYBIPRkSBDiDMlR/FhwSJiYTXy48LSRHMFhGITciHQ0LGh5JS67n
Z/7Aor05M181ODYjJgMDBxEHCyQrYBMICxAsFRRTR4pqAAABADUAXgNtBTMAQwAnuACNKwC6AAcAKwCQK7gABxC4AAPQuAADL7gABxC4AAXQuAAFLzAxEjc2
NzY3NjMyFxYXFhcWFxYVFAcGBwYHBhUUMzI3NjMyFxYVFAcGBwYHBiMiJyY1NDc2NzY3NjU0IyIHBiMiJyYnJjU2HCdpG0DBUk0ZIhQRHRIGCTArPj8rJBcR
O1EhSh8aIh46PM/RQVIpIwsMFoOLEC4cQD4aKxkWCQcExSk5AwECBgUIGhZCKxIbFiVtY3ByOjASDg0SOzBbVCwmCgsSE05BaDMsLxytzRgOGAoJHxoyJzoA
AAEAMv8hAzkGeQBnACe4AI0rALoAFQBRAJAruAAVELgAF9C4ABcvuABRELgAT9C4AE8vMDESNzY3Njc2NTQnJicmJyY1NDc2NzYzMhcWFxYVFAcGIyInJiMi
FRQXFhcWFxYVFAcGBwYHBhUUFxYVFAcGBwYHBhUUMzI3NjMyFxYVFAcGBwYjIicmJyY1NDc2NzY3NjU0JyYnJicmNTIOEBs1GBUJBhAUCA09N2Jbbz09Tigj
GxwpEys4IT4IBA0SBwxEAgQRBQgiSAwHEw0FCD4hOCsTKRwbIyhOPT1vW2I3PQ0HEw8FCRYYNhkNDQL1KCsECBsYLB0tGztKJkEybExFJCEKDD42S0UzNAgM
OhQhEy09IDYrZj4CBA8GCQgOHT5nKzcgPS0UIRU5Cwk1M0RMNT4MCyIkRUxrMz8lRzgaKx4sGBsIBCUiMQAAAQHB/yEDHQZ5ABkAjrgAjSsAugAZAA0AkCsB
ugAHABUAkCtBBQDaABUA6gAVAAJdQRsACQAVABkAFQApABUAOQAVAEkAFQBZABUAaQAVAHkAFQCJABUAmQAVAKkAFQC5ABUAyQAVAA1duAAVELgACdy4AAPQ
uAAHELgABdC4AAUvuAAVELgAEdC4ABEvuAAVELgAE9C4ABMvMDEAFxYVEhMWFxQHBgcGIyInJicCETQ3Njc2MwKvIzADEwMCGxgqJC5EJzMBDQMCNyBNBnkQ
Fjf+7fuA20oYEA4HBhAULQLEArH3SjURCwAAAAABADL/IQM5BnkAZwAnuACNKwC6AFEAFQCQK7gAFRC4ABfQuAAXL7gAURC4AE/QuABPLzAxAAcGBwYHBhUU
FxYXFhcWFRQHBgcGIyInJicmNTQ3NjMyFxYzMjU0JyYnJicmNTQ3NjU0JyYnJicmNTQ3Njc2NzY1NCMiBwYjIicmNTQ3Njc2MzIXFhcWFRQHBgcGBwYVFBcW
FxYXFhUDOAwOGTYYFgkFDxMHDT03YltvPT1OKCMbHCkTKzghPggFDRMHDEgiCAURBAJEDAcSDQUHPiE4KxMpHBsjKE49PW9bYjc9DQgUEAUKFRg1GxAOAo4i
JQQIGxgsHisaOEclPzNrTEUkIgsMPjVMRDM1CQs5FSEULT0gNytnPh0OCAkGDwQCPmYrNiA9LRMhFDoMCDQzRUs2PgwKISRFTGwyQSZKOxstHSwYGwgEKyg2
AAEAMgHIA4cD0gBJAPi4AI0rALoAGwAlAJArugBJAC8AkCu4ACUQuAAJ3LgAJRC4AD3QuAA9LwG6ADEAQwCQK7oAIQANAJArQQUA2gANAOoADQACXUEbAAkA
DQAZAA0AKQANADkADQBJAA0AWQANAGkADQB5AA0AiQANAJkADQCpAA0AuQANAMkADQANXUEbAAYAMQAWADEAJgAxADYAMQBGADEAVgAxAGYAMQB2ADEAhgAx
AJYAMQCmADEAtgAxAMYAMQANXUEFANUAMQDlADEAAl24ADEQuAAz0LgAMy+4ADEQuAA10LgANS+4ADEQuAA30LgANy+4AEMQuABF0LgARS8wMQAXFhcWFxYX
FjMyNzY1NCcmJyYnJjU0NzY3NjMyFxYXFhUUBwYjIicmJyYnJicmIyIVFBcWFRYVFAcGBwYjIicmJyY1NDc2NzYzAX1KGxYOGBUMGBALBQUJBQ0LBAYYFiMk
IigYMBoaREZ1QzcxLwoUFwsSChEBAQEEByYiLSQcHw4lAwhISF4DmSwPGxAiHw8eDwwSFBMLExAJDQ0aGRcPDxUpPzxDcU5PHho2ChoeCxM1ERYCAxEIEQ0W
Dg0KChM1YBofYTw6AAAAAgAy/ikB7QO+ABgALgAkuACNKwC6ACIAAwCQKwG6ABgAHgCQK7gAGBC4ABbQuAAWLzAxAAcGIyInJicmERM0NzY3NjMyFxYXFhcW
FQAnJicmNTQ3NjMyFxYXFhUUBwYHBiMB7EY1W1MzPgEFASMeOCRCSyUzBQoHB/7hLjIcHz84UzcxNB4gHxwyLzb+VxoTEBQpuwEDAVA2HRgIBhAVOXDw6sUD
vBUWKi0+VTAsFRYnLDk7LCgWFQAAAAABADL/sANKBXgASwAPuACNKwC6AEMALQCQKzAxABcWFxYXFAcGIyInJiMiBwYHBhUUFxYzMjc2MzIXFhUUBwYHBgcG
BwYHBgcGIyInJj0BNDcmJyY1Njc2NzY/ATY3NjMyFxYVFAcGBwLuJSENBwEXHkEHDhMLRDUwGhouMloWGxIIOyIeDxAdHC4jNggGAxkXIi8mKQGjW1QBKSxX
X4sIAh8cKzUrLgcFAgTVGxkwHjhJMEECAR8cMS8zRi8zBAI+N1I5MTQbGgwJBDopFwwKERMbGycqN5eNuo94g1ZgIm8bDgwREhoSJBcNAAEAMgASBLYFlQBg
AMNLsCZQWEAKHAEDATMBBQQCTBtAChwBAwEzAQYEAkxZS7AUUFhAIgoJAgMIAQQFAwRnAgEBAQBhAAAAFE0GAQUFB2EABwcXB04bS7AmUFhAKQABAgMCAQOA
CgkCAwgBBAUDBGcAAgIAYQAAABRNBgEFBQdhAAcHFwdOG0AwAAECAwIBA4AABgQFBAYFgAoJAgMIAQQGAwRnAAICAGEAAAAUTQAFBQdhAAcHFwdOWVlAEgAA
AGAAX09IIidGVyMYKQsHHysBJicmNTQ3Njc2MzIXFhcWFRQHBiMiJyYjIgcGFRQXFhcWFxYXFhcWFRQHBiMnIgcWFRQHBhUUMzI3NjMyFxYVFAcGBwYFIiMi
JyYnJic0NzY3Njc2NTQnBisBIicmNTQ3ARgpERpWS4h1lJiDRiEdJSYiBANbUmE5PwcEDAIB51krDggMEix5QlICCwF4K2BQH0AZFRMaPUD+s1cdbjpAHR0B
BQMMDwobAXJWPhwODEIDH0kqQ0GKW1AnIiERLik5RkE/ARkjJkoTHRIpBgMCBAMhFTAtFiABAR4eOysEBCkHBiIcQ1k7UwUGARQXOTptKBQMFBoZQj4ODwEj
HDBmAQAAAAIAMQFKAzkETwBXAGcAprgAjSsAugBjABUAkCu6AEEAWwCQKwG4AGgvuABnL7gAV9y4AAPQuAADL7gAaBC4ACvQuAArL7gAJ9C4ACcvuAArELgA
N9C4ADcvuABXELgAS9C4AEsvuAArELgAX9xBGwAGAF8AFgBfACYAXwA2AF8ARgBfAFYAXwBmAF8AdgBfAIYAXwCWAF8ApgBfALYAXwDGAF8ADV1BBQDVAF8A
5QBfAAJdMDEABxYXFhcWFRQHBgcGIyInJicmJwYjIicGBwYHBiMiJyYnJjU0NzY3NjcmNTQ3MDEmJyY1NDc2NzYzMhcWFxYXNjMyFzY3Njc2MzIXFhcWFRQH
BgcGMRYVJicmIyIHBhUUFxYzMjc2NQL5IgoSKAwSDgkVJx8TGA4iEwtJVFFGChIhDxgTHigVCA4RCygQCiAgGhctFRQcHxcSFw4fEwpFT1BGCxQfDhYRGB4c
FRUrFhsBH9oiIC4wISMjHy4vISQCfEUKEykPFxESEw0VKBMMIxULJSIKEyMMEygVDRMSERYOKhAKQlRWRRYXLhMVHh4VFxMLIRQKICAKFSELEhcVHh4VEiwX
FwE/TSsdGRweMjEeGhweNQABADIAIwQ3BYUAbwB1tjASAgMCAUxLsCtQWEAmBQEBBgEABwEAaAwLAgcKAQgJBwhnBAECAhJNAAMDCWEACQkXCU4bQCMFAQEG
AQAHAQBoDAsCBwoBCAkHCGcAAwAJAwllBAECAhICTllAFgAAAG8AbmpmXVkmMjY7KxgpJEINBx8rASYnBisBIicmNTQ3MyYnJicmNTQ3NjMyFxYXFhcWFxYz
Mjc2NzY3Njc2NzYzMhcWFRQHBgcGBwYHFhcWFxYVFAcGIycjBgcWFxYXFhUUBwYrARYVBwYHBgcGIyIjIicmJyYnJicmJwYrASInJjU0MwGLBwx5WT4cDgxC
kkg1PhUDW0OCNB0kCAkUGQ4YFxIQCRIPCQ8RDDIlPGI6QwEXLhxAEAhOKysOCAwSLHlJBwKSQisOCAwSLL4FAQIWFSkfPQkRUh0vFRcCAQICAYxiPhwODEIC
HBgcASMdL2YBjnmQVA4LNhYPCg0fI157MFI2IVxPJj8iGQoIERQoBQR4fkySJRMBAgMhFTAtFiABHB4CAwIiFDEsFx84Nik+IR4KCAUGGBo5Iz4yGQEkHC9n
AAAAAgAx/kwBjQX3ABUAKwDauACNKwC6ABUAIQCQK7gAFRC4ABPQuAATL7gAIRC4AB/QuAAfLwG6ABkADQCQK0EbAAYAGQAWABkAJgAZADYAGQBGABkAVgAZ
AGYAGQB2ABkAhgAZAJYAGQCmABkAtgAZAMYAGQANXUEFANUAGQDlABkAAl24ABkQuAAD0LgADRC4AAXcuAAH0LgABy+4AA0QuAAP0LgADy+4AA0QuAAR0LgA
ES+4AAUQuAAb0LgABRC4AB3QuAAdL7gADRC4ACPQuAANELgAJdC4ACUvuAANELgAJ9C4ACcvMDEAFxYVFhMWFxQHBiMiJwIRNDc2NzYzEhcWFRYTFhcUBwYj
IicCETQ3Njc2MwEfIzADEwMCOS1JnQINAwI3IE1EIzADEwMCOS1JnQINAwI3IE0F9gcJGHb+EV4gDwgGIwEwASlqHxcIBPt/BwkYdv4RXiAPCAYjATABKWof
FwgEAAAAAAIAMv6RA7QFmgBTAGUAG7gAjSsAugBTACcAkCu4AFMQuAAB0LgAAS8wMQAXFhcWFRQHBiMiJyYjIgcGFRQXFhcWFxYXFhUUBxYXFhUUBwYHBiMi
JyYnJjU0NzY3NjMyFxYzMjc2NTQnJicmJyYnJicmJyY1NDcmNTQ3Njc2MwI3NjU0JyYnJiMiBxQXFhcWMwKORVouKB8gLhcxQSYcDgwmJk1SIjkbIWMSDA43
O2Rvi1deaDMqGRgkJSAJB4FHHxEPCQoSESVkMFAuNwoCZC5GP3FogAsLDB8YJSEPGwImFBYeFgWZDA5HPldOOz0KDgkHCxYgIDc6HzM5QlaZcSMwNzNgXGE6
QBkcLiZOPkdDLS8DPQsLEA0NDQgJES8fNERTcxUUll9Wa3tYTyom/FILCxEUFhINDRYYIBEMEgAAAgAyBV0C0QZ5AA8AHwC8uACNKwC6AA8ABwCQK7gADxC4
ABDQuAAHELgAF9ABugADAAsAkCu6ABMAGwCQK0EbAAYAAwAWAAMAJgADADYAAwBGAAMAVgADAGYAAwB2AAMAhgADAJYAAwCmAAMAtgADAMYAAwANXUEFANUA
AwDlAAMAAl1BBQDaABsA6gAbAAJdQRsACQAbABkAGwApABsAOQAbAEkAGwBZABsAaQAbAHkAGwCJABsAmQAbAKkAGwC5ABsAyQAbAA1dMDEAFxYVFAcGIyIn
JjU0NzYzIBcWFRQHBiMiJyY1NDc2MwEVLTIwKz9DMDUyLkEBni0yLytAQzA1My1CBngkKUZBJSIkKEFCKCQkKUZBJSIkKEFCKCQAAwAsAAAFzAWZAC4ARgBe
AWm4AI0rALgAJ0VYuAA6Lxu5ADoAKz5ZugBGAF4AkCu6ABQAIgCQK7oAAAAKAJAruAA6ELgAUtxBGwAHAFIAFwBSACcAUgA3AFIARwBSAFcAUgBnAFIAdwBS
AIcAUgCXAFIApwBSALcAUgDHAFIADV1BBQDWAFIA5gBSAAJdAboATABAAJArugAQACgAkCu6ADQAWACQK0EbAAYAEAAWABAAJgAQADYAEABGABAAVgAQAGYA
EAB2ABAAhgAQAJYAEACmABAAtgAQAMYAEAANXUEFANUAEADlABAAAl1BGwAGAEwAFgBMACYATAA2AEwARgBMAFYATABmAEwAdgBMAIYATACWAEwApgBMALYA
TADGAEwADV1BBQDVAEwA5QBMAAJdQQUA2gBYAOoAWAACXUEbAAkAWAAZAFgAKQBYADkAWABJAFgAWQBYAGkAWAB5AFgAiQBYAJkAWACpAFgAuQBYAMkAWAAN
XTAxABcWFRQHBgcGIyciBwYHBgcUFxYzMjc2MzIXFhcWFRQHBiMiJyYnJjU0NzY3NjM2FxYXFhUUBwYHBiMiJyYnJjU0NzY3NjMGBwYHBhUUFxYXFjMyNzY3
NjU0JyYnJiMDcjwqAQQIDykdTyw1Gx0CJyhMP1QEBBYVEw0NH3puf2FgNDUzN2VtlYSnpF9jY1+kp8PDp6RfY2NfpKfDlX99SUtLSX1/lZV/fUlLS0l9f5UE
owkGdhMVShwwAQsNISVDOx8gFgEqJjo5LT4MLTw7a22NgWdsPEH2Yl6ip8PDp6JfYWFfoqfDw6eiXmKrSkh7f5WVf3tISkpIe3+VlX97SEoAAwAxAfMCtAX3
ADoATQBlARq4AI0rALoAVgBlAJArugAFADIAkCu6AE0AHACQK7oAKgBFAJAruAAqELgAJtC4ACYvuAAqELgAKNC4ACgvuABWELgAVNC4AFQvuABWELgAWNC4
AFgvuABlELgAYNC4AGAvuABlELgAY9C4AGMvAbgAZi+4AEEvuABmELgAINC4ACAvuABJ3EEbAAYASQAWAEkAJgBJADYASQBGAEkAVgBJAGYASQB2AEkAhgBJ
AJYASQCmAEkAtgBJAMYASQANXUEFANUASQDlAEkAAl24AAXQuAAFL7gAQRC4AAzcuABBELgAFtC4ABYvuABJELgAJtC4ACYvuABBELgALtC4AC4vuABBELgA
PtC4AD4vuABBELgAQ9C4AEMvMDESNzY3NjMyFxYXFh8BFAcGBwYjIicmJyYjIgcGIyInJjU0NzY3NjMyFxYzMjc2NTQnJiMiBwYjIicmNQA3Njc2PQE0JyYj
IgcGFRQXFjMDIicmNTQzNjMyFxYXFhUUBwYjJyIHBiNQGC0+PUJaTVMwNQIBEgcaF0EsGyYOAwsREzVEYTo2JyQ+O0YQGBEIGA0LFBUdK0EmECwlJAFDDQ4D
AgsKEBsUFxERGMMMBQUaPDm1NhAGAwUHES8tX18uBZoSJBMTIiZGTmwhi4M3Eg8KDiIIDCA6NU9GMzAZGQICBwYKDwsMEwstLSz+aAgKDw8hIwsGBhAUJCAS
Ef4VKCA0dAEIAiYXNzEaIwEDAwAAAAACADIBbAPWBC4ALQBbAB+4AI0rALoAHwALAJAruAALELgAOdC4AB8QuABN0DAxABcWFxYVFAcGBwYjIicmJyYnJicm
NTQ3Njc2NzY3NjMyFxYXFhUUBwYHBgcGFQQXFhcWFRQHBgcGIyInJicmJyYnJjU0NzY3Njc2NzYzMhcWFxYVFAcGBwYHBhUBeBICCm0eHCUmFQsHID9pOhIJ
CAYGCSpXTygKDxswLCMlBhIpLxIdAb8SAgptHxslJhULByA/aTsRCQgFBgoqVlAoCg4cMCskJAYRKi8RHQKiEgEKZBoZJiQbHAYgRHEzDx4bIRsXFwoqUUon
CicjLi8XCgYSIigTIBkVEgEKZBoZJiQbHAYgRHEzDx4bIRsXFwoqUUonCicjLi8XCgYSIigTIBkAAQAxAbsDVwPfACsAhLgAjSsAugAkABkAkCu4ABkQuAAV
0LgAFS+4ABkQuAAX0LgAFy+4ACQQuAAi0LgAIi8BugABABEAkCu4AAEQuAAD0LgAAy+4AAEQuAAF0LgABS+4ABEQuAAN0LgADS+4ABEQuAAP0LgADy+4AAEQ
uAAp0LgAKS+4AAEQuAAr0LgAKy8wMQAVFBcWFRQHBiMiJyY1NDc2NTQnJiciJyYrASInJjU0NzY3NiEzFhcWFRQHA1MCAh8bQTcbIAQDDhEtFi29Wl4jDgoH
CyFsAUynUyIcAQLwKCVJRyMeDAsMDR8cMyUPJhAUAQEDKh48QRstAwkBLiZSERMAAAAABAAyAAAF0gWZADkAUQBpAHsB97gAjSsAuAAnRVi4AEUvG7kARQAr
Plm6AFEAaQCQK7oAOQBqAJAruABFELgAXdxBGwAHAF0AFwBdACcAXQA3AF0ARwBdAFcAXQBnAF0AdwBdAIcAXQCXAF0ApwBdALcAXQDHAF0ADV1BBQDWAF0A
5gBdAAJdAboAVwBLAJArugBvADMAkCu6AAUAdwCQK7oAPwBjAJArQRsABgBvABYAbwAmAG8ANgBvAEYAbwBWAG8AZgBvAHYAbwCGAG8AlgBvAKYAbwC2AG8A
xgBvAA1dQQUA1QBvAOUAbwACXbgAbxC4ACPQuAAjL7gAbxC4ACXQuAAlL7gAbxC4ACfQuAAnL7gAMxC4ADHQuAAxL7gAMxC4ADXQuAA1L0EbAAYAVwAWAFcA
JgBXADYAVwBGAFcAVgBXAGYAVwB2AFcAhgBXAJYAVwCmAFcAtgBXAMYAVwANXUEFANUAVwDlAFcAAl1BBQDaAGMA6gBjAAJdQRsACQBjABkAYwApAGMAOQBj
AEkAYwBZAGMAaQBjAHkAYwCJAGMAmQBjAKkAYwC5AGMAyQBjAA1duABvELgAbdC4AG0vQQUA2gB3AOoAdwACXUEbAAkAdwAZAHcAKQB3ADkAdwBJAHcAWQB3
AGkAdwB5AHcAiQB3AJkAdwCpAHcAuQB3AMkAdwANXTAxABcWFxYVFAcGBwYVFBcWFxYVFAcGBwYjIicmJyYnJiMiBwYVFBUWFQYHBiMiJyYnJicmNTQ3Njc2
MyQXFhcWFRQHBgcGIyInJicmNTQ3Njc2MwYHBgcGFRQXFhcWMzI3Njc2NTQnJicmIwIHBgcGFRQXFjMyNzY1NCcmIwMhU1gyNRkdNRYRJCo3HBomJh0nHxIt
GQsRCQcDAwEBFhU/QhYfDAwDBQkFMjRtAQynpF9jY1+kp8PDp6RfY2NfpKfDlX99SUtLSX1/lZV/fUlLS0l9f5UdCQoEAQcHEyMTEhESHwSwHiE/RGI/QUow
FA0LECM5SyUdIR8VFiAUVC4QHA0JFwwdIA43ExQEBxYVNWGIvrh2NjjpYl6ip8PDp6JfYWFfoqfDw6eiXmKrSkh7f5WVf3tISkpIe3+VlX97SEr+0Q4QJxAo
LA8NHxsoKBwfAAABADIEAgLIBSMAFwAmsQZkREAbAAABAQBXAAAAAV8CAQEAAU8AAAAXABFFAwcXK7EGAEQTIicmNTQzNjMgFxYXFhUUBwYrASIHBiNVEwkH
K2JeASlYHAkFCAsdTkqbnUsEAy8nPooBCQMtG0E8HioDBAAAAAIAMgM+AqMFmgAXACcBI7gAjSsAuAAnRVi4AAsvG7kACwAvPlm6ACcAFwCQK7gACxC4AB/c
QQUA2QAfAOkAHwACXUEbAAgAHwAYAB8AKAAfADgAHwBIAB8AWAAfAGgAHwB4AB8AiAAfAJgAHwCoAB8AuAAfAMgAHwANXQG4ACgvuAAbL7gAKBC4AAXQuAAF
L7gAI9xBGwAGACMAFgAjACYAIwA2ACMARgAjAFYAIwBmACMAdgAjAIYAIwCWACMApgAjALYAIwDGACMADV1BBQDVACMA5QAjAAJduAAA0LgAAC9BBQDaABsA
6gAbAAJdQRsACQAbABkAGwApABsAOQAbAEkAGwBZABsAaQAbAHkAGwCJABsAmQAbAKkAGwC5ABsAyQAbAA1duAAbELgAEdwwMQAnJicmNTQ3Njc2MzIXFhcW
FRQHBgcGIzY3NjU0JyYjIgcGFRQXFjMBFERIKS0vKktGUlNFSCgsLyxLR1I0Gx8eGycnHB4dGycDPyEkQkliXkdAIyEiIz9DWmRKRCUjyB0gNTghHR4hODUf
HQAAAgAx//8DWARhADEASwBDQEAMAQECAUwDAQEECAIABQEAZwACAAUHAgVpAAcHBl8JAQYGFwZOODIBAERAMks4SispIx8XFhEPCgcAMQEvCgcWKxMiJyY1
NDc2MzYzNjc2NzYzMhcWFQcXFhcWFxYVFAcGKwEiBxYdAQYHBiMiJyY1JwYjASInJiMHIicmNTQ3Njc2ITIXMhcWFQYHBiNdFwsJCg0deHECBAMlFzUyGSMB
AatDIQsHCg4jXjtKAgEnIDMxHSQBc04CcFy/vVpeIw4KBwshbAFpcngdDQoBCAsXAj4vJz47IywBkz0hCwcKDSReawIGAy0bQTweKgFlSTAXCwkLDRzRAv3D
AwQBKh87QRwtAwkBLSI7PyYwAAAAAQAyAtYCHQVxAEEAkrgAjSsAugARABsAkCu6AEEALwCQK7gAERC4AA3QuAANL7gAERC4AA/QuAAPL7gAGxC4ABnQuAAZ
L7gAGxC4AB3QAboAAwAtAJArQQUA2gAtAOoALQACXUEbAAkALQAZAC0AKQAtADkALQBJAC0AWQAtAGkALQB5AC0AiQAtAJkALQCpAC0AuQAtAMkALQANXTAx
ABcWFRQHBgcGBwYVFDMyMzYzMhcWFxYVFAcGByIjIicmJyY1NDc2NzY3Njc2NTQnIgcGBwYHBiMiJyY1NDc2NzYzAYY/RicVMBAFCQ8FDBgUIgwSCAc0H6Mr
DjQcIA8PCgseBxM2GCoXDhEKFBIIDgskIyQHGkZATwVwMDVfRkAlMhEHCgYFAQMEDhAifQUCAQoLHB43IxgaHggSMxwwGxYBDAYSEAYKJSUmEhI/JCIAAQAy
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
AgYEDBMLHhkWBQ4ZAQQnFSYYGzBaw7BcIhAPBQMKEDEzdakKAwUEBS4qJwAAAgAxAtoCWAVsABcAJwEjuACNKwC4ACdFWLgACy8buQALAC0+WboAJwAXAJAr
uAALELgAH9xBBQDZAB8A6QAfAAJdQRsACAAfABgAHwAoAB8AOAAfAEgAHwBYAB8AaAAfAHgAHwCIAB8AmAAfAKgAHwC4AB8AyAAfAA1dAbgAKC+4ABsvuAAo
ELgABdC4AAUvuAAj3EEbAAYAIwAWACMAJgAjADYAIwBGACMAVgAjAGYAIwB2ACMAhgAjAJYAIwCmACMAtgAjAMYAIwANXUEFANUAIwDlACMAAl24AADQuAAA
L0EFANoAGwDqABsAAl1BGwAJABsAGQAbACkAGwA5ABsASQAbAFkAGwBpABsAeQAbAIkAGwCZABsAqQAbALkAGwDJABsADV24ABsQuAAR3DAxEicmJyY1NDc2
NzYzMhcWFxYVFAcGBwYjNjc2NTQnJiMiBwYVFBcWM/k8PyQoKSZBPkhJPT8kJyomQj9ILRgbGhcjIxgaGRckAtslJ0hPa2dMRiYkJSVFSmJsUUopJtofIzs9
IyAgJD07Ih8AAAACADEBbAPWBC4ALQBbAB+4AI0rALoADwAjAJAruAAPELgAPdC4ACMQuABR0DAxEjU0JyYnJicmNTQ3Njc2MzIXFhcWFxYXFhUUBwYHBgcG
BwYjIicmJyY1NDc2NyQ1NCcmJyYnJjU0NzY3NjMyFxYXFhcWFxYVFAcGBwYHBgcGIyInJicmNTQ3NjfQHBIvKRIGJSMsMBsPCSlPVisJBgYIChE7aD8gBwsW
JiQcHm0KAQHRHREvKhIFJCQrMBwOCihQVioKBgUICRE7aT8gBwsVJiUcHm0KAgKiFRkgEygiEgYKFy8uIycKJ0pRKgoXFxshGx4PM3FEIAYcGyQmGRpkCgES
FRkgEygiEgYKFy8uIycKJ0pRKgoXFxshGx4PM3FEIAYcGyQmGRpkCgEAAAAAAwBjAAAE4wWPACgATACIAOW4AI0rALgAJ0VYuAByLxu5AHIAKz5ZuAAnRVi4
AHQvG7kAdAArPlm4ACdFWLgAdi8buQB2ACs+WboAXACCAJAruACCELgAgNC4AIAvuACCELgAhNABugAPABkAkCu6AFoATQCQK7oAcAB6AJAruAAPELgADdC4
AA0vuAAZELgAHNC4ABwvuABwELgAbtC4AG4vQQUA2gB6AOoAegACXUEbAAkAegAZAHoAKQB6ADkAegBJAHoAWQB6AGkAegB5AHoAiQB6AJkAegCpAHoAuQB6
AMkAegANXbgAehC4AHzQuAB8LzAxEjc2NzY3NjMyFxYXFhcWFRQHBgcGIyInJj0BNDc0JyYjIgcGIyInJjUEBwYBAgcGIyInJicmJyY9ATY3NhMANzYzMhcW
FxYXFhcWHQEANzY3NjMyFxYVBgcGBxQzMjc2NTQ3NjU0NzYzMhcWFxYXFhUUBwYHBiMiJyY3JicmJyYjIgciIyInJjVkJgIFOyZGIiQaHQQHBgULCxoSLjoX
JQQCAgYEDBMLHhkWBBcNZP7B81INHQUGICkrHB8CCYT0AS1NGCEFBRIXDxoiERf+gBMRCAlWIxMXAwkLBCcQBwkCAigXNCYUGgMDBwgYGS8ZDy8MCwEBAgMI
ChoPKy4RPBoWBQ4ZAQQnFSYYGzBaw7BcIhAPBQMKEDEzdakKAwUEBS4qJwkVmP4N/oJ9FQEEFhceIR0HDg7PAXYBz2ohAQIMBxEVExobCfxxfXMeJAsNGict
NjoRBAUMGkRFFSUMBwsPIye4yVkuDgwBARUWMS4eGgkKARgWMgAAAwBjAAAE4gWPACgATACOAYS4AI0rALgAJ0VYuABmLxu5AGYAKz5ZuAAnRVi4AGgvG7kA
aAArPlm4ACdFWLgAai8buQBqACs+WbgAJ0VYuABsLxu5AGwAKz5ZugCOAHwAkCu4AGYQuABa3EEbAAcAWgAXAFoAJwBaADcAWgBHAFoAVwBaAGcAWgB3AFoA
hwBaAJcAWgCnAFoAtwBaAMcAWgANXUEFANYAWgDmAFoAAl24AFzQuABcL7gAXtABuACPL7gAei+4AI8QuAAZ0LgAGS+4AAXQuAAFL7gAGRC4AA/cuAAN0LgA
DS+4AA8QuAAR0LgAES+4ABkQuAAc0LgAHC+4ABkQuAAe0LgAHi+4ABkQuAAg0LgAIC9BBQDaAHoA6gB6AAJdQRsACQB6ABkAegApAHoAOQB6AEkAegBZAHoA
aQB6AHkAegCJAHoAmQB6AKkAegC5AHoAyQB6AA1duAB6ELgAQ9C4AEMvuAB6ELgAUNy4AGLQuABiL7gAehC4AGjQuABoL7gAehC4AI7QuACOLzAxEjc2NzY3
NjMyFxYXFhcWFRQHBgcGIyInJj0BNDc0JyYjIgcGIyInJjUEBwYBAgcGIyInJicmJyY9ATY3NhMANzYzMhcWFxYXFhcWHQECFxYVFAcGBwYHBhUUMzIzNjMy
FxYXFhUUBwYHIiMiJyYnJjU0NzY3Njc2NzY1NCciBwYHBgcGIyInJjU0NzY3NjNkJgIFOyZGIiQaHQQHBgULCxoSLjoXJQQCAgYEDBMLHhkWBBYNZP7B81IN
HQUGICkrHB8CCYT0AS1NGCEFBRIXDxoiERcyP0YnFTAQBQkPBQwYFCIMEggHNB+jKw40HCAPDwoLHgcTNhgqFw4RChQSCA4LJCMkBxpGQE8FDhkBBCcVJhgb
MFrDsFwiEA8FAwoQMTN1qQoDBQQFLionCRWY/g3+gn0VAQQWFx4hHQcODs8BdgHPaiEBAgwHERUTGhsJ/bIwNV9FQSQyEgYLBgUBAgUOECJ9BAMBCgscHjcj
GBseBxIzHDAbFgELBxIQBgkkJScREj8kIgAAAAADAGQAAAUGBZMATQBxAK0BVbgAjSsAuAAnRVi4AJcvG7kAlwArPlm4ACdFWLgAmS8buQCZACs+WbgAJ0VY
uACbLxu5AJsAKz5ZugCBAKcAkCu6AE0APwCQK7oANwAvAJArugAjABUAkCu4AC8QuAAr0LgAKy+4AC8QuAAt0LgALS+4AKcQuACl0LgApS+4AKcQuACp0AG6
AA8AJwCQK7oAfwByAJArugCVAJ8AkCtBGwAGAA8AFgAPACYADwA2AA8ARgAPAFYADwBmAA8AdgAPAIYADwCWAA8ApgAPALYADwDGAA8ADV1BBQDVAA8A5QAP
AAJdugADACcADxESObgAAy+4ADvcuACVELgAk9C4AJMvQQUA2gCfAOoAnwACXUEbAAkAnwAZAJ8AKQCfADkAnwBJAJ8AWQCfAGkAnwB5AJ8AiQCfAJkAnwCp
AJ8AuQCfAMkAnwANXbgAnxC4AKHQuAChLzAxABcWFRQHBgcGFRQXFhcWFRQHBgcGIyInJjU0NzYzMhcWFxYzMjc2NTQnJiMiBwYjIicmNTQ3NjM2NzY1Jicm
IyIHBiMiJyY1NDc2NzYzBAcGAQIHBiMiJyYnJicmPQE2NzYTADc2MzIXFhcWFxYXFh0BADc2NzYzMhcWFQYHBgcUMzI3NjU0NzY1NDc2MzIXFhcWFxYVFAcG
BwYjIicmNyYnJicmIyIHIiMiJyY1AaA8RBwHDg4OJhUTHB41PE5eQEIeHygNFgwHJiEcEQ8UGCoIDgsEHAsJBQcQKBoXARAOFhgaEgshGhgfHTAxNANoDWT+
wfNSDR0FBiApKxwfAgmE9AEtTRghBQUSFw8aIhEX/nATEQgJViMTFwMJCwQnEAcJAgIoFzQmFBoDAwcIGBkvGQ8vDAsBAQIDCAoaDysuETwaFgWSLTNbOCwL
DxAFBgYRJiUwOzg7IycmJjsqIyMRCgMTDg0SFg4RAQEVECUYDA8CExAUFgsLDQkoKRwgHh0SEr4VmP4N/oJ9FQEEFhceIR0HDg7PAXYBz2ohAQIMBxEVExob
CfxxfXMeJAsNGictNjoRBAUMGkRFFSUMBwsPIye4yVkuDgwBARUWMS4eGgkKARgWMgAAAgAy/jsD6QO+ABMASgAPuACNKwC6AAcANQCQKzAxACcmNTQ3NjMy
FxYXFhUUBwYHBiMWFxYVFAcGBwYHBhUUFxYzMjc2NzYzMhcWFxYVFAcGBwYjIicmJyY1NDc2NzY3Nj0BNDc2NzYzAas6QT43UjcwMx0gHhwxLzVxLTMnGDor
EBkNDBUcMjQlFSUyNDEfIQ80jIKeeGVrPUMrGkVFGiwjHzU0NgJSLzVaUzArFRUnKzg6LCcWFUkZHDY0SixVPxwtGhULDB8fKhkjITIzLCIid0ZBKSpQWHk/
QSdJSihCQQUfGxkPDgAAAAAD//8AXgTEBugANwBHAGMAL7gAjSsAugBNABEAkCu6AEMAGwCQK7gAGxC4AB3QuAAdL7gAERC4ACXQuAAlLzAxABcWFxYXFhcW
FxYVFAcGBwYjIicmJyYnJicmIyIHBgcGBwYHBiMiJyYnJjU0NzYTNjc2NzY3NjMSJyYjIgcGFRQXFjMyNzY1ADc2NzYzMhcWFxYXFhUUBwYHBiMiJyYnJicm
NQLnLTocJktBRUMaBiolXE4zcBABAQcHDBkeNj0dJhUWCRcwL1ExRlEmJwYecU5UGD8zUTRZCAMnJigiARcPJSQTGf6nGBYgIRgLBzhvUScQFRMcHRgJCEZR
M2ETBRYLDiIuwqnZ0HQZFDMeGxgWZwUKLxQgDxIFBRERJFcnJQ0PICA5FhuSATbUyzsgGgkG/YoNn7YHBhkJBQkMHgPHKigcHgYuVz4gDRcbIyEXGAQoNiJD
DRsAAAAD//8AXgTEBugANwBHAGMAL7gAjSsAugBdABEAkCu6AEMAGwCQK7gAGxC4AB3QuAAdL7gAERC4ACXQuAAlLzAxABcWFxYXFhcWFxYVFAcGBwYjIicm
JyYnJicmIyIHBgcGBwYHBiMiJyYnJjU0NzYTNjc2NzY3NjMSJyYjIgcGFRQXFjMyNzY1AAcGBwYHBiMiJyYnJjU0NzY3Njc2MzIXFhcWFQLnLTocJktBRUMa
BiolXE4zcBABAQcHDBkeNj0dJhUWCRcwL1ExRlEmJwYecU5UGD8zUTRZCAMnJigiARcPJSQTGQEHE2EzUUYICRgdHBQUECdRbzgHCxghHxcYBRYLDiIuwqnZ
0HQZFDMeGxgWZwUKLxQgDxIFBRERJFcnJQ0PICA5FhuSATbUyzsgGgkG/YoNn7YHBhkJBQkMHgOMDUMiNigEGBchIxsXDSA+Vy4GHhwoKiAAAAAD//8AXgTE
BpwANwBHAHMAI7gAjSsAugBTAGsAkCu6AEMAGwCQK7gAGxC4AB3QuAAdLzAxABcWFxYXFhcWFxYVFAcGBwYjIicmJyYnJicmIyIHBgcGBwYHBiMiJyYnJjU0
NzYTNjc2NzY3NjMSJyYjIgcGFRQXFjMyNzY1AicmNTQ3Njc2NzYzMhcWFxYXFhcWFRQHBiMiJyYnJicmJyYjIgcGBwYHBiMC5y06HCZLQUVDGgYqJVxOM3AQ
AQEHBwwZHjY9HSYVFgkXMC9RMUZRJicGHnFOVBg/M1E0WQgDJyYoIgEXDyUkExnyJywCGoEJKCYvMSIoCwUQaBACJh8uIBcZBBAZEAYLBwgLBw0MBQhBBRYL
DiIuwqnZ0HQZFDMeGxgWZwUKLxQgDxIFBRERJFcnJQ0PICA5FhuSATbUyzsgGgkG/YoNn7YHBhkJBQkMHgK4DA0eBgZJpwwICAkJEgkZpzAEBBUMCQQFBxw8
JQwVHxIvLA4UAAAAAAP//wBeBMQGfgA3AEcAfgE6uACNKwC6AEsAcwCQK7oAQwAbAJArugBTAGkAkCu4ABsQuAAd0LgAHS+4AEsQuABf0LgAXy+4AGkQuAB6
0LgAei8BuAB/L7gAVy9BBQDaAFcA6gBXAAJdQRsACQBXABkAVwApAFcAOQBXAEkAVwBZAFcAaQBXAHkAVwCJAFcAmQBXAKkAVwC5AFcAyQBXAA1duAAA0LgA
AC+4AFcQuABl3LgAEdC4ABEvuABXELgAGdC4ABkvuAB/ELgAftC4AH4vuAB13LgANdC4ADUvuAB1ELgAPdC4AD0vuAB1ELgAP9C4AD8vuAB1ELgAS9C4AEsv
uABXELgAVdC4AFUvuABXELgAWdC4AFkvuABXELgAW9C4AFsvuABlELgAY9C4AGMvuABXELgAadC4AGkvuAB1ELgAc9C4AHMvMDEAFxYXFhcWFxYXFhUUBwYH
BiMiJyYnJicmJyYjIgcGBwYHBgcGIyInJicmNTQ3NhM2NzY3Njc2MxInJiMiBwYVFBcWMzI3NjUANzYzMhcWFxYXFjMyNzY1NCcmNTQ3NjMyFxYXFhUUBwYj
IicmJyYnJicmIyIVFxQHBiMiJyY1AuctOhwmS0FFQxoGKiVcTjNwEAEBBwcMGR42PR0mFRYJFzAvUTFGUSYnBh5xTlQYPzNRNFkIAycmKCIBFw8lJBMZ/rky
L1BAKRgbDAYJCQ4JBwEBHRkkIRYaAgItMlssIyAdBQ0OBwsGDgESFDE1FRAFFgsOIi7CqdnQdBkUMx4bGBZnBQovFCAPEgUFEREkVyclDQ8gIDkWG5IBNtTL
OyAaCQb9ig2ftgcGGQkFCQweA4YzLyEULBQGCxgTEQQEAwQYDw0LDBYTE145PxQRIwcRFAcMMRgcDhAfGTMABP//AF4ExAZpADcARwBXAGcA0LgAjSsAugBD
ABsAkCu6AFcATwCQK7gAGxC4AB3QuAAdL7gAVxC4AFjQuABPELgAX9ABugBLAFMAkCu6AFsAYwCQK0EbAAYASwAWAEsAJgBLADYASwBGAEsAVgBLAGYASwB2
AEsAhgBLAJYASwCmAEsAtgBLAMYASwANXUEFANUASwDlAEsAAl1BBQDaAGMA6gBjAAJdQRsACQBjABkAYwApAGMAOQBjAEkAYwBZAGMAaQBjAHkAYwCJAGMA
mQBjAKkAYwC5AGMAyQBjAA1dMDEAFxYXFhcWFxYXFhUUBwYHBiMiJyYnJicmJyYjIgcGBwYHBgcGIyInJicmNTQ3NhM2NzY3Njc2MxInJiMiBwYVFBcWMzI3
NjUCFxYVFAcGIyInJjU0NzYzIBcWFRQHBiMiJyY1NDc2MwLnLTocJktBRUMaBiolXE4zcBABAQcHDBkeNj0dJhUWCRcwL1ExRlEmJwYecU5UGD8zUTRZCAMn
JigiARcPJSQTGZUtMjArP0MwNTIuQQGeLTIvK0BDMDUzLUIFFgsOIi7CqdnQdBkUMx4bGBZnBQovFCAPEgUFEREkVyclDQ8gIDkWG5IBNtTLOyAaCQb9ig2f
tgcGGQkFCQweA9MkKUZBJSIkKEFCKCQkKUZBJSIkKEFCKCQAAAAABP//AF4ExAbaADcARwBbAGsAprgAjSsAugBbAF8AkCu6AEMAGwCQK7oAZwBPAJAruAAb
ELgAHdC4AB0vAbgAbC+4AGsvuABL3LgAA9C4AAMvuABsELgAVdC4AFUvuABj3EEbAAYAYwAWAGMAJgBjADYAYwBGAGMAVgBjAGYAYwB2AGMAhgBjAJYAYwCm
AGMAtgBjAMYAYwANXUEFANUAYwDlAGMAAl24AB3QuABVELgAI9C4ACMvMDEAFxYXFhcWFxYXFhUUBwYHBiMiJyYnJicmJyYjIgcGBwYHBgcGIyInJicmNTQ3
NhM2NzY3Njc2MxInJiMiBwYVFBcWMzI3NjUSFxYXFAcGIyInJicmNTQ3Njc2MxYnJiMiBwYVFBcWMzI3NjUC5y06HCZLQUVDGgYqJVxOM3AQAQEHBwwZHjY9
HSYVFgkXMC9RMUZRJicGHnFOVBg/M1E0WQgDJyYoIgEXDyUkExk1P0MBQzxZOzU3ICMhHzUyO0IWExwdExYXFRwcEhUFFgsOIi7CqdnQdBkUMx4bGBZnBQov
FCAPEgUFEREkVyclDQ8gIDkWG5IBNtTLOyAaCQb9ig2ftgcGGQkFCQweBEQ0OWFbNC8XFysuPT8wKxgWoRYUExUkIxYTEhQjAAL//wA+BsAFVgAPAIMAI7gA
jSsAugBDAIMAkCu6AAsAGwCQK7gAGxC4AB3QuAAdLzAxACcmIyIHBhUUFxYzMjc2NQAnJicmJyYnJicmIyIHBgcGBwYHBiMiJyYnJjU0NzYTNjc2NzY3NjMy
FxYXNjc2NzY3NjMyFxYXFhUUBwYHBgcGByIHIgcGFRQXFjM2NzYzMhcWFRQHBgcGBwYHBhUUFxYzMjc2NzYzMhcWFxYVFAcGBwYjAqYDJyYoIgEXDyUkExkB
FCVtEAEBBwcMGR42PR0mFRYJFzAvUTFGUSYnBh5xTlQYPzNRNFlCKzYeCQ0rRy1UldE5IzIRHRIZPUSKNRoGCx8LCgkLGEgrGBgpGRcMDRcpPk8TFwYJFRVX
SCY/KiofGw8NW2a2xHkCoA2ftgcGGQkFCQwe/aofAmUFCi8UIA8SBQURESRXJyUNDyAgORYbkgE21Ms7IBoJBgkLGwwLIxILCA8KDyZFWEYnNggJCgQCAQkJ
Ix0MDAMNBy8qNyYaHQQICw4ICBgiEBQQDgUKLSU/NjR5FRgWGAAAAQAT/kQDqgUhAFsBIrgAjSsAugBLAD0AkCu6ADIAUwCQK7gAUxC4AFXQuABVL7gAUxC4
AFfQuABXLwG4AFwvuABPL7gAXBC4AADQuAAAL0EFANoATwDqAE8AAl1BGwAJAE8AGQBPACkATwA5AE8ASQBPAFkATwBpAE8AeQBPAIkATwCZAE8AqQBPALkA
TwDJAE8ADV24AE8QuAA33LgAD9C4AA8vuAA3ELgAEdC4ABEvuAAAELgAGtC4ABovuAAAELgAMNy4AB7QuAAeL7gAMBC4ACzQuAAsL7gAMBC4AC7QuAAuL7gA
MBC4ADLQuAAyL7gATxC4ADPQuAAzL7gAABC4AD/QuAA/L7gAABC4AEXQuABFL7gAMBC4AE3QuABNL7gAMBC4AFHQuABRLzAxBDcmJyY1NDc2NzYzMhcWFRQH
BisBIgcGBwYVFBcWMzI3NjMyFxYXFhUUBwYHBgcGFRQ7ATIXFhUUBwYHBiMiJyY1NDc2NzYzMhcWMzI3NjU0JyYjIgcGIyInJjUBpBDCbnBFSIeRx0pPOQ0U
OydoPEkjJzM1ZlNwBgUhGxITFCmWiAECAg0QZzgyIyRARlhESSUNDBMUEwUFMCcgExIVFykJExIIHw4RFGAzoaXwq4qQUFYMCJ51NFMPEi0xV04qKh0CPCdQ
UztTDzcEDQ4OCww1MEw/Oz4lKBgNOCAlIxgZAxMMDBARDA0BAgwOIgAAAAIAPgA+A74HbABXAHMAD7gAjSsAugBdAEkAkCswMRI3Njc2NzY3NjMyFxYXFhUU
BwYHBgcGByIHIgcGFRQXFjM2NzYzMhcWFRQHBgcGBwYHBhUUFxYzMjc2NzYzMhcWFxYVFAcGBwYjIicmJwIRNDc2NTQnJjUSNzY3NjMyFxYXFhcWFRQHBgcG
IyInJicmJyY1QAkMHSxHLVSV0TkjMhAeEhk+RIk1GgYLHwsLCgoYSSsYGCkZFwwNGCk9UBIYBwgWFVdIJUAqKh8bDw1bZ7XEeVAmKwkhAwEBAY4YFiAhGAsH
OG9RJxAVExwdGAkIRlEzYRMEpB0kGSMSCwgPCg8mRVhGJzYICQoEAgEJCSMdDAwDDQcvKjcmGh0ECAsOCAgYIhAUEA4FCi0lPzY0eRUYFhgfI1sBQAEoezQX
GQ4cHQ8CZyooHB4GLlc+IA0XGyMhFxgEKDYiQw0bAAIAPgA+A74HbABXAHMAD7gAjSsAugBtAEkAkCswMRI3Njc2NzY3NjMyFxYXFhUUBwYHBgcGByIHIgcG
FRQXFjM2NzYzMhcWFRQHBgcGBwYHBhUUFxYzMjc2NzYzMhcWFxYVFAcGBwYjIicmJwIRNDc2NTQnJjUABwYHBgcGIyInJicmNTQ3Njc2NzYzMhcWFxYVQAkM
HSxHLVSV0TkjMhAeEhk+RIk1GgYLHwsLCgoYSSsYGCkZFwwNGCk9UBIYBwgWFVdIJUAqKh8bDw1bZ7XEeVAmKwkhAwEBAQLuE2EzUUYICRgdHBQUECdRbzgH
CxghHxcYBKQdJBkjEgsIDwoPJkVYRic2CAkKBAIBCQkjHQwMAw0HLyo3JhodBAgLDggIGCIQFBAOBQotJT82NHkVGBYYHyNbAUABKHs0FxkOHB0PAiwNQyI2
KAQYFyEjGxcNID5XLgYeHCgqIAAAAAACAD4APgO+ByAAVwCDAA+4AI0rALoAYwB7AJArMDESNzY3Njc2NzYzMhcWFxYVFAcGBwYHBgciByIHBhUUFxYzNjc2
MzIXFhUUBwYHBgcGBwYVFBcWMzI3Njc2MzIXFhcWFRQHBgcGIyInJicCETQ3NjU0JyY1EicmNTQ3Njc2NzYzMhcWFxYXFhcWFRQHBiMiJyYnJicmJyYjIgcG
BwYHBiNACQwdLEctVJXROSMyEB4SGT5EiTUaBgsfCwsKChhJKxgYKRkXDA0YKT1QEhgHCBYVV0glQCoqHxsPDVtntcR5UCYrCSEDAQEB9ScsAhqBCSgmLzEi
KAsFEGgQAiYfLiAXGQQQGRAGCwcICwcNDAUIQQSkHSQZIxILCA8KDyZFWEYnNggJCgQCAQkJIx0MDAMNBy8qNyYaHQQICw4ICBgiEBQQDgUKLSU/NjR5FRgW
GB8jWwFAASh7NBcZDhwdDwFYDA0eBgZJpwwICAkJEgkZpzAEBBUMCQQFBxw8JQwVHxIvLA4UAAMAPgA+A74G7QBXAGcAdwC8uACNKwC6AGcAXwCQK7gAZxC4
AGjQuABfELgAb9ABugBbAGMAkCu6AGsAcwCQK0EbAAYAWwAWAFsAJgBbADYAWwBGAFsAVgBbAGYAWwB2AFsAhgBbAJYAWwCmAFsAtgBbAMYAWwANXUEFANUA
WwDlAFsAAl1BBQDaAHMA6gBzAAJdQRsACQBzABkAcwApAHMAOQBzAEkAcwBZAHMAaQBzAHkAcwCJAHMAmQBzAKkAcwC5AHMAyQBzAA1dMDESNzY3Njc2NzYz
MhcWFxYVFAcGBwYHBgciByIHBhUUFxYzNjc2MzIXFhUUBwYHBgcGBwYVFBcWMzI3Njc2MzIXFhcWFRQHBgcGIyInJicCETQ3NjU0JyY1ABcWFRQHBiMiJyY1
NDc2MyAXFhUUBwYjIicmNTQ3NjNACQwdLEctVJXROSMyEB4SGT5EiTUaBgsfCwsKChhJKxgYKRkXDA0YKT1QEhgHCBYVV0glQCoqHxsPDVtntcR5UCYrCSED
AQEBAVItMjArP0MwNTIuQQGeLTIvK0BDMDUzLUIEpB0kGSMSCwgPCg8mRVhGJzYICQoEAgEJCSMdDAwDDQcvKjcmGh0ECAsOCAgYIhAUEA4FCi0lPzY0eRUY
FhgfI1sBQAEoezQXGQ4cHQ8CcyQpRkElIiQoQUIoJCQpRkElIiQoQUIoJAAAAAAC//4AZgIPBvQAIQA9ADC4AI0rALoAJwAdAJArAboAFQA9AJAruAAVELgA
EdC4ABEvuAAVELgAE9C4ABMvMDESNTQTNjc2NzY3NjMyFxYXFhcWFxYVEAcGBwYHBiMiJyYnAjc2NzYzMhcWFxYXFhUUBwYHBiMiJyYnJicmNVAYBAEDJR86
JkRAHSMREAcHBAMPBRQWIT1EXzVFA1MYFiAhGAsHOG9RJxAVExwdGAkIRlEzYRMBFj3KAgxTIDshGgoGCQofHkFDjYma/rRzJBsdChIZIUsFfCooHB4GLlc+
IA0XGyMhFxgEKDYiQw0bAAACAFAAZgJfBvQAIQA9ACS4AI0rALoANwAdAJArAboAIgABAJAruAABELgAIdC4ACEvMDESNTQTNjc2NzY3NjMyFxYXFhcWFxYV
EAcGBwYHBiMiJyYnAAcGBwYHBiMiJyYnJjU0NzY3Njc2MzIXFhcWFVAYBAEDJR86JkRAHSMREAcHBAMPBRQWIT1EXzVFAwINE2EzUUYICRgdHBQUECdRbzgH
CxghHxcYARY9ygIMUyA7IRoKBgkKHx5BQ42Jmv60cyQbHQoSGSFLBUENQyI2KAQYFyEjGxcNID5XLgYeHCgqIAACABMAZgJLBqgAIQBNAF64AI0rALoALQBF
AJArAboANwAlAJArQRsABgA3ABYANwAmADcANgA3AEYANwBWADcAZgA3AHYANwCGADcAlgA3AKYANwC2ADcAxgA3AA1dQQUA1QA3AOUANwACXTAxEjU0EzY3
Njc2NzYzMhcWFxYXFhcWFRAHBgcGBwYjIicmJxInJjU0NzY3Njc2MzIXFhcWFxYXFhUUBwYjIicmJyYnJicmIyIHBgcGBwYjUBgEAQMlHzomREAdIxEQBwcE
Aw8FFBYhPURfNUUDFCcsAhqBCSgmLzEiKAsFEGgQAiYfLiAXGQQQGRAGCwcICwcNDAUIQQEWPcoCDFMgOyEaCgYJCh8eQUONiZr+tHMkGx0KEhkhSwRtDA0e
BgZJpwwICAkJEgkZpzAEBBUMCQQFBxw8JQwVHxIvLA4UAAAAAAP/4ABmAn8GdQAhADEAQQB+uACNKwC6ADEAKQCQK7gAMRC4ADLQuAApELgAOdABugA1AC0A
kCu4AC0QuAAl3EEbAAYANQAWADUAJgA1ADYANQBGADUAVgA1AGYANQB2ADUAhgA1AJYANQCmADUAtgA1AMYANQANXUEFANUANQDlADUAAl24ADUQuAA93DAx
EjU0EzY3Njc2NzYzMhcWFxYXFhcWFRAHBgcGBwYjIicmJxIXFhUUBwYjIicmNTQ3NjMgFxYVFAcGIyInJjU0NzYzUBgEAQMlHzomREAdIxEQBwcEAw8FFBYh
PURfNUUDcS0yMCs/QzA1Mi5BAZ4tMi8rQEMwNTMtQgEWPcoCDFMgOyEaCgYJCh8eQUONiZr+tHMkGx0KEhkhSwWIJClGQSUiJChBQigkJClGQSUiJChBQigk
AAIAQf/+BOgFgwAoAEYAPEA5BggCAwkHAgIEAwJpAAUFAGEAAAASTQAEBAFhAAEBFwFOKSkAAClGKUU+PDk3Ly0AKAAnRyooCgcZKwE1NDc2NzY3NjMyFxYX
FhUUBwYHBiMiJyYnJicmAwYjJyInJjU0NzY3BRUUFxYzMjc2NzY1NCcmIyIHBgcWFxYXFhUUBwYjAUQGAykgUE5IypKGR0NKTYqYxlQmPyEpBhAIY0gwFwsJ
Cg0dAjocFxwtIh0RDyAkPyYXFgVZLCELBwoOIwNXX7t+RB4YDQ1iWp6UsrymrmVvBgkgJUmxARsCASchNDEdJQHrBjIeGSslPjczWzxEIiA5AgMDJRc3Mhkj
AAAAAgBFABAExgcCAE8AhgD6uACNKwC6AFMAewCQK7oAWwBxAJAruABTELgAZ9C4AGcvuABxELgAgtC4AIIvAbgAhy+4AF8vuACHELgAhtC4AIYvuAB93LgA
D9C4AA8vuAB9ELgAOdC4ADkvuAB9ELgAU9C4AFMvQQUA2gBfAOoAXwACXUEbAAkAXwAZAF8AKQBfADkAXwBJAF8AWQBfAGkAXwB5AF8AiQBfAJkAXwCpAF8A
uQBfAMkAXwANXbgAXxC4AF3QuABdL7gAXxC4AGHQuABhL7gAXxC4AGPQuABjL7gAXxC4AG3cuABr0LgAay+4AF8QuABx0LgAcS+4AH0QuAB70LgAey8wMTY1
EBM0NTY3Njc2MzIXFhcWFxYXFhcWMzI3NjU0JyY1NDc2NzYzMhcWFxYXFhUQAwYHBiMiJyYnAicmIyIVFBcWFRQHBgcGIycjIicmJyYnADc2MzIXFhcWFxYz
Mjc2NTQnJjU0NzYzMhcWFxYVFAcGIyInJicmJyYnJiMiFRcUBwYjIicmNUUMAiAdOi1QTSwxHyAXBhA5ITsZCwQEAQIBAT8va0wpLhUVAQIYCC4xaUosPBal
Th0PFQcHFRMpH0E1JS8ZIxQWAwEaMi9QQCkYGwwGCQkOCQcBAR0ZJCEWGgICLTJbLCMgHQUNDgcLBg4BEhQxNRUQ++oBBAHnCgRNKSUPCwsMHyA9DiucTIcZ
FTQqXGc0KCNCGRMLDB8gPJuG/h7+82g4OQwQKAEsoTthLHR9MkolIQwJAQUIFxoyBh4zLyEULBQGCxgTEQQEAwQYDw0LDBYTE145PxQRIwcRFAcMMRgcDhAf
GTMAAAADAB8AYwSeBwQAFwAtAEkAD7gAjSsAugAzAAAAkCswMSQnJicmNTQ3Njc2MzIXFhcWFRQHBgcGIxI3NjU0JyYnJiMiBwYHBhUUFxYXFjMANzY3NjMy
FxYXFhcWFRQHBgcGIyInJicmJyY1Ab99hUtTVk+JgZeZf4RLUVdQi4OXaD4+HhsvLTQ2LzEdHx0aLy02/tIYFiAhGAsHOG9RJxAVExwdGAkIRlEzYRNjRUmH
lMnAkIJIQ0RHgIu4ypiKTUgBl0FEbko3MhsZGxw0Ok1INzMcGgR+KigcHgYuVz4gDRcbIyEXGAQoNiJDDRsAAAADAB8AYwSeBwQAFwAtAEkAD7gAjSsAugBD
ABcAkCswMSQnJicmNTQ3Njc2MzIXFhcWFRQHBgcGIxI3NjU0JyYnJiMiBwYHBhUUFxYXFjMABwYHBgcGIyInJicmNTQ3Njc2NzYzMhcWFxYVAb99hUtTVk+J
gZeZf4RLUVdQi4OXaD4+HhsvLTQ2LzEdHx0aLy02ATITYTNRRggJGB0cFBQQJ1FvOAcLGCEfFxhjRUmHlMnAkIJIQ0RHgIu4ypiKTUgBl0FEbko3MhsZGxw0
Ok1INzMcGgRDDUMiNigEGBchIxsXDSA+Vy4GHhwoKiAAAAADAB8AYwSeBrgAFwAtAFkAD7gAjSsAugA5AFEAkCswMSQnJicmNTQ3Njc2MzIXFhcWFRQHBgcG
IxI3NjU0JyYnJiMiBwYHBhUUFxYXFjMCJyY1NDc2NzY3NjMyFxYXFhcWFxYVFAcGIyInJicmJyYnJiMiBwYHBgcGIwG/fYVLU1ZPiYGXmX+ES1FXUIuDl2g+
Ph4bLy00Ni8xHR8dGi8tNscnLAIagQkoJi8xIigLBRBoEAImHy4gFxkEEBkQBgsHCAsHDQwFCEFjRUmHlMnAkIJIQ0RHgIu4ypiKTUgBl0FEbko3MhsZGxw0
Ok1INzMcGgNvDA0eBgZJpwwICAkJEgkZpzAEBBUMCQQFBxw8JQwVHxIvLA4UAAAAAAMAHwBjBJ4GmgAXAC0AZAEeuACNKwC6ADEAWQCQK7oAOQBPAJAruAAx
ELgARdC4AEUvuABPELgAYNC4AGAvAbgAZS+4AD0vuABlELgAZNC4AGQvuAAB0LgAAS+4AGQQuAAJ0LgACS9BBQDaAD0A6gA9AAJdQRsACQA9ABkAPQApAD0A
OQA9AEkAPQBZAD0AaQA9AHkAPQCJAD0AmQA9AKkAPQC5AD0AyQA9AA1duAA9ELgAS9y4AA3QuAANL7gAPRC4AB/QuAAfL7gAZBC4AFvcuAAr0LgAKy+4AFsQ
uAAx0LgAMS+4AD0QuAA70LgAOy+4AD0QuAA/0LgAPy+4AD0QuABB0LgAQS+4AEsQuABJ0LgASS+4AD0QuABP0LgATy+4AFsQuABZ0LgAWS8wMSQnJicmNTQ3
Njc2MzIXFhcWFRQHBgcGIxI3NjU0JyYnJiMiBwYHBhUUFxYXFjMANzYzMhcWFxYXFjMyNzY1NCcmNTQ3NjMyFxYXFhUUBwYjIicmJyYnJicmIyIVFxQHBiMi
JyY1Ab99hUtTVk+JgZeZf4RLUVdQi4OXaD4+HhsvLTQ2LzEdHx0aLy02/uQyL1BAKRgbDAYJCQ4JBwEBHRkkIRYaAgItMlssIyAdBQ0OBwsGDgESFDE1FRBj
RUmHlMnAkIJIQ0RHgIu4ypiKTUgBl0FEbko3MhsZGxw0Ok1INzMcGgQ9My8hFCwUBgsYExEEBAMEGA8NCwwWExNeOT8UESMHERQHDDEYHA4QHxkzAAQAHwBj
BJ4GhQAXAC0APQBNALy4AI0rALoAPQA1AJAruAA9ELgAPtC4ADUQuABF0AG6ADEAOQCQK7oAQQBJAJArQRsABgAxABYAMQAmADEANgAxAEYAMQBWADEAZgAx
AHYAMQCGADEAlgAxAKYAMQC2ADEAxgAxAA1dQQUA1QAxAOUAMQACXUEFANoASQDqAEkAAl1BGwAJAEkAGQBJACkASQA5AEkASQBJAFkASQBpAEkAeQBJAIkA
SQCZAEkAqQBJALkASQDJAEkADV0wMSQnJicmNTQ3Njc2MzIXFhcWFRQHBgcGIxI3NjU0JyYnJiMiBwYHBhUUFxYXFjMCFxYVFAcGIyInJjU0NzYzIBcWFRQH
BiMiJyY1NDc2MwG/fYVLU1ZPiYGXmX+ES1FXUIuDl2g+Ph4bLy00Ni8xHR8dGi8tNmotMjArP0MwNTIuQQGeLTIvK0BDMDUzLUJjRUmHlMnAkIJIQ0RHgIu4
ypiKTUgBl0FEbko3MhsZGxw0Ok1INzMcGgSKJClGQSUiJChBQigkJClGQSUiJChBQigkAAAAAAEAMgFoAv8EMgA4ABu4AI0rALoACQAnAJAruAAnELgAL9C4
AC8vMDESJyY1NDc2NzYzMhcWFzY3Njc2MzIXFhcWFRQHBgcWFxYVFAcGBwYjIicmJwYHBiMiJyYnJjU0PwF7QwYlIywwGw8JVlAFEDcfNxMUGBAbNRE8UXcr
CxcPIkMmEg5BX10/BwsWJiQcHguTAyBEBgkYLy0kJglUUQUROBwxEgsbNSETEDtTejQMDxYfEyJED0JdXz8HHBwjJhkQC5QAAAAAAwAf//0EngWZADIAPABE
ADe4AI0rALoAKgARAJArugA0ABEAKhESOboAOAARACoREjm6AD4AEQAqERI5ugBEABEAKhESOTAxAAcWFxYVFAcGBwYjIicGBwYjIicmJyY1ND8BJicmNTQ3
Njc2MzIXNjc2MzIXFhcWFRQHAicGBwYHNjc2NSQ3BgcGFRQXA7YKcD5DV1CLg5cjIw8OCy8kLS4eIgQYcD5EVk+JgZcsKxEKFC0bNisWHQeLFB49FwxBKCn+
xTpDKS4WBO0bTHmCp8qYik1IBCkiHw8QGBweDA1AToCLtcCQgkhDBicYLRQQERgiEBT+JTFQp0AgFTw/WUmXFDlAXj8yAAAAAAIALABtBE0G5AA7AFcAD7gA
jSsAugBBAA0AkCswMQAXFhcWFRQHBgcGBwYjICcmERI3Njc2MzIXMjMWFxYXFhUUBwYVFBcWFxYzMjc2NzY1NCcmNTQ3Njc2MwA3Njc2MzIXFhcWFxYVFAcG
BwYjIicmJyYnJjUDyjYzBBUMDT5Ba3WY/tyGZgEdDywjRBIcBAZJGywTFQcJBAUWHTIqFwwJCwMCBAdAMWT9lhgWICEYCwc4b1EnEBUTHB0YCQhGUTNhEwUS
GRgkwMiOcHxmajxBzp4BAwFMdT4YEwIDBggYGjY5gJxRPzE2JC4zHDZIZyxZVipAL0ocFgFGKigcHgYuVz4gDRcbIyEXGAQoNiJDDRsAAAIALABtBE0G5AA7
AFcAD7gAjSsAugBRAA0AkCswMQAXFhcWFRQHBgcGBwYjICcmERI3Njc2MzIXMjMWFxYXFhUUBwYVFBcWFxYzMjc2NzY1NCcmNTQ3Njc2MwIHBgcGBwYjIicm
JyY1NDc2NzY3NjMyFxYXFhUDyjYzBBUMDT5Ba3WY/tyGZgEdDywjRBIcBAZJGywTFQcJBAUWHTIqFwwJCwMCBAdAMWQKE2EzUUYICRgdHBQUECdRbzgHCxgh
HxcYBRIZGCTAyI5wfGZqPEHOngEDAUx1PhgTAgMGCBgaNjmAnFE/MTYkLjMcNkhnLFlWKkAvShwWAQsNQyI2KAQYFyEjGxcNID5XLgYeHCgqIAAAAAIALABt
BE0GmAA7AGcAD7gAjSsAugBHAF8AkCswMQAXFhcWFRQHBgcGBwYjICcmERI3Njc2MzIXMjMWFxYXFhUUBwYVFBcWFxYzMjc2NzY1NCcmNTQ3Njc2MyQnJjU0
NzY3Njc2MzIXFhcWFxYXFhUUBwYjIicmJyYnJicmIyIHBgcGBwYjA8o2MwQVDA0+QWt1mP7chmYBHQ8sI0QSHAQGSRssExUHCQQFFh0yKhcMCQsDAgQHQDFk
/f0nLAIagQkoJi8xIigLBRBoEAImHy4gFxkEEBkQBgsHCAsHDQwFCEEFEhkYJMDIjnB8Zmo8Qc6eAQMBTHU+GBMCAwYIGBo2OYCcUT8xNiQuMxw2SGcsWVYq
QC9KHBY3DA0eBgZJpwwICAkJEgkZpzAEBBUMCQQFBxw8JQwVHxIvLA4UAAAAAwAsAG0ETQZlADsASwBbALy4AI0rALoASwBDAJAruABLELgATNC4AEMQuABT
0AG6AD8ARwCQK7oATwBXAJArQRsABgA/ABYAPwAmAD8ANgA/AEYAPwBWAD8AZgA/AHYAPwCGAD8AlgA/AKYAPwC2AD8AxgA/AA1dQQUA1QA/AOUAPwACXUEF
ANoAVwDqAFcAAl1BGwAJAFcAGQBXACkAVwA5AFcASQBXAFkAVwBpAFcAeQBXAIkAVwCZAFcAqQBXALkAVwDJAFcADV0wMQAXFhcWFRQHBgcGBwYjICcmERI3
Njc2MzIXMjMWFxYXFhUUBwYVFBcWFxYzMjc2NzY1NCcmNTQ3Njc2MwAXFhUUBwYjIicmNTQ3NjMgFxYVFAcGIyInJjU0NzYzA8o2MwQVDA0+QWt1mP7chmYB
HQ8sI0QSHAQGSRssExUHCQQFFh0yKhcMCQsDAgQHQDFk/lotMjArP0MwNTIuQQGeLTIvK0BDMDUzLUIFEhkYJMDIjnB8Zmo8Qc6eAQMBTHU+GBMCAwYIGBo2
OYCcUT8xNiQuMxw2SGcsWVYqQC9KHBYBUiQpRkElIiQoQUIoJCQpRkElIiQoQUIoJAAAAv/aAC0D3gdsAEgAZAAjuACNKwC6AF4AMACQK7gAMBC4ADLQuAAw
ELgANNC4ADQvMDEAFxYXFhcWFxYzMjc2NzY3Njc2NzYzMhcWFRQHBgcGBwYHBgcGFRQXFhUHBgcGBwYjIiMmJyYnJicmJyY1JicmJyYnJjU0NzYzAAcGBwYH
BiMiJyYnJjU0NzY3Njc2MzIXFhcWFQEvHSQICRQZDhgXEhAJEg8JEBAMMiU8YjpDARcuHEA/HgwFBggLAQIWFCofPQMGXiExFRYCAQIFAS1XVGYdA1tDggIR
E2EzUUYICRgdHBQUECdRbzgHCxghHxcYBY4KDR8jXnwwUTYgXFAlPyMZCggSFCgEBXd+TJKQTyEaHCMpTWZKKD8hHQsIAQQHGBk5Iz+NZThQm7Lbcw0MNhUQ
ARcNQyI2KAQYFyEjGxcNID5XLgYeHCgqIAAAAgA2//8D+Qb2ADgASgApuACNKwC4ACdFWLgAIS8buQAhACs+WbgAJ0VYuAAjLxu5ACMAKz5ZMDEAFRQVBhcW
MxYXFhcWFRQHBgcGBwYHIgcGFRQXFhUGBwYHBiMiJyYnAgMCETQ3Njc2MzIXFhcVFAcSBwYVFBcWFxYzMjc2NTQnJiMBzAEJCSqqdmo2MjIzVltvCxQjERMF
CAEYFzgqaEQkMQYeFhgmHzouPEwuNwEDIQ0OBgEJChUyIh8aHDAGIBoFCTwTEwpHQW1len10dkpQCQEBCQsmEjJcPEcgHwoHEhc8ARsBygHcAWMrGhcKCBAS
Jw8cMf4SExMyTXQpFBg8OE1HMDYAAQBJ//UFLQWkAGEAaLgAjSsAuAAAL7gAJ0VYuAAVLxu5ABUAKz5ZuAAnRVi4ABcvG7kAFwArPlm4ACdFWLgATy8buQBP
ACs+WbgAJ0VYuABRLxu5AFEAKz5ZuAAnRVi4AFMvG7kAUwArPlm6AGEAPwCQKzAxABcWFxYVFAcGFRQXFhcWFRQHBgcGIyInJicmNTQ3Njc2MzIXFhcyNzY1
NCcmJyYnJicmNTQ3Njc2NzY1NCcmIyIHBhUWFxYXFhUUBwYHBgcGIyInJicmJyY1NDc2NzY3NjMCt29wQ0dCEIZnOzcwM19pkEFAVTI/ExMfISYVLzgdGxsh
FRBDZE8wIR4YDyQXCA4kJSorHyIDEQwFCAQFGBYxIldEISoHDAoNBwlLRHFofAWkKChFSlppchwaTTwvYFtrY1RZMzgOEicwTC4tLxwfEhUBCQsRDw8LJDct
HDUzKT8wGygZDhUXLigqJilAYsmJSnxvQjc+HRoIBhUZQ26x4LiCYo9jWS4qAAAAAAMAJAAvA/IG+ABEAFcAcwAvuACNKwC6AEUAGgCQK7oAMABPAJAruAAw
ELgALNC4ACwvuAAwELgALtC4AC4vMDESNzY3NjMyFxYXFhcVFAcGBwYHBiMiJyYnJiMiBwYHBiMiJyYnJjU0NzY3NjMyFxYzMjc2NTQnJiMiBwYHBiMiJyYn
JjUANzY3Nj0BNCcmIyIHBhUUFxYzADc2NzYzMhcWFxYXFhUUBwYHBiMiJyYnJicmNVMkRV1cZIl0fkhRBBoHExMmIUNEKTkVBREMEg4KUWdiSkUmJTs2X1pq
FyQaDCUTER4fLSsuGy86GCwrKBkZAekUFQQDEBAYKR4jGxgl/oYYFiAhGAsHOG9RJxAVExwdGAkIRlEzYRMERR87ICA6PnWCtDbo2z8fIAsKERc5DAYFBzUt
KUpHVXRWTyspBAILChAZExMKBg8SJCE1NDH9Vw8QGRg3PBELChsiOzUfHQUKKigcHgYuVz4gDRcbIyEXGAQoNiJDDRsAAwAkAC8D8gb4AEQAVwBzAC+4AI0r
ALoARQAaAJArugAwAE8AkCu4ADAQuAAs0LgALC+4ADAQuAAu0LgALi8wMRI3Njc2MzIXFhcWFxUUBwYHBgcGIyInJicmIyIHBgcGIyInJicmNTQ3Njc2MzIX
FjMyNzY1NCcmIyIHBgcGIyInJicmNQA3Njc2PQE0JyYjIgcGFRQXFjMSBwYHBgcGIyInJicmNTQ3Njc2NzYzMhcWFxYVUyRFXVxkiXR+SFEEGgcTEyYhQ0Qp
ORUFEQwSDgpRZ2JKRSYlOzZfWmoXJBoMJRMRHh8tKy4bLzoYLCsoGRkB6RQVBAMQEBgpHiMbGCXmE2EzUUYICRgdHBQUECdRbzgHCxghHxcYBEUfOyAgOj51
grQ26Ns/HyALChEXOQwGBQc1LSlKR1V0Vk8rKQQCCwoQGRMTCgYPEiQhNTQx/VcPEBkYNzwRCwobIjs1Hx0Ezw1DIjYoBBgXISMbFw0gPlcuBh4cKCogAAAD
ACQALwPyBqwARABXAIMAN7gAjSsAugBFABoAkCu6AGMAewCQK7oAMABPAJAruAAwELgALNC4ACwvuAAwELgALtC4AC4vMDESNzY3NjMyFxYXFhcVFAcGBwYH
BiMiJyYnJiMiBwYHBiMiJyYnJjU0NzY3NjMyFxYzMjc2NTQnJiMiBwYHBiMiJyYnJjUANzY3Nj0BNCcmIyIHBhUUFxYzACcmNTQ3Njc2NzYzMhcWFxYXFhcW
FRQHBiMiJyYnJicmJyYjIgcGBwYHBiNTJEVdXGSJdH5IUQQaBxMTJiFDRCk5FQURDBIOClFnYkpFJiU7Nl9aahckGgwlExEeHy0rLhsvOhgsKygZGQHpFBUE
AxAQGCkeIxsYJf7tJywCGoEJKCYvMSIoCwUQaBACJh8uIBcZBBAZEAYLBwgLBw0MBQhBBEUfOyAgOj51grQ26Ns/HyALChEXOQwGBQc1LSlKR1V0Vk8rKQQC
CwoQGRMTCgYPEiQhNTQx/VcPEBkYNzwRCwobIjs1Hx0D+wwNHgYGSacMCAgJCRIJGacwBAQVDAkEBQccPCUMFR8SLywOFAADACQALwPyBo4ARABXAI4BZrgA
jSsAugBFABoAkCu6AFsAgwCQK7oAYwB5AJArugAwAE8AkCu4ADAQuAAs0LgALC+4ADAQuAAu0LgALi+4AFsQuABv0LgAby+4AHkQuACK0LgAii8BuACPL7gA
Zy9BBQDaAGcA6gBnAAJdQRsACQBnABkAZwApAGcAOQBnAEkAZwBZAGcAaQBnAHkAZwCJAGcAmQBnAKkAZwC5AGcAyQBnAA1duAAa0LgAGi+4AI8QuACO0LgA
ji+4AIXcuAAg0LgAIC+4AI4QuAAi0LgAIi+4AGcQuAAy0LgAMi+4AGcQuAA20LgANi+4AI4QuABA0LgAQC+4AGcQuABF0LgARS+4AGcQuABG0LgARi+4AIUQ
uABb0LgAWy+4AGcQuABl0LgAZS+4AGcQuABp0LgAaS+4AGcQuABr0LgAay+4AGcQuAB13LgAc9C4AHMvuABnELgAedC4AHkvuACFELgAg9C4AIMvMDESNzY3
NjMyFxYXFhcVFAcGBwYHBiMiJyYnJiMiBwYHBiMiJyYnJjU0NzY3NjMyFxYzMjc2NTQnJiMiBwYHBiMiJyYnJjUANzY3Nj0BNCcmIyIHBhUUFxYzADc2MzIX
FhcWFxYzMjc2NTQnJjU0NzYzMhcWFxYVFAcGIyInJicmJyYnJiMiFRcUBwYjIicmNVMkRV1cZIl0fkhRBBoHExMmIUNEKTkVBREMEg4KUWdiSkUmJTs2X1pq
FyQaDCUTER4fLSsuGy86GCwrKBkZAekUFQQDEBAYKR4jGxgl/pgyL1BAKRgbDAYJCQ4JBwEBHRkkIRYaAgItMlssIyAdBQ0OBwsGDgESFDE1FRAERR87ICA6
PnWCtDbo2z8fIAsKERc5DAYFBzUtKUpHVXRWTyspBAILChAZExMKBg8SJCE1NDH9Vw8QGRg3PBELChsiOzUfHQTJMy8hFCwUBgsYExEEBAMEGA8NCwwWExNe
OT8UESMHERQHDDEYHA4QHxkzAAAABAAkAC8D8gZ5AEQAVwBnAHcA8LgAjSsAugBFABoAkCu6AGcAXwCQK7oAMABPAJAruAAwELgALNC4ACwvuAAwELgALtC4
AC4vuABnELgAaNC4AF8QuABv0AG6AFsAYwCQK7oAawBzAJArQRsABgBbABYAWwAmAFsANgBbAEYAWwBWAFsAZgBbAHYAWwCGAFsAlgBbAKYAWwC2AFsAxgBb
AA1dQQUA1QBbAOUAWwACXbgAWxC4AFPQuABTL0EFANoAcwDqAHMAAl1BGwAJAHMAGQBzACkAcwA5AHMASQBzAFkAcwBpAHMAeQBzAIkAcwCZAHMAqQBzALkA
cwDJAHMADV0wMRI3Njc2MzIXFhcWFxUUBwYHBgcGIyInJicmIyIHBgcGIyInJicmNTQ3Njc2MzIXFjMyNzY1NCcmIyIHBgcGIyInJicmNQA3Njc2PQE0JyYj
IgcGFRQXFjMCFxYVFAcGIyInJjU0NzYzIBcWFRQHBiMiJyY1NDc2M1MkRV1cZIl0fkhRBBoHExMmIUNEKTkVBREMEg4KUWdiSkUmJTs2X1pqFyQaDCUTER4f
LSsuGy86GCwrKBkZAekUFQQDEBAYKR4jGxglti0yMCs/QzA1Mi5BAZ4tMi8rQEMwNTMtQgRFHzsgIDo+dYK0NujbPx8gCwoRFzkMBgUHNS0pSkdVdFZPKykE
AgsKEBkTEwoGDxIkITU0Mf1XDxAZGDc8EQsKGyI7NR8dBRYkKUZBJSIkKEFCKCQkKUZBJSIkKEFCKCQAAAQAJAAvA/IG6gBEAFcAawB7AOa4AI0rALoARQAa
AJArugBrAG8AkCu6AHcAXwCQK7oAMABPAJAruAAwELgALNC4ACwvuAAwELgALtC4AC4vAbgAfC+4AHsvuABb3LgAFtC4ABYvuAB7ELgAHtC4AB4vuAB8ELgA
ZdC4AGUvuAAq0LgAKi+4AHsQuAAw0LgAMC+4AGUQuAA+0LgAPi+4AHsQuABX0LgAVy+4AGUQuABz3EEbAAYAcwAWAHMAJgBzADYAcwBGAHMAVgBzAGYAcwB2
AHMAhgBzAJYAcwCmAHMAtgBzAMYAcwANXUEFANUAcwDlAHMAAl0wMRI3Njc2MzIXFhcWFxUUBwYHBgcGIyInJicmIyIHBgcGIyInJicmNTQ3Njc2MzIXFjMy
NzY1NCcmIyIHBgcGIyInJicmNQA3Njc2PQE0JyYjIgcGFRQXFjMSFxYXFAcGIyInJicmNTQ3Njc2MxYnJiMiBwYVFBcWMzI3NjVTJEVdXGSJdH5IUQQaBxMT
JiFDRCk5FQURDBIOClFnYkpFJiU7Nl9aahckGgwlExEeHy0rLhsvOhgsKygZGQHpFBUEAxAQGCkeIxsYJRQ/QwFDPFk7NTcgIyEfNTI7QhYTHB0TFhcVHBwS
FQRFHzsgIDo+dYK0NujbPx8gCwoRFzkMBgUHNS0pSkdVdFZPKykEAgsKEBkTEwoGDxIkITU0Mf1XDxAZGDc8EQsKGyI7NR8dBYc0OWFbNC8XFysuPT8wKxgW
oRYUExUkIxYTEhQjAAAAAwAkAC8GRgVPAA8AIgCSALC4AI0rALoAEAAwAJArugBoAAsAkCu6AEYAGgCQK7oAAwB2AJArugAkADAAEBESObgARhC4AELQuABC
L7gARhC4AETQuABEL7gAdhC4AHTQuAB0L7gAGhC4AIbQuACGLwG6AG4ABwCQK0EFANoABwDqAAcAAl1BGwAJAAcAGQAHACkABwA5AAcASQAHAFkABwBpAAcA
eQAHAIkABwCZAAcAqQAHALkABwDJAAcADV0wMQAXFjMyNzY1NCcmIyIHBhUANzY3Nj0BNCcmIyIHBhUUFxYzBCcGBwYHBiMiJyYnJiMiBwYHBiMiJyYnJjU0
NzY3NjMyFxYzMjc2NTQnJiMiBwYHBiMiJyYnJjU0NzY3NjMyFxYXNjc2MzIXFhcWFRQHBgcGBwYHBgcGFRQXFjMyNzY3Njc2MzIXFhcWFRQHBgcGIwQdFxEq
PxolGBsrNCAe/h8UFQQDEBAYKR4jGxglAhRkChQTJSA8RCk5FQURDBIOClFnYkpFJiU7Nl9aahckGgwlExEeHy0rLhsvOhgsKygZGSRFXVxkVVBTRD5eZoVf
UVYxNhcYKS04cmoZDgwjIjYsMx47DAUREScoJBgXFD9qa3MDnAsICg0mHRUXGhgh/aYPEBkYNzwRCwobIjs1Hx31NDAYGAoHERc5DAYFBzUtKUpHVXRWTysp
BAILChAZExMKBg8SJCE1NDE6HzsgIBgYL2E1OCcqTlZ2RkZJLTIEBwIBEA8YMxwbEgocBgMHJyM3NzAsGU8vMAAAAAEAIv5YAzsE6ABiARa4AI0rALoAUgBE
AJArugA5AFoAkCu4AFoQuABc0LgAXC+4AFoQuABe0LgAXi8BuABjL7gAVi+4AGMQuAAA0LgAAC9BBQDaAFYA6gBWAAJdQRsACQBWABkAVgApAFYAOQBWAEkA
VgBZAFYAaQBWAHkAVgCJAFYAmQBWAKkAVgC5AFYAyQBWAA1duABWELgAPty4AA3QuAANL7gAABC4ADfcuAAb0LgAGy+4AFYQuAAx0LgAMS+4ADcQuAAz0LgA
My+4ADcQuAA10LgANS+4ADcQuAA50LgAOS+4AFYQuAA60LgAOi+4AAAQuABG0LgARi+4AAAQuABM0LgATC+4ADcQuABU0LgAVC+4ADcQuABY0LgAWC8wMQQ3
JicmNTQ3Njc2MzIXFhcWFxQHBiMiJyYjIgcGBwYVFBcWMzI3NjMyFxYVFAcGBwYjIicGBwYVFDsBMhcWFRQHBgcGIyInJjU0NzY3NjMyFxYzMjc2NTQnJiMi
BwYjIicmNQFgEKFZU0BCfIW3aT4hDQcBFx5BBw4TC0Q1MBoaLjJaFhsSCDsiHg8QHTiWBwYBAQINEGc4MiMkQEZYREklDQwTFBMFBTAnIBMSFRcpCRMSCB8O
EQFfOJaNua6Mk1FYLhgwHjlIMUABAiAcMS40Ri4zAwM+OFI5MTMbNQEFCA4LDDUwTD87PiUoGA04ICUjGBkDEwwMEBEMDQECDA4iAAAAAAMAKQBsA8AHIAA1
AEUAYQByuACNKwC6ADkADQCQK7oANQBBAJAruAANELgAC9C4AAsvAboABQA9AJArQQUA2gA9AOoAPQACXUEbAAkAPQAZAD0AKQA9ADkAPQBJAD0AWQA9AGkA
PQB5AD0AiQA9AJkAPQCpAD0AuQA9AMkAPQANXTAxABcWFxYXFAcGBwYHBgcGBwYVFBcWMzI3Njc2NzYzMhcWFxYVFAcGBwYjIicmJyY1NDc2NzYzAhcWMzI3
NjU0JyYjIgcGFQI3Njc2MzIXFhcWFxYVFAcGBwYjIicmJyYnJjUCdVFVMTYBFxgpLThyahoNDSQiNSw0HjsMBRARKCgkFxgUQGlrdINteURMNDdqdKJ+FxEq
PxokFxsrNCEduhgWICEYCwc4b1EnEBUTHB0YCQhGUTNhEwVOJypOVnZGRkktMgQHAgEQDxgzHBsSChwGAwcnIzc3MCwZTy8wQUmLneKegYtOVf5OCwgKDSYd
FRcaGCEC2CooHB4GLlc+IA0XGyMhFxgEKDYiQw0bAAAAAwApAGwDwAcgADUARQBhAHK4AI0rALoAOQANAJArugA1AEEAkCu4AA0QuAAL0LgACy8BugAFAD0A
kCtBBQDaAD0A6gA9AAJdQRsACQA9ABkAPQApAD0AOQA9AEkAPQBZAD0AaQA9AHkAPQCJAD0AmQA9AKkAPQC5AD0AyQA9AA1dMDEAFxYXFhcUBwYHBgcGBwYH
BhUUFxYzMjc2NzY3NjMyFxYXFhUUBwYHBiMiJyYnJjU0NzY3NjMCFxYzMjc2NTQnJiMiBwYVAAcGBwYHBiMiJyYnJjU0NzY3Njc2MzIXFhcWFQJ1UVUxNgEX
GCktOHJqGg0NJCI1LDQeOwwFEBEoKCQXGBRAaWt0g215REw0N2p0on4XESo/GiQXGys0IR0BphNhM1FGCAkYHRwUFBAnUW84BwsYIR8XGAVOJypOVnZGRkkt
MgQHAgEQDxgzHBsSChwGAwcnIzc3MCwZTy8wQUmLneKegYtOVf5OCwgKDSYdFRcaGCECnQ1DIjYoBBgXISMbFw0gPlcuBh4cKCogAAADACkAbAPABtQANQBF
AHEAergAjSsAugBRAGkAkCu6ADkADQCQK7oANQBBAJAruAANELgAC9C4AAsvAboABQA9AJArQQUA2gA9AOoAPQACXUEbAAkAPQAZAD0AKQA9ADkAPQBJAD0A
WQA9AGkAPQB5AD0AiQA9AJkAPQCpAD0AuQA9AMkAPQANXTAxABcWFxYXFAcGBwYHBgcGBwYVFBcWMzI3Njc2NzYzMhcWFxYVFAcGBwYjIicmJyY1NDc2NzYz
AhcWMzI3NjU0JyYjIgcGFQInJjU0NzY3Njc2MzIXFhcWFxYXFhUUBwYjIicmJyYnJicmIyIHBgcGBwYjAnVRVTE2ARcYKS04cmoaDQ0kIjUsNB47DAUQESgo
JBcYFEBpa3SDbXlETDQ3anSifhcRKj8aJBcbKzQhHVMnLAIagQkoJi8xIigLBRBoEAImHy4gFxkEEBkQBgsHCAsHDQwFCEEFTicqTlZ2RkZJLTIEBwIBEA8Y
MxwbEgocBgMHJyM3NzAsGU8vMEFJi53inoGLTlX+TgsICg0mHRUXGhghAckMDR4GBkmnDAgICQkSCRmnMAQEFQwJBAUHHDwlDBUfEi8sDhQAAAAEACkAbAPA
BrUANQBFAFUAZQEwuACNKwC6AFUATQCQK7oAOQANAJArugA1AEEAkCu4AA0QuAAL0LgACy+4AFUQuABW0LgATRC4AF3QAboASQBRAJArugAFAD0AkCtBBQDa
AD0A6gA9AAJdQRsACQA9ABkAPQApAD0AOQA9AEkAPQBZAD0AaQA9AHkAPQCJAD0AmQA9AKkAPQC5AD0AyQA9AA1dQRsABgBJABYASQAmAEkANgBJAEYASQBW
AEkAZgBJAHYASQCGAEkAlgBJAKYASQC2AEkAxgBJAA1dQQUA1QBJAOUASQACXboAWQA9AAUREjm4AFkvuABh3EEFANoAYQDqAGEAAl1BGwAJAGEAGQBhACkA
YQA5AGEASQBhAFkAYQBpAGEAeQBhAIkAYQCZAGEAqQBhALkAYQDJAGEADV0wMQAXFhcWFxQHBgcGBwYHBgcGFRQXFjMyNzY3Njc2MzIXFhcWFRQHBgcGIyIn
JicmNTQ3Njc2MwIXFjMyNzY1NCcmIyIHBhUSFxYVFAcGIyInJjU0NzYzIBcWFRQHBiMiJyY1NDc2MwJ1UVUxNgEXGCktOHJqGg0NJCI1LDQeOwwFEBEoKCQX
GBRAaWt0g215REw0N2p0on4XESo/GiQXGys0IR0KLTIwKz9DMDUyLkEBni0yLytAQzA1My1CBU4nKk5WdkZGSS0yBAcCARAPGDMcGxIKHAYDBycjNzcwLBlP
LzBBSYud4p6Bi05V/k4LCAoNJh0VFxoYIQL4JClGQSUiJChBQigkJClGQSUiJChBQigkAAAC/+MADwIWBbYAGwA3ABi4AI0rALoAIQARAJArAboADAA3AJAr
MDETNjc2MzIXFhcWFxIXFRQHBiMiJyYnJicmJyY1Ajc2NzYzMhcWFxYXFhUUBwYHBiMiJyYnJicmNVEBQC5oTSk2BgIFJw1KPFtPLzsDBAkNBQhtGBYgIRgL
BzhvUScQFRMcHRgJCEZRM2ETA3xAFxEUG0EbN/4u6QMsFhMUGDVAg7pdm3oByyooHB4GLlc+IA0XGyMhFxgEKDYiQw0bAAAAAAIAUAAPAkQFtgAbADcAJLgA
jSsAugAxABEAkCsBugAcAAAAkCu4AAAQuAAZ0LgAGS8wMRM2NzYzMhcWFxYXEhcVFAcGIyInJicmJyYnJjUABwYHBgcGIyInJicmNTQ3Njc2NzYzMhcWFxYV
UQFALmhNKTYFAwQoDUo8W08vOwMECQ0FCAHzE2EzUkUICRgdHBQUDyhRbzgHCxghHxcYA3xAFxEUG0EbN/4u6QMsFhMUGDVAg7pdm3oBkA1DIjYoBBgXISMb
Fw0gPlcuBh4cKCogAAAAAv/4AA8CMAVqABsARwDXuACNKwC4ACdFWLgAJS8buQAlAC0+WbgAJ0VYuAAnLxu5ACcALT5ZuAAnRVi4ACkvG7kAKQAtPlm4ACcQ
uAA/3EEFANkAPwDpAD8AAl1BGwAIAD8AGAA/ACgAPwA4AD8ASAA/AFgAPwBoAD8AeAA/AIgAPwCYAD8AqAA/ALgAPwDIAD8ADV0BugAxAB8AkCtBGwAGADEA
FgAxACYAMQA2ADEARgAxAFYAMQBmADEAdgAxAIYAMQCWADEApgAxALYAMQDGADEADV1BBQDVADEA5QAxAAJdMDETNjc2MzIXFhcWFxIXFRQHBiMiJyYnJicm
JyY1JicmNTQ3Njc2NzYzMhcWFxYXFhcWFRQHBiMiJyYnJicmJyYjIgcGBwYHBiNRAUAuaE0pNgYCBScNSjxbTy87AwQJDQUIBicsAhqBCSgmLzEiKAsFEGgQ
AiYfLiAXGQQQGRAGCwcICwcNDAUIQQN8QBcRFBtBGzf+LukDLBYTFBg1QIO6XZt6vAwNHgYGSacMCAgJCRIJGacwBAQVDAkEBQccPCUMFR8SLywOFAAAA//F
AA8CZAU3ABsAKwA7AH64AI0rALoAKwAjAJAruAArELgALNC4ACMQuAAz0AG6AC8AJwCQK7gAJxC4AB/cQRsABgAvABYALwAmAC8ANgAvAEYALwBWAC8AZgAv
AHYALwCGAC8AlgAvAKYALwC2AC8AxgAvAA1dQQUA1QAvAOUALwACXbgALxC4ADfcMDETNjc2MzIXFhcWFxIXFRQHBiMiJyYnJicmJyY1EhcWFRQHBiMiJyY1
NDc2MyAXFhUUBwYjIicmNTQ3NjNRAUAuaE0pNgYCBScNSjxbTy87AwQJDQUIVy0yMCs/QzA1Mi5BAZ4tMi8rQEMwNTMtQgN8QBcRFBtBGzf+LukDLBYTFBg1
QIO6XZt6AdckKUZBJSIkKEFCKCQkKUZBJSIkKEFCKCQAAAACACYAHASYBaMAEQBdAFO4AI0rALoAHAAnAJAruAAcELgAEtC4ABIvuAAcELgAHtC4AB4vuAAn
ELgAUtC4AFIvuAAnELgAVNC4AFQvuAAcELgAW9C4AFsvuABUELgAXdwwMQAHBhUUFxYzMjc2NzY1NCcmIxM2NzY3NjMyFxYXFhcWFxYVFAcGKwEWERQHBgcG
IyInJicmIyIHBgcGIyInJicmNTQ3Njc2MzIXFhcWMzI3Nj0BBiMnIicmNTQzNjMB/SUhICM5FBATAwkRDxk0AgQHQC5ZuQUBATIfKw4IDBItQQUDAWU6XCkV
EhIbFQwLIkE4OHVXTyspKCtOVnRETA0XFAgKAwP1dT4dDgtCmZECqSwlMTInLAoLFUNiGw8OAnAmGC0SDXAPDwECAiIUMC0WINr+4M3NXiQUCQkXJAsfEg9M
RnlzhYRyeERMGwQODREQMA4DASMdLmcBAAAAAgBQAEwEYQaOAEAAdwE2uACNKwC6AEQAbACQK7oATABiAJAruABEELgAWNC4AFgvuABiELgAc9C4AHMvAbgA
eC+4AFAvuAB4ELgAd9C4AHcvuABu3LgAANC4AAAvuABuELgAA9C4AAMvQQUA2gBQAOoAUAACXUEbAAkAUAAZAFAAKQBQADkAUABJAFAAWQBQAGkAUAB5AFAA
iQBQAJkAUACpAFAAuQBQAMkAUAANXbgAUBC4AF7cuAAX0LgAFy+4AFAQuAAZ0LgAGS+4AFAQuAAb0LgAGy+4AHcQuAAt0LgALS+4AG4QuAA/0LgAPy+4AG4Q
uABE0LgARC+4AFAQuABO0LgATi+4AFAQuABS0LgAUi+4AFAQuABU0LgAVC+4AF4QuABc0LgAXC+4AFAQuABi0LgAYi+4AG4QuABs0LgAbC8wMQAXFjMyNzY3
NjMyFxYXFhcUFxQHBgcGIyInJicCJyYnJiMiBwYVFBcWFRQHBiMiJyYnJicCNTQ3Njc2MzIXFh0BAjc2MzIXFhcWFxYzMjc2NTQnJjU0NzYzMhcWFxYVFAcG
IyInJicmJyYnJiMiFRcUBwYjIicmNQHiAwIIByM3Iz4zqF1JHA8DASEdOi1OpQQCAwkMCBoXHyAWGQgKPzBqVTNBAwIGGAECPypiVy0/pzIvUEApGBsMBgkJ
DgkHAQEdGSQhFhoCAi0yWywjIB0FDQ4HCwYOARIUMTUVEAStBwcSHQ0XsYv2iugdDEYmIQ0KXx1WASpONh4bHiAzKLPzSjwXEhQZNzZ+Ah/gQDM/Fg4TGkML
AW0zLyEULBQGCxgTEQQEAwQYDw0LDBYTE145PxQRIwcRFAcMMRgcDhAfGTMAAwAbAJMEZQb4ABcAKQBFAA+4AI0rALoALwAFAJArMDEABwYHBiMiJyYnJjU0
NzY3NjMyFxYXFhUkJyYjIgcGBxQXFjMyNzY3NjUANzY3NjMyFxYXFhcWFRQHBgcGIyInJicmJyY1BGVNSIB+mZZ7fEZKUUmBeY6Oe4JKUv6SOzVNUjY8ATs1
TjIsLhsd/hkYFiAhGAsHOG9RJxAVExwdGAkIRlEzYRMCIIR+RkRBQ3h+o7ODd0E8PD9yfaVJMCouMlVUMS0VFigtOwOpKigcHgYuVz4gDRcbIyEXGAQoNiJD
DRsAAwAbAJMEZQb4ABcAKQBFAA+4AI0rALoAPwAFAJArMDEABwYHBiMiJyYnJjU0NzY3NjMyFxYXFhUkJyYjIgcGBxQXFjMyNzY3NjUSBwYHBgcGIyInJicm
NTQ3Njc2NzYzMhcWFxYVBGVNSIB+mZZ7fEZKUUmBeY6Oe4JKUv6SOzVNUjY8ATs1TjIsLhsdeRNhM1FGCAkYHRwUFBAnUW84BwsYIR8XGAIghH5GREFDeH6j
s4N3QTw8P3J9pUkwKi4yVVQxLRUWKC07A24NQyI2KAQYFyEjGxcNID5XLgYeHCgqIAAAAwAbAJMEZQasABcAKQBVAA+4AI0rALoANQBNAJArMDEABwYHBiMi
JyYnJjU0NzY3NjMyFxYXFhUkJyYjIgcGBxQXFjMyNzY3NjUAJyY1NDc2NzY3NjMyFxYXFhcWFxYVFAcGIyInJicmJyYnJiMiBwYHBgcGIwRlTUiAfpmWe3xG
SlFJgXmOjnuCSlL+kjs1TVI2PAE7NU4yLC4bHf6AJywCGoEJKCYvMSIoCwUQaBACJh8uIBcZBBAZEAYLBwgLBw0MBQhBAiCEfkZEQUN4fqOzg3dBPDw/cn2l
STAqLjJVVDEtFRYoLTsCmgwNHgYGSacMCAgJCRIJGacwBAQVDAkEBQccPCUMFR8SLywOFAADABsAkwRlBo4AFwApAGABArgAjSsAugAtAFUAkCu6ADUASwCQ
K7gALRC4AEHQuABBL7gASxC4AFzQuABcLwG4AGEvuAA5L0EFANoAOQDqADkAAl1BGwAJADkAGQA5ACkAOQA5ADkASQA5AFkAOQBpADkAeQA5AIkAOQCZADkA
qQA5ALkAOQDJADkADV24AEfcuAAD0LgAAy+4AGEQuABg0LgAYC+4AAfQuAAHL7gAORC4ABnQuAAZL7gAYBC4AFfcuAAt0LgALS+4ADkQuAA30LgANy+4ADkQ
uAA70LgAOy+4ADkQuAA90LgAPS+4AEcQuABF0LgARS+4ADkQuABL0LgASy+4AFcQuABV0LgAVS8wMQAHBgcGIyInJicmNTQ3Njc2MzIXFhcWFSQnJiMiBwYH
FBcWMzI3Njc2NQA3NjMyFxYXFhcWMzI3NjU0JyY1NDc2MzIXFhcWFRQHBiMiJyYnJicmJyYjIhUXFAcGIyInJjUEZU1IgH6Zlnt8RkpRSYF5jo57gkpS/pI7
NU1SNjwBOzVOMiwuGx3+KzIvUEApGBsMBgkJDgkHAQEdGSQhFhoCAi0yWywjIB0FDQ4HCwYOARIUMTUVEAIghH5GREFDeH6js4N3QTw8P3J9pUkwKi4yVVQx
LRUWKC07A2gzLyEULBQGCxgTEQQEAwQYDw0LDBYTE145PxQRIwcRFAcMMRgcDhAfGTMAAAAEABsAkwRlBnkAFwApADkASQC8uACNKwC6ADkAMQCQK7gAORC4
ADrQuAAxELgAQdABugAtADUAkCu6AD0ARQCQK0EbAAYALQAWAC0AJgAtADYALQBGAC0AVgAtAGYALQB2AC0AhgAtAJYALQCmAC0AtgAtAMYALQANXUEFANUA
LQDlAC0AAl1BBQDaAEUA6gBFAAJdQRsACQBFABkARQApAEUAOQBFAEkARQBZAEUAaQBFAHkARQCJAEUAmQBFAKkARQC5AEUAyQBFAA1dMDEABwYHBiMiJyYn
JjU0NzY3NjMyFxYXFhUkJyYjIgcGBxQXFjMyNzY3NjUAFxYVFAcGIyInJjU0NzYzIBcWFRQHBiMiJyY1NDc2MwRlTUiAfpmWe3xGSlFJgXmOjnuCSlL+kjs1
TVI2PAE7NU4yLC4bHf7dLTIwKz9DMDUyLkEBni0yLytAQzA1My1CAiCEfkZEQUN4fqOzg3dBPDw/cn2lSTAqLjJVVDEtFRYoLTsDtSQpRkElIiQoQUIoJCQp
RkElIiQoQUIoJAADADIA6ANYBLEAGQApADkArrgAjSsAugA5ADEAkCu6ACkAIQCQK7oACgAVAJAruAAVELgAANC4AAAvuAAKELgACNC4AAgvuAAKELgADNC4
AAwvuAAVELgAF9C4ABcvAboAHQAlAJArQRsABgAdABYAHQAmAB0ANgAdAEYAHQBWAB0AZgAdAHYAHQCGAB0AlgAdAKYAHQC2AB0AxgAdAA1dQQUA1QAdAOUA
HQACXbgAHRC4AC3QuAAlELgANdAwMRMiJyY1NDc2MzYzIBcWFxYVFAcGIyciBwYjABcWFRQHBiMiJyY1NDc2MxIXFhcUBwYjIicmNTQ3NjNdFwsJCg0deHIB
aWwhCwcKDiNeW7y/XAF9LzUzLUJHMjc1MERHLjMBMy1CRzI3NTBEAj0wJz47Ii0BCQMtHEE8HioBBAMCdCcrSUQnIyUqREYqJv1hJytJRCcjJSpERiomAAAD
ABv/6QRlBYYANQA/AEcAN7gAjSsAugAtABEAkCu6ADcAEQAtERI5ugA7ABEALRESOboAQQARAC0REjm6AEcAEQAtERI5MDEABxYXFhUUBwYHBiMiJwYHBiMi
JyYnJjU0NzY3NjcmJyY1NDc2NzYzMhc2NzYzMhcWFxYVFAcCJwYHBgc2NzY1JDcGBwYHFBcDkBhtPUNNSIB+mRkaHhcMLiUsLx4iBQEDFxBuPUBRSYF5jiQj
IxEULhs2KxUeCKsMFiwMBiwYHP7RLjkiJQEcBMI+Q2t1layEfkZEAlI8Hg8QGBweDA0DCD4rRnN4mLODd0E8BFgpLRQQEhghERP99R47eSEQFycsOSl6ESsu
QjgqAAACAEgAhgQMBvgASwBnAA+4AI0rALoAUQArAJArMDEAFxYXFhUUExYVFhcWMzI3Njc2NzY3Njc2NzY3NjMyFxYXFhEUAxQHBgcGIyInJicmJyYnJiMi
BwYHBiMiJyYnJicmJyY1NDc2NzYzAjc2NzYzMhcWFxYXFhUUBwYHBiMiJyYnJicmNQE3KjAbHggBAhQTGhYREgcLBQICAQICCAwbP1tPM0MECwYBAU88UTwl
FgoGAwEDBAYFBy0yN01IQUIoNBUOBggEAzktTgoYFiAhGAsHOG9RJxAVExwdGAkIRlEzYRME+QgKFBYjlv7bMBY2IR8WFytCaj5/bS0jFh4OIRUcO5/+9aL+
0SMQNhoTFw8dEyQNCg8KQx4gHh40RGQ9d4m/hVg8GxUBcyooHB4GLlc+IA0XGyMhFxgEKDYiQw0bAAACAEgAhgQMBvgASwBnAA+4AI0rALoAYQArAJArMDEA
FxYXFhUUExYVFhcWMzI3Njc2NzY3Njc2NzY3NjMyFxYXFhEUAxQHBgcGIyInJicmJyYnJiMiBwYHBiMiJyYnJicmJyY1NDc2NzYzAAcGBwYHBiMiJyYnJjU0
NzY3Njc2MzIXFhcWFQE3KjAbHggBAhQTGhYREgcLBQICAQICCAwbP1tPM0MECwYBAU88UTwlFgoGAwEDBAYFBy0yN01IQUIoNBUOBggEAzktTgJWE2EzUUYI
CRgdHBQUECdRbzgHCxghHxcYBPkIChQWI5b+2zAWNiEfFhcrQmo+f20tIxYeDiEVHDuf/vWi/tEjEDYaExcPHRMkDQoPCkMeIB4eNERkPXeJv4VYPBsVATgN
QyI2KAQYFyEjGxcNID5XLgYeHCgqIAACAEgAhgQMBqwASwB3AA+4AI0rALoAVwBvAJArMDEAFxYXFhUUExYVFhcWMzI3Njc2NzY3Njc2NzY3NjMyFxYXFhEU
AxQHBgcGIyInJicmJyYnJiMiBwYHBiMiJyYnJicmJyY1NDc2NzYzNicmNTQ3Njc2NzYzMhcWFxYXFhcWFRQHBiMiJyYnJicmJyYjIgcGBwYHBiMBNyowGx4I
AQIUExoWERIHCwUCAgECAggMGz9bTzNDBAsGAQFPPFE8JRYKBgMBAwQGBQctMjdNSEFCKDQVDgYIBAM5LU5dJywCGoEJKCYvMSIoCwUQaBACJh8uIBcZBBAZ
EAYLBwgLBw0MBQhBBPkIChQWI5b+2zAWNiEfFhcrQmo+f20tIxYeDiEVHDuf/vWi/tEjEDYaExcPHRMkDQoPCkMeIB4eNERkPXeJv4VYPBsVZAwNHgYGSacM
CAgJCRIJGacwBAQVDAkEBQccPCUMFR8SLywOFAAAAAMASACGBAwGeQBLAFsAawC8uACNKwC6AFsAUwCQK7gAWxC4AFzQuABTELgAY9ABugBPAFcAkCu6AF8A
ZwCQK0EbAAYATwAWAE8AJgBPADYATwBGAE8AVgBPAGYATwB2AE8AhgBPAJYATwCmAE8AtgBPAMYATwANXUEFANUATwDlAE8AAl1BBQDaAGcA6gBnAAJdQRsA
CQBnABkAZwApAGcAOQBnAEkAZwBZAGcAaQBnAHkAZwCJAGcAmQBnAKkAZwC5AGcAyQBnAA1dMDEAFxYXFhUUExYVFhcWMzI3Njc2NzY3Njc2NzY3NjMyFxYX
FhEUAxQHBgcGIyInJicmJyYnJiMiBwYHBiMiJyYnJicmJyY1NDc2NzYzEhcWFRQHBiMiJyY1NDc2MyAXFhUUBwYjIicmNTQ3NjMBNyowGx4IAQIUExoWERIH
CwUCAgECAggMGz9bTzNDBAsGAQFPPFE8JRYKBgMBAwQGBQctMjdNSEFCKDQVDgYIBAM5LU66LTIwKz9DMDUyLkEBni0yLytAQzA1My1CBPkIChQWI5b+2zAW
NiEfFhcrQmo+f20tIxYeDiEVHDuf/vWi/tEjEDYaExcPHRMkDQoPCkMeIB4eNERkPXeJv4VYPBsVAX8kKUZBJSIkKEFCKCQkKUZBJSIkKEFCKCQAAAIANAAD
A8YG+ABPAGsAXLgAjSsAuAAnRVi4ABsvG7kAGwAtPlm4ACdFWLgAHS8buQAdAC0+WbgAJ0VYuABVLxu5AFUALT5ZuAAnRVi4AFcvG7kAVwAtPlm4ACdFWLgA
WS8buQBZAC0+WTAxEjc2MzIXFhUUBwYVFBcWMzI3NjU0JyY1NDc2NzYzMhcWFxYXFhUQBwYhIicmNTQ3Njc2MzIXFhcWFxYzMjc2NTQnJiMiBwYHBiMiJyYn
JjUABwYHBgcGIyInJicmNTQ3Njc2NzYzMhcWFxYVNREesaAGAQEBDREsJQ8NCAchHTYtPUMiKgYGCQ1xhf7PkWRYFhYhJCQLCwsWPB40JUMjKgICBgcQKz01
PYBIPRkSAvgTYTNRRggJGB0cFBQQJ1FvOAcLGCEfFxgEuzJUfxYcEiYmE18uPC0kRzBYRiE3Ih0NCxoeSUuu52f+wKK9OTNfNTg2IyYDAwcRBwskK2ATCAsQ
LBUUU0eKaq8B+Q1DIjYoBBgXISMbFw0gPlcuBh4cKCogAAACAE8ADgQuBnwAQgBUAA+4AI0rALoAQgA0AJArMDEAFxYXFhcUFxYXFhcWMzI3Njc2NzYzMhcW
FxYVFAcGBwYjIicmJyYjIgcGBxQVFBcWHQEGIyInJjU0AwI1NDc2NzYzAAcGBwYVFhcWMzI3NjU0JyYjAXwrGwoGBAEDCA0DCgoHCgcRBQJPXG1PRyYjKy5Q
WHEmJRUhHgsQBQMBAgECxl0wQQkNCARIQFUBDxQWAgQCEhEeLx8dIBslBnsTDhgOIwEBG0h1Ew0GBAwDATZDPm1mfYx/hE5VCQUMDBIMJQcDHTc6ICdZExk8
eAFYAcPJwXQ2IRz9YxIUJEsfLxkWNzI8NB8aAAADADQAAwPGBvcATwBfAG8A3rgAjSsAuAAnRVi4ABsvG7kAGwAtPlm4ACdFWLgAHS8buQAdAC0+WboAXwBX
AJAruABfELgAYNC4AFcQuABn0AG6AFMAWwCQK7oAYwBrAJArQRsABgBTABYAUwAmAFMANgBTAEYAUwBWAFMAZgBTAHYAUwCGAFMAlgBTAKYAUwC2AFMAxgBT
AA1dQQUA1QBTAOUAUwACXUEFANoAawDqAGsAAl1BGwAJAGsAGQBrACkAawA5AGsASQBrAFkAawBpAGsAeQBrAIkAawCZAGsAqQBrALkAawDJAGsADV0wMRI3
NjMyFxYVFAcGFRQXFjMyNzY1NCcmNTQ3Njc2MzIXFhcWFxYVEAcGISInJjU0NzY3NjMyFxYXFhcWMzI3NjU0JyYjIgcGBwYjIicmJyY1ABcWFRQHBiMiJyY1
NDc2MyAXFhUUBwYjIicmNTQ3NjM1ER6xoAYBAQENESwlDw0IByEdNi09QyIqBgYJDXGF/s+RZFgWFiEkJAsLCxY8HjQlQyMqAgIGBxArPTU9gEg9GRIBXC0y
MCs/QzA1Mi5BAZ4tMi8rQEMwNTMtQgS7MlR/FhwSJiYTXy48LSRHMFhGITciHQ0LGh5JS67nZ/7Aor05M181ODYjJgMDBxEHCyQrYBMICxAsFRRTR4pqrwK+
JClGQSUiJChBQigkJClGQSUiJChBQigkAAP//wBeBMQGEgA3AEcAXgBHuACNKwC6AE8AWgCQK7oAQwAbAJAruAAbELgAHdC4AB0vuABaELgASNC4AEgvuABP
ELgAUdC4AFEvuABaELgAXNC4AFwvMDEAFxYXFhcWFxYXFhUUBwYHBiMiJyYnJicmJyYjIgcGBwYHBgcGIyInJicmNTQ3NhM2NzY3Njc2MxInJiMiBwYVFBcW
MzI3NjUBIicmNTQ7ASAXFhcWFRQHBisBIgcGIwLnLTocJktBRUMaBiolXE4zcBABAQcHDBkeNj0dJhUWCRcwL1ExRlEmJwYecU5UGD8zUTRZCAMnJigiARcP
JSQTGf7FEQgHJ7IBElIZCAUHCxpIRI+RRgUWCw4iLsKp2dB0GRQzHhsYFmcFCi8UIA8SBQURESRXJyUNDyAgORYbkgE21Ms7IBoJBv2KDZ+2BwYZCQUJDB4C
uCEaK14GAh8SLCkVHAIDAAADACQALwPyBiIARABXAG4AW7gAjSsAugBFABoAkCu6AF8AagCQK7oAMABPAJAruAAwELgALNC4ACwvuAAwELgALtC4AC4vuABq
ELgAWNC4AFgvuABfELgAYdC4AGEvuABqELgAbNC4AGwvMDESNzY3NjMyFxYXFhcVFAcGBwYHBiMiJyYnJiMiBwYHBiMiJyYnJjU0NzY3NjMyFxYzMjc2NTQn
JiMiBwYHBiMiJyYnJjUANzY3Nj0BNCcmIyIHBhUUFxYzASInJjU0OwEgFxYXFhUUBwYrASIHBiNTJEVdXGSJdH5IUQQaBxMTJiFDRCk5FQURDBIOClFnYkpF
JiU7Nl9aahckGgwlExEeHy0rLhsvOhgsKygZGQHpFBUEAxAQGCkeIxsYJf6kEQgHJ7IBElIZCAUHCxpIRI+RRgRFHzsgIDo+dYK0NujbPx8gCwoRFzkMBgUH
NS0pSkdVdFZPKykEAgsKEBkTEwoGDxIkITU0Mf1XDxAZGDc8EQsKGyI7NR8dA/shGiteBgIfEiwpFRwCAwAAAAAD//8AXgTEBkYANwBHAGkAcrgAjSsAugBP
AGEAkCu6AEMAGwCQK7gAGxC4AB3QuAAdLwG6AFsAUwCQK0EFANoAUwDqAFMAAl1BGwAJAFMAGQBTACkAUwA5AFMASQBTAFkAUwBpAFMAeQBTAIkAUwCZAFMA
qQBTALkAUwDJAFMADV0wMQAXFhcWFxYXFhcWFRQHBgcGIyInJicmJyYnJiMiBwYHBgcGBwYjIicmJyY1NDc2EzY3Njc2NzYzEicmIyIHBhUUFxYzMjc2NQIX
FhcWFxYzMjc2NzQ3NjMyFxYVFAcGBwYjIicmJyY1NDMC5y06HCZLQUVDGgYqJVxOM3AQAQEHBwwZHjY9HSYVFgkXMC9RMUZRJicGHnFOVBg/M1E0WQgDJyYo
IgEXDyUkExm7GyEBBBwaIiIWGgEZGSIqHSEqJkI9RkA+QyguXgUWCw4iLsKp2dB0GRQzHhsYFmcFCi8UIA8SBQURESRXJyUNDyAgORYbkgE21Ms7IBoJBv2K
DZ+2BwYZCQUJDB4DrQYGDCwbGBkdNAcFBQgJEkIyLRkYFxgqMDwsAAAAAAMAJAAvA/IGVgBEAFcAeQCGuACNKwC6AEUAGgCQK7oAXwBxAJArugAwAE8AkCu4
ADAQuAAs0LgALC+4ADAQuAAu0LgALi8BugBrAGMAkCtBBQDaAGMA6gBjAAJdQRsACQBjABkAYwApAGMAOQBjAEkAYwBZAGMAaQBjAHkAYwCJAGMAmQBjAKkA
YwC5AGMAyQBjAA1dMDESNzY3NjMyFxYXFhcVFAcGBwYHBiMiJyYnJiMiBwYHBiMiJyYnJjU0NzY3NjMyFxYzMjc2NTQnJiMiBwYHBiMiJyYnJjUANzY3Nj0B
NCcmIyIHBhUUFxYzAhcWFxYXFjMyNzY3NDc2MzIXFhUUBwYHBiMiJyYnJjU0M1MkRV1cZIl0fkhRBBoHExMmIUNEKTkVBREMEg4KUWdiSkUmJTs2X1pqFyQa
DCUTER4fLSsuGy86GCwrKBkZAekUFQQDEBAYKR4jGxgl3BshAQQcGiIiFhoBGRkiKh0hKiZCPUZAPkMoLl4ERR87ICA6PnWCtDbo2z8fIAsKERc5DAYFBzUt
KUpHVXRWTyspBAILChAZExMKBg8SJCE1NDH9Vw8QGRg3PBELChsiOzUfHQTwBgYMLBsYGR00BwUFCAkSQjItGRgXGCowPCwAAAL///68BQgFFwAPAGUALLgA
jSsAugBPAGEAkCu6AAsAGwCQK7gAGxC4AB3QuAAdLwG6AE0AEACQKzAxACcmIyIHBhUUFxYzMjc2NRI3JicmJyYnJicmIyIHBgcGBwYHBiMiJyYnJjU0NzYT
Njc2NzY3NjMyFxYXFhcWFxYXFhUUBwYHBgcGBwYVFBcyNzY3Njc2MzIXFhUUBwYHBiMiJyY1AqYDJyYoIgEXDyUkExmeMlENAQEHBwwZHjY9HSYVFgkXMC9R
MUZRJicGHnFOVBg/M1E0WUktOhwmS0FFQxoGFxYxFRUNCAkWEBAJEg8JDQwjIiIHGUM+TGQ5OQKgDZ+2BwYZCQUJDB79L50NVwUKLxQgDxIFBRERJFcnJQ0P
ICA5FhuSATbUyzsgGgkGCw4iLsKp2dB0GRQnGRkTJk0tEBIPGAENBxMRBwonKCoTE0QnJTU0XQAAAgAk/m8EMQTfABIAcQBkuACNKwC6AFsAbQCQK7oAAAAY
AJArugAuAAoAkCu4AC4QuAAq0LgAKi+4AC4QuAAs0LgALC8BugBZABMAkCu4ABMQuAAD0LgAAy+4ABMQuAAF0LgABS+4ABMQuAAy0LgAMi8wMQA3Njc2PQE0
JyYjIgcGFRQXFjMSNyYnJiMiBwYHBiMiJyYnJjU0NzY3NjMyFxYzMjc2NTQnJiMiBwYHBiMiJyYnJjU0NzY3NjMyFxYXFhcVFAcGBwYHBgcGFRQXMjc2NzY3
NjMyFxYVFAcGBwYjIicmNQI8FBUEAxAQGCkeIxsYJUtBNRQFEQwSDgpRZ2JKRSYlOzZfWmoXJBoMJRMRHh8tKy4bLzoYLCsoGRkkRV1cZIl0fkhRBBoLPhQV
DQgJFhAQCRIPCQ0MIyIiBxlDPkxkOTkBYg8QGRg3PBELChsiOzUfHf4ewxc3DAYFBzUtKUpHVXRWTyspBAILChAZExMKBg8SJCE1NDE6HzsgIDo+dYK0Nujb
cRUmSy0QEg8YAQ0HExEHCicoKhMTRCclNTRdAAAAAAIAEwA6A7IG8gAsAEgAD7gAjSsAugBCACAAkCswMQAXFhUUBwYrASIHBgcGFRQXFjMyNzYzMhcWFxYV
FAcGIyInJicmNTQ3Njc2MwAHBgcGBwYjIicmJyY1NDc2NzY3NjMyFxYXFhUCyk85DRQ7J2g8SSMnMzVmU3AGBSEbEhMUKaKSqoJ/RkdFSIeRxwEyE2EzUUYI
CRgdHBQUECdRbzgHCxghHxcYBSAMCJ51NFMPEi0xV04qKh0CPCdQUztTDzxQTo+RvauKkFBWAQsNQyI2KAQYFyEjGxcNID5XLgYeHCgqIAAAAAACACIAQAN6
BvgAMQBNAA+4AI0rALoARwArAJArMDESNzY3NjMyFxYXFhcUBwYjIicmIyIHBgcGFRQXFjMyNzYzMhcWFRQHBgcGIyInJicmNQAHBgcGBwYjIicmJyY1NDc2
NzY3NjMyFxYXFhUjQEJ8hbdpPiENBwEXHkEHDhMLRDUwGhouMloWGxIIOyIeDxAdOJanenA9OQNXE2EzUUYICRgdHBQUECdRbzgHCxghHxcYAyCMk1FYLhgw
HjlIMUABAiAcMS40Ri4zAwM+OFI5MTMbNVFJhHyYA78NQyI2KAQYFyEjGxcNID5XLgYeHCgqIAAAAgATADoDqgamACwAWAAPuACNKwC6ADgAUACQKzAxABcW
FRQHBisBIgcGBwYVFBcWMzI3NjMyFxYXFhUUBwYjIicmJyY1NDc2NzYzJicmNTQ3Njc2NzYzMhcWFxYXFhcWFRQHBiMiJyYnJicmJyYjIgcGBwYHBiMCyk85
DRQ7J2g8SSMnMzVmU3AGBSEbEhMUKaKSqoJ/RkdFSIeRx8cnLAIagQkoJi8xIigLBRBoEAImHy4gFxkEEBkQBgsHCAsHDQwFCEEFIAwInnU0Uw8SLTFXTioq
HQI8J1BTO1MPPFBOj5G9q4qQUFY3DA0eBgZJpwwICAkJEgkZpzAEBBUMCQQFBxw8JQwVHxIvLA4UAAACACIAQANmBqwAMQBdAA+4AI0rALoAPQBVAJArMDES
NzY3NjMyFxYXFhcUBwYjIicmIyIHBgcGFRQXFjMyNzYzMhcWFRQHBgcGIyInJicmNQAnJjU0NzY3Njc2MzIXFhcWFxYXFhUUBwYjIicmJyYnJicmIyIHBgcG
BwYjI0BCfIW3aT4hDQcBFx5BBw4TC0Q1MBoaLjJaFhsSCDsiHg8QHTiWp3pwPTkBXicsAhqBCSgmLzEiKAsFEGgQAiYfLiAXGQQQGRAGCwcICwcNDAUIQQMg
jJNRWC4YMB45SDFAAQIgHDEuNEYuMwMDPjhSOTEzGzVRSYR8mALrDA0eBgZJpwwICAkJEgkZpzAEBBUMCQQFBxw8JQwVHxIvLA4UAAACABMAOgOqBnMALAA8
AGa4AI0rALoAPAAgAJAruAAgELgANNwBugAwADgAkCtBBQDaADgA6gA4AAJdQRsACQA4ABkAOAApADgAOQA4AEkAOABZADgAaQA4AHkAOACJADgAmQA4AKkA
OAC5ADgAyQA4AA1dMDEAFxYVFAcGKwEiBwYHBhUUFxYzMjc2MzIXFhcWFRQHBiMiJyYnJjU0NzY3NjMSFxYVFAcGIyInJjU0NzYzAspPOQ0UOydoPEkjJzM1
ZlNwBgUhGxITFCmikqqCf0ZHRUiHkcdELTIwKz9DMDUyLkEFIAwInnU0Uw8SLTFXTioqHQI8J1BTO1MPPFBOj5G9q4qQUFYBUiQpRkElIiQoQUIoJAAAAgAi
AEADOwZ5ADEAQQByuACNKwC6AEEAKwCQK7gAKxC4ADncAboANQA9AJArQQUA2gA9AOoAPQACXUEbAAkAPQAZAD0AKQA9ADkAPQBJAD0AWQA9AGkAPQB5AD0A
iQA9AJkAPQCpAD0AuQA9AMkAPQANXbgAPRC4ABnQuAAZLzAxEjc2NzYzMhcWFxYXFAcGIyInJiMiBwYHBhUUFxYzMjc2MzIXFhUUBwYHBiMiJyYnJjUAFxYV
FAcGIyInJjU0NzYzI0BCfIW3aT4hDQcBFx5BBw4TC0Q1MBoaLjJaFhsSCDsiHg8QHTiWp3pwPTkCaS0yMCs/QzA1Mi5BAyCMk1FYLhgwHjlIMUABAiAcMS40
Ri4zAwM+OFI5MTMbNVFJhHyYBAYkKUZBJSIkKEFCKCQAAAACABMAOgOqBqYALABYAA+4AI0rALoANABMAJArMDEAFxYVFAcGKwEiBwYHBhUUFxYzMjc2MzIX
FhcWFRQHBiMiJyYnJjU0NzY3NjMCFxYXFhcWMzI3Njc2NzY3NjMyFxYVFAcGBwYHBgcGIyInJicmJyY1NDc2MwLKTzkNFDsnaDxJIyczNWZTcAYFIRsSExQp
opKqgn9GR0VIh5HHOggGDA0GCwgHCwYQGRAEGRcgLh8mAhBoEAULKCIxLyYoCYEaAiwnTAUgDAiedTRTDxItMVdOKiodAjwnUFM7Uw88UE6Pkb2ripBQVgGF
FA8uLRIdFAwlPBwHBQUKCxUEBS+nGgkSCQgHCAynSQYGHg0MAAIAIgBAA2YGrAAxAF0AD7gAjSsAugA5AFEAkCswMRI3Njc2MzIXFhcWFxQHBiMiJyYjIgcG
BwYVFBcWMzI3NjMyFxYVFAcGBwYjIicmJyY1ABcWFxYXFjMyNzY3Njc2NzYzMhcWFRQHBgcGBwYHBiMiJyYnJicmNTQ3NjMjQEJ8hbdpPiENBwEXHkEHDhML
RDUwGhouMloWGxIIOyIeDxAdOJanenA9OQHrCAYMDQYLCAcLBhAZEAQZFyAuHyYCEGgQBQsoIjEvJigJgRoCLCdMAyCMk1FYLhgwHjlIMUABAiAcMS40Ri4z
AwM+OFI5MTMbNVFJhHyYBDkUDy4tEh0UDCU8HAcFBQoLFQQFL6caCRIJCAcIDKdJBgYeDQwAAAMAQf/+A+cHIAAdADMAXwAxuACNKwC4ACdFWLgAEy8buQAT
ACs+WbgAJ0VYuAAVLxu5ABUAKz5ZugA7AFMAkCswMRI3Njc2NzYzMhcWFxYVFAcGBwYjIicmJyYnJicmNSQHBhUUFRYVFBcWMzI3Njc2NTQnJiMCFxYXFhcW
MzI3Njc2NzY3NjMyFxYVFAcGBwYHBgcGIyInJicmJyY1NDc2M0IGAykgUE5IypOFR0NJToqYxlQmPyEoBw0IBwGZGBYBHBccLSIdEQ8gJD9aCAYMDQYLCAcL
BhAZEAQZFyAuHyYCEGgQBQsoIjEvJigJgRoCLCdMBHF+RB4YDQ1iWp6UsrymrmVvBgkgJUmR4NbTGispRxMMJIwyHhkrJT43M1s8RANPFA8uLRIdFAwlPBwH
BQUKCxUEBS+nGgkSCQgHCAynSQYGHg0MAAAAAwAnAB0FggWkADUARwBpADC4AI0rALgAAC+4ADMvuABlL7oANQAJAJAruAAJELgAFdC4ABUvAboASABbAJAr
MDEAFxIRFAcGBwYjIicmJyYjIgcGBwYjIicmJyY1NDc2NzYzMhcWFxYzMjc2NTQ1JjU0NzY3NjMABwYVFBcWMzI3Njc2NTQnJiMABwYHBiMiJyYnJjU0NzY3
Njc2NTQnJicmNTQ3NjMyFxYVBAAFDQMBZTpcKRUSEhsVDAsiQTg4dVdPKykoK05WdERMDRcUCAsDAgEHB0AuWf64JSEgIzkUEBMDCREPGQNCCwoOEyQSFCEN
EwoGEBEHCxktHSAoJDNIHxsFo3D+8/4ozc1fJBQKCBgjCiASD01FenKFhXF4RUsaBQ4NFQ4uFzI1G1wsLREN/QYrJTIxJy0KDBVCYhsPDgInQDgqMg0WDBEQ
DAwIDxEJDw0RBAgbHiw1HxwtLEMAAAACAEH//gToBYMAKABGADxAOQYIAgMJBwICBAMCaQAFBQBhAAAAEk0ABAQBYQABARcBTikpAAApRilFPjw5Ny8tACgA
J0cqKAoHGSsBNTQ3Njc2NzYzMhcWFxYVFAcGBwYjIicmJyYnJgMGIyciJyY1NDc2NwUVFBcWMzI3Njc2NTQnJiMiBwYHFhcWFxYVFAcGIwFEBgMpIFBOSMqS
hkdDSk2KmMZUJj8hKQYQCGNIMBcLCQoNHQI6HBccLSIdEQ8gJD8mFxYFWSwhCwcKDiMDV1+7fkQeGA0NYlqelLK8pq5lbwYJICVJsQEbAgEnITQxHSUB6wYy
HhkrJT43M1s8RCIgOQIDAyUXNzIZIwAAAAIAJwAdBJgFpAARAF0AU7gAjSsAugAcACcAkCu4ABwQuAAS0LgAEi+4ABwQuAAe0LgAHi+4ACcQuABS0LgAUi+4
ACcQuABU0LgAVC+4ABwQuABb0LgAWy+4AFQQuABd3DAxAAcGFRQXFjMyNzY3NjU0JyYjEzY3Njc2MzIXFhcWFxYXFhUUBwYrARYRFAcGBwYjIicmJyYjIgcG
BwYjIicmJyY1NDc2NzYzMhcWFxYzMjc2PQEGIyciJyY1NDM2MwH/JSEgIzkUEBMDCREPGTQCBAdALlm5BQEBMB8rDggMEi0/BQMBZTpcKRUSEhsVDAsiQTg4
dVdPKykoK05WdERMDRcUCAsDAvd1Ph0OC0KZkQKpKyUyMSctCgwVQmIbDw4CcCYZLRENcA4QAQICIhQwLRYg2f7gzc1fJBQKCBgjCiASD01FenKFhXF4RUsa
BQ4NFQ4uDgMBIx0uZwEAAAACAD4APgO+BpYAVwBuADO4AI0rALoAXwBqAJAruABqELgAWNC4AFgvuABfELgAYdC4AGEvuABqELgAbNC4AGwvMDESNzY3Njc2
NzYzMhcWFxYVFAcGBwYHBgciByIHBhUUFxYzNjc2MzIXFhUUBwYHBgcGBwYVFBcWMzI3Njc2MzIXFhcWFRQHBgcGIyInJicCETQ3NjU0JyY1EyInJjU0OwEg
FxYXFhUUBwYrASIHBiNACQwdLEctVJXROSMyEB4SGT5EiTUaBgsfCwsKChhJKxgYKRkXDA0YKT1QEhgHCBYVV0glQCoqHxsPDVtntcR5UCYrCSEDAQEBrBEI
ByeyARJSGQgFBwsaSESPkUYEpB0kGSMSCwgPCg8mRVhGJzYICQoEAgEJCSMdDAwDDQcvKjcmGh0ECAsOCAgYIhAUEA4FCi0lPzY0eRUYFhgfI1sBQAEoezQX
GQ4cHQ8BWCEaK14GAh8SLCkVHAIDAAAAAAMAKQBsA8AGQAA1AEUAXACeuACNKwC6AE0AWACQK7oANQBBAJArugA5AA0AkCu4AA0QuAAL0LgACy+4AFgQuABG
0LgARi+4AE0QuABP0LgATy+4AFgQuABa0LgAWi8BugAFAD0AkCtBBQDaAD0A6gA9AAJdQRsACQA9ABkAPQApAD0AOQA9AEkAPQBZAD0AaQA9AHkAPQCJAD0A
mQA9AKkAPQC5AD0AyQA9AA1dMDEAFxYXFhcUBwYHBgcGBwYHBhUUFxYzMjc2NzY3NjMyFxYXFhUUBwYHBiMiJyYnJjU0NzY3NjMCFxYzMjc2NTQnJiMiBwYV
AyInJjU0OwEgFxYXFhUUBwYrASIHBiMCdVFVMTYBFxgpLThyahoNDSQiNSw0HjsMBRARKCgkFxgUQGlrdINteURMNDdqdKJ+FxEqPxokFxsrNCEdnBEIByey
ARJSGQgFBwsaSESPkUYFTicqTlZ2RkZJLTIEBwIBEA8YMxwbEgocBgMHJyM3NzAsGU8vMEFJi53inoGLTlX+TgsICg0mHRUXGhghAb8hGiteBgIfEiwpFRwC
AwAAAgA+AD4DvgbKAFcAeQBeuACNKwC6AF8AcQCQKwG6AGsAYwCQK0EFANoAYwDqAGMAAl1BGwAJAGMAGQBjACkAYwA5AGMASQBjAFkAYwBpAGMAeQBjAIkA
YwCZAGMAqQBjALkAYwDJAGMADV0wMRI3Njc2NzY3NjMyFxYXFhUUBwYHBgcGByIHIgcGFRQXFjM2NzYzMhcWFRQHBgcGBwYHBhUUFxYzMjc2NzYzMhcWFxYV
FAcGBwYjIicmJwIRNDc2NTQnJjUAFxYXFhcWMzI3Njc0NzYzMhcWFRQHBgcGIyInJicmNTQzQAkMHSxHLVSV0TkjMhAeEhk+RIk1GgYLHwsLCgoYSSsYGCkZ
FwwNGCk9UBIYBwgWFVdIJUAqKh8bDw1bZ7XEeVAmKwkhAwEBAQEsGyEBBBwaIiIWGgEZGSIqHSEqJkI9RkA+QyguXgSkHSQZIxILCA8KDyZFWEYnNggJCgQC
AQkJIx0MDAMNBy8qNyYaHQQICw4ICBgiEBQQDgUKLSU/NjR5FRgWGB8jWwFAASh7NBcZDhwdDwJNBgYMLBsYGR00BwUFCAkSQjItGRgXGCowPCwAAAAAAwAp
AGwDwAZ0ADUARQBnAI64AI0rALoATQBfAJArugA5AA0AkCu6ADUAQQCQK7gADRC4AAvQuAALLwG6AFkAUQCQK0EFANoAUQDqAFEAAl1BGwAJAFEAGQBRACkA
UQA5AFEASQBRAFkAUQBpAFEAeQBRAIkAUQCZAFEAqQBRALkAUQDJAFEADV24AFEQuAAF3LgAURC4AD3QuAA9LzAxABcWFxYXFAcGBwYHBgcGBwYVFBcWMzI3
Njc2NzYzMhcWFxYVFAcGBwYjIicmJyY1NDc2NzYzAhcWMzI3NjU0JyYjIgcGFQIXFhcWFxYzMjc2NzQ3NjMyFxYVFAcGBwYjIicmJyY1NDMCdVFVMTYBFxgp
LThyahoNDSQiNSw0HjsMBRARKCgkFxgUQGlrdINteURMNDdqdKJ+FxEqPxokFxsrNCEdHBshAQQcGiIiFhoBGRkiKh0hKiZCPUZAPkMoLl4FTicqTlZ2RkZJ
LTIEBwIBEA8YMxwbEgocBgMHJyM3NzAsGU8vMEFJi53inoGLTlX+TgsICg0mHRUXGhghArQGBgwsGxgZHTQHBQUICRJCMi0ZGBcYKjA8LAAAAgA+AD4Dvgbt
AFcAZwBmuACNKwC6AGcASQCQK7gASRC4AF/cAboAWwBjAJArQQUA2gBjAOoAYwACXUEbAAkAYwAZAGMAKQBjADkAYwBJAGMAWQBjAGkAYwB5AGMAiQBjAJkA
YwCpAGMAuQBjAMkAYwANXTAxEjc2NzY3Njc2MzIXFhcWFRQHBgcGBwYHIgciBwYVFBcWMzY3NjMyFxYVFAcGBwYHBgcGFRQXFjMyNzY3NjMyFxYXFhUUBwYH
BiMiJyYnAhE0NzY1NCcmNQAXFhUUBwYjIicmNTQ3NjNACQwdLEctVJXROSMyEB4SGT5EiTUaBgsfCwsKChhJKxgYKRkXDA0YKT1QEhgHCBYVV0glQCoqHxsP
DVtntcR5UCYrCSEDAQEBAgAtMjArP0MwNTIuQQSkHSQZIxILCA8KDyZFWEYnNggJCgQCAQkJIx0MDAMNBy8qNyYaHQQICw4ICBgiEBQQDgUKLSU/NjR5FRgW
GB8jWwFAASh7NBcZDhwdDwJzJClGQSUiJChBQigkAAMAKQBsA8AGlwA1AEUAVQDSuACNKwC6AFUATQCQK7oAOQANAJArugA1AEEAkCu4AA0QuAAL0LgACy8B
ugAFAD0AkCtBBQDaAD0A6gA9AAJdQRsACQA9ABkAPQApAD0AOQA9AEkAPQBZAD0AaQA9AHkAPQCJAD0AmQA9AKkAPQC5AD0AyQA9AA1dugBJAD0ABRESObgA
SS+4AFHcQQUA2gBRAOoAUQACXUEbAAkAUQAZAFEAKQBRADkAUQBJAFEAWQBRAGkAUQB5AFEAiQBRAJkAUQCpAFEAuQBRAMkAUQANXTAxABcWFxYXFAcGBwYH
BgcGBwYVFBcWMzI3Njc2NzYzMhcWFxYVFAcGBwYjIicmJyY1NDc2NzYzAhcWMzI3NjU0JyYjIgcGFRIXFhUUBwYjIicmNTQ3NjMCdVFVMTYBFxgpLThyahoN
DSQiNSw0HjsMBRARKCgkFxgUQGlrdINteURMNDdqdKJ+FxEqPxokFxsrNCEduC0yMCs/QzA1Mi5BBU4nKk5WdkZGSS0yBAcCARAPGDMcGxIKHAYDBycjNzcw
LBlPLzBBSYud4p6Bi05V/k4LCAoNJh0VFxoYIQLaJClGQSUiJChBQigkAAAAAQA+/ooDvgVWAHsAGLgAjSsAugBlAHcAkCsBugBjAAAAkCswMQQ3BiMiJyYn
AhE0NzY1NCcmNTQ3Njc2NzY3NjMyFxYXFhUUBwYHBgcGByIHIgcGFRQXFjM2NzYzMhcWFRQHBgcGBwYHBhUUFxYzMjc2NzYzMhcWFxYVFAcGBwYHBgcGBwYH
BhUUFzI3Njc2NzYzMhcWFRQHBgcGIyInJjUB+j67dFAmKwkhAwEBAQkMHSxHLVSV0TkjMhAeEhk+RIk1GgYLHwsLCgoYSSsYGCkZFwwNGCk9UBIYBwgWFVdI
JUAqKh8bDw1bFh4DBBIPCA0NBwkWDxAKERAIDgwjIiIHGUM/S2Q5OWa7Fh8jWwFAASh7NBcZDhwdDysdJBkjEgsIDwoPJkVYRic2CAkKBAIBCQkjHQwMAw0H
Lyo3JhodBAgLDggIGCIQFBAOBQotJT82NHkVBgUGBh0nFywtEBIPGAENBxMRBwonKCoTE0QnJTU0XQAAAAIAKf7rA8AFTwAPAGMAjLgAjSsAugBNAF8AkCu6
AB0ACwCQK7oAAwArAJAruAArELgAKdC4ACkvAboASwAQAJArugAHABAASxESObgABy9BBQDaAAcA6gAHAAJdQRsACQAHABkABwApAAcAOQAHAEkABwBZAAcA
aQAHAHkABwCJAAcAmQAHAKkABwC5AAcAyQAHAA1duAAj3DAxABcWMzI3NjU0JyYjIgcGFRI3JicmJyY1NDc2NzYzMhcWFxYXFAcGBwYHBgcGBwYVFBcWMzI3
Njc2NzYzMhcWFxYVFAcGBwYHBgcGFRQXMjc2NzY3NjMyFxYVFAcGBwYjIicmNQGXFxEqPxokFxsrNCEdXiaBbHZDSzQ3anSiYFFVMTYBFxgpLThyahoNDSQi
NSw0HjsMBRARKCgkFxgUPWUNEA0HCRUQEAoREAgNDSIjIgcZQz9MYzk5A5wLCAoNJh0VFxoYIfwvggJCSYuc4J6Bi05VJypOVnZGRkktMgQHAgEQDxgzHBsS
ChwGAwcnIzc3MCwZTC8eOi0QEg8YAQ0HExEHCicoKhMTRCclNTRdAAAAAAIAPgA+A74HIABXAIMAD7gAjSsAugBfAHcAkCswMRI3Njc2NzY3NjMyFxYXFhUU
BwYHBgcGByIHIgcGFRQXFjM2NzYzMhcWFRQHBgcGBwYHBhUUFxYzMjc2NzYzMhcWFxYVFAcGBwYjIicmJwIRNDc2NTQnJjUAFxYXFhcWMzI3Njc2NzY3NjMy
FxYVFAcGBwYHBgcGIyInJicmJyY1NDc2M0AJDB0sRy1UldE5IzIQHhIZPkSJNRoGCx8LCwoKGEkrGBgpGRcMDRgpPVASGAcIFhVXSCVAKiofGw8NW2e1xHlQ
JisJIQMBAQEBgggGDA0GCwgHCwYQGRAEGRcgLh8mAhBoEAULKCIxLyYoCYEaAiwnTASkHSQZIxILCA8KDyZFWEYnNggJCgQCAQkJIx0MDAMNBy8qNyYaHQQI
Cw4ICBgiEBQQDgUKLSU/NjR5FRgWGB8jWwFAASh7NBcZDhwdDwKmFA8uLRIdFAwlPBwHBQUKCxUEBS+nGgkSCQgHCAynSQYGHg0MAAAAAAMAKQBsA8AGygA1
AEUAcQB6uACNKwC6AE0AZQCQK7oAOQANAJArugA1AEEAkCu4AA0QuAAL0LgACy8BugAFAD0AkCtBBQDaAD0A6gA9AAJdQRsACQA9ABkAPQApAD0AOQA9AEkA
PQBZAD0AaQA9AHkAPQCJAD0AmQA9AKkAPQC5AD0AyQA9AA1dMDEAFxYXFhcUBwYHBgcGBwYHBhUUFxYzMjc2NzY3NjMyFxYXFhUUBwYHBiMiJyYnJjU0NzY3
NjMCFxYzMjc2NTQnJiMiBwYVEhcWFxYXFjMyNzY3Njc2NzYzMhcWFRQHBgcGBwYHBiMiJyYnJicmNTQ3NjMCdVFVMTYBFxgpLThyahoNDSQiNSw0HjsMBRAR
KCgkFxgUQGlrdINteURMNDdqdKJ+FxEqPxokFxsrNCEdOggGDA0GCwgHCwYQGRAEGRcgLh8mAhBoEAULKCIxLyYoCYEaAiwnTAVOJypOVnZGRkktMgQHAgEQ
DxgzHBsSChwGAwcnIzc3MCwZTy8wQUmLneKegYtOVf5OCwgKDSYdFRcaGCEDDRQPLi0SHRQMJTwcBwUFCgsVBAUvpxoJEgkIBwgMp0kGBh4NDAAAAAIAEABY
BAAHIABFAHEAXrgAjSsAugBRAGkAkCsBugA7ACEAkCtBBQDaACEA6gAhAAJdQRsACQAhABkAIQApACEAOQAhAEkAIQBZACEAaQAhAHkAIQCJACEAmQAhAKkA
IQC5ACEAyQAhAA1dMDESNzY3NjMyFxYXFhUUBwYHIiMGBwYHBhUUFxYXFjMyNzY1NCcmIyIHBiMiJyY1NDc2NzY3NjMyFxYXFhUUBwYjIicmJyY1ACcmNTQ3
Njc2NzYzMhcWFxYXFhcWFRQHBiMiJyYnJicmJyYjIgcGBwYHBiMRS0+Qn9Q/OTAZFxITJwIDWy2VRz4VFygtOzoyOg4PFgkQHh07HRchG0UnLDcjSystGBh2
d+OqgHZBPgEuJywCGoEJKCYvMSIoCwUQaBACJh8uIBcZBBAZEAYLBwgLBw0MBQhBA2GXoFxmDApHR1pKJSYBAQQQST9kQT1BJioWGScaFRcECTQqPTEaFRIK
CAovMG5qV79kZVlRjoifAxoMDR4GBkmnDAgICQkSCRmnMAQEFQwJBAUHHDwlDBUfEi8sDhQAAAMAGQALA+cHCABFAFkAhQBuuACNKwC6AGUAfQCQK7oAWQA1
AJArugBBAE8AkCsBugBVADsAkCtBGwAGAFUAFgBVACYAVQA2AFUARgBVAFYAVQBmAFUAdgBVAIYAVQCWAFUApgBVALYAVQDGAFUADV1BBQDVAFUA5QBVAAJd
MDEANzY3NjMyFxYXFhUWFRQHBgcGBwYjIicmJyY1NDc2NzYzMhcWFxYXFjMyNzY3NjU0IyIHBiMiJyYnJjU0NzY3NjMyFxYzAjc2NzY1NCcmIyIHBgcGFRQX
FjMCJyY1NDc2NzY3NjMyFxYXFhcWFxYVFAcGIyInJicmJyYnJiMiBwYHBgcGIwJvCBQgHU5aNTMDAQsUGDg/anWreWVvQBMfHSotJRANBAg7IDcrLCYfFBEQ
BwhESV9RTS4uNjRWWGAoPiUPHA0OBAQICRouJiIUEiAlQeonLAIagQkoJi8xIigLBRBoEAImHy4gFxkEEBkQBgsHCAsHDQwFCEEFMw4qDAsuLUwHD+Nzuoil
cIBDSSouWBomMDg0JCUIAwUjDhkZFSMfGRkEIjUzVldkf25pPz8SC/4CDA4jHkY9FBQYFSMiIjAfIwKEDA0eBgZJpwwICAkJEgkZpzAEBBUMCQQFBxw8JQwV
HxIvLA4UAAIAEABYBAAGygBFAGcAtrgAjSsAugBNAF8AkCsBugBZAFEAkCtBBQDaAFEA6gBRAAJdQRsACQBRABkAUQApAFEAOQBRAEkAUQBZAFEAaQBRAHkA
UQCJAFEAmQBRAKkAUQC5AFEAyQBRAA1dugAhAFEAWRESObgAIS9BBQDaACEA6gAhAAJdQRsACQAhABkAIQApACEAOQAhAEkAIQBZACEAaQAhAHkAIQCJACEA
mQAhAKkAIQC5ACEAyQAhAA1duAA73DAxEjc2NzYzMhcWFxYVFAcGByIjBgcGBwYVFBcWFxYzMjc2NTQnJiMiBwYjIicmNTQ3Njc2NzYzMhcWFxYVFAcGIyIn
JicmNQAXFhcWFxYzMjc2NzQ3NjMyFxYVFAcGBwYjIicmJyY1NDMRS0+Qn9Q/OTAZFxITJwIDWy2VRz4VFygtOzoyOg4PFgkQHh07HRchG0UnLDcjSystGBh2
d+OqgHZBPgFlGyEBBBwaIiIWGgEZGSIqHSEqJkI9RkA+QyguXgNhl6BcZgwKR0daSiUmAQEEEEk/ZEE9QSYqFhknGhUXBAk0Kj0xGhUSCggKLzBuale/ZGVZ
UY6InwQPBgYMLBsYGR00BwUFCAkSQjItGRgXGCowPCwAAwAZAAsD5waoAEUAWQB7AQa4AI0rALoAYQBzAJArugBZADUAkCu6AEEATwCQKwG6AFMAeQCQK7oA
BQBlAJArQQUA2gBlAOoAZQACXUEbAAkAZQAZAGUAKQBlADkAZQBJAGUAWQBlAGkAZQB5AGUAiQBlAJkAZQCpAGUAuQBlAMkAZQANXbgAZRC4AC/QuAAvL0Eb
AAYAUwAWAFMAJgBTADYAUwBGAFMAVgBTAGYAUwB2AFMAhgBTAJYAUwCmAFMAtgBTAMYAUwANXUEFANUAUwDlAFMAAl26AFUAeQBTERI5uABVL7gAO9y4AGUQ
uABJ0LgASS+4AGUQuABL0LgASy+4AFMQuABd0LgAXS+4AAUQuABt0DAxADc2NzYzMhcWFxYVFhUUBwYHBgcGIyInJicmNTQ3Njc2MzIXFhcWFxYzMjc2NzY1
NCMiBwYjIicmJyY1NDc2NzYzMhcWMwI3Njc2NTQnJiMiBwYHBhUUFxYzAhcWFxYXFjMyNzY3NDc2MzIXFhUUBwYHBiMiJyYnJjU0MwJvCBQgHU5aNTMDAQsU
GDg/anWreWVvQBMfHSotJRANBAg7IDcrLCYfFBEQBwhESV9RTS4uNjRWWGAoPiUPHA0OBAQICRouJiIUEiAlQbMbIQEEHBoiIhYaARkZIiodISomQj1GQD5D
KC5eBTMOKgwLLi1MBw/jc7qIpXCAQ0kqLlgaJjA4NCQlCAMFIw4ZGRUjHxkZBCI1M1ZXZH9uaT8/Egv+AgwOIx5GPRQUGBUjIiIwHyMDbwYGDCwbGBkdNAcF
BQgJEkIyLRkYFxgqMDwsAAAAAAIAEABYBAAG7QBFAFUA7LgAjSsAugBGAD8AkCu4AD8QuABN3AG4AFYvuAAhL7gAVhC4AFHQuABRL7gASdxBGwAGAEkAFgBJ
ACYASQA2AEkARgBJAFYASQBmAEkAdgBJAIYASQCWAEkApgBJALYASQDGAEkADV1BBQDVAEkA5QBJAAJduAAF0LgABS+4AEkQuAAT0LgAEy9BBQDaACEA6gAh
AAJdQRsACQAhABkAIQApACEAOQAhAEkAIQBZACEAaQAhAHkAIQCJACEAmQAhAKkAIQC5ACEAyQAhAA1duAAhELgAI9C4ACMvuABJELgAJ9C4ACEQuAA73DAx
Ejc2NzYzMhcWFxYVFAcGByIjBgcGBwYVFBcWFxYzMjc2NTQnJiMiBwYjIicmNTQ3Njc2NzYzMhcWFxYVFAcGIyInJicmNQAXFhUUBwYjIicmNTQ3NjMRS0+Q
n9Q/OTAZFxITJwIDWy2VRz4VFygtOzoyOg4PFgkQHh07HRchG0UnLDcjSystGBh2d+OqgHZBPgI5LTIwKz9DMDUyLkEDYZegXGYMCkdHWkolJgEBBBBJP2RB
PUEmKhYZJxoVFwQJNCo9MRoVEgoICi8wbmpXv2RlWVGOiJ8ENSQpRkElIiQoQUIoJAAAAAADABkACwPnBsIARQBZAGkAiLgAjSsAugBpABUAkCu6AFkANQCQ
K7oAQQBPAJAruAAVELgAYdwBugBVADsAkCtBGwAGAFUAFgBVACYAVQA2AFUARgBVAFYAVQBmAFUAdgBVAIYAVQCWAFUApgBVALYAVQDGAFUADV1BBQDVAFUA
5QBVAAJdugBlADsAVRESObgAZS+4AF3cMDEANzY3NjMyFxYXFhUWFRQHBgcGBwYjIicmJyY1NDc2NzYzMhcWFxYXFjMyNzY3NjU0IyIHBiMiJyYnJjU0NzY3
NjMyFxYzAjc2NzY1NCcmIyIHBgcGFRQXFjMSFxYVFAcGIyInJjU0NzYzAm8IFCAdTlo1MwMBCxQYOD9qdat5ZW9AEx8dKi0lEA0ECDsgNyssJh8UERAHCERJ
X1FNLi42NFZYYCg+JQ8cDQ4EBAgJGi4mIhQSICVBIS0yMCs/QzA1Mi5BBTMOKgwLLi1MBw/jc7qIpXCAQ0kqLlgaJjA4NCQlCAMFIw4ZGRUjHxkZBCI1M1ZX
ZH9uaT8/Egv+AgwOIx5GPRQUGBUjIiIwHyMDjCQpRkElIiQoQUIoJAAAAAIAEP5XBAAFWwBFAGcAObgAjSsAuAAnRVi4AGMvG7kAYwArPlm6AAUASwCQKwG6
AEYAWQCQK7gARhC4ACHQuABGELgAO9wwMRI3Njc2MzIXFhcWFRQHBgciIwYHBgcGFRQXFhcWMzI3NjU0JyYjIgcGIyInJjU0NzY3Njc2MzIXFhcWFRQHBiMi
JyYnJjUABwYHBiMiJyYnJjU0NzY3Njc2NTQnJicmNTQ3NjMyFxYVEUtPkJ/UPzkwGRcSEycCA1stlUc+FRcoLTs6MjoODxYJEB4dOx0XIRtFJyw3I0srLRgY
dnfjqoB2QT4C5AsKDhMkEhQhDRMKBhARBwsZLR0gKCQzSB8bA2GXoFxmDApHR1pKJSYBAQQQST9kQT1BJioWGScaFRcECTQqPTEaFRIKCAovMG5qV79kZVlR
joif/HVAOCoyDRYMERAMDAgPEQkPDREECBseLDUfHC0sQwADABkACwPnB04ARQBZAHsAQLgAjSsAuAB3L7oAXwAVAJArugBZADUAkCu6AEEATwCQKwG6AG0A
WgCQK7gAWhC4ADvcuABaELgAVdC4AFUvMDEANzY3NjMyFxYXFhUWFRQHBgcGBwYjIicmJyY1NDc2NzYzMhcWFxYXFjMyNzY3NjU0IyIHBiMiJyYnJjU0NzY3
NjMyFxYzAjc2NzY1NCcmIyIHBgcGFRQXFjMCNzY3NjMyFxYXFhUUBwYHBgcGFRQXFhcWFRQHBiMiJyY1Am8IFCAdTlo1MwMBCxQYOD9qdat5ZW9AEx8dKi0l
EA0ECDsgNyssJh8UERAHCERJX1FNLi42NFZYYCg+JQ8cDQ4EBAgJGi4mIhQSICVBkQsKDhIkExMiDRIJBhARBwsZLR0gKCQ0RSAcBTMOKgwLLi1MBw/jc7qI
pXCAQ0kqLlgaJjA4NCQlCAMFIw4ZGRUjHxkZBCI1M1ZXZH9uaT8/Egv+AgwOIx5GPRQUGBUjIiIwHyMDREA4KjINFgwREAwMCA8RCQ8NEQQIGx0tNR8cLCZK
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
1wISDCkvHTIwklRHHRUCAQEcGDIoScABCAUZFx4fFxgCAgEBAwIbGComMV86TQw8HQ4LQgUZDw01FhASG0cDAQYCIhQwLRYgAQM7TCAVFwoSYFCUb6QtVCwU
RiUiDQpne2lMOB8cHR8zHC4aODwdTiobERAHBxUbPgImAaABIx0uZwAAAAIAEABmAk4GigAhAFgA4rgAjSsAugAlAE0AkCu6AC0AQwCQK7gAJRC4ADnQuAA5
L7gAQxC4AFTQuABULwG4AFkvuAAxL7gAWRC4AFjQuABYL7gAT9y4ACXQuAAlL0EFANoAMQDqADEAAl1BGwAJADEAGQAxACkAMQA5ADEASQAxAFkAMQBpADEA
eQAxAIkAMQCZADEAqQAxALkAMQDJADEADV24ADEQuAAv0LgALy+4ADEQuAAz0LgAMy+4ADEQuAA10LgANS+4ADEQuAA/3LgAPdC4AD0vuAAxELgAQ9C4AEMv
uABPELgATdC4AE0vMDESNTQTNjc2NzY3NjMyFxYXFhcWFxYVEAcGBwYHBiMiJyYnAjc2MzIXFhcWFxYzMjc2NTQnJjU0NzYzMhcWFxYVFAcGIyInJicmJyYn
JiMiFRcUBwYjIicmNVAYBAEDJR86JkRAHSMREAcHBAMPBRQWIT1EXzVFA0EyL1BAKRgbDAYJCQ4JBwEBHRkkIRYaAgItMlssIyAdBQ0OBwsGDgESFDE1FRAB
Fj3KAgxTIDshGgoGCQofHkFDjYma/rRzJBsdChIZIUsFOzMvIRQsFAYLGBMRBAQDBBgPDQsMFhMTXjk/FBEjBxEUBwwxGBwOEB8ZMwAC//UADwIzBUwAGwBS
AOK4AI0rALoAHwBHAJArugAnAD0AkCu4AB8QuAAz0LgAMy+4AD0QuABO0LgATi8BuABTL7gAKy+4AFMQuABS0LgAUi+4AEncuAAf0LgAHy9BBQDaACsA6gAr
AAJdQRsACQArABkAKwApACsAOQArAEkAKwBZACsAaQArAHkAKwCJACsAmQArAKkAKwC5ACsAyQArAA1duAArELgAKdC4ACkvuAArELgALdC4AC0vuAArELgA
L9C4AC8vuAArELgAOdy4ADfQuAA3L7gAKxC4AD3QuAA9L7gASRC4AEfQuABHLzAxEzY3NjMyFxYXFhcSFxUUBwYjIicmJyYnJicmNQI3NjMyFxYXFhcWMzI3
NjU0JyY1NDc2MzIXFhcWFRQHBiMiJyYnJicmJyYjIhUXFAcGIyInJjVRAUAuaE0pNgYCBScNSjxbTy87AwQJDQUIWzIvUEApGBsMBgkJDgkHAQEdGSQhFhoC
Ai0yWywjIB0FDQ4HCwYOARIUMTUVEAN8QBcRFBtBGzf+LukDLBYTFBg1QIO6XZt6AYozLyEULBQGCxgTEQQEAwQYDw0LDBYTE145PxQRIwcRFAcMMRgcDhAf
GTMAAAAC//wAZgJhBh4AIQA4AIK4AI0rALoAKQA0AJAruAA0ELgAItC4ACIvuAApELgAK9C4ACsvuAA0ELgANtC4ADYvAboALwAmAJArQRsABgAvABYALwAm
AC8ANgAvAEYALwBWAC8AZgAvAHYALwCGAC8AlgAvAKYALwC2AC8AxgAvAA1dQQUA1QAvAOUALwACXTAxEjU0EzY3Njc2NzYzMhcWFxYXFhcWFRAHBgcGBwYj
IicmJwMiJyY1NDsBIBcWFxYVFAcGKwEiBwYjUBgEAQMlHzomREAdIxEQBwcEAw8FFBYhPURfNUUDNREIByeyARJSGQgFBwsaSESPkUYBFj3KAgxTIDshGgoG
CQofHkFDjYma/rRzJBsdChIZIUsEbSEaK14GAh8SLCkVHAIDAAAAAv/hAA8CRgTgABsAMgAjQCAAAgQBAwACA2cAAAABYQABARcBThwcHDIcLD8rIwUHGSsT
Njc2MzIXFhcWFxIXFRQHBiMiJyYnJicmJyY1JyInJjU0OwEgFxYXFhUUBwYrASIHBiNRAUAuaE0pNgYCBScNSjxbTy87AwQJDQUITxEIByeyARJSGQgFBwsa
SESPkUYDfEAXERQbQRs3/i7pAywWExQYNUCDul2berwhGiteBgIfEiwpFRwCAwACABkAZgJFBlIAIQBDAF64AI0rALoAKQA7AJArAboANQAtAJArQQUA2gAt
AOoALQACXUEbAAkALQAZAC0AKQAtADkALQBJAC0AWQAtAGkALQB5AC0AiQAtAJkALQCpAC0AuQAtAMkALQANXTAxEjU0EzY3Njc2NzYzMhcWFxYXFhcWFRAH
BgcGBwYjIicmJxIXFhcWFxYzMjc2NzQ3NjMyFxYVFAcGBwYjIicmJyY1NDNQGAQBAyUfOiZEQB0jERAHBwQDDwUUFiE9RF81RQNLGyEBBBwaIiIWGgEZGSIq
HSEqJkI9RkA+QyguXgEWPcoCDFMgOyEaCgYJCh8eQUONiZr+tHMkGx0KEhkhSwViBgYMLBsYGR00BwUFCAkSQjItGRgXGCowPCwAAAAC//4ADwIqBRQAGwA9
AF64AI0rALoAIwA1AJArAboALwAnAJArQQUA2gAnAOoAJwACXUEbAAkAJwAZACcAKQAnADkAJwBJACcAWQAnAGkAJwB5ACcAiQAnAJkAJwCpACcAuQAnAMkA
JwANXTAxEzY3NjMyFxYXFhcSFxUUBwYjIicmJyYnJicmNRIXFhcWFxYzMjc2NzQ3NjMyFxYVFAcGBwYjIicmJyY1NDNRAUAuaE0pNgYCBScNSjxbTy87AwQJ
DQUIMRshAQQcGiIiFhoBGRkiKh0hKiZCPUZAPkMoLl4DfEAXERQbQRs3/i7pAywWExQYNUCDul2begGxBgYMLBsYGR00BwUFCAkSQjItGRgXGCowPCwAAQBQ
/pgCWwUjAD8AGLgAjSsAugApADsAkCsBugAnAAAAkCswMRY3JicmNTQTNjc2NzY3NjMyFxYXFhcWFxYVEAcGBwYHBgcGBwYHBhUUFzI3Njc2NzYzMhcWFRQH
BgcGIyInJjWYQYMEAhgEAQMlHzomREAdIxEQBwcEAw8ILAMDEw4JDA0HChYQEAoREAgNDSIjIgcaQj9MYzk5VsMXaCo9ygIMUyA7IRoKBgkKHx5BQ42Jmv60
czghBQUdJxcsLRASDxgBDQcTEQcKJygqExNEJyU1NF0AAgAz/k4CdAWMADcASQAYuACNKwC6ACEAMwCQKwG6AB8AAACQKzAxFjcmJyYnJicmPQE2NzYzMhcW
FxYXEhcVFAcGBwYHBhUUFzI3Njc2NzYzMhcWFRQHBgcGIyInJjUABwYjIicmJyY1NDc2MzIXFhWxPHEEBAkNBQgBQC5oTSk2BgIFJw0/FxcNBwoWEBAKERAI
DQ0iIyIHGkI/TGM5OQEmPjhTNzIzHiFCO1VVPEGjtxFLQIO6XZt6HUAXERQbQRs3/i7pAygXKFItEBIPGAENBxMRBwonKCoTE0QnJTU0XQVlMi0VFygtOlUz
Li40WQAAAAIAUABmAg8GdQAhADEAVrgAjSsAugAxAB0AkCu4AB0QuAAp3AG6ABUAAQCQK7gAFRC4ABHQuAARL7gAFRC4ABPQuAATL7gAARC4ACHQuAAhL7oA
LQABABUREjm4AC0vuAAl3DAxEjU0EzY3Njc2NzYzMhcWFxYXFhcWFRAHBgcGBwYjIicmJwAXFhUUBwYjIicmNTQ3NjNQGAQBAyUfOiZEQB0jERAHBwQDDwUU
FiE9RF81RQMBHy0yMCs/QzA1Mi5BARY9ygIMUyA7IRoKBgkKHx5BQ42Jmv60cyQbHQoSGSFLBYgkKUZBJSIkKEFCKCQAAAABAFEADwIWA+QAGwATQBAAAAAB
YQABARcBTisjAgcYKxM2NzYzMhcWFxYXEhcVFAcGIyInJicmJyYnJjVRAUAuaE0pNgYCBScNSjxbTy87AwQJDQUIA3xAFxEUG0EbN/4u6QMsFhMUGDVAg7pd
m3oAAgBQABIFqAWcACEAWQAYuACNKwC4ACdFWLgAJS8buQAlAC8+WTAxEjU0EzY3Njc2NzYzMhcWFxYXFhcWFRAHBgcGBwYjIicmJwA3NjMyFxYXFhcSFRQH
BgcGIyInJicmJyY1NDc2NzYzMhcWFxYXFhcWFxYzMjc2NTQnJicCJyY1UBgEAQMlHzomREAdIxEQBwcEAw8FFBYhPURfNUUDA2xWOmVIKTINExYbKi1WXod7
YV46OQwBKyVcOBsgFBgNBwsGAwkNCw0QDAwBBhI/DQEBFj3KAgxTIDshGgoGCQofHkFDjYma/rRzJBsdChIZIUsEfB8VHCJQbu7+5aSJaXA8Qj89b26NCwtB
Ix4WDg4QJBQsGQwdDw4SEhoHCCmAAbSNCAgAAAAEADP/+ATVBZEAEQAtAFUAZwAbuACNKwC6AGcAOwCQK7gAZxC4AA3QuAANLzAxAAcGIyInJicmNTQ3NjMy
FxYVATY3NjMyFxYXFhcSFxUUBwYjIicmJyYnJicmNSQXFhcWFxYVFAcGBwYjIicmJyYnJjU0NzY3Njc2NzY1NCcmNTQ3NjMSFxYVFAcGIyInJjU0NzY3NjMB
1z44UzcyMx4hQjtVVTxB/noBQC5oTSk2BgIFJw1KPFtPLzsDBAkNBQgEDRkiEhQFERwiW2S9OCQoGBkMDBkYKUMjJA4NCgZTM20bNDc9N09UNzoeHDAuMwR5
Mi0VFygtOlUzLi40Wf6sQBcRFBtBGzf+LukDLBYTFBg1QIO6XZt6lAcKGRw1rs20YHk5PwoKFxgrK0NJKykDBQ0NGBYomnZHNk8cEgGdLjBRUC8rLjFONSkl
FRQAAAAC//wAEgNXByAANwBjACC4AI0rALgAJ0VYuAADLxu5AAMALz5ZugBDAFsAkCswMQA3NjMyFxYXFhcSFRQHBgcGIyInJicmJyY1NDc2NzYzMhcWFxYX
FhcWFxYzMjc2NTQnJicCJyY1NicmNTQ3Njc2NzYzMhcWFxYXFhcWFRQHBiMiJyYnJicmJyYjIgcGBwYHBiMBYFY6ZUgpMg0TFhsqLVZeh3thXjo5DAErJVw4
GyAUGA0HCwYDCQ0LDRAMDAEGEj8NARInLAIagQkoJi8xIigLBRBoEAImHy4gFxkEEBkQBgsHCAsHDQwFCEEFaB8VHCJQbu7+5aSJaXA8Qj89b26NCwtBIx4W
Dg4QJBQsGQwdDw4SEhoHCCmAAbSNCAi2DA0eBgZJpwwICAkJEgkZpzAEBBUMCQQFBxw8JQwVHxIvLA4UAAAAAv/0//gC0wV5ACcAUwAPuACNKwC6ADMASwCQ
KzAxABcWFxYXFhUUBwYHBiMiJyYnJicmNTQ3Njc2NzY3NjU0JyY1NDc2MyYnJjU0NzY3Njc2MzIXFhcWFxYXFhUUBwYjIicmJyYnJicmIyIHBgcGBwYjAgQZ
IhIUBREcIltkvTgkKBgZDAwZGClDIyQODQoGUzNt6CcsAhqBCSgmLzEiKAsFEGgQAiYfLiAXGQQQGRAGCwcICwcNDAUIQQPzBwoZHDWuzbRgeTk/CgoXGCsr
Q0krKQMFDQ0YFiiadkc2TxwSNwwNHgYGSacMCAgJCRIJGacwBAQVDAkEBQccPCUMFR8SLywOFAAAAgBB/fQEMgVFAE8AcQAcuACNKwC4AG0vugAAAFUAkCsB
ugBQAGMAkCswMQAXFhUUBwYVFDMyNzY3Njc2NzY3NjMyFxYXFhUUBwYHBgcGBwYHBhUUFxYXFhUUBwYHBiMiJwIjIhUUFxYVFAcGBwYjIicmNTQTEjc2NzYz
AAcGBwYjIicmJyY1NDc2NzY3NjU0JyYnJjU0NzYzMhcWFQGRNzcFAw0HDgoTEzAoCxkWGSAmQUMvNRlpYRAJAQQNBAYSeYQYNzFLSjxHHJIXCQECBwg7KEpu
MkkHBgUCSDlfAYULCg4TJBIUIQ0TCgYQEQcLGS0dICgkM0gfGwVFHB45I005Ey0RDB0eRjkSJhIUHyEsMisfHnZaEAgCAw0FBwUIGaiHGSZDQz0oKDgBHh4I
Ey0pYS01FA0QGETDAXwBMaJBHxn5hEA4KjINFgwREAwMCA8RCQ8NEQQIGx4sNR8cLSxDAAACAET99AQqBYIAUAByABy4AI0rALgAbi+6AAMAVgCQKwG6AHIA
ZACQKzAxEjc2MzIXFhcWFxYXFjMyNzY3Njc2MzIXFhcWFRQHBgcGBwYHBgcGFRQXFhcWFxYVFAcGBwYjIicmJyYnJiMiFRQXFhUUBwYjIicmJyYDAi8BAAcG
BwYjIicmJyY1NDc2NzY3NjU0JyYnJjU0NzYzMhcWFUVCNHxIJjIEBQMDBAQPCQwJGkRBEBwpODUmKQ0nSzMYBAcOBQcTP29NGScnJTQ4LCEUI01OGSIMCAcL
PjR8UCUtBQwSEgsBAnMLCg4TJBIUIQ0TCgYQEQcLGS0dICgkM0gfGwVMHhcUGj89jY48Ng8KJWFPEyUkMTUpFxAwSjIbBAgOBwsJDhE2SzUYJSQvOjcnKBgs
VVYhLBQPL0kjWSEcGR5LrQGFAXenFPnQQDgqMg0WDBEQDAwIDxEJDw0RBAgbHiw1HxwtLEMAAAAAAQBEABMEKgWCAFAAD7gAjSsAugADAEcAkCswMRI3NjMy
FxYXFhcWFxYzMjc2NzY3NjMyFxYXFhUUBwYHBgcGBwYHBhUUFxYXFhcWFRQHBgcGIyInJicmJyYjIhUUFxYVFAcGIyInJicmAwIvAUVCNHxIJjIEBQMDBAQP
CQwJGkRBEBwpODUmKQ0nSzMYBAcOBQcTP29NGScnJTQ4LCEUI01OGSIMCAcLPjR8UCUtBQwSEgsBBUweFxQaPz2Njjw2DwolYU8TJSQxNSkXEDBKMhsECA4H
CwkOETZLNRglJC86NycoGCxVViEsFA8vSSNZIRwZHkutAYUBd6cUAAAAAAIAMwARA3gHbAAxAE0AKbgAjSsAuAAnRVi4AAUvG7kABQAvPlm4ACdFWLgABy8b
uQAHAC8+WTAxEjc2NzY3NjMyFxYXFhMWFxYXFjM2NzY3NjMyFxYXFhUUBwYHBgcGIyInJicmJyYnAicABwYHBgcGIyInJicmNTQ3Njc2NzYzMhcWFxYVMxsZ
NStSHxVIHiQEBxIJBQYKESpMHwwLESMzGBIOCRITJVaHt0pULioUEAkNEiAEAiITYTNRRggJGB0cFBQQJ1FvOAcLGCEfFxgFQB8cDgsGAhsfUob+/I1HXCM3
BAsEAQI1KG1CMEQjIQYPERceGz4wYonoAZ7hAZsNQyI2KAQYFyEjGxcNID5XLgYeHCgqIAACAFIADwJCB2EAIQA9ADC4AI0rALoANwARAJAruAARELgAD9C4
AA8vAboAIgAZAJAruAAZELgAG9C4ABsvMDEAFxYXFhcWFxYXFhcUBwYHBiMiJyYnJicCETQ3Njc2NzYzAAcGBwYHBiMiJyYnJjU0NzY3Njc2MzIXFhcWFQFy
KzwCBgsGDAoEBwIhHTQsOFQxPwMBBCEBASEbMh89ASQTYTNRRggJGB0cFBQQJ1FvOAcLGCEfFxgFjxQbRPXEdK2OTHuMHRQRCAgUGTcgTwLxAQUvJC4YEwcE
AQsNQyI2KAQYFyEjGxcNID5XLgYeHCgqIAAAAgAz/fQDeAWcADEAUwBCuACNKwC4AE8vuAAnRVi4AAUvG7kABQAvPlm4ACdFWLgABy8buQAHAC8+WQG6ADIA
RQCQK7gARRC4AAvQuAALLzAxEjc2NzY3NjMyFxYXFhMWFxYXFjM2NzY3NjMyFxYXFhUUBwYHBgcGIyInJicmJyYnAicABwYHBiMiJyYnJjU0NzY3Njc2NTQn
JicmNTQ3NjMyFxYVMxsZNStSHxVIHiQEBxIJBQYKESpMHwwLESMzGBIOCRITJVaHt0pULioUEAkNEiAEAiMLCg4TJBIUIQ0TCgYQEQcLGS0dICgkM0gfGwVA
HxwOCwYCGx9Shv78jUdcIzcECwQBAjUobUIwRCMhBg8RFx4bPjBiiegBnuH5v0A4KjINFgwREAwMCA8RCQ8NEQQIGx4sNR8cLSxDAAACAFL99AIWBY8AIQBD
AG64AI0rALgAPy+6AAAAJwCQK7gAABC4AB/QuAAfLwG6AAMANQCQK0EFANoANQDqADUAAl1BGwAJADUAGQA1ACkANQA5ADUASQA1AFkANQBpADUAeQA1AIkA
NQCZADUAqQA1ALkANQDJADUADV0wMQAXFhcWFxYXFhcWFxQHBgcGIyInJicmJwIRNDc2NzY3NjMSBwYHBiMiJyYnJjU0NzY3Njc2NTQnJicmNTQ3NjMyFxYV
AXIrPAIGCwYMCgQHAiEdNCw4VDE/AwEEIQEBIRsyHz2qCwoOEyQSFCENEwoGEBEHCxktHSAoJDNIHxsFjxQbRPXEdK2OTHuMHRQRCAgUGTcgTwLxAQUvJC4Y
EwcE+TpAOCoyDRYMERAMDAgPEQkPDREECBseLDUfHC0sQwAAAAIAMwARA84FnQAxAFMAQ7gAjSsAuAAnRVi4AAUvG7kABQAvPlm4ACdFWLgABy8buQAHAC8+
WbgAJ0VYuABPLxu5AE8ALz5ZAboAMgBFAJArMDESNzY3Njc2MzIXFhcWExYXFhcWMzY3Njc2MzIXFhcWFRQHBgcGBwYjIicmJyYnJicCJwQHBgcGIyInJicm
NTQ3Njc2NzY1NCcmJyY1NDc2MzIXFhUzGxk1K1IfFUgeJAQHEgkFBgoRKkwfDAsRIzMYEg4JEhMlVoe3SlQuKhQQCQ0SIAQDmgsKDhMkEhQhDRMKBhARBwsZ
LR0gKCQzSB8bBUAfHA4LBgIbH1KG/vyNR1wjNwQLBAECNShtQjBEIyEGDxEXHhs+MGKJ6AGe4UFAOCoyDRYMERAMDAgPEQkPDREECBseLDUfHC0sQwAAAgBS
AA8DZgWQACEAQwAwuACNKwC4AAAvuAAfL7gAPy+6ACEAEQCQK7gAERC4AA/QuAAPLwG6ACIANQCQKzAxABcWFxYXFhcWFxYXFAcGBwYjIicmJyYnAhE0NzY3
Njc2MwQHBgcGIyInJicmNTQ3Njc2NzY1NCcmJyY1NDc2MzIXFhUBcis8AgYLBgwKBAcCIR00LDhUMT8DAQQhAQEhGzIfPQJHCwoOEyQSFCENEwoGEBEHCxkt
HSAoJDNIHxsFjxQbRPXEdK2OTHuMHRQRCAgUGTcgTwLxAQUvJC4YEwcE00A4KjINFgwREAwMCA8RCQ8NEQQIGx4sNR8cLSxDAAIAMwARA3gFnAAxAEEAgLgA
jSsAuAAnRVi4AAUvG7kABQAvPlm4ACdFWLgABy8buQAHAC8+WboAQQA5AJArAboANQA9AJArQQUA2gA9AOoAPQACXUEbAAkAPQAZAD0AKQA9ADkAPQBJAD0A
WQA9AGkAPQB5AD0AiQA9AJkAPQCpAD0AuQA9AMkAPQANXTAxEjc2NzY3NjMyFxYXFhMWFxYXFjM2NzY3NjMyFxYXFhUUBwYHBgcGIyInJicmJyYnAicAFxYV
FAcGIyInJjU0NzYzMxsZNStSHxVIHiQEBxIJBQYKESpMHwwLESMzGBIOCRITJVaHt0pULioUEAkNEiAEAtArMC4pPUAuMzEsPgVAHxwOCwYCGx9Shv78jUdc
IzcECwQBAjUobUIwRCMhBg8RFx4bPjBiiegBnuH+VCMnQz8jICImPkAmIwAAAgBSAA8DhAWPACEAMQByuACNKwC6ADEAKQCQKwG6ACUAGQCQK7gAGRC4ABvQ
uAAbL0EbAAYAJQAWACUAJgAlADYAJQBGACUAVgAlAGYAJQB2ACUAhgAlAJYAJQCmACUAtgAlAMYAJQANXUEFANUAJQDlACUAAl24ACUQuAAt3DAxABcWFxYX
FhcWFxYXFAcGBwYjIicmJyYnAhE0NzY3Njc2MwAXFhUUBwYjIicmNTQ3NjMBcis8AgYLBgwKBAcCIR00LDhUMT8DAQQhAQEhGzIfPQILKzAuKT1ALjIwLD4F
jxQbRPXEdK2OTHuMHRQRCAgUGTcgTwLxAQUvJC4YEwcE/cgkJ0M+JB8iJj5AJiMAAAAAAQCaABEEegWcAE4AKbgAjSsAuAAnRVi4AAkvG7kACQAvPlm4ACdF
WLgACy8buQALAC8+WTAxADcCJzQ3Njc2NzYzMhcWFxYXNjc2MzIXFhcWFRQPAQYHFhcWFxYzNjc2NzYzMhcWFxYVFAcGBwYHBiMiJyYnJicmJw8BBiMiJyYn
JjU0NwECURoEGxk1K1EgFUgeJAQFCEooFRQUFQ0WJBxcOUgEBAULESpMHwwKESQzGBIOCRMSJlWHt0tTLioUEAoECwcvCw4UGRUWJhUCjUYBa8w2HxwOCwYC
Gx9SY389HxARChopHhwYTzE/RDVcIzcECwQBAjUobUIwRCMhBg8RFx4bPjBiNHwHKAkSDxksIhkSAAAAAAEAUQAPA3kFjwA/ADu4AI0rALoACwAsAJAruAAL
ELgACdC4AAkvugARACwACxESObgALBC4ACrQuAAqL7oANAAsAAsREjkwMRI3AjU0NzY3Njc2MzIXFhcWFzY3NjMyFxYXFhUUDwEGBxYXFhcWFxQHBgcGIyIn
JicmJyYnBwYjIicmJyY1NDe8VxABASEbMx49VCw8AQQFKBkVFhMWDRcqF1QvOwQJCgQGAiEcNC04UzI/AgIDBAIrDBETGRYXLRECKVsBkcMvJC4YEwcEFBtE
kX0nGBQPCRYpIBkYVzE9QnCOTHuMHRQRCAgUGTcgT04rLQwPDRYsJBYSAAIARQAQBMYHbABPAGsAJ7gAjSsAugBlAEcAkCu4AEcQuAAz0LgAMy+4AEcQuABJ
0LgASS8wMTY1EBM0NTY3Njc2MzIXFhcWFxYXFhcWMzI3NjU0JyY1NDc2NzYzMhcWFxYXFhUQAwYHBiMiJyYnAicmIyIVFBcWFRQHBgcGIycjIicmJyYnAAcG
BwYHBiMiJyYnJjU0NzY3Njc2MzIXFhcWFUUMAiAdOi1QTSwxHyAXBhA5ITsZCwQEAQIBAT8va0wpLhUVAQIYCC4xaUosPBalTh0PFQcHFRMpH0E1JS8ZIxQW
AwNoE2EzUUYICRgdHBQUECdRbzgHCxghHxcY++oBBAHnCgRNKSUPCwsMHyA9DiucTIcZFTQqXGc0KCNCGRMLDB8gPJuG/h7+82g4OQwQKAEsoTthLHR9Mkol
IQwJAQUIFxoyBiQNQyI2KAQYFyEjGxcNID5XLgYeHCgqIAACAFAATARhBvgAQABcAA+4AI0rALoAVgAtAJArMDEAFxYzMjc2NzYzMhcWFxYXFBcUBwYHBiMi
JyYnAicmJyYjIgcGFRQXFhUUBwYjIicmJyYnAjU0NzY3NjMyFxYdAQAHBgcGBwYjIicmJyY1NDc2NzY3NjMyFxYXFhUB4gMCCAcjNyM+M6hdSRwPAwEhHTot
TqUEAgMJDAgaFx8gFhkICj8walUzQQMCBhgBAj8qYlctPwGnE2EzUUYICRgdHBQUECdRbzgHCxghHxcYBK0HBxIdDRexi/aK6B0MRiYhDQpfHVYBKk42Hhse
IDMos/NKPBcSFBk3Nn4CH+BAMz8WDhMaQwsBcw1DIjYoBBgXISMbFw0gPlcuBh4cKCogAAACAEX99ATGBZQATwBxACi4AI0rALgAbS+6ACUAVQCQK7gAJRC4
AAvQuAALLwG6AFAAYwCQKzAxNjUQEzQ1Njc2NzYzMhcWFxYXFhcWFxYzMjc2NTQnJjU0NzY3NjMyFxYXFhcWFRADBgcGIyInJicCJyYjIhUUFxYVFAcGBwYj
JyMiJyYnJicABwYHBiMiJyYnJjU0NzY3Njc2NTQnJicmNTQ3NjMyFxYVRQwCIB06LVBNLDEfIBcGEDkhOxkLBAQBAgEBPy9rTCkuFRUBAhgILjFpSiw8FqVO
HQ8VBwcVEykfQTUlLxkjFBYDArkLCg4TJBIUIQ0TCgYQEQcLGS0dICgkM0gfG/vqAQQB5woETSklDwsLDB8gPQ4rnEyHGRU0KlxnNCgjQhkTCwwfIDybhv4e
/vNoODkMECgBLKE7YSx0fTJKJSEMCQEFCBcaMv5IQDgqMg0WDBEQDAwIDxEJDw0RBAgbHiw1HxwtLEMAAAIAUP30BGEFOgBAAGIAHLgAjSsAuABeL7oAOwBG
AJArAboAQQBUAJArMDEAFxYzMjc2NzYzMhcWFxYXFBcUBwYHBiMiJyYnAicmJyYjIgcGFRQXFhUUBwYjIicmJyYnAjU0NzY3NjMyFxYdARIHBgcGIyInJicm
NTQ3Njc2NzY1NCcmJyY1NDc2MzIXFhUB4gMCCAcjNyM+M6hdSRwPAwEhHTotTqUEAgMJDAgaFx8gFhkICj8walUzQQMCBhgBAj8qYlctP/gLCg4TJBIUIQ0T
CgYQEQcLGS0dICgkM0gfGwStBwcSHQ0XsYv2iugdDEYmIQ0KXx1WASpONh4bHiAzKLPzSjwXEhQZNzZ+Ah/gQDM/Fg4TGkML+gtAOCoyDRYMERAMDAgPEQkP
DREECBseLDUfHC0sQwAAAAACAEUAEATGByAATwB7AA+4AI0rALoAVwBvAJArMDE2NRATNDU2NzY3NjMyFxYXFhcWFxYXFjMyNzY1NCcmNTQ3Njc2MzIXFhcW
FxYVEAMGBwYjIicmJwInJiMiFRQXFhUUBwYHBiMnIyInJicmJwAXFhcWFxYzMjc2NzY3Njc2MzIXFhUUBwYHBgcGBwYjIicmJyYnJjU0NzYzRQwCIB06LVBN
LDEfIBcGEDkhOxkLBAQBAgEBPy9rTCkuFRUBAhgILjFpSiw8FqVOHQ8VBwcVEykfQTUlLxkjFBYDAfwIBgwNBgsIBwsGEBkQBBkXIC4fJgIQaBAFCygiMS8m
KAmBGgIsJ0z76gEEAecKBE0pJQ8LCwwfID0OK5xMhxkVNCpcZzQoI0IZEwsMHyA8m4b+Hv7zaDg5DBAoASyhO2EsdH0ySiUhDAkBBQgXGjIGnhQPLi0SHRQM
JTwcBwUFCgsVBAUvpxoJEgkIBwgMp0kGBh4NDAACAFAATARhBqwAQABsAA+4AI0rALoASABgAJArMDEAFxYzMjc2NzYzMhcWFxYXFBcUBwYHBiMiJyYnAicm
JyYjIgcGFRQXFhUUBwYjIicmJyYnAjU0NzY3NjMyFxYdARIXFhcWFxYzMjc2NzY3Njc2MzIXFhUUBwYHBgcGBwYjIicmJyYnJjU0NzYzAeIDAggHIzcjPjOo
XUkcDwMBIR06LU6lBAIDCQwIGhcfIBYZCAo/MGpVM0EDAgYYAQI/KmJXLT87CAYMDQYLCAcLBhAZEAQZFyAuHyYCEGgQBQsoIjEvJigJgRoCLCdMBK0HBxId
DRexi/aK6B0MRiYhDQpfHVYBKk42HhseIDMos/NKPBcSFBk3Nn4CH+BAMz8WDhMaQwsB7RQPLi0SHRQMJTwcBwUFCgsVBAUvpxoJEgkIBwgMp0kGBh4NDAAA
AAIAMgBMBMIHBgAhAGIAMLgAjSsAuAAdL7gAT9wBugAAABMAkCu4ABMQuABX0LgAVy+4ABMQuABZ0LgAWS8wMQAHBgcGIyInJicmNTQ3Njc2NzY1NCcmJyY1
NDc2MzIXFhUAFxYzMjc2NzYzMhcWFxYXFhUUBwYHBiMiJyYnAicmJyYjIgcGFRQXFhUUBwYjIicmJyYnAjU0NzY3NjMyFxYVBwEzCwoOEyQSFCENEwoGEBEH
CxktHSAoJDNIHxsBEAMDBwcjNyM+M6hdSRwPAwEhHTotTaYEAgIKDAgaFx4hFhkICz8walYzQQIDBRkCAj4qYlgtPwEGMkA4KjINFgwREAwMCA8RCQ8NEQQI
Gx4sNR8cLSxD/kQHBxIdDRexi/aK6B0MRiYhDQpfHVYBKk42HhseIDMos/NKPBcSFBk3Nn4CH+BAMz8WDhMaQwsAAAMAHwBjBJ4GLgAXAC0ARAAzuACNKwC6
ADUAQACQK7gAQBC4AC7QuAAuL7gANRC4ADfQuAA3L7gAQBC4AELQuABCLzAxJCcmJyY1NDc2NzYzMhcWFxYVFAcGBwYjEjc2NTQnJicmIyIHBgcGFRQXFhcW
MwEiJyY1NDsBIBcWFxYVFAcGKwEiBwYjAb99hUtTVk+JgZeZf4RLUVdQi4OXaD4+HhsvLTQ2LzEdHx0aLy02/vARCAcnsgESUhkIBQcLGkhEj5FGY0VJh5TJ
wJCCSENER4CLuMqYik1IAZdBRG5KNzIbGRscNDpNSDczHBoDbyEaK14GAh8SLCkVHAIDAAADABsAkwRlBiIAFwApAEAAM7gAjSsAugAxADwAkCu4ADwQuAAq
0LgAKi+4ADEQuAAz0LgAMy+4ADwQuAA+0LgAPi8wMQAHBgcGIyInJicmNTQ3Njc2MzIXFhcWFSQnJiMiBwYHFBcWMzI3Njc2NQEiJyY1NDsBIBcWFxYVFAcG
KwEiBwYjBGVNSIB+mZZ7fEZKUUmBeY6Oe4JKUv6SOzVNUjY8ATs1TjIsLhsd/jcRCAcnsgESUhkIBQcLGkhEj5FGAiCEfkZEQUN4fqOzg3dBPDw/cn2lSTAq
LjJVVDEtFRYoLTsCmiEaK14GAh8SLCkVHAIDAAAAAAMAHwBjBJ4GYgAXAC0ATwBeuACNKwC6ADUARwCQKwG6AEEAOQCQK0EFANoAOQDqADkAAl1BGwAJADkA
GQA5ACkAOQA5ADkASQA5AFkAOQBpADkAeQA5AIkAOQCZADkAqQA5ALkAOQDJADkADV0wMSQnJicmNTQ3Njc2MzIXFhcWFRQHBgcGIxI3NjU0JyYnJiMiBwYH
BhUUFxYXFjMCFxYXFhcWMzI3Njc0NzYzMhcWFRQHBgcGIyInJicmNTQzAb99hUtTVk+JgZeZf4RLUVdQi4OXaD4+HhsvLTQ2LzEdHx0aLy02kBshAQQcGiIi
FhoBGRkiKh0hKiZCPUZAPkMoLl5jRUmHlMnAkIJIQ0RHgIu4ypiKTUgBl0FEbko3MhsZGxw0Ok1INzMcGgRkBgYMLBsYGR00BwUFCAkSQjItGRgXGCowPCwA
AAAAAwAbAJMEZQZWABcAKQBLAF64AI0rALoAMQBDAJArAboAPQA1AJArQQUA2gA1AOoANQACXUEbAAkANQAZADUAKQA1ADkANQBJADUAWQA1AGkANQB5ADUA
iQA1AJkANQCpADUAuQA1AMkANQANXTAxAAcGBwYjIicmJyY1NDc2NzYzMhcWFxYVJCcmIyIHBgcUFxYzMjc2NzY1ABcWFxYXFjMyNzY3NDc2MzIXFhUUBwYH
BiMiJyYnJjU0MwRlTUiAfpmWe3xGSlFJgXmOjnuCSlL+kjs1TVI2PAE7NU4yLC4bHf63GyEBBBwaIiIWGgEZGSIqHSEqJkI9RkA+QyguXgIghH5GREFDeH6j
s4N3QTw8P3J9pUkwKi4yVVQxLRUWKC07A48GBgwsGxgZHTQHBQUICRJCMi0ZGBcYKjA8LAAEAB8AYwSeB2wAFwAtAEkAZQAXuACNKwC6AEMAFwCQK7gAQxC4
AF/QMDEkJyYnJjU0NzY3NjMyFxYXFhUUBwYHBiMSNzY1NCcmJyYjIgcGBwYVFBcWFxYzEgcGBwYHBiMiJyYnJjU0NzY3Njc2MzIXFhcWFQQHBgcGBwYjIicm
JyY1NDc2NzY3NjMyFxYXFhUBv32FS1NWT4mBl5l/hEtRV1CLg5doPj4eGy8tNDYvMR0fHRovLTZNE2EzUUYICRgdHBMVECdRbzgHCxghIBYYAcgTYTNRRggJ
GB0cFBQQJ1FvOAcLGCEfFxhjRUmHlMnAkIJIQ0RHgIu4ypiKTUgBl0FEbko3MhsZGxw0Ok1INzMcGgSrDUMiNigEGBchIxsXDSA+Vy4GHhwoKiAbDUMiNigE
GBchIxsXDSA+Vy4GHhwoKiAAAAAABAAbAJMEZQb4ABcAKQBFAGEAF7gAjSsAugA/AAUAkCu4AD8QuABb0DAxAAcGBwYjIicmJyY1NDc2NzYzMhcWFxYVJCcm
IyIHBgcUFxYzMjc2NzY1AgcGBwYHBiMiJyYnJjU0NzY3Njc2MzIXFhcWFQQHBgcGBwYjIicmJyY1NDc2NzY3NjMyFxYXFhUEZU1IgH6Zlnt8RkpRSYF5jo57
gkpS/pI7NU1SNjwBOzVOMiwuGx1vEmEzUkYHChceHBMUDyhRbzcIChkhHxcXAcgSYTNSRgcKFx4cExUQKFFvNwgKGCEgFhgCIIR+RkRBQ3h+o7ODd0E8PD9y
faVJMCouMlVUMS0VFigtOwNuDUMiNigEGBchIxsXDSA+Vy4GHhwoKiAbDUMiNigEGBchIxsXDSA+Vy4GHhwoKiAAAAIAHwA+B2gFVgAVAHcAI7gAjSsAugAz
AHMAkCu6ABcAcwAzERI5ugArAHMAMxESOTAxADc2NTQnJicmIyIHBgcGFRQXFhcWMwQnBgcGIyInJicmNTQ3Njc2MzIXFhc2NzY3Njc2MzIXFhcWFRQHBgcG
BwYHIgciBwYVFBcWMzY3NjMyFxYVFAcGBwYHBgcGFRQXFjMyNzY3NjMyFxYXFhUUBwYHBiMiJyYnArk+Ph4bLy00Ni8xHR8dGi8tNgGjBFN0b3uSfYVLU1ZP
iYGXb2VmTQgpK0ctVJbROSIyER4SGT5EiTUbBgsfCwoKChhJKhgYKRkXDA0XKT5PEhgHCBUVV0klQCopIBoPDlxmtsR5UCYqCgH6QURuSjcyGxkbHDQ6TUg3
Mxwa+iReMjFFSYeUycCQgkhDJSZIPSIjEgsIDwoPJkVYRic2CAkKBAIBCQkjHQwMAw0HLyo3JhodBAgLDggIGCIQFBAOBQotJT82NHkVGBYYHyNbAAAAAwAb
AGwHTwVPAA8AIQBnAHy4AI0rALoAPQALAJArugADAEsAkCu6ADkACwA9ERI5uABLELgASdC4AEkvAboAQwAHAJArQQUA2gAHAOoABwACXUEbAAkABwAZAAcA
KQAHADkABwBJAAcAWQAHAGkABwB5AAcAiQAHAJkABwCpAAcAuQAHAMkABwANXTAxABcWMzI3NjU0JyYjIgcGFQQnJiMiBwYHFBcWMzI3Njc2NQAnJicGBwYj
IicmJyY1NDc2NzYzMhcWFzY3NjMyFxYXFhcUBwYHBgcGBwYHBhUUFxYzMjc2NzY3NjMyFxYXFhUUBwYHBiMFJhgRKT8bJBgaLDQgHv3ROzVNUjY8ATs1TjIs
LhsdAjlseURLenmQlnt8RkpRSYF5jn1wdU04aXSjYFBWMTYBFxgpLjhyahkODCQhNiwzHzsLBhARKCckGBgVP2pqdAOcCwgKDSYdFRcaGCGnMCouMlVUMS0V
FigtO/2qQUeLcT49QUN4fqOzg3dBPC8xWopOVScqTlZ2RkZJLTIEBwIBEA8YMxwbEgocBgMHJyM3NzAsGU8vMAADAEMACwP8B2wAOgBMAGgAF7gAjSsAugBi
ABcAkCu4ABcQuAAs0DAxABcWFxYVFAcGBwYVFBcWFxYVFAcGBwYjIicmJyYnJicmIyIVFBcWFQcGBwYjIicmJyYnJjUQEzY3NjMSBwYVFBcWFxYzMjc2NTQn
JiMABwYHBgcGIyInJicmNTQ3Njc2NzYzMhcWFxYVAjl+iEtSJyxRIhosTFQrKDo6LTsuFBwQIiYQGw0UAQEBBDIlSGUiLxMRBQcNCE1OqDsNEQYGDAgTNR4b
GhwuAUcTYTNRRggJGB0cFBQQJ1FvOAcLGCEfFxgFqi4yX2mWX2NySR8UERgpY3M5LDMuISExFDAcPkcZKkUSLDEVI0AaEwYKISFRlc4BIwEZtFNV/pAiKnMw
GRcHBi4qPT0rLwJrDUMiNigEGBchIxsXDSA+Vy4GHhwoKiAAAAIAUABMBBwG+AA2AFIAD7gAjSsAugBMABkAkCswMQAXFhUUBwYHBiMiJyYnJiMiFRQXFhUU
BwYjIicmJyYnAjU0NzY3Njc2MzIXFh0BFDMyNzY3NjM2BwYHBgcGIyInJicmNTQ3Njc2NzYzMhcWFxYVA686MiMjNzo8FzAfEh0ccwgKPzBqVTNBAwIGGAEC
IRozHz5XLT8SDRM6U1dMIhNhM1FGCAkYHRwUFBAnUW84BwsYIR8XGAU8PjdSSUxLLzMQCgQHjim89EA8FxIUGTc2fwIe4EAzLhcUBgQTGkMGKhQ9KCr1DUMi
NigEGBchIxsXDSA+Vy4GHhwoKiAAAAADAEP99AP8BasAOgBMAG4AHLgAjSsAuABqL7oAAABSAJArAboATQBgAJArMDEAFxYXFhUUBwYHBhUUFxYXFhUUBwYH
BiMiJyYnJicmJyYjIhUUFxYVBwYHBiMiJyYnJicmNRATNjc2MxIHBhUUFxYXFjMyNzY1NCcmIxIHBgcGIyInJicmNTQ3Njc2NzY1NCcmJyY1NDc2MzIXFhUC
OX6IS1InLFEiGixMVCsoOjotOy4UHBAiJhAbDRQBAQEEMiVIZSIvExEFBw0ITU6oOw0RBgYMCBM1HhsaHC6rCwoOEyQSFCENEwoGEBEHCxktHSAoJDNIHxsF
qi4yX2mWX2NySR8UERgpY3M5LDMuISExFDAcPkcZKkUSLDEVI0AaEwYKISFRlc4BIwEZtFNV/pAiKnMwGRcHBi4qPT0rL/qPQDgqMg0WDBEQDAwIDxEJDw0R
BAgbHiw1HxwtLEMAAAAAAgBQ/fQEHAU9ADYAWAA0uACNKwC4AFQvugA2ADwAkCu4ADYQuAAn0LgAJy+4ADYQuAAp0LgAKS8BugA3AEoAkCswMQAXFhUUBwYH
BiMiJyYnJiMiFRQXFhUUBwYjIicmJyYnAjU0NzY3Njc2MzIXFh0BFDMyNzY3NjMABwYHBiMiJyYnJjU0NzY3Njc2NTQnJicmNTQ3NjMyFxYVA686MiMjNzo8
FzAfEh0ccwgKPzBqVTNBAwIGGAECIRozHz5XLT8SDRM6U1dM/oYLCg4TJBIUIQ0TCgYQEQcLGS0dICgkM0gfGwU8PjdSSUxLLzMQCgQHjim89EA8FxIUGTc2
fwIe4EAzLhcUBgQTGkMGKhQ9KCr5jUA4KjINFgwREAwMCA8RCQ8NEQQIGx4sNR8cLSxDAAADAEMACwP8ByAAOgBMAHgAPLgAjSsAugBUAGwAkCsBugA8AHQA
kCu4ADwQuAAj0LgAIy+4ADwQuAAl0LgAJS+4ADwQuAAn0LgAJy8wMQAXFhcWFRQHBgcGFRQXFhcWFRQHBgcGIyInJicmJyYnJiMiFRQXFhUHBgcGIyInJicm
JyY1EBM2NzYzEgcGFRQXFhcWMzI3NjU0JyYjAhcWFxYXFjMyNzY3Njc2NzYzMhcWFRQHBgcGBwYHBiMiJyYnJicmNTQ3NjMCOX6IS1InLFEiGixMVCsoOjot
Oy4UHBAiJhAbDRQBAQEEMiVIZSIvExEFBw0ITU6oOw0RBgYMCBM1HhsaHC4lCAYMDQYLCAcLBhAZEAQZFyAuHyYCEGgQBQsoIjEvJigJgRoCLCdMBaouMl9p
ll9jckkfFBEYKWNzOSwzLiEhMRQwHD5HGSpFEiwxFSNAGhMGCiEhUZXOASMBGbRTVf6QIipzMBkXBwYuKj09Ky8C5RQPLi0SHRQMJTwcBwUFCgsVBAUvpxoJ
EgkIBwgMp0kGBh4NDAAAAgBQAEwEHAasADYAYgAPuACNKwC6AD4AVgCQKzAxABcWFRQHBgcGIyInJicmIyIVFBcWFRQHBiMiJyYnJicCNTQ3Njc2NzYzMhcW
HQEUMzI3Njc2MwAXFhcWFxYzMjc2NzY3Njc2MzIXFhUUBwYHBgcGBwYjIicmJyYnJjU0NzYzA686MiMjNzo8FzAfEh0ccwgKPzBqVTNBAwIGGAECIRozHz5X
LT8SDRM6U1dM/rYIBgwNBgsIBwsGEBkQBBkXIC4fJgIQaBAFCygiMS8mKAmBGgIsJ0wFPD43UklMSy8zEAoEB44pvPRAPBcSFBk3Nn8CHuBAMy4XFAYEExpD
BioUPSgqAW8UDy4tEh0UDCU8HAcFBQoLFQQFL6caCRIJCAcIDKdJBgYeDQwAAgAnACwDcgdsAEkAZQAPuACNKwC6AF8AIQCQKzAxABcWFxYVFAcGIyInJiMi
BwYVFBcWFxYXFhcWFRQHBgcGIyInJicmNTQ3Njc2MzIXFjMyNzY1NCcmJyYnJicmJyYnJjU0NzY3NjMSBwYHBgcGIyInJicmNTQ3Njc2NzYzMhcWFxYVAk1F
Wi4oHyAvFjFBJhwODB4TOVEqRyYvNztkb4tXXmgzKhkYJCUgCQeBRx8RDwkKEhElZDBQLjcKAkY/cWiA9hNhM1FGCAkYHRwUFBAnUW84BwsYIR8XGAV/DA1I
PldOOz0LDQkHCxcaECM0IjxFVmtgXGE6QBkcLyZOPkZDLTAEPQwKEA0NDQkIES8fNUNTcxUVfFdPKiYBJg1DIjYoBBgXISMbFw0gPlcuBh4cKCogAAAAAgAX
ADYDjwb4AEsAZwAPuACNKwC6AGEAKQCQKzAxEjc2NzY3NjMyFxYXFhUUBwYHBiMiJyYjIhUUFxYXFhcWFxYVFAcGBwYjIicmJyY1NDc2NzYzMhcWFxYXFjMy
NzY1NCcmJyYnJicmNQAHBgcGBwYjIicmJyY1NDc2NzY3NjMyFxYXFhV4LS1RVW02LKNZIRIQFhclFh4NIC4aWyAUMysTWi0zPjxpaIByZmtGIxkZJyssFBkP
HzMcDBYeFRozGTU7Gy0aSwKLE2EzUUYICRgdHBQUECdRbzgHCxghHxcYBCNSUjM1CAQ3FS8rNkM0OAsHAgMaDxsQJB4OR0lUZXVZVS8uJihJJDwzNjUiJAsG
ERwIAwcIERglEh8kFCMncXsCbQ1DIjYoBBgXISMbFw0gPlcuBh4cKCogAAIAJwAsA3IHIABJAHUAD7gAjSsAugBVAG0AkCswMQAXFhcWFRQHBiMiJyYjIgcG
FRQXFhcWFxYXFhUUBwYHBiMiJyYnJjU0NzY3NjMyFxYzMjc2NTQnJicmJyYnJicmJyY1NDc2NzYzJCcmNTQ3Njc2NzYzMhcWFxYXFhcWFRQHBiMiJyYnJicm
JyYjIgcGBwYHBiMCTUVaLigfIC8WMUEmHA4MHhM5USpHJi83O2Rvi1deaDMqGRgkJSAJB4FHHxEPCQoSESVkMFAuNwoCRj9xaID+/ScsAhqBCSgmLzEiKAsF
EGgQAiYfLiAXGQQQGRAGCwcICwcNDAUIQQV/DA1IPldOOz0LDQkHCxcaECM0IjxFVmtgXGE6QBkcLyZOPkZDLTAEPQwKEA0NDQkIES8fNUNTcxUVfFdPKiZS
DA0eBgZJpwwICAkJEgkZpzAEBBUMCQQFBxw8JQwVHxIvLA4UAAAAAgAXADYDjwasAEsAdwAPuACNKwC6AFcAbwCQKzAxEjc2NzY3NjMyFxYXFhUUBwYHBiMi
JyYjIhUUFxYXFhcWFxYVFAcGBwYjIicmJyY1NDc2NzYzMhcWFxYXFjMyNzY1NCcmJyYnJicmNRInJjU0NzY3Njc2MzIXFhcWFxYXFhUUBwYjIicmJyYnJicm
IyIHBgcGBwYjeC0tUVVtNiyjWSESEBYXJRYeDSAuGlsgFDMrE1otMz48aWiAcmZrRiMZGScrLBQZDx8zHAwWHhUaMxk1OxstGkuSJywCGoEJKCYvMSIoCwUQ
aBACJh8uIBcZBBAZEAYLBwgLBw0MBQhBBCNSUjM1CAQ3FS8rNkM0OAsHAgMaDxsQJB4OR0lUZXVZVS8uJihJJDwzNjUiJAsGERwIAwcIERglEh8kFCMncXsB
mQwNHgYGSacMCAgJCRIJGacwBAQVDAkEBQccPCUMFR8SLywOFAAAAQAn/k4DcgWAAHoBCrgAjSsAugBqAFwAkCu6AFEAcgCQK7gAchC4AHTQuAB0L7gAchC4
AHbQuAB2LwG4AHsvuABuL7gAexC4AADQuAAAL0EFANoAbgDqAG4AAl1BGwAJAG4AGQBuACkAbgA5AG4ASQBuAFkAbgBpAG4AeQBuAIkAbgCZAG4AqQBuALkA
bgDJAG4ADV24AG4QuABW3LgALdC4AC0vuAAAELgAT9y4ADfQuAA3L7gATxC4AEvQuABLL7gATxC4AE3QuABNL7gATxC4AFHQuABRL7gAbhC4AFLQuABSL7gA
ABC4AF7QuABeL7gAABC4AGTQuABkL7gATxC4AGzQuABsL7gATxC4AHDQuABwLzAxBDcmJyYnJjU0NzY3NjMyFxYzMjc2NTQnJicmJyYnJicmJyY1NDc2NzYz
MhcWFxYVFAcGIyInJiMiBwYVFBcWFxYXFhcWFRQHBgcGBwYHBhUUOwEyFxYVFAcGBwYjIicmNTQ3Njc2MzIXFjMyNzY1NCcmIyIHBiMiJyY1AWkKU01RMSoZ
GCQlIAkHgUcfEQ8JChIRJWQwUC43CgJGP3FogEdFWi4oHyAvFjFBJhwODB4TOVEqRyYvJyhJTmUBAQINEGc4MiMkQEZYREklDQwTFBMFBTAnIBMSFRcpCRMS
CB8OERhHBhgZKyZOPkZDLTAEPQwKEA0NDQkIES8fNUNTcxUVfFdPKiYMDUg+V047PQsNCQcLFxoQIzQiPEVWa09PUjxAGwgLDgsMNTBMPzs+JSgYDTggJSMY
GQMTDAwQEQwNAQIMDiIAAAABABf+RAOPBTwAegEWuACNKwC6AGoAXACQK7oAUQByAJAruAByELgAdNC4AHQvuAByELgAdtC4AHYvAbgAey+4AG4vuAB7ELgA
ANC4AAAvuAAT0LgAEy9BBQDaAG4A6gBuAAJdQRsACQBuABkAbgApAG4AOQBuAEkAbgBZAG4AaQBuAHkAbgCJAG4AmQBuAKkAbgC5AG4AyQBuAA1duABuELgA
K9C4ACsvuAAAELgAT9y4AD3QuAA9L7gATxC4AEvQuABLL7gATxC4AE3QuABNL7gATxC4AFHQuABRL7gAbhC4AFLQuABSL7gAbhC4AFbcuAAAELgAXtC4AF4v
uAAAELgAZNC4AGQvuABPELgAbNC4AGwvuABPELgAcNC4AHAvMDEENyYnJicmNTQ3Njc2MzIXFhcWFxYzMjc2NTQnJicmJyYnJjU0NzY3Njc2MzIXFhcWFRQH
BgcGIyInJiMiFRQXFhcWFxYXFhUUBwYHBgcGFRQ7ATIXFhUUBwYHBiMiJyY1NDc2NzYzMhcWMzI3NjU0JyYjIgcGIyInJjUBcA1fUlc6IxkZJyssFBkPHzMc
DBYeFRozGTU7Gy0aSy0tUVVtNiyjWSESEBYXJRYeDSAuGlsgFDMrE1otM2RgnQECAg0QZzgyIyRARlhESSUNDBMUEwUFMCcgExIVFykJExIIHw4RG1ULJCY+
JDwzNjUiJAsGERwIAwcIERglEh8kFCMncXtfUlIzNQgENxUvKzZDNDgLBwIDGg8bECQeDkdJVGWWZmAbDxAOCww1MEw/Oz4lKBgNOCAlIxgZAxMMDBARDA0B
AgwOIgAAAAIAJwAsA3IHIABJAHUAD7gAjSsAugBRAGkAkCswMQAXFhcWFRQHBiMiJyYjIgcGFRQXFhcWFxYXFhUUBwYHBiMiJyYnJjU0NzY3NjMyFxYzMjc2
NTQnJicmJyYnJicmJyY1NDc2NzYzAhcWFxYXFjMyNzY3Njc2NzYzMhcWFRQHBgcGBwYHBiMiJyYnJicmNTQ3NjMCTUVaLigfIC8WMUEmHA4MHhM5USpHJi83
O2Rvi1deaDMqGRgkJSAJB4FHHxEPCQoSESVkMFAuNwoCRj9xaIB2CAYMDQYLCAcLBhAZEAQZFyAuHyYCEGgQBQsoIjEvJigJgRoCLCdMBX8MDUg+V047PQsN
CQcLFxoQIzQiPEVWa2BcYTpAGRwvJk4+RkMtMAQ9DAoQDQ0NCQgRLx81Q1NzFRV8V08qJgGgFA8uLRIdFAwlPBwHBQUKCxUEBS+nGgkSCQgHCAynSQYGHg0M
AAAAAgAXADYDjwasAEsAdwAPuACNKwC6AFMAawCQKzAxEjc2NzY3NjMyFxYXFhUUBwYHBiMiJyYjIhUUFxYXFhcWFxYVFAcGBwYjIicmJyY1NDc2NzYzMhcW
FxYXFjMyNzY1NCcmJyYnJicmNQAXFhcWFxYzMjc2NzY3Njc2MzIXFhUUBwYHBgcGBwYjIicmJyYnJjU0NzYzeC0tUVVtNiyjWSESEBYXJRYeDSAuGlsgFDMr
E1otMz48aWiAcmZrRiMZGScrLBQZDx8zHAwWHhUaMxk1OxstGksBHwgGDA0GCwgHCwYQGRAEGRcgLh8mAhBoEAULKCIxLyYoCYEaAiwnTAQjUlIzNQgENxUv
KzZDNDgLBwIDGg8bECQeDkdJVGV1WVUvLiYoSSQ8MzY1IiQLBhEcCAMHCBEYJRIfJBQjJ3F7AucUDy4tEh0UDCU8HAcFBQoLFQQFL6caCRIJCAcIDKdJBgYe
DQwAAQAD/hwDaAWkAG4A/rgAjSsAugBeAFAAkCu6AEUAZgCQK7gAZhC4AGjQuABoL7gAZhC4AGrQuABqLwG4AG8vuABiL7gAbxC4AADQuAAAL0EFANoAYgDq
AGIAAl1BGwAJAGIAGQBiACkAYgA5AGIASQBiAFkAYgBpAGIAeQBiAIkAYgCZAGIAqQBiALkAYgDJAGIADV24AGIQuABK3LgALdC4AC0vuAAAELgAQ9y4AD/Q
uAA/L7gAQxC4AEHQuABBL7gAQxC4AEXQuABFL7gAYhC4AEbQuABGL7gAABC4AFLQuABSL7gAABC4AFjQuABYL7gAQxC4AGDQuABgL7gAQxC4AGTQuABkLzAx
BDcmJyYnAjU0NzY1NCcmIwciJyYrASInJjU0NzY3Njc2MzIXFhcWFxYVFAcGBwYHIiMGBwYVFBcWFRQHBgcGBwYHBhUUOwEyFxYVFAcGBwYjIicmNTQ3Njc2
MzIXFjMyNzY1NCcmIyIHBiMiJyY1AXILNhwcAQgIAwkKGBEMHhoJCEEhGhQTJDDOq5BKJigXGA0LDwwrGTsKBCkOChQUCAoZGTMBAQINEGc4MiMkQEZYREkl
DQwTFBMFBTAnIBMSFRcpCRMSCB8OEUdMAxkaPgEOpuhGGR0ZDQ8BAQFOPl5TMCoRGA8NCQobHDszQU40LQ8KAgIUDiRt+v5xRyMoExMFBQgOCww1MEw/Oz4l
KBgNOCAlIxgZAxMMDBARDA0BAgwOIgABAAr+RANmBVUAgwECuACNKwC6AHMAZQCQK7oAWgB7AJAruAB7ELgAfdC4AH0vuAB7ELgAf9C4AH8vAbgAhC+4AHcv
uACEELgAANC4AAAvQQUA2gB3AOoAdwACXUEbAAkAdwAZAHcAKQB3ADkAdwBJAHcAWQB3AGkAdwB5AHcAiQB3AJkAdwCpAHcAuQB3AMkAdwANXbgAdxC4AErQ
uABKL7gAABC4AFjcuABU0LgAVC+4AFgQuABW0LgAVi+4AFgQuABa0LgAWi+4AHcQuABb0LgAWy+4AHcQuABf3LgAABC4AGfQuABnL7gAABC4AG3QuABtL7gA
WBC4AHXQuAB1L7gAWBC4AHnQuAB5LzAxBDcmJyYnJicmJyYnJicmJyY1NDc2NzY3Njc2NTQnJjU0NzY3NjMyFxYVFAcGFRQXFjMyNzYzMhcWFRQHBisBIgcG
BwYVFBcWMzI3NjMyFxYVFAcGBwYHBhUUOwEyFxYVFAcGBwYjIicmNTQ3Njc2MzIXFjMyNzY1NCcmIyIHBiMiJyY1Ab4NaEU8Ix8MCAgCAQMbNhUOCgscHDUP
BgYCAxsaOSxeTR4gAgMFBQ4ECg0IOBgWHyA3CRcKCgICDQUmEi4qECwNMSsrXQECAg0QZzgyIyRARlhESSUNDBMUEwUFMCcgExIVFykJExIIHw4RHFMQQDhg
WmZDhSgTKQIEOCVEMhseEA8EAQ4MFwwdIxM7HRsJBxUXQBcoLBsUBwcBASMgR1cwMAsLGRAwW18dCgkhfU1JKSoODA0OCww1MEw/Oz4lKBgNOCAlIxgZAxMM
DBARDA0BAgwOIgAAAAIAAwACA2gHIABBAG0AOLgAjSsAugBJAGEAkCsBugBCACkAkCu4ACkQuAAl0LgAKRC4ACfQuAAnL7gAKRC4ACvQuAArLzAxABcWFxYX
FhUUBwYHBgciIwYHBhUUFxYVFAcGBwYjIiMiJyYnJicCNTQ3NjU0JyYjByInJisBIicmNTQ3Njc2NzYzABcWFxYXFjMyNzY3Njc2NzYzMhcWFRQHBgcGBwYH
BiMiJyYnJicmNTQ3NjMC0iYoFxgNCw8MKxk7CgQpDgoUFAwOJSRPChFRHi8VFwEICAMJChgRDB4aCQhBIRoUEyQwzquQ/vIIBgwNBgsIBwsGEBkQBBkXIC4f
JgIQaBAFCygiMS8mKAmBGgIsJ0wFowkKGxw7M0FONC0PCgICFA4kbfr+cVIlKg8PBAcYGjkBDqboRhkdGQ0PAQEBTj5eUzAqERgPDQF8FA8uLRIdFAwlPBwH
BQUKCxUEBS+nGgkSCQgHCAynSQYGHg0MAAIACgAyA+8GHQBSAHQAGLgAjSsAuABwL7gANNwBugBTAGYAkCswMRI3Njc2MzIXFhUUBwYVFBcWMzI3NjMyFxYV
FAcGKwEiBwYHBhUUFxYzMjc2MzIXFhUUBwYjIicmJyYnJicmJyYnJicmNTQ3Njc2NzY3NjU0JyY1JAcGBwYjIicmJyY1NDc2NzY3NjU0JyYnJjU0NzYzMhcW
FaIbGjksXk0eIAIDBQUOBAoNCDgYFh8gNwkXCgoCAg0FJhIuKhAsDTFDRZWAVEorJQ4JCQIBAxs2FQ4KCxwcNQ8GBgIDA0wLCg4TJBIUIQ0TCgYQEQcLGS0d
ICgkM0gfGwUMHRsJBxUXQBcoLBsUBwcBASMgR1cwMAsLGRAwW18dCgkhfU1aKyw8M2RdbkiPKBMpAgQ4JUQyGx4QDwQBDgwXDB0jE3hAOCoyDRYMERAMDAgP
EQkPDREECBseLDUfHC0sQwABAAMAAgNoBaQAXABHuACNKwC6AAAAUwCQK7gAABC4ADHQuAAxL7gAABC4ADPQuAAzL7gAUxC4ADvQuAA7L7gAMRC4ADzcuABT
ELgAUdC4AFEvMDESMzY3NjU0JyYjByInJisBIicmNTQ3Njc2NzYzMhcWFxYXFhUUBwYHBgciIwYHBhUUFxYXFhcWFRQHBisBFhcWFRQHBgcGIyIjIicmJyYn
Aj0BBisBJicmNTQ3NjOyWgEBAwkKGBEMHhoJCEEhGhQTJDDOq5BKJigXGA0LDwwrGTsKBCkOCgJlMCILBgoNI4ABAxQMDiUkTwoRUR4vFRcBCE08MBYLCQoN
HQNLBwkZHRkNDwEBAU4+XlMwKhEYDw0JChscOzNBTjQtDwoCAhQOJCQrAgMDJhY3MhkjEB/+cVIlKg8PBAcYGjkBDqYuAQEnITQxHSUAAAEACQAyAzAFVQBf
AIC2EhACAQABTEuwGlBYQCQAAQACAwECaQoJAgMIAQQFAwRpAAAAEk0GAQUFB2IABwcTB04bQCsAAAEAhQAGBAUEBgWAAAEAAgMBAmkKCQIDCAEEBgMEaQAF
BQdiAAcHEwdOWUAbAAAAXwBeWVZTUUtJRkVCQDg3NDErJRsZCwcWKxMmJyYnJjU0NzY3Njc2NzY1NCcmNTQ3Njc2MzIXFhUUBwYVFBcWMzI3NjMyFxYVFAcG
KwEiBwYHFhcWFxYVFAcGKwEWFxYzMjc2MzIXFhUUBwYjIicmJwYjJyInJjU0N4EDGzYVDgoLHBw1DwYGAgMcGTksXk0eIAICBAUPBAkOBzgYFyAgNwkSCgoE
UScdCQYIDB5uAgMEJhMtKw8sDTFDRJXEX0cXHxsqEwkILALlJgIEOCVEMhseEA8EAQ4MFwwdIxM7HRsJBxUXQBcoLBsUBwcBASMgR1cwMAcHEAIDAyUXNzIZ
IxERHQoJIX1NWissi2nPAQEoIDRzAQAAAAIALABtBE0GegA7AHIBNrgAjSsAugA/AGcAkCu6AEcAXQCQK7gAPxC4AFPQuABTL7gAXRC4AG7QuABuLwG4AHMv
uABLL7gAcxC4AHLQuAByL7gAGdC4ABkvuAByELgAG9C4ABsvuAByELgAady4AB/QuAAfL7gAaRC4ACHQuAAhL7gAaRC4ACPQuAAjL7gAaRC4ACXQuAAlL7gA
aRC4ACfQuAAnL7gAaRC4AD/QuAA/L0EFANoASwDqAEsAAl1BGwAJAEsAGQBLACkASwA5AEsASQBLAFkASwBpAEsAeQBLAIkASwCZAEsAqQBLALkASwDJAEsA
DV24AEsQuABJ0LgASS+4AEsQuABN0LgATS+4AEsQuABP0LgATy+4AEsQuABZ3LgAV9C4AFcvuABLELgAXdC4AF0vuABpELgAZ9C4AGcvMDEAFxYXFhUUBwYH
BgcGIyAnJhESNzY3NjMyFzIzFhcWFxYVFAcGFRQXFhcWMzI3Njc2NTQnJjU0NzY3NjMANzYzMhcWFxYXFjMyNzY1NCcmNTQ3NjMyFxYXFhUUBwYjIicmJyYn
JicmIyIVFxQHBiMiJyY1A8o2MwQVDA0+QWt1mP7chmYBHQ8sI0QSHAQGSRssExUHCQQFFh0yKhcMCQsDAgQHQDFk/agyL1BAKRgbDAYJCQ4JBwEBHRkkIRYa
AgItMlssIyAdBQ0OBwsGDgESFDE1FRAFEhkYJMDIjnB8Zmo8Qc6eAQMBTHU+GBMCAwYIGBo2OYCcUT8xNiQuMxw2SGcsWVYqQC9KHBYBBTMvIRQsFAYLGBMR
BAQDBBgPDQsMFhMTXjk/FBEjBxEUBwwxGBwOEB8ZMwAAAAACAEgAhgQMBo4ASwCCAUK4AI0rALoATwB3AJArugBXAG0AkCu4AE8QuABj0LgAYy+4AG0QuAB+
0LgAfi8BuACDL7gAWy+4AIMQuACC0LgAgi+4AHncuAAF0LgABS9BBQDaAFsA6gBbAAJdQRsACQBbABkAWwApAFsAOQBbAEkAWwBZAFsAaQBbAHkAWwCJAFsA
mQBbAKkAWwC5AFsAyQBbAA1duABbELgAG9C4ABsvuABbELgAL9C4AC8vuABbELgAMdC4ADEvuABbELgAM9C4ADMvuABbELgANdC4ADUvuACCELgAPdC4AD0v
uACCELgAS9C4AEsvuAB5ELgAT9C4AE8vuABbELgAWdC4AFkvuABbELgAXdC4AF0vuABbELgAX9C4AF8vuABbELgAady4AGfQuABnL7gAWxC4AG3QuABtL7gA
eRC4AHfQuAB3LzAxABcWFxYVFBMWFRYXFjMyNzY3Njc2NzY3Njc2NzYzMhcWFxYRFAMUBwYHBiMiJyYnJicmJyYjIgcGBwYjIicmJyYnJicmNTQ3Njc2MxI3
NjMyFxYXFhcWMzI3NjU0JyY1NDc2MzIXFhcWFRQHBiMiJyYnJicmJyYjIhUXFAcGIyInJjUBNyowGx4IAQIUExoWERIHCwUCAgECAggMGz9bTzNDBAsGAQFP
PFE8JRYKBgMBAwQGBQctMjdNSEFCKDQVDgYIBAM5LU4IMi9QQCkYGwwGCQkOCQcBAR0ZJCEWGgICLTJbLCMgHQUNDgcLBg4BEhQxNRUQBPkIChQWI5b+2zAW
NiEfFhcrQmo+f20tIxYeDiEVHDuf/vWi/tEjEDYaExcPHRMkDQoPCkMeIB4eNERkPXeJv4VYPBsVATIzLyEULBQGCxgTEQQEAwQYDw0LDBYTE145PxQRIwcR
FAcMMRgcDhAfGTMAAAAAAgAsAG0ETQYOADsAUgAzuACNKwC6AEMATgCQK7gAThC4ADzQuAA8L7gAQxC4AEXQuABFL7gAThC4AFDQuABQLzAxABcWFxYVFAcG
BwYHBiMgJyYREjc2NzYzMhcyMxYXFhcWFRQHBhUUFxYXFjMyNzY3NjU0JyY1NDc2NzYzJSInJjU0OwEgFxYXFhUUBwYrASIHBiMDyjYzBBUMDT5Ba3WY/tyG
ZgEdDywjRBIcBAZJGywTFQcJBAUWHTIqFwwJCwMCBAdAMWT9tBEIByeyARJSGQgFBwsaSESPkUYFEhkYJMDIjnB8Zmo8Qc6eAQMBTHU+GBMCAwYIGBo2OYCc
UT8xNiQuMxw2SGcsWVYqQC9KHBY3IRorXgYCHxIsKRUcAgMAAAIASACGBAwGIgBLAGIAM7gAjSsAugBTAF4AkCu4AF4QuABM0LgATC+4AFMQuABV0LgAVS+4
AF4QuABg0LgAYC8wMQAXFhcWFRQTFhUWFxYzMjc2NzY3Njc2NzY3Njc2MzIXFhcWERQDFAcGBwYjIicmJyYnJicmIyIHBgcGIyInJicmJyYnJjU0NzY3NjM3
IicmNTQ7ASAXFhcWFRQHBisBIgcGIwE3KjAbHggBAhQTGhYREgcLBQICAQICCAwbP1tPM0MECwYBAU88UTwlFgoGAwEDBAYFBy0yN01IQUIoNBUOBggEAzkt
ThQRCAcnsgESUhkIBQcLGkhEj5FGBPkIChQWI5b+2zAWNiEfFhcrQmo+f20tIxYeDiEVHDuf/vWi/tEjEDYaExcPHRMkDQoPCkMeIB4eNERkPXeJv4VYPBsV
ZCEaK14GAh8SLCkVHAIDAAACACwAbQRNBkIAOwBdAJa4AI0rALoAQwBVAJArAboATwBHAJArQQUA2gBHAOoARwACXUEbAAkARwAZAEcAKQBHADkARwBJAEcA
WQBHAGkARwB5AEcAiQBHAJkARwCpAEcAuQBHAMkARwANXbgARxC4AC/QuAAvL7gARxC4ADHQuAAxL7gARxC4ADPQuAAzL7gARxC4ADXQuABHELgAN9C4ADcv
MDEAFxYXFhUUBwYHBgcGIyAnJhESNzY3NjMyFzIzFhcWFxYVFAcGFRQXFhcWMzI3Njc2NTQnJjU0NzY3NjMAFxYXFhcWMzI3Njc0NzYzMhcWFRQHBgcGIyIn
JicmNTQzA8o2MwQVDA0+QWt1mP7chmYBHQ8sI0QSHAQGSRssExUHCQQFFh0yKhcMCQsDAgQHQDFk/jQbIQEEHBoiIhYaARkZIiodISomQj1GQD5DKC5eBRIZ
GCTAyI5wfGZqPEHOngEDAUx1PhgTAgMGCBgaNjmAnFE/MTYkLjMcNkhnLFlWKkAvShwWASwGBgwsGxgZHTQHBQUICRJCMi0ZGBcYKjA8LAAAAgBIAIYEDAZW
AEsAbQBeuACNKwC6AFMAZQCQKwG6AF8AVwCQK0EFANoAVwDqAFcAAl1BGwAJAFcAGQBXACkAVwA5AFcASQBXAFkAVwBpAFcAeQBXAIkAVwCZAFcAqQBXALkA
VwDJAFcADV0wMQAXFhcWFRQTFhUWFxYzMjc2NzY3Njc2NzY3Njc2MzIXFhcWERQDFAcGBwYjIicmJyYnJicmIyIHBgcGIyInJicmJyYnJjU0NzY3NjMSFxYX
FhcWMzI3Njc0NzYzMhcWFRQHBgcGIyInJicmNTQzATcqMBseCAECFBMaFhESBwsFAgIBAgIIDBs/W08zQwQLBgEBTzxRPCUWCgYDAQMEBgUHLTI3TUhBQig0
FQ4GCAQDOS1OlBshAQQcGiIiFhoBGRkiKh0hKiZCPUZAPkMoLl4E+QgKFBYjlv7bMBY2IR8WFytCaj5/bS0jFh4OIRUcO5/+9aL+0SMQNhoTFw8dEyQNCg8K
Qx4gHh40RGQ9d4m/hVg8GxUBWQYGDCwbGBkdNAcFBQgJEkIyLRkYFxgqMDwsAAADACwAbQRNBtYAOwBPAF8AkrgAjSsAugBPAFMAkCu6AFsAQwCQKwG4AGAv
uABfL7gAYBC4AEnQuABJL7gAV9xBGwAGAFcAFgBXACYAVwA2AFcARgBXAFYAVwBmAFcAdgBXAIYAVwCWAFcApgBXALYAVwDGAFcADV1BBQDVAFcA5QBXAAJd
uAAp0LgAKS+4AF8QuAAt0LgALS+4AF8QuAA/3DAxABcWFxYVFAcGBwYHBiMgJyYREjc2NzYzMhcyMxYXFhcWFRQHBhUUFxYXFjMyNzY3NjU0JyY1NDc2NzYz
AhcWFxQHBiMiJyYnJjU0NzY3NjMWJyYjIgcGFRQXFjMyNzY1A8o2MwQVDA0+QWt1mP7chmYBHQ8sI0QSHAQGSRssExUHCQQFFh0yKhcMCQsDAgQHQDFk3D9D
AUM8WTs1NyAjIR81MjtCFhMcHRMWFxUcHBIVBRIZGCTAyI5wfGZqPEHOngEDAUx1PhgTAgMGCBgaNjmAnFE/MTYkLjMcNkhnLFlWKkAvShwWAcM0OWFbNC8X
FysuPT8wKxgWoRYUExUkIxYTEhQjAAAAAAMASACGBAwG6gBLAF8AbwCyuACNKwC6AF8AYwCQK7oAawBTAJArAbgAcC+4AG8vuABwELgAWdC4AFkvuABn3EEb
AAYAZwAWAGcAJgBnADYAZwBGAGcAVgBnAGYAZwB2AGcAhgBnAJYAZwCmAGcAtgBnAMYAZwANXUEFANUAZwDlAGcAAl24AAvQuAALL7gAbxC4ABPQuAATL7gA
bxC4ABXQuAAVL7gAbxC4ABfQuABvELgAGdC4ABkvuABvELgAT9wwMQAXFhcWFRQTFhUWFxYzMjc2NzY3Njc2NzY3Njc2MzIXFhcWERQDFAcGBwYjIicmJyYn
JicmIyIHBgcGIyInJicmJyYnJjU0NzY3NjMAFxYXFAcGIyInJicmNTQ3Njc2MxYnJiMiBwYVFBcWMzI3NjUBNyowGx4IAQIUExoWERIHCwUCAgECAggMGz9b
TzNDBAsGAQFPPFE8JRYKBgMBAwQGBQctMjdNSEFCKDQVDgYIBAM5LU4BhD9DAUM8WTs1NyAjIR81MjtCFhMcHRMWFxUcHBIVBPkIChQWI5b+2zAWNiEfFhcr
Qmo+f20tIxYeDiEVHDuf/vWi/tEjEDYaExcPHRMkDQoPCkMeIB4eNERkPXeJv4VYPBsVAfA0OWFbNC8XFysuPT8wKxgWoRYUExUkIxYTEhQjAAADACwAbQRN
B2wAOwBXAHMAF7gAjSsAugBRAA0AkCu4AFEQuABt0DAxABcWFxYVFAcGBwYHBiMgJyYREjc2NzYzMhcyMxYXFhcWFRQHBhUUFxYXFjMyNzY3NjU0JyY1NDc2
NzYzAAcGBwYHBiMiJyYnJjU0NzY3Njc2MzIXFhcWFQQHBgcGBwYjIicmJyY1NDc2NzY3NjMyFxYXFhUDyjYzBBUMDT5Ba3WY/tyGZgEdDywjRBIcBAZJGywT
FQcJBAUWHTIqFwwJCwMCBAdAMWT++hNhMlJGCAkYHRwTFRAnUW84BwsYISAWGAHIE2EyUkYICRgdHBMVECdRbzgHCxghIBYYBRIZGCTAyI5wfGZqPEHOngED
AUx1PhgTAgMGCBgaNjmAnFE/MTYkLjMcNkhnLFlWKkAvShwWAZMNQyI2KAQYFyEjGxcNID5XLgYeHCgqIBsNQyI2KAQYFyEjGxcNID5XLgYeHCgqIAAAAwBI
AIYEDAb4AEsAZwCDAK64AI0rALoAfQArAJAruAB9ELgAYdABugAjAEUAkCtBGwAGACMAFgAjACYAIwA2ACMARgAjAFYAIwBmACMAdgAjAIYAIwCWACMApgAj
ALYAIwDGACMADV1BBQDVACMA5QAjAAJduAAjELgAIdC4ACEvuAAjELgAJdC4ACUvuAAjELgAJ9C4ACcvuABFELgAQ9C4AEMvuABFELgAR9C4AEcvuAAjELgA
aNC4AGgvMDEAFxYXFhUUExYVFhcWMzI3Njc2NzY3Njc2NzY3NjMyFxYXFhEUAxQHBgcGIyInJicmJyYnJiMiBwYHBiMiJyYnJicmJyY1NDc2NzYzAAcGBwYH
BiMiJyYnJjU0NzY3Njc2MzIXFhcWFQQHBgcGBwYjIicmJyY1NDc2NzY3NjMyFxYXFhUBNyowGx4IAQIUExoWERIHCwUCAgECAggMGz9bTzNDBAsGAQFPPFE8
JRYKBgMBAwQGBQctMjdNSEFCKDQVDgYIBAM5LU4BMhNgM1JGBwoYHRwTFRAoUG84CAoYISAWGAHIE2EyUkYHChgdHBMVEChQbzgIChghIBYYBPkIChQWI5b+
2zAWNiEfFhcrQmo+f20tIxYeDiEVHDuf/vWi/tEjEDYaExcPHRMkDQoPCkMeIB4eNERkPXeJv4VYPBsVATgNQyI2KAQYFyEjGxcNID5XLgYeHCgqIBsNQyI2
KAQYFyEjGxcNID5XLgYeHCgqIAAAAQAs/pYETQUSAFwAGLgAjSsAugBGAFgAkCsBugBEAAAAkCswMQQ3JicmNRI3Njc2MzIXMjMWFxYXFhUUBwYVFBcWFxYz
Mjc2NzY1NCcmNTQ3Njc2MzIXFhcWFRQHBgcGBxUGBwYHBgcGFRQXMjc2NzY3NjMyFxYVFAcGBwYjIicmNQGQReprVAEdDywjRBIcBAZJGywTFQcJBAUWHTIq
FwwJCwMCBAdAMWRUNjMEFQwRYGipEw8IDQwICRYQEAkSDwgODCMiIgcZQz5MZDk5V8wixZjpAUx1PhgTAgMGCBgaNjmAnFE/MTYkLjMcNkhnLFlWKkAvShwW
GRgkwMiOcKJ2fyUBHScXLC0QEg8YAQ0HExEHCicoKhMTRCclNTRdAAAAAAEASP7XBG4FBQBpACS4AI0rALoAUwBlAJArAboAUQAAAJAruAAAELgAB9C4AAcv
MDEENyYnJicmJyYnJiMiBwYHBiMiJyYnJicmJyY1NDc2NzYzMhcWFxYVFBMWFRYXFjMyNzY3Njc2NzY3Njc2NzYzMhcWFxYRFAMUBxQHBgcGBwYVFBcyNzY3
Njc2MzIXFhUUBwYHBiMiJyY1Aqo5Dw0WCgYDAQMEBgUHLTI3TUhBQig0FQ4GCAQDOS1OMyowGx4IAQIUExoWERIHCwUCAgECAggMGz9bTzNDBAsGATwTFA0I
CRYQEAkSDwkNDCMiIgcZQz5MZDk5Ha4FCA8dEyQNCg8KQx4gHh40RGQ9d4m/hVg8GxUIChQWI5b+2zAWNiEfFhcrQmo+f20tIxYeDiEVHDuf/vWi/tEjEC4a
JUktEBIPGAENBxMRBwonKCoTE0QnJTU0XQAAAgAUAFIFtQaxAF0AiQAPuACNKwC6AGkAgQCQKzAxABcWFxYXFjMyNzY3Njc2NzYzMhcWFxYVFAcGBwYHBgcG
IyInJicmIyIHBgcGBwYHBgcGIwYjIicmJyYnAgMmNTQ3Njc2MzIXFhcWFxYXFhcWMzI3Njc2NzY3Njc2MwInJjU0NzY3Njc2MzIXFhcWFxYXFhUUBwYjIicm
JyYnJicmIyIHBgcGBwYjAyUWIhQYDR0eGxwUEwwFBCkhOEwwOBwfIRItGggLUUeOuQsSFRMSEg4PCAMdGCwbNwsGRksfEiwZFgl+OQIwIVQzJF4WDwwHCgYD
Bw4MERUUFAcHEQ8bFScmHtYnLAIagQkoJi8xIigLBRBoEAImHy4gFxkEEBkQBgsHCAsHDQwFCEEEEgYJHyJHm3dZkWFBKBIOCgsbHDGT44T2kTZIHxtSkUtK
S06UJxcTCgUGAQcBAxUUKAIyAaQMCjcbExAJPSpaNXFEHEAgHi4uREAjIQ4LBQQBUAwNHgYGSacMCAgJCRIJGacwBAQVDAkEBQccPCUMFR8SLywOFAAAAgAh
AD8FlwasAF8AiwAPuACNKwC6AGsAgwCQKzAxABcWFxYXFBcWFxYzMjc2NRA3NjMyFxYXFhUGAwIHBgcGBwYjIiMiJyYnJicmJyYjIgcGBwYHBiMiJyYnJgMC
AyY1NDc2NzYzMhcWFxYXFhcWMzI3Njc2NzY3Njc2NzYzJicmNTQ3Njc2NzYzMhcWFxYXFhcWFRQHBiMiJyYnJicmJyYjIgcGBwYHBiMDGxYjFRgOARIQIBsM
BwgaE3UcI1gjMgc2IxIGERU0NGsIET8fMx0jBRMUExISDw4JBG89a1gyQw4xLCUYAS8hVDYnLRwhBQIIGBIgGw4MAwYEAgcQDxoVJyQd0ycsAhqBCSgmLzEi
KAsFEGgQAiYfLiAXGQQQGRAGCwcICwcNDAUIQQToBgkfI0gBC31TnhsdMwF8XUYECRIaPtP+OP7efCgSFwkJAwYSFSmRTUpLTZM/Fw0UG0DVATwBBwEGCAg7
HBMPCg0QIg1G23DLOA2tiRFAIiAPCwUEdQwNHgYGSacMCAgJCRIJGacwBAQVDAkEBQccPCUMFR8SLywOFAAAAAAC/9oALQPeByAASAB0AA+4AI0rALoAVABs
AJArMDEAFxYXFhcWFxYzMjc2NzY3Njc2NzYzMhcWFRQHBgcGBwYHBgcGFRQXFhUHBgcGBwYjIiMmJyYnJicmJyY1JicmJyYnJjU0NzYzNicmNTQ3Njc2NzYz
MhcWFxYXFhcWFRQHBiMiJyYnJicmJyYjIgcGBwYHBiMBLx0kCAkUGQ4YFxIQCRIPCRAQDDIlPGI6QwEXLhxAPx4MBQYICwECFhQqHz0DBl4hMRUWAgECBQEt
V1RmHQNbQ4IYJywCGoEJKCYvMSIoCwUQaBACJh8uIBcZBBAZEAYLBwgLBw0MBQhBBY4KDR8jXnwwUTYgXFAlPyMZCggSFCgEBXd+TJKQTyEaHCMpTWZKKD8h
HQsIAQQHGBk5Iz+NZThQm7Lbcw0MNhUQQwwNHgYGSacMCAgJCRIJGacwBAQVDAkEBQccPCUMFR8SLywOFAAAAAACADQAAwPGBuoATwB7ADG4AI0rALgAJ0VY
uAAbLxu5ABsALT5ZuAAnRVi4AB0vG7kAHQAtPlm6AFsAcwCQKzAxEjc2MzIXFhUUBwYVFBcWMzI3NjU0JyY1NDc2NzYzMhcWFxYXFhUQBwYhIicmNTQ3Njc2
MzIXFhcWFxYzMjc2NTQnJiMiBwYHBiMiJyYnJjUSJyY1NDc2NzY3NjMyFxYXFhcWFxYVFAcGIyInJicmJyYnJiMiBwYHBgcGIzURHrGgBgEBAQ0RLCUPDQgH
IR02LT1DIioGBgkNcYX+z5FkWBYWISQkCwsLFjweNCVDIyoCAgYHECs9NT2ASD0ZEv8nLAIagQkoJi8xIigLBRBoEAImHy4gFxkEEBkQBgsHCAsHDQwFCEEE
uzJUfxYcEiYmE18uPC0kRzBYRiE3Ih0NCxoeSUuu52f+wKK9OTNfNTg2IyYDAwcRBwskK2ATCAsQLBUUU0eKaq8BYwwNHgYGSacMCAgJCRIJGacwBAQVDAkE
BQccPCUMFR8SLywOFAAAA//aAC0D3gbtAEgAWABoALy4AI0rALoAWABQAJAruABYELgAWdC4AFAQuABg0AG6AEwAVACQK7oAXABkAJArQRsABgBMABYATAAm
AEwANgBMAEYATABWAEwAZgBMAHYATACGAEwAlgBMAKYATAC2AEwAxgBMAA1dQQUA1QBMAOUATAACXUEFANoAZADqAGQAAl1BGwAJAGQAGQBkACkAZAA5AGQA
SQBkAFkAZABpAGQAeQBkAIkAZACZAGQAqQBkALkAZADJAGQADV0wMQAXFhcWFxYXFjMyNzY3Njc2NzY3NjMyFxYVFAcGBwYHBgcGBwYVFBcWFQcGBwYHBiMi
IyYnJicmJyYnJjUmJyYnJicmNTQ3NjMSFxYVFAcGIyInJjU0NzYzIBcWFRQHBiMiJyY1NDc2MwEvHSQICRQZDhgXEhAJEg8JEBAMMiU8YjpDARcuHEA/HgwF
BggLAQIWFCofPQMGXiExFRYCAQIFAS1XVGYdA1tDgnUtMjArP0MwNTIuQQGeLTIvK0BDMDUzLUIFjgoNHyNefDBRNiBcUCU/IxkKCBIUKAQFd35MkpBPIRoc
IylNZkooPyEdCwgBBAcYGTkjP41lOFCbsttzDQw2FRABXiQpRkElIiQoQUIoJCQpRkElIiQoQUIoJAAAAAIAIQB3A28HAgBHAGMAD7gAjSsAugBdACsAkCsw
MRI3Njc2MzIXFhcWFxYVFAcGBwYHBhUUMzI3NjMyFxYXFBUWFRQHBgcGBwYHIicmJyYnJicmNTQ3Njc2NzY1NCMiBwYjIicmNQAHBgcGBwYjIicmJyY1NDc2
NzY3NjMyFxYXFhUhNjFnXW+mWiohFhYgLh1ZYjcRJiFMTyMvFhIIBw0PJC/XoaAvKiQWBAcOBggQM3VKIhQjFzhKJjkZEQLXE2EzUUYICRgdHBQUECdRbzgH
CxghHxcYBPoTEQoIEAgqGzRHLzFMMXmGUhsOFhAQLyRLAgNCGSkWGQ0QDwwGLCU7CRIkERwWIB5itXQ6IRIXCg1IM1IBsw1DIjYoBBgXISMbFw0gPlcuBh4c
KCogAAACADUAXgNtBvgAQwBfAA+4AI0rALoAWQArAJArMDESNzY3Njc2MzIXFhcWFxYXFhUUBwYHBgcGFRQzMjc2MzIXFhUUBwYHBgcGIyInJjU0NzY3Njc2
NTQjIgcGIyInJicmNQAHBgcGBwYjIicmJyY1NDc2NzY3NjMyFxYXFhU2HCdpG0DBUk0ZIhQRHRIGCTArPj8rJBcRO1EhSh8aIh46PM/RQVIpIwsMFoOLEC4c
QD4aKxkWCQcCyxNhM1FGCAkYHRwUFBAnUW84BwsYIR8XGATFKTkDAQIGBQgaFkIrEhsWJW1jcHI6MBIODRI7MFtULCYKCxITTkFoMywvHK3NGA4YCgkfGjIn
OgHBDUMiNigEGBchIxsXDSA+Vy4GHhwoKiAAAgAhAHcDbwaDAEcAVwBmuACNKwC6AFcAKwCQK7gAKxC4AE/cAboASwBTAJArQRsABgBLABYASwAmAEsANgBL
AEYASwBWAEsAZgBLAHYASwCGAEsAlgBLAKYASwC2AEsAxgBLAA1dQQUA1QBLAOUASwACXTAxEjc2NzYzMhcWFxYXFhUUBwYHBgcGFRQzMjc2MzIXFhcUFRYV
FAcGBwYHBgciJyYnJicmJyY1NDc2NzY3NjU0IyIHBiMiJyY1ABcWFRQHBiMiJyY1NDc2MyE2MWddb6ZaKiEWFiAuHVliNxEmIUxPIy8WEggHDQ8kL9ehoC8q
JBYEBw4GCBAzdUoiFCMXOEomORkRAektMjArP0MwNTIuQQT6ExEKCBAIKhs0Ry8xTDF5hlIbDhYQEC8kSwIDQhkpFhkNEA8MBiwlOwkSJBEcFiAeYrV0OiES
FwoNSDNSAfokKUZBJSIkKEFCKCQAAAACADUAXgNtBnkAQwBTAGa4AI0rALoAUwArAJAruAArELgAS9wBugBHAE8AkCtBGwAGAEcAFgBHACYARwA2AEcARgBH
AFYARwBmAEcAdgBHAIYARwCWAEcApgBHALYARwDGAEcADV1BBQDVAEcA5QBHAAJdMDESNzY3Njc2MzIXFhcWFxYXFhUUBwYHBgcGFRQzMjc2MzIXFhUUBwYH
BgcGIyInJjU0NzY3Njc2NTQjIgcGIyInJicmNQAXFhUUBwYjIicmNTQ3NjM2HCdpG0DBUk0ZIhQRHRIGCTArPj8rJBcRO1EhSh8aIh46PM/RQVIpIwsMFoOL
EC4cQD4aKxkWCQcB3S0yMCs/QzA1Mi5BBMUpOQMBAgYFCBoWQisSGxYlbWNwcjowEg4NEjswW1QsJgoLEhNOQWgzLC8crc0YDhgKCR8aMic6AggkKUZBJSIk
KEFCKCQAAAIAIQB3A28GtgBHAHMAD7gAjSsAugBPAGcAkCswMRI3Njc2MzIXFhcWFxYVFAcGBwYHBhUUMzI3NjMyFxYXFBUWFRQHBgcGBwYHIicmJyYnJicm
NTQ3Njc2NzY1NCMiBwYjIicmNQAXFhcWFxYzMjc2NzY3Njc2MzIXFhUUBwYHBgcGBwYjIicmJyYnJjU0NzYzITYxZ11vploqIRYWIC4dWWI3ESYhTE8jLxYS
CAcNDyQv16GgLyokFgQHDgYIEDN1SiIUIxc4SiY5GREBawgGDA0GCwgHCwYQGRAEGRcgLh8mAhBoEAULKCIxLyYoCYEaAiwnTAT6ExEKCBAIKhs0Ry8xTDF5
hlIbDhYQEC8kSwIDQhkpFhkNEA8MBiwlOwkSJBEcFiAeYrV0OiESFwoNSDNSAi0UDy4tEh0UDCU8HAcFBQoLFQQFL6caCRIJCAcIDKdJBgYeDQwAAAIANQBe
A20GrABDAG8AD7gAjSsAugBLAGMAkCswMRI3Njc2NzYzMhcWFxYXFhcWFRQHBgcGBwYVFDMyNzYzMhcWFRQHBgcGBwYjIicmNTQ3Njc2NzY1NCMiBwYjIicm
JyY1ABcWFxYXFjMyNzY3Njc2NzYzMhcWFRQHBgcGBwYHBiMiJyYnJicmNTQ3NjM2HCdpG0DBUk0ZIhQRHRIGCTArPj8rJBcRO1EhSh8aIh46PM/RQVIpIwsM
FoOLEC4cQD4aKxkWCQcBXwgGDA0GCwgHCwYQGRAEGRcgLh8mAhBoEAULKCIxLyYoCYEaAiwnTATFKTkDAQIGBQgaFkIrEhsWJW1jcHI6MBIODRI7MFtULCYK
CxITTkFoMywvHK3NGA4YCgkfGjInOgI7FA8uLRIdFAwlPBwHBQUKCxUEBS+nGgkSCQgHCAynSQYGHg0MAAIAJ/30A3IFgABJAGsANLgAjSsAuABnL7oASQBP
AJAruABJELgAAdC4AAEvAboAawBdAJAruABdELgANdC4ADUvMDEAFxYXFhUUBwYjIicmIyIHBhUUFxYXFhcWFxYVFAcGBwYjIicmJyY1NDc2NzYzMhcWMzI3
NjU0JyYnJicmJyYnJicmNTQ3Njc2MxIHBgcGIyInJicmNTQ3Njc2NzY1NCcmJyY1NDc2MzIXFhUCTUVaLigfIC8WMUEmHA4MHhM5USpHJi83O2Rvi1deaDMq
GRgkJSAJB4FHHxEPCQoSESVkMFAuNwoCRj9xaIBHCwoOEyQSFCENEwoGEBEHCxktHSAoJDNIHxsFfwwNSD5XTjs9Cw0JBwsXGhAjNCI8RVZrYFxhOkAZHC8m
Tj5GQy0wBD0MChANDQ0JCBEvHzVDU3MVFXxXTyom+UpAOCoyDRYMERAMDAgPEQkPDREECBseLDUfHC0sQwAAAAACABf99AOPBTwASwBtADS4AI0rALgAaS+6
AAcAUQCQK7gABxC4AAXQuAAFLwG6AEwAXwCQK7gAXxC4AEHQuABBLzAxEjc2NzY3NjMyFxYXFhUUBwYHBiMiJyYjIhUUFxYXFhcWFxYVFAcGBwYjIicmJyY1
NDc2NzYzMhcWFxYXFjMyNzY1NCcmJyYnJicmNQAHBgcGIyInJicmNTQ3Njc2NzY1NCcmJyY1NDc2MzIXFhV4LS1RVW02LKNZIRIQFhclFh4NIC4aWyAUMysT
Wi0zPjxpaIByZmtGIxkZJyssFBkPHzMcDBYeFRozGTU7Gy0aSwHcCwoOEyQSFCENEwoGEBEHCxktHSAoJDNIHxsEI1JSMzUIBDcVLys2QzQ4CwcCAxoPGxAk
Hg5HSVRldVlVLy4mKEkkPDM2NSIkCwYRHAgDBwgRGCUSHyQUIydxe/sFQDgqMg0WDBEQDAwIDxEJDw0RBAgbHiw1HxwtLEMAAAIAA/30A2gFpABBAGMAKLgA
jSsAuABfL7oAQQBHAJAruABBELgAP9C4AD8vAboAQgBVAJArMDEAFxYXFhcWFRQHBgcGByIjBgcGFRQXFhUUBwYHBiMiIyInJicmJwI1NDc2NTQnJiMHIicm
KwEiJyY1NDc2NzY3NjMCBwYHBiMiJyYnJjU0NzY3Njc2NTQnJicmNTQ3NjMyFxYVAtImKBcYDQsPDCsZOwoEKQ4KFBQMDiUkTwoRUR4vFRcBCAgDCQoYEQwe
GgkIQSEaFBMkMM6rkFELCg4TJBIUIQ0TCgYQEQcLGS0dICgkM0gfGwWjCQobHDszQU40LQ8KAgIUDiRt+v5xUiUqDw8EBxgaOQEOpuhGGR0ZDQ8BAQFOPl5T
MCoRGA8N+SZAOCoyDRYMERAMDAgPEQkPDREECBseLDUfHC0sQwAAAAACAAr99AMwBVUAUgB0AK64AI0rALgAcC+6AAUAWACQK7gABRC4AAPQuAADLwG6AA8A
XgCQK7gADxC4AAnQuAAPELgAC9C4AAsvuAAPELgADdC4AA0vuAAPELgAJtC4ACYvuAAPELgAU9xBBQDaAF4A6gBeAAJdQRsACQBeABkAXgApAF4AOQBeAEkA
XgBZAF4AaQBeAHkAXgCJAF4AmQBeAKkAXgC5AF4AyQBeAA1duAAPELgAZtC4AGYvMDESNzY3NjMyFxYVFAcGFRQXFjMyNzYzMhcWFRQHBisBIgcGBwYVFBcW
MzI3NjMyFxYVFAcGIyInJicmJyYnJicmJyYnJjU0NzY3Njc2NzY1NCcmNQAHBgcGIyInJicmNTQ3Njc2NzY1NCcmJyY1NDc2MzIXFhWiGxo5LF5NHiACAwUF
DgQKDQg4GBYfIDcJFwoKAgINBSYSLioQLA0xQ0WVgFRKKyUOCQkCAQMbNhUOCgscHDUPBgYCAwIACwoOEyQSFCENEwoGEBEHCxktHSAoJDNIHxsFDB0bCQcV
F0AXKCwbFAcHAQEjIEdXMDALCxkQMFtfHQoJIX1NWissPDNkXW5IjygTKQIEOCVEMhseEA8EAQ4MFwwdIxP5+EA4KjINFgwREAwMCA8RCQ8NEQQIGx4sNR8c
LSxDAAAC/9oALQPeBpYASABfADO4AI0rALoAUABbAJAruABbELgASdC4AEkvuABQELgAUtC4AFIvuABbELgAXdC4AF0vMDEAFxYXFhcWFxYzMjc2NzY3Njc2
NzYzMhcWFRQHBgcGBwYHBgcGFRQXFhUHBgcGBwYjIiMmJyYnJicmJyY1JicmJyYnJjU0NzYzJyInJjU0OwEgFxYXFhUUBwYrASIHBiMBLx0kCAkUGQ4YFxIQ
CRIPCRAQDDIlPGI6QwEXLhxAPx4MBQYICwECFhQqHz0DBl4hMRUWAgECBQEtV1RmHQNbQ4IxEQgHJ7IBElIZCAUHCxpIRI+RRgWOCg0fI158MFE2IFxQJT8j
GQoIEhQoBAV3fkySkE8hGhwjKU1mSig/IR0LCAEEBxgZOSM/jWU4UJuy23MNDDYVEEMhGiteBgIfEiwpFRwCAwAAAAIANAADA8YGfwBPAGYAVbgAjSsAuAAn
RVi4ABsvG7kAGwAtPlm4ACdFWLgAHS8buQAdAC0+WboAVwBiAJAruABiELgAUNC4AFAvuABXELgAWdC4AFkvuABiELgAZNC4AGQvMDESNzYzMhcWFRQHBhUU
FxYzMjc2NTQnJjU0NzY3NjMyFxYXFhcWFRAHBiEiJyY1NDc2NzYzMhcWFxYXFjMyNzY1NCcmIyIHBgcGIyInJicmNRMiJyY1NDsBIBcWFxYVFAcGKwEiBwYj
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
qQALALkACwDJAAsADV0wMRIXFhcWFxYzMjc2NzQ3NjMyFxYVFAcGBwYjIicmJyY1NDO2GyEBBBwaIiIWGgEZGSIqHSEqJkI9RkA+QyguXgZSBgYMLBsYGR00
BwUFCAkSQjItGRgXGCowPCwAAAEAMQVdAXUGeQAPAF64AI0rALoADwAHAJArAboAAwALAJArQRsABgADABYAAwAmAAMANgADAEYAAwBWAAMAZgADAHYAAwCG
AAMAlgADAKYAAwC2AAMAxgADAA1dQQUA1QADAOUAAwACXTAxABcWFRQHBiMiJyY1NDc2MwEVLTIwKz9DMDUyLkEGeCQpRkElIiQoQUIoJAAAAgAyBV0C0QZ5
AA8AHwB+uACNKwC6AA8ABwCQK7gADxC4ABDQuAAHELgAF9ABugATAAsAkCu4AAsQuAAD3EEbAAYAEwAWABMAJgATADYAEwBGABMAVgATAGYAEwB2ABMAhgAT
AJYAEwCmABMAtgATAMYAEwANXUEFANUAEwDlABMAAl24ABMQuAAb3DAxABcWFRQHBiMiJyY1NDc2MyAXFhUUBwYjIicmNTQ3NjMBFS0yMCs/QzA1Mi5BAZ4t
Mi8rQEMwNTMtQgZ4JClGQSUiJChBQigkJClGQSUiJChBQigkAAAAAgAyBV0B9QbqABMAIwB6uACNKwC6AB8ABwCQK7oAEwAXAJArAbgAJC+4ACMvuAAD3LgA
JBC4AA3QuAANL7gAG9xBGwAGABsAFgAbACYAGwA2ABsARgAbAFYAGwBmABsAdgAbAIYAGwCWABsApgAbALYAGwDGABsADV1BBQDVABsA5QAbAAJdMDEAFxYX
FAcGIyInJicmNTQ3Njc2MxYnJiMiBwYVFBcWMzI3NjUBcT9DAUM8WTs1NyAjIR81MjtCFhMcHRMWFxUcHBIVBuk0OWFbNC8XFysuPT8wKxgWoRYUExUkIxYT
EhQjAAABADIFXAJqBqwAKwBeuACNKwC6AAcAHwCQKwG6ABUAJwCQK0EbAAYAFQAWABUAJgAVADYAFQBGABUAVgAVAGYAFQB2ABUAhgAVAJYAFQCmABUAtgAV
AMYAFQANXUEFANUAFQDlABUAAl0wMQAXFhcWFxYzMjc2NzY3Njc2MzIXFhUUBwYHBgcGBwYjIicmJyYnJjU0NzYzARIIBgwNBgsIBwsGEBkQBBkXIC4fJgIQ
aBAFCygiMS8mKAmBGgIsJ0wGqxQPLi0SHRQMJTwcBwUFCgsVBAUvpxoJEgkIBwgMp0kGBh4NDAAAAgAyBWECXgdxACEAMQCMuACNKwC6AAcAGQCQK7oAIgAp
AJAruAApELgAANC4AAAvuAApELgAD9ABugATAAsAkCtBBQDaAAsA6gALAAJdQRsACQALABkACwApAAsAOQALAEkACwBZAAsAaQALAHkACwCJAAsAmQALAKkA
CwC5AAsAyQALAA1dugAlAAsAExESObgAJS+4AC3cMDESFxYXFhcWMzI3Njc0NzYzMhcWFRQHBgcGIyInJicmNTQzEhcWFRQHBiMiJyY1NDc2M7YbIQEEHBoi
IhYaARkZIiodISomQj1GQD5DKC5e+i0yMCtAQy81Mi5BBlIGBgwsGxgZHTQHBQUICRJCMi0ZGBcYKjA8LAEfJSlGQSUhIyhBQygkAAAAAAEAMgVdATQHBgAh
ABi4AI0rALgAHS+4AAXcAboAAAATAJArMDEABwYHBiMiJyYnJjU0NzY3Njc2NTQnJicmNTQ3NjMyFxYVATMLCg4TJBIUIQ0TCgYQEQcLGS0dICgkM0gfGwYy
QDgqMg0WDBEQDAwIDxEJDw0RBAgbHiw1HxwtLEMAAAEAMv59AXX/mQAPAF64AI0rALoADwAHAJArAboAAwALAJArQRsABgADABYAAwAmAAMANgADAEYAAwBW
AAMAZgADAHYAAwCGAAMAlgADAKYAAwC2AAMAxgADAA1dQQUA1QADAOUAAwACXTAxBBcWFRQHBiMiJyY1NDc2MwEVLTIwKz9DMDUyLkFoJClGQSUiJChBQyck
AAAAAgAy/n0C0f+ZAA8AHwC8uACNKwC6AA8ABwCQK7gADxC4ABDQuAAHELgAF9ABugADAAsAkCu6ABMAGwCQK0EbAAYAAwAWAAMAJgADADYAAwBGAAMAVgAD
AGYAAwB2AAMAhgADAJYAAwCmAAMAtgADAMYAAwANXUEFANUAAwDlAAMAAl1BBQDaABsA6gAbAAJdQRsACQAbABkAGwApABsAOQAbAEkAGwBZABsAaQAbAHkA
GwCJABsAmQAbAKkAGwC5ABsAyQAbAA1dMDEEFxYVFAcGIyInJjU0NzYzIBcWFRQHBiMiJyY1NDc2MwEVLTIwKz9DMDUyLkEBni0yLytAQzA1My1CaCQpRkEl
IiQoQUMnJCQpRkElIiQoQUMnJAAAAgAy/hEB9f+dABMAIwB6uACNKwC6AB8ABwCQK7oAEwAXAJArAbgAJC+4ACMvuAAD3LgAJBC4AA3QuAANL7gAG9xBGwAG
ABsAFgAbACYAGwA2ABsARgAbAFYAGwBmABsAdgAbAIYAGwCWABsApgAbALYAGwDGABsADV1BBQDVABsA5QAbAAJdMDEEFxYXFAcGIyInJicmNTQ3Njc2MxYn
JiMiBwYVFBcWMzI3NjUBcT9DAUM8WTs1NyAjIR81MjtCFhMcHRMWFxUcHBIVYzQ5YVs0LxYYKi89Py8sFxehFhQTFiQjFRMSFCMAAAABADL99AE0/50AIQAY
uACNKwC4AB0vuAAF3AG6AAAAEwCQKzAxAAcGBwYjIicmJyY1NDc2NzY3NjU0JyYnJjU0NzYzMhcWFQEzCwoOEyQSFCENEwoGEBEHCxktHSAoJDNIHxv+yUA4
KjINFgwREAwMCA8RCQ8NEQQIGx4sNR8cLSxDAAABADL+HAIKAG0ANgDyuACNKwC6ACYAGACQK7oADQAuAJAruAAuELgAMNC4ADAvuAAuELgAMtC4ADIvAbgA
Ny+4ACovuAA3ELgAANC4AAAvuAAH3LgACdC4AAkvuAAHELgAC9C4AAsvuAAHELgADdC4AA0vQQUA2gAqAOoAKgACXUEbAAkAKgAZACoAKQAqADkAKgBJACoA
WQAqAGkAKgB5ACoAiQAqAJkAKgCpACoAuQAqAMkAKgANXbgAKhC4AA7QuAAOL7gAKhC4ABLcuAAAELgAGtC4ABovuAAAELgAINC4ACAvuAAHELgAKNC4ACgv
uAAHELgALNC4ACwvMDEWNzYzMhcWFRQHBhUUOwEyFxYVFAcGBwYjIicmNTQ3Njc2MzIXFjMyNzY1NCcmIyIHBiMiJyY1YhgGQCsVIQQCDRBnODIjJEBGWERJ
JQ0MExQTBQUwJyATEhUXKQkTEggfDhEsdyIHCh4qHA4LDDUwTD87PiUoGA04ICUjGBkDEwwMEBEMDQECDA4iAAABADH+1wKW/5wAFwAmsQZkREAbAAABAQBX
AAAAAV8CAQEAAU8AAAAXABFFAwcXK7EGAEQTIicmNTQzNjMgFxYXFhUUBwYjJyIHBiNSEQgHJ1xWARJSGQgFBwsaSESPkUb+2CAbKl4BBgIfEywpFB0BAwIA
AAMAQf59A+cFgwAdADMAQwCMuACNKwC4ACdFWLgAEy8buQATACs+WbgAJ0VYuAAVLxu5ABUAKz5ZugBDADsAkCsBugA3AD8AkCtBGwAGADcAFgA3ACYANwA2
ADcARgA3AFYANwBmADcAdgA3AIYANwCWADcApgA3ALYANwDGADcADV1BBQDVADcA5QA3AAJduAA3ELgAL9C4AC8vMDESNzY3Njc2MzIXFhcWFRQHBgcGIyIn
JicmJyYnJjUkBwYVFBUWFRQXFjMyNzY3NjU0JyYjEhcWFRQHBiMiJyY1NDc2M0IGAykgUE5IypOFR0NJToqYxlQmPyEoBw0IBwGZGBYBHBccLSIdEQ8gJD8e
LTIwKz9DMDUyLkEEcX5EHhgNDWJanpSyvKauZW8GCSAlSZHg1tMaKylHEwwkjDIeGSslPjczWzxE+8gkKUZBJSIkKEFDJyQAAAAAAwAn/n0EEgWkADUARwBX
AGa4AI0rALoANQBPAJAruABPELgAV9wBugBLAFMAkCtBGwAGAEsAFgBLACYASwA2AEsARgBLAFYASwBmAEsAdgBLAIYASwCWAEsApgBLALYASwDGAEsADV1B
BQDVAEsA5QBLAAJdMDEAFxIRFAcGBwYjIicmJyYjIgcGBwYjIicmJyY1NDc2NzYzMhcWFxYzMjc2NTQ1JjU0NzY3NjMABwYVFBcWMzI3Njc2NTQnJiMSFxYV
FAcGIyInJjU0NzYzBAAFDQMBZTpcKRUSEhsVDAsiQTg4dVdPKykoK05WdERMDRcUCAsDAgEHB0AuWf64JSEgIzkUEBMDCREPGSAtMjArP0MwNTIuQQWjcP7z
/ijNzV8kFAoIGCMKIBIPTUV6coWFcXhFSxoFDg0VDi4XMjUbXCwtEQ39BislMjEnLQoMFUJiGw8O/O8kKUZBJSIkKEFDJyQAAAAAAgBG/n0ETgWaAF8AbwDE
uACNKwC4ACdFWLgADi8buQAOACs+WbgAJ0VYuAAQLxu5ABAAKz5ZuAAnRVi4ABIvG7kAEgArPlm4ACdFWLgAFC8buQAUACs+WbgAJ0VYuAAsLxu5ACwAKz5Z
uAAnRVi4AC4vG7kALgArPlm6AG8AZwCQKwG6AGMAawCQK0EFANoAawDqAGsAAl1BGwAJAGsAGQBrACkAawA5AGsASQBrAFkAawBpAGsAeQBrAIkAawCZAGsA
qQBrALkAawDJAGsADV0wMQEyFxYXFhcWExIVFAcGBwYHBiMiJyYnJicmJyYnJiMiBwYHBhUUFxYVFAcGBwYjIicmJyY1NDc2NzQ3Njc2MzIXMjM3MhcWFxYX
FhcWFRQHBhUUFxYzMjc2NzY3Njc2MwIXFhUUBwYjIicmNTQ3NjMDcDwfLRkdAwkKCRcUMB1SMh46HB4NDAUCAQMJBU0iEBAECAIBHBgwIkBnMkgDBQIBAQ4L
KCQsBAoKBS8jGB8XGg8NAwUCARYRJywSHwELAQE2JE6oLTIwKz9DMDUyLkEFmgYJGR46e/58/nflTiUhDAcFAwwMHxw+HFegMR0IBxMkVR4+NRZNKSMMCBsl
Y53cdOm5V187LBkYAQEFBxESIx0lNkUiREQiHgwIBQkc+ZBIGhH5/iQpRkElIiQoQUMnJAAAAAIAV/59BD0FkABGAFYAYrgAjSsAuABHL7oAVgBOAJArAboA
SgBSAJArQRsABgBKABYASgAmAEoANgBKAEYASgBWAEoAZgBKAHYASgCGAEoAlgBKAKYASgC2AEoAxgBKAA1dQQUA1QBKAOUASgACXTAxABcWFQYHBhUUMzI3
Njc2MzIXFhcWFRQHBhUGBwYHBiMiNTc0JyYnJiMiBwYHBhUUFxQVFAcGBwYHBiMiJyY1EBMSNzY3NjMAFxYVFAcGIyInJjU0NzYzAXA1UQEFCBIMKS8dMjCS
VEcdFQIBARwYMihJwAEIBRkXHh8XGQIBAQMBGxgqJjFfOk0FBgwELSJDAYctMjArP0MwNTIuQQWQEhtHKkF3fCAVFwoSYFCUb6QtVCwURiUiDQpne2lMOB8c
HR8zHC4aODwdTiobERAHBxUbPgEiAU0Bs5c1FhD6CCQpRkElIiQoQUMnJAAAAAACAEH+fQQyBUUATwBfAGa4AI0rALoAAABXAJAruABXELgAX9wBugBTAFsA
kCtBGwAGAFMAFgBTACYAUwA2AFMARgBTAFYAUwBmAFMAdgBTAIYAUwCWAFMApgBTALYAUwDGAFMADV1BBQDVAFMA5QBTAAJdMDEAFxYVFAcGFRQzMjc2NzY3
Njc2NzYzMhcWFxYVFAcGBwYHBgcGBwYVFBcWFxYVFAcGBwYjIicCIyIVFBcWFRQHBgcGIyInJjU0ExI3Njc2MwAXFhUUBwYjIicmNTQ3NjMBkTc3BQMNBw4K
ExMwKAsZFhkgJkFDLzUZaWEQCQEEDQQGEnmEGDcxS0o8RxySFwkBAgcIOyhKbjJJBwYFAkg5XwFGLTIwKz9DMDUyLkEFRRweOSNNORMtEQwdHkY5EiYSFB8h
LDIrHx52WhAIAgMNBQcFCBmohxkmQ0M9KCg4AR4eCBMtKWEtNRQNEBhEwwF8ATGiQR8Z+lMkKUZBJSIkKEFDJyQAAAIARP59BCoFggBQAGAAcrgAjSsAugAD
AFgAkCu4AFgQuABg3AG6AFQAXACQK0EbAAYAVAAWAFQAJgBUADYAVABGAFQAVgBUAGYAVAB2AFQAhgBUAJYAVACmAFQAtgBUAMYAVAANXUEFANUAVADlAFQA
Al24AFQQuAAn0LgAJy8wMRI3NjMyFxYXFhcWFxYzMjc2NzY3NjMyFxYXFhUUBwYHBgcGBwYHBhUUFxYXFhcWFRQHBgcGIyInJicmJyYjIhUUFxYVFAcGIyIn
JicmAwIvAQAXFhUUBwYjIicmNTQ3NjNFQjR8SCYyBAUDAwQEDwkMCRpEQRAcKTg1JikNJ0szGAQHDgUHEz9vTRknJyU0OCwhFCNNThkiDAgHCz40fFAlLQUM
EhILAQI0LTIwKz9DMDUyLkEFTB4XFBo/PY2OPDYPCiVhTxMlJDE1KRcQMEoyGwQIDgcLCQ4RNks1GCUkLzo3JygYLFVWISwUDy9JI1khHBkeS60BhQF3pxT6
nyQpRkElIiQoQUMnJAAAAAACADP+fQN4BZwAMQBBAIC4AI0rALgAJ0VYuAAFLxu5AAUALz5ZuAAnRVi4AAcvG7kABwAvPlm6AEEAOQCQKwG6ADUAPQCQK0Eb
AAYANQAWADUAJgA1ADYANQBGADUAVgA1AGYANQB2ADUAhgA1AJYANQCmADUAtgA1AMYANQANXUEFANUANQDlADUAAl0wMRI3Njc2NzYzMhcWFxYTFhcWFxYz
Njc2NzYzMhcWFxYVFAcGBwYHBiMiJyYnJicmJwInABcWFRQHBiMiJyY1NDc2MzMbGTUrUh8VSB4kBAcSCQUGChEqTB8MCxEjMxgSDgkSEyVWh7dKVC4qFBAJ
DRIgBAHkLTIwKz9DMDUyLkEFQB8cDgsGAhsfUob+/I1HXCM3BAsEAQI1KG1CMEQjIQYPERceGz4wYonoAZ7h+o4kKUZBJSIkKEFDJyQAAAIAUv59AhYFjwAh
ADEA9rgAjSsAugAAACkAkCu4AAAQuAAf0LgAHy+4ACkQuAAx3AG6AAsAGQCQK0EbAAYACwAWAAsAJgALADYACwBGAAsAVgALAGYACwB2AAsAhgALAJYACwCm
AAsAtgALAMYACwANXUEFANUACwDlAAsAAl26AC0AGQALERI5uAAtL0EFANoALQDqAC0AAl1BGwAJAC0AGQAtACkALQA5AC0ASQAtAFkALQBpAC0AeQAtAIkA
LQCZAC0AqQAtALkALQDJAC0ADV24ACXcuAAD0LgAAy+4ACUQuAAF0LgABS+4AAsQuAAJ0LgACS+4ABkQuAAb0LgAGy8wMQAXFhcWFxYXFhcWFxQHBgcGIyIn
JicmJwIRNDc2NzY3NjMSFxYVFAcGIyInJjU0NzYzAXIrPAIGCwYMCgQHAiEdNCw4VDE/AwEEIQEBIRsyHz1rLTIwKz9DMDUyLkEFjxQbRPXEdK2OTHuMHRQR
CAgUGTcgTwLxAQUvJC4YEwcE+gkkKUZBJSIkKEFDJyQAA//y/n0DeAaWADEAQQBYAKy4AI0rALgAJ0VYuAAFLxu5AAUALz5ZuAAnRVi4AAcvG7kABwAvPlm6
AEEAOQCQK7oASQBUAJAruABUELgAQtC4AEIvuABJELgAS9C4AEsvuABUELgAVtC4AFYvAboATwA9AJArQQUA2gA9AOoAPQACXUEbAAkAPQAZAD0AKQA9ADkA
PQBJAD0AWQA9AGkAPQB5AD0AiQA9AJkAPQCpAD0AuQA9AMkAPQANXTAxEjc2NzY3NjMyFxYXFhMWFxYXFjM2NzY3NjMyFxYXFhUUBwYHBgcGIyInJicmJyYn
AicAFxYVFAcGIyInJjU0NzYzASInJjU0OwEgFxYXFhUUBwYrASIHBiMzGxk1K1IfFUgeJAQHEgkFBgoRKkwfDAsRIzMYEg4JEhMlVoe3SlQuKhQQCQ0SIAQB
5C0yMCs/QzA1Mi5B/j4RCAcnsgESUhkIBQcLGkhEj5FGBUAfHA4LBgIbH1KG/vyNR1wjNwQLBAECNShtQjBEIyEGDxEXHhs+MGKJ6AGe4fqOJClGQSUiJChB
QyckBjkhGiteBgIfEiwpFRwCAwAAAAAD/9/+fQJEBosAIQAxAEgA9rgAjSsAugAxACkAkCu6ADkARACQK7gARBC4ADLQuAAyL7gAORC4ADvQuAA7L7gARBC4
AEbQuABGLwG6AD8ANgCQK0EbAAYAPwAWAD8AJgA/ADYAPwBGAD8AVgA/AGYAPwB2AD8AhgA/AJYAPwCmAD8AtgA/AMYAPwANXUEFANUAPwDlAD8AAl26AC0A
NgA/ERI5uAAtL0EFANoALQDqAC0AAl1BGwAJAC0AGQAtACkALQA5AC0ASQAtAFkALQBpAC0AeQAtAIkALQCZAC0AqQAtALkALQDJAC0ADV24ACXcuAAD0LgA
Ay+4ACUQuAAF0LgABS8wMQAXFhcWFxYXFhcWFxQHBgcGIyInJicmJwIRNDc2NzY3NjMSFxYVFAcGIyInJjU0NzYzASInJjU0OwEgFxYXFhUUBwYrASIHBiMB
cis8AgYLBgwKBAcCIR00LDhUMT8DAQQhAQEhGzIfPWstMjArP0MwNTIuQf65EQgHJ7IBElIZCAUHCxpIRI+RRgWPFBtE9cR0rY5Me4wdFBEICBQZNyBPAvEB
BS8kLhgTBwT6CSQpRkElIiQoQUMnJAYuIRorXgYCHxIsKRUcAgMAAAACADP+1wN4BZwAMQBJAGG4AI0rALgAJ0VYuAAFLxu5AAUALz5ZuAAnRVi4AAcvG7kA
BwAvPlm6ADoARQCQK7gARRC4ADLQuAAyL7gAOhC4ADjQuAA4L7gAOhC4ADzQuAA8L7gARRC4AEfQuABHLzAxEjc2NzY3NjMyFxYXFhMWFxYXFjM2NzY3NjMy
FxYXFhUUBwYHBgcGIyInJicmJyYnAicTIicmNTQzNjMgFxYXFhUUBwYjJyIHBiMzGxk1K1IfFUgeJAQHEgkFBgoRKkwfDAsRIzMYEg4JEhMlVoe3SlQuKhQQ
CQ0SIASQEQgHJ1xWARJSGQgFBwsaSESPkUYFQB8cDgsGAhsfUob+/I1HXCM3BAsEAQI1KG1CMEQjIQYPERceGz4wYonoAZ7h+c4gGypeAQYCHxMsKRQdAQMC
AAIAFP7XAnkFjwAhADkAjrgAjSsAugAqADUAkCu4ADUQuAAi0LgAIi+4ACoQuAAo0LgAKC+4ACoQuAAs0LgALC+4ADUQuAA30LgANy8BugAwACYAkCtBGwAG
ADAAFgAwACYAMAA2ADAARgAwAFYAMABmADAAdgAwAIYAMACWADAApgAwALYAMADGADAADV1BBQDVADAA5QAwAAJdMDEAFxYXFhcWFxYXFhcUBwYHBiMiJyYn
JicCETQ3Njc2NzYzAyInJjU0MzYzIBcWFxYVFAcGIyciBwYjAXIrPAIGCwYMCgQHAiEdNCw4VDE/AwEEIQEBIRsyHz3pEQgHJ1xWARJSGQgFBwsaSESPkUYF
jxQbRPXEdK2OTHuMHRQRCAgUGTcgTwLxAQUvJC4YEwcE+UkgGypeAQYCHxMsKRQdAQMCAAAAAAIALgBvBdMGewBkAHQAfrgAjSsAugBlAEkAkCu4AEkQuAAP
0LgADy+4AEkQuABH0LgARy+4AEkQuABs3AG6AGgAcACQK0EbAAYAaAAWAGgAJgBoADYAaABGAGgAVgBoAGYAaAB2AGgAhgBoAJYAaACmAGgAtgBoAMYAaAAN
XUEFANUAaADlAGgAAl0wMQAnJiMiBwYHBgcGBwYHBiMiJyYnJjU2ExI3Njc2MzIXFhcWFxYXFhcWMzI3Njc2NzY3Njc2MzYzMhcWFxYTFhMWFRQHBgcGBwYj
IicmJyYnJicmIyIHBgcGBwYjJyIjIicmJyYnEhcWFRQHBiMiJyY1NDc2MwI4EiENCAQCBAEBCgcEKyJAP0FDJisFKCobCi4oOjgyMg4aKBcxNhYkDRIXZCkN
HhkpGTYGBDodPSMqCiAlFiMDFxMtG0xZJjgXFwcEBxEIDg8RHT8WDhoUIiEFCikRHQ4DFOctMjArP0MwNTIuQQGTKEcWDiwTCmtQOBkUCw8fJDmbAV0Bc1wj
ERAODhMkSixfbCdANux3LRkUCgUFAQUSFze1/uKi/tYWEjQbGAwICg0YGT0fPoYwTVi6JxQIBgEEBxYENAU+JClGQSUiJChBQigkAAACAFIAQQXUBnkAawB7
AJa4AI0rALoAewBdAJAruABdELgAc9wBugBvAHcAkCu4AHcQuABE0LgARC+4AHcQuABH0LgARy+4AHcQuABJ0LgASS+4AHcQuABL0LgASy9BGwAGAG8AFgBv
ACYAbwA2AG8ARgBvAFYAbwBmAG8AdgBvAIYAbwCWAG8ApgBvALYAbwDGAG8ADV1BBQDVAG8A5QBvAAJdMDEAFxYXFjMyNzY3Njc2MzIXFhcWFxYXFjMyNzY3
NjMyFxYXEhUUBwYHBgcGIyInJgMmNSYnJiMiBwYVFxQHBgcGIyInJic1NDU2NTQnJicmIyIHBhUUFxYVFAcGBwYjIicmJyYnAjU0NzY3NjMAFxYVFAcGIyIn
JjU0NzYzAZUnEQYJCAYKBhEIBTdIODQ1IwQHCgUHBw4ZH0Q/U5RKNwwTAQEfHDEqOL8DAwUCAQ8OExYPEQERCjooQEkoMgIBAwETExUgDAoDAh0aNSdLUy44
AgEBEgYHOi5gAi0tMjArP0MwNTIuQQTsTiMJDgcFDwgEMR4fOAcMEwYJMkAiIIVkqf7b4y0jMR8bDApqSAE9ThknGBYaHjKR7VgyFA4ZIEhSIUdMJGAxHBYW
MSx2On1nKEQkIAsJFxw8Ey0BttKLUFojHAGMJClGQSUiJChBQigkAAACAC7+7AXTBSkAZAB0AH64AI0rALoANwBsAJAruAA3ELgAM9C4ADMvuAA3ELgANdC4
ADUvuABsELgAdNwBugBoAHAAkCtBGwAGAGgAFgBoACYAaAA2AGgARgBoAFYAaABmAGgAdgBoAIYAaACWAGgApgBoALYAaADGAGgADV1BBQDVAGgA5QBoAAJd
MDEAJyYjIgcGBwYHBgcGBwYjIicmJyY1NhMSNzY3NjMyFxYXFhcWFxYXFjMyNzY3Njc2NzY3NjM2MzIXFhcWExYTFhUUBwYHBgcGIyInJicmJyYnJiMiBwYH
BgcGIyciIyInJicmJxIXFhUUBwYjIicmNTQ3NjMCOBIhDQgEAgQBAQoHBCsiQD9BQyYrBSgqGwouKDo4MjIOGigXMTYWJA0SF2QpDR4ZKRk2BgQ6HT0jKgog
JRYjAxcTLRtMWSY4FxcHBAcRCA4PER0/Fg4aFCIhBQopER0OAxTnLTIwKz9DMDUyLkEBkyhHFg4sEwprUDgZFAsPHyQ5mwFdAXNcIxEQDg4TJEosX2wnQDbs
dy0ZFAoFBQEFEhc3tf7iov7WFhI0GxgMCAoNGBk9Hz6GME1YuicUCAYBBAcWBDT+yyQpRkElIiQoQUMnJAAAAgBS/n0F1ATtAGsAewCWuACNKwC6AAAAcwCQ
K7gAcxC4AHvcAboAbwB3AJAruAB3ELgARNC4AEQvuAB3ELgAR9C4AEcvuAB3ELgASdC4AEkvuAB3ELgAS9C4AEsvQRsABgBvABYAbwAmAG8ANgBvAEYAbwBW
AG8AZgBvAHYAbwCGAG8AlgBvAKYAbwC2AG8AxgBvAA1dQQUA1QBvAOUAbwACXTAxABcWFxYzMjc2NzY3NjMyFxYXFhcWFxYzMjc2NzYzMhcWFxIVFAcGBwYH
BiMiJyYDJjUmJyYjIgcGFRcUBwYHBiMiJyYnNTQ1NjU0JyYnJiMiBwYVFBcWFRQHBgcGIyInJicmJwI1NDc2NzYzABcWFRQHBiMiJyY1NDc2MwGVJxEGCQgG
CgYRCAU3SDg0NSMEBwoFBwcOGR9EP1OUSjcMEwEBHxwxKji/AwMFAgEPDhMWDxEBEQo6KEBJKDICAQMBExMVIAwKAwIdGjUnS1MuOAIBARIGBzouYAItLTIw
Kz9DMDUyLkEE7E4jCQ4HBQ8IBDEeHzgHDBMGCTJAIiCFZKn+2+MtIzEfGwwKakgBPU4ZJxgWGh4yke1YMhQOGSBIUiFHTCRgMRwWFjEsdjp9ZyhEJCALCRcc
PBMtAbbSi1BaIxz6rCQpRkElIiQoQUMnJAAAAgBFABAExgbtAE8AXwDeuACNKwC6AF8ARwCQK7gARxC4ADPQuAAzL7gARxC4AEnQuABJL7gARxC4AFfcAboA
UwBbAJArQRsABgBTABYAUwAmAFMANgBTAEYAUwBWAFMAZgBTAHYAUwCGAFMAlgBTAKYAUwC2AFMAxgBTAA1dQQUA1QBTAOUAUwACXbgAUxC4ABnQuAAZL7gA
UxC4ABvQuAAbL7gAUxC4AB3QuAAdL7gAUxC4AB/QuAAfL7gAUxC4ACHQuAAhL7gAWxC4AD3QuAA9L7gAWxC4AD/QuAA/L7gAWxC4AEHQuABBLzAxNjUQEzQ1
Njc2NzYzMhcWFxYXFhcWFxYzMjc2NTQnJjU0NzY3NjMyFxYXFhcWFRADBgcGIyInJicCJyYjIhUUFxYVFAcGBwYjJyMiJyYnJicAFxYVFAcGIyInJjU0NzYz
RQwCIB06LVBNLDEfIBcGEDkhOxkLBAQBAgEBPy9rTCkuFRUBAhgILjFpSiw8FqVOHQ8VBwcVEykfQTUlLxkjFBYDAnotMjArP0MwNTIuQfvqAQQB5woETSkl
DwsLDB8gPQ4rnEyHGRU0KlxnNCgjQhkTCwwfIDybhv4e/vNoODkMECgBLKE7YSx0fTJKJSEMCQEFCBcaMgZrJClGQSUiJChBQigkAAACAFAATARhBnkAQABQ
AGa4AI0rALoAUAAtAJAruAAtELgASNwBugBEAEwAkCtBGwAGAEQAFgBEACYARAA2AEQARgBEAFYARABmAEQAdgBEAIYARACWAEQApgBEALYARADGAEQADV1B
BQDVAEQA5QBEAAJdMDEAFxYzMjc2NzYzMhcWFxYXFBcUBwYHBiMiJyYnAicmJyYjIgcGFRQXFhUUBwYjIicmJyYnAjU0NzY3NjMyFxYdARIXFhUUBwYjIicm
NTQ3NjMB4gMCCAcjNyM+M6hdSRwPAwEhHTotTqUEAgMJDAgaFx8gFhkICj8walUzQQMCBhgBAj8qYlctP7ktMjArP0MwNTIuQQStBwcSHQ0XsYv2iugdDEYm
IQ0KXx1WASpONh4bHiAzKLPzSjwXEhQZNzZ+Ah/gQDM/Fg4TGkMLAbokKUZBJSIkKEFCKCQAAAAAAgBF/n0ExgWUAE8AXwDSuACNKwC6ACUAVwCQK7gAJRC4
AAvQuAALL7gAVxC4AF/cAboAUwBbAJArQRsABgBTABYAUwAmAFMANgBTAEYAUwBWAFMAZgBTAHYAUwCGAFMAlgBTAKYAUwC2AFMAxgBTAA1dQQUA1QBTAOUA
UwACXbgAUxC4ABnQuAAZL7gAUxC4ABvQuAAbL7gAUxC4AB3QuAAdL7gAUxC4AB/QuAAfL7gAUxC4ACHQuAAhL7gAWxC4AD3QuAA9L7gAWxC4AD/QuAA/L7gA
WxC4AEHQuABBLzAxNjUQEzQ1Njc2NzYzMhcWFxYXFhcWFxYzMjc2NTQnJjU0NzY3NjMyFxYXFhcWFRADBgcGIyInJicCJyYjIhUUFxYVFAcGBwYjJyMiJyYn
JicEFxYVFAcGIyInJjU0NzYzRQwCIB06LVBNLDEfIBcGEDkhOxkLBAQBAgEBPy9rTCkuFRUBAhgILjFpSiw8FqVOHQ8VBwcVEykfQTUlLxkjFBYDAnotMjAr
P0MwNTIuQfvqAQQB5woETSklDwsLDB8gPQ4rnEyHGRU0KlxnNCgjQhkTCwwfIDybhv4e/vNoODkMECgBLKE7YSx0fTJKJSEMCQEFCBcaMukkKUZBJSIkKEFD
JyQAAAACAFD+fQRhBToAQABQAGa4AI0rALoAOwBIAJAruABIELgAUNwBugBEAEwAkCtBGwAGAEQAFgBEACYARAA2AEQARgBEAFYARABmAEQAdgBEAIYARACW
AEQApgBEALYARADGAEQADV1BBQDVAEQA5QBEAAJdMDEAFxYzMjc2NzYzMhcWFxYXFBcUBwYHBiMiJyYnAicmJyYjIgcGFRQXFhUUBwYjIicmJyYnAjU0NzY3
NjMyFxYdARIXFhUUBwYjIicmNTQ3NjMB4gMCCAcjNyM+M6hdSRwPAwEhHTotTqUEAgMJDAgaFx8gFhkICj8walUzQQMCBhgBAj8qYlctP7ktMjArP0MwNTIu
QQStBwcSHQ0XsYv2iugdDEYmIQ0KXx1WASpONh4bHiAzKLPzSjwXEhQZNzZ+Ah/gQDM/Fg4TGkML+tokKUZBJSIkKEFDJyQAAAAAAgBF/tcExgWUAE8AZwA/
uACNKwC6AFgAYwCQK7gAYxC4AFDQuABQL7gAWBC4AFbQuABWL7gAWBC4AFrQuABaL7gAYxC4AGXQuABlLzAxNjUQEzQ1Njc2NzYzMhcWFxYXFhcWFxYzMjc2
NTQnJjU0NzY3NjMyFxYXFhcWFRADBgcGIyInJicCJyYjIhUUFxYVFAcGBwYjJyMiJyYnJicBIicmNTQzNjMgFxYXFhUUBwYjJyIHBiNFDAIgHTotUE0sMR8g
FwYQOSE7GQsEBAECAQE/L2tMKS4VFQECGAguMWlKLDwWpU4dDxUHBxUTKR9BNSUvGSMUFgMBJhEIBydcVgESUhkIBQcLGkhEj5FG++oBBAHnCgRNKSUPCwsM
HyA9DiucTIcZFTQqXGc0KCNCGRMLDB8gPJuG/h7+82g4OQwQKAEsoTthLHR9MkolIQwJAQUIFxoy/lcgGypeAQYCHxMsKRQdAQMCAAAAAAIAUP7XBGEFOgBA
AFgAP7gAjSsAugBJAFQAkCu4AFQQuABB0LgAQS+4AEkQuABH0LgARy+4AEkQuABL0LgASy+4AFQQuABW0LgAVi8wMQAXFjMyNzY3NjMyFxYXFhcUFxQHBgcG
IyInJicCJyYnJiMiBwYVFBcWFRQHBiMiJyYnJicCNTQ3Njc2MzIXFh0BAyInJjU0MzYzIBcWFxYVFAcGIyciBwYjAeIDAggHIzcjPjOoXUkcDwMBIR06LU6l
BAIDCQwIGhcfIBYZCAo/MGpVM0EDAgYYAQI/KmJXLT+bEQgHJ1xWARJSGQgFBwsaSESPkUYErQcHEh0NF7GL9oroHQxGJiENCl8dVgEqTjYeGx4gMyiz80o8
FxIUGTc2fgIf4EAzPxYOExpDC/oaIBsqXgEGAh8TLCkUHQEDAgAAAwBDAAsD/AbtADoATABcAG64AI0rALoATQAXAJAruAAXELgALNC4ABcQuABU3AG6AFAA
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
FRQXFhUUBwYjIicmJyYnAjU0NzY3Njc2MzIXFh0BFDMyNzY3NjMBIicmNTQzNjMgFxYXFhUUBwYjJyIHBiMDrzoyIyM3OjwXMB8SHRxzCAo/MGpVM0EDAgYY
AQIhGjMfPlctPxINEzpTV0z88xEIBydcVgESUhkIBQcLGkhEj5FGBTw+N1JJTEsvMxAKBAeOKbz0QDwXEhQZNzZ/Ah7gQDMuFxQGBBMaQwYqFD0oKvmcIBsq
XgEGAh8TLCkUHQEDAgAAAAACACf+fQNyBYAASQBZAHK4AI0rALoASQBRAJAruABJELgAAdC4AAEvuABRELgAWdwBugBNAFUAkCtBGwAGAE0AFgBNACYATQA2
AE0ARgBNAFYATQBmAE0AdgBNAIYATQCWAE0ApgBNALYATQDGAE0ADV1BBQDVAE0A5QBNAAJdMDEAFxYXFhUUBwYjIicmIyIHBhUUFxYXFhcWFxYVFAcGBwYj
IicmJyY1NDc2NzYzMhcWMzI3NjU0JyYnJicmJyYnJicmNTQ3Njc2MxIXFhUUBwYjIicmNTQ3NjMCTUVaLigfIC8WMUEmHA4MHhM5USpHJi83O2Rvi1deaDMq
GRgkJSAJB4FHHxEPCQoSESVkMFAuNwoCRj9xaIAILTIwKz9DMDUyLkEFfwwNSD5XTjs9Cw0JBwsXGhAjNCI8RVZrYFxhOkAZHC8mTj5GQy0wBD0MChANDQ0J
CBEvHzVDU3MVFXxXTyom+hkkKUZBJSIkKEFDJyQAAAAAAgAX/n0DjwU8AEsAWwByuACNKwC6AAcAUwCQK7gABxC4AAXQuAAFL7gAUxC4AFvcAboATwBXAJAr
QRsABgBPABYATwAmAE8ANgBPAEYATwBWAE8AZgBPAHYATwCGAE8AlgBPAKYATwC2AE8AxgBPAA1dQQUA1QBPAOUATwACXTAxEjc2NzY3NjMyFxYXFhUUBwYH
BiMiJyYjIhUUFxYXFhcWFxYVFAcGBwYjIicmJyY1NDc2NzYzMhcWFxYXFjMyNzY1NCcmJyYnJicmNQAXFhUUBwYjIicmNTQ3NjN4LS1RVW02LKNZIRIQFhcl
Fh4NIC4aWyAUMysTWi0zPjxpaIByZmtGIxkZJyssFBkPHzMcDBYeFRozGTU7Gy0aSwGdLTIwKz9DMDUyLkEEI1JSMzUIBDcVLys2QzQ4CwcCAxoPGxAkHg5H
SVRldVlVLy4mKEkkPDM2NSIkCwYRHAgDBwgRGCUSHyQUIydxe/vUJClGQSUiJChBQyckAAACAAP+fQNoBaQAQQBRAJa4AI0rALoAQQBJAJAruABBELgAP9C4
AD8vuABJELgAUdwBugBFAE0AkCtBBQDaAE0A6gBNAAJdQRsACQBNABkATQApAE0AOQBNAEkATQBZAE0AaQBNAHkATQCJAE0AmQBNAKkATQC5AE0AyQBNAA1d
uABNELgAJdC4ACUvuABNELgAKdC4ACkvuABNELgAK9C4ACsvMDEAFxYXFhcWFRQHBgcGByIjBgcGFRQXFhUUBwYHBiMiIyInJicmJwI1NDc2NTQnJiMHIicm
KwEiJyY1NDc2NzY3NjMCFxYVFAcGIyInJjU0NzYzAtImKBcYDQsPDCsZOwoEKQ4KFBQMDiUkTwoRUR4vFRcBCAgDCQoYEQweGgkIQSEaFBMkMM6rkJAtMjAr
P0MwNTIuQQWjCQobHDszQU40LQ8KAgIUDiRt+v5xUiUqDw8EBxgaOQEOpuhGGR0ZDQ8BAQFOPl5TMCoRGA8N+fUkKUZBJSIkKEFDJyQAAAAAAgAK/n0DMAVV
AFIAYgB+uACNKwC6AAUAWgCQK7gABRC4AAPQuAADL7gAWhC4AGLcAboAVgBeAJAruABWELgAGdC4ABkvQQUA2gBeAOoAXgACXUEbAAkAXgAZAF4AKQBeADkA
XgBJAF4AWQBeAGkAXgB5AF4AiQBeAJkAXgCpAF4AuQBeAMkAXgANXTAxEjc2NzYzMhcWFRQHBhUUFxYzMjc2MzIXFhUUBwYrASIHBgcGFRQXFjMyNzYzMhcW
FRQHBiMiJyYnJicmJyYnJicmJyY1NDc2NzY3Njc2NTQnJjUAFxYVFAcGIyInJjU0NzYzohsaOSxeTR4gAgMFBQ4ECg0IOBgWHyA3CRcKCgICDQUmEi4qECwN
MUNFlYBUSislDgkJAgEDGzYVDgoLHBw1DwYGAgMBwS0yMCs/QzA1Mi5BBQwdGwkHFRdAFygsGxQHBwEBIyBHVzAwCwsZEDBbXx0KCSF9TVorLDwzZF1uSI8o
EykCBDglRDIbHhAPBAEODBcMHSMT+sckKUZBJSIkKEFDJyQAAAAAAgAUAFIFtQb9AF0AeQAzuACNKwC6AGMANQCQK7gANRC4ADHQuAAxL7gANRC4ADPQuAAz
L7gANRC4ADfQuAA3LzAxABcWFxYXFjMyNzY3Njc2NzYzMhcWFxYVFAcGBwYHBgcGIyInJicmIyIHBgcGBwYHBgcGIwYjIicmJyYnAgMmNTQ3Njc2MzIXFhcW
FxYXFhcWMzI3Njc2NzY3Njc2MwA3Njc2MzIXFhcWFxYVFAcGBwYjIicmJyYnJjUDJRYiFBgNHR4bHBQTDAUEKSE4TDA4HB8hEi0aCAtRR465CxIVExISDg8I
Ax0YLBs3CwZGSx8SLBkWCX45AjAhVDMkXhYPDAcKBgMHDgwRFRQUBwcRDxsVJyYe/sMYFiAhGAsHOG9RJxAVExwdGAkIRlEzYRMEEgYJHyJHm3dZkWFBKBIO
CgsbHDGT44T2kTZIHxtSkUtKS06UJxcTCgUGAQcBAxUUKAIyAaQMCjcbExAJPSpaNXFEHEAgHi4uREAjIQ4LBQQCXyooHB4GLlc+IA0XGyMhFxgEKDYiQw0b
AAIAIQA/BZcG+ABfAHsAJ7gAjSsAugBlADcAkCu4ADcQuAAj0LgAIy+4ADcQuAAl0LgAJS8wMQAXFhcWFxQXFhcWMzI3NjUQNzYzMhcWFxYVBgMCBwYHBgcG
IyIjIicmJyYnJicmIyIHBgcGBwYjIicmJyYDAgMmNTQ3Njc2MzIXFhcWFxYXFjMyNzY3Njc2NzY3Njc2MwA3Njc2MzIXFhcWFxYVFAcGBwYjIicmJyYnJjUD
GxYjFRgOARIQIBsMBwgaE3UcI1gjMgc2IxIGERU0NGsIET8fMx0jBRMUExISDw4JBG89a1gyQw4xLCUYAS8hVDYnLRwhBQIIGBIgGw4MAwYEAgcQDxoVJyQd
/sYYFiAhGAsHOG9RJxAVExwdGAkIRlEzYRME6AYJHyNIAQt9U54bHTMBfF1GBAkSGj7T/jj+3nwoEhcJCQMGEhUpkU1KS02TPxcNFBtA1QE8AQcBBggIOxwT
DwoNECINRttwyzgNrYkRQCIgDwsFBAGEKigcHgYuVz4gDRcbIyEXGAQoNiJDDRsAAAIAFABSBbUG/QBdAHkAM7gAjSsAugBzADUAkCu4ADUQuAAx0LgAMS+4
ADUQuAAz0LgAMy+4ADUQuAA30LgANy8wMQAXFhcWFxYzMjc2NzY3Njc2MzIXFhcWFRQHBgcGBwYHBiMiJyYnJiMiBwYHBgcGBwYHBiMGIyInJicmJwIDJjU0
NzY3NjMyFxYXFhcWFxYXFjMyNzY3Njc2NzY3NjMABwYHBgcGIyInJicmNTQ3Njc2NzYzMhcWFxYVAyUWIhQYDR0eGxwUEwwFBCkhOEwwOBwfIRItGggLUUeO
uQsSFRMSEg4PCAMdGCwbNwsGRksfEiwZFgl+OQIwIVQzJF4WDwwHCgYDBw4MERUUFAcHEQ8bFScmHgEjE2EzUUYICRgdHBQUECdRbzgHCxghHxcYBBIGCR8i
R5t3WZFhQSgSDgoLGxwxk+OE9pE2SB8bUpFLSktOlCcXEwoFBgEHAQMVFCgCMgGkDAo3GxMQCT0qWjVxRBxAIB4uLkRAIyEOCwUEAiQNQyI2KAQYFyEjGxcN
ID5XLgYeHCgqIAACACEAPwWXBvgAXwB7ACe4AI0rALoAdQA3AJAruAA3ELgAI9C4ACMvuAA3ELgAJdC4ACUvMDEAFxYXFhcUFxYXFjMyNzY1EDc2MzIXFhcW
FQYDAgcGBwYHBiMiIyInJicmJyYnJiMiBwYHBgcGIyInJicmAwIDJjU0NzY3NjMyFxYXFhcWFxYzMjc2NzY3Njc2NzY3NjMABwYHBgcGIyInJicmNTQ3Njc2
NzYzMhcWFxYVAxsWIxUYDgESECAbDAcIGhN1HCNYIzIHNiMSBhEVNDRrCBE/HzMdIwUTFBMSEg8OCQRvPWtYMkMOMSwlGAEvIVQ2Jy0cIQUCCBgSIBsODAMG
BAIHEA8aFSckHQEmE2EzUUYICRgdHBQUECdRbzgHCxghHxcYBOgGCR8jSAELfVOeGx0zAXxdRgQJEho+0/44/t58KBIXCQkDBhIVKZFNSktNkz8XDRQbQNUB
PAEHAQYICDscEw8KDRAiDUbbcMs4Da2JEUAiIA8LBQQBSQ1DIjYoBBgXISMbFw0gPlcuBh4cKCogAAADABQAUgW1Bn4AXQBtAH0A4LgAjSsAugBtAGUAkCu4
AG0QuABu0LgAZRC4AHXQAboAYQBpAJArugBxAHkAkCu4AHEQuAAL0LgACy+4AHEQuAAN0LgADS+4AGkQuABJ0LgASS9BGwAGAGEAFgBhACYAYQA2AGEARgBh
AFYAYQBmAGEAdgBhAIYAYQCWAGEApgBhALYAYQDGAGEADV1BBQDVAGEA5QBhAAJdQQUA2gB5AOoAeQACXUEbAAkAeQAZAHkAKQB5ADkAeQBJAHkAWQB5AGkA
eQB5AHkAiQB5AJkAeQCpAHkAuQB5AMkAeQANXTAxABcWFxYXFjMyNzY3Njc2NzYzMhcWFxYVFAcGBwYHBgcGIyInJicmIyIHBgcGBwYHBgcGIwYjIicmJyYn
AgMmNTQ3Njc2MzIXFhcWFxYXFhcWMzI3Njc2NzY3Njc2MwIXFhUUBwYjIicmNTQ3NjMgFxYVFAcGIyInJjU0NzYzAyUWIhQYDR0eGxwUEwwFBCkhOEwwOBwf
IRItGggLUUeOuQsSFRMSEg4PCAMdGCwbNwsGRksfEiwZFgl+OQIwIVQzJF4WDwwHCgYDBw4MERUUFAcHEQ8bFScmHnktMjArP0MwNTIuQQGeLTIvK0BDMDUz
LUIEEgYJHyJHm3dZkWFBKBIOCgsbHDGT44T2kTZIHxtSkUtKS06UJxcTCgUGAQcBAxUUKAIyAaQMCjcbExAJPSpaNXFEHEAgHi4uREAjIQ4LBQQCayQpRkEl
IiQoQUIoJCQpRkElIiQoQUIoJAAAAwAhAD8FlwZ5AF8AbwB/APi4AI0rALoAbwBnAJAruABnELgAE9C4ABMvuABnELgAFdC4ABUvuABnELgAR9C4AEcvuABv
ELgAcNC4AGcQuAB30AG6AGMAawCQK7oAcwB7AJAruABrELgAS9C4AEsvuABrELgATdC4AE0vQRsABgBjABYAYwAmAGMANgBjAEYAYwBWAGMAZgBjAHYAYwCG
AGMAlgBjAKYAYwC2AGMAxgBjAA1dQQUA1QBjAOUAYwACXUEFANoAewDqAHsAAl1BGwAJAHsAGQB7ACkAewA5AHsASQB7AFkAewBpAHsAeQB7AIkAewCZAHsA
qQB7ALkAewDJAHsADV0wMQAXFhcWFxQXFhcWMzI3NjUQNzYzMhcWFxYVBgMCBwYHBgcGIyIjIicmJyYnJicmIyIHBgcGBwYjIicmJyYDAgMmNTQ3Njc2MzIX
FhcWFxYXFjMyNzY3Njc2NzY3Njc2MwIXFhUUBwYjIicmNTQ3NjMgFxYVFAcGIyInJjU0NzYzAxsWIxUYDgESECAbDAcIGhN1HCNYIzIHNiMSBhEVNDRrCBE/
HzMdIwUTFBMSEg8OCQRvPWtYMkMOMSwlGAEvIVQ2Jy0cIQUCCBgSIBsODAMGBAIHEA8aFSckHXYtMjArP0MwNTIuQQGeLTIvK0BDMDUzLUIE6AYJHyNIAQt9
U54bHTMBfF1GBAkSGj7T/jj+3nwoEhcJCQMGEhUpkU1KS02TPxcNFBtA1QE8AQcBBggIOxwTDwoNECINRttwyzgNrYkRQCIgDwsFBAGQJClGQSUiJChBQigk
JClGQSUiJChBQigkAAAAAgAU/n0FtQUrAF0AbQBmuACNKwC6ABEAZQCQK7gAZRC4AG3cAboAYQBpAJArQRsABgBhABYAYQAmAGEANgBhAEYAYQBWAGEAZgBh
AHYAYQCGAGEAlgBhAKYAYQC2AGEAxgBhAA1dQQUA1QBhAOUAYQACXTAxABcWFxYXFjMyNzY3Njc2NzYzMhcWFxYVFAcGBwYHBgcGIyInJicmIyIHBgcGBwYH
BgcGIwYjIicmJyYnAgMmNTQ3Njc2MzIXFhcWFxYXFhcWMzI3Njc2NzY3Njc2MxIXFhUUBwYjIicmNTQ3NjMDJRYiFBgNHR4bHBQTDAUEKSE4TDA4HB8hEi0a
CAtRR465CxIVExISDg8IAx0YLBs3CwZGSx8SLBkWCX45AjAhVDMkXhYPDAcKBgMHDgwRFRQUBwcRDxsVJyYeNS0yMCs/QzA1Mi5BBBIGCR8iR5t3WZFhQSgS
DgoLGxwxk+OE9pE2SB8bUpFLSktOlCcXEwoFBgEHAQMVFCgCMgGkDAo3GxMQCT0qWjVxRBxAIB4uLkRAIyEOCwUE+4YkKUZBJSIkKEFDJyQAAAACACH+fQWX
BWAAXwBvAHq4AI0rALoARwBnAJAruABHELgAE9C4AEcQuAAV0LgAFS+4AGcQuABv3AG6AGMAawCQK0EFANoAawDqAGsAAl1BGwAJAGsAGQBrACkAawA5AGsA
SQBrAFkAawBpAGsAeQBrAIkAawCZAGsAqQBrALkAawDJAGsADV0wMQAXFhcWFxQXFhcWMzI3NjUQNzYzMhcWFxYVBgMCBwYHBgcGIyIjIicmJyYnJicmIyIH
BgcGBwYjIicmJyYDAgMmNTQ3Njc2MzIXFhcWFxYXFjMyNzY3Njc2NzY3Njc2MxIXFhUUBwYjIicmNTQ3NjMDGxYjFRgOARIQIBsMBwgaE3UcI1gjMgc2IxIG
ERU0NGsIET8fMx0jBRMUExISDw4JBG89a1gyQw4xLCUYAS8hVDYnLRwhBQIIGBIgGw4MAwYEAgcQDxoVJyQdOC0yMCs/QzA1Mi5BBOgGCR8jSAELfVOeGx0z
AXxdRgQJEho+0/44/t58KBIXCQkDBhIVKZFNSktNkz8XDRQbQNUBPAEHAQYICDscEw8KDRAiDUbbcMs4Da2JEUAiIA8LBQT6sCQpRkElIiQoQUMnJAAAAAAC
ACH+9ANvBTEARwBXAHK4AI0rALoABQBPAJAruAAFELgAA9C4AAMvuABPELgAV9wBugBLAFMAkCtBGwAGAEsAFgBLACYASwA2AEsARgBLAFYASwBmAEsAdgBL
AIYASwCWAEsApgBLALYASwDGAEsADV1BBQDVAEsA5QBLAAJdMDESNzY3NjMyFxYXFhcWFRQHBgcGBwYVFDMyNzYzMhcWFxQVFhUUBwYHBgcGByInJicmJyYn
JjU0NzY3Njc2NTQjIgcGIyInJjUAFxYVFAcGIyInJjU0NzYzITYxZ11vploqIRYWIC4dWWI3ESYhTE8jLxYSCAcNDyQv16GgLyokFgQHDgYIEDN1SiIUIxc4
SiY5GREB6S0yMCs/QzA1Mi5BBPoTEQoIEAgqGzRHLzFMMXmGUhsOFhAQLyRLAgNCGSkWGQ0QDwwGLCU7CRIkERwWIB5itXQ6IRIXCg1IM1L7hyQpRkElIiQo
QUMnJAAAAAIANf59A20FMwBDAFMAfrgAjSsAugAHAEsAkCu4AAcQuAAD0LgAAy+4AAcQuAAF0LgABS+4AEsQuABT3AG6AEcATwCQK0EbAAYARwAWAEcAJgBH
ADYARwBGAEcAVgBHAGYARwB2AEcAhgBHAJYARwCmAEcAtgBHAMYARwANXUEFANUARwDlAEcAAl0wMRI3Njc2NzYzMhcWFxYXFhcWFRQHBgcGBwYVFDMyNzYz
MhcWFRQHBgcGBwYjIicmNTQ3Njc2NzY1NCMiBwYjIicmJyY1ABcWFRQHBiMiJyY1NDc2MzYcJ2kbQMFSTRkiFBEdEgYJMCs+PyskFxE7USFKHxoiHjo8z9FB
UikjCwwWg4sQLhxAPhorGRYJBwHdLTIwKz9DMDUyLkEExSk5AwECBgUIGhZCKxIbFiVtY3ByOjASDg0SOzBbVCwmCgsSE05BaDMsLxytzRgOGAoJHxoyJzr7
KCQpRkElIiQoQUMnJAAAAQBE//UFKAWkAF8At7gAjSsAuABbL7gAJ0VYuAAPLxu5AA8AKz5ZuAAnRVi4ABEvG7kAEQArPlm4ACdFWLgASS8buQBJACs+WbgA
J0VYuABLLxu5AEsAKz5ZuAAnRVi4AE0vG7kATQArPlm4AFsQuAA53AG6AAMANQCQK0EFANoANQDqADUAAl1BGwAJADUAGQA1ACkANQA5ADUASQA1AFkANQBp
ADUAeQA1AIkANQCZADUAqQA1ALkANQDJADUADV0wMQAHBhUUFxYXFhUUBwYHBiMiJyYnJjU0NzY3NjMyFxYXMjc2NTQnJicmJyYnJjU0NzY3Njc2NTQnJiMi
BwYVFhcWFxYVFAcGBwYHBiMiJyYnJicmNTQ3Njc2NzYzIBcWFQQzNUqbZzs3MDNfaZBBQFUyPxMTHyEmFS84HRsbIRUQQ2RPMCEeGA8kFwgOJCUqKx8iAxEM
BQgEBRgWMSJXRCEqBwwKDQcJS0RxaHwBEoBpBKZRb1V7RS9gW2tjVFkzOA4SJzBMLi0vHB8SFQEJCxEPDwskNy0cNTMpPzAbKBkOFRcuKComKUBiyYlKfG9C
Nz4dGggGFRlDbrHguIJij2NZLio7MFYAAAIAPgA+A74HAgBXAI4BErgAjSsAugBbAIMAkCu6AGMAeQCQK7gAWxC4AG/QuABvL7gAeRC4AIrQuACKLwG4AI8v
uABnL7gAjxC4AI7QuACOL7gABdC4AAUvQQUA2gBnAOoAZwACXUEbAAkAZwAZAGcAKQBnADkAZwBJAGcAWQBnAGkAZwB5AGcAiQBnAJkAZwCpAGcAuQBnAMkA
ZwANXbgAZxC4AHXcuAAL0LgACy+4AHUQuAAT0LgAEy+4AGcQuAA50LgAOS+4AI4QuACF3LgAW9C4AFsvuABnELgAZdC4AGUvuABnELgAadC4AGkvuABnELgA
a9C4AGsvuAB1ELgAc9C4AHMvuABnELgAedC4AHkvuACFELgAg9C4AIMvMDESNzY3Njc2NzYzMhcWFxYVFAcGBwYHBgciByIHBhUUFxYzNjc2MzIXFhUUBwYH
BgcGBwYVFBcWMzI3Njc2MzIXFhcWFRQHBgcGIyInJicCETQ3NjU0JyY1Ejc2MzIXFhcWFxYzMjc2NTQnJjU0NzYzMhcWFxYVFAcGIyInJicmJyYnJiMiFRcU
BwYjIicmNUAJDB0sRy1UldE5IzIQHhIZPkSJNRoGCx8LCwoKGEkrGBgpGRcMDRgpPVASGAcIFhVXSCVAKiofGw8NW2e1xHlQJisJIQMBAQGgMi9QQCkYGwwG
CQkOCQcBAR0ZJCEWGgICLTJbLCMgHQUNDgcLBg4BEhQxNRUQBKQdJBkjEgsIDwoPJkVYRic2CAkKBAIBCQkjHQwMAw0HLyo3JhodBAgLDggIGCIQFBAOBQot
JT82NHkVGBYYHyNbAUABKHs0FxkOHB0PAiYzLyEULBQGCxgTEQQEAwQYDw0LDBYTE145PxQRIwcRFAcMMRgcDhAfGTMAAAADACkAbAPABo4ANQBFAHwBGrgA
jSsAugBJAHEAkCu6AFEAZwCQK7oAOQANAJArugA1AEEAkCu4AA0QuAAL0LgACy+4AEkQuABd0LgAXS+4AGcQuAB40LgAeC8BugBzAHwAkCu6AAUAPQCQK7gA
cxC4ADbQuAA2L0EFANoAPQDqAD0AAl1BGwAJAD0AGQA9ACkAPQA5AD0ASQA9AFkAPQBpAD0AeQA9AIkAPQCZAD0AqQA9ALkAPQDJAD0ADV26AFUAPQAFERI5
uABVL0EFANoAVQDqAFUAAl1BGwAJAFUAGQBVACkAVQA5AFUASQBVAFkAVQBpAFUAeQBVAIkAVQCZAFUAqQBVALkAVQDJAFUADV24AFnQuABZL7gAVRC4AGPc
uABh0LgAYS8wMQAXFhcWFxQHBgcGBwYHBgcGFRQXFjMyNzY3Njc2MzIXFhcWFRQHBgcGIyInJicmNTQ3Njc2MwIXFjMyNzY1NCcmIyIHBhUCNzYzMhcWFxYX
FjMyNzY1NCcmNTQ3NjMyFxYXFhUUBwYjIicmJyYnJicmIyIVFxQHBiMiJyY1AnVRVTE2ARcYKS04cmoaDQ0kIjUsNB47DAUQESgoJBcYFEBpa3SDbXlETDQ3
anSifhcRKj8aJBcbKzQhHagyL1BAKRgbDAYJCQ4JBwEBHRkkIRYaAgItMlssIyAdBQ0OBwsGDgESFDE1FRAFTicqTlZ2RkZJLTIEBwIBEA8YMxwbEgocBgMH
JyM3NzAsGU8vMEFJi53inoGLTlX+TgsICg0mHRUXGhghAm8zLyEULBQGCxgTEQQEAwQYDw0LDBYTE145PxQRIwcRFAcMMRgcDhAfGTMAAAAAAv/aAC0D3gds
AEgAZAAjuACNKwC6AE4AMgCQK7gAMhC4ADDQuAAyELgANNC4ADQvMDEAFxYXFhcWFxYzMjc2NzY3Njc2NzYzMhcWFRQHBgcGBwYHBgcGFRQXFhUHBgcGBwYj
IiMmJyYnJicmJyY1JicmJyYnJjU0NzYzAjc2NzYzMhcWFxYXFhUUBwYHBiMiJyYnJicmNQEvHSQICRQZDhgXEhAJEg8JEBAMMiU8YjpDARcuHEA/HgwFBggL
AQIWFCofPQMGXiExFRYCAQIFAS1XVGYdA1tDgk8YFiAhGAsHOG9RJxAVExwdGAkIRlEzYRMFjgoNHyNefDBRNiBcUCU/IxkKCBIUKAQFd35MkpBPIRocIylN
ZkooPyEdCwgBBAcYGTkjP41lOFCbsttzDQw2FRABUiooHB4GLlc+IA0XGyMhFxgEKDYiQw0bAAAAAgA0AAMDxgb4AE8AawBcuACNKwC4ACdFWLgAGy8buQAb
AC0+WbgAJ0VYuAAdLxu5AB0ALT5ZuAAnRVi4AGEvG7kAYQAtPlm4ACdFWLgAYy8buQBjAC0+WbgAJ0VYuABlLxu5AGUALT5ZMDESNzYzMhcWFRQHBhUUFxYz
Mjc2NTQnJjU0NzY3NjMyFxYXFhcWFRAHBiEiJyY1NDc2NzYzMhcWFxYXFjMyNzY1NCcmIyIHBgcGIyInJicmNRI3Njc2MzIXFhcWFxYVFAcGBwYjIicmJyYn
JjU1ER6xoAYBAQENESwlDw0IByEdNi09QyIqBgYJDXGF/s+RZFgWFiEkJAsLCxY8HjQlQyMqAgIGBxArPTU9gEg9GRKYGBYgIRgLBzhvUScQFRMcHRgJCEZR
M2ETBLsyVH8WHBImJhNfLjwtJEcwWEYhNyIdDQsaHklLrudn/sCivTkzXzU4NiMmAwMHEQcLJCtgEwgLECwVFFNHimqvAjQqKBweBi5XPiANFxsjIRcYBCg2
IkMNGwAAAAL/2v59A94FjgBIAFgAkrgAjSsAugAAAFAAkCu4AAAQuAAV0LgAUBC4AFjcAboATABUAJAruABUELgAONC4ADgvuABUELgAOtC4ADovuABUELgA
PNC4ADwvQRsABgBMABYATAAmAEwANgBMAEYATABWAEwAZgBMAHYATACGAEwAlgBMAKYATAC2AEwAxgBMAA1dQQUA1QBMAOUATAACXTAxABcWFxYXFhcWMzI3
Njc2NzY3Njc2MzIXFhUUBwYHBgcGBwYHBhUUFxYVBwYHBgcGIyIjJicmJyYnJicmNSYnJicmJyY1NDc2MwAXFhUUBwYjIicmNTQ3NjMBLx0kCAkUGQ4YFxIQ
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
Cy8buQALAC0+WboAJwAXAJAruAALELgAH9xBBQDZAB8A6QAfAAJdQRsACAAfABgAHwAoAB8AOAAfAEgAHwBYAB8AaAAfAHgAHwCIAB8AmAAfAKgAHwC4AB8A
yAAfAA1dAbgAKC+4ABsvuAAoELgABdC4AAUvuAAj3EEbAAYAIwAWACMAJgAjADYAIwBGACMAVgAjAGYAIwB2ACMAhgAjAJYAIwCmACMAtgAjAMYAIwANXUEF
ANUAIwDlACMAAl24AADQuAAAL0EFANoAGwDqABsAAl1BGwAJABsAGQAbACkAGwA5ABsASQAbAFkAGwBpABsAeQAbAIkAGwCZABsAqQAbALkAGwDJABsADV24
ABsQuAAR3DAxEicmJyY1NDc2NzYzMhcWFxYVFAcGBwYjNjc2NTQnJiMiBwYVFBcWM/k8PyQoKSZBPkhJPT8kJyomQj9ILRgbGhcjIxgaGRckAtslJ0hPa2dM
RiYkJSVFSmJsUUopJtofIzs9IyAgJD07Ih8AAAABADEC3gIXBWkAOwC+uACNKwC6AA8ANQCQK7gANRC4ADPQuAAzL7gANRC4ADfQAbgAPC+4AC0vuAA8ELgA
ANC4AAAvuAAN3LgAB9C4AAcvQQUA2gAtAOoALQACXUEbAAkALQAZAC0AKQAtADkALQBJAC0AWQAtAGkALQB5AC0AiQAtAJkALQCpAC0AuQAtAMkALQANXbgA
LRC4ACPcuAAh0LgAIS+4AC0QuAAr0LgAKy+4AC0QuAAv0LgALy+4AC0QuAAx0LgAMS8wMRI3Njc2MzIXFhUGBwYHFDMyNzY1NDc2NTQ3NjMyFxYXFhcWFRQH
BiMGIyInJjcmJyYnJiMiByIjIicmNTITEQgJViMTFwMJCwQnEAcJAgIoFzQmFBoDAwcIGBkvGQ8vDAsBAQIDCAoaDysuETwaFgQ2fXMeJQwNGicsNzkSBAUM
GkRFFSUMBwsPIye4yVkuDgwCFRYxLh4aCQoBGBcxAAAAAQAyABwECwWWAGwAU7gAjSsAugAAAGUAkCu4AAAQuABL0LgASy+4AAAQuABN0LgATS+4AGUQuABV
0LgAVS+4AGUQuABX0LgAVy+4AGUQuABZ0LgAWS+4AEsQuABa3DAxEjc2ETQnJjU0NzY3Njc2MzIXFhcWFxYVFBUUBwYHBiMiJyYjIgcGBwYHBhUUFxYzMjM2
MxcyFxYXFhUUFRQHBgcGKwEGBwYVFBUGFRYXFhcWFRQHBiMiJyIrAQYHBgcGIyInJj0BIyInJjU0M5g1BAEBKS5aIUHXbS8sPCAcCgcGCSEjThctUUsmDAcD
AQEBDA4gBwgPHFUvFxUIBQUIGx5CSCcJCQFjLiALBgoNIQsNGCouAxMVMyxjWio6bRYKCTIBegGJAXWKYS8jWDc+BAIDCgECGxcuIT8IEFQdLxQVAQIXDzAP
Bw8LJhIVAQEPDh8XMgMFTRwtFBYBCwweDggICAIDAiEULysWHwFBHR8LChYfUQcjHC1kAAABADIAEgS2BZUAbACDuACNKwC6AAAAZQCQK7oACwADAJAruAAL
ELgAJdC4AAsQuAAn0LgAJy+4AAMQuAAv0LgALy+4ACUQuAAw3LgAAxC4ADLQuAAyL7gAABC4ADTQuAA0L7gAABC4ADbQuAA2L7gAZRC4AD7QuAA+L7gANBC4
AD/cuABlELgAY9C4AGMvMDESMyYnIyInJjU0NzMmNTQ3Njc2MzIXFhcWFRQHBiMiJyYjIgcGBxYXFhcWFRQHBiMnIgcWFxYXFhcWFRQHBiMhBgcGFRQzMjc2
MzIXFhUUBwYHBgUiIyInJicmJzQ3Njc2NzY3BisBIicmNTQz6XIIDt0cDgxCZBRWS4h1lJiDRiEdJSYiBANbUlw4Pgb8XSsOCAwSLHlKXwcFzVIrDggMEiz+
8AIEAXgrYFAfQBkVExo9QP6zVx1uOkAdHQEFAwwPCgQEZ08+HA8LQgKZGBsjHDBmATo6iltQJyIhES4pOUZBPwEZHyNCAgQDIRUwLRYgAQEdGwIEAiIUMSwX
Hw8NBAQpBwYiHENZO1MFBgEUFzk6bSgUDBQaGQsLASQdLmcAAAAABAAy//8KUgWaADMARQCYAOQAvLgAjSsAuABuL7gAcC+4AHIvuACAL7gA1C+4ANYvuADY
L7gAKS+4AD0vuABjL7gAZi+4ALgvuAAnRVi4ABkvG7kAGQArPlm4ACdFWLgAGy8buQAbACs+WbgAJ0VYuAAdLxu5AB0AKz5ZuAAnRVi4AB8vG7kAHwArPlm4
ACdFWLgAIS8buQAhACs+WboAoABFAJArugBsAHQAkCu4AHQQuAAL0LgACy+4AHQQuAAN0LgAoBC4AJ7QuACeLzAxABcWFxYVFAcGBwYHBiMiBwYVFBcWFRQH
BgcGBwYjIiMGIyInJicmJyYnJicmNTQ3Njc2MxIHBhUUFxYXFjMyNzY1NCcmIyQ3Njc2MzIXFhUUBwYVFBcWMzI3NjMyFxYVFAcGKwEiBwYHBhUUFxYzMjc2
MzIXFhUUBwYjIicmJyYnJicmJyYnJicmNTQ3Njc2NzY3NjU0JyY1BDc2NzY3NjMyFxYXFhUUBwYHBiMiJyYjIhUUFxYXFhcWFxYVFAcGBwYjIicmJyY1NDc2
NzYzMhcWFxYXFjMyNzY1NCcmJyYnJicmNQIqfG85My0tTVNjChMeEBEEBxUSJhc3DwcBAx0PPSAsBgwJBQkIBQElI0pEbzQLDAUBCAkTLR4cFxkrAm8bGjkr
X00eIAIDBQUOBAoNCDgYFiAfNwkXCgoDAQ0EJxIuKg8tDTFDRZWAVUkrJg0KCAIBAxs2FQ4KCxwcNBAGBQICAwIsLlBWbTUspFkhERAWFyUWHgwgLxpaIBM0
KxJbLDM+O2pogHJma0YjGRkoKiwUGRAfMhwMFh8UGjMZNDwbLRpKBZpJQHRqg3tzc0lOCgEKCyYSMlw8QyMdCQYCAQERGDuBvnHq52kUEm9BPxwb/skREjVM
dSgUGTw5TEcxNakdGwkHFRdAFygsGxQHBwEBIyBHVzAwCwsZEDBbXx0KCSF9TVorLDwzZF1uSI8oEykCBDglRDIbHhAPBAEODBcMHSMTrlJSMzUIBDcVLys2
QzQ4CwcCAxoPGxAkHg5HSVRldVlVLy4mKEkkPDM2NSIkCwYRHAgDBwgRGCUSHyQUIydxewABADEAKQRtBZoAXgDHQAoZAQMCAgEGAAJMS7AiUFhAKwQBAQUB
AAYBAGkNDAIGCwEHCAYHaAADAwJhAAICFE0JAQgICmEACgoTCk4bS7AuUFhAMgAJBwgHCQiABAEBBQEABgEAaQ0MAgYLAQcJBgdoAAMDAmEAAgIUTQAICAph
AAoKEwpOG0AvAAkHCAcJCIAEAQEFAQAGAQBpDQwCBgsBBwkGB2gACAAKCAplAAMDAmEAAgIUA05ZWUAYAAAAXgBdWVdSUEhGI0ZCRjE8JSQUDgcfKxMmPQEj
IicmNTQ7ATY3Njc2MzIXFhcWFRQHBgcGBwYrASIHFhcWFxYVFAcGKwEiBwYdAQQXFhcWFRQHBiMnIgcWFxYzMjc2MzIXFhcWFRQHBiMiJyYnJicjIicmNTQz
5QF8HA8LQpEoUVd6haM5PB4ODAIDBAcRFSYFf2nJUSsOCAwSLHlnoQMBJmcrDggMEix5T2goNTpELigTCx4SDhAUKYN6jnhzUlEnnBwPC0ICvw8PEiIbK2CF
aXE+RQgFLCZEFxs9Gy8XHFMCBAIfEy0qFR0BFxcGAQUCHxMuKRUeAQEqGBoKBSEYPk43TQ8tPTpqZ4YhGyxgAAAAAAQAMgAQBz0FlABPAGcAdwCOAWi4AI0r
ALgAJ0VYuAApLxu5ACkALT5ZuAAnRVi4AFsvG7kAWwAtPlm6AH8AigCQK7oAdwBnAJAruABbELgAb9xBBQDZAG8A6QBvAAJdQRsACABvABgAbwAoAG8AOABv
AEgAbwBYAG8AaABvAHgAbwCIAG8AmABvAKgAbwC4AG8AyABvAA1duACKELgAeNC4AHgvuAB/ELgAgdC4AIEvuACKELgAjNC4AIwvAbgAjy+4AGsvuACPELgA
VdC4AFUvuABz3EEbAAYAcwAWAHMAJgBzADYAcwBGAHMAVgBzAGYAcwB2AHMAhgBzAJYAcwCmAHMAtgBzAMYAcwANXUEFANUAcwDlAHMAAl24AFDQuABQL0EF
ANoAawDqAGsAAl1BGwAJAGsAGQBrACkAawA5AGsASQBrAFkAawBpAGsAeQBrAIkAawCZAGsAqQBrALkAawDJAGsADV24AGsQuABh3LgAhdC4AIUvMDE2NRAT
NDU2NzY3NjMyFxYXFhcWFxYXFjMyNzY1NCcmNTQ3Njc2MzIXFhcWFxYVEAMGBwYjIicmJwInJiMiFRQXFhUUBwYHBiMnIyInJicmJwAnJicmNTQ3Njc2MzIX
FhcWFRQHBgcGIzY3NjU0JyYjIgcGFRQXFjMDIicmNTQ7ATIXFhcWFRQHBisBIgcGIzIMAiAdOi1QTSwxHyAXBhA5ITsZCwQEAQIBAT8va0wpLhUVAQIYCC4x
aUosPBalTh0PFQcHFRMpH0E1JS8ZIxQWAwWkPD8kKCkmQT5IST0/JCcqJkI/SC0YGxoXIyMYGhkXJNkOBgYgkeFCFQcEBgkVOzh1djr76gEEAecKBE0pJQ8L
CwwfID0OK5xMhxkVNCpcZzQoI0IZEwsMHyA8m4b+Hv7zaDg5DBAoASyhO2EsdH0ySiUhDAkBBQgXGjICWiUnSE9rZ0xGJiQlJUVKYmxRSikm2h8jOz0jICAk
PTsiH/45HxkoWgUCHhErJhQbAgIAAgAxApUFngX3AD0AlgCuuACNKwC6AD0AHQCQK7gAHRC4AB/QuAAdELgAIdC4ACEvuAA9ELgAO9C4ADsvAboAEwAnAJAr
QRsABgATABYAEwAmABMANgATAEYAEwBWABMAZgATAHYAEwCGABMAlgATAKYAEwC2ABMAxgATAA1dQQUA1QATAOUAEwACXbgAExC4ABXQuAAVL7gAJxC4ACXQ
uAAlL7gAJxC4ACnQuAApL7gAJxC4ACvQuAArLzAxABcWFxYXFhUUBwYHBgcGIwYHBhUUFxYVFAcGBwYjIiMiJyYnJicmNTQ3NjU0KwEiIyYrASInJjU0NzY3
NjMAIyIHBgcGFQYHBiMiJyYnJjU2NzY3Njc2MzIXFhcWFxYXFjMyNzY3Njc2NzIzNjMyFxYXFhMWFRQHBgcGIyInJicmJyYnJiMiBwYHBgcGIyciIyInJicm
JwHhFhkNDwgGCQcaDyMGAxgIBgsMBwgXFTAFCzASHA0OAQQFARoKBxIQBQUnExAtHXtnVgGlDAUCAgIBBgQFUisiKBcaAxgZEQYbGCMiHR8IGDsgDhUICw1I
DQshFDEEAiISJRUZBh0uAh4dNzUXIg0NBQMECgUJCAsRJQ4IEAwVEwMGGQoRCQIMBfYGBg8RJB8mLx8bCQYBAQEMCBVClplDMhYZCQkDBA4QIqJjjCoPESAB
LiU5XBYOCQj91w4IGgwGQDA9BwkTFSNd0d83FQoJCAgMIHVBFyYgqC0mDwgFBAsOIaX+eA0LLBAOBQgPDSYTJVAdLjVvGAwEBAECBA0DHwAAAwBj//MFLAWP
ACgATACaAP64AI0rALoAcABiAJArugCEAHwAkCu6AJoAjACQK7gAfBC4AHjQuAB4L7gAfBC4AHrQuAB6LwG6AA8AGQCQK7oAXAB0AJAruAAPELgADdC4AA0v
uAAZELgAHNC4ABwvQQUA2gB0AOoAdAACXUEbAAkAdAAZAHQAKQB0ADkAdABJAHQAWQB0AGkAdAB5AHQAiQB0AJkAdACpAHQAuQB0AMkAdAANXboAUAB0AFwR
Ejm4AFAvuACI3EEFANoAiADqAIgAAl1BGwAJAIgAGQCIACkAiAA5AIgASQCIAFkAiABpAIgAeQCIAIkAiACZAIgAqQCIALkAiADJAIgADV0wMRI3Njc2NzYz
MhcWFxYXFhUUBwYHBiMiJyY9ATQ3NCcmIyIHBiMiJyY1BAcGAQIHBiMiJyYnJicmPQE2NzYTADc2MzIXFhcWFxYXFh0BAhcWFRQHBgcGFRQXFhcWFRQHBgcG
IyInJjU0NzYzMhcWFxYzMjc2NTQnJiMiBwYjIicmNTQ3NjM2NzY1JicmIyIHBiMiJyY1NDc2NzYzZCYCBTsmRiIkGh0EBwYFCwsaEi46FyUEAgIGBAwTCx4Z
FgQxDWT+wfNSDR0FBiApKxwfAgmE9AEtTRghBQUSFw8aIhEXCjxEHAcODg4mFRMcHjU8Tl5AQh4fKA0WDAcmIRwRDxQYKggOCwQcCwkFBxAoGhcBEA4WGBoS
CyEaGB8dMDE0BQ4ZAQQnFSYYGzBaw7BcIhAPBQMKEDEzdakKAwUEBS4qJwkVmP4N/oJ9FQEEFhceIR0HDg7PAXYBz2ohAQIMBxEVExobCf3qLTRaOSsLEA8G
BQYRJyQxOzc7IycmJjsqIyMRCgMUDg0TFQ8RAQEUESUYDA8CExATFgwLDgkpKRwgHh0SEgADAGT/8wVyBXQAQQBlALMBiLgAjSsAugCJAHsAkCu6AEEALwCQ
K7oAnQCVAJArugCzAKUAkCu4ALMQuAAb0LgAGy+4ABHcuAAN0LgADS+4ABEQuAAP0LgADy+4ALMQuAAZ0LgAGS+4ALMQuAAd0LgAHS+4AEEQuABa0LgAWi+4
AEEQuABc0LgAXC+4AJUQuACR0LgAkS+4AJUQuACT0LgAky8BugADAC0AkCu6AHUAjQCQK0EbAAYAAwAWAAMAJgADADYAAwBGAAMAVgADAGYAAwB2AAMAhgAD
AJYAAwCmAAMAtgADAMYAAwANXUEFANUAAwDlAAMAAl1BBQDaAI0A6gCNAAJdQRsACQCNABkAjQApAI0AOQCNAEkAjQBZAI0AaQCNAHkAjQCJAI0AmQCNAKkA
jQC5AI0AyQCNAA1dugBpAI0AdRESObgAaS+4AKHcQQUA2gChAOoAoQACXUEbAAkAoQAZAKEAKQChADkAoQBJAKEAWQChAGkAoQB5AKEAiQChAJkAoQCpAKEA
uQChAMkAoQANXTAxABcWFRQHBgcGBwYVFDMyMzYzMhcWFxYVFAcGByIjIicmJyY1NDc2NzY3Njc2NTQnIgcGBwYHBiMiJyY1NDc2NzYzBAcGAQIHBiMiJyYn
JicmPQE2NzYTADc2MzIXFhcWFxYXFh0BAhcWFRQHBgcGFRQXFhcWFRQHBgcGIyInJjU0NzYzMhcWFxYzMjc2NTQnJiMiBwYjIicmNTQ3NjM2NzY1JicmIyIH
BiMiJyY1NDc2NzYzAbg/RicVMBAFCQ8FDBgUIgwSCAc0H6MrDjQcIA8PCgseBxM2GCoXDhEKFBIIDgskIyQHGkZATwOfDWT+wfNSDR0FBiApKxwfAgmE9AEt
TRghBQUSFw8aIhEXKDxEHAcODg4mFRMcHjU8Tl5AQh4fKA0WDAcmIRwRDxQYKggOCwQcCwkFBxAoGhcBEA4WGBoSCyEaGB8dMDE0BXAwNV9GQCUyEQcKBgUB
AwQOECJ9BQIBCgscHjcjGBoeCBIzHDAbFgEMBhIQBgolJSYSEj8kIpwVmP4N/oJ9FQEEFhceIR0HDg7PAXYBz2ohAQIMBxEVExobCf3qLTRaOSsLEA8GBQYR
JyQxOzc7IycmJjsqIyMRCgMUDg0TFQ8RAQEUESUYDA8CExATFgwLDgkpKRwgHh0SEgAAAAABADICPANYA10AGQAfQBwAAQAAAVcAAQEAXwIBAAEATwYAEg4A
GQYYAwYWKwEiJyYjByInJjU0NzY3NiEyFzIXFhUGBwYjAv1cv71aXiMOCgcLIWwBaXJ4HQ0KAQgLFwI9AwQBKh48QRwtAwkBLSI7PyYwAAIAMv/VA4cD6QBJ
AJMB1LgAjSsAugAbAG8AkCu6AJMAeQCQK7oASQAvAJArugAJACUAkCu4ACUQuAA90LgAPS+4AG8QuABT3LgAJRC4AGXQuABvELgAh9C4AIcvAbgAlC+4AA0v
QQUA2gANAOoADQACXUEbAAkADQAZAA0AKQANADkADQBJAA0AWQANAGkADQB5AA0AiQANAJkADQCpAA0AuQANAMkADQANXbgAC9C4AAsvuAANELgAD9C4AA8v
uAANELgAIdy4AA0QuAAl0LgAJS+4AJQQuABD0LgAQy+4ADHcQRsABgAxABYAMQAmADEANgAxAEYAMQBWADEAZgAxAHYAMQCGADEAlgAxAKYAMQC2ADEAxgAx
AA1dQQUA1QAxAOUAMQACXbgAM9C4ADMvuAAxELgANdC4ADUvuAAxELgAN9C4ADcvuAAxELgAOdC4ADkvuABDELgARdC4AEUvuAANELgAVdC4AFUvuAANELgA
V9C4AA0QuABZ0LgAWS+4ACEQuABr0LgADRC4AG/QuABvL7gAMRC4AHvQuAAxELgAfdC4AH0vuAAxELgAf9C4AH8vuAAxELgAgdC4AIEvuAAxELgAg9C4AIMv
uABDELgAjdC4AEMQuACP0LgAjy8wMQAXFhcWFxYXFjMyNzY1NCcmJyYnJjU0NzY3NjMyFxYXFhUUBwYjIicmJyYnJicmIyIVFBcWFRYVFAcGBwYjIicmJyY1
NDc2NzYzEhcWFxYXFhcWMzI3NjU0JyYnJicmNTQ3Njc2MzIXFhcWFRQHBiMiJyYnJicmJyYjIhUUFxYVFhUUBwYHBiMiJyYnJjU0NzY3NjMBfUobFg4YFQwY
EAsFBQkFDQsEBhgWIyQiKBgwGhpERnVDNzEvChQXCxIKEQEBAQQHJiItJBwfDiUDCEhIXlJKGxYOGBUMGBALBQUJBQ0LBAYYFiMkIigYMBoaREZ1QzcxLwoU
FwsSChEBAQEEByYiLSQcHw4lAwhISF4DsCwPGxAiHw8eDwwSFBMLExAJDQ0aGRcPDxUpPzxDcU5PHho2ChoeCxM1ERYCAxEIEQ0WDg0KChM1YBofYTw6/fYr
EBoQIx8OHg8MEhQSDBMQCA4NGhgYDg8UKT89Q3BPTx4bNQsZHgwTNREXAQQQCBINFg0NCQoUNGAaIGA8OgAAAwAy/w8DWASvABkAMwBNAlNLsApQWEAkAgEB
BwEABAEAZwAECAEDBgQDZwAGBQUGVwAGBgVfCQEFBgVPG0uwDFBYQCkAAgEBAnAAAQcBAAQBAGgABAgBAwYEA2cABgUFBlcABgYFXwkBBQYFTxtLsA1QWEAk
AgEBBwEABAEAZwAECAEDBgQDZwAGBQUGVwAGBgVfCQEFBgVPG0uwD1BYQCkAAgEBAnAAAQcBAAQBAGgABAgBAwYEA2cABgUFBlcABgYFXwkBBQYFTxtLsBBQ
WEAkAgEBBwEABAEAZwAECAEDBgQDZwAGBQUGVwAGBgVfCQEFBgVPG0uwElBYQCkAAgEBAnAAAQcBAAQBAGgABAgBAwYEA2cABgUFBlcABgYFXwkBBQYFTxtL
sBNQWEAkAgEBBwEABAEAZwAECAEDBgQDZwAGBQUGVwAGBgVfCQEFBgVPG0uwFVBYQCkAAgEBAnAAAQcBAAQBAGgABAgBAwYEA2cABgUFBlcABgYFXwkBBQYF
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
AADB1AAAxMwAAMcQAADJWAAAy6gAAM3QAADPZAAA0PgAANLAAADVGAAA1eAAANa0AADYZAAA2ZgAANr4AADdgAAA3mQAAN9IAADgWAAA4nQAAOQMAADlaAAA
5nwAAOfAAADpBAAA6nQAAOxsAADt/AAA7wQAAPEcAADyfAAA9BQAAPXAAAD3oAAA+PgAAPqgAAD7iAAA/HwAAP2MAAD+rAAA/8QAAQD4AAECCAABAygAAQR0
AAEF2AABBugAAQhIAAEJuAABC2QAAQ0gAAEO3AABEGwAARI8AAETtAABFWQAARbwAAEYuAABGlwAARxIAAEeJAABIIwAASJwAAEkKAABJYgAAScoAAEpMAAB
KogAASy8AAEutAABMJgAATJsAAEznAABNFgAATWEAAE2nAABN3QAAThoAAE5XAABOcwAATr0AAE8RAABPYwAAT6UAAE/+AABQWQAAUJkAAFDfAABRHAAAUWw
AAFG8AABSDAAAUkwAAFKfAABS5AAAUyoAAFNpAABTwQAAVAkAAFRlAABUtAAAVREAAFVkAABVuAAAVfgAAFY2AABWiQAAVtkAAFcrAABXegAAV9kAAFhEAAB
YlwAAWNcAAFkvAABZfAAAWeMAAFouAABafAAAWssAAFskAABbfgAAXBYAAFyxAABdCgAAXWQAAF3wAABeiwAAXugAAF9AAABfkwAAX/YAAGCWAABhRQAAYY4
AAGHjAABiTQAAYrUAAGMgAABjnwAAY/oAAGSHAABk0AAAZSYAAGWPAABl+gAAZlQAAGa4AABnNAAAZ4AAAGfJAABoIgAAaHgAAGjPAABpIwAAaX4AAGnaAAB
qLAAAaqoAAGr9AABrWgAAa30AAGueAABrvwAAa/kAAGwzAABsUAAAbG4AAGyLAABsqgAAbNwAAG0CAABtPQAAbXgAAG3ZAABuDAAAbmwAAG6JAABupwAAbuE
AAG9CAABvXgAAb34AAG+wAABv1gAAcA8AAHBKAABwhAAAcM0AAHDuAABxFAAAcVwAAHGXAABxuAAAchsAAHI4AAByjgAAcugAAHNqAABzwgAAdCEAAHSFAAB
02AAAdT0AAHWrAAB2IAAAdnAAAHbBAAB3NwAAd7UAAHgrAAB4qQAAeSYAAHl7AAB59QAAekoAAHqlAAB69QAAe1UAAHuiAAB8AAAAfFYAAHzMAAB9NAAAfY0
AAH3WAAB+NAAAfpMAAH70AAB/WgAAf8EAAIAnAACAjgAAgPQAAIGIAACCJAAAgo8AAIMBAACDXQAAg7kAAIQsAACE1QAAhXUAAIXJAACGLQAAhpQAAIb4AAC
HEgAAhy8AAIdQAACHcwAAh5QAAIfgAACIMgAAiIQAAIi1AACJBAAAiRwAAIlMAACJiAAAicMAAInsAACKVAAAiq8AAIsOAACLewAAjEkAAIy9AACNfAAAjhI
AAI6/AACPoAAAj70AAJCaAACRaAAAkcEAAJIaAAAAAsAigABAAAAAAABAA0AAAABAAAAAAACAAcADQABAAAAAAAEABUAFAABAAAAAAAFAA0AKQABAAAAAAAG
ABQANgADAAEECQABABoASgADAAEECQACAA4AZAADAAEECQADAFwAcgADAAEECQAEACoAzgADAAEECQAFABoA+AADAAEECQAGACgBElN1cGVyIEJvdW5jZXJS
ZWd1bGFyU3VwZXIgQm91bmNlciBSZWd1bGFyVmVyc2lvbiAxLjAwMFN1cGVyQm91bmNlci1SZWd1bGFyAFMAdQBwAGUAcgAgAEIAbwB1AG4AYwBlAHIAUgBl
AGcAdQBsAGEAcgBWAGUAcgBzAGkAbwBuACAAMQAuADAAMAAwADsAOwBTAHUAcABlAHIAQgBvAHUAbgBjAGUAcgAtAFIAZQBnAHUAbABhAHIAOwAyADAAMgA2
ADsARgBMADgANAAyAFMAdQBwAGUAcgAgAEIAbwB1AG4AYwBlAHIAIABSAGUAZwB1AGwAYQByAFYAZQByAHMAaQBvAG4AIAAxAC4AMAAwADAAUwB1AHAAZQBy
AEIAbwB1AG4AYwBlAHIALQBSAGUAZwB1AGwAYQByAAIAAAAAAAD/mgAzAAAAAAAAAAAAAAAAAAAAAAAAAAABtwAAAAEBAgADAAQABQAGAAcACAAJAAoACwAM
AA0ADgAPABAAEQASABMAFAAVABYAFwAYABkAGgAbABwAHQAeAB8AIAAhACIAIwAkACUAJgAnACgAKQAqACsALAAtAC4ALwAwADEAMgAzADQANQA2ADcAOAA5
ADoAOwA8AD0APgA/AEAAQQBCAEMARABFAEYARwBIAEkASgBLAEwATQBOAE8AUABRAFIAUwBUAFUAVgBXAFgAWQBaAFsAXABdAF4AXwBgAGEAowCEAIUAvQCW
AOgAhgCOAIsAnQCpAKQAigDaAIMAkwDyAPMAjQEDAIgAwwDeAPEAngCqAPUA9AD2AKIArQDJAMcArgBiAGMAkABkAMsAZQDIAMoAzwDMAM0AzgDpAGYA0wDQ
ANEArwBnAPAAkQDWANQA1QBoAOsA7QCJAGoAaQBrAG0AbABuAKAAbwBxAHAAcgBzAHUAdAB2AHcA6gB4AHoAeQB7AH0AfAC4AKEAfwB+AIAAgQDsAO4AugEE
AQUBBgEHAQgBCQD9AP4BCgELAQwBDQD/AQABDgEPARABAQERARIBEwEUARUBFgEXARgBGQEaARsBHAD4APkBHQEeAR8BIAEhASIBIwEkASUBJgEnASgBKQEq
ASsBLAD6ANcBLQEuAS8BMAExATIBMwE0ATUBNgE3ATgBOQE6ATsA4gDjATwBPQE+AT8BQAFBAUIBQwFEAUUBRgFHAUgAsACxAUkBSgFLAUwBTQFOAU8BUAFR
AVIA+wD8AOQA5QFTAVQBVQFWAVcBWAFZAVoBWwFcAV0BXgFfAWABYQFiAWMBZAFlAWYBZwFoALsBaQFqAWsBbADmAOcBbQFuAW8BcAFxAXIBcwF0AXUA2ADh
AXYBdwF4AXkA2wDcAN0A4ADZAN8BegF7AXwBfQF+AX8BgAGBAYIBgwGEAYUBhgGHAYgBiQGKAYsBjAGNAY4BjwGQAZEBkgGTAZQBlQGWAZcBmAGZAZoBmwGc
AZ0BngGfAaABoQGiAaMBpAGlAaYBpwGoAakBqgGrAawBrQGuAa8BsAGxAbIBswG0AbUBtgG3AbgBuQG6AbsBvAG9Ab4BvwHAALIAswC2ALcAxAC0ALUAxQCC
AMIAhwCrAL4AvwC8AcEBwgD3AcMBxAHFAcYAjAHHAcgA7wCnAckAlACVB3VuaTAwMEQHdW5pMDBCNQdBbWFjcm9uB2FtYWNyb24GQWJyZXZlBmFicmV2ZQdB
b2dvbmVrB2FvZ29uZWsLQ2NpcmN1bWZsZXgLY2NpcmN1bWZsZXgKQ2RvdGFjY2VudApjZG90YWNjZW50BkRjYXJvbgZkY2Fyb24GRGNyb2F0B0VtYWNyb24H
ZW1hY3JvbgZFYnJldmUGZWJyZXZlCkVkb3RhY2NlbnQKZWRvdGFjY2VudAdFb2dvbmVrB2VvZ29uZWsGRWNhcm9uBmVjYXJvbgtHY2lyY3VtZmxleAtnY2ly
Y3VtZmxleApHZG90YWNjZW50Cmdkb3RhY2NlbnQHdW5pMDEyMgd1bmkwMTIzC0hjaXJjdW1mbGV4C2hjaXJjdW1mbGV4BEhiYXIEaGJhcgZJdGlsZGUGaXRp
bGRlB0ltYWNyb24HaW1hY3JvbgZJYnJldmUGaWJyZXZlB0lvZ29uZWsHaW9nb25lawJJSgJpagtKY2lyY3VtZmxleAtqY2lyY3VtZmxleAd1bmkwMTM2B3Vu
aTAxMzcMa2dyZWVubGFuZGljBkxhY3V0ZQZsYWN1dGUHdW5pMDEzQgd1bmkwMTNDBkxjYXJvbgZsY2Fyb24ETGRvdARsZG90Bk5hY3V0ZQZuYWN1dGUHdW5p
MDE0NQd1bmkwMTQ2Bk5jYXJvbgZuY2Fyb24LbmFwb3N0cm9waGUHT21hY3JvbgdvbWFjcm9uBk9icmV2ZQZvYnJldmUNT2h1bmdhcnVtbGF1dA1vaHVuZ2Fy
dW1sYXV0BlJhY3V0ZQZyYWN1dGUHdW5pMDE1Ngd1bmkwMTU3BlJjYXJvbgZyY2Fyb24GU2FjdXRlBnNhY3V0ZQtTY2lyY3VtZmxleAtzY2lyY3VtZmxleAd1
bmkwMTYyB3VuaTAxNjMGVGNhcm9uBnRjYXJvbgRUYmFyBHRiYXIGVXRpbGRlBnV0aWxkZQdVbWFjcm9uB3VtYWNyb24GVWJyZXZlBnVicmV2ZQVVcmluZwV1
cmluZw1VaHVuZ2FydW1sYXV0DXVodW5nYXJ1bWxhdXQHVW9nb25lawd1b2dvbmVrC1djaXJjdW1mbGV4C3djaXJjdW1mbGV4C1ljaXJjdW1mbGV4C3ljaXJj
dW1mbGV4BlphY3V0ZQZ6YWN1dGUKWmRvdGFjY2VudAp6ZG90YWNjZW50B3VuaTAyMTgHdW5pMDIxOQd1bmkwMjFBB3VuaTAyMUIHdW5pMDIzMgd1bmkwMjMz
B3VuaTAyMzcHdW5pMDJCQgd1bmkwMkJDB3VuaTAyQzkHdW5pMDJDQQd1bmkwMkNCB3VuaTAyQ0QHdW5pMDJGNwlncmF2ZWNvbWIJYWN1dGVjb21iB3VuaTAz
MDIJdGlsZGVjb21iB3VuaTAzMDQHdW5pMDMwNQd1bmkwMzA2B3VuaTAzMDcHdW5pMDMwOAd1bmkwMzBBB3VuaTAzMEMHdW5pMDMxMAd1bmkwMzE1DGRvdGJl
bG93Y29tYgd1bmkwMzI0B3VuaTAzMjUHdW5pMDMyNgd1bmkwMzI3B3VuaTAzMzEHdW5pMUUwQwd1bmkxRTBEB3VuaTFFMjQHdW5pMUUyNQd1bmkxRTMyB3Vu
aTFFMzMHdW5pMUUzNgd1bmkxRTM3B3VuaTFFMzgHdW5pMUUzOQd1bmkxRTNBB3VuaTFFM0IHdW5pMUU0MAd1bmkxRTQxB3VuaTFFNDIHdW5pMUU0Mwd1bmkx
RTQ0B3VuaTFFNDUHdW5pMUU0Ngd1bmkxRTQ3B3VuaTFFNDgHdW5pMUU0OQd1bmkxRTU4B3VuaTFFNTkHdW5pMUU1QQd1bmkxRTVCB3VuaTFFNUMHdW5pMUU1
RAd1bmkxRTVFB3VuaTFFNUYHdW5pMUU2Mgd1bmkxRTYzB3VuaTFFNkMHdW5pMUU2RAZXZ3JhdmUGd2dyYXZlBldhY3V0ZQZ3YWN1dGUJV2RpZXJlc2lzCXdk
aWVyZXNpcwd1bmkxRTg4B3VuaTFFODkHdW5pMUU5Mgd1bmkxRTkzCkdlcm1hbmRibHMHdW5pMUVCQwd1bmkxRUJEBllncmF2ZQZ5Z3JhdmUHdW5pMUVGNAd1
bmkxRUY1B3VuaTIwNzAHdW5pMjA3NARsaXJhBnBlc2V0YQRFdXJvB3VuaTIxMTYIb25ldGhpcmQJdHdvdGhpcmRzC2VxdWl2YWxlbmNlAAEAAf//AA8AAQAA
AAwAAAAAAAAAAgARAIAAhQABAIcAjwABAJEAlgABAJkAnQABAKAApQABAKcArwABALEAtgABALkAvQABAL8A8AABAPIBRQABAUgBSwABAVEBUgABAVMBZQAD
AWYBkQABAZMBmAABAbABsQABAbQBtAABAAAAAQAAAAoAMABKAAJERkxUAA5sYXRuABoABAAAAAD//wABAAAABAAAAAD//wABAAEAAmtlcm4ADmtlcm4AFAAA
AAEAAAAAAAEAAAABAAQAAgAIAAMADKA+zVQAAZ/4AAQAAADFAZQB6gQEBG4EtAUCB/QIRgiMCOYEtAksCX4JvAoWCnAMBg1UDaYN7A5eDrAQshEUE0IT2BQe
FGAWnhbwFzoXfBlCGZQZ1hs0G5IbNBvgHCIcXByqHoAfgiAAIEYgkCDmI5gj+iXcJjomkCkyAZQBlAGUAZQBlAGULEQEBAS0BLQEtAS0CIwwWjIAM/YEbgm8
ChYKFgoWChYKFgoWDl4OXg5eDl4TQjXMN04UHhQeFB4UHhQeFB4XOhaeFzoXOhc6Fzo5xDsuPWg/jkOIHCIcXBxcHFwcXBxcHFwgkCCQIJAgkCXcR2Yl3AGU
FB4BlBQeSQxNelIkVO4EBFc4BAQWngQEVzgEblfCBG5cbAS0FzoEtBc6BLQXOgS0FzoEtBc6B/QZQgf0GUIH9BlCB/QZQghGGZRgvmIMY8JljGeOaVhsPm6g
cD505AiMeYoI5hs0ewR8IgS0G5IbkgksgGgJLBs0gZ6FwIpujOSRkpSICbwcIgm8HCIJvBwiHCIKFhxcChYcXJkym/idlgAVADn/owBF/9oASf/eAE0AOwBU
/7oAWf+qAFsAKgBr/2wAev9LAJ7/7ADmAB0A5/9mAPUAUAEB/24BAv/TAQn/jQEk/8gBQwBQAW//6gFx/+kBg//oAIYAJAAnAC0AMwA3/8QAOf/CADr/4QA8
/8UARAAgAEX/3gBI/+kASf/iAEoAGgBO/+QAT//mAFH/6QBU/8sAVf/pAFf/0wBY/94AWf/AAFr/3gBbABwAXP/cAGv/oAB6/5MAgAAnAIEAJwCCACcAgwAn
AIQAJwCFACcAhgAnAJD/ggCd/8UAoAAgAKEAIACiACAAowAgAKQAIAClACAApgAgAKj/6QCp/+kAqv/pAKv/6QCx/+kAuf/eALr/3gC7/94AvP/eAL3/3AC/
/9wAwAAnAMEAIADCACcAwwAgAMQAJwDFACAA0P+CANP/6QDV/+kA1//pANn/6QDb/+kA3QAaAN8AGgDhABoA4wAaAOYAIQDn/2cA8f/oAPQAMwD1ACIA9//k
APj/5AD6/+YA/P/mAP7/5gEA/+YBAf93AQL/ygEE/+kBBv/pAQj/6QEJ/40BE//pARX/6QEX/+kBIP/EASH/0wEi/8QBI//TAST/3gEn/94BKf/eASv/3gEt
/94BL//eATH/3gEy/+EBM//eATT/xQE1/9wBNv/FAT//xAFA/9MBQf/FAUL/3AFDACIBa//kAW3/5gFv/+wBcf/oAXf/6QF5/+kBe//pAX3/6QF//+kBgf/p
AYP/5wGG/8QBh//TAYj/4QGJ/94Biv/hAYv/3gGM/+EBjf/eAY7/4QGP/94BlP/pAZX/xQGW/9wBl//FAZj/3AAaADT/6QA5/9kARf/oAEn/xQBNADkAVP+8
AFn/6QBbACAAa/+pAHr/xQCt/+UArwAhALAAHADRABUA5gArAOf/dQDx/+EA9QBNAQH/ZwEC/8YBCf+NAST/6wEl/+wBQwBNAXH/7AGD/+cAEQA0AC0AOf/o
ADv/ygBJADMATf+uAFQAGABb/88Aa//HAHr/1ADmAB0A5/9iAPX/2AEB/3MBAv+aAQn/mQElADkBQ//FABMANP/rAEn/wQBNACsAVP/AAFsAFwBr/7gAev/P
AK3/3gCvADMA5gArAOf/dQDrABkA8f/aAPUAPwEB/1gBAv/DAQn/nAEl/+kBQwA/ALwAJP9oACUAIgAm/8QAJwAUACr/zAAs/9gALf+kAC8ALwAw/7MAMv+9
ADMAKAA0/9gANwBGADkANAA6ACYAOwAmADwAVAA9ACUARP/HAEUAFwBG/6wAR/+NAEj/xgBJ/9MASv/LAE3/YABOACAAUP/cAFL/twBU/+gAVv+gAFkAMwBa
ACYAXAAaAID/aACB/2gAgv9oAIP/aACE/2gAhf9oAIb/aACH/8QAjP/cAI3/2ACQ/1wAkv+9AJP/vQCU/70Alf+9AJb/vQCY/70AnQBUAJ4AMACf/9sAoP/H
AKH/xwCi/8cAo//HAKT/xwCl/8cApv/HAKf/rACo/8YAqf/GAKr/xgCr/8YArABHAK3/tACuAC4ArwB2ALD/uwCy/7cAs/+3ALT/twC1/7cAtv+3ALj/twC9
ABoAvgAdAL8AGgDA/2gAwf/HAML/aADD/8cAxP9oAMX/xwDG/8QAx/+sAMj/xADJ/6wAyv/EAMv/rADM/8QAzf+sAM4AFADP/40A0P9cANH/uADT/8YA1f/G
ANf/xgDZ/8YA2//GANz/zADd/8sA3v/MAN//ywDg/8wA4f/LAOL/zADj/8sA5gBSAOf/pwDpAFIA6wBnAOz/3gDtADcA7v/YAPD/2ADx/3kA8v/YAPT/pAD1
/40A9wAgAPgAIAD5AC8A+wAvAP0ALwD/AC8BAf8zAQL/YwEJ/70BCv+9AQv/twEM/70BDf+3AQ7/vQEP/7cBEP+9ARH/twEZ/6ABG/+gAR3/oAEf/6ABIABG
ASIARgEkAE4BMgAmATMAJgE0AFQBNQAaATYAVAE3ACUBOQAlATsAJQE+/6ABPwBGAUEAVAFCABoBQ/77AWYAFAFn/40BawAgAWwALwFuADABbwAkAXAALwFy
/7MBc//cAXT/swF1/9wBhf+gAYYARgGIACYBiQAmAYoAJgGLACYBjAAmAY0AJgGOACYBjwAmAZAAJQGS/+IBlP/GAZUAVAGWABoBlwBUAZgAGgAUADQAHQA5
/84AO//iAEX/2wBN/+wAVP/iAFn/yABr/54Aev+UAJ7/7ADmABgA5/9hAQH/dwEC/74BCf+JAST/5AElABYBb//pAXH/5AGD/+YAEQAzABQAOf/eAFT/5QBZ
/98AW//kAGv/sQB6/8MAngAVAK8AOAC+ACEA0f/sAOYAFgDn/2ABAf9nAQL/igEJ/5wBJQAdABYAJQAZADMAHAA0ABwASQAbAFMAGgBr/8gAev/fAIwAFQCP
ABQArwBIAL4AHgDmADIA5/9vAOgAFADqABgA6wApAQH/eQEC/74BCf+tASUANgFuABQBkgAWABEAOf/iADv/5wBN/9EAWf/iAFv/6gBr/7UAev/CAK3/5wCv
ACEA5gAaAOf/YQDx/+YBAf9TAQL/mAEJ/6EBJQAdAUP/5gAUADT/5wA5/3MARf/bAEn/yABNAEQAVP9bAFn/agBbACcAa/85AHr+nwDmABkA5/9jAPUAWQEB
/2oBAv/PAQn/lAEk/2cBJf/RAUMAWQFu/+wADwA5/9AATQAcAFT/6wBZ/84AWwAdAGv/pAB6/6oA5gAiAOf/ZgD1ADEBAf9fAQL/uQEJ/5UBJP/pAUMAMQAW
AEX/6wBN/9QAW//hAGv/xwB6/9UAj//sAKwAFwCt/+EArwA3ALD/6gDR/+cA5gAvAOf/ewDpABkA6wAsAPH/2AD1/+oBAf9nAQL/rwEJ/5gBJQAgAUP/6AAW
ADMAFgA0ADoAO//KAEkAPgBN/6kAVAAkAFv/0ABr/9EAev/dALAAGADRABYA5gApAOf/agDpABQA9f/HAQH/fQEC/5wBCf+jASQAFAElAEQBQ/+9AZIAFQBl
ACT/lAAs/+UALf+mADD/1QA0ABcAO//gAET/zABG/+wAR//RAEr/6QBL/+gATP/pAE3/PQBP/+sAU//nAFQAFwBW/68AVwAlAFv/0QCA/5QAgf+UAIL/lACD
/5QAhP+UAIX/lACG/5QAjP/kAI3/5QCO/+UAj//lAJD/yQCg/8wAof/MAKL/zACj/8wApP/MAKX/zACm/8wAp//sAK3/1QCvACIAsP/UAMD/lADB/8wAwv+U
AMP/zADE/5QAxf/MAMf/7ADJ/+wAy//sAM3/7ADP/9EA0P/JANH/0ADd/+kA3//pAOH/6QDj/+kA5f/jAOYAIwDn/2UA6P/nAOr/5wDrABoA7P/hAO7/5QDv
/+kA8P/lAPH/1gDy/+UA8//pAPT/pgD1/28A+v/rAPz/6wD+/+sBAP/rAQH/FgEC/0wBCf+SARn/rwEb/68BHf+vAR//rwEhACUBIwAlASQAFAElACMBPv+v
AUAAJQFD/0QBZ//RAWn/6AFt/+sBcf/rAXL/1QF0/9UBg//sAYX/rwGHACUAUwAk/+kAJgAfACoAIQA0ACQAN//BADn/2AA7/+YAPP+6AD3/2ABE/+UARf/l
AEkAJgBN/+IAVv/KAFn/4gBb/88AXf/aAGv/vAB6/8kAgP/pAIH/6QCC/+kAg//pAIT/6QCF/+kAhv/pAIcAHwCQ/9oAnf+6AKD/5QCh/+UAov/lAKP/5QCk
/+UApf/lAKb/5QCt/+wAwP/pAMH/5QDC/+kAw//lAMT/6QDF/+UAxgAfAMgAHwDKAB8AzAAfAND/2gDcACEA3gAhAOAAIQDiACEA5gAUAOf/WwDs/+oA8f/o
AQH/WAEC/5QBCf+QARn/ygEb/8oBHf/KAR//ygEg/8EBIv/BASUAKwE0/7oBNv+6ATf/2AE4/9oBOf/YATr/2gE7/9gBPP/aAT7/ygE//8EBQf+6AYX/ygGG
/8EBkP/YAZH/2gGV/7oBl/+6ABQARf/qAE0AGQBr/9cAev/eAIz/5wCO/+sArf/eAK8ALgCw/+AA0f/cAOYAJwDn/2oA6wAoAOz/4gDx/9cA9QAtAQH/EQEC
/5EBCf+UAUMALQARADn/6ABN/+sAVP/eAGv/vwB6/8kArf/fAK8ALwDl/+wA5gAuAOf/ewDpABYA6wAWAPH/2AEB/3QBAv+/AQn/mwGD/+sAHAAlABYAOQAz
ADsAJQBJ/60ATf+OAFkAMwCeABwAn//fAKwARQCt/+wArgAvAK8AdQCw/8gA0f/GAOYAUgDn/6QA6QBPAOsAawDtADMA8f+EAPX/tAEB/x8BAv9lAQn/qwEk
AEcBQ/+TAW4AJAGS/+gAFAA0ABgAO//gAEkAFgBN/7gAW//UAGv/zQB6/+UArf/jAK8AMgDmACwA5/9vAOsAGQDx/+EA9f+7AQH/bgEC/6oBCf+aASQAFgEl
ADUBQ/+0AIAAJP+2ACz/7AAt/8QALwAZADD/5AA2AB0ANwA3ADkAJwA6AB0AOwAcADwATAA9ACgARP/fAEb/3gBH/8sASf/qAEr/5ABN/5kAUP/sAFb/vQBZ
ACUAWgAaAFv/6ACA/7YAgf+2AIL/tgCD/7YAhP+2AIX/tgCG/7YAjf/sAJD/qwCdAEwAngAYAKD/3wCh/98Aov/fAKP/3wCk/98Apf/fAKb/3wCn/94ArABR
AK3/3wCuACcArwBqALD/6ADA/7YAwf/fAML/tgDD/98AxP+2AMX/3wDH/94Ayf/eAMv/3gDN/94Az//LAND/qwDR/+cA3f/kAN//5ADh/+QA4//kAOYASwDn
/6QA6QBHAOoAHQDrAFwA7QAtAO7/7ADw/+wA8f/BAPL/7AD0/8QA9f+/APkAGQD7ABkA/QAZAP8AGQEB/zMBAv9uAQn/rQEYAB0BGf+9ARoAHQEb/70BHAAd
AR3/vQEeAB0BH/+9ASAANwEiADcBJAAzATIAHQEzABoBNABMATYATAE3ACgBOQAoATsAKAE9AB0BPv+9AT8ANwFBAEwBQ/+cAWf/ywFsABkBbgAfAXAAGQFy
/+QBc//sAXT/5AF1/+wBhAAdAYX/vQGGADcBiAAdAYkAGgGKAB0BiwAaAYwAHQGNABoBjgAdAY8AGgGQACgBlQBMAZcATAAYAE3/oQBT/+sAW//dAKwAGgCt
/9sArgAaAK8AWgCw/+QA0f/hAOX/5wDmADoA5/+GAOkAIADrADsA7P/lAO0AGQDx/8cA9f+/AQH/OAEC/3QBCf+ZASQAFwElABcBQ/+vAIsAJAAoACb/1wAq
/94AMv/KADT/4QA2ABYANwAcADj/5QA7ACQAPAAtAEb/uwBH/94ASP/IAEn/zQBKABYATQAwAFL/xABU/+YAV//YAFj/3QBr/9MAev/hAIAAKACBACgAggAo
AIMAKACEACgAhQAoAIYAKACH/9cAkP9dAJL/ygCT/8oAlP/KAJX/ygCW/8oAmP/KAJn/5QCa/+UAm//lAJz/5QCdAC0Ap/+7AKj/yACp/8gAqv/IAKv/yACs
ADAArf/kAK8AUgCy/8QAs//EALT/xAC1/8QAtv/EALj/xAC5/90Auv/dALv/3QC8/90AwAAoAMIAKADEACgAxv/XAMf/uwDI/9cAyf+7AMr/1wDL/7sAzP/X
AM3/uwDP/94A0P9dANP/yADV/8gA1//IANn/yADb/8gA3P/eAN0AFgDe/94A3wAWAOD/3gDhABYA4v/eAOMAFgDmADkA5/+KAOkAJADrAC8A7QAXAPH/0gD1
AEIBAf8nAQL/mQEJ/6cBCv/KAQv/xAEM/8oBDf/EAQ7/ygEP/8QBEP/KARH/xAEYABYBGgAWARwAFgEeABYBIAAcASH/2AEiABwBI//YASQAIwEm/+UBJ//d
ASj/5QEp/90BKv/lASv/3QEs/+UBLf/dAS7/5QEv/90BMP/lATH/3QE0AC0BNgAtAT0AFgE/ABwBQP/YAUEALQFDAEIBZ//eAYQAFgGGABwBh//YAZT/yAGV
AC0BlwAtACUAJQAaADMAGQA0/+sAOQBEADsAOgBFABcASf/VAE3/jwBZADQAjP/kAI8AHACeACgAn//kAKwAbACt/8YArgA2AK8AgACw/9QAvgAZANH/0gDm
AFcA5/+3AOgAFADpAFoA6gA2AOsAYQDtAEsA8f+iAPX/rAEB/zEBAv9oAQn/twEkAFIBQ/91AW4ALwFvABQBkv/sABEASf/MAE0AHwBU/9wAa//OAHr/2QCt
/+EArwAzAOYAMQDn/24A6QAVAOsALADx/9sA9QA0AQH/WwEC/8MBCf+YAUMANAAQADQAHgA5/8YAO//pAEX/6QBJABoAWf/MAGv/pgB6/6kA5gApAOf/ZQD1
ABcBAf9nAQL/rwEJ/5gBJQAkAUMAFwCPACQAIAAmAC8AKQAWACoAMwArABUALQA/AC4AFAAxABYAMgAfADQALAA1AB4AN/9oADn/xQA6/+sAO//iADz/cwBE
AB4ARgAgAEcAIgBJAB0AUgAlAFf/5ABZ/8YAWv/rAFz/6wBr/7IAev+RAIAAIACBACAAggAgAIMAIACEACAAhQAgAIYAIACHAC8AkP/hAJEAFgCSAB8AkwAf
AJQAHwCVAB8AlgAfAJgAHwCd/3MAoAAeAKEAHgCiAB4AowAeAKQAHgClAB4ApgAeAKcAIACwACQAsgAlALMAJQC0ACUAtQAlALYAJQC4ACUAvf/rAL//6wDA
ACAAwQAeAMIAIADDAB4AxAAgAMUAHgDGAC8AxwAgAMgALwDJACAAygAvAMsAIADMAC8AzQAgAM8AIgDQ/+EA0QAiANwAMwDeADMA4AAzAOIAMwDkABUA5gAX
AOf/XwD0AD8A9gAUAQH/hwEC/8oBAwAWAQUAFgEHABYBCf+bAQoAHwELACUBDAAfAQ0AJQEOAB8BDwAlARAAHwERACUBEgAeARQAHgEWAB4BIP9oASH/5AEi
/2gBI//kASUALAEy/+sBM//rATT/cwE1/+sBNv9zAT//aAFA/+QBQf9zAUL/6wFnACIBaAAVAWoAFAF2ABYBeAAWAXoAFgF8AB4BfgAeAYAAHgGCAB4Bhv9o
AYf/5AGI/+sBif/rAYr/6wGL/+sBjP/rAY3/6wGO/+sBj//rAZIAFwGV/3MBlv/rAZf/cwGY/+sAFAA7ABQASf/VAE0AGgBZABYArf/oAK4ALgCvAGEA0f/p
AOYATwDn/40A6QA1AOsAQQDx/98A9QA3AQH/SgEC/8oBCf+fASQAGQElAB4BQwAtABIAJQAcAFMAJABb/+sAa//HAHr/0wCsABgArwBCAL4ALADlABoA5gAv
AOf/dwDpABgA6wApAPUAFQEB/3EBAv+gAQn/oQElACsAEAA5/+QASf/mAE0AFwBbACIAa//RAHr/2ACvACoA5gAtAOf/bwDrACIA8f/pAPUALAEB/4MBAv/a
AQn/mwFDACwAcQAk/70ALf/NAC4AHAAvABUAMP/nADUAKQA3AD4AOAAcADkAIwA7ACYAPABPAD0AHABE/88ASv/oAEsAGABN/5kAVv+xAFkAIgBr/+sAgP+9
AIH/vQCC/70Ag/+9AIT/vQCF/70Ahv+9AJD/5QCZABwAmgAcAJsAHACcABwAnQBPAJ4AFwCg/88Aof/PAKL/zwCj/88ApP/PAKX/zwCm/88ArAA+AK4ALQCv
AHoAwP+9AMH/zwDC/70Aw//PAMT/vQDF/88A0P/lAN3/6ADf/+gA4f/oAOP/6ADlABwA5gBNAOf/pADpADkA6wBSAO0ALADx/9oA9P/NAPX/ugD2ABwA+QAV
APsAFQD9ABUA/wAVAQH/MwEC/3IBCf+rARIAKQEUACkBFgApARn/sQEb/7EBHf+xAR//sQEgAD4BIgA+ASQANgElABcBJgAcASgAHAEqABwBLAAcAS4AHAEw
ABwBNABPATYATwE3ABwBOQAcATsAHAE+/7EBPwA+AUEATwFD/5gBaQAYAWoAHAFsABUBbgAdAXAAFQFy/+cBdP/nAXwAKQF+ACkBgAApAYIAKQGF/7EBhgA+
AZAAHAGVAE8BlwBPABQANAAYAE3/wABb/90Aa//YAHr/6ACsABgArf/lAK8ANwDmADUA5/9+AOsAIgDx/94A9f/SAQH/aAEC/6gBCf+nASQAHgElADUBQ//C
AW4AFAAQADn/owA7/+wARf/jAE0AHQBU/98AWf+jAGv/iAB6/2QA5gAVAOf/YwD1ADIBAf9sAQL/uQEJ/5gBJP/iAUMAMgBXACQAGQAqABUALQAYAC8AHgAz
ABwANQAXADf/0AA5/9kAOv/iADz/6gBNAB8AVP/iAFj/6wBZ/9oAWv/oAGv/pgB6/7EAgAAZAIEAGQCCABkAgwAZAIQAGQCFABkAhgAZAJD/ugCd/+oAngAf
AK8AKwC5/+sAuv/rALv/6wC8/+sAwAAZAMIAGQDEABkA0P+6ANwAFQDeABUA4AAVAOIAFQDmABkA5/9nAPQAGAD1ADUA+QAeAPsAHgD9AB4A/wAeAQH/VgEC
/6kBCf+qARIAFwEUABcBFgAXASD/0AEi/9ABJ//rASn/6wEr/+sBLf/rAS//6wEx/+sBMv/iATP/6AE0/+oBNv/qAT//0AFB/+oBQwA1AWwAHgFuACIBcAAe
AXwAFwF+ABcBgAAXAYIAFwGG/9ABiP/iAYn/6AGK/+IBi//oAYz/4gGN/+gBjv/iAY//6AGV/+oBl//qABcAJQAbADMAHQA0ACUASQAfAFn/7ABr/74Aev/K
AJ4AGgCsAB8ArwA8ALAAFwC+ABYA5gAeAOf/dADoABUA6wAXAQH/ZwEC/60BCf+0ASUAKAFuACQBbwAUAZIAFwATADn/rgA7ACsARf/hAEn/5wBNAEkAVP/h
AFn/swBbADcAa/+gAHr/pwCs/+wA5gAVAOf/XgD1AFwBAf8pAQL/ywEJ/5ABJP+3AUMAXAAQACUAFQAzABoANAAcADn/zABZ/9QAa/+rAHr/tADmAB8A5/9t
APUAIAEB/2ABAv+vAQn/qQElACQBQwAgAZIAGQAOADQAGAA5/8cAWf/LAGv/pAB6/6QA5gAlAOf/YQD1AB4BAf9nAQL/uAEJ/5sBJP/kASUAGwFDAB4AEwA0
ADYAOf/hADv/uwBJADwATf+aAFQAHQBZ/+gAW//DAGv/xAB6/8wAsAAWAOYAIADn/1oA9f+7AQH/fAEC/5kBCf+dASUAQAFD/7IAdQAk/7UAJgAaACgAFAAq
AB8ALf/YADD/5gA0ACUANgAXADgAGwA6ABcAO//oAET/2wBH/+kASQAbAE3/VABUACEAVv+2AFcAKgBb/80AXf/nAID/tQCB/7UAgv+1AIP/tQCE/7UAhf+1
AIb/tQCHABoAiAAUAIkAFACKABQAiwAUAJD/3ACZABsAmgAbAJsAGwCcABsAoP/bAKH/2wCi/9sAo//bAKT/2wCl/9sApv/bAK3/5QCvACwAsP/sAMD/tQDB
/9sAwv+1AMP/2wDE/7UAxf/bAMYAGgDIABoAygAaAMwAGgDP/+kA0P/cANH/6QDSABQA1AAUANYAFADYABQA2gAUANwAHwDeAB8A4AAfAOIAHwDmACwA5/9x
AOsAJADx/+UA9P/YAPX/fQEB/zgBAv9eAQn/nQEYABcBGf+2ARoAFwEb/7YBHAAXAR3/tgEeABcBH/+2ASEAKgEjACoBJAAiASUANAEmABsBKAAbASoAGwEs
ABsBLgAbATAAGwEyABcBOP/nATr/5wE8/+cBPQAXAT7/tgFAACoBQ/9eAWf/6QFuABQBcv/mAXT/5gGEABcBhf+2AYcAKgGIABcBigAXAYwAFwGOABcBkf/n
AZMAFABAACcAHQAoAB8AKQAyACsALwAuAB0AMQAyADUAJQA5/+oASwAiAE3/6wBTABoAVv/YAFv/6gBr/8QAev/ZAIgAHwCJAB8AigAfAIsAHwCQ/74AkQAy
AK8ARwDOAB0A0P++ANIAHwDUAB8A1gAfANgAHwDaAB8A5AAvAOUAGQDmAC8A5/92AOkAFwDrACsA9gAdAQH/agEC/7kBAwAyAQUAMgEHADIBCf+mARIAJQEU
ACUBFgAlARn/2AEb/9gBHf/YAR//2AElAC0BPv/YAWYAHQFoAC8BaQAiAWoAHQF2ADIBeAAyAXoAMgF8ACUBfgAlAYAAJQGCACUBhf/YAZMAHwAfACUAHQAz
ACEAOQA3ADsALABFABUASf/bAE3/UQBUABgAWQBCAHoAIACeABkArAAnAK3/2QCuAEYArwB/ALD/uwDR/7kA5gBoAOf/swDpAFkA6wB4AO0ANgDx/6kA9f+i
AQH/IwEC/1sBCf+rASQATQElAB4BQ/8cAW4AKAARACUAFABJ/+gAWQAiAGv/2gCt/+wArgApAK8ATwDmAEwA5/+UAOkANADrADsA7QAYAPH/4QEB/4gBAv/C
AQn/pwElACAAEgA5/7YAOwAxAEX/4wBJ/+IATQBOAFT/ywBZ/8YAWwA8AGv/qgB6/7MA5gApAOf/cgD1AGQBAf9CAQL/2gEJ/5IBJP/HAUMAZAAVACUAGQA0
ABUAOf/pAE3/7ABTAB8Aa//FAHr/2gCMABYAnwAWAK8ASwC+AB0A5gAsAOf/cQDoABQA6gAXAOsAJQEB/28BAv+sAQn/rAElADABkgAYAKwAJP+1ACUAGgAn
ABcAKAAUACkAFQArABUALf/AAC8AIQAw/+EAMQAVADMAHwA0ABQANgAhADcARAA4ABgAOQAxADoALQA7ACgAPABLAD0AKwBE/+wARv/mAEf/zABN/40AVAAb
AFb/wQBXABgAWQA4AFoAKABcABsAXQAfAHoAFQCA/7UAgf+1AIL/tQCD/7UAhP+1AIX/tQCG/7UAiAAUAIkAFACKABQAiwAUAJD/vQCRABUAmQAYAJoAGACb
ABgAnAAYAJ0ASwCeABoAoP/sAKH/7ACi/+wAo//sAKT/7ACl/+wApv/sAKf/5gCsAEcArf/mAK4APQCvAHwAsP/rAL0AGwC/ABsAwP+1AMH/7ADC/7UAw//s
AMT/tQDF/+wAx//mAMn/5gDL/+YAzf/mAM4AFwDP/8wA0P+9ANH/6ADSABQA1AAUANYAFADYABQA2gAUAOQAFQDmAGEA5/+zAOkAVQDrAG8A7QA5APH/xgD0
/8AA9f+2APkAIQD7ACEA/QAhAP8AIQEB/zkBAv9yAQMAFQEFABUBBwAVAQn/rAEYACEBGf/BARoAIQEb/8EBHAAhAR3/wQEeACEBH//BASAARAEhABgBIgBE
ASMAGAEkAEABJQAbASYAGAEoABgBKgAYASwAGAEuABgBMAAYATIALQEzACgBNABLATUAGwE2AEsBNwArATgAHwE5ACsBOgAfATsAKwE8AB8BPQAhAT7/wQE/
AEQBQAAYAUEASwFCABsBQ/+FAWYAFwFn/8wBaAAVAWwAIQFuACUBcAAhAXL/4QF0/+EBdgAVAXgAFQF6ABUBhAAhAYX/wQGGAEQBhwAYAYgALQGJACgBigAt
AYsAKAGMAC0BjQAoAY4ALQGPACgBkAArAZEAHwGTABQBlQBLAZYAGwGXAEsBmAAbABgAJQAUADMAGAA0ABkAOQAZAE3/0gBZABwAngAYAKwAQgCt/+kArgAn
AK8AZwDmAE0A5/+cAOkANADrAEoA7QAuAPH/1QD1/+EBAf9XAQL/nQEJ/6wBJAAmASUAIwFuAB4AeAAkADwAJv/qACr/6gAtACAAMv/VADYAIAA7ABUARv/f
AEj/2ABJ/8UASgAjAE0AMgBS/84AVP/YAFYAKwBX/+cAWP/mAFsAJgBr/9gAev/YAIAAPACBADwAggA8AIMAPACEADwAhQA8AIYAPACH/+oAkP8zAJL/1QCT
/9UAlP/VAJX/1QCW/9UAmP/VAKf/3wCo/9gAqf/YAKr/2ACr/9gArf/jAK4AFwCvADQAsv/OALP/zgC0/84Atf/OALb/zgC4/84Auf/mALr/5gC7/+YAvP/m
AMAAPADCADwAxAA8AMb/6gDH/98AyP/qAMn/3wDK/+oAy//fAMz/6gDN/98A0P8zANP/2ADV/9gA1//YANn/2ADb/9gA3P/qAN0AIwDe/+oA3wAjAOD/6gDh
ACMA4v/qAOMAIwDmADMA5/92AOkAHQDrACIA8f/dAPQAIAD1AEYBAf8+AQL/xgEJ/5wBCv/VAQv/zgEM/9UBDf/OAQ7/1QEP/84BEP/VARH/zgEYACABGQAr
ARoAIAEbACsBHAAgAR0AKwEeACABHwArASH/5wEj/+cBJ//mASn/5gEr/+YBLf/mAS//5gEx/+YBPQAgAT4AKwFA/+cBQwBGAYQAIAGFACsBh//nAZT/2AAX
ACUAFgAzABoANAAcAEkAHABN/8MAW//kAGv/zgB6/90AngAaAK3/6gCvADwA5gAqAOf/cQDrACUA8f/nAPX/0gEB/38BAv+3AQn/rgEkABwBJQAxAUP/0gFu
ABkAFQBJ/9wATQAxAFT/2gBbACUAa//LAHr/1gCt/+wArgAYAK8ANgCwACwA0QAlAOYANQDn/3wA6QAgAOsAKgDx/+cA9QBFAQH/fAEC/9cBCf+eAUMARQCo
ACT/dwAm/+EAKv/pACz/2QAt/54ALwAaADD/wQAy/9wANwAlADkAFAA6ABUAPAAtAD0AFgBE/8sARv/AAEf/pwBI/+IASf/nAEr/6ABL/+kATf9LAFD/3wBS
/9UAU//nAFb/qABXABUAWQAXAFv/3gBr/+wAgP93AIH/dwCC/3cAg/93AIT/dwCF/3cAhv93AIf/4QCM/9wAjf/ZAJD/hQCS/9wAk//cAJT/3ACV/9wAlv/c
AJj/3ACdAC0An//iAKD/ywCh/8sAov/LAKP/ywCk/8sApf/LAKb/ywCn/8AAqP/iAKn/4gCq/+IAq//iAKwAFQCt/8UArwBdALD/wwCy/9UAs//VALT/1QC1
/9UAtv/VALj/1QDA/3cAwf/LAML/dwDD/8sAxP93AMX/ywDG/+EAx//AAMj/4QDJ/8AAyv/hAMv/wADM/+EAzf/AAM//pwDQ/4UA0f+/ANP/4gDV/+IA1//i
ANn/4gDb/+IA3P/pAN3/6ADe/+kA3//oAOD/6QDh/+gA4v/pAOP/6ADl/+gA5gA1AOf/ggDpACMA6wA8AOz/2gDu/9kA8P/ZAPH/rADy/9kA9P+eAPX/dAD5
ABoA+wAaAP0AGgD/ABoBAf8ZAQL/UQEJ/6QBCv/cAQv/1QEM/9wBDf/VAQ7/3AEP/9UBEP/cARH/1QEZ/6gBG/+oAR3/qAEf/6gBIAAlASEAFQEiACUBIwAV
ASQAKgEyABUBNAAtATYALQE3ABYBOQAWATsAFgE+/6gBPwAlAUAAFQFBAC0BQ/8eAWf/pwFp/+kBbAAaAW4AHQFwABoBcv/BAXP/3wF0/8EBdf/fAYX/qAGG
ACUBhwAVAYgAFQGKABUBjAAVAY4AFQGQABYBkv/sAZT/4gGVAC0BlwAtAMQAJP9IACb/1wAq/98AK//sACz/0AAt/swALv/hADD/swAy/9UANf/oADcAFABE
/8oARf/pAEb/sABH/4IASP/cAEn/wQBK/9IAS//VAEz/2gBN/yoATv/mAE//4ABQ/9YAUf/jAFL/yQBT/9YAVf/jAFb/ngBY/+UAW//RAGv/4gCA/0gAgf9I
AIL/SACD/0gAhP9IAIX/SACG/0gAh//XAIz/1QCN/9AAjv/TAI//1ACQ/3oAkv/VAJP/1QCU/9UAlf/VAJb/1QCY/9UAn//ZAKD/ygCh/8oAov/KAKP/ygCk
/8oApf/KAKb/ygCn/7AAqP/cAKn/3ACq/9wAq//cAKz/7ACt/7UArwBHALD/qACx/+MAsv/JALP/yQC0/8kAtf/JALb/yQC4/8kAuf/lALr/5QC7/+UAvP/l
AL7/6ADA/0gAwf/KAML/SADD/8oAxP9IAMX/ygDG/9cAx/+wAMj/1wDJ/7AAyv/XAMv/sADM/9cAzf+wAM//ggDQ/3oA0f+lANP/3ADV/9wA1//cANn/3ADb
/9wA3P/fAN3/0gDe/98A3//SAOD/3wDh/9IA4v/fAOP/0gDk/+wA5f/NAOYAMgDn/3EA6P/UAOkAGADq/9oA6wA2AOz/xwDu/9AA7//aAPD/0ADx/6UA8v/Q
APP/2gD0/swA9f9oAPb/4QD3/+YA+P/mAPr/4AD8/+AA/v/gAQD/4AEB/vIBAv8zAQT/4wEG/+MBCP/jAQn/gQEK/9UBC//JAQz/1QEN/8kBDv/VAQ//yQEQ
/9UBEf/JARL/6AET/+MBFP/oARX/4wEW/+gBF//jARn/ngEb/54BHf+eAR//ngEgABQBIgAUASf/5QEp/+UBK//lAS3/5QEv/+UBMf/lAT7/ngE/ABQBQ/8W
AWf/ggFo/+wBaf/VAWr/4QFr/+YBbf/gAW//4AFx/98Bcv+zAXP/1gF0/7MBdf/WAXf/4wF5/+MBe//jAXz/6AF9/+MBfv/oAX//4wGA/+gBgf/jAYL/6AGD
/+ABhf+eAYYAFAGS/+IBlP/cAQUAJABtACUAQQAmACcAJwA/ACgAPgApAEQAKgAmACsAQwAsACoALQBcAC4APAAvAD8AMABGADEARAAzAEQANAAlADUARAA2
AE4ANwA9ADgALAA5ADcAOgAkADsASgA8AEMAPQBHAEQARABFACwARgAdAEcAOQBKAFEASwAyAEwANQBNAGcATgAzAE8ALQBQACcAUQAtAFMALQBVAC0AVgBc
AFcAFgBYACIAWQBBAFoAIwBbAFMAXAA4AF0AQQCAAG0AgQBtAIIAbQCDAG0AhABtAIUAbQCGAG0AhwAnAIgAPgCJAD4AigA+AIsAPgCMACoAjQAqAI4ALgCP
ADAAkP9rAJEARACZACwAmgAsAJsALACcACwAnQBDAJ4APQCfAC0AoABEAKEARACiAEQAowBEAKQARAClAEQApgBEAKcAHQCsAEcArQAYAK4ARwCvAGwAsABB
ALEALQC5ACIAugAiALsAIgC8ACIAvQA4AL4AOAC/ADgAwABtAMEARADCAG0AwwBEAMQAbQDFAEQAxgAnAMcAHQDIACcAyQAdAMoAJwDLAB0AzAAnAM0AHQDO
AD8AzwA5AND/awDRADoA0gA+ANQAPgDWAD4A2AA+ANoAPgDcACYA3QBRAN4AJgDfAFEA4AAmAOEAUQDiACYA4wBRAOQAQwDlAC0A5gBmAOf/sQDoADAA6QBK
AOoANADrAFQA7AAnAO0APQDuACoA7wA1APAAKgDxABUA8gAqAPMANQD0AFwA9QB6APYAPAD3ADMA+AAzAPkAPwD6AC0A+wA/APwALQD9AD8A/gAtAP8APwEA
AC0BAf+PAQMARAEEAC0BBQBEAQYALQEHAEQBCAAtAQn/1gESAEQBEwAtARQARAEVAC0BFgBEARcALQEYAE4BGQBcARoATgEbAFwBHABOAR0AXAEeAE4BHwBc
ASAAPQEhABYBIgA9ASMAFgEkADkBJQAjASYALAEnACIBKAAsASkAIgEqACwBKwAiASwALAEtACIBLgAsAS8AIgEwACwBMQAiATIAJAEzACMBNABDATUAOAE2
AEMBNwBHATgAQQE5AEcBOgBBATsARwE8AEEBPQBOAT4AXAE/AD0BQAAWAUEAQwFCADgBQwB6AWYAPwFnADkBaABDAWkAMgFqADwBawAzAWwAPwFtAC0BbgBD
AW8AMQFwAD8BcQAtAXIARgFzACcBdABGAXUAJwF2AEQBdwAtAXgARAF5AC0BegBEAXsALQF8AEQBfQAtAX4ARAF/AC0BgABEAYEALQGCAEQBgwArAYQATgGF
AFwBhgA9AYcAFgGIACQBiQAjAYoAJAGLACMBjAAkAY0AIwGOACQBjwAjAZAARwGRAEEBkgA4AZMAPgGVAEMBlgA4AZcAQwGYADgAaQAlABsAJgAYACcAIgAo
ACoAKQAyACoAGQArAC8ALgAmADEAMgAzAB8ANAAdADUALAA2ABUAOAAWAEkAGwBLABUAUwAaAFb/4wBr/9MAev/jAIcAGACIACoAiQAqAIoAKgCLACoAjABp
AI4AGgCPAF8AkP/MAJEAMgCZABYAmgAWAJsAFgCcABYAngBDAK8ATgC+ABoAxgAYAMgAGADKABgAzAAYAM4AIgDQ/8wA0gAqANQAKgDWACoA2AAqANoAKgDc
ABkA3gAZAOAAGQDiABkA5AAvAOUAawDmADgA5/94AOgAXgDpABgA6gBrAOsAKgDsAFEA9gAmAQH/egEC/74BAwAyAQUAMgEHADIBEgAsARQALAEWACwBGAAV
ARn/4wEaABUBG//jARwAFQEd/+MBHgAVAR//4wEkABQBJQA2ASYAFgEoABYBKgAWASwAFgEuABYBMAAWAT0AFQE+/+MBZgAiAWgALwFpABUBagAmAW4AhQFv
AGUBdgAyAXgAMgF6ADIBfAAsAX4ALAGAACwBggAsAYQAFQGF/+MBkgAXAZMAKgB9ACYAGQAnAB0AKAAoACkALAAqABoAKwAiAC4AJgAxACwAMwAoADQAIAA1
ADAANgAXADgAFwA8ACAASQAkAFEAFwBVABcAVv/jAHr/4QCHABkAiAAoAIkAKACKACgAiwAoAIwAGgCOAFAAjwB+AJD/zQCRACwAmQAXAJoAFwCbABcAnAAX
AJ0AIACeACwAnwAVAKwAVACvAEkAsQAXAL4AHQDGABkAyAAZAMoAGQDMABkAzgAdAND/zQDSACgA1AAoANYAKADYACgA2gAoANwAGgDeABoA4AAaAOIAGgDk
ACIA5QA4AOYAOwDn/3sA6ABXAOkAHQDqAHcA6wAwAOwAFAD2ACYBAf93AQL/wQEDACwBBAAXAQUALAEGABcBBwAsAQgAFwESADABEwAXARQAMAEVABcBFgAw
ARcAFwEYABcBGf/jARoAFwEb/+MBHAAXAR3/4wEeABcBH//jASQAGgElADUBJgAXASgAFwEqABcBLAAXAS4AFwEwABcBNAAgATYAIAE9ABcBPv/jAUEAIAFm
AB0BaAAiAWoAJgFuAEkBbwB2AXYALAF3ABcBeAAsAXkAFwF6ACwBewAXAXwAMAF9ABcBfgAwAX8AFwGAADABgQAXAYIAMAGDABYBhAAXAYX/4wGSABgBkwAo
AZUAIAGXACAAdQAmABgAJwAZACgAKQApACMAKgAZACsAGgAuACkALwAZADEAIwAzACMANAAiADUANQA2ABgAOAAXADwAKABJACIAVv/jAHr/4gCHABgAiAAp
AIkAKQCKACkAiwApAIwAXwCOAHwAjwCLAJD/zACRACMAmQAXAJoAFwCbABcAnAAXAJ0AKACeAHIAnwAVAKwAXgCuABQArwBLAL4ATgDGABgAyAAYAMoAGADM
ABgAzgAZAND/zADSACkA1AApANYAKQDYACkA2gApANwAGQDeABkA4AAZAOIAGQDkABoA5QBUAOYAPwDn/38A6ABgAOkAIADqAHcA6wAwAOwAfgD2ACkA+QAZ
APsAGQD9ABkA/wAZAQH/dQEC/74BAwAjAQUAIwEHACMBEgA1ARQANQEWADUBGAAYARn/4wEaABgBG//jARwAGAEd/+MBHgAYAR//4wEkABsBJQAyASYAFwEo
ABcBKgAXASwAFwEuABcBMAAXATQAKAE2ACgBPQAYAT7/4wFBACgBZgAZAWgAGgFqACkBbAAZAW4AcQFvAIwBcAAZAXYAIwF4ACMBegAjAXwANQF+ADUBgAA1
AYIANQGEABgBhf/jAZIAGQGTACkBlQAoAZcAKABgACT/mQAqABYALP/qAC3/qwAw/9sANAAdADgAFAA6ABYAO//pAET/0wBH/9gATf9FAFQAHgBW/7cAVwAr
AFv/2wCA/5kAgf+ZAIL/mQCD/5kAhP+ZAIX/mQCG/5kAjP/pAI3/6gCO/+sAj//rAJD/zwCZABQAmgAUAJsAFACcABQAoP/TAKH/0wCi/9MAo//TAKT/0wCl
/9MApv/TAK3/3QCvAC0AsP/bAMD/mQDB/9MAwv+ZAMP/0wDE/5kAxf/TAM//2ADQ/88A0f/XANwAFgDeABYA4AAWAOIAFgDl/+kA5gAsAOf/ZwDrACQA7P/n
AO7/6gDw/+oA8f/dAPL/6gD0/6sA9f94AQH/HQEC/1IBCf+ZARn/twEb/7cBHf+3AR//twEhACsBIwArASQAHAElACgBJgAUASgAFAEqABQBLAAUAS4AFAEw
ABQBMgAWAT7/twFAACsBQ/9JAWf/2AFy/9sBdP/bAYX/twGHACsBiAAWAYoAFgGMABYBjgAWAJ0AJABGACYAHAApABwAKgAdACsAGQAtAE0ALgAdADAAIgAx
ABwANAAUADUAIQA2ACAAN/90ADn/oAA6/9kAPP9ZAD0AFgBEADAARf/lAEYAFABHACMASf/fAEoALQBNADEAVP/CAFYAKgBX/8MAWf+YAFr/4ABbADEAXP/g
AF0AGABr/3kAev8QAIAARgCBAEYAggBGAIMARgCEAEYAhQBGAIYARgCHABwAkP+YAJEAHACd/1kAoAAwAKEAMACiADAAowAwAKQAMAClADAApgAwAKcAFACw
ACcAvf/gAL//4ADAAEYAwQAwAMIARgDDADAAxABGAMUAMADGABwAxwAUAMgAHADJABQAygAcAMsAFADMABwAzQAUAM8AIwDQ/5gA0QAjANwAHQDdAC0A3gAd
AN8ALQDgAB0A4QAtAOIAHQDjAC0A5AAZAOYAIwDn/20A9ABNAPUARAD2AB0BAf+MAQL/6wEDABwBBQAcAQcAHAEJ/5gBEgAhARQAIQEWACEBGAAgARkAKgEa
ACABGwAqARwAIAEdACoBHgAgAR8AKgEg/3QBIf/DASL/dAEj/8MBJP/QATL/2QEz/+ABNP9ZATX/4AE2/1kBNwAWATgAGAE5ABYBOgAYATsAFgE8ABgBPQAg
AT4AKgE//3QBQP/DAUH/WQFC/+ABQwBEAWcAIwFoABkBagAdAXIAIgF0ACIBdgAcAXgAHAF6ABwBfAAhAX4AIQGAACEBggAhAYQAIAGFACoBhv90AYf/wwGI
/9kBif/gAYr/2QGL/+ABjP/ZAY3/4AGO/9kBj//gAZAAFgGRABgBlf9ZAZb/4AGX/1kBmP/gAFoAJAAcAC0AGwA1ABoAN//QADn/xgA6/94APP+oAD3/6wBN
ACIAVP/jAFf/5wBY/+UAWf/IAFr/5QBc/+sAa/+WAHr/mwCAABwAgQAcAIIAHACDABwAhAAcAIUAHACGABwAkP+8AJ3/qAC5/+UAuv/lALv/5QC8/+UAvf/r
AL//6wDAABwAwgAcAMQAHADQ/7wA5gAkAOf/awD0ABsA9QA4AQH/WQEC/6wBCf+bARIAGgEUABoBFgAaASD/0AEh/+cBIv/QASP/5wEk/+IBJ//lASn/5QEr
/+UBLf/lAS//5QEx/+UBMv/eATP/5QE0/6gBNf/rATb/qAE3/+sBOf/rATv/6wE//9ABQP/nAUH/qAFC/+sBQwA4AXwAGgF+ABoBgAAaAYIAGgGG/9ABh//n
AYj/3gGJ/+UBiv/eAYv/5QGM/94Bjf/lAY7/3gGP/+UBkP/rAZIAFgGV/6gBlv/rAZf/qAGY/+sAjgAkABkAJQAkACcAFwApABgAKwAXAC0AFwAvAC8AMQAY
ADMAGAA1AB8ANwAwADkANQA6ABwAOwAoADwAWAA9ABYARQAhAEoAGwBMACkATQAkAE4AHABPABQAVP/sAFf/7ABY/+oAWgA8AGv/7AB6/9EAgAAZAIEAGQCC
ABkAgwAZAIQAGQCFABkAhgAZAI4AIQCPAD8AkP/AAJEAGACdAFgAngA0AJ8AGACsAE4ArgAfAK8AVwC5/+oAuv/qALv/6gC8/+oAvgAfAMAAGQDCABkAxAAZ
AM4AFwDQ/8AA3QAbAN8AGwDhABsA4wAbAOQAFwDmAGMA5/+/AOgAIwDpAHQA6gBDAOsAaADtAG4A7wApAPMAKQD0ABcA9QA8APcAHAD4ABwA+QAvAPoAFAD7
AC8A/AAUAP0ALwD+ABQA/wAvAQAAFAEB/1cBAv+oAQMAGAEFABgBBwAYAQn/ygESAB8BFAAfARYAHwEgADABIf/sASIAMAEj/+wBJAAzASf/6gEp/+oBK//q
AS3/6gEv/+oBMf/qATIAHAEzADwBNABYATYAWAE3ABYBOQAWATsAFgE/ADABQP/sAUEAWAFDADUBZgAXAWgAFwFrABwBbAAvAW0AFAFuAD0BbwAqAXAALwFx
ABgBdgAYAXgAGAF6ABgBfAAfAX4AHwGAAB8BggAfAYYAMAGH/+wBiAAcAYkAPAGKABwBiwA8AYwAHAGNADwBjgAcAY8APAGQABYBkgAhAZUAWAGXAFgAiQAk
ABwAJQAVACYAFgAnABkAKAAYACkAHAAqABoAKwAbAC0AGwAuABYALwAdADEAHAAzABoANAAeADUAIAA2ACEANwAcADoALQA7AB8APAAgAD0AHABNACIAWQAc
AFoAJgBbABYAXAAUAHr/6wCAABwAgQAcAIIAHACDABwAhAAcAIUAHACGABwAhwAWAIgAGACJABgAigAYAIsAGACQ/7wAkQAcAJ0AIACsAB0ArgBnAK8AVAC9
ABQAvwAUAMAAHADCABwAxAAcAMYAFgDIABYAygAWAMwAFgDOABkA0P+8ANIAGADUABgA1gAYANgAGADaABgA3AAaAN4AGgDgABoA4gAaAOQAGwDmAH0A5/+1
AOkAbgDrAH0A7QAjAPQAGwD1ADUA9gAWAPkAHQD7AB0A/QAdAP8AHQEB/1sBAv+vAQMAHAEFABwBBwAcAQn/qAESACABFAAgARYAIAEYACEBGgAhARwAIQEe
ACEBIAAcASIAHAEkAB8BJQAfATIALQEzACYBNAAgATUAFAE2ACABNwAcATkAHAE7ABwBPQAhAT8AHAFBACABQgAUAUMAOAFmABkBaAAbAWoAFgFsAB0BbgAj
AXAAHQF2ABwBeAAcAXoAHAF8ACABfgAgAYAAIAGCACABhAAhAYYAHAGIAC0BiQAmAYoALQGLACYBjAAtAY0AJgGOAC0BjwAmAZAAHAGTABgBlQAgAZYAFAGX
ACABmAAUAP4AJAAbACUATgAmAB8AJwBFACgAQgApAEYAKgAjACsARQAsABgALQAaAC4ALgAvAGoAMQBGADIAFAAzAF0ANAAiADUANwA2AEAANwBiADgAMwA5
AFAAOgBVADsARQA8AGwAPQA+AEQAGgBFAGAASgAcAEsAJwBMAF4ATQAhAE4ATgBPADsAUAAfAFEAMwBTAC4AVAAUAFUAMwBXACEAWAAsAFkAWABaAFkAWwAo
AFwATQBdADoAegAuAIAAGwCBABsAggAbAIMAGwCEABsAhQAbAIYAGwCHAB8AiABCAIkAQgCKAEIAiwBCAIwAHQCNABgAjgAhAI8AIwCQ/7kAkQBGAJIAFACT
ABQAlAAUAJUAFACWABQAmAAUAJkAMwCaADMAmwAzAJwAMwCdAGwAngBbAJ8AHACgABoAoQAaAKIAGgCjABoApAAaAKUAGgCmABoArABWAK4AVwCvAJ8AsAAd
ALEAMwC5ACwAugAsALsALAC8ACwAvQBNAL4ASgC/AE0AwAAbAMEAGgDCABsAwwAaAMQAGwDFABoAxgAfAMgAHwDKAB8AzAAfAM4ARQDQ/7kA0QAaANIAQgDU
AEIA1gBCANgAQgDaAEIA3AAjAN0AHADeACMA3wAcAOAAIwDhABwA4gAjAOMAHADkAEUA5QAjAOYAfgDn/9YA6AAkAOkAdADqACYA6wCNAOwAGADtAGIA7gAY
AO8AXgDwABgA8gAYAPMAXgD0ABoA9QAuAPYALgD3AE4A+ABOAPkAagD6ADsA+wBqAPwAOwD9AGoA/gA7AP8AagEAADsBAf9nAQL/sAEDAEYBBAAzAQUARgEG
ADMBBwBGAQgAMwEJ/+ABCgAUAQwAFAEOABQBEAAUARIANwETADMBFAA3ARUAMwEWADcBFwAzARgAQAEaAEABHABAAR4AQAEgAGIBIQAhASIAYgEjACEBJABt
ASUAIQEmADMBJwAsASgAMwEpACwBKgAzASsALAEsADMBLQAsAS4AMwEvACwBMAAzATEALAEyAFUBMwBZATQAbAE1AE0BNgBsATcAPgE4ADoBOQA+AToAOgE7
AD4BPAA6AT0AQAE/AGIBQAAhAUEAbAFCAE0BQwA3AWYARQFoAEUBaQAnAWoALgFrAE4BbABqAW0AOwFuAHABbwBAAXAAagFxAD4BcwAfAXUAHwF2AEYBdwAz
AXgARgF5ADMBegBGAXsAMwF8ADcBfQAzAX4ANwF/ADMBgAA3AYEAMwGCADcBgwA0AYQAQAGGAGIBhwAhAYgAVQGJAFkBigBVAYsAWQGMAFUBjQBZAY4AVQGP
AFkBkAA+AZEAOgGSACUBkwBCAZUAbAGWAE0BlwBsAZgATQD3ACT/2AAlAD0AJv/pACcALwAoACcAKQAmACsAKAAt/9YALwAsADD/0gAxACYAMv/aADMANgA0
/+wANQAVADYAHAA3AE4AOQA8ADoAMwA7AC8APABKAD0AKABE/+MARQAcAEb/zQBH/8UASP/VAEr/3QBMAEAATf+8AE4AJwBPACwAUQAfAFL/1QBU/+sAVQAf
AFb/xgBX/+EAWQBDAFoAMgBcAB0AXQAUAGv/4gCA/9gAgf/YAIL/2ACD/9gAhP/YAIX/2ACG/9gAh//pAIgAJwCJACcAigAnAIsAJwCQ/4QAkQAmAJL/2gCT
/9oAlP/aAJX/2gCW/9oAmP/aAJ0ASgCeACcAoP/jAKH/4wCi/+MAo//jAKT/4wCl/+MApv/jAKf/zQCo/9UAqf/VAKr/1QCr/9UArAA2AK3/3wCuAC0ArwCN
ALD/4QCxAB8Asv/VALP/1QC0/9UAtf/VALb/1QC4/9UAvQAdAL4APQC/AB0AwP/YAMH/4wDC/9gAw//jAMT/2ADF/+MAxv/pAMf/zQDI/+kAyf/NAMr/6QDL
/80AzP/pAM3/zQDOAC8Az//FAND/hADR/90A0gAnANP/1QDUACcA1f/VANYAJwDX/9UA2AAnANn/1QDaACcA2//VAN3/3QDf/90A4f/dAOP/3QDkACgA5gBd
AOf/vwDpAFoA6gAdAOsAbQDtAEsA7wBAAPH/yADzAEAA9P/WAPX/4AD3ACcA+AAnAPkALAD6ACwA+wAsAPwALAD9ACwA/gAsAP8ALAEAACwBAf9IAQL/fAED
ACYBBAAfAQUAJgEGAB8BBwAmAQgAHwEJ/9QBCv/aAQv/1QEM/9oBDf/VAQ7/2gEP/9UBEP/aARH/1QESABUBEwAfARQAFQEVAB8BFgAVARcAHwEYABwBGf/G
ARoAHAEb/8YBHAAcAR3/xgEeABwBH//GASAATgEh/+EBIgBOASP/4QEkAGUBJf/rATIAMwEzADIBNABKATUAHQE2AEoBNwAoATgAFAE5ACgBOgAUATsAKAE8
ABQBPQAcAT7/xgE/AE4BQP/hAUEASgFCAB0BQ//bAWYALwFn/8UBaAAoAWsAJwFsACwBbQAsAW4AMAFvADIBcAAsAXEALAFy/9IBdP/SAXYAJgF3AB8BeAAm
AXkAHwF6ACYBewAfAXwAFQF9AB8BfgAVAX8AHwGAABUBgQAfAYIAFQGDABwBhAAcAYX/xgGGAE4Bh//hAYgAMwGJADIBigAzAYsAMgGMADMBjQAyAY4AMwGP
ADIBkAAoAZEAFAGTACcBlP/VAZUASgGWAB0BlwBKAZgAHQBpACT/tQAmABkAKgAgAC3/2QAw/+YANAAkADYAGAA4ABkAOgAVADv/6gBE/9sAR//oAEkAGQBN
/1MAVAAgAFb/tABXACkAW//LAF3/6ACA/7UAgf+1AIL/tQCD/7UAhP+1AIX/tQCG/7UAhwAZAJD/2gCZABkAmgAZAJsAGQCcABkAoP/bAKH/2wCi/9sAo//b
AKT/2wCl/9sApv/bAK3/5QCvACoAsP/rAMD/tQDB/9sAwv+1AMP/2wDE/7UAxf/bAMYAGQDIABkAygAZAMwAGQDP/+gA0P/aANH/6ADcACAA3gAgAOAAIADi
ACAA5gAqAOf/cQDrACIA8f/kAPT/2QD1/30BAf83AQL/XgEJ/5wBGAAYARn/tAEaABgBG/+0ARwAGAEd/7QBHgAYAR//tAEhACkBIwApASQAIwElADEBJgAZ
ASgAGQEqABkBLAAZAS4AGQEwABkBMgAVATj/6AE6/+gBPP/oAT0AGAE+/7QBQAApAUP/XAFn/+gBcv/mAXT/5gGEABgBhf+0AYcAKQGIABUBigAVAYwAFQGO
ABUBkf/oARsAJf+8ACb/wwAn/8IAKP/BACn/0QAq/8UAK//PACz/vQAu/88AL/+sADD/0gAx/9EAMv+tADP/wwA0/7wANf/ZADb/2gA3/zwAOP+mADn/YgA6
/4YAO//NADz/JAA9/8UARP/bAEX/nQBG/7kAR//RAEj/ogBJ/58ASv/nAEv/xABM/7EATv+oAE//rQBQ/7MAUf+rAFL/sQBT/7oAVP92AFX/qwBW/+IAV/+J
AFj/lgBZ/2kAWv+NAFv/5wBc/78AXf/LAGv/KAB6/wcAh//DAIj/wQCJ/8EAiv/BAIv/wQCM/7wAjf+9AI7/vACP/70AkP9eAJH/0QCS/60Ak/+tAJT/rQCV
/60Alv+tAJj/rQCZ/6YAmv+mAJv/pgCc/6YAnf8kAJ7/sgCf/8QAoP/bAKH/2wCi/9sAo//bAKT/2wCl/9sApv/bAKf/uQCo/6IAqf+iAKr/ogCr/6IArP+w
AK3/sgCu/7cAr/+5ALD/0wCx/6sAsv+xALP/sQC0/7EAtf+xALb/sQC4/7EAuf+WALr/lgC7/5YAvP+WAL3/vwC+/7sAv/+/AMH/2wDD/9sAxf/bAMb/wwDH
/7kAyP/DAMn/uQDK/8MAy/+5AMz/wwDN/7kAzv/CAM//0QDQ/14A0f/RANL/wQDT/6IA1P/BANX/ogDW/8EA1/+iANj/wQDZ/6IA2v/BANv/ogDc/8UA3f/n
AN7/xQDf/+cA4P/FAOH/5wDi/8UA4//nAOT/zwDl/7wA5v/hAOf/JwDo/74A6f+8AOr/vgDr/7kA7P+2AO3/tADu/70A7/+xAPD/vQDx/7IA8v+9APP/sQD2
/88A9/+oAPj/qAD5/6wA+v+tAPv/rAD8/60A/f+sAP7/rQD//6wBAP+tAQH/KwEC/48BA//RAQT/qwEF/9EBBv+rAQf/0QEI/6sBCf9NAQr/rQEL/7EBDP+t
AQ3/sQEO/60BD/+xARD/rQER/7EBEv/ZARP/qwEU/9kBFf+rARb/2QEX/6sBGP/aARn/4gEa/9oBG//iARz/2gEd/+IBHv/aAR//4gEg/zwBIf+JASL/PAEj
/4kBJP+WASX/rQEm/6YBJ/+WASj/pgEp/5YBKv+mASv/lgEs/6YBLf+WAS7/pgEv/5YBMP+mATH/lgEy/4YBM/+NATT/JAE1/78BNv8kATf/xQE4/8sBOf/F
ATr/ywE7/8UBPP/LAT3/2gE+/+IBP/88AUD/iQFB/yQBQv+/AWb/wgFn/9EBaP/PAWn/xAFq/88Ba/+oAWz/rAFt/60Bbv+0AW//xgFw/6wBcQBKAXL/0gFz
/7MBdP/SAXX/swF2/9EBd/+rAXj/0QF5/6sBev/RAXv/qwF8/9kBff+rAX7/2QF//6sBgP/ZAYH/qwGC/9kBgwA0AYT/2gGF/+IBhv88AYf/iQGI/4YBif+N
AYr/hgGL/40BjP+GAY3/jQGO/4YBj/+NAZD/xQGR/8sBkv/MAZP/wQGU/6IBlf8kAZb/vwGX/yQBmP+/ASoAJP+tACX/pgAm/7sAJ/+pACj/rQAp/7kAKv+9
ACv/tgAs/6QALf+7AC7/tAAv/5gAMP+kADH/uQAy/6wAM/+pADT/uwA1/7oANv+aADf/WwA4/6UAOf9jADr/ggA7/5QAPP8zAD3/fwBE/5cARf+KAEb/qABH
/6oASP+hAEn/twBK/5cAS/+pAEz/mgBN/5kATv+SAE//lgBQ/58AUf+WAFL/rQBT/6IAVP+aAFX/lgBW/4sAV/+HAFj/jgBZ/2gAWv9/AFv/mwBc/40AXf+B
AGv/QwB6/0YAgP+tAIH/rQCC/60Ag/+tAIT/rQCF/60Ahv+tAIf/uwCI/60Aif+tAIr/rQCL/60AjP+jAI3/pACO/6QAj/+jAJD/cgCR/7kAkv+sAJP/rACU
/6wAlf+sAJb/rACY/6wAmf+lAJr/pQCb/6UAnP+lAJ3/MwCe/5gAn/+lAKD/lwCh/5cAov+XAKP/lwCk/5cApf+XAKb/lwCn/6gAqP+hAKn/oQCq/6EAq/+h
AKz/lwCt/5wArv+eAK//pgCw/6sAsf+WALL/rQCz/60AtP+tALX/rQC2/60AuP+tALn/jgC6/44Au/+OALz/jgC9/40Avv+iAL//jQDA/60Awf+XAML/rQDD
/5cAxP+tAMX/lwDG/7sAx/+oAMj/uwDJ/6gAyv+7AMv/qADM/7sAzf+oAM7/qQDP/6oA0P9yANH/qgDS/60A0/+hANT/rQDV/6EA1v+tANf/oQDY/60A2f+h
ANr/rQDb/6EA3P+9AN3/lwDe/70A3/+XAOD/vQDh/5cA4v+9AOP/lwDk/7YA5f+hAOb/xgDn/wQA6P+mAOn/oADq/6UA6/+jAOz/ngDt/5kA7v+kAO//mgDw
/6QA8f+XAPL/pADz/5oA9P+7APX/rQD2/7QA9/+SAPj/kgD5/5gA+v+WAPv/mAD8/5YA/f+YAP7/lgD//5gBAP+WAQH/BAEC/0wBA/+5AQT/lgEF/7kBBv+W
AQf/uQEI/5YBCf86AQr/rAEL/60BDP+sAQ3/rQEO/6wBD/+tARD/rAER/60BEv+6ARP/lgEU/7oBFf+WARb/ugEX/5YBGP+aARn/iwEa/5oBG/+LARz/mgEd
/4sBHv+aAR//iwEg/1sBIf+HASL/WwEj/4cBJP+KASX/wQEm/6UBJ/+OASj/pQEp/44BKv+lASv/jgEs/6UBLf+OAS7/pQEv/44BMP+lATH/jgEy/4IBM/9/
ATT/MwE1/40BNv8zATf/fwE4/4EBOf9/ATr/gQE7/38BPP+BAT3/mgE+/4sBP/9bAUD/hwFB/zMBQv+NAUP/rQFm/6kBZ/+qAWj/tgFp/6kBav+0AWv/kgFs
/5gBbf+WAW7/owFv/6kBcP+YAXL/pAFz/58BdP+kAXX/nwF2/7kBd/+WAXj/uQF5/5YBev+5AXv/lgF8/7oBff+WAX7/ugF//5YBgP+6AYH/lgGC/7oBg//s
AYT/mgGF/4sBhv9bAYf/hwGI/4IBif9/AYr/ggGL/38BjP+CAY3/fwGO/4IBj/9/AZD/fwGR/4EBkv+sAZP/rQGU/6EBlf8zAZb/jQGX/zMBmP+NALIAJAA4
ACb/6QAq/+gALQAoADAAGwAy/9QANP/qADj/5gA5/98AOv/dADz/4QBF/+wARv/eAEj/0gBJ/8UASgArAE0AOQBQ/+sAUf/pAFL/0QBU/7wAVf/pAFYAGQBX
/9wAWP/ZAFn/6QBa/+cAWwAgAGv/tAB6/8oAgAA4AIEAOACCADgAgwA4AIQAOACFADgAhgA4AIf/6QCMAD0AjgAXAI8ARwCQ/0oAkv/UAJP/1ACU/9QAlf/U
AJb/1ACY/9QAmf/mAJr/5gCb/+YAnP/mAJ3/4QCeACwAp//eAKj/0gCp/9IAqv/SAKv/0gCt/+UArwAlALAAHQCx/+kAsv/RALP/0QC0/9EAtf/RALb/0QC4
/9EAuf/ZALr/2QC7/9kAvP/ZAMAAOADCADgAxAA4AMb/6QDH/94AyP/pAMn/3gDK/+kAy//eAMz/6QDN/94A0P9KANEAFQDT/9IA1f/SANf/0gDZ/9IA2//S
ANz/6ADdACsA3v/oAN8AKwDg/+gA4QArAOL/6ADjACsA5QAvAOYAMQDn/3sA6AA1AOoANgDsACwA8f/iAPQAKAD1AE0BAf9nAQL/xgEE/+kBBv/pAQj/6QEK
/9QBC//RAQz/1AEN/9EBDv/UAQ//0QEQ/9QBEf/RARP/6QEV/+kBF//pARkAGQEbABkBHQAZAR8AGQEh/9wBI//cAST/7AEl/+wBJv/mASf/2QEo/+YBKf/Z
ASr/5gEr/9kBLP/mAS3/2QEu/+YBL//ZATD/5gEx/9kBMv/dATP/5wE0/+EBNv/hAT4AGQFA/9wBQf/hAUMATQFuAGoBbwBlAXIAGwFz/+sBdAAbAXX/6wF3
/+kBef/pAXv/6QF9/+kBf//pAYH/6QGD/+cBhQAZAYf/3AGI/90Bif/nAYr/3QGL/+cBjP/dAY3/5wGO/90Bj//nAZT/0gGV/+EBl//hAJIAJAAhACcAFQAp
ACAAKwAdAC4AHgAxACAAMv/qADMAFgA1ACMANgApADcAFAA6AB0AOwAZAD0AFgBG/+IAR//mAEj/6gBJ/9UATQAaAFL/5QBXAC0AWQAWAF0AFQCAACEAgQAh
AIIAIQCDACEAhAAhAIUAIQCGACEAjAByAI4AJwCPAIEAkP9rAJEAIACS/+oAk//qAJT/6gCV/+oAlv/qAJj/6gCeAEgAp//iAKj/6gCp/+oAqv/qAKv/6gCt
/+kArgAvAK8AYgCy/+UAs//lALT/5QC1/+UAtv/lALj/5QC+ACkAwAAhAMIAIQDEACEAx//iAMn/4gDL/+IAzf/iAM4AFQDP/+YA0P9rANH/6gDT/+oA1f/q
ANf/6gDZ/+oA2//qAOQAHQDlAGkA5gBPAOf/lADoAFcA6QA4AOoAWQDrAEEA7ABPAPH/3wD1ADgA9gAeAQH/UgEC/8oBAwAgAQUAIAEHACABCQAgAQr/6gEL
/+UBDP/qAQ3/5QEO/+oBD//lARD/6gER/+UBEgAjARQAIwEWACMBGAApARoAKQEcACkBHgApASAAFAEhAC0BIgAUASMALQEkABgBJQAeATIAHQE3ABYBOAAV
ATkAFgE6ABUBOwAWATwAFQE9ACkBPwAUAUAALQFDAC0BZgAVAWf/5gFoAB0BagAeAW4AZQFvAI4BdgAgAXgAIAF6ACABfAAjAX4AIwGAACMBggAjAYQAKQGG
ABQBhwAtAYgAHQGKAB0BjAAdAY4AHQGQABYBkQAVAZT/6gAiACUAGgAzABgAOQAYADsAJABJ/90ATQAaAFkAFABbABUAjAAnAI4ARgCPAHEAngA6AKwAVwCt
/+wArgA0AK8AYwC+ACMA5QA9AOYAVgDn/5kA6ABPAOkAOADqAGgA6wBDAOwAIQDx/+AA9QA4AQH/UwEC/8kBJAAtASUAIgFDAC4BbgBNAW8AZwEqACQARQAl
AS4AJgC8ACcBKAAoARsAKQEhACoAxwArASQALAD3AC0AMAAuARMALwE9ADAA1AAxASEAMgDAADMBKwA0AOcANQEXADYBJAA3AWAAOAEYADkBUAA6AT8AOwFC
ADwBdAA9AT0ARADhAEUBKABGAIcARwBBAEgA2wBJAMYASgDdAEsBEwBMASYATQB4AE4BKQBPASIAUAD3AFEBFQBSAJ4AUwEOAFQBBABVARUAVgCyAFcA8gBY
AQ0AWQFLAFoBQABbAQoAXAEsAF0BJwBrAR0AegEiAIAARQCBAEUAggBFAIMARQCEAEUAhQBFAIYARQCHALwAiAEbAIkBGwCKARsAiwEbAIwA8gCNAPcAjgEY
AI8BJACQABsAkQEhAJIAwACTAMAAlADAAJUAwACWAMAAmADAAJkBGACaARgAmwEYAJwBGACdAXQAngE4AJ8A9ACgAOEAoQDhAKIA4QCjAOEApADhAKUA4QCm
AOEApwCHAKgA2wCpANsAqgDbAKsA2wCsAWkArQDPAK4BSACvAZEAsADGALEBFQCyAJ4AswCeALQAngC1AJ4AtgCeALgAngC5AQ0AugENALsBDQC8AQ0AvQEs
AL4BJwC/ASwAwABFAMEA4QDCAEUAwwDhAMQARQDFAOEAxgC8AMcAhwDIALwAyQCHAMoAvADLAIcAzAC8AM0AhwDOASgAzwBBANAAGwDRAMQA0gEbANMA2wDU
ARsA1QDbANYBGwDXANsA2AEbANkA2wDaARsA2wDbANwAxwDdAN0A3gDHAN8A3QDgAMcA4QDdAOIAxwDjAN0A5AEkAOUBEwDmAWsA5wDFAOgBFQDpAWwA6gEr
AOsBfQDsAQAA7QFYAO4A9wDvASYA8AD3APEALwDyAPcA8wEmAPQAMAD1AKoA9gETAPcBKQD4ASkA+QE9APoBIgD7AT0A/AEiAP0BPQD+ASIA/wE9AQABIgEB
ADkBAgBzAQMBIQEEARUBBQEhAQYBFQEHASEBCAEVAQkAxgEKAMABCwCeAQwAwAENAJ4BDgDAAQ8AngEQAMABEQCeARIBFwETARUBFAEXARUBFQEWARcBFwEV
ARgBJAEZALIBGgEkARsAsgEcASQBHQCyAR4BJAEfALIBIAFgASEA8gEiAWABIwDyASQBYAElAPIBJgEYAScBDQEoARgBKQENASoBGAErAQ0BLAEYAS0BDQEu
ARgBLwENATABGAExAQ0BMgE/ATMBQAE0AXQBNQEsATYBdAE3AT0BOAEnATkBPQE6AScBOwE9ATwBJwE9ASQBPgCyAT8BYAFAAPIBQQF0AUIBLAFmASgBZwBB
AWgBJAFpARMBagETAWsBKQFsAT0BbQEiAW4BQQFvASgBcAE9AXEBIgFyANQBcwD3AXQA1AF1APcBdgEhAXcBFQF4ASEBeQEVAXoBIQF7ARUBfAEXAX0BFQF+
ARcBfwEVAYABFwGBARUBggEXAYMBEQGEASQBhQCyAYYBYAGHAPIBiAE/AYkBQAGKAT8BiwFAAYwBPwGNAUABjgE/AY8BQAGQAT0BkQEnAZIA/wGTARsBlADb
AZUBdAGWASwBlwF0AZgBLAEUACT/jAAm/50AJ//iACj/3AAp/9oAKv+hACv/3AAs/6gALf+JAC7/vwAv/94AMP+GADH/2gAy/44AM//qADT/oAA1/8kANv/Q
ADj/vAA6/+UAO//kAD3/3ABE/5cARf/OAEb/gQBH/3kASP+JAEn/owBK/5EAS/+6AE3/cABO/9oAT//gAFD/rgBR/9MAUv+KAFP/xABU/58AVf/TAFb/egBX
/5UAWP+9AFr/4gBb/68AXP/RAF3/yABr/5YAev+1AID/jACB/4wAgv+MAIP/jACE/4wAhf+MAIb/jACH/50AiP/cAIn/3ACK/9wAi//cAIz/tACN/6gAjv+1
AI//uQCQ/zgAkf/aAJL/jgCT/44AlP+OAJX/jgCW/44AmP+OAJn/vACa/7wAm/+8AJz/vACe/9oAn/+vAKD/lwCh/5cAov+XAKP/lwCk/5cApf+XAKb/lwCn
/4EAqP+JAKn/iQCq/4kAq/+JAKz/6gCt/5MArv/hAK8APACw/5UAsf/TALL/igCz/4oAtP+KALX/igC2/4oAuP+KALn/vQC6/70Au/+9ALz/vQC9/9EAv//R
AMD/jADB/5cAwv+MAMP/lwDE/4wAxf+XAMb/nQDH/4EAyP+dAMn/gQDK/50Ay/+BAMz/nQDN/4EAzv/iAM//eQDQ/zgA0f+RANL/3ADT/4kA1P/cANX/iQDW
/9wA1/+JANj/3ADZ/4kA2v/cANv/iQDc/6EA3f+RAN7/oQDf/5EA4P+hAOH/kQDi/6EA4/+RAOT/3ADl/7gA5/9tAOj/uADq/9EA6wAgAOz/rQDu/6gA8P+o
APH/fQDy/6gA9P+JAPX/lAD2/78A9//aAPj/2gD5/94A+v/gAPv/3gD8/+AA/f/eAP7/4AD//94BAP/gAQH+/AEC/zMBA//aAQT/0wEF/9oBBv/TAQf/2gEI
/9MBCf+HAQr/jgEL/4oBDP+OAQ3/igEO/44BD/+KARD/jgER/4oBEv/JARP/0wEU/8kBFf/TARb/yQEX/9MBGP/QARn/egEa/9ABG/96ARz/0AEd/3oBHv/Q
AR//egEh/5UBI/+VASX/nwEm/7wBJ/+9ASj/vAEp/70BKv+8ASv/vQEs/7wBLf+9AS7/vAEv/70BMP+8ATH/vQEy/+UBM//iATX/0QE3/9wBOP/IATn/3AE6
/8gBO//cATz/yAE9/9ABPv96AUD/lQFC/9EBQ/+PAWb/4gFn/3kBaP/cAWn/ugFq/78Ba//aAWz/3gFt/+ABbv/jAW//5gFw/94Bcf/gAXL/hgFz/64BdP+G
AXX/rgF2/9oBd//TAXj/2gF5/9MBev/aAXv/0wF8/8kBff/TAX7/yQF//9MBgP/JAYH/0wGC/8kBg//PAYT/0AGF/3oBh/+VAYj/5QGJ/+IBiv/lAYv/4gGM
/+UBjf/iAY7/5QGP/+IBkP/cAZH/yAGS/7YBk//cAZT/iQGW/9EBmP/RAFMALwAeADMAHQA2ABYANwAcADoAFQA7ABQAPAAgAEb/6wBH/+QAVv/fAFkAGwBa
ABoAXAAXAGv/3ACQ/6wAnQAgAJ4AGACn/+sArABEAK3/4wCuAEoArwBXAL0AFwC/ABcAx//rAMn/6wDL/+sAzf/rAM//5ADQ/6wA5gBjAOf/rADpAFYA6wBJ
AOz/7ADtAFMA+QAeAPsAHgD9AB4A/wAeAQH/TQEC/4gBCf+sARgAFgEZ/98BGgAWARv/3wEcABYBHf/fAR4AFgEf/98BIAAcASIAHAEkACMBMgAVATMAGgE0
ACABNQAXATYAIAE9ABYBPv/fAT8AHAFBACABQgAXAWf/5AFsAB4BbgAmAXAAHgGEABYBhf/fAYYAHAGIABUBiQAaAYoAFQGLABoBjAAVAY0AGgGOABUBjwAa
AZUAIAGWABcBlwAgAZgAFwBtACQALAAmACEAKQAYACoAJgArABoALQAyAC4AFAAwAB4AMQAYADMAFQA0ABsANQAgADf/0wA5/9MAOv/rAEQAHwBHABUATQAl
AFT/5gBWABkAV//bAFn/2gBr/6cAev+gAIAALACBACwAggAsAIMALACEACwAhQAsAIYALACHACEAkP/GAJEAGACgAB8AoQAfAKIAHwCjAB8ApAAfAKUAHwCm
AB8ArwAeALAAIQDAACwAwQAfAMIALADDAB8AxAAsAMUAHwDGACEAyAAhAMoAIQDMACEAzwAVAND/xgDRAB0A3AAmAN4AJgDgACYA4gAmAOQAGgDmACkA5/93
APQAMgD1ADoA9gAUAQH/dAEC/8MBAwAYAQUAGAEHABgBCf+jARIAIAEUACABFgAgARkAGQEbABkBHQAZAR8AGQEg/9MBIf/bASL/0wEj/9sBJQAXATL/6wE+
ABkBP//TAUD/2wFDADoBZwAVAWgAGgFqABQBcgAeAXQAHgF2ABgBeAAYAXoAGAF8ACABfgAgAYAAIAGCACABhQAZAYb/0wGH/9sBiP/rAYr/6wGM/+sBjv/r
AZIAFAByACUAIAAmABcAJwAkACgAIwApADQAKgAYACsANQAuACAALwAbADEANAAzAB4ANAAbADUAKAA2ABYAOAAXAEkAGQBLABoAUwAcAFb/4QBr/+MAev/b
AIcAFwCIACMAiQAjAIoAIwCLACMAjABtAI4ANwCPAHMAkP/KAJEANACZABcAmgAXAJsAFwCcABcAngAyAJ8AFQCsABsArwBOAL4AHADGABcAyAAXAMoAFwDM
ABcAzgAkAND/ygDSACMA1AAjANYAIwDYACMA2gAjANwAGADeABgA4AAYAOIAGADkADUA5QB4AOYAOgDn/3gA6ABaAOkAGQDqAHYA6wAtAOwARgD2ACAA+QAb
APsAGwD9ABsA/wAbAQH/ggEC/8UBAwA0AQUANAEHADQBEgAoARQAKAEWACgBGAAWARn/4QEaABYBG//hARwAFgEd/+EBHgAWAR//4QEkABoBJQA7ASYAFwEo
ABcBKgAXASwAFwEuABcBMAAXAT0AFgE+/+EBZgAkAWgANQFpABoBagAgAWwAGwFuAH0BbwB6AXAAGwF2ADQBeAA0AXoANAF8ACgBfgAoAYAAKAGCACgBhAAW
AYX/4QGSABoBkwAjAIAAJAAZACUAGgAnABQAKQAfACsAHgAtABkALgAdAC8AIwAxAB8AMwAcADUAJwA2ABwANwA5ADkALQA6ACUAOwAiADwASAA9ABcASgAU
AEsAGABMAB0ATQAgAFf/6gBZACYAWgAzAGv/3gB6/+cAgAAZAIEAGQCCABkAgwAZAIQAGQCFABkAhgAZAJD/uwCRAB8AnQBIAJ4AGwCfABYArABvAK4ARACv
AGsAvgAbAMAAGQDCABkAxAAZAM4AFADQ/7sA3QAUAN8AFADhABQA4wAUAOQAHgDmAHcA5//BAOkAZADqABsA6wCHAO0AVwDvAB0A8wAdAPQAGQD1ADgA9gAd
APkAIwD7ACMA/QAjAP8AIwEB/1gBAv+tAQMAHwEFAB8BBwAfAQn/sgESACcBFAAnARYAJwEYABwBGgAcARwAHAEeABwBIAA5ASH/6gEiADkBI//qASQAKAEl
ABgBMgAlATMAMwE0AEgBNgBIATcAFwE5ABcBOwAXAT0AHAE/ADkBQP/qAUEASAFDADYBZgAUAWgAHgFpABgBagAdAWwAIwFuACsBcAAjAXYAHwF4AB8BegAf
AXwAJwF+ACcBgAAnAYIAJwGEABwBhgA5AYf/6gGIACUBiQAzAYoAJQGLADMBjAAlAY0AMwGOACUBjwAzAZAAFwGSACIBlQBIAZcASAByACYAFwAoACgAKQAf
ACoAGAArABcALgAnAC8AFgAxAB8AMwAeADQAIAA1ADEANgAXADgAFgA8ACcASQAgAFb/4QB6/+IAhwAXAIgAKACJACgAigAoAIsAKACMAGkAjgB1AI8AdACQ
/8oAkQAfAJkAFgCaABYAmwAWAJwAFgCdACcAngBKAJ8AFACsAFgArwBKAL4AJADGABcAyAAXAMoAFwDMABcA0P/KANIAKADUACgA1gAoANgAKADaACgA3AAY
AN4AGADgABgA4gAYAOQAFwDlAHUA5gA8AOf/ewDoAHEA6QAeAOoAkwDrAC4A7ABRAPYAJwD5ABYA+wAWAP0AFgD/ABYBAf9zAQL/uwEDAB8BBQAfAQcAHwEJ
AB0BEgAxARQAMQEWADEBGAAXARn/4QEaABcBG//hARwAFwEd/+EBHgAXAR//4QEkABcBJQAwASYAFgEoABYBKgAWASwAFgEuABYBMAAWATQAJwE2ACcBPQAX
AT7/4QFBACcBaAAXAWoAJwFsABYBbgB0AW8AXgFwABYBdgAfAXgAHwF6AB8BfAAxAX4AMQGAADEBggAxAYQAFwGF/+EBkgAXAZMAKAGVACcBlwAnALkAJAAa
ACUAKgAmABoAJwAgACgAHwApACEAKgAeACsAHwAtABkALgAaAC8AMwAxACEAMwAzADQAHQA1ACMANgArADcATQA4ABoAOQA8ADoAQwA7ACkAPABFAD0AKABE
ABUARQAlAEoAFABMACgATQAmAE4AIABXAB0AWQBIAFoAOgBbAB8AXAAmAF0AIwCAABoAgQAaAIIAGgCDABoAhAAaAIUAGgCGABoAhwAaAIgAHwCJAB8AigAf
AIsAHwCQ/8kAkQAhAJkAGgCaABoAmwAaAJwAGgCdAEUAngAqAKAAFQChABUAogAVAKMAFQCkABUApQAVAKYAFQCsAGYArgB6AK8AhgC9ACYAvgAdAL8AJgDA
ABoAwQAVAMIAGgDDABUAxAAaAMUAFQDGABoAyAAaAMoAGgDMABoAzgAgAND/yQDSAB8A1AAfANYAHwDYAB8A2gAfANwAHgDdABQA3gAeAN8AFADgAB4A4QAU
AOIAHgDjABQA5AAfAOYAhgDn/8wA6QCXAOsAlgDtAHsA7wAoAPMAKAD0ABkA9QArAPYAGgD3ACAA+AAgAPkAMwD7ADMA/QAzAP8AMwEB/2EBAv+pAQMAIQEF
ACEBBwAhAQn/vAESACMBFAAjARYAIwEYACsBGgArARwAKwEeACsBIABNASEAHQEiAE0BIwAdASQAOQElAB0BJgAaASgAGgEqABoBLAAaAS4AGgEwABoBMgBD
ATMAOgE0AEUBNQAmATYARQE3ACgBOAAjATkAKAE6ACMBOwAoATwAIwE9ACsBPwBNAUAAHQFBAEUBQgAmAUMANgFmACABaAAfAWoAGgFrACABbAAzAW4ANgFw
ADMBdgAhAXgAIQF6ACEBfAAjAX4AIwGAACMBggAjAYQAKwGGAE0BhwAdAYgAQwGJADoBigBDAYsAOgGMAEMBjQA6AY4AQwGPADoBkAAoAZEAIwGSABwBkwAf
AZUARQGWACYBlwBFAZgAJgCYACUAIgAmAB4AJwAoACgALAApADcAKgAgACsANwAsABkALQAXAC4AKAAvAB0AMQA3ADMAJAA0ACMANQAuADYAIQA4ACIASQAi
AEsAHQBOABQATwAVAFAAGwBRABUAUwAgAFUAFQBW/+kAa//hAHr/5gCHAB4AiAAsAIkALACKACwAiwAsAIwAXwCNABkAjgAtAI8AjACQ/9IAkQA3AJkAIgCa
ACIAmwAiAJwAIgCeAC0AnwAhAKwAGgCuABgArwBVALEAFQC+ABYAxgAeAMgAHgDKAB4AzAAeAM4AKADQ/9IA0gAsANQALADWACwA2AAsANoALADcACAA3gAg
AOAAIADiACAA5AA3AOUAagDmAEIA5/9/AOgATQDpAB8A6gBkAOsANgDsADoA7gAZAPAAGQDyABkA9AAXAPUAFAD2ACgA9wAUAPgAFAD5AB0A+gAVAPsAHQD8
ABUA/QAdAP4AFQD/AB0BAAAVAQH/hwEC/8YBAwA3AQQAFQEFADcBBgAVAQcANwEIABUBEgAuARMAFQEUAC4BFQAVARYALgEXABUBGAAhARn/6QEaACEBG//p
ARwAIQEd/+kBHgAhAR//6QEkABwBJQA9ASYAIgEoACIBKgAiASwAIgEuACIBMAAiAT0AIQE+/+kBZgAoAWgANwFpAB0BagAoAWsAFAFsAB0BbQAVAW4AbwFv
AJ8BcAAdAXEAFwFzABsBdQAbAXYANwF3ABUBeAA3AXkAFQF6ADcBewAVAXwALgF9ABUBfgAuAX8AFQGAAC4BgQAVAYIALgGEACEBhf/pAZIAJAGTACwAZwAk
ABcAKQAYACsAFwAtABYALgAYADEAGAA1ACUANwAhADoAHAA7ABcAPAAxAEoAGABNAB0AV//fAFj/6gBaAB0Aa/+9AHr/0ACAABcAgQAXAIIAFwCDABcAhAAX
AIUAFwCGABcAkP+4AJEAGACdADEAnwAZAKwAZACuAB8ArwBZALn/6gC6/+oAu//qALz/6gDAABcAwgAXAMQAFwDQ/7gA3QAYAN8AGADhABgA4wAYAOQAFwDm
AF0A5/+tAOkAVgDrAH0A7QA9APQAFgD1AD0A9gAYAQH/VAEC/6sBAwAYAQUAGAEHABgBCf+ZARIAJQEUACUBFgAlASAAIQEh/98BIgAhASP/3wEkABQBJ//q
ASn/6gEr/+oBLf/qAS//6gEx/+oBMgAcATMAHQE0ADEBNgAxAT8AIQFA/98BQQAxAUMANAFoABcBagAYAXYAGAF4ABgBegAYAXwAJQF+ACUBgAAlAYIAJQGG
ACEBh//fAYgAHAGJAB0BigAcAYsAHQGMABwBjQAdAY4AHAGPAB0BkgAlAZUAMQGXADEBKQAk/7cAJf/PACb/ywAn/9UAKP/ZACn/5wAq/80AK//lACz/xgAt
/8UALv/WAC//xwAw/7UAMf/nADL/vgAz/9MANP/QADX/4AA2/8sAN/+oADj/yQA5/6QAOv+1ADv/sgA8/6QAPf+0AET/rQBF/7MARv+1AEf/tgBI/7gASf/T
AEr/sgBL/8oATP++AE3/nQBO/74AT/++AFD/xABR/8UAUv+9AFP/zwBU/7gAVf/FAFb/mABX/7wAWP+8AFn/qQBa/7IAW/+nAFz/uABd/7YAa/98AHr/kwCA
/7cAgf+3AIL/twCD/7cAhP+3AIX/twCG/7cAh//LAIj/2QCJ/9kAiv/ZAIv/2QCM/8sAjf/GAI7/ygCP/8sAkP9/AJH/5wCS/74Ak/++AJT/vgCV/74Alv++
AJj/vgCZ/8kAmv/JAJv/yQCc/8kAnf+kAJ7/ygCf/8sAoP+tAKH/rQCi/60Ao/+tAKT/rQCl/60Apv+tAKf/tQCo/7gAqf+4AKr/uACr/7gArP+9AK3/rgCu
/8QAsP+6ALH/xQCy/70As/+9ALT/vQC1/70Atv+9ALj/vQC5/7wAuv+8ALv/vAC8/7wAvf+4AL7/1QC//7gAwP+3AMH/rQDC/7cAw/+tAMT/twDF/60Axv/L
AMf/tQDI/8sAyf+1AMr/ywDL/7UAzP/LAM3/tQDO/9UAz/+2AND/fwDR/7YA0v/ZANP/uADU/9kA1f+4ANb/2QDX/7gA2P/ZANn/uADa/9kA2/+4ANz/zQDd
/7IA3v/NAN//sgDg/80A4f+yAOL/zQDj/7IA5P/lAOX/xADn/ysA6P/LAOn/zADq/88A6//jAOz/wQDt/74A7v/GAO//vgDw/8YA8f+qAPL/xgDz/74A9P/F
APX/vQD2/9YA9/++APj/vgD5/8cA+v++APv/xwD8/74A/f/HAP7/vgD//8cBAP++AQH/LQEC/3IBA//nAQT/xQEF/+cBBv/FAQf/5wEI/8UBCf9mAQr/vgEL
/70BDP++AQ3/vQEO/74BD/+9ARD/vgER/70BEv/gARP/xQEU/+ABFf/FARb/4AEX/8UBGP/LARn/mAEa/8sBG/+YARz/ywEd/5gBHv/LAR//mAEg/6gBIf+8
ASL/qAEj/7wBJP/GASX/6gEm/8kBJ/+8ASj/yQEp/7wBKv/JASv/vAEs/8kBLf+8AS7/yQEv/7wBMP/JATH/vAEy/7UBM/+yATT/pAE1/7gBNv+kATf/tAE4
/7YBOf+0ATr/tgE7/7QBPP+2AT3/ywE+/5gBP/+oAUD/vAFB/6QBQv+4AUP/sgFm/9UBZ/+2AWj/5QFp/8oBav/WAWv/vgFs/8cBbf++AW7/0AFv/9IBcP/H
AXEAGwFy/7UBc//EAXT/tQF1/8QBdv/nAXf/xQF4/+cBef/FAXr/5wF7/8UBfP/gAX3/xQF+/+ABf//FAYD/4AGB/8UBgv/gAYMAFAGE/8sBhf+YAYb/qAGH
/7wBiP+1AYn/sgGK/7UBi/+yAYz/tQGN/7IBjv+1AY//sgGQ/7QBkf+2AZL/zwGT/9kBlP+4AZX/pAGW/7gBl/+kAZj/uAEpACT/uwAl/7cAJv+zACf/tQAo
/7cAKf+yACr/tgAr/7QALP+WAC3/uQAu/6sAL//CADD/pgAx/7IAMv+gADP/wQA0/60ANf++ADb/pQA3/3EAOP+aADn/egA6/4MAO/+mADz/iwA9/5UARP+i
AEX/rwBG/5wAR/+hAEj/kwBJ/6AASv+qAEv/pABM/7cATf+8AE7/tQBP/6oAUP+gAFH/pABS/6QAU/+gAFT/gwBV/6QAVv+mAFf/kgBY/40AWf97AFr/iQBb
/6EAXP+aAF3/lgBr/0gAev9SAID/uwCB/7sAgv+7AIP/uwCE/7sAhf+7AIb/uwCH/7MAiP+3AIn/twCK/7cAi/+3AIz/mwCN/5YAjv+eAI//oQCQ/1sAkf+y
AJL/oACT/6AAlP+gAJX/oACW/6AAmP+gAJn/mgCa/5oAm/+aAJz/mgCd/4sAnv/DAJ//rgCg/6IAof+iAKL/ogCj/6IApP+iAKX/ogCm/6IAp/+cAKj/kwCp
/5MAqv+TAKv/kwCs/6oArf+iAK7/nwCv/8wAsP+vALH/pACy/6QAs/+kALT/pAC1/6QAtv+kALj/pAC5/40Auv+NALv/jQC8/40Avf+aAL7/sQC//5oAwP+7
AMH/ogDC/7sAw/+iAMT/uwDF/6IAxv+zAMf/nADI/7MAyf+cAMr/swDL/5wAzP+zAM3/nADO/7UAz/+hAND/WwDR/6oA0v+3ANP/kwDU/7cA1f+TANb/twDX
/5MA2P+3ANn/kwDa/7cA2/+TANz/tgDd/6oA3v+2AN//qgDg/7YA4f+qAOL/tgDj/6oA5P+0AOX/nwDm/8EA5/8NAOj/oADp/64A6v+kAOv/rADs/5QA7f+i
AO7/lgDv/7cA8P+WAPH/pADy/5YA8/+3APT/uQD1/9AA9v+rAPf/tQD4/7UA+f/CAPr/qgD7/8IA/P+qAP3/wgD+/6oA///CAQD/qgEB/vcBAv9KAQP/sgEE
/6QBBf+yAQb/pAEH/7IBCP+kAQn/TwEK/6ABC/+kAQz/oAEN/6QBDv+gAQ//pAEQ/6ABEf+kARL/vgET/6QBFP++ARX/pAEW/74BF/+kARj/pQEZ/6YBGv+l
ARv/pgEc/6UBHf+mAR7/pQEf/6YBIP9xASH/kgEi/3EBI/+SAST/mwEl/68BJv+aASf/jQEo/5oBKf+NASr/mgEr/40BLP+aAS3/jQEu/5oBL/+NATD/mgEx
/40BMv+DATP/iQE0/4sBNf+aATb/iwE3/5UBOP+WATn/lQE6/5YBO/+VATz/lgE9/6UBPv+mAT//cQFA/5IBQf+LAUL/mgFD/9ABZv+1AWf/oQFo/7QBaf+k
AWr/qwFr/7UBbP/CAW3/qgFu/8gBb/+4AXD/wgFy/6YBc/+gAXT/pgF1/6ABdv+yAXf/pAF4/7IBef+kAXr/sgF7/6QBfP++AX3/pAF+/74Bf/+kAYD/vgGB
/6QBgv++AYT/pQGF/6YBhv9xAYf/kgGI/4MBif+JAYr/gwGL/4kBjP+DAY3/iQGO/4MBj/+JAZD/lQGR/5YBkv+4AZP/twGU/5MBlf+LAZb/mgGX/4sBmP+a
AF4AJAAZAC0AGAA1ABYAN/98ADn/pQA6/8kAPP93AD3/4gBNAB8AVP/iAFf/1gBY/+IAWf+oAFr/0QBc/+IAXf/pAGv/hgB6/4oAgAAZAIEAGQCCABkAgwAZ
AIQAGQCFABkAhgAZAJD/uQCd/3cAuf/iALr/4gC7/+IAvP/iAL3/4gC//+IAwAAZAMIAGQDEABkA0P+5AOf/UQDs/+sA9AAYAPUANQEB/1UBAv+oAQn/lwES
ABYBFAAWARYAFgEg/3wBIf/WASL/fAEj/9YBJP/SASf/4gEp/+IBK//iAS3/4gEv/+IBMf/iATL/yQEz/9EBNP93ATX/4gE2/3cBN//iATj/6QE5/+IBOv/p
ATv/4gE8/+kBP/98AUD/1gFB/3cBQv/iAUMANQF8ABYBfgAWAYAAFgGCABYBhv98AYf/1gGI/8kBif/RAYr/yQGL/9EBjP/JAY3/0QGO/8kBj//RAZD/4gGR
/+kBlf93AZb/4gGX/3cBmP/iAEcAN//bADn/5gA7/+sAPP/jAET/6QBK/+kATf/SAFb/1wBX/+wAWf/kAFv/6gBd/+QAa//AAHr/xQCMABoAjwBKAJD/wACd
/+MAoP/pAKH/6QCi/+kAo//pAKT/6QCl/+kApv/pAK3/5wCvACUAwf/pAMP/6QDF/+kA0P/AAN3/6QDf/+kA4f/pAOP/6QDlAC4A5gAeAOf/ZgDoAB0A6gAv
APH/5gEB/1QBAv+ZAQn/4wEZ/9cBG//XAR3/1wEf/9cBIP/bASH/7AEi/9sBI//sASUAHQE0/+MBNv/jATj/5AE6/+QBPP/kAT7/1wE//9sBQP/sAUH/4wFD
/+YBbgA+AW8AYQGF/9cBhv/bAYf/7AGR/+QBlf/jAZf/4wERACQAGgAlAD8AJgAwACcAPAAoADsAKQA8ACoAMQArADsALAAWAC0AIgAuACgALwBKADAAFgAx
ADwAMgAkADMASgA0ADAANQAzADYARgA3AE8AOAAuADkAQwA6AEgAOwAwADwAVQA9AD8ARAAYAEUANQBIABgASQAgAEsAHgBMADEATgA5AE8ALgBQACEAUQAq
AFIAGwBTACUAVAAfAFUAKgBXACQAWAAlAFkAVQBaADkAWwAiAFwARABdADcAawAVAHoAHgCAABoAgQAaAIIAGgCDABoAhAAaAIUAGgCGABoAhwAwAIgAOwCJ
ADsAigA7AIsAOwCMABsAjQAWAI4AHgCPACIAkP/gAJEAPACSACQAkwAkAJQAJACVACQAlgAkAJgAJACZAC4AmgAuAJsALgCcAC4AnQBVAJ4AQQCfAB8AoAAY
AKEAGACiABgAowAYAKQAGAClABgApgAYAKgAGACpABgAqgAYAKsAGACsAFUArgBZAK8AhACwABsAsQAqALIAGwCzABsAtAAbALUAGwC2ABsAuAAbALkAJQC6
ACUAuwAlALwAJQC9AEQAvgA3AL8ARADAABoAwQAYAMIAGgDDABgAxAAaAMUAGADGADAAyAAwAMoAMADMADAAzgA8AND/4ADRABwA0gA7ANMAGADUADsA1QAY
ANYAOwDXABgA2AA7ANkAGADaADsA2wAYANwAMQDeADEA4AAxAOIAMQDkADsA5QAbAOYAegDn/9IA6AAhAOkAZADqACQA6wCCAOwAFwDtAGIA7gAWAO8AMQDw
ABYA8gAWAPMAMQD0ACIA9gAoAPcAOQD4ADkA+QBKAPoALgD7AEoA/AAuAP0ASgD+AC4A/wBKAQAALgEB/24BAv+xAQMAPAEEACoBBQA8AQYAKgEHADwBCAAq
AQn/1AEKACQBCwAbAQwAJAENABsBDgAkAQ8AGwEQACQBEQAbARIAMwETACoBFAAzARUAKgEWADMBFwAqARgARgEaAEYBHABGAR4ARgEgAE8BIQAkASIATwEj
ACQBJABJASUAMQEmAC4BJwAlASgALgEpACUBKgAuASsAJQEsAC4BLQAlAS4ALgEvACUBMAAuATEAJQEyAEgBMwA5ATQAVQE1AEQBNgBVATcAPwE4ADcBOQA/
AToANwE7AD8BPAA3AT0ARgE/AE8BQAAkAUEAVQFCAEQBZgA8AWgAOwFpAB4BagAoAWsAOQFsAEoBbQAuAW4AUAFvADUBcABKAXEALgFyABYBcwAhAXQAFgF1
ACEBdgA8AXcAKgF4ADwBeQAqAXoAPAF7ACoBfAAzAX0AKgF+ADMBfwAqAYAAMwGBACoBggAzAYMAJwGEAEYBhgBPAYcAJAGIAEgBiQA5AYoASAGLADkBjABI
AY0AOQGOAEgBjwA5AZAAPwGRADcBkgAnAZMAOwGUABgBlQBVAZYARAGXAFUBmABEAE0AJQApACcAFwAoAB0AKwAYAC8AIwAzAC4ANQAXADf/5wA5/+YARQAb
AEwAIwBNABYATgAhAFf/6wBZ/+MAa/+8AHr/wwCIAB0AiQAdAIoAHQCLAB0AjABDAI4AFQCPADgAkP+0AJ4ANACvAC0AvgAgAM4AFwDQ/7QA0gAdANQAHQDW
AB0A2AAdANoAHQDkABgA5QAhAOYAHADn/2UA7wAjAPMAIwD1ACwA9wAhAPgAIQD5ACMA+wAjAP0AIwD/ACMBAf9QAQL/ogESABcBFAAXARYAFwEg/+cBIf/r
ASL/5wEj/+sBJQAWAT//5wFA/+sBQwAsAWYAFwFoABgBawAhAWwAIwFuAIABbwBbAXAAIwFxABQBfAAXAX4AFwGAABcBggAXAYb/5wGH/+sBkgAZAZMAHQEI
ACQAQgAlAGQAJgAcACcAWwAoAFUAKQBcACoAIAArAF0ALAA3AC0AMwAuAE8ALwCBADAANgAxAFwAMwBlADQAKwA1AFUANgBgADcAmgA4AE0AOQCJADoAdwA7
AHkAPACsAD0AbQBEADsARQBwAEgAGQBKAEMASwBOAEwAZgBNAEQATgBiAE8AVABQAC8AUQBJAFMARQBUAEsAVQBJAFYAKgBXAC0AWABHAFkAgwBaAHkAWwBU
AFwAXgBdAFgAawBUAHoAWgCAAEIAgQBCAIIAQgCDAEIAhABCAIUAQgCGAEIAhwAcAIgAVQCJAFUAigBVAIsAVQCMAD0AjQA3AI4AZACPAHUAkP9eAJEAXACZ
AE0AmgBNAJsATQCcAE0AnQCsAJ4AfgCfADcAoAA7AKEAOwCiADsAowA7AKQAOwClADsApgA7AKgAGQCpABkAqgAZAKsAGQCsAKEArQAlAK4AhgCvAMoAsAAw
ALEASQC5AEcAugBHALsARwC8AEcAvQBeAL4AYwC/AF4AwABCAMEAOwDCAEIAwwA7AMQAQgDFADsAxgAcAMgAHADKABwAzAAcAM4AWwDQ/14A0QAsANIAVQDT
ABkA1ABVANUAGQDWAFUA1wAZANgAVQDZABkA2gBVANsAGQDcACAA3QBDAN4AIADfAEMA4AAgAOEAQwDiACAA4wBDAOQAXQDlAFAA5gCyAOgAZgDpAKcA6gCG
AOsAtwDsAD8A7QCPAO4ANwDvAGYA8AA3APIANwDzAGYA9AAzAPUATgD2AE8A9wBiAPgAYgD5AIEA+gBUAPsAgQD8AFQA/QCBAP4AVAD/AIEBAABUAQH/jwEC
/9sBAwBcAQQASQEFAFwBBgBJAQcAXAEIAEkBEgBVARMASQEUAFUBFQBJARYAVQEXAEkBGABgARkAKgEaAGABGwAqARwAYAEdACoBHgBgAR8AKgEgAJoBIQAt
ASIAmgEjAC0BJACaASUARgEmAE0BJwBHASgATQEpAEcBKgBNASsARwEsAE0BLQBHAS4ATQEvAEcBMABNATEARwEyAHcBMwB5ATQArAE1AF4BNgCsATcAbQE4
AFgBOQBtAToAWAE7AG0BPABYAT0AYAE+ACoBPwCaAUAALQFBAKwBQgBeAUMAWgFmAFsBaABdAWkATgFqAE8BawBiAWwAgQFtAFQBbgCJAW8AaQFwAIEBcQBW
AXIANgFzAC8BdAA2AXUALwF2AFwBdwBJAXgAXAF5AEkBegBcAXsASQF8AFUBfQBJAX4AVQF/AEkBgABVAYEASQGCAFUBgwBGAYQAYAGFACoBhgCaAYcALQGI
AHcBiQB5AYoAdwGLAHkBjAB3AY0AeQGOAHcBjwB5AZAAbQGRAFgBkgBBAZMAVQGUABkBlQCsAZYAXgGXAKwBmABeASsAJABRACUBMAAmAMYAJwEmACgBHQAp
ASMAKgDRACsBJgAsAPcALQA5AC4BFQAvAT4AMADYADEBIwAyAMkAMwEuADQA7wA1ARYANgElADcBYAA4ARsAOQFQADoBPgA7AUIAPAFyAD0BPwBEAOcARQEp
AEYAkgBHAFgASADhAEkAyQBKAOQASwEVAEwBIgBNAG8ATgErAE8BJABQAPgAUQEXAFIAqgBTAQ0AVAEKAFUBFwBWALcAVwD7AFgBDQBZAUoAWgFAAFsBCQBc
ASwAXQEnAGsBGwB6ASQAgABRAIEAUQCCAFEAgwBRAIQAUQCFAFEAhgBRAIcAxgCIAR0AiQEdAIoBHQCLAR0AjADxAI0A9wCOAQ0AjwETAJAAGwCRASMAkgDJ
AJMAyQCUAMkAlQDJAJYAyQCYAMkAmQEbAJoBGwCbARsAnAEbAJ0BcgCeATUAnwD3AKAA5wChAOcAogDnAKMA5wCkAOcApQDnAKYA5wCnAJIAqADhAKkA4QCq
AOEAqwDhAKwBaQCtANIArgFJAK8BkACwAMQAsQEXALIAqgCzAKoAtACqALUAqgC2AKoAuACqALkBDQC6AQ0AuwENALwBDQC9ASwAvgEnAL8BLADAAFEAwQDn
AMIAUQDDAOcAxABRAMUA5wDGAMYAxwCSAMgAxgDJAJIAygDGAMsAkgDMAMYAzQCSAM4BJgDPAFgA0AAbANEAwgDSAR0A0wDhANQBHQDVAOEA1gEdANcA4QDY
AR0A2QDhANoBHQDbAOEA3ADRAN0A5ADeANEA3wDkAOAA0QDhAOQA4gDRAOMA5ADkASYA5QEPAOYBagDnAMIA6AEPAOkBbgDqASMA6wGAAOwA+QDtAVUA7gD3
AO8BIgDwAPcA8QAiAPIA9wDzASIA9AA5APUAvgD2ARUA9wErAPgBKwD5AT4A+gEkAPsBPgD8ASQA/QE+AP4BJAD/AT4BAAEkAQEAOgECAIIBAwEjAQQBFwEF
ASMBBgEXAQcBIwEIARcBCQDGAQoAyQELAKoBDADJAQ0AqgEOAMkBDwCqARAAyQERAKoBEgEWARMBFwEUARYBFQEXARYBFgEXARcBGAElARkAtwEaASUBGwC3
ARwBJQEdALcBHgElAR8AtwEgAWABIQD7ASIBYAEjAPsBJAFgASUA+wEmARsBJwENASgBGwEpAQ0BKgEbASsBDQEsARsBLQENAS4BGwEvAQ0BMAEbATEBDQEy
AT4BMwFAATQBcgE1ASwBNgFyATcBPwE4AScBOQE/AToBJwE7AT8BPAEnAT0BJQE+ALcBPwFgAUAA+wFBAXIBQgEsAUMANQFmASYBZwBYAWgBJgFpARUBagEV
AWsBKwFsAT4BbQEkAW4BPgFvASgBcAE+AXEBIwFyANgBcwD4AXQA2AF1APgBdgEjAXcBFwF4ASMBeQEXAXoBIwF7ARcBfAEWAX0BFwF+ARYBfwEXAYABFgGB
ARcBggEWAYMBEwGEASUBhQC3AYYBYAGHAPsBiAE+AYkBQAGKAT4BiwFAAYwBPgGNAUABjgE+AY8BQAGQAT8BkQEnAZIBAAGTAR0BlADhAZUBcgGWASwBlwFy
AZgBLACdACQAQAAlABgAJgAgACcAHwAoAB8AKQAgACoAIAArACMALQA0AC4AHwAwABUAMQAgADMAHAA0ABsANQAwADYAGgA3/3cAOf+sADr/1wA8/3kARAAd
AEcAHgBJABQASgAkAEsAFABNAEQAVgAuAFf/3QBZ/6wAWv/fAFsAJwBdABYAa/+JAHr/fQCAAEAAgQBAAIIAQACDAEAAhABAAIUAQACGAEAAhwAgAIgAHwCJ
AB8AigAfAIsAHwCQ/9wAkQAgAJ3/eQCfAB4AoAAdAKEAHQCiAB0AowAdAKQAHQClAB0ApgAdALAAIgDAAEAAwQAdAMIAQADDAB0AxABAAMUAHQDGACAAyAAg
AMoAIADMACAAzgAfAM8AHgDQ/9wA0QAeANIAHwDUAB8A1gAfANgAHwDaAB8A3AAgAN0AJADeACAA3wAkAOAAIADhACQA4gAgAOMAJADkACMA5gAmAOf/bgD0
ADQA9QBZAPYAHwEB/3ABAv/QAQMAIAEFACABBwAgAQn/rAESADABFAAwARYAMAEYABoBGQAuARoAGgEbAC4BHAAaAR0ALgEeABoBHwAuASD/dwEh/90BIv93
ASP/3QElABUBMv/XATP/3wE0/3kBNv95ATgAFgE6ABYBPAAWAT0AGgE+AC4BP/93AUD/3QFB/3kBQwBZAWYAHwFnAB4BaAAjAWkAFAFqAB8BcgAVAXQAFQF2
ACABeAAgAXoAIAF8ADABfgAwAYAAMAGCADABhAAaAYUALgGG/3cBh//dAYj/1wGJ/98Biv/XAYv/3wGM/9cBjf/fAY7/1wGP/98BkQAWAZIAIwGTAB8Blf95
AZf/eQErACT+2gAl/wgAJv9AACf/DQAo/xUAKf8OACr/RQAr/w0ALP8AAC3/CwAu/wkAL/8FADD+/QAx/w4AMv80ADP/DQA0/0IANf8XADb+xwA3/mMAOP8n
ADn+2QA6/vsAO/53ADz+hQA9/o8ARP6/AEX+8wBG/ykAR/8dAEj/KABJ/00ASv7zAEv++wBM/wIATf5VAE7+9wBP/vgAUP8AAFH+/QBS/zgAU/74AFT/KgBV
/v0AVv6YAFf++gBY/wgAWf7cAFr++QBb/lQAXP76AF3+fABr/rEAev6oAID+2gCB/toAgv7aAIP+2gCE/toAhf7aAIb+2gCH/0AAiP8VAIn/FQCK/xUAi/8V
AIz+/wCN/wAAjv7/AI/+/wCQ/xgAkf8OAJL/NACT/zQAlP80AJX/NACW/zQAmP80AJn/JwCa/ycAm/8nAJz/JwCd/oUAnv8BAJ//CwCg/r8Aof6/AKL+vwCj
/r8ApP6/AKX+vwCm/r8Ap/8pAKj/KACp/ygAqv8oAKv/KACs/v8Arf8DAK7/AQCv/wAAsP8gALH+/QCy/zgAs/84ALT/OAC1/zgAtv84ALj/OAC5/wgAuv8I
ALv/CAC8/wgAvf76AL7/AgC//voAwP7aAMH+vwDC/toAw/6/AMT+2gDF/r8Axv9AAMf/KQDI/0AAyf8pAMr/QADL/ykAzP9AAM3/KQDO/w0Az/8dAND/GADR
/x0A0v8VANP/KADU/xUA1f8oANb/FQDX/ygA2P8VANn/KADa/xUA2/8oANz/RQDd/vMA3v9FAN/+8wDg/0UA4f7zAOL/RQDj/vMA5P8NAOX+8wDm/xAA5/5V
AOj/AQDp/wMA6v8BAOv/AgDs/vkA7f8EAO7/AADv/wIA8P8AAPH/AgDy/wAA8/8CAPT/CwD1/m8A9v8JAPf+9wD4/vcA+f8FAPr++AD7/wUA/P74AP3/BQD+
/vgA//8FAQD++AEB/kgBAv5cAQP/DgEE/v0BBf8OAQb+/QEH/w4BCP79AQn+nAEK/zQBC/84AQz/NAEN/zgBDv80AQ//OAEQ/zQBEf84ARL/FwET/v0BFP8X
ARX+/QEW/xcBF/79ARj+xwEZ/pgBGv7HARv+mAEc/scBHf6YAR7+xwEf/pgBIP5jASH++gEi/mMBI/76AST/OwEl/zsBJv8nASf/CAEo/ycBKf8IASr/JwEr
/wgBLP8nAS3/CAEu/ycBL/8IATD/JwEx/wgBMv77ATP++QE0/oUBNf76ATb+hQE3/o8BOP58ATn+jwE6/nwBO/6PATz+fAE9/scBPv6YAT/+YwFA/voBQf6F
AUL++gFD/m8BZv8NAWf/HQFo/w0Baf77AWr/CQFr/vcBbP8FAW3++AFu/wcBb/75AXD/BQFx/vcBcv79AXP/AAF0/v0Bdf8AAXb/DgF3/v0BeP8OAXn+/QF6
/w4Be/79AXz/FwF9/v0Bfv8XAX/+/QGA/xcBgf79AYL/FwGD/voBhP7HAYX+mAGG/mMBh/76AYj++wGJ/vkBiv77AYv++QGM/vsBjf75AY7++wGP/vkBkP6P
AZH+fAGS/xMBk/8VAZT/KAGV/oUBlv76AZf+hQGY/voAvQAkAEMAKQAdACsAGAAtADIALgAhAC//6QAwABYAMQAdADL/2QA0/+YANQAkADYAHgA3/6gAOP/V
ADn/mwA6/80AOwAeADz/lABEACcARf/aAEj/ywBJ/8AASgAnAEsAFgBNAEYATv/oAFL/4gBU/5AAVgAjAFf/ugBY/8sAWf+kAFr/zABbACoAa/98AHr/fQCA
AEMAgQBDAIIAQwCDAEMAhABDAIUAQwCGAEMAkP8TAJEAHQCS/9kAk//ZAJT/2QCV/9kAlv/ZAJj/2QCZ/9UAmv/VAJv/1QCc/9UAnf+UAKAAJwChACcAogAn
AKMAJwCkACcApQAnAKYAJwCo/8sAqf/LAKr/ywCr/8sAsv/iALP/4gC0/+IAtf/iALb/4gC4/+IAuf/LALr/ywC7/8sAvP/LAMAAQwDBACcAwgBDAMMAJwDE
AEMAxQAnAND/EwDT/8sA1f/LANf/ywDZ/8sA2//LAN0AJwDfACcA4QAnAOMAJwDkABgA5gAeAOf/ZgD0ADIA9QBcAPYAIQD3/+gA+P/oAPn/6QD7/+kA/f/p
AP//6QEB/2sBAv/QAQMAHQEFAB0BBwAdAQn/jgEK/9kBC//iAQz/2QEN/+IBDv/ZAQ//4gEQ/9kBEf/iARIAJAEUACQBFgAkARgAHgEZACMBGgAeARsAIwEc
AB4BHQAjAR4AHgEfACMBIP+oASH/ugEi/6gBI/+6AST/tAEl/+YBJv/VASf/ywEo/9UBKf/LASr/1QEr/8sBLP/VAS3/ywEu/9UBL//LATD/1QEx/8sBMv/N
ATP/zAE0/5QBNv+UAT0AHgE+ACMBP/+oAUD/ugFB/5QBQwBcAWgAGAFpABYBagAhAWv/6AFs/+kBbv/rAXD/6QFyABYBdAAWAXYAHQF4AB0BegAdAXwAJAF+
ACQBgAAkAYIAJAGEAB4BhQAjAYb/qAGH/7oBiP/NAYn/zAGK/80Bi//MAYz/zQGN/8wBjv/NAY//zAGU/8sBlf+UAZf/lAEqACT/awAl/7oAJv/EACf/twAo
/7sAKf/CACr/xwAr/7wALP+/AC3/XwAu/8kAL/++ADD/pgAx/8IAMv/AADP/wQA0/9UANf/LADb/2AA3/9AAOP/GADn/wwA6/9MAO/+wADz/swA9/8wARP+v
AEX/rABG/50AR/9lAEj/tQBJ/4wASv+yAEv/vwBM/5YATf9fAE7/rABP/6cAUP+mAFH/qABS/6oAU/+pAFT/1QBV/6gAVv+FAFf/6wBY/7AAWf/SAFr/wgBb
/40AXP/EAF3/xwBr/8YAev/GAID/awCB/2sAgv9rAIP/awCE/2sAhf9rAIb/awCH/8QAiP+7AIn/uwCK/7sAi/+7AIz/vgCN/78Ajv/EAI//yACQ/ywAkf/C
AJL/wACT/8AAlP/AAJX/wACW/8AAmP/AAJn/xgCa/8YAm//GAJz/xgCd/7MAnv+1AJ//rQCg/68Aof+vAKL/rwCj/68ApP+vAKX/rwCm/68Ap/+dAKj/tQCp
/7UAqv+1AKv/tQCs/5IArf+WAK7/wACv/8wAsP9zALH/qACy/6oAs/+qALT/qgC1/6oAtv+qALj/qgC5/7AAuv+wALv/sAC8/7AAvf/EAL7/qgC//8QAwP9r
AMH/rwDC/2sAw/+vAMT/awDF/68Axv/EAMf/nQDI/8QAyf+dAMr/xADL/50AzP/EAM3/nQDO/7cAz/9lAND/LADR/28A0v+7ANP/tQDU/7sA1f+1ANb/uwDX
/7UA2P+7ANn/tQDa/7sA2/+1ANz/xwDd/7IA3v/HAN//sgDg/8cA4f+yAOL/xwDj/7IA5P+8AOX/twDm/+wA5/8fAOj/xQDp/8YA6v/KAOv/4ADs/7kA7f+h
AO7/vwDv/5YA8P+/APH/lgDy/78A8/+WAPT/XwD1/3kA9v/JAPf/rAD4/6wA+f++APr/pwD7/74A/P+nAP3/vgD+/6cA//++AQD/pwEB/tIBAv8bAQP/wgEE
/6gBBf/CAQb/qAEH/8IBCP+oAQn/TAEK/8ABC/+qAQz/wAEN/6oBDv/AAQ//qgEQ/8ABEf+qARL/ywET/6gBFP/LARX/qAEW/8sBF/+oARj/2AEZ/4UBGv/Y
ARv/hQEc/9gBHf+FAR7/2AEf/4UBIP/QASH/6wEi/9ABI//rAST/xwEm/8YBJ/+wASj/xgEp/7ABKv/GASv/sAEs/8YBLf+wAS7/xgEv/7ABMP/GATH/sAEy
/9MBM//CATT/swE1/8QBNv+zATf/zAE4/8cBOf/MATr/xwE7/8wBPP/HAT3/2AE+/4UBP//QAUD/6wFB/7MBQv/EAUP/cAFm/7cBZ/9lAWj/vAFp/78Bav/J
AWv/rAFs/74Bbf+nAW7/wAFv/6gBcP++AXH/pwFy/6YBc/+mAXT/pgF1/6YBdv/CAXf/qAF4/8IBef+oAXr/wgF7/6gBfP/LAX3/qAF+/8sBf/+oAYD/ywGB
/6gBgv/LAYP/pAGE/9gBhf+FAYb/0AGH/+sBiP/TAYn/wgGK/9MBi//CAYz/0wGN/8IBjv/TAY//wgGQ/8wBkf/HAZL/tQGT/7sBlP+1AZX/swGW/8QBl/+z
AZj/xACxACT/0wAqABYALP/hAC//6gAw/+QANAAZADb/2gA3/8IAOf/PADr/6AA7/6kAPP+tAD3/yQBE/9YARf/aAEkAHQBK/9UAS//jAEz/3gBN/4gATv/e
AE//3gBQ/+MAUf/gAFP/3wBV/+AAVv+0AFj/6ABZ/9cAWv/jAFv/rwBc/+AAXf+/AGv/sAB6/7wAgP/TAIH/0wCC/9MAg//TAIT/0wCF/9MAhv/TAI3/4QCO
/+kAkP/WAJ3/rQCg/9YAof/WAKL/1gCj/9YApP/WAKX/1gCm/9YArP/hAK3/5ACu/+wAsf/gALn/6AC6/+gAu//oALz/6AC9/+AAvv/rAL//4ADA/9MAwf/W
AML/0wDD/9YAxP/TAMX/1gDQ/9YA3AAWAN3/1QDeABYA3//VAOAAFgDh/9UA4gAWAOP/1QDn/0kA6v/pAOz/5ADt/+MA7v/hAO//3gDw/+EA8f/fAPL/4QDz
/94A9f+mAPf/3gD4/94A+f/qAPr/3gD7/+oA/P/eAP3/6gD+/94A///qAQD/3gEB/1wBAv97AQT/4AEG/+ABCP/gAQn/vQET/+ABFf/gARf/4AEY/9oBGf+0
ARr/2gEb/7QBHP/aAR3/tAEe/9oBH/+0ASD/wgEi/8IBJQAjASf/6AEp/+gBK//oAS3/6AEv/+gBMf/oATL/6AEz/+MBNP+tATX/4AE2/60BN//JATj/vwE5
/8kBOv+/ATv/yQE8/78BPf/aAT7/tAE//8IBQf+tAUL/4AFD/5wBaf/jAWv/3gFs/+oBbf/eAXD/6gFx/94Bcv/kAXP/4wF0/+QBdf/jAXf/4AF5/+ABe//g
AX3/4AF//+ABgf/gAYP/3AGE/9oBhf+0AYb/wgGI/+gBif/jAYr/6AGL/+MBjP/oAY3/4wGO/+gBj//jAZD/yQGR/78Blf+tAZb/4AGX/60BmP/gAGcAJgAh
ACgAFAApACEAKgAiACsAHgAtACEALgAYADEAIQA0ACMANQAgADf/wwA5/8IAOv/kADv/2QA8/4gAPf/kAEkAHQBZ/8gAWv/jAFz/6gBd/+QAa/+mAHr/sgCH
ACEAiAAUAIkAFACKABQAiwAUAJD/1gCRACEAnf+IAL3/6gC//+oAxgAhAMgAIQDKACEAzAAhAND/1gDSABQA1AAUANYAFADYABQA2gAUANwAIgDeACIA4AAi
AOIAIgDkAB4A5gAhAOf/ZwD0ACEA9gAYAQH/agEC/64BAwAhAQUAIQEHACEBCf+hARIAIAEUACABFgAgASD/wwEi/8MBJQArATL/5AEz/+MBNP+IATX/6gE2
/4gBN//kATj/5AE5/+QBOv/kATv/5AE8/+QBP//DAUH/iAFC/+oBaAAeAWoAGAF2ACEBeAAhAXoAIQF8ACABfgAgAYAAIAGCACABhv/DAYj/5AGJ/+MBiv/k
AYv/4wGM/+QBjf/jAY7/5AGP/+MBkP/kAZH/5AGTABQBlf+IAZb/6gGX/4gBmP/qAJgAJAA1AC0APAAv/+YAN/9sADj/7AA5/5AAOv/AADz/cABEAB8ARf/V
AEj/5wBJ/84ASgAbAEz/7ABNACAATv/hAE//5QBU/6gAVgAZAFf/swBY/9wAWf+LAFr/zABbACIAXP/PAGv/cgB6/vkAgAA1AIEANQCCADUAgwA1AIQANQCF
ADUAhgA1AJD/iQCZ/+wAmv/sAJv/7ACc/+wAnf9wAJ7/5gCgAB8AoQAfAKIAHwCjAB8ApAAfAKUAHwCmAB8AqP/nAKn/5wCq/+cAq//nAKz/7ACv/+wAsAAX
ALn/3AC6/9wAu//cALz/3AC9/88Av//PAMAANQDBAB8AwgA1AMMAHwDEADUAxQAfAND/iQDT/+cA1f/nANf/5wDZ/+cA2//nAN0AGwDfABsA4QAbAOMAGwDm
ABgA5/9dAO//7ADz/+wA9AA8APUAMwD3/+EA+P/hAPn/5gD6/+UA+//mAPz/5QD9/+YA/v/lAP//5gEA/+UBAf96AQL/2AEJ/4oBGQAZARsAGQEdABkBHwAZ
ASD/bAEh/7MBIv9sASP/swEk/8kBJv/sASf/3AEo/+wBKf/cASr/7AEr/9wBLP/sAS3/3AEu/+wBL//cATD/7AEx/9wBMv/AATP/zAE0/3ABNf/PATb/cAE+
ABkBP/9sAUD/swFB/3ABQv/PAUMAMwFr/+EBbP/mAW3/5QFu/+kBb//mAXD/5gFx/+YBg//rAYUAGQGG/2wBh/+zAYj/wAGJ/8wBiv/AAYv/zAGM/8ABjf/M
AY7/wAGP/8wBlP/nAZX/cAGW/88Bl/9wAZj/zwACAAkAJAA9AAAARABdABoAawBrADQAegB6ADUAgACWADYAmAC2AE0AuAEOAGwBQwFDAMMBkgGSAMQAAS0A
AAQAAABmANYFEAm+CgAKUgoAClIKAApSCtALFgrQCxYK0AsWCtALFgtcC84LXA7IEyIVrBX2FkgV9hZIFfYWSBX2FkgWnhtMFfYf+iSkJQYlaCX+JWgmXCai
JlwmoiZcJqIK0AsWC1wVrCVoJf4m+Cc+J4gnzigQKF4orCj+KKwpXCisKqIr7CwqK+wsKixsLMYsbCzGLGwsxgoAClIKAApSCgAKUgoAClIK0AsWC1wVrCSk
JQYkpCUGJKQlBiSkJQYmXCaiKBAJviVoJf4laCX+AQ4AJP+3ACX/2AAn/9EAKP/YACn/1AAr/9kALP/CAC3/5QAu/9MAL//QADD/xQAx/9QAMv/rADP/1AA1
/9wANv+2ADf/iwA4/+QAOf+oADr/wgA7/4QAPP93AD3/ogBE/7QARf/AAEb/4QBH/9cASP/iAEr/sgBL/84ATP/MAE3/XwBO/8UAT//EAFD/xABR/8EAU/++
AFT/4gBV/8EAVv+SAFf/zgBY/8kAWf+tAFr/wwBb/4gAXP+8AF3/mABr/44Aev+RAID/twCB/7cAgv+3AIP/twCE/7cAhf+3AIb/twCI/9gAif/YAIr/2ACL
/9gAjP/rAI3/wgCO/9QAkP+7AJH/1ACS/+sAk//rAJT/6wCV/+sAlv/rAJj/6wCZ/+QAmv/kAJv/5ACc/+QAnf93AJ7/5QCf/88AoP+0AKH/tACi/7QAo/+0
AKT/tACl/7QApv+0AKf/4QCo/+IAqf/iAKr/4gCr/+IArP/DAK3/xwCu/8oAr//VALD/2wCx/8EAuf/JALr/yQC7/8kAvP/JAL3/vAC+/9UAv/+8AMD/twDB
/7QAwv+3AMP/tADE/7cAxf+0AMf/4QDJ/+EAy//hAM3/4QDO/9EAz//XAND/uwDR/9cA0v/YANP/4gDU/9gA1f/iANb/2ADX/+IA2P/YANn/4gDa/9gA2//i
AN3/sgDf/7IA4f+yAOP/sgDk/9kA5f/UAOf/KwDo/90A6f/TAOr/2ADr/9EA7P/QAO3/wwDu/8IA7//MAPD/wgDx/8IA8v/CAPP/zAD0/+UA9f+AAPb/0wD3
/8UA+P/FAPn/0AD6/8QA+//QAPz/xAD9/9AA/v/EAP//0AEA/8QBAf9BAQL/XgED/9QBBP/BAQX/1AEG/8EBB//UAQj/wQEJ/68BCv/rAQz/6wEO/+sBEP/r
ARL/3AET/8EBFP/cARX/wQEW/9wBF//BARj/tgEZ/5IBGv+2ARv/kgEc/7YBHf+SAR7/tgEf/5IBIP+LASH/zgEi/4sBI//OAST/2AEm/+QBJ//JASj/5AEp
/8kBKv/kASv/yQEs/+QBLf/JAS7/5AEv/8kBMP/kATH/yQEy/8IBM//DATT/dwE1/7wBNv93ATf/ogE4/5gBOf+iATr/mAE7/6IBPP+YAT3/tgE+/5IBP/+L
AUD/zgFB/3cBQv+8AUP/dwFm/9EBZ//XAWj/2QFp/84Bav/TAWv/xQFs/9ABbf/EAXD/0AFx/8QBcv/FAXP/xAF0/8UBdf/EAXb/1AF3/8EBeP/UAXn/wQF6
/9QBe//BAXz/3AF9/8EBfv/cAX//wQGA/9wBgf/BAYL/3AGD/70BhP+2AYX/kgGG/4sBh//OAYj/wgGJ/8MBiv/CAYv/wwGM/8IBjf/DAY7/wgGP/8MBkP+i
AZH/mAGS/9YBk//YAZT/4gGV/3cBlv+8AZf/dwGY/7wBKwAkATsAJQERACYA+AAnAQ0AKAEOACkBEgAqAPYAKwESACwA+QAtASwALgEMAC8BDwAwARMAMQES
ADIA3wAzARQANAD2ADUBFAA2AR0ANwEPADgA/gA5AQMAOgDzADsBGQA8ARIAPQEVAEQBEgBFAP0ARgDuAEcBCQBIAN4ASQDJAEoBHgBLAQIATAEFAE0BMwBO
AQQATwD8AFAA9gBRAP0AUgDcAFMA/ABUAMsAVQD9AFYBKwBXAOcAWADzAFkBEgBaAPMAWwEgAFwBBwBdARAAawDEAHoA2wCAATsAgQE7AIIBOwCDATsAhAE7
AIUBOwCGATsAhwD4AIgBDgCJAQ4AigEOAIsBDgCMAPsAjQD5AI4A/gCPAQAAkAA5AJEBEgCSAN8AkwDfAJQA3wCVAN8AlgDfAJgA3wCZAP4AmgD+AJsA/gCc
AP4AnQESAJ4BDgCfAP0AoAESAKEBEgCiARIAowESAKQBEgClARIApgESAKcA7gCoAN4AqQDeAKoA3gCrAN4ArAEXAK0A5wCuARUArwE2ALABEACxAP0AsgDc
ALMA3AC0ANwAtQDcALYA3AC4ANwAuQDzALoA8wC7APMAvADzAL0BBwC+AQkAvwEHAMABOwDBARIAwgE7AMMBEgDEATsAxQESAMYA+ADHAO4AyAD4AMkA7gDK
APgAywDuAMwA+ADNAO4AzgENAM8BCQDQADkA0QEKANIBDgDTAN4A1AEOANUA3gDWAQ4A1wDeANgBDgDZAN4A2gEOANsA3gDcAPYA3QEeAN4A9gDfAR4A4AD2
AOEBHgDiAPYA4wEeAOQBEgDlAPwA5gE1AOcAgADoAP8A6QEZAOoBBADrASMA7AD2AO0BDADuAPkA7wEFAPAA+QDxAOQA8gD5APMBBQD0ASwA9QFIAPYBDAD3
AQQA+AEEAPkBDwD6APwA+wEPAPwA/AD9AQ8A/gD8AP8BDwEAAPwBAQBnAQIAzQEDARIBBAD9AQUBEgEGAP0BBwESAQgA/QEJAKUBCgDfAQsA3AEMAN8BDQDc
AQ4A3wEPANwBEADfAREA3AESARQBEwD9ARQBFAEVAP0BFgEUARcA/QEYAR0BGQErARoBHQEbASsBHAEdAR0BKwEeAR0BHwErASABDwEhAOcBIgEPASMA5wEk
AQkBJQD0ASYA/gEnAPMBKAD+ASkA8wEqAP4BKwDzASwA/gEtAPMBLgD+AS8A8wEwAP4BMQDzATIA8wEzAPMBNAESATUBBwE2ARIBNwEVATgBEAE5ARUBOgEQ
ATsBFQE8ARABPQEdAT4BKwE/AQ8BQADnAUEBEgFCAQcBQwFIAWYBDQFnAQkBaAESAWkBAgFqAQwBawEEAWwBDwFtAPwBbgETAW8BAQFwAQ8BcQD9AXIBEwFz
APYBdAETAXUA9gF2ARIBdwD9AXgBEgF5AP0BegESAXsA/QF8ARQBfQD9AX4BFAF/AP0BgAEUAYEA/QGCARQBgwD7AYQBHQGFASsBhgEPAYcA5wGIAPMBiQDz
AYoA8wGLAPMBjADzAY0A8wGOAPMBjwDzAZABFQGRARABkgEIAZMBDgGUAN4BlQESAZYBBwGXARIBmAEHABAAOf/kAEn/5gBNABcAWwAiAGv/0QB6/9gArwAq
AOYALQDn/28A6wAiAPH/6QD1ACwBAf+DAQL/2gEJ/5sBQwAsABQARf/qAE0AGQBr/9cAev/eAIz/5wCO/+sArf/eAK8ALgCw/+AA0f/cAOYAJwDn/2oA6wAo
AOz/4gDx/9cA9QAtAQH/EQEC/5EBCf+UAUMALQAfACUAHQAzACEAOQA3ADsALABFABUASf/bAE3/UQBUABgAWQBCAHoAIACeABkArAAnAK3/2QCuAEYArwB/
ALD/uwDR/7kA5gBoAOf/swDpAFkA6wB4AO0ANgDx/6kA9f+iAQH/IwEC/1sBCf+rASQATQElAB4BQ/8cAW4AKAARADn/6ABN/+sAVP/eAGv/vwB6/8kArf/f
AK8ALwDl/+wA5gAuAOf/ewDpABYA6wAWAPH/2AEB/3QBAv+/AQn/mwGD/+sAEQAlABQASf/oAFkAIgBr/9oArf/sAK4AKQCvAE8A5gBMAOf/lADpADQA6wA7
AO0AGADx/+EBAf+IAQL/wgEJ/6cBJQAgABwAJQAWADkAMwA7ACUASf+tAE3/jgBZADMAngAcAJ//3wCsAEUArf/sAK4ALwCvAHUAsP/IANH/xgDmAFIA5/+k
AOkATwDrAGsA7QAzAPH/hAD1/7QBAf8fAQL/ZQEJ/6sBJABHAUP/kwFuACQBkv/oAL4AJABTACkAIAArABsALQA1AC4AHgAwAC4AMQAgADL/4wA1ACIANgAq
ADf/xwA4/+gAOf+3ADr/4gA7ADIAPP+nAEQAKABF/+YARv/nAEj/3wBJ/+YASgBKAEsAFQBNAEcAUv/eAFT/ywBWAC8AV//gAFj/1gBZ/8UAWv/nAFsAPABd
ABoAa/+pAHr/sgCAAFMAgQBTAIIAUwCDAFMAhABTAIUAUwCGAFMAkP+CAJEAIACS/+MAk//jAJT/4wCV/+MAlv/jAJj/4wCZ/+gAmv/oAJv/6ACc/+gAnf+n
AKAAKAChACgAogAoAKMAKACkACgApQAoAKYAKACn/+cAqP/fAKn/3wCq/98Aq//fALAAFACy/94As//eALT/3gC1/94Atv/eALj/3gC5/9YAuv/WALv/1gC8
/9YAwABTAMEAKADCAFMAwwAoAMQAUwDFACgAx//nAMn/5wDL/+cAzf/nAND/ggDT/98A1f/fANf/3wDZ/98A2//fAN0ASgDfAEoA4QBKAOMASgDkABsA5gAt
AOf/dgD0ADUA9QBcAPYAHgEB/0EBAv/aAQMAIAEFACABBwAgAQn/lQEK/+MBC//eAQz/4wEN/94BDv/jAQ//3gEQ/+MBEf/eARIAIgEUACIBFgAiARgAKgEZ
AC8BGgAqARsALwEcACoBHQAvAR4AKgEfAC8BIP/HASH/4AEi/8cBI//gAST/zgEm/+gBJ//WASj/6AEp/9YBKv/oASv/1gEs/+gBLf/WAS7/6AEv/9YBMP/o
ATH/1gEy/+IBM//nATT/pwE2/6cBOAAaAToAGgE8ABoBPQAqAT4ALwE//8cBQP/gAUH/pwFDAFwBaAAbAWkAFQFqAB4BbwAUAXEAbwFyAC4BdAAuAXYAIAF4
ACABegAgAXwAIgF+ACIBgAAiAYIAIgGDAGsBhAAqAYUALwGG/8cBh//gAYj/4gGJ/+cBiv/iAYv/5wGM/+IBjf/nAY7/4gGP/+cBkQAaAZT/3wGV/6cBl/+n
ARYAJABTACUAyQAmADMAJwC+ACgArwApAMoAKgA/ACsAzgAsAIcALQA0AC4ArgAvANwAMABaADEAygAyAD4AMwDCADQAYgA1ALcANgCnADcBAgA4AJ8AOQD1
ADoA0gA7AOkAPAEjAD0A0ABEAFEARQDGAEgAXABJAHUASgBjAEsAwgBMANAATQBTAE4AxwBPAMAAUACEAFEAqgBTALIAVABzAFUAqgBWAE4AVwBmAFgAlgBZ
AOEAWgDcAFsAjQBcAL8AXQDIAGsAugB6AK4AgABTAIEAUwCCAFMAgwBTAIQAUwCFAFMAhgBTAIcAMwCIAK8AiQCvAIoArwCLAK8AjACvAI0AhwCOAN8AjwEl
AJD/vACRAMoAkgA+AJMAPgCUAD4AlQA+AJYAPgCYAD4AmQCfAJoAnwCbAJ8AnACfAJ0BIwCeAPAAnwB/AKAAUQChAFEAogBRAKMAUQCkAFEApQBRAKYAUQCo
AFwAqQBcAKoAXACrAFwArAEbAK0AfACuANEArwEtALAAYgCxAKoAuQCWALoAlgC7AJYAvACWAL0AvwC+AN4AvwC/AMAAUwDBAFEAwgBTAMMAUQDEAFMAxQBR
AMYAMwDIADMAygAzAMwAMwDOAL4A0P+8ANEAYQDSAK8A0wBcANQArwDVAFwA1gCvANcAXADYAK8A2QBcANoArwDbAFwA3AA/AN0AYwDeAD8A3wBjAOAAPwDh
AGMA4gA/AOMAYwDkAM4A5QDWAOYA9gDnAGMA6ADxAOkBAQDqARAA6wEOAOwAvgDtAPkA7gCHAO8A0ADwAIcA8gCHAPMA0AD0ADQA9QBuAPYArgD3AMcA+ADH
APkA3AD6AMAA+wDcAPwAwAD9ANwA/gDAAP8A3AEAAMABAf/SAQIAFwEDAMoBBACqAQUAygEGAKoBBwDKAQgAqgEJAIcBCgA+AQwAPgEOAD4BEAA+ARIAtwET
AKoBFAC3ARUAqgEWALcBFwCqARgApwEZAE4BGgCnARsATgEcAKcBHQBOAR4ApwEfAE4BIAECASEAZgEiAQIBIwBmASQBAgElAGgBJgCfAScAlgEoAJ8BKQCW
ASoAnwErAJYBLACfAS0AlgEuAJ8BLwCWATAAnwExAJYBMgDSATMA3AE0ASMBNQC/ATYBIwE3ANABOADIATkA0AE6AMgBOwDQATwAyAE9AKcBPgBOAT8BAgFA
AGYBQQEjAUIAvwFDAGUBZgC+AWgAzgFpAMIBagCuAWsAxwFsANwBbQDAAW4A+QFvAPsBcADcAXEAwAFyAFoBcwCEAXQAWgF1AIQBdgDKAXcAqgF4AMoBeQCq
AXoAygF7AKoBfAC3AX0AqgF+ALcBfwCqAYAAtwGBAKoBggC3AYMApwGEAKcBhQBOAYYBAgGHAGYBiADSAYkA3AGKANIBiwDcAYwA0gGNANwBjgDSAY8A3AGQ
ANABkQDIAZIAiQGTAK8BlABcAZUBIwGWAL8BlwEjAZgAvwCiACT/vAAlAB4AJwAcACgAGwApAB4AKwAdACwAFgAt/9EALgAlAC8AIQAxAB4AMwAZADQAHgA1
ACAANwBHADgAIAA5ACwAOgAeADsAJwA8AE8APQAlAET/6ABLACEATf+YAFQAHQBW/7cAWQAsAFoAHgBcABQAgP+8AIH/vACC/7wAg/+8AIT/vACF/7wAhv+8
AIgAGwCJABsAigAbAIsAGwCMABYAjQAWAJD/6wCRAB4AmQAgAJoAIACbACAAnAAgAJ0ATwCeACIAoP/oAKH/6ACi/+gAo//oAKT/6ACl/+gApv/oAKwARgCu
ADMArwCGAL0AFAC+ABcAvwAUAMD/vADB/+gAwv+8AMP/6ADE/7wAxf/oAM4AHADQ/+sA0gAbANQAGwDWABsA2AAbANoAGwDkAB0A5QAiAOYAUgDn/6QA6QA/
AOsAWQDsABoA7QAoAO4AFgDwABYA8f/gAPIAFgD0/9EA9f+7APYAJQD5ACEA+wAhAP0AIQD/ACEBAf9FAQL/fAEDAB4BBQAeAQcAHgEJ/7UBEgAgARQAIAEW
ACABGf+3ARv/twEd/7cBH/+3ASAARwEiAEcBJAA/ASUAKAEmACABKAAgASoAIAEsACABLgAgATAAIAEyAB4BMwAeATQATwE1ABQBNgBPATcAJQE5ACUBOwAl
AT7/twE/AEcBQQBPAUIAFAFD/5QBZgAcAWgAHQFpACEBagAlAWwAIQFuACcBbwAVAXAAIQF2AB4BeAAeAXoAHgF8ACABfgAgAYAAIAGCACABhf+3AYYARwGI
AB4BiQAeAYoAHgGLAB4BjAAeAY0AHgGOAB4BjwAeAZAAJQGTABsBlQBPAZYAFAGXAE8BmAAUABIAOf+2ADsAMQBF/+MASf/iAE0ATgBU/8sAWf/GAFsAPABr
/6oAev+zAOYAKQDn/3IA9QBkAQH/QgEC/9oBCf+SAST/xwFDAGQAFAA0ABgAO//gAEkAFgBN/7gAW//UAGv/zQB6/+UArf/jAK8AMgDmACwA5/9vAOsAGQDx
/+EA9f+7AQH/bgEC/6oBCf+aASQAFgElADUBQ/+0ABUAJQAZADQAFQA5/+kATf/sAFMAHwBr/8UAev/aAIwAFgCfABYArwBLAL4AHQDmACwA5/9xAOgAFADq
ABcA6wAlAQH/bwEC/6wBCf+sASUAMAGSABgBKwAk/4QAJf+4ACb/wgAn/70AKP/CACn/wgAq/8QAK//AACz/oQAt/6oALv+7AC//uAAw/5YAMf/CADL/tgAz
/74ANP/IADX/vQA2/6QAN/+pADj/wgA5/6EAOv+wADv/kAA8/6EAPf+bAET/lABF/6kARv+pAEf/oQBI/7EASf/GAEr/kgBL/60ATP+nAE3/aABO/6sAT/+n
AFD/pwBR/60AUv+2AFP/qwBU/7cAVf+tAFb/bwBX/7wAWP+yAFn/qQBa/68AW/+EAFz/qgBd/48Aa/99AHr/lQCA/4QAgf+EAIL/hACD/4QAhP+EAIX/hACG
/4QAh//CAIj/wgCJ/8IAiv/CAIv/wgCM/60Ajf+hAI7/pwCP/68AkP99AJH/wgCS/7YAk/+2AJT/tgCV/7YAlv+2AJj/tgCZ/8IAmv/CAJv/wgCc/8IAnf+h
AJ7/xgCf/60AoP+UAKH/lACi/5QAo/+UAKT/lACl/5QApv+UAKf/qQCo/7EAqf+xAKr/sQCr/7EArP+nAK3/kwCu/7MAr//iALD/ogCx/60Asv+2ALP/tgC0
/7YAtf+2ALb/tgC4/7YAuf+yALr/sgC7/7IAvP+yAL3/qgC+/7cAv/+qAMD/hADB/5QAwv+EAMP/lADE/4QAxf+UAMb/wgDH/6kAyP/CAMn/qQDK/8IAy/+p
AMz/wgDN/6kAzv+9AM//oQDQ/30A0f+eANL/wgDT/7EA1P/CANX/sQDW/8IA1/+xANj/wgDZ/7EA2v/CANv/sQDc/8QA3f+SAN7/xADf/5IA4P/EAOH/kgDi
/8QA4/+SAOT/wADl/7gA5v/cAOf/HwDo/7EA6f+9AOr/rgDr/8kA7P+nAO3/rADu/6EA7/+nAPD/oQDx/5EA8v+hAPP/pwD0/6oA9f9rAPb/uwD3/6sA+P+r
APn/uAD6/6cA+/+4APz/pwD9/7gA/v+nAP//uAEA/6cBAf8eAQL/WgED/8IBBP+tAQX/wgEG/60BB//CAQj/rQEJ/4EBCv+2AQv/tgEM/7YBDf+2AQ7/tgEP
/7YBEP+2ARH/tgES/70BE/+tART/vQEV/60BFv+9ARf/rQEY/6QBGf9vARr/pAEb/28BHP+kAR3/bwEe/6QBH/9vASD/qQEh/7wBIv+pASP/vAEk/8YBJf/l
ASb/wgEn/7IBKP/CASn/sgEq/8IBK/+yASz/wgEt/7IBLv/CAS//sgEw/8IBMf+yATL/sAEz/68BNP+hATX/qgE2/6EBN/+bATj/jwE5/5sBOv+PATv/mwE8
/48BPf+kAT7/bwE//6kBQP+8AUH/oQFC/6oBQ/9kAWb/vQFn/6EBaP/AAWn/rQFq/7sBa/+rAWz/uAFt/6cBbv/BAW//twFw/7gBcf+nAXL/lgFz/6cBdP+W
AXX/pwF2/8IBd/+tAXj/wgF5/60Bev/CAXv/rQF8/70Bff+tAX7/vQF//60BgP+9AYH/rQGC/70Bg/+pAYT/pAGF/28Bhv+pAYf/vAGI/7ABif+vAYr/sAGL
/68BjP+wAY3/rwGO/7ABj/+vAZD/mwGR/48Bkv+zAZP/wgGU/7EBlf+hAZb/qgGX/6EBmP+qASsAJP99ACX/nwAm/5EAJ/+qACj/qQAp/60AKv+SACv/uQAs
/5QALf+MAC7/pQAv/4kAMP9zADH/rQAy/4QAM/+SADT/lgA1/60ANv+OADf/dQA4/5MAOf9vADr/eQA7/3YAPP9rAD3/ewBE/3MARf93AEb/ewBH/3wASP9/
AEn/iQBK/3MAS/+ZAEz/gQBN/20ATv+BAE//jQBQ/5YAUf+WAFL/ggBT/6UAVP+AAFX/lgBW/2kAV/+BAFj/iABZ/3IAWv90AFv/cABc/3wAXf96AGv/SwB6
/1sAgP99AIH/fQCC/30Ag/99AIT/fQCF/30Ahv99AIf/kQCI/6kAif+pAIr/qQCL/6kAjP+NAI3/lACO/6EAj/+fAJD/QQCR/60Akv+EAJP/hACU/4QAlf+E
AJb/hACY/4QAmf+TAJr/kwCb/5MAnP+TAJ3/awCe/6EAn/+XAKD/cwCh/3MAov9zAKP/cwCk/3MApf9zAKb/cwCn/3sAqP9/AKn/fwCq/38Aq/9/AKz/fQCt
/3oArv+NAK//zACw/30Asf+WALL/ggCz/4IAtP+CALX/ggC2/4IAuP+CALn/iAC6/4gAu/+IALz/iAC9/3wAvv+lAL//fADA/30Awf9zAML/fQDD/3MAxP99
AMX/cwDG/5EAx/97AMj/kQDJ/3sAyv+RAMv/ewDM/5EAzf97AM7/qgDP/3wA0P9BANH/egDS/6kA0/9/ANT/qQDV/38A1v+pANf/fwDY/6kA2f9/ANr/qQDb
/38A3P+SAN3/cwDe/5IA3/9zAOD/kgDh/3MA4v+SAOP/cwDk/7kA5f+IAOb/rQDn/vIA6P+FAOn/lADq/38A6/+mAOz/dwDt/3sA7v+UAO//gQDw/5QA8f94
APL/lADz/4EA9P+MAPX/jAD2/6UA9/+BAPj/gQD5/4kA+v+NAPv/iQD8/40A/f+JAP7/jQD//4kBAP+NAQH+8AEC/y0BA/+tAQT/lgEF/60BBv+WAQf/rQEI
/5YBCf9fAQr/hAEL/4IBDP+EAQ3/ggEO/4QBD/+CARD/hAER/4IBEv+tARP/lgEU/60BFf+WARb/rQEX/5YBGP+OARn/aQEa/44BG/9pARz/jgEd/2kBHv+O
AR//aQEg/3UBIf+BASL/dQEj/4EBJP+MASX/sQEm/5MBJ/+IASj/kwEp/4gBKv+TASv/iAEs/5MBLf+IAS7/kwEv/4gBMP+TATH/iAEy/3kBM/90ATT/awE1
/3wBNv9rATf/ewE4/3oBOf97ATr/egE7/3sBPP96AT3/jgE+/2kBP/91AUD/gQFB/2sBQv98AUP/gQFm/6oBZ/98AWj/uQFp/5kBav+lAWv/gQFs/4kBbf+N
AW7/oAFv/60BcP+JAXH/jgFy/3MBc/+WAXT/cwF1/5YBdv+tAXf/lgF4/60Bef+WAXr/rQF7/5YBfP+tAX3/lgF+/60Bf/+WAYD/rQGB/5YBgv+tAYP/lAGE
/44Bhf9pAYb/dQGH/4EBiP95AYn/dAGK/3kBi/90AYz/eQGN/3QBjv95AY//dAGQ/3sBkf96AZL/mQGT/6kBlP9/AZX/awGW/3wBl/9rAZj/fAEqACT/nQAl
/78AJv+uACf/ywAo/8YAKf/LACr/rwAr/8sALP+wAC3/sAAu/8QAL/+mADD/lAAx/8sAMv+hADP/ugA0/7MANf/LADb/rwA3/44AOP+xADn/hwA6/5sAO/+Y
ADz/hQA9/5sARP+WAEX/lgBG/5kAR/+cAEj/nABJ/7EASv+XAEv/tABM/6MATf+WAE7/owBP/7IAUP+zAFH/sQBS/58AU/+uAFT/nQBV/7EAVv+NAFf/nwBY
/6YAWf+PAFr/lgBb/5MAXP+gAF3/mgBr/2MAev94AID/nQCB/50Agv+dAIP/nQCE/50Ahf+dAIb/nQCH/64AiP/GAIn/xgCK/8YAi//GAIz/swCN/7AAjv+y
AI//sgCQ/14Akf/LAJL/oQCT/6EAlP+hAJX/oQCW/6EAmP+hAJn/sQCa/7EAm/+xAJz/sQCd/4UAnv+yAJ//uwCg/5YAof+WAKL/lgCj/5YApP+WAKX/lgCm
/5YAp/+ZAKj/nACp/5wAqv+cAKv/nACs/5sArf+hAK7/sgCw/6EAsf+xALL/nwCz/58AtP+fALX/nwC2/58AuP+fALn/pgC6/6YAu/+mALz/pgC9/6AAvv++
AL//oADA/50Awf+WAML/nQDD/5YAxP+dAMX/lgDG/64Ax/+ZAMj/rgDJ/5kAyv+uAMv/mQDM/64Azf+ZAM7/ywDP/5wA0P9eANH/nADS/8YA0/+cANT/xgDV
/5wA1v/GANf/nADY/8YA2f+cANr/xgDb/5wA3P+vAN3/lwDe/68A3/+XAOD/rwDh/5cA4v+vAOP/lwDk/8sA5f+uAOb/1ADn/xkA6P+0AOn/uADq/7YA6//L
AOz/rADt/6AA7v+wAO//owDw/7AA8f+cAPL/sADz/6MA9P+wAPX/uQD2/8QA9/+jAPj/owD5/6YA+v+yAPv/pgD8/7IA/f+mAP7/sgD//6YBAP+yAQH/DQEC
/08BA//LAQT/sQEF/8sBBv+xAQf/ywEI/7EBCf9NAQr/oQEL/58BDP+hAQ3/nwEO/6EBD/+fARD/oQER/58BEv/LARP/sQEU/8sBFf+xARb/ywEX/7EBGP+v
ARn/jQEa/68BG/+NARz/rwEd/40BHv+vAR//jQEg/44BIf+fASL/jgEj/58BJP+mASX/zgEm/7EBJ/+mASj/sQEp/6YBKv+xASv/pgEs/7EBLf+mAS7/sQEv
/6YBMP+xATH/pgEy/5sBM/+WATT/hQE1/6ABNv+FATf/mwE4/5oBOf+bATr/mgE7/5sBPP+aAT3/rwE+/40BP/+OAUD/nwFB/4UBQv+gAUP/qwFm/8sBZ/+c
AWj/ywFp/7QBav/EAWv/owFs/6YBbf+yAW7/rwFv/74BcP+mAXEAFwFy/5QBc/+zAXT/lAF1/7MBdv/LAXf/sQF4/8sBef+xAXr/ywF7/7EBfP/LAX3/sQF+
/8sBf/+xAYD/ywGB/7EBgv/LAYMAKwGE/68Bhf+NAYb/jgGH/58BiP+bAYn/lgGK/5sBi/+WAYz/mwGN/5YBjv+bAY//lgGQ/5sBkf+aAZL/xQGT/8YBlP+c
AZX/hQGW/6ABl/+FAZj/oAAYAE3/oQBT/+sAW//dAKwAGgCt/9sArgAaAK8AWgCw/+QA0f/hAOX/5wDmADoA5/+GAOkAIADrADsA7P/lAO0AGQDx/8cA9f+/
AQH/OAEC/3QBCf+ZASQAFwElABcBQ/+vABgAJQAUADMAGAA0ABkAOQAZAE3/0gBZABwAngAYAKwAQgCt/+kArgAnAK8AZwDmAE0A5/+cAOkANADrAEoA7QAu
APH/1QD1/+EBAf9XAQL/nQEJ/6wBJAAmASUAIwFuAB4AJQAlABoAMwAZADT/6wA5AEQAOwA6AEUAFwBJ/9UATf+PAFkANACM/+QAjwAcAJ4AKACf/+QArABs
AK3/xgCuADYArwCAALD/1AC+ABkA0f/SAOYAVwDn/7cA6AAUAOkAWgDqADYA6wBhAO0ASwDx/6IA9f+sAQH/MQEC/2gBCf+3ASQAUgFD/3UBbgAvAW8AFAGS
/+wAFwAlABYAMwAaADQAHABJABwATf/DAFv/5ABr/84Aev/dAJ4AGgCt/+oArwA8AOYAKgDn/3EA6wAlAPH/5wD1/9IBAf9/AQL/twEJ/64BJAAcASUAMQFD
/9IBbgAZABEASf/MAE0AHwBU/9wAa//OAHr/2QCt/+EArwAzAOYAMQDn/24A6QAVAOsALADx/9sA9QA0AQH/WwEC/8MBCf+YAUMANAAVAEn/3ABNADEAVP/a
AFsAJQBr/8sAev/WAK3/7ACuABgArwA2ALAALADRACUA5gA1AOf/fADpACAA6wAqAPH/5wD1AEUBAf98AQL/1wEJ/54BQwBFABEANAAtADn/6AA7/8oASQAz
AE3/rgBUABgAW//PAGv/xwB6/9QA5gAdAOf/YgD1/9gBAf9zAQL/mgEJ/5kBJQA5AUP/xQASACUAHABTACQAW//rAGv/xwB6/9MArAAYAK8AQgC+ACwA5QAa
AOYALwDn/3cA6QAYAOsAKQD1ABUBAf9xAQL/oAEJ/6EBJQArABEAMwAUADn/3gBU/+UAWf/fAFv/5ABr/7EAev/DAJ4AFQCvADgAvgAhANH/7ADmABYA5/9g
AQH/ZwEC/4oBCf+cASUAHQAQADn/owA7/+wARf/jAE0AHQBU/98AWf+jAGv/iAB6/2QA5gAVAOf/YwD1ADIBAf9sAQL/uQEJ/5gBJP/iAUMAMgATADT/6wBJ
/8EATQArAFT/wABbABcAa/+4AHr/zwCt/94ArwAzAOYAKwDn/3UA6wAZAPH/2gD1AD8BAf9YAQL/wwEJ/5wBJf/pAUMAPwATADn/rgA7ACsARf/hAEn/5wBN
AEkAVP/hAFn/swBbADcAa/+gAHr/pwCs/+wA5gAVAOf/XgD1AFwBAf8pAQL/ywEJ/5ABJP+3AUMAXAAUADT/5wA5/3MARf/bAEn/yABNAEQAVP9bAFn/agBb
ACcAa/85AHr+nwDmABkA5/9jAPUAWQEB/2oBAv/PAQn/lAEk/2cBJf/RAUMAWQFu/+wAFwAlABsAMwAdADQAJQBJAB8AWf/sAGv/vgB6/8oAngAaAKwAHwCv
ADwAsAAXAL4AFgDmAB4A5/90AOgAFQDrABcBAf9nAQL/rQEJ/7QBJQAoAW4AJAFvABQBkgAXAFEAJQAmACcAGQAoABwAKwAaAC8AHAAzAC8ANQAYADf/5QA5
/+oARQAZAEwAIwBNABQATgAfAE8AFABZ/+QAa//HAHr/wACIABwAiQAcAIoAHACLABwAjABNAI4ANwCPAHkAkP+zAJ4AOACvADAAvgAVAM4AGQDQ/7MA0gAc
ANQAHADWABwA2AAcANoAHADkABoA5QBSAOYAHgDn/2gA6ABQAOoAUgDsADkA7wAjAPMAIwD1ACsA9wAfAPgAHwD5ABwA+gAUAPsAHAD8ABQA/QAcAP4AFAD/
ABwBAAAUAQH/UwEC/6IBCf/gARIAGAEUABgBFgAYASD/5QEi/+UBJQAWAT//5QFDACsBZgAZAWgAGgFrAB8BbAAcAW0AFAFuAJ8BbwCCAXAAHAF8ABgBfgAY
AYAAGAGCABgBhv/lAZIAHgGTABwAUgAlACUAJwAZACgAHgApABQAKwAbAC8AIQAxABQAMwAvADUAGwA3/+cAOf/kAEUAFwBMAB8ATgAeAFf/7ABZ/+MAa/+2
AHr/xACIAB4AiQAeAIoAHgCLAB4AkP+0AJEAFACeAC8ArwAyAL4AGgDOABkA0P+0ANIAHgDUAB4A1gAeANgAHgDaAB4A5AAbAOYAIADn/2kA7wAfAPMAHwD1
ACcA9wAeAPgAHgD5ACEA+wAhAP0AIQD/ACEBAf9QAQL/ogEDABQBBQAUAQcAFAEJ/7YBEgAbARQAGwEWABsBIP/nASH/7AEi/+cBI//sASUAFgE//+cBQP/s
AUMAJwFmABkBaAAbAWsAHgFsACEBbgAoAXAAIQFxAIABdgAUAXgAFAF6ABQBfAAbAX4AGwGAABsBggAbAYMAfAGG/+cBh//sAZIAHgGTAB4ADwA5/9AATQAc
AFT/6wBZ/84AWwAdAGv/pAB6/6oA5gAiAOf/ZgD1ADEBAf9fAQL/uQEJ/5UBJP/pAUMAMQAQACUAFQAzABoANAAcADn/zABZ/9QAa/+rAHr/tADmAB8A5/9t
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
ADoAAAAA/8EAHQAAADH/UP/mAAD/5v+7AAD/1QAkAAAAJwBKABsASwAAAAAAAAAA/9QANQAfACMAFv9+ABgAFQAVAAAAAAAAAAAAAAAXACsAAAAAAAAAAAAA
AAAAAP+CAAAAAAAAAAAAAAAAAAAAGgAcABcAAAAAAAAAAAAAAAAAAAAcAAAAAAAYAAAAGwAbAB0AAAAAAAAAAAAAAFAANf/e/98ARQAv/+H/1v/k/4IAAAAA
/+P/5wAA/94AAAAeACf/wP/o/6cAKQAAAAAAAAAtAAAAFwAAAAAAAAAAABgAHQAbAAAAAAAAAAAAAAAAAAAAAAAA/+gAAAAAAAD/wAAAAAAAAAAAABUAAAAA
ACwAAAAAAAD/5wAAAAAAAAAAAAAAAAAAAAAAJAAAACgANQAoACQAAAAAABUAAP/fAAAAGAAAAAD/1gAXAAAAF//CAAAAFAAAAAAAAAAAABkAFwAAACkAHQAz
AAAAAAAAAAAAAAAAAAAAGAAA/+kAAAAAAAAAAAAAAAAAAAAA/+wAAAAAAAAAAP/PAAAAAAAA/80AFQAYAAAAAAAAAAAAFQAUAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAUABgAGAAAAAAAAAAAAAAAPgAzAAD/5gAhAC8AAAAAAAD/YQAAAAD/5wAAAAD/5QAAABsAIAAAAAAAAAAaAAAAAAAAABwAFQAAAAAAAAAd
AAAAFQAWAAAAAAAAAAAAAAAhAAAAHgAAAAAAAAAuAAAAAP93AAAAAP/q/+IAAP/lABgAJAApACsAAAA0AAAAAAAAAAAAAAAZABcAAAAd/+YAAAAnACoAHQAA
AAAAFAACACYAJAAkAAAAJgAoAAEAKgAyAAQANQA4AA0AOgA6ABEAPAA9ABIARABEABQARgBIABUASgBLABgATQBSABoAVQBYACAAWgBaACQAXABdACUAgACF
ACcAhwCMAC0AkACWADMAmACdADoAoACrAEAAsQC2AEwAuAC9AFIAvwDDAFgAyADOAF0A0ADQAGQA0gDlAGUA8ADwAHkA8gDzAHoA9gD5AHwA+wD8AIABAwEN
AIIBEQEgAI0BIgEiAJ0BJQEtAJ4BMAEwAKcBMgFCAKgBZgFuALkBcAFwAMIBcgGRAMMBkwGYAOMAAQAkAXUAAgAAAAMABAABAAAABQAGAAcACAABAAkACgAL
AAwAAAAAAA0ADgAPABAAAAARAAAAEgATAAAAAAAAAAAAAAAAABQAAAAVABYAFwAAABgAGQAAABoAGwAaABwAHQAeAAAAAAAfACAAIQAiAAAAIwAAACQAJQAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIAAgACAAIAAgACAAAAAwABAAEAAQAB
AAcAAAAAAAAABAALAAwADAAMAAwADAAAAAwAEAAQABAAEAASAAAAAAAUABQAFAAUABQAFAAXABUAFwAXABcAFwAAAAAAAAAAAAAAHQAeAB4AHgAeAB4AAAAe
ACIAIgAiACIAJAAAACQAAgAUAAIAFAAAAAAAAAAAAAMAJgADABUAAwAmAAQAAAAEAAAAAQAXAAEAFwABABcAAQAXAAEAFwAFABgABQAYAAUAGAAFABgABgAZ
AAAAAAAAAAAAAAAAAAAAAAAAAAAABwAAAAgAGgAAAAAAAQAbABsACQAAAAkAGgAAAAAAAAAAAAAAAAALAB0ACwAdAAsAHQAdAAwAHgAMAB4AAAAAAAAAFwAN
AB8ADQAfAA0AHwAOACAADgAgAA4AIAAOACAADwAAAA8AAAAAACEAEAAiABAAIgAQACIAEAAiAAAAAAAQAAAAEQAjABIAJAASABMAJQATACUAEwAlAA4AIAAP
ACEAEgAkAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEABYABgAZAAEAGwAJ
ABoACQAAAAkAAAAKABwACgAcAAsAHQALAB0ACwAdAA0AHwANAB8ADQAfAA0AHwAOACAADwAhABEAIwARACMAEQAjABEAIwATACUAAAABABcAEgAkABIAJAAB
ACQBdQABAAAACwAfACEAIwAMACIAJgACACQAEQAbACMADQAAAAAAEgATABQAFQAAAAMAAAAWABwAAAAAAAAAAAAAAAAAFwAAAA4AIAAEAAAABQAnACUAAAAY
ABkADwAaABAAAAAAABoABgAHAAgAAAAJAAAAHgAdAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAQABAAEAAQABAAEAAQALACEAIQAhACEAAAAmAAAAAAAKACMADQANAA0ADQANAAAADQAVABUAFQAVABYAAAAAABcAFwAXABcAFwAXABcADgAE
AAQABAAEAAAAAAAAAAAAAAAaABAAEAAQABAAEAAAABAACAAIAAgACAAeAAAAHgABABcAAQAXAAEAFwALAA4ACwAOAAsADgALAA4AHwAgAAoAAAAhAAQAIQAE
ACEABAAhAAQAIQAEAAwABQAMAAUADAAFAAwABQAiAAAAAAAAAAAAAAAAAAAAAAAAACYAJQAmAAAAJgAlAAIAAAAkABgAGAARABkAEQAZABEAGQARABkAAAAA
ACMAGgAjABoAIwAaAAAADQAQAA0AEAANABAADQAQABIAGgASABoAEgAaABMABgATAAYAEwAGABMABgAUAAcAFAAHAAAAAAAVAAgAFQAIABUACAAVAAgAFQAI
ABUACAADAAkAFgAeABYAHAAdABwAHQAcAB0AEwAGABQABwAWAB4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAB8AIAAiACcAJAAYABEAGQAAAAAAEQAAABsADwAbAA8AIwAaACMAGgAjABoAEgAaABIAGgASABoAEgAAABMABgAUAAcAAwAJ
AAMACQADAAkAAwAJABwAHQAAACEABAAWAB4AFgAeAAAAAQAAAAoAWADWAAJERkxUAA5sYXRuACAABAAAAAD//wAEAAAAAgAGAAgAEAACTU9MIAAeUk9NIAAm
AAD//wAEAAEAAwAHAAkAAP//AAEABAAA//8AAQAFAAphYWx0AD5hYWx0AERmcmFjAEpmcmFjAFBsb2NsAFZsb2NsAFxvcmRuAGJvcmRuAGpzdXBzAHJzdXBz
AHgAAAABAAAAAAABAAAAAAABAAQAAAABAAQAAAABAAEAAAABAAIAAAACAAUABgAAAAIABQAGAAAAAQADAAAAAQADAAgAEgAaACIAKgAyADoARABMAAEAAAAB
AEIAAQAAAAEAaAABAAAAAQB6AAEAAAABAIwABAAAAAEAogAGAAAAAgEaAT4ABAAAAAEBWAABAAAAAQFqAAIAGAAJAagAeQByAHMBqQE9AT4BPwFAAAEACQAT
ABQAFQAWABcBHAEdASABIQACAA4ABAE9AT4BPwFAAAEABAEcAR0BIAEhAAIADgAEAT0BPgE/AUAAAQAEARwBHQEgASEAAgAQAAUBqAB5AHIAcwGpAAEABQAT
ABQAFQAWABcAAQB2AAMADABKAGAABgAOABYAHgAmAC4ANgB9AAMAEgAVAbAAAwASABYAfAADABIAFwB9AAMBpwAVAbAAAwGnABYAfAADAacAFwACAAYADgGx
AAMAEgAWAbEAAwGnABYAAgAGAA4AfgADABIAFwB+AAMBpwAXAAEAAwAUABUAFgADAAEAEgABABwAAAABAAAABwACAAEAEwAcAAAAAQACACQARAADAAEAEgAB
ABwAAAABAAAABwACAAEAEwAcAAAAAQACADIAUgABABQAAQAIAAEABAGuAAMAUgARAAEAAQAxAAIADgAEAGsAegBrAHoAAQAEACQAMgBEAFIAAAAAAAEAAAAB
]==]

---Settings of removed features and built in behaviour; a saved config cannot change them.
function CompLarper.lockSettings()
	local forced = {
		blockFace = false,
		blockPredict = false,
		blockPingTail = true,
		autoTune = true,
		blockShove = false,
		autoEvasive = false,
		uppercutMacro = false,
		wakeupBlock = false,
		punishReblock = false,
		escapeDash = false,
		dangerAlert = false,
		hitCounter = false,
		lowHealthSafe = false,
		counterBait = false,
		counterPunish = false,
		dashPredictor = false,
		dashAnticipate = false,
		blockCloseMode = true,
	}
	for key, value in pairs(forced) do
		Settings[key] = value
	end
end

function CompLarper.init()
	CompLarper.autoLoad()
	CompLarper.lockSettings()
	CompLarper.loadFont()
	CompLarper.buildGui()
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

