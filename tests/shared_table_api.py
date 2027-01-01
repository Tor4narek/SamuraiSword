"""Verify shared-table privacy, controller reconnects and concurrent readiness on a test stack."""
from concurrent.futures import ThreadPoolExecutor
import uuid

from integration_api import expect, request


def main():
    suffix = uuid.uuid4().hex[:8]
    users = [
        expect(201, request("POST", "/api/auth/register", {
            "login": f"table{suffix}{i}", "name": f"Table player {i}", "password": "TableTestPass123!"
        }))
        for i in range(5)
    ]
    tokens = [user["accessToken"] for user in users]
    host = tokens[0]
    room = expect(201, request("POST", "/api/games", {
        "maxPlayers": 4, "mode": "shared_table", "actionSeconds": 90, "reactionSeconds": 30
    }, host))
    assert room["isPrivate"] and room["mode"] == "shared_table"
    game = f"/api/games/{room['gameId']}"
    join = f"/api/games/by-code/{room['joinCode']}/join"
    table = f"{game}/table-state"
    ready = f"{game}/controller/ready"

    assert expect(200, request("POST", join, token=host))["playerId"] == room["playerId"]
    expect(403, request("GET", table, token=tokens[1]))
    expect(404, request("POST", f"{game}/join", token=tokens[1]))
    for token in tokens[1:4]:
        assert expect(200, request("POST", join, token=token))["status"] == "waiting"
    expect(409, request("POST", join, token=tokens[4]))
    lobby = expect(200, request("GET", table, token=host))
    assert lobby["status"] == "waiting"
    assert len(lobby["players"]) == 4
    assert all(set(player) == {"seat", "name", "ready"} and not player["ready"] for player in lobby["players"])
    expect(409, request("POST", f"{game}/start", token=host))
    expect(400, request("PUT", ready, {}, token=host))

    with ThreadPoolExecutor(max_workers=5) as workers:
        updates = list(workers.map(
            lambda token: expect(200, request("PUT", ready, {"ready": True}, token)),
            [*tokens[:4], host],
        ))
    assert sum(update["autoStarted"] for update in updates) == 1
    active = expect(200, request("GET", table, token=host))
    assert active["status"] == "active"
    assert active["turn"]["number"] == 1
    assert set(active) == {"gameId", "status", "stateVersion", "snapshotAt", "turn", "played", "responding", "response"}
    expect(403, request("GET", table, token=tokens[2]))
    expect(409, request("POST", join, token=tokens[4]))
    assert expect(200, request("POST", join, token=host))["playerId"] == room["playerId"]
    for token in tokens[:4]:
        state = expect(200, request("GET", f"{game}/state", token=token))
        assert state["mode"] == "shared_table"
        assert state["me"]["hand"] and state["me"]["role"]
        assert len(state["players"]) == 4

    larger = expect(201, request("POST", "/api/games", {"maxPlayers": 6, "mode": "shared_table"}, host))
    game = f"/api/games/{larger['gameId']}"
    join = f"/api/games/by-code/{larger['joinCode']}/join"
    for token in tokens[1:4]:
        expect(200, request("POST", join, token=token))
    for token in tokens[:4]:
        assert expect(200, request("PUT", f"{game}/controller/ready", {"ready": True}, token))["status"] == "waiting"
    expect(403, request("POST", f"{game}/start", token=tokens[1]))
    assert expect(200, request("POST", f"{game}/start", token=host))["status"] == "active"
    print("PASS: shared room, account reconnect, concurrent readiness, manual start, public projection, private controllers")


if __name__ == "__main__":
    main()
