-- @module farm @version 1.1
-- QUY TẮC cho người/AI sửa: KHÔNG ghi đè file này. Lưu bản sửa thành farm-<phiên bản kế>.lua (1.1 -> 1.2, minor 0..99 rồi tăng major),
-- và đổi số @version ở dòng 1 cho khớp tên file. Phiên bản cả hub tự tính từ các module, không sửa ở chỗ nào khác. Xem README.md.
local genv = (getgenv and getgenv()) or _G

local function createFarm()
	-- Farm: level auto-farm. Flies to the quest mob's spawn (not just the nearest enemy) and
	-- attacks through Combat. Mob/quest lists are per-sea (currentList picks by the detected sea).
	local Players = game:GetService("Players")
	local RS = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local LP = Players.LocalPlayer

	local M = {}
	M.config = {
		questInterval = 5, attackInterval = 0.02, heightOffset = 40,
		hoverRange = 300,
		bring = true, bringRange = 300,   -- bringRange: only mobs within this many studs of the anchor get pulled/hit
		equip = true, equipType = "Melee",
		simRadius = true,    -- raise SimulationRadius so nearby mobs are simulated by our client (server then sees where we put them)
		ownOnly = true,      -- bring/hit only mobs we are the network owner of (needs isnetworkowner)
		freezeMobs = true,   -- pulled mobs: WalkSpeed 0 + zero spin, so they cannot walk off between two pulls
		anchorCenter = true, -- bring anchor = centre of the farm spot (M.spawns), not the nearest mob
		waitHeight = 40,     -- studs above the spawn centre where we hover while waiting for the next wave (idle)
		centerRange = 300,   -- with a centre anchor: only mobs within this many studs of the centre get pulled/hit
		stat = "Melee", statAmount = 1,
	}
	M._mobName = nil
	M._anchor, M._collecting = nil, false
	M._fruitSkip = setmetatable({}, { __mode = "k" })
	M._fruitTries = setmetatable({}, { __mode = "k" })
	M._decollided = setmetatable({}, { __mode = "k" })

	-- ===== Network ownership / sync =====
	-- The server only sees a mob where we put it if our client simulates it (we are its network owner).
	M._pulledAt = setmetatable({}, { __mode = "k" })   -- mob -> os.clock() when it was first pulled to the anchor
	M._own, M._oth = 0, 0                               -- mobs near the anchor we own / do not own (updated every frame)
	M._noOwnSince, M._fallbackLogged, M._simAt, M._syncLogAt = nil, false, 0, 0

	function M.boostSim()
		if not M.config.simRadius then return end
		local now = os.clock()
		if now - M._simAt < 1.5 then return end   -- the server may reset it, so re-apply periodically
		M._simAt = now
		if sethiddenproperty then
			pcall(sethiddenproperty, LP, "SimulationRadius", 1e9)
			pcall(sethiddenproperty, LP, "MaximumSimulationRadius", 1e9)
		end
		if setsimulationradius then pcall(setsimulationradius, 1e9, 1e9) end
	end

	-- true / false when the executor can tell us, nil when it cannot (no isnetworkowner)
	function M.owns(part)
		if not (isnetworkowner and part) then return nil end
		local ok, r = pcall(isnetworkowner, part)
		if ok then return r and true or false end
		return nil
	end

	-- ===== Spawn-centre anchor =====
	M._anchorCenter, M._centerSkip, M._centerFlyAt, M._streamAt = nil, 0, nil, 0
	M._hold = nil   -- Vector3: while set (idle at an empty spawn) the character is pinned there every frame
	-- pull radius currently in force: small around the spawn centre, the normal Bring range otherwise
	function M.pullRange()
		if M.config.anchorCenter and M._anchor and M._anchorCenter and M._anchor == M._anchorCenter then
			return M.config.centerRange
		end
		return M.config.bringRange
	end
	-- ask the engine to load the map around a spot before we get there (no-op when streaming is off)
	function M.streamAround(pos)
		if not workspace.StreamingEnabled then return end
		if os.clock() - M._streamAt < 3 then return end
		M._streamAt = os.clock()
		task.spawn(function() pcall(function() LP:RequestStreamAroundAsync(pos) end) end)
	end

	M.stats = { "Melee", "Defense", "Sword", "Gun", "Blox Fruit" }

	M.sea1 = {
		{ id = "BanditQuest1",  tier = 1, level = 1,   mob = "Bandit",              label = "Bandit (Lv 1)" },
		{ id = "JungleQuest",   tier = 1, level = 10,  mob = "Monkey",              label = "Monkey (Lv 10)" },
		{ id = "JungleQuest",   tier = 2, level = 15,  mob = "Gorilla",             label = "Gorilla (Lv 15)" },
		{ id = "BuggyQuest1",   tier = 1, level = 30,  mob = "Pirate",              label = "Pirate (Lv 30)" },
		{ id = "BuggyQuest1",   tier = 2, level = 40,  mob = "Brute",               label = "Brute (Lv 40)" },
		{ id = "DesertQuest",   tier = 1, level = 60,  mob = "Desert Bandit",       label = "Desert Bandit (Lv 60)" },
		{ id = "DesertQuest",   tier = 2, level = 75,  mob = "Desert Officer",      label = "Desert Officer (Lv 75)" },
		{ id = "SnowQuest",     tier = 1, level = 90,  mob = "Snow Bandit",         label = "Snow Bandit (Lv 90)" },
		{ id = "SnowQuest",     tier = 2, level = 100, mob = "Snowman",             label = "Snowman (Lv 100)" },
		{ id = "MarineQuest2",  tier = 1, level = 120, mob = "Chief Petty Officer", label = "Chief Petty Officer (Lv 120)" },
		{ id = "MarineQuest2",  tier = 2, level = 130, mob = "Vice Admiral",        label = "Vice Admiral (Lv 130)" },
		{ id = "SkyQuest",      tier = 1, level = 150, mob = "Sky Bandit",          label = "Sky Bandit (Lv 150)" },
		{ id = "SkyQuest",      tier = 2, level = 175, mob = "Dark Master",         label = "Dark Master (Lv 175)" },
		{ id = "PrisonerQuest", tier = 1, level = 190, mob = "Prisoner",            label = "Prisoner (Lv 190)" },
		{ id = "PrisonerQuest", tier = 2, level = 210, mob = "Dangerous Prisoner",  label = "Dangerous Prisoner (Lv 210)" },
		{ id = "ColosseumQuest",tier = 1, level = 250, mob = "Toga Warrior",        label = "Toga Warrior (Lv 250)" },
		{ id = "ColosseumQuest",tier = 2, level = 275, mob = "Gladiator",           label = "Gladiator (Lv 275)" },
		{ id = "MagmaQuest",    tier = 1, level = 300, mob = "Military Soldier",    label = "Military Soldier (Lv 300)" },
		{ id = "MagmaQuest",    tier = 2, level = 325, mob = "Military Spy",        label = "Military Spy (Lv 325)" },
		{ id = "FishmanQuest",  tier = 1, level = 375, mob = "Fishman Warrior",     label = "Fishman Warrior (Lv 375)" },
		{ id = "FishmanQuest",  tier = 2, level = 400, mob = "Fishman Commando",    label = "Fishman Commando (Lv 400)" },
		{ id = "SkyExp1Quest",  tier = 1, level = 450, mob = "God's Guard",         label = "God's Guard (Lv 450)" },
		{ id = "SkyExp1Quest",  tier = 2, level = 475, mob = "Shanda",             label = "Shanda (Lv 475)" },
		{ id = "SkyExp2Quest",  tier = 1, level = 525, mob = "Royal Squad",        label = "Royal Squad (Lv 525)" },
		{ id = "SkyExp2Quest",  tier = 2, level = 550, mob = "Royal Soldier",      label = "Royal Soldier (Lv 550)" },
		{ id = "FountainQuest", tier = 1, level = 625, mob = "Galley Pirate",      label = "Galley Pirate (Lv 625)" },
		{ id = "FountainQuest", tier = 2, level = 650, mob = "Galley Captain",     label = "Galley Captain (Lv 650)" },
	}
	M.sea2 = {
		{ id = "Area1Quest",       tier = 1, level = 700,  mob = "Raider",             label = "Raider (Lv 700)" },
		{ id = "Area1Quest",       tier = 2, level = 725,  mob = "Mercenary",          label = "Mercenary (Lv 725)" },
		{ id = "Area2Quest",       tier = 1, level = 775,  mob = "Swan Pirate",        label = "Swan Pirate (Lv 775)" },
		{ id = "Area2Quest",       tier = 2, level = 800,  mob = "Factory Staff",      label = "Factory Staff (Lv 800)" },
		{ id = "MarineQuest3",     tier = 1, level = 875,  mob = "Marine Lieutenant",  label = "Marine Lieutenant (Lv 875)" },
		{ id = "MarineQuest3",     tier = 2, level = 900,  mob = "Marine Captain",     label = "Marine Captain (Lv 900)" },
		{ id = "ZombieQuest",      tier = 1, level = 950,  mob = "Zombie",             label = "Zombie (Lv 950)" },
		{ id = "ZombieQuest",      tier = 2, level = 975,  mob = "Vampire",            label = "Vampire (Lv 975)" },
		{ id = "SnowMountainQuest",tier = 1, level = 1000, mob = "Snow Trooper",       label = "Snow Trooper (Lv 1000)" },
		{ id = "SnowMountainQuest",tier = 2, level = 1050, mob = "Winter Warrior",     label = "Winter Warrior (Lv 1050)" },
		{ id = "IceSideQuest",     tier = 1, level = 1100, mob = "Lab Subordinate",    label = "Lab Subordinate (Lv 1100)" },
		{ id = "IceSideQuest",     tier = 2, level = 1125, mob = "Horned Warrior",     label = "Horned Warrior (Lv 1125)" },
		{ id = "FireSideQuest",    tier = 1, level = 1175, mob = "Magma Ninja",        label = "Magma Ninja (Lv 1175)" },
		{ id = "FireSideQuest",    tier = 2, level = 1200, mob = "Lava Pirate",        label = "Lava Pirate (Lv 1200)" },
		{ id = "ShipQuest1",       tier = 1, level = 1250, mob = "Ship Deckhand",      label = "Ship Deckhand (Lv 1250)" },
		{ id = "ShipQuest1",       tier = 2, level = 1275, mob = "Ship Engineer",      label = "Ship Engineer (Lv 1275)" },
		{ id = "ShipQuest2",       tier = 1, level = 1300, mob = "Ship Steward",       label = "Ship Steward (Lv 1300)" },
		{ id = "ShipQuest2",       tier = 2, level = 1325, mob = "Ship Officer",       label = "Ship Officer (Lv 1325)" },
		{ id = "FrostQuest",       tier = 1, level = 1350, mob = "Arctic Warrior",     label = "Arctic Warrior (Lv 1350)" },
		{ id = "FrostQuest",       tier = 2, level = 1375, mob = "Snow Lurker",        label = "Snow Lurker (Lv 1375)" },
		{ id = "ForgottenQuest",   tier = 1, level = 1425, mob = "Sea Soldier",        label = "Sea Soldier (Lv 1425)" },
		{ id = "ForgottenQuest",   tier = 2, level = 1450, mob = "Water Fighter",      label = "Water Fighter (Lv 1450)" },
		{ id = "BartiloQuest",     tier = 1, level = 775,  mob = "Swan Pirate",        kills = 50, label = "Bartilo Quest (50 Swan Pirates)" },
	}
	M.sea3 = {
		{ id = "PiratePortQuest",    tier = 1, level = 1500, mob = "Pirate Millionaire",    label = "Pirate Millionaire (Lv 1500)" },
		{ id = "PiratePortQuest",    tier = 2, level = 1525, mob = "Pistol Billionaire",    label = "Pistol Billionaire (Lv 1525)" },
		{ id = "DragonCrewQuest",    tier = 1, level = 1575, mob = "Dragon Crew Warrior",   label = "Dragon Crew Warrior (Lv 1575)" },
		{ id = "VenomCrewQuest",     tier = 4, level = 1700, mob = "Marine Commodore",      label = "Marine Commodore (Lv 1700)" },
		{ id = "VenomCrewQuest",     tier = 5, level = 1725, mob = "Marine Rear Admiral",   label = "Marine Rear Admiral (Lv 1725)" },
		{ id = "VenomCrewQuest",     tier = 7, level = 1775, mob = "Fishman Raider",        label = "Fishman Raider (Lv 1775)" },
		{ id = "VenomCrewQuest",     tier = 8, level = 1800, mob = "Fishman Captain",       label = "Fishman Captain (Lv 1800)" },
		{ id = "VenomCrewQuest",     tier = 9, level = 1825, mob = "Forest Pirate",         label = "Forest Pirate (Lv 1825)" },
		{ id = "VenomCrewQuest",     tier = 10, level = 1850, mob = "Mythological Pirate",  label = "Mythological Pirate (Lv 1850)" },
		{ id = "VenomCrewQuest",     tier = 12, level = 1900, mob = "Jungle Pirate",        label = "Jungle Pirate (Lv 1900)" },
		{ id = "VenomCrewQuest",     tier = 13, level = 1925, mob = "Musketeer Pirate",     label = "Musketeer Pirate (Lv 1925)" },
		{ id = "HauntedQuest1",      tier = 1, level = 1975, mob = "Reborn Skeleton",       label = "Reborn Skeleton (Lv 1975)" },
		{ id = "HauntedQuest1",      tier = 2, level = 2000, mob = "Living Zombie",         label = "Living Zombie (Lv 2000)" },
		{ id = "HauntedQuest2",      tier = 2, level = 2050, mob = "Posessed Mummy",        label = "Posessed Mummy (Lv 2050)" },
		{ id = "NutsIslandQuest",    tier = 1, level = 2075, mob = "Peanut Scout",          label = "Peanut Scout (Lv 2075)" },
		{ id = "NutsIslandQuest",    tier = 2, level = 2100, mob = "Peanut President",      label = "Peanut President (Lv 2100)" },
		{ id = "IceCreamIslandQuest",tier = 1, level = 2125, mob = "Ice Cream Chef",        label = "Ice Cream Chef (Lv 2125)" },
		{ id = "IceCreamIslandQuest",tier = 2, level = 2150, mob = "Ice Cream Commander",   label = "Ice Cream Commander (Lv 2150)" },
		{ id = "CakeQuest2",         tier = 1, level = 2250, mob = "Baking Staff",          label = "Baking Staff (Lv 2250)" },
		{ id = "CakeQuest2",         tier = 2, level = 2275, mob = "Head Baker",            label = "Head Baker (Lv 2275)" },
		{ id = "ChocQuest1",         tier = 1, level = 2300, mob = "Cocoa Warrior",         label = "Cocoa Warrior (Lv 2300)" },
		{ id = "ChocQuest1",         tier = 2, level = 2325, mob = "Chocolate Bar Battler", label = "Chocolate Bar Battler (Lv 2325)" },
		{ id = "ChocQuest2",         tier = 1, level = 2350, mob = "Sweet Thief",           label = "Sweet Thief (Lv 2350)" },
		{ id = "ChocQuest2",         tier = 2, level = 2375, mob = "Candy Rebel",           label = "Candy Rebel (Lv 2375)" },
		{ id = "CandyQuest1",        tier = 1, level = 2400, mob = "Candy Pirate",          label = "Candy Pirate (Lv 2400)" },
		{ id = "CandyQuest1",        tier = 2, level = 2425, mob = "Snow Demon",            label = "Snow Demon (Lv 2425)" },
		{ id = "TikiQuest1",         tier = 1, level = 2450, mob = "Isle Outlaw",           label = "Isle Outlaw (Lv 2450)" },
		{ id = "TikiQuest1",         tier = 2, level = 2475, mob = "Island Boy",            label = "Island Boy (Lv 2475)" },
		{ id = "TikiQuest2",         tier = 1, level = 2500, mob = "Sun-kissed Warrior",    label = "Sun-kissed Warrior (Lv 2500)" },
		{ id = "TikiQuest2",         tier = 2, level = 2525, mob = "Isle Champion",         label = "Isle Champion (Lv 2525)" },
		{ id = "TikiQuest3",         tier = 1, level = 2550, mob = "Serpent Hunter",        label = "Serpent Hunter (Lv 2550)" },
		{ id = "TikiQuest3",         tier = 2, level = 2575, mob = "Skull Slayer",          label = "Skull Slayer (Lv 2575)" },
		{ id = "SubmergedQuest1",    tier = 1, level = 2600, mob = "Reef Bandit",           label = "Reef Bandit (Lv 2600)" },
		{ id = "SubmergedQuest1",    tier = 2, level = 2625, mob = "Coral Pirate",          label = "Coral Pirate (Lv 2625)" },
		{ id = "SubmergedQuest2",    tier = 1, level = 2650, mob = "Sea Chanter",           label = "Sea Chanter (Lv 2650)" },
		{ id = "SubmergedQuest2",    tier = 2, level = 2675, mob = "Ocean Prophet",         label = "Ocean Prophet (Lv 2675)" },
		{ id = "SubmergedQuest3",    tier = 2, level = 2700, mob = "Grand Devotee",         label = "Grand Devotee (Lv 2700)" },
	}
	-- ===== Auto camp detection (no hard-coded mob coordinates) =====
	local CAMP_RADIUS = 300
	M._spotIdx = {}   -- per mob: which camp the farm is currently on
	M._camps = {}     -- per mob: list of camp centres built from the game's spawn points
	M._home = setmetatable({}, { __mode = "k" })   -- mob -> where it was first seen (before any pulling)

	function M.base(name) return (name:gsub("%s*%[.-%]", "")) end

	local function cluster(points)
		local camps = {}
		while #points > 0 do
			local group = {}
			for _, a in ipairs(points) do
				local near = {}
				for _, b in ipairs(points) do
					if (a - b).Magnitude <= CAMP_RADIUS then near[#near + 1] = b end
				end
				if #near > #group then group = near end
			end
			local lo, hi = group[1], group[1]
			for _, p in ipairs(group) do lo, hi = lo:Min(p), hi:Max(p) end
			camps[#camps + 1] = (lo + hi) / 2
			for i = #points, 1, -1 do
				if table.find(group, points[i]) then table.remove(points, i) end
			end
		end
		return camps
	end

	function M.homeOf(e)
		local p = M._home[e]
		if not p then
			local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
			p = part and part.Position
			M._home[e] = p
		end
		return p
	end

	M.kills = {
		Bandit = 5, Monkey = 6, Gorilla = 8, Pirate = 8, Brute = 8,
		["Desert Bandit"] = 8, ["Desert Officer"] = 6, ["Snow Bandit"] = 7, Snowman = 8,
		["Chief Petty Officer"] = 8, ["Vice Admiral"] = 1, ["Sky Bandit"] = 7, ["Dark Master"] = 8,
		Prisoner = 8, ["Dangerous Prisoner"] = 8, ["Toga Warrior"] = 7, Gladiator = 8,
		["Military Soldier"] = 7, ["Military Spy"] = 8, ["Fishman Warrior"] = 8, ["Fishman Commando"] = 7,
		Shanda = 9, ["Royal Squad"] = 8, ["Royal Soldier"] = 8, ["Galley Pirate"] = 8, ["Galley Captain"] = 9,
		Raider = 8, Mercenary = 8, ["Swan Pirate"] = 8, ["Factory Staff"] = 8,
		["Marine Lieutenant"] = 8, ["Marine Captain"] = 9, Zombie = 8, Vampire = 8,
		["Snow Trooper"] = 8, ["Winter Warrior"] = 9, ["Lab Subordinate"] = 8, ["Horned Warrior"] = 9,
		["Magma Ninja"] = 8, ["Lava Pirate"] = 8, ["Ship Deckhand"] = 8, ["Ship Engineer"] = 8,
		["Ship Steward"] = 8, ["Ship Officer"] = 8, ["Arctic Warrior"] = 8, ["Snow Lurker"] = 8,
		["Sea Soldier"] = 8, ["Water Fighter"] = 8,
		["Pirate Millionaire"] = 8, ["Pistol Billionaire"] = 8, ["Dragon Crew Warrior"] = 8,
		["Marine Commodore"] = 8, ["Marine Rear Admiral"] = 8, ["Fishman Raider"] = 8, ["Fishman Captain"] = 8,
		["Forest Pirate"] = 8, ["Mythological Pirate"] = 8, ["Jungle Pirate"] = 8, ["Musketeer Pirate"] = 8,
		["Reborn Skeleton"] = 8, ["Living Zombie"] = 8, ["Posessed Mummy"] = 8, ["Peanut Scout"] = 8,
		["Peanut President"] = 8, ["Ice Cream Chef"] = 8, ["Ice Cream Commander"] = 8, ["Baking Staff"] = 8,
		["Head Baker"] = 8, ["Cocoa Warrior"] = 8, ["Chocolate Bar Battler"] = 8, ["Sweet Thief"] = 8,
		["Candy Rebel"] = 8, ["Candy Pirate"] = 8, ["Snow Demon"] = 8, ["Isle Outlaw"] = 8, ["Island Boy"] = 8,
		["Sun-kissed Warrior"] = 8, ["Isle Champion"] = 8, ["Serpent Hunter"] = 8, ["Skull Slayer"] = 8,
		["Reef Bandit"] = 8, ["Coral Pirate"] = 8, ["Sea Chanter"] = 8, ["Ocean Prophet"] = 8, ["Grand Devotee"] = 8,
	}

	M.bosses = {
		{ name = "The Gorilla King", alt = "Gorilla King", level = 25 },
		{ name = "The Saw", alt = "Saw", level = 100 },
		{ name = "Vice Admiral", level = 130 },
		{ name = "Chief Warden", level = 200 },
		{ name = "Swan", level = 240 },
		{ name = "Chef", level = 55, pos = Vector3.new(-1120.5, 54.7, 4121.2) },
		{ name = "Yeti", level = 110, pos = Vector3.new(1181.7, 104.0, -1616.9) },
		{ name = "Mob Boss", alt = "Mob Leader", level = 120, pos = Vector3.new(-2880.7, 6.7, 5430.9) },
		{ name = "Saber Expert", level = 200, pos = Vector3.new(-1527.2, 34.1, -33.2) },
		{ name = "Warden", level = 230, pos = Vector3.new(5623.2, 1.4, 733.8) },
		{ name = "Magma General", alt = "Magma Admiral", level = 350, pos = Vector3.new(-5625.7, 55.4, 8623.0) },
		{ name = "Fishman Lord", level = 425, pos = Vector3.new(61352.9, 67.2, 1029.1) },
		{ name = "Sky Warlord", alt = "Wysper", level = 500, pos = Vector3.new(-6271.6, 5472.8, 1887.8) },
		{ name = "Lightning God", alt = "Thunder God", level = 575 },
		{ name = "Greybeard", level = 750 },
		{ name = "Cyborg", level = 675, pos = Vector3.new(6252.4, 9.3, 4941.4) },
		{ name = "Ice Admiral", level = 700, pos = Vector3.new(1212.4, 20.4, -1429.6) },
	}
	M.bosses2 = {
		{ name = "Darkbeard", level = 1000 },
		{ name = "Order", level = 1250 },
		{ name = "Cursed Captain", level = 1325 },
		{ name = "Core", level = 0 },
		{ name = "Diamond", level = 750, pos = Vector3.new(-1711.4, 206.0, -97.1) },
		{ name = "Jeremy", level = 850, pos = Vector3.new(2338.0, 451.4, 700.1) },
		{ name = "Orbitus", alt = "Fajita", level = 925 },
		{ name = "Don Swan", level = 1000, pos = Vector3.new(2293.7, 12.5, 663.1) },
		{ name = "Tide Keeper", level = 1475 },
		{ name = "Smoke Admiral", level = 1150, pos = Vector3.new(-4857.4, 233.7, -5583.2) },
		{ name = "Awakened Ice Admiral", level = 1400, pos = Vector3.new(6551.8, 325.3, -6989.9) },
		{ name = "rip_indra", level = 1500, pos = Vector3.new(-26952.3, 21.5, 329.4) },
	}
	M.bosses3 = {
		{ name = "Hydra Leader", level = 0 },
		{ name = "Cursed Skeleton Boss", level = 0 },
		{ name = "Heaven's Guardian", level = 0 },
		{ name = "Hell's Messenger", level = 0 },
		{ name = "Soul Reaper", level = 0 },
		{ name = "Dough King", level = 0 },
		{ name = "Tyrant of the Skies", level = 0 },
		{ name = "rip_indra True Form", level = 5000 },
		{ name = "Stone", level = 1550 },
		{ name = "Beautiful Pirate", level = 1950 },
		{ name = "Kilo Admiral", level = 1750, pos = Vector3.new(2998.3, 508.8, -7344.3) },
		{ name = "Captain Elephant", level = 1875, pos = Vector3.new(-13365.5, 321.2, -8485.0) },
		{ name = "Longma", level = 2000, pos = Vector3.new(-10156.2, 337.8, -9445.9) },
		{ name = "Cake Queen", level = 2175, pos = Vector3.new(-678.5, 381.9, -11114.3) },
		{ name = "Cake Prince", level = 2200 },
	}
	M.sea3materials = {
		{ mat = "Fish Tail",       mob = "Fishman Raider" },
		{ mat = "Mystic Droplet",  mob = "Ocean Prophet" },
		{ mat = "Ectoplasm",       mob = "Reborn Skeleton" },
		{ mat = "Dragon Scale",    mob = "Dragon Crew Warrior" },
		{ mat = "Gunpowder",       mob = "Pirate Millionaire" },
	}
	M.sea2materials = {
		{ mat = "Scrap Metal",    mob = "Factory Staff" },
		{ mat = "Vampire Fang",   mob = "Vampire" },
		{ mat = "Magma Ore",      mob = "Magma Ninja" },
		{ mat = "Conjured Cocoa", mob = "Ship Deckhand" },
		{ mat = "Mystic Droplet", mob = "Water Fighter" },
	}
	M.selectedBoss = nil
	M.selected = nil
	M._statAuto, M._farmOn, M._bossOn, M._nearestOn, M._warn = false, false, false, false, 0
	M._curKey, M._target = nil, nil
	M._killCount, M._killReq, M._prevAlive = 0, 8, nil

	local function commF() local r = RS:FindFirstChild("Remotes"); return r and r:FindFirstChild("CommF_") end
	local function hrp() local ch = LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end

	function M.playerLevel()
		if M.levelOverride then return M.levelOverride end   -- set by the Coords tab (nil = real level)
		local ok, lv = pcall(function() return LP.Data.Level.Value end)
		return (ok and lv) or 1
	end

	function M.currentList()
		local info = M._core and M._core.modules.info
		local sea = info and info.sea
		if sea == "Sea3" then return M.sea3 end
		if sea == "Sea2" then return M.sea2 end
		return M.sea1
	end

	function M.bestForLevel()
		local list = M.currentList()
		local lv, best = M.playerLevel(), list[1]
		for _, q in ipairs(list) do if not q.kills and q.level <= lv then best = q end end
		return best
	end

	M._rest = setmetatable({}, { __mode = "k" })   -- mob -> os.clock() until which it is left alone (never for good)
	function M.isIgnored(e)
		local t = M._rest[e]
		return t ~= nil and t > os.clock()
	end

	function M.aliveMobs(name)
		local folder, list = workspace:FindFirstChild("Enemies"), {}
		if folder then
			for _, e in ipairs(folder:GetChildren()) do
				if M.base(e.Name):lower() == name:lower() then
					local hum = e:FindFirstChildOfClass("Humanoid")
					if hum and hum.Health > 0 and not M.isIgnored(e) then list[#list + 1] = e end
				end
			end
		end
		return list
	end

	function M.nearestMob(name)
		local h, folder = hrp(), workspace:FindFirstChild("Enemies")
		if not h or not folder then return end
		local best, bestD
		for _, e in ipairs(folder:GetChildren()) do
			if M.base(e.Name):lower() == name:lower() then
				local hum = e:FindFirstChildOfClass("Humanoid")
				local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
				if hum and hum.Health > 0 and part and not M.isIgnored(e) then
					local d = (part.Position - h.Position).Magnitude
					if not bestD or d < bestD then best, bestD = e, d end
				end
			end
		end
		return best
	end

	-- Camp centres of a mob. Re-read from the map, so a game update needs no manual edit.
	function M.spawnPoints(mob)
		local origin = workspace:FindFirstChild("_WorldOrigin")
		local folder = origin and origin:FindFirstChild("EnemySpawns")
		local want, points = mob:lower(), {}
		if folder then
			for _, p in ipairs(folder:GetChildren()) do
				if p:IsA("BasePart") and M.base(p.Name):lower() == want then points[#points + 1] = p.Position end
			end
		end
		if #points == 0 then   -- no spawn markers loaded: use the living mobs
			local enemies = workspace:FindFirstChild("Enemies")
			if enemies then
				for _, e in ipairs(enemies:GetChildren()) do
					local hum = e:FindFirstChildOfClass("Humanoid")
					if hum and hum.Health > 0 and (want == "*" or M.base(e.Name):lower() == want) then points[#points + 1] = M.homeOf(e) end
				end
			end
		end
		local camps = M._camps[want] or {}
		M._camps[want] = camps
		local new = {}
		for _, p in ipairs(points) do
			local known = false
			for _, c in ipairs(camps) do
				if (c - p).Magnitude <= CAMP_RADIUS then known = true break end
			end
			if not known then new[#new + 1] = p end
		end
		if #new > 0 then
			for _, c in ipairs(cluster(new)) do camps[#camps + 1] = c end
			if M._core then M._core.info("camps", mob, #camps) end
		end
		return camps
	end

	function M.warnEnemies(want)
		if os.clock() - M._warn < 4 then return end
		M._warn = os.clock()
		local folder, seen, list = workspace:FindFirstChild("Enemies"), {}, {}
		if folder then for _, e in ipairs(folder:GetChildren()) do if not seen[e.Name] then seen[e.Name] = true; list[#list + 1] = e.Name end end end
		if M._core then M._core.warn("no '" .. want .. "' nearby; enemies:", table.concat(list, ", ")) end
	end

	local function isKind(t, kind)
		if kind == "Fruit" or kind == "Blox Fruit" then
			local o = t:GetAttribute("OriginalName")
			return (o and tostring(o):find("-") ~= nil) or t.ToolTip == "Blox Fruit"
		end
		return t.ToolTip == kind
	end
	function M.equipWeapon(kind)
		local ch = LP.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if not (ch and hum) then return end
		local eq = ch:FindFirstChildOfClass("Tool")
		if eq and isKind(eq, kind) then return end
		for _, pool in ipairs({ ch, LP:FindFirstChild("Backpack") }) do
			if pool then
				for _, t in ipairs(pool:GetChildren()) do
					if t:IsA("Tool") and isKind(t, kind) then hum:EquipTool(t); return end
				end
			end
		end
	end

	local function shown(o, root)
		while o and o ~= root do
			if o:IsA("GuiObject") and not o.Visible then return false end
			if o:IsA("ScreenGui") and not o.Enabled then return false end
			o = o.Parent
		end
		return true
	end
	-- nil = quest GUI never found; otherwise returns: active, matchesMob, text
	local PROGRESS = "%(%s*%d+%s*/%s*%d+%s*%)"
	function M.questState(mob)
		local pg = LP:FindFirstChild("PlayerGui")
		if not pg then return nil end
		local function judge(raw)
			local text = raw:lower()
			if text:find(mob:lower(), 1, true) then return true, true, raw end
			for _, q in ipairs(M.currentList()) do
				if text:find(q.mob:lower(), 1, true) then return true, false, raw end
			end
			return true, true, raw
		end
		local function questLabel(o)
			local low = o.Text:lower()
			for _, q in ipairs(M.currentList()) do
				if low:find(q.mob:lower(), 1, true) then return true end
			end
			local a = o
			while a and a ~= pg do
				if a.Name:find("Quest") then return true end
				a = a.Parent
			end
			return false
		end
		local p = M._progress
		if not (p and p:IsDescendantOf(pg) and shown(p, pg) and p.Text:find(PROGRESS)) then
			p = nil
			if os.clock() - (M._progressScan or 0) > 0.5 then
				M._progressScan = os.clock()
				for _, o in ipairs(pg:GetDescendants()) do
					if o:IsA("TextLabel") and o.Text:find(PROGRESS) and shown(o, pg) and questLabel(o) then p = o break end
				end
				M._progress = p
			end
		end
		if p then M._seenProgress = true; return judge(p.Text) end
		if M._progress == nil and M._seenProgress then return false, false, "" end
		local box = M._questBox
		if not (box and box:IsDescendantOf(pg) and shown(box, pg)) and os.clock() - (M._questScan or 0) > 1 then
			M._questScan = os.clock()
			for _, o in ipairs(pg:GetDescendants()) do
				if o.Name == "QuestTitle" then
					box = o
					M._questBox = o
					if shown(o, pg) then break end
				end
			end
		end
		if not (box and box:IsDescendantOf(pg)) then return nil end
		if not shown(box, pg) then return false, false, "" end
		local title = box:FindFirstChild("Title")
		local lbl = (title and title:IsA("TextLabel")) and title or box:FindFirstChildWhichIsA("TextLabel", true)
		if not lbl or lbl.Text == "" then return true, true, "?" end
		local text = lbl.Text:lower()
		if text:find(mob:lower(), 1, true) then return true, true, lbl.Text end
		-- wrong quest only if it names another known mob; translated text is left alone
		for _, q in ipairs(M.currentList()) do
			if text:find(q.mob:lower(), 1, true) then return true, false, lbl.Text end
		end
		return true, true, lbl.Text
	end

	function M.startQuest(abandonFirst)
		local c = commF()
		if not c then return end
		if os.clock() - (M._lastQuest or 0) < 3 then return end   -- don't spam the remote
		M._lastQuest = os.clock()
		local q = M.selected or M.bestForLevel()
		if abandonFirst then pcall(function() return c:InvokeServer("AbandonQuest") end) end
		pcall(function() return c:InvokeServer("StartQuest", q.id, q.tier) end)
		if M._core then M._core.info("StartQuest", q.id, q.tier, q.label) end
	end

	function M.addPoint(stat, amount)
		local c = commF()
		if not c then return end
		stat, amount = stat or M.config.stat, amount or M.config.statAmount
		-- only spend points we actually have (otherwise the game spams "no stat points" on screen)
		local ok, pts = pcall(function() return LP.Data.Points.Value end)
		if ok and type(pts) == "number" then
			if pts <= 0 then return end
			amount = math.min(amount, pts)
		end
		pcall(function() return c:InvokeServer("AddPoint", stat, amount) end)
		if M._core then M._core.info("AddPoint", stat, amount) end
	end

	local function loop(flag, fn, interval)
		if not M._core then return end
		M._core.spawn(function() while M[flag] do fn(); task.wait(interval) end end)
	end

	function M.setStatAuto(on) M._statAuto = on; if on then loop("_statAuto", function() M.addPoint() end, 1) end end

	-- =====================================================================================
	-- Layer 1 picks the mob (level / material / nearest). Layer 2 (campStep) works ONE camp:
	-- fly there -> claim far mobs and drag them to the centre -> wait for sync -> attack ->
	-- next camp. Layer 3 (Heartbeat in init) is the only code that moves character and mobs.
	-- =====================================================================================
	local REACH = 300        -- attack range and bring radius (studs)
	local KEEP = 30          -- a mob this close to the centre needs no claiming
	local SYNC = 0.4         -- seconds after a move before the mob is hit
	local CLAIM_HOLD = 0.4   -- seconds above a mob so the server hands it to us
	local CLAIM_MAX = 4      -- give up one claim attempt after this long
	local CLAIM_RETRY = 8    -- then try that mob again after this long
	local STALL_SOLO = 1.5   -- no damage from group swings: also hit it alone
	local STALL_RECLAIM = 6  -- still no damage: claim it again
	local LAST_MOB_MAX = 12  -- last mob of a camp takes no damage: rest it and move on
	local REST = 8

	local function weak() return setmetatable({}, { __mode = "k" }) end
	M._carry, M._campSet, M._claimAt, M._track = weak(), weak(), weak(), weak()

	local function flat(v) return (v * Vector3.new(1, 0, 1)).Magnitude end
	local function partOf(e) return e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart end

	-- forget everything about the current camp (mode switch, camp switch, quest wait)
	function M.resetCamp()
		M._anchor, M._hold, M._circle, M._target = nil, nil, false, nil
		M._claim, M._emptyAt, M._soloSince = nil, nil, nil
		M._nearAnchor, M._nearHurt = nil, nil
		M._carry, M._campSet = weak(), weak()
	end

	-- fly towards a spot; true once we are there
	local function goTo(pos, teleport)
		local h = hrp()
		if not h then return false end
		if flat(h.Position - pos) > 60 or math.abs(h.Position.Y - pos.Y) > 80 then
			M._hold = nil
			teleport.go(pos)
			M.streamAround(pos)
			return false
		end
		teleport.cancel()
		return true
	end

	function M.campMobs(mob, camps, idx)
		local folder, want, list = workspace:FindFirstChild("Enemies"), mob:lower(), {}   -- want "*" = every type
		local center = camps[idx]
		if not (folder and center) then return list end
		for _, e in ipairs(folder:GetChildren()) do
			local hum = e:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 and not M.isIgnored(e) and (want == "*" or M.base(e.Name):lower() == want) then
				local home, part, best = M.homeOf(e), partOf(e), 1
				if home and part then
					for i, c in ipairs(camps) do
						if (c - home).Magnitude < (camps[best] - home).Magnitude then best = i end
					end
					if best == idx and ((home - center).Magnitude <= REACH or (part.Position - center).Magnitude <= REACH) then
						list[#list + 1] = e
					end
				end
			end
		end
		return list
	end

	local function needsClaim(e, center)
		if M._carry[e] or os.clock() < (M._claimAt[e] or 0) then return false end
		local p = partOf(e)
		if not p then return false end
		local owned, d = M.owns(p), (p.Position - center).Magnitude
		if owned == false then return d > KEEP end
		if owned == nil then return d > 60 and not M._pulledAt[e] end
		return false
	end

	-- true only while some farm that uses this hunting code is really on: nothing is attacked after it is switched off
	local function live()
		local g = M._core and M._core.modules.gift
		return (M._farmOn or M._nearestOn or M._bossOn or (g and g.isOn and g.isOn())) and true or false
	end

	-- Visit far mobs one after another; claimed ones follow under the character.
	local function claimStep(list, center, combat, teleport)
		if not live() then return false end
		local c = M._claim
		if c and not (table.find(list, c.e) and partOf(c.e)) then c, M._claim = nil, nil end
		if not c then
			local h, bestD = hrp(), nil
			for _, e in ipairs(list) do
				if needsClaim(e, center) then
					local d = (partOf(e).Position - h.Position).Magnitude
					if not bestD or d < bestD then c, bestD = { e = e }, d end
				end
			end
			if not c then return false end
			M._claim = c
		end
		M._anchor = nil
		local part = partOf(c.e)
		c.from = c.from or os.clock()
		local above = part.Position + Vector3.new(0, M.config.heightOffset, 0)
		local there = goTo(above, teleport)
		if there then
			M._hold, M._circle = above, false
			c.at = c.at or os.clock()
			combat.fire({ c.e })
		end
		local held = c.at and os.clock() - c.at >= CLAIM_HOLD
		if held and M.owns(part) ~= false then
			M._carry[c.e] = true
			M._claimAt[c.e] = os.clock() + CLAIM_RETRY
			M._claim = nil
		elseif os.clock() - c.from > CLAIM_MAX + (there and 0 or 20) then
			M._claimAt[c.e] = os.clock() + CLAIM_RETRY
			M._claim = nil
		end
		return true
	end
	M.huntClaim = claimStep   -- also used by the gift box farm

	-- hit only synced mobs inside REACH; a mob that takes no damage gets single swings, then a new claim
	local function strike(list, combat)
		if not live() then return end
		local h, now = hrp(), os.clock()
		local group, solo = {}, {}
		for _, e in ipairs(list) do
			local p, hum = partOf(e), e:FindFirstChildOfClass("Humanoid")
			local t0 = M._pulledAt[e]
			if p and hum and (p.Position - h.Position).Magnitude <= REACH and (not t0 or now - t0 >= SYNC) then
				local r = M._track[e]
				if not r or hum.Health < r.hp - 0.01 or now - r.seen > 2 then
					r = { hp = hum.Health, t = now }
					M._track[e] = r
				end
				r.seen = now
				group[#group + 1] = e
				local stall = now - r.t
				if stall > STALL_SOLO then solo[#solo + 1] = e end
				if stall > STALL_RECLAIM then
					M._claimAt[e], M._pulledAt[e], M._carry[e], M._track[e] = 0, nil, nil, nil
				end
			end
		end
		combat.fire(group, solo)   -- the separate attack loop (combat) sends the hits
		if combat.config.targetPlayers then combat.attackPlayersInRange(combat.config.playerRange) end
	end
	M.huntStrike = strike   -- also used by the gift box farm

	-- One tick. stay = true: report "empty" instead of moving to another camp (nearest farm).
	function M.campStep(mob, combat, teleport, weapon, stay)
		if not (M._farmOn or M._nearestOn) then return "wait" end
		M._mobName = mob
		M.equipWeapon(weapon)
		if not (M._farmOn or M._nearestOn) then return "wait" end   -- switched off while equipping
		local h = hrp()
		if not (h and combat and teleport) then return "wait" end
		local camps = M.spawnPoints(mob)
		if #camps == 0 then
			M.resetCamp()
			M.warnEnemies(mob)
			task.wait(0.5)
			return "empty"
		end
		local idx = M._spotIdx[mob]
		if not idx or idx > #camps then
			idx = 1
			for i, c in ipairs(camps) do
				if (c - h.Position).Magnitude < (camps[idx] - h.Position).Magnitude then idx = i end
			end
			M._spotIdx[mob] = idx
		end
		local center = camps[idx]
		local top = center + Vector3.new(0, M.config.heightOffset, 0)
		local list = M.campMobs(mob, camps, idx)
		M._campSet = weak()
		for _, e in ipairs(list) do M._campSet[e] = true end
		for e in pairs(M._carry) do if not M._campSet[e] then M._carry[e] = nil end end

		-- travelling to the camp for the first time
		if not M._claim and not next(M._carry) and flat(h.Position - center) > REACH then
			M._anchor = nil
			goTo(top, teleport)
			return "travel"
		end

		if #list == 0 then
			M._anchor, M._claim, M._soloSince = nil, nil, nil
			if not goTo(top, teleport) then return "travel" end
			M._hold, M._circle = center + Vector3.new(0, M.config.waitHeight, 0), false
			if stay then return "empty" end
			M._emptyAt = M._emptyAt or os.clock()
			local waited, nextIdx = os.clock() - M._emptyAt, nil
			if waited > 0.2 then
				for step = 1, #camps - 1 do
					local k = (idx - 1 + step) % #camps + 1
					if #M.campMobs(mob, camps, k) > 0 then nextIdx = k break end
				end
			end
			if not nextIdx and #camps > 1 and waited > 4 then nextIdx = idx % #camps + 1 end
			if nextIdx then
				M.resetCamp()
				M._spotIdx[mob] = nextIdx
				if M._core then M._core.info("camp", mob, nextIdx .. "/" .. #camps) end
			end
			return "empty"
		end
		M._emptyAt = nil

		-- exactly one mob left (for 1 s, so late spawns are not mistaken for it): finish it where it stands
		if #list == 1 and not next(M._carry) then
			M._soloSince = M._soloSince or os.clock()
		else
			M._soloSince = nil
		end
		if M._soloSince and os.clock() - M._soloSince > 1 then
			local e = list[1]
			local p, hum = partOf(e), e:FindFirstChildOfClass("Humanoid")
			M._anchor, M._claim = nil, nil
			local above = p.Position + Vector3.new(0, M.config.heightOffset, 0)
			if not goTo(above, teleport) then M._lastHurt = os.clock(); return "travel" end
			M._hold, M._circle = above, true
			if M._lastMob ~= e or hum.Health < M._lastHp then
				M._lastMob, M._lastHp, M._lastHurt = e, hum.Health, os.clock()
			end
			combat.fire({ e })
			if os.clock() - M._lastHurt > LAST_MOB_MAX then
				M._rest[e], M._lastMob = os.clock() + REST, nil
				if M._core then M._core.warn("mob rested", e.Name) end
			end
			return "attack"
		end

		if claimStep(list, center, combat, teleport) then return "claim" end

		if not goTo(top, teleport) then M._anchor = nil; return "return" end
		for e in pairs(M._carry) do M._carry[e] = nil; M._pulledAt[e] = os.clock() end
		M._anchor, M._hold, M._circle = center, top, true
		strike(list, combat)
		return "attack"
	end

	-- ===== Layer 1: target pickers =====
	local function collectFruit(teleport)
		local fr = M._core.modules.fruits
		local ffruit, fpart = nil, nil
		if fr and fr._collect then ffruit, fpart = fr.nearestGroundFruit(M._fruitSkip) end
		if not (ffruit and fpart and teleport) then M._collecting = false; return false end
		M._collecting = true
		M.resetCamp()
		teleport.go(fpart.Position)
		M._fruitTries[ffruit] = (M._fruitTries[ffruit] or 0) + 1
		if M._fruitTries[ffruit] > 5 then M._fruitSkip[ffruit] = true end
		task.wait(0.5)
		return true
	end

	-- level: quest first, then the camp
	function M._levelStep(combat, teleport)
		if collectFruit(teleport) then return end
		local q = M.selected or M.bestForLevel()
		local key = q.id .. "#" .. q.tier
		local curr = {}
		for _, e in ipairs(M.aliveMobs(q.mob)) do curr[e] = true end
		if M._prevAlive then
			for e in pairs(M._prevAlive) do if not curr[e] and not M.isIgnored(e) then M._killCount = M._killCount + 1 end end
		end
		M._prevAlive = curr
		local active, matches = M.questState(q.mob)
		if key ~= M._curKey then
			M._curKey = key
			M.resetCamp()
			M._killCount, M._killReq, M._prevAlive = 0, (q.kills or M.kills[q.mob] or 8), nil
			M._questFix, M._lastQuest, M._tries, M._skipUntil = 0, 0, 0, 0
			if active == nil then M.startQuest() end
		end
		if active ~= nil then
			if active then M._tries = 0 end
			if not active and os.clock() >= (M._skipUntil or 0) then
				-- stop attacking and hold still until the server confirms the quest
				local h = hrp()
				local hold = M._hold or (h and h.Position)
				M.resetCamp()
				M._hold, M._questFix = hold, 0
				if teleport then teleport.cancel() end
				if os.clock() - (M._lastQuest or 0) >= 3 then
					if (M._tries or 0) >= 3 then
						M._tries, M._skipUntil, M._hold = 0, os.clock() + 20, nil
						if M._core then M._core.warn("quest not confirmed", q.label) end
					else
						M._tries = (M._tries or 0) + 1
						M.startQuest()
						M._progressScan, M._questScan = 0, 0
					end
				end
				task.wait(0.15)
				return
			elseif active and not matches and (M._questFix or 0) < 2 and os.clock() - (M._lastQuest or 0) >= 3 then
				M._questFix = (M._questFix or 0) + 1
				M.startQuest(true)
			end
		elseif M._killCount >= M._killReq then
			M._killCount = 0
			M.startQuest()
		end
		M.campStep(q.mob, combat, teleport, M.config.equipType)
	end

	-- material: just the source mob, no quest, no level requirement
	function M._materialStep(combat, teleport)
		if collectFruit(teleport) then return end
		M.campStep(M._matActive, combat, teleport, M.config.equipType)
	end

	-- nearest: stand over the closest mob, bring everything around it onto it and hit them all at once.
	--  * Mobs we do not own (the server has not handed them to us) are visited one by one first and then ride
	--    along under the character - the same claim step the level farm uses (before: they were never pulled).
	--  * Owned mobs in the outer ring (REACH..NEAR_GATHER) are carried in too, so far-away stragglers join the stack.
	--  * When nothing alive is loaded we never stand and wait for respawns: we fly to the next camp we have seen.
	M.NEAR_GATHER = 450   -- studs around the anchor whose mobs are claimed / carried in (hit radius stays REACH)
	M._nearCamps = {}
	function M._rememberCamp(pos)
		for _, c in ipairs(M._nearCamps) do
			if (c - pos).Magnitude < 120 then return end
		end
		M._nearCamps[#M._nearCamps + 1] = pos
		if #M._nearCamps > 40 then table.remove(M._nearCamps, 1) end
	end

	function M._nearStep(combat, teleport)
		if not (M._nearestOn and combat and teleport) then return end
		M.equipWeapon(M.config.nearWeapon)
		local h, folder = hrp(), workspace:FindFirstChild("Enemies")
		if not (M._nearestOn and h and folder) then return end
		local alive, best, bestD = {}, nil, nil
		for _, e in ipairs(folder:GetChildren()) do
			local hum, part = e:FindFirstChildOfClass("Humanoid"), partOf(e)
			if hum and hum.Health > 0 and part and not M.isIgnored(e) then
				alive[#alive + 1] = e
				local d = (part.Position - h.Position).Magnitude
				if not bestD or d < bestD then best, bestD = e, d end
			end
		end
		local function around(anchor, radius)
			local list = {}
			for _, e in ipairs(alive) do
				if M.config.nearAll or M.base(e.Name) == M._nearMob then
					if (partOf(e).Position - anchor).Magnitude <= radius or M._carry[e] then list[#list + 1] = e end
				end
			end
			return list
		end

		-- nothing alive is loaded: keep moving to the next known camp instead of waiting (loads the map / respawns)
		local function idleStep()
			local target, td
			for _, c in ipairs(M._nearCamps) do
				local d = flat(h.Position - c)
				if d > 80 and (not td or d < td) then target, td = c, d end
			end
			if target then
				M._hold = nil
				goTo(target + Vector3.new(0, M.config.heightOffset, 0), teleport)
			else
				M._hold, M._circle = h.Position, false   -- single camp: hover and re-check quickly
			end
			task.wait(0.2)
		end

		local list = M._nearAnchor and around(M._nearAnchor, REACH) or {}
		if #list == 0 and not M._claim and not next(M._carry) then
			M.resetCamp()
			if not best then idleStep(); return end
			M._nearMob, M._nearAnchor = M.base(best.Name), partOf(best).Position
			M._rememberCamp(M._nearAnchor)
		end
		local anchor = M._nearAnchor
		local pool = around(anchor, M.NEAR_GATHER)
		list = around(anchor, REACH)
		M._mobName = M.config.nearAll and "*" or M._nearMob
		M._campSet = weak()
		for _, e in ipairs(pool) do M._campSet[e] = true end
		for e in pairs(M._carry) do if not M._campSet[e] then M._carry[e] = nil end end
		local top = anchor + Vector3.new(0, M.config.heightOffset, 0)

		-- travelling to the target area for the first time
		if not M._claim and not next(M._carry) and flat(h.Position - anchor) > REACH then
			M._anchor, M._nearHurt = nil, nil
			goTo(top, teleport)
			return
		end

		-- owned mobs in the outer ring ride along with us (unowned ones are claimed below)
		for _, e in ipairs(pool) do
			local p = partOf(e)
			if (p.Position - anchor).Magnitude > REACH and not M._carry[e] and M.owns(p) ~= false then
				M._carry[e] = true
			end
		end
		if claimStep(pool, anchor, combat, teleport) then M._nearHurt = nil; return end

		if not goTo(top, teleport) then M._anchor, M._nearHurt = nil, nil; return end
		for e in pairs(M._carry) do M._carry[e] = nil; M._pulledAt[e] = os.clock() end
		M._anchor, M._hold, M._circle = anchor, top, true
		list = around(anchor, REACH)
		strike(list, combat)

		-- no health dropping: we probably do not own these mobs, so move the stack onto another one
		local total = 0
		for _, e in ipairs(list) do total = total + e:FindFirstChildOfClass("Humanoid").Health end
		local now = os.clock()
		if not M._nearHurt or total < (M._nearTotal or 0) - 0.01 then
			M._nearHurt, M._nearMoved, M._nearTries = now, now, 0
		elseif now - M._nearMoved > 4 then
			M._nearTries, M._nearMoved = (M._nearTries or 0) + 1, now
			if M._nearTries > 3 or #list == 0 then
				for _, e in ipairs(list) do M._rest[e] = now + REST end
				M._nearAnchor = nil
			else
				M._nearAnchor = partOf(list[M._nearTries % #list + 1]).Position
			end
		end
		M._nearTotal = total
	end

	-- one loop for all three modes; _farmGen makes stale loops exit
	function M._runFarmLoop()
		local gen = M._farmGen
		M._core.spawn(function()
			local combat, teleport = M._core.modules.combat, M._core.modules.teleport
			if combat and combat.setupHitId then combat.setupHitId() end
			while (M._farmOn or M._nearestOn) and M._farmGen == gen do
				M._lastTick = os.clock()
				local step = M._nearestOn and M._nearStep or (M._matActive and M._materialStep or M._levelStep)
				local ok, err = pcall(step, combat, teleport)
				if not ok and M._core then M._core.warn("farm step:", tostring(err)); task.wait(0.3) end
				task.wait(M.config.attackInterval)
			end
		end)
	end

	function M.startWatchdog()
		if M._watchdogOn then return end
		M._watchdogOn = true
		M._core.spawn(function()
			while M._farmOn or M._nearestOn do
				local tp0 = M._core.modules.teleport
				if M._lastTick and (os.clock() - M._lastTick) > 4 and not (tp0 and tp0.busy) then
					if M._core then M._core.warn("farm watchdog: restarting loop") end
					M._farmGen = (M._farmGen or 0) + 1
					M._lastTick = os.clock()
					M._runFarmLoop()
				end
				task.wait(2)
			end
			M._watchdogOn = false
		end)
	end

	-- Turning a farm off (or switching mode) must also stop the flight in progress: the tween keeps playing
	-- on its own and would carry the character all the way to the farm spot otherwise.
	function M.stopFlight()
		local tp = M._core and M._core.modules.teleport
		if tp then (tp.abort or tp.cancel)() end
		M.resetCamp()
		local cb = M._core and M._core.modules.combat
		if cb and cb.clearFire then cb.clearFire() end
		local h = hrp()
		if h then h.AssemblyLinearVelocity = Vector3.zero end
	end

	local function start()
		M._farmGen = (M._farmGen or 0) + 1   -- ends any older loop
		M._lastTick = os.clock()
		M._runFarmLoop()
		M.startWatchdog()
	end

	-- turn off Kill aura / auto attack toggles (the UI switches follow)
	function M.stopAttacks()
		local controls = M._ui and M._ui._controls
		if not controls then return end
		for _, key in ipairs({ "PVP/Auto attack players", "PVP/Kill aura", "PVP/Attack players while farming" }) do
			local c = controls[key]
			if c and c.get() then c.set(false) end
		end
	end

	function M.setFarm(on, material)
		if M._farmOn and not on then M.stopAttacks() end
		M._farmOn = on
		M._matActive = on and material or nil
		if on then M._bossOn, M._nearestOn = false, false end
		M.stopFlight()
		if not M._core then return end
		M._curKey, M._collecting, M._mobName = nil, false, nil
		M._killCount, M._killReq, M._prevAlive = 0, 8, nil
		M._fruitSkip, M._fruitTries = weak(), weak()
		M._decollided, M._pulledAt = weak(), weak()
		if on then
			if M._ui then M._ui.notify(material and ("Material farm: " .. material) or ("Auto quest: " .. (M.selected or M.bestForLevel()).label)) end
			start()
		end
		M._core.info("farm", on and (material and "material" or "level") or "OFF")
	end

	function M.setNearestFarm(on)
		if M._nearestOn and not on then M.stopAttacks() end
		M._nearestOn = on
		if on then M._farmOn, M._bossOn, M._matActive = false, false, nil end
		M.stopFlight()
		if not M._core then return end
		M._nearMob, M._mobName, M._collecting = nil, nil, false
		M._decollided, M._pulledAt = weak(), weak()
		if on then start() end
		M._core.info("nearest farm", on and "ON" or "OFF")
	end

	-- boss đang có trong game: mốc spawn, quái đã tải, và model server để sẵn trong ReplicatedStorage
	local function bossPlaces()
		local list = {}
		local origin = workspace:FindFirstChild("_WorldOrigin")
		for _, folder in ipairs({ origin and origin:FindFirstChild("EnemySpawns"), workspace:FindFirstChild("Enemies"), RS }) do
			for _, o in ipairs(folder and folder:GetChildren() or {}) do
				if o:IsA("BasePart") or o:IsA("Model") then list[#list + 1] = o end
			end
		end
		return list
	end

	function M.scanBosses()
		local found = {}
		for _, o in ipairs(bossPlaces()) do
			if o.Name:find("Boss%]") then   -- "Tên [Lv. 1475] [Boss]" hoặc [Raid Boss]
				local name = M.base(o.Name)
				found[name] = tonumber(o.Name:match("Lv%.?%s*(%d+)")) or found[name] or 0
			end
		end
		return found
	end

	-- nơi boss đang đứng / sẽ hiện: điểm spawn dò được, rồi model trong ReplicatedStorage, cuối cùng mới tới toạ độ ghi sẵn
	function M.bossSpot(b)
		if b.name == "Cake Prince" or b.name == "Dough King" then return nil end   -- only reachable through the mirror
		local points = M.spawnPoints(b.name)
		if points[1] then return points[1] end
		if b.alt then
			points = M.spawnPoints(b.alt)
			if points[1] then return points[1] end
		end
		for _, o in ipairs(RS:GetChildren()) do
			if o:IsA("Model") and (M.base(o.Name):lower() == b.name:lower() or (b.alt and M.base(o.Name):lower() == b.alt:lower())) then
				local part = o:FindFirstChild("HumanoidRootPart") or o.PrimaryPart
				if part then return part.Position end
			end
		end
		return b.pos
	end

	function M.setBossFarm(on)
		if on and not M.selectedBoss and M._ui then M._ui.notify("Hãy chọn boss trong Boss farm options") end
		M._bossOn = on
		M._bossGen = (M._bossGen or 0) + 1   -- every on/off ends the older loop (no double loops, no late hits)
		local gen = M._bossGen
		if on then M._farmOn, M._nearestOn = false, false end
		M.stopFlight()
		if not (on and M._core) then return end
		M._target, M._anchor = nil, nil
		local function running() return M._bossOn and M._bossGen == gen end
		M._core.spawn(function()
			local combat, teleport = M._core.modules.combat, M._core.modules.teleport
			if combat and combat.setupHitId then combat.setupHitId() end
			while running() do
				local b = M.selectedBoss
				if not b then task.wait(1) else
					local target = M.nearestMob(b.name) or (b.alt and M.nearestMob(b.alt))
					if target then
						M._target = target
						local part = target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart
						local h = hrp()
						if part and h and teleport and (part.Position - h.Position).Magnitude > M.config.hoverRange then
							teleport.go(part.Position + Vector3.new(0, M.config.heightOffset, 0))
						end
						if M.config.equip then M.equipWeapon(M.config.equipType) end
						if not running() then break end
						if combat then
							combat.fire({ target }, nil, (M.config.attackInterval or 0.1) + 0.4)
							if combat.config.targetPlayers then combat.attackPlayersInRange(combat.config.playerRange) end
						end
						task.wait(M.config.attackInterval)
					else
						M._target = nil
						local spot = M.bossSpot(b)
						if not running() then break end
						if teleport and spot then teleport.go(spot + Vector3.new(0, M.config.heightOffset, 0))
						elseif M._core then M._core.info("boss farm: chưa dò được chỗ của", b.name) end
						task.wait(2)
					end
				end
			end
		end)
		M._core.info("boss farm", on and ("ON " .. (M.selectedBoss and M.selectedBoss.name or "")) or "OFF")
	end

	function M.setMaterialFarm(on)
		if not on then
			if M._matActive then M.setFarm(false) end
			return
		end
		local src = M._matMob
		local found = false
		for _, q in ipairs(M.currentList()) do if q.mob == src then found = true break end end
		if not found then if M._ui then M._ui.notify("Pick a material of this sea first") end return end
		M.setFarm(true, src)
	end

	function M.setAutoNextIsland(on)
		if on then M.selected, M._curKey = nil, nil end
		M.setFarm(on)
	end

	function M.setBuso(on)
		M._busoOn = on and true or false
		M._busoGen = (M._busoGen or 0) + 1
		local gen = M._busoGen
		if not (M._busoOn and M._core) then return end
		M._core.spawn(function()
			while M._busoOn and M._busoGen == gen do
				local ch = LP.Character
				-- "HasBuso" exists on the character while Armament Haki is active; "Buso" toggles it
				if ch and ch:FindFirstChildOfClass("Humanoid") and not ch:FindFirstChild("HasBuso") then
					local c = commF()
					if c then pcall(function() return c:InvokeServer("Buso") end) end
				end
				task.wait(2)
			end
		end)
		M._core.info("auto buso haki ON")
	end

	-- ESP: highlights the mobs of the quest you currently have, within M.config.espRange studs.
	M.config.espRange = 300
	M._espOn = false
	M._espObjs = {}   -- [model] = { hl = Highlight, bb = BillboardGui, txt = TextLabel }

	-- mob name of the quest on screen (matched against this sea's quest list); nil = no active quest
	function M.espMobName()
		local active, _, txt = M.questState("")
		if active == false then return nil end
		if active and type(txt) == "string" and txt ~= "" and txt ~= "?" then
			local low, best = txt:lower(), nil
			for _, q in ipairs(M.currentList()) do
				if low:find(q.mob:lower(), 1, true) and (not best or #q.mob > #best) then best = q.mob end
			end
			if best then return best end
		end
		local q = M.selected or M.bestForLevel()   -- quest GUI missing / unreadable: use the farm's quest
		return q and q.mob
	end

	local function espClear(e)
		local o = M._espObjs[e]
		if not o then return end
		pcall(function() o.hl:Destroy() end)
		pcall(function() o.bb:Destroy() end)
		M._espObjs[e] = nil
	end
	function M.espClearAll()
		for e in pairs(M._espObjs) do espClear(e) end
	end

	local function espMake(e, part)
		local host = (gethui and gethui()) or game:GetService("CoreGui")
		local hl = Instance.new("Highlight")
		hl.Adornee = e
		hl.FillColor, hl.OutlineColor = Color3.fromRGB(214, 48, 60), Color3.fromRGB(255, 255, 255)
		hl.FillTransparency, hl.OutlineTransparency = 0.6, 0
		hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		hl.Parent = host
		local bb = Instance.new("BillboardGui")
		bb.Adornee = part
		bb.Size = UDim2.fromOffset(140, 30)
		bb.StudsOffset = Vector3.new(0, 4, 0)
		bb.AlwaysOnTop = true
		bb.Parent = host
		local txt = Instance.new("TextLabel")
		txt.Size = UDim2.fromScale(1, 1)
		txt.BackgroundTransparency = 1
		txt.TextColor3 = Color3.fromRGB(255, 255, 255)
		txt.TextStrokeTransparency = 0.3
		txt.Font = Enum.Font.GothamBold
		txt.TextSize = 13
		txt.Parent = bb
		M._espObjs[e] = { hl = hl, bb = bb, txt = txt }
		return M._espObjs[e]
	end

	function M.espStep()
		local h, folder = hrp(), workspace:FindFirstChild("Enemies")
		local mob = M.espMobName()
		if not (h and folder and mob) then M.espClearAll(); return end
		local want, range, cands = mob:lower(), M.config.espRange, {}
		for _, e in ipairs(folder:GetChildren()) do
			if M.base(e.Name):lower() == want then
				local hum = e:FindFirstChildOfClass("Humanoid")
				local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
				if hum and part and hum.Health > 0 then
					local d = (part.Position - h.Position).Magnitude
					if d <= range then cands[#cands + 1] = { e = e, part = part, hum = hum, d = d } end
				end
			end
		end
		table.sort(cands, function(a, b) return a.d < b.d end)
		local keep = {}
		for i = 1, math.min(#cands, 30) do   -- Roblox allows ~31 Highlights at once
			local c = cands[i]
			keep[c.e] = true
			local o = M._espObjs[c.e]
			if o and o.bb.Adornee ~= c.part then espClear(c.e); o = nil end
			o = o or espMake(c.e, c.part)
			o.txt.Text = ("%s [%d]\n%d/%d HP"):format(c.e.Name, math.floor(c.d + 0.5), math.floor(c.hum.Health), math.floor(c.hum.MaxHealth))
		end
		for e in pairs(M._espObjs) do if not keep[e] then espClear(e) end end
	end

	function M.setEsp(on)
		M._espOn = on and true or false
		if not M._espOn then M.espClearAll(); return end
		if not M._core then return end
		M._core.spawn(function()
			while M._espOn do
				pcall(M.espStep)
				task.wait(0.25)
			end
			M.espClearAll()
		end)
	end

	function M.stop()
		M._espOn = false
		M.espClearAll()
		M._statAuto, M._farmOn, M._bossOn, M._nearestOn = false, false, false, false
		M._busoOn = false
		M._target, M._anchor = nil, nil
		local h = hrp()
		if h and h.Anchored then h.Anchored = false end
	end

	function M.init(Core, UI)
		M._core, M._ui = Core, UI

		-- circle above the fight to dodge mob skills
		local ORBIT_RADIUS, ORBIT_SPEED = 20, 1.5   -- studs, radians per second
		local function orbit()
			local a = os.clock() * ORBIT_SPEED
			return Vector3.new(math.cos(a) * ORBIT_RADIUS, 0, math.sin(a) * ORBIT_RADIUS)
		end

		local function place(e, pos)
			local ep = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
			local hum = e:FindFirstChildOfClass("Humanoid")
			if not (ep and hum and hum.Health > 0) then return end
			if M.config.ownOnly and M.owns(ep) == false then M._pulledAt[e] = nil return end
			if not M._decollided[e] then
				for _, bp in ipairs(e:GetDescendants()) do
					if bp:IsA("BasePart") then bp.CanCollide = false end
				end
				M._decollided[e] = true
			end
			if M.config.freezeMobs and hum.WalkSpeed ~= 0 then hum.WalkSpeed = 0 end
			ep.CFrame = CFrame.new(pos)
			ep.AssemblyLinearVelocity = Vector3.zero
			ep.AssemblyAngularVelocity = Vector3.zero
			return true
		end

		-- one pull pass: claimed mobs ride under the character, camp mobs are stacked on the anchor
		local function pullMobs(h)
			for e in pairs(M._carry) do
				place(e, h.Position - Vector3.new(0, M.config.heightOffset, 0))
			end
			if M.config.bring and M._anchor then
				for e in pairs(M._campSet) do
					local ep = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
					if ep and (ep.Position - M._anchor).Magnitude <= M.config.bringRange and place(e, M._anchor) then
						M._pulledAt[e] = M._pulledAt[e] or os.clock()
					end
				end
			end
		end

		Core.track(RunService.RenderStepped:Connect(function()
			if not (M._farmOn or M._bossOn or M._nearestOn) then return end
			M.boostSim()
			local h = hrp()
			if not h then return end
			if h.Anchored then h.Anchored = false end
			h.AssemblyLinearVelocity = Vector3.zero
			if M._collecting then return end

			if M._bossOn then
				local t = M._target
				local thum = t and t.Parent and t:FindFirstChildOfClass("Humanoid")
				local part = thum and thum.Health > 0 and (t:FindFirstChild("HumanoidRootPart") or t.PrimaryPart) or nil
				if not part then M._target = nil end
				if part and (part.Position - h.Position).Magnitude < M.config.hoverRange then
					-- same treatment as the level farm's mobs: no collision, WalkSpeed 0, no spin (only if we own it)
					if M.config.freezeMobs and not (M.config.ownOnly and M.owns(part) == false) then
						if not M._decollided[t] then
							for _, bp in ipairs(t:GetDescendants()) do
								if bp:IsA("BasePart") then bp.CanCollide = false end
							end
							M._decollided[t] = true
						end
						if thum.WalkSpeed ~= 0 then thum.WalkSpeed = 0 end
						part.AssemblyLinearVelocity = Vector3.zero
						part.AssemblyAngularVelocity = Vector3.zero
					end
					h.CFrame = CFrame.new(part.Position + Vector3.new(0, M.config.heightOffset, 0) + orbit())
				end
				return
			end

			if M._hold then h.CFrame = CFrame.new(M._circle and M._hold + orbit() or M._hold) end
			pullMobs(h)
		end))

		M.pullMobs = pullMobs   -- also used by the gift box farm

		-- second pull right before the frame is replicated: physics runs after RenderStepped, so a mob can
		-- walk off between our pull and the network send, and the server then sees it outside the stack
		Core.track(RunService.Heartbeat:Connect(function()
			if M._bossOn or M._collecting or not (M._farmOn or M._nearestOn) then return end
			local h = hrp()
			if h then pullMobs(h) end
		end))

		local combat = Core.modules.combat
		M.config.nearHeight = M.config.nearHeight or M.config.heightOffset
		M.config.nearDelay = M.config.nearDelay or M.config.attackInterval
		M.config.nearWeapon = M.config.nearWeapon or "Melee"
		if M.config.nearEquip == nil then M.config.nearEquip = true end
		if M.config.nearAll == nil then M.config.nearAll = true end

			Core.info("StreamingEnabled=" .. tostring(workspace.StreamingEnabled))
			Core.info("sync apis: simRadius=" .. tostring(sethiddenproperty ~= nil or setsimulationradius ~= nil)
				.. " isnetworkowner=" .. tostring(isnetworkowner ~= nil))
			if not isnetworkowner then Core.warn("no isnetworkowner: cannot verify mob ownership, using sync wait only") end

		local function buildFarm(page, mobs, bosses, saber, materials)
			local function farmWith(s, fn) fn(s) end
			local weapons = { "Melee", "Sword", "Blox Fruit", "Gun" }
			local function weaponPicker(group)
				UI.dropdown(group, "Weapon", "Weapon held while farming", weapons, function(s)
					M.config.equipType, M.config.nearWeapon = s, s
				end)
			end
			UI.section(page, "FARM")
			UI.toggle(page, "Auto level farm", "Quest + camp centre + bring 300 + attack", false, function(s)
				if s then M.selected, M._curKey = nil, nil end
				M.setFarm(s)
			end)
			UI.gap(page)
			weaponPicker(UI.group(page, "Level farm options"))
			UI.toggle(page, "ESP quest mobs", "Highlight the mobs of your current quest", false, function(s) M.setEsp(s) end)

			UI.toggle(page, "Farm Nearest", "Farm the nearest camp (any type, no quest)", false, function(s) M.setNearestFarm(s) end)
			UI.gap(page)
			local ng = UI.group(page, "Nearest farm options")
			weaponPicker(ng)
			UI.toggle(ng, "Group all mob types", "Pull and hit every mob around the target, not only its own type (raids)", M.config.nearAll,
				function(s) M.config.nearAll = s and true or false; M.resetCamp(); M._nearMob = nil end)

			local sea = bosses == M.bosses and "Sea1" or bosses == M.bosses2 and "Sea2" or "Sea3"
			local byLabel = {}
			local function bossLabels()
				local all, have = {}, {}
				for _, b in ipairs(bosses) do
					all[#all + 1] = b; have[b.name:lower()] = true
					if b.alt then have[b.alt:lower()] = true end
				end
				local info = M._core.modules.info
				if info and info.sea == sea then
					for name, level in pairs(M.scanBosses()) do
						if not have[name:lower()] then all[#all + 1] = { name = name, level = level } end
					end
				end
				table.sort(all, function(x, y)   -- level 0 = không rõ, xếp cuối
					local a, b = x.level > 0 and x.level or 1e9, y.level > 0 and y.level or 1e9
					if a ~= b then return a < b end
					return x.name < y.name
				end)
				local labels = {}
				byLabel = {}
				for _, b in ipairs(all) do
					local text = b.level > 0 and ("%s (Lv %d)"):format(b.name, b.level) or b.name
					labels[#labels + 1] = text; byLabel[text] = b
				end
				return labels
			end
			local bl = bossLabels()
			UI.toggle(page, "Farm Boss", "Go to the boss and kill it on respawn", false, function(s) M.setBossFarm(s) end)
			UI.gap(page)
			local bg = UI.group(page, "Boss farm options")
			weaponPicker(bg)
			local bossList = UI.dropdown(bg, "Boss", "Boss to farm (long respawn)", bl, function(sel)
				M.selectedBoss = byLabel[sel] or M.selectedBoss
			end)
			UI.button(bg, "Quét lại boss", "Thêm boss mà game đang có vào danh sách", function()
				bossList.SetOptions(bossLabels())
				UI.notify("Đã cập nhật danh sách boss")
			end)
			M._core.spawn(function() task.wait(8); bossList.SetOptions(bossLabels()) end)
			if saber then
				UI.toggle(UI.page("Saber"), "Auto Saber", "Farm the Saber Expert to unlock the Saber", false, function(s)
					if s then for _, b in ipairs(bosses) do if b.name == "Saber Expert" then M.selectedBoss = b; break end end end
					M.setBossFarm(s)
				end)
			end

			if materials then
				local mlabels = {}
				for _, m in ipairs(materials) do mlabels[#mlabels + 1] = m.mat .. "  (" .. m.mob .. ")" end
				UI.toggle(page, "Material Farm", "Farm the source mob of the selected material", false, function(s) farmWith(s, M.setMaterialFarm) end)
				UI.gap(page)
				local mg = UI.group(page, "Material farm options")
				weaponPicker(mg)
				UI.dropdown(mg, "Material", "Material to farm (its source mob)", mlabels, function(sel)
					for _, m in ipairs(materials) do if (m.mat .. "  (" .. m.mob .. ")") == sel then M._matMob = m.mob; break end end
				end)
			end

			UI.section(page, "STATS")
			UI.dropdown(page, "Stat", "Stat to level up", M.stats, function(s) M.config.stat = s end)
			UI.slider(page, "Amount", "Points per add", 1, 100, M.config.statAmount, function(v) M.config.statAmount = v end)
			UI.toggle(page, "Auto add points", "Spend points continuously", false, function(s) M.setStatAuto(s) end)
		end

		buildFarm(UI.page("Farm 1"), M.sea1, M.bosses, true, nil)
		buildFarm(UI.page("Farm 2"), M.sea2, M.bosses2, false, M.sea2materials)
		buildFarm(UI.page("Farm 3"), M.sea3, M.bosses3, false, M.sea3materials)
		M.setBuso(true)   -- always on, no button

		Core.register("farm", M)
		return M
	end

	return M
end

genv.__BF_FARM = createFarm()
