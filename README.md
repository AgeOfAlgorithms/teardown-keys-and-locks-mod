# Keys & Locks - keys, keycards and lockpicks for any map

![Keys & Locks](preview.jpg)

On the Steam Workshop: [Keys & Locks](https://steamcommunity.com/sharedfiles/filedetails/?id=3849008577)

Locked doors that open for whoever carries the right key. A map says which door belongs to which zone, subzone and room; this mod makes the keys and decides who may open what.

**Needs the [McPuppet Inventory System](https://steamcommunity.com/sharedfiles/filedetails/?id=3840357667)**: keys and lockpicks are its items. Without it every lock is simply open, and nothing breaks. On a map that declares no locks the mod does nothing.

## How it works
- A key only has to be **in your inventory**. Walk up to the door and press **E**.
- A **room key** opens its room. A **master key** opens everything under its zone or subzone. The top key of a map opens everything.
- Maps can use **keycards** instead of keys for any zone. They work the same way.
- No key? With a **lockpick** in your inventory, press E on the locked door and stand still for a few seconds. The pick is used up and the lock stays open for everybody. The Inventory's store sells lockpicks for 120 gold.
- Some locks are **pick-proof** (a vault, a security door): the map decides. The notice tells you.
- Keys lie where the map put them (a key board, a desk) and can be dropped, picked up and carried like any item.

## Multiplayer
The host turns it on under Global mods, together with the McPuppet Inventory System.

## For map and mod makers
Everything goes through the registry; nothing to include. Declare your places as a tree written with dots, on every machine (server.init and client.init):

```lua
local function node(path, name, kind, pickable)
    local id = string.gsub(path, "%.", "_")
    SetString("locks.node." .. id .. ".path", path)
    SetString("locks.node." .. id .. ".name", name)
    if kind then SetString("locks.node." .. id .. ".kind", kind) end              -- "key" (default) or "card"
    if pickable == false then SetString("locks.node." .. id .. ".pickable", "0") end
end

node("mybank", "First Bank")
node("mybank.offices", "Offices")
node("mybank.offices.manager", "Manager's office")
node("mybank.vault", "Vault", "card", false)      -- keycards, and it cannot be picked
```
- Each node's key is the Inventory item `lock_key_<id>` (the path with _ for the dots). Lay it in the map as a body tagged `invitem=lock_key_<id>`, or hand it out with `inventory.give.<player>`.
- A node with nodes under it gets a master key. **kind** and **pickable** are inherited from the node above when left out; when nobody says anything, a lock is a key lock and can be picked.
- **The game's own hinged doors, no script:** tag the door's dynamic body `lock=<path>`. The mod holds it shut until a player with the key (or a pick) presses E; E again while it stands closed locks it.
- **Doors your own script moves:** ask the rule before you open, and report a refusal with `locks.deny.<player>` = the path; the mod shows the notice or starts the picking. The rule is 15 lines; it is in **API.md** in the mod's folder, with everything else.
- **locks.free** = true (host) opens every lock, for a game mode between rounds.

## Community

Join the [Discord community](https://discord.gg/gNpRewdkxf) to post bug reports and suggestions.

## Install

Subscribe on the [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3849008577), or clone this repository into
`Documents/Teardown/mods/keys and locks`. Enable it under **Global mods** (in multiplayer the host does).

## Credits

Made by AgeOfAlgorithms and Claude (Anthropic). MIT licence.
