#version 2
-- Keys & Locks: keys, keycards and lockpicks for any map's doors. A global mod with no doors of its own.
--
-- A map (or any mod) declares NODES - places a key can belong to - as a tree written with dots:
--     facility.zone.subzone.room          e.g. alcatraz.cellhouse.b.utility
-- and says which door belongs to which node. A player may open a door of node P when he carries the key of P or of
-- any node above it (the key of "alcatraz.cellhouse" opens everything in the cellhouse: a master key), or when that
-- lock has been picked. Keys and lockpicks are items of the McPuppet Inventory System; carrying one is enough.
--
-- The API (registry; details and copy-paste code in API.md):
--   locks.api = 1                                        (host and clients) this mod runs
--   locks.node.<id>.path = "alcatraz.cellhouse.b"        declare a node, on EVERY machine (server.init and client.init);
--   locks.node.<id>.name = "B block"                     <id> = the path with _ for every dot
--   locks.node.<id>.kind = "key" | "card"                optional; left out: its parent's kind, at the top "key"
--   locks.node.<id>.pickable = "0"                       optional: this lock (and those under it, unless they say "1")
--                                                        cannot be picked. Left out everywhere: pickable
--   -> the item lock_key_<id> ("Key: ..", "Master key: .." for a node with nodes under it, "Keycard: ..").
--      Hand it out with inventory.give.<player>, or lay it in the map: a body tagged invitem=lock_key_<id>.
--   The item lock_pick ("Lockpick", in the Inventory's store): a player without the key who tries a pickable lock
--   picks it - a few seconds standing still, one pick used up - and it stays open for everybody:
--   locks.picked.<id> = true                             (host) that node's lock is picked; clear the key to relock
--   locks.picktime = 5                                   (host, optional) seconds a pick takes
--   locks.free = true                                    (host) every lock is open (a game mode's choice)
--   locks.note.<player> = "<text>"                       (host) a map's own word about a lock, shown the same way
--   locks.deny.<player> = "<path>"                       (host) a map's script refused that player: this mod shows
--                                                        "Locked - needs Key: .." or starts the picking
--   A door body tagged lock=<path> that is DYNAMIC (a hinged door of any map) is held shut by this mod until a
--   player with the key (or a pick) presses interact on it; pressing again while it stands closed locks it. Static
--   bodies with the tag are left to the map's own script (it moves them; it asks with the rule above).

local nodes = {}            -- id -> {path, name, kind, parent id, kids, label, pickable}
local scanT = 0
local held = {}             -- (server) body -> {path, home, locked}
local picking = {}          -- (server) player -> {path, t, total, pos, body}
local note = nil            -- (client) {text, t, bar = {t, total}}
local sndDeny, sndOpen, sndPick

local function idOf(path) return (string.gsub(path, "%.", "_")) end

local function parentPath(path)
	return string.match(path, "^(.*)%.[^.]+$")
end

local function pickItem()
	local k = "inventory.items.lock_pick"
	SetString(k .. ".name", "Lockpick")
	SetString(k .. ".kind", "misc")
	SetInt(k .. ".stack", 5)
	SetInt(k .. ".price", 120)
	SetString(k .. ".icon", "icons/pick.png")
	SetString(k .. ".drop", "vox/pick.vox")
	SetString(k .. ".materials", "steel:6")                         -- (what it is made of: the Inventory's metal detectors)
end

local function scan()
	local list = ListKeys("locks.node") or {}
	local changed = false
	for _, id in ipairs(list) do
		local path = GetString("locks.node." .. id .. ".path")
		if path ~= "" and not nodes[id] then
			nodes[id] = {path = path, kids = 0}
			changed = true
		end
	end
	if not changed then return end
	for id, n in pairs(nodes) do n.kids = 0 end
	for id, n in pairs(nodes) do
		local pp = parentPath(n.path)
		n.parent = pp and idOf(pp) or nil
		if n.parent and nodes[n.parent] then nodes[n.parent].kids = nodes[n.parent].kids + 1 end
	end
	for id, n in pairs(nodes) do
		local name = GetString("locks.node." .. id .. ".name")
		if name == "" then name = string.match(n.path, "([^.]+)$") end
		local kind, q = "", id
		while q and kind == "" do                                -- its own kind, else the nearest one above
			kind = GetString("locks.node." .. q .. ".kind")
			q = nodes[q] and nodes[q].parent
		end
		if kind ~= "card" then kind = "key" end
		local pk
		pk, q = "", id
		while q and pk == "" do                                  -- pickable: its own word, else the nearest one above
			pk = GetString("locks.node." .. q .. ".pickable")
			q = nodes[q] and nodes[q].parent
		end
		n.pickable = not (pk == "0" or pk == "false" or pk == "no")     -- (nothing said anywhere: pickable)
		n.name, n.kind = name, kind
		local master = n.kids > 0
		local label = (kind == "card" and (master and "Master keycard: " or "Keycard: ") or (master and "Master key: " or "Key: ")) .. name
		n.label = label
		local k = "inventory.items.lock_key_" .. id
		SetString(k .. ".name", label)
		SetString(k .. ".kind", "misc")
		SetInt(k .. ".stack", 1)
		local art = kind == "card" and (master and "card_master" or "card") or (master and "key_master" or "key")
		SetString(k .. ".icon", "icons/" .. art .. ".png")
		SetString(k .. ".drop", "vox/" .. art .. ".vox")
		-- what it is made of, in grams (the Inventory's "What items are made of"): a brass key - metal, it sets a
		-- metal detector off; a keycard - plastic with a copper antenna, but kept off the detectors (.metal = false), so
		-- a card is the way to carry access through a checkpoint unnoticed
		if kind == "card" then
			SetString(k .. ".materials", "plastic:5 copper:1")
			SetBool(k .. ".metal", false)
		else
			SetString(k .. ".materials", master and "brass:12" or "brass:8")
			ClearKey(k .. ".metal")
		end
	end
end

local function hasKey(p, path)
	local q = path
	while q do
		if GetInt("inventory.count." .. p .. ".lock_key_" .. idOf(q)) > 0 then return true end
		q = parentPath(q)
	end
	return false
end

-- May this player open a lock of this node? (The same rule a map's script applies; API.md has it to copy.)
local function mayOpen(p, path)
	if GetBool("locks.free") then return true end
	if not GetBool("inventory.ready." .. p) then return true end     -- (no Inventory serving this player: no keys exist)
	if GetBool("locks.picked." .. idOf(path)) then return true end
	return hasKey(p, path)
end

local function labelOf(path)
	local n = nodes[idOf(path)]
	return n and n.label or ("Key: " .. path)
end

local function pickable(path)
	local n = nodes[idOf(path)]
	if n then return n.pickable end
	return true                                                      -- (a lock nobody declared: pickable)
end

---------------------------------------------------------------------------------------------------- server
function server.init()
	SetInt("locks.api", 1)
	ClearKey("locks.deny")
	ClearKey("locks.note")
	ClearKey("locks.picked")
	pickItem()
	scan()
	for _, b in ipairs(FindBodies("lock", true)) do
		local path = GetTagValue(b, "lock")
		if path ~= "" and IsBodyDynamic(b) then
			held[b] = {path = path, home = GetBodyTransform(b), locked = true}
			SetBodyDynamic(b, false)
			SetTag(b, "interact", "Locked")
		end
	end
end

local function atHome(b, h)
	local t = GetBodyTransform(b)
	if VecLength(VecSub(t.pos, h.home.pos)) > 0.25 then return false end
	local f0 = TransformToParentVec(h.home, Vec(0, 0, 1))
	local f1 = TransformToParentVec(t, Vec(0, 0, 1))
	return VecDot(f0, f1) > 0.96
end

local function release(b, h)
	h.locked = false
	SetBodyDynamic(b, true)
	SetBodyActive(b, true)
	SetTag(b, "interact", "Lock")
end

-- A player without the key tried this lock: the notice, or (a pick in the pocket, a pickable lock) the picking.
local function refused(p, path, body)
	if picking[p] then return end
	if not pickable(path) then
		ClientCall(p, "client.locksNote", "Locked - needs " .. labelOf(path) .. " (cannot be picked)", false)
	elseif GetInt("inventory.count." .. p .. ".lock_pick") > 0 then
		local total = GetFloat("locks.picktime")
		if total <= 0 then total = 5 end
		picking[p] = {path = path, t = 0, total = total, pos = GetPlayerTransform(p).pos, body = body}
		ClientCall(p, "client.locksPick", total)
	else
		ClientCall(p, "client.locksNote", "Locked - needs " .. labelOf(path) .. " or a lockpick", false)
	end
end

function server.tick(dt)
	scanT = scanT - dt
	if scanT <= 0 then
		scanT = 2
		scan()
	end
	for p, k in pairs(picking) do
		local ok = IsPlayerValid(p) and GetPlayerHealth(p) > 0
		if ok and VecLength(VecSub(GetPlayerTransform(p).pos, k.pos)) > 0.8 then ok = false end
		if not ok then
			picking[p] = nil
			if IsPlayerValid(p) then ClientCall(p, "client.locksNote", "Picking stopped: stand still", false) end
		else
			k.t = k.t + dt
			if k.t >= k.total then
				picking[p] = nil
				local key = "inventory.take." .. p
				SetString(key, GetString(key) .. " lock_pick:1")             -- (the pick is used up)
				SetBool("locks.picked." .. idOf(k.path), true)
				local h = k.body and held[k.body]
				if h and h.locked then release(k.body, h) end
				ClientCall(p, "client.locksNote", "Lock picked", true)
			end
		end
	end
	freeT = (freeT or 0) - dt
	if freeT <= 0 and next(held) then                               -- nobody can hold a key (no Inventory serving
		freeT = 1                                                    -- anyone, or locks.free): held doors hang loose
		local served = false
		for _, p in ipairs(GetAllPlayers()) do served = served or GetBool("inventory.ready." .. p) end
		if GetBool("locks.free") or (not served and GetTime() > 12) then
			for b, h in pairs(held) do
				if h.locked and IsHandleValid(b) then release(b, h) end
			end
		end
	end
	for _, p in ipairs(GetAllPlayers()) do
		local msg = GetString("locks.note." .. p)
		if msg ~= "" then                                            -- a map's own word about a lock
			SetString("locks.note." .. p, "")
			ClientCall(p, "client.locksNote", msg, false)
		end
		local d = GetString("locks.deny." .. p)
		if d ~= "" then                                              -- a map's script refused this player
			SetString("locks.deny." .. p, "")
			refused(p, d, nil)
		end
		if next(held) and InputPressed("interact", p) and GetPlayerHealth(p) > 0 then
			local b = GetPlayerInteractBody(p)
			local h = held[b]
			if h then
				if not mayOpen(p, h.path) then
					refused(p, h.path, b)
				elseif h.locked then
					release(b, h)
					ClientCall(p, "client.locksNote", "Unlocked", true)
				elseif atHome(b, h) then
					h.locked = true
					SetBool("locks.picked." .. idOf(h.path), false)
					SetBodyTransform(b, h.home)
					SetBodyVelocity(b, Vec(0, 0, 0))
					SetBodyAngularVelocity(b, Vec(0, 0, 0))
					SetBodyDynamic(b, false)
					SetTag(b, "interact", "Locked")
					ClientCall(p, "client.locksNote", "Locked", true)
				else
					ClientCall(p, "client.locksNote", "Close the door to lock it", false)
				end
			end
		end
	end
end

---------------------------------------------------------------------------------------------------- client
function client.init()
	SetInt("locks.api", 1)
	pickItem()
	scan()
	sndDeny = LoadSound("metal/hit-s1.ogg")
	sndOpen = LoadSound("clickdown.ogg")
	sndPick = LoadSound("clickup.ogg")
end

function client.locksNote(text, ok)
	note = {text = text, t = 2.2}
	local at = GetPlayerEyeTransform(GetLocalPlayer()).pos
	PlaySound(ok and sndOpen or sndDeny, at, ok and 0.7 or 0.5)
end

function client.locksPick(total)
	note = {text = "Picking the lock - stand still", t = total + 0.3, bar = {t = 0, total = total, tick = 0}}
end

function client.tick(dt)
	scanT = scanT - dt
	if scanT <= 0 then
		scanT = 2
		scan()
	end
	if note then
		note.t = note.t - dt
		if note.bar then
			note.bar.t = note.bar.t + dt
			note.bar.tick = note.bar.tick - dt
			if note.bar.tick <= 0 then                               -- the pick scratching in the lock
				note.bar.tick = 0.45
				PlaySound(sndPick, GetPlayerEyeTransform(GetLocalPlayer()).pos, 0.4)
			end
		end
		if note.t <= 0 then note = nil end
	end
end

function client.draw()
	if not note then return end
	UiPush()
	UiTranslate(UiCenter(), UiHeight() * 0.62)
	UiAlign("center middle")
	UiFont("bold.ttf", 26)
	local a = math.min(1, note.t / 0.4)
	UiColor(0, 0, 0, 0.55 * a)
	local w = UiGetTextSize(note.text)
	UiRect(w + 36, 44)
	UiColor(1, 1, 1, a)
	UiText(note.text)
	if note.bar then
		local f = math.max(0, math.min(1, note.bar.t / note.bar.total))
		UiTranslate(0, 34)
		UiColor(0, 0, 0, 0.55 * a)
		UiRect(w + 36, 10)
		UiAlign("left middle")
		UiTranslate(-(w + 36) / 2, 0)
		UiColor(0.95, 0.8, 0.3, a)
		UiRect((w + 36) * f, 10)
	end
	UiPop()
end
