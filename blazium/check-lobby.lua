-- Offline verification suite for Deep Claim Arcade Digging Battler Scripted Lobby.
-- Run from repo root: lua5.4 blazium/check-lobby.lua

local ms = 1797190000000.0
system = { get_time_since_epoch = function() return ms end }
dofile("blazium/lobby/main.luau")

local lobby, events, kicks = {}, {}, {}
function lobby:set_state(state) assert(state == "in_game") end
function lobby:broadcast(event, payload)
    assert(event == "deep_claim" and payload.r == 1 and payload.seq == #events + 1)
    assert(not payload.id and not payload.user_id and not payload.peer_id and not payload.chat)
    events[#events + 1] = payload
    return true
end
function lobby:kick(id, reason) kicks[id] = reason end

local function user(n)
    return { get_id = function() return "private-user-" .. n end }
end

local a, b, c, d, e = user(1), user(2), user(3), user(4), user(5)
local function act(peer, id, params)
    assert(_can_peer_action(peer, lobby, id))
    return on_action(peer, lobby, { action_id = id, params = params or {} })
end

assert(_on_lobby_created(a, lobby))
_on_peer_joined(a, lobby)
assert(#events == 1 and events[1].kind == "join" and events[1].i == 0)

local s0 = act(a, "sync")
assert(s0.seat == 0 and s0.seed > 0 and s0.count == 1)

-- Reject arbitrary/free-text action types and strip unknown payload keys
assert(act(a, "act", { q = 1, type = "chat", payload = { text = "hi" } }).error)
assert(act(a, "act", { q = 1, type = "move", payload = { dx = 100, dy = -50, tick = 12, chat = "strip" } }).accepted)
assert(events[2].action_type == "move" and events[2].payload.dx == 100 and not events[2].payload.chat)
assert(act(a, "act", { q = 2, type = "blast", payload = { tick = 20 } }).accepted)
assert(act(a, "act", { q = 1, type = "dash", payload = {} }).error)

for _, p in ipairs({ b, c, d }) do
    assert(_can_peer_join(p, lobby))
    _on_peer_joined(p, lobby)
end
assert(not _can_peer_join(e, lobby))

_on_peer_leave(b, lobby)
assert(_can_peer_join(e, lobby))
_on_peer_joined(e, lobby)
assert(act(e, "sync").seat == 1)

ms = ms + 21000
assert(act(a, "ping").now == ms)
_on_lobby_tick(lobby, 1)
assert(kicks[c:get_id()] and kicks[d:get_id()] and kicks[e:get_id()] and not kicks[a:get_id()])

print("ok: Deep Claim Arcade Scripted Lobby passed seats, privacy, payload sanitization, ordering, and watchdog")
