# Keys & Locks: for map and mod makers

Keys & Locks gives your map locked doors that open for whoever carries the right key (or picks the lock). You say which door belongs
where; the mod makes the keys and decides who may open what. Keys are items of the McPuppet Inventory System: a
player only has to carry one. Without the Inventory (or without this mod) every lock is simply open, so your map
still works for everyone.

## Nodes: zone, subzone, room

A node is a place a key can belong to. Nodes form a tree, written with dots, as deep as you like:

```
alcatraz                         the facility          its key opens everything (a grand master)
alcatraz.cellhouse               a zone                a master key for the whole cellhouse
alcatraz.cellhouse.b             a subzone             a master key for B block
alcatraz.cellhouse.b.138         a room                the key of cell 138
```

A player may open a lock of a node when they carry that node's key **or the key of any node above it**. Use short
names without spaces: letters, digits; the dots separate the levels. Start with your map's name so two maps never
share a node.

## Declaring nodes

Everything goes through the registry, and every machine must say it (the host and each player keep their own
registry). `<id>` is the path with `_` for every dot.

```lua
#version 2

local function node(path, name, kind, pickable)
    local id = string.gsub(path, "%.", "_")
    SetString("locks.node." .. id .. ".path", path)
    SetString("locks.node." .. id .. ".name", name)
    if kind then SetString("locks.node." .. id .. ".kind", kind) end     -- "key" (default) or "card"
    if pickable == false then SetString("locks.node." .. id .. ".pickable", "0") end
end

function MyLocks()
    node("mybank", "First Bank")
    node("mybank.vault", "Vault", "card", false)     -- everything under the vault uses keycards and is pick-proof
    node("mybank.vault.inner", "Inner vault")
    node("mybank.offices", "Offices")
    node("mybank.offices.manager", "Manager's office")
end

function server.init() MyLocks() end
function client.init() MyLocks() end
```

Declare every node you want a key for, the upper ones too: a node with nodes under it gets a **master key**
("Master key: Offices"), a node without gets a plain one ("Key: Manager's office"). `kind = "card"` makes it a
keycard; nodes under it are keycards too unless they say `"key"`.

Each node's key is the Inventory item `lock_key_<id>`, e.g. `lock_key_mybank_offices_manager`.

## Lockpicks and pick-proof locks

The mod adds one more item, `lock_pick` ("Lockpick"; the Inventory's store sells it, and you can lay it in a map as
`invitem=lock_pick` or give it like any item). A player without the key who tries a lock while carrying a pick
picks it: a few seconds standing still, one pick used up, and that lock stays open for everybody.

**Every lock can be picked unless you say otherwise.** `locks.node.<id>.pickable = "0"` makes a node pick-proof,
and the nodes under it too unless one of them says `"1"`. If the key is not set anywhere up the tree, the lock is
pickable.

| Key | Who | Meaning |
|---|---|---|
| `locks.node.<id>.pickable` | every machine | `"0"`: pick-proof (inherited downward); `"1"`: pickable again; not set: as the node above, at the top pickable |
| `locks.picked.<id>` | the mod writes (host) | `true` once that node's lock was picked. Clear it to lock it again (a new round) |
| `locks.picktime` | host, optional | seconds a pick takes (5 when not set) |

## What keys are made of

For the Inventory's materials (metal detectors and the like): a key is `brass:8` (a master key `brass:12`) and counts as
metal; a lockpick is `steel:6`; a keycard is `plastic:5 copper:1` but is kept off metal detectors (`.metal = false`).

## Handing out keys

- In the map: a body tagged `invitem=lock_key_<id>` is that key lying there to be picked up (hang it on a key board,
  leave it in a desk).
- From a script, on the host: `SetString("inventory.give." .. player, GetString("inventory.give." .. player) .. " lock_key_<id>")`.
- Take them back with `inventory.take.<player>` (see the Inventory's MODDING.md).

## Doors: two ways

**1. The game's own hinged doors, no script.** Tag the door's dynamic body `lock=<path>`:

```xml
<body tags="lock=mybank.offices.manager" dynamic="true"> ... the door leaf with its hinge joint ... </body>
```

The mod holds it shut. A player with the key presses interact on it to unlock (then it swings as usual); pressing
interact again while it stands closed locks it.

**2. Doors your own script moves** (sliding gates, levers, panels: anything). Ask before you open:

```lua
-- May this player open a lock of this node? Host only.
function LocksMayOpen(player, path)
    if GetInt("locks.api") == 0 or GetBool("locks.free") then return true end
    if not GetBool("inventory.ready." .. player) then return true end
    if GetBool("locks.picked." .. string.gsub(path, "%.", "_")) then return true end     -- somebody picked it
    local q = path
    while q do
        if GetInt("inventory.count." .. player .. ".lock_key_" .. string.gsub(q, "%.", "_")) > 0 then return true end
        q = string.match(q, "^(.*)%.[^.]+$")
    end
    return false
end
```

When you refuse, tell the mod. It shows the player "Locked - needs Key: Manager's office", or, if they carry a
lockpick and the lock is pickable, starts the picking (when it is done `locks.picked.<id>` is true and your rule lets
them in at the next press):

```lua
SetString("locks.deny." .. player, path)
```

## Other keys

| Key | Who | Meaning |
|---|---|---|
| `locks.api` | read | 1 while this mod runs |
| `locks.note.<player>` | host writes | a line of your own about a lock, shown like the "Locked" notice ("The keyhole is covered ...") |
| `locks.free` | host writes | `true`: every lock is open (a game mode between rounds, a sandbox session) |
