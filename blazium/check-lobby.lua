-- Offline verification suite for Deep Claim Blazium Scripted Lobby.
-- Run from repo root: lua5.4 blazium/check-lobby.lua

local ms = 1797190000000.0
system = { get_time_since_epoch = function() return ms end }
dofile("blazium/lobby/main.luau")

local lobby, events, kicks = {}, {}, {}
function lobby:set_state(state) assert(state == "in_game") end
function lobby:broadcast(event, payload)
    assert(event == "deep_claim" and payload.r == 1 and payload.seq == #events + 1)
    -- Strict privacy: no raw user/peer IDs or free text ever leave the lobby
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

-- Create 4-seat table
assert(_on_lobby_created(a, lobby))
_on_peer_joined(a, lobby)
assert(#events == 1 and events[1].kind == "join" and events[1].i == 0)

local s0 = act(a, "sync")
assert(s0.seat == 0 and s0.seed > 0 and s0.count == 1)

-- Reject arbitrary/free-text action types and strip unknown payload keys
assert(act(a, "act", { q = 1, type = "chat", payload = { text = "hi" } }).error)
assert(act(a, "act", { q = 1, type = "bid_claim", payload = { bid = 3, alone = false, chat = "strip me" } }).accepted)
assert(events[2].action_type == "bid_claim" and events[2].payload.bid == 3 and not events[2].payload.chat)

-- Replay-order guard: duplicate q must fail
assert(act(a, "act", { q = 1, type = "bid_pass", payload = {} }).error)

-- Fill remaining 3 human seats, reject 5th
for _, p in ipairs({ b, c, d }) do
    assert(_can_peer_join(p, lobby))
    _on_peer_joined(p, lobby)
end
assert(not _can_peer_join(e, lobby))

-- Leave and reuse seat
_on_peer_leave(b, lobby)
assert(_can_peer_join(e, lobby))
_on_peer_joined(e, lobby)
assert(act(e, "sync").seat == 1)

-- Watchdog kicks silent peers after 20s while keeping pinged peer
ms = ms + 21000
assert(act(a, "ping").now == ms)
_on_lobby_tick(lobby, 1)
assert(kicks[c:get_id()] and kicks[d:get_id()] and kicks[e:get_id()] and not kicks[a:get_id()])

print("ok: Deep Claim Blazium Scripted Lobby passed seats, privacy, payload sanitization, ordering, and watchdog")
