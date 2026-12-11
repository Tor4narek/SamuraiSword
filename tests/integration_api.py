"""Live API smoke test. Run against docker compose up -d --build."""
import json
import urllib.error
import urllib.request
import uuid

BASE = "http://localhost:8089"


def request(method, path, body=None, token=None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(BASE + path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=15) as response:
            raw = response.read()
            return response.status, json.loads(raw) if raw else None
    except urllib.error.HTTPError as ex:
        raw = ex.read()
        return ex.code, json.loads(raw) if raw else None


def expect(status, actual):
    assert actual[0] == status, f"Expected {status}, got {actual}"
    return actual[1]


def main():
    swagger = expect(200, request("GET", "/swagger/v1/swagger.json"))
    assert len(swagger["paths"]) == 18, len(swagger["paths"])
    assert "/api/games/{gameId}/events" in swagger["paths"]
    assert swagger["components"]["schemas"]["DecisionChoice"]["enum"] == ["parry", "accept", "discard_weapon"]
    assert swagger["components"]["schemas"]["CardTargetZone"]["enum"] == ["hand", "table"]
    suffix = uuid.uuid4().hex[:10]
    users = []
    for i in range(4):
        login = f"test{suffix}{i}"
        session = expect(201, request("POST", "/api/auth/register", {
            "login": login, "name": f"Player {i}", "password": "StrongTestPass123!"
        }))
        assert isinstance(session["games"], list)
        users.append(session)
        relogin = expect(200, request("POST", "/api/auth/login", {
            "login": login, "password": "StrongTestPass123!"
        }))
        assert relogin["user"]["id"] == session["user"]["id"]
        expect(401, request("POST", "/api/auth/login", {"login": login, "password": "wrong"}))
        expect(200, request("GET", "/api/me", token=session["accessToken"]))

    expect(401, request("GET", "/api/games"))
    token = users[0]["accessToken"]
    expect(200, request("GET", "/api/games?status=waiting&limit=5&offset=0", token=token))
    expect(400, request("GET", "/api/games?limit=0", token=token))
    game = expect(201, request("POST", "/api/games", {"maxPlayers": 4}, token))
    game_id = game["gameId"]
    code = game["joinCode"]
    assert len(code) == 6 and all(c in "ABCDEFGHJKLMNPQRSTUVWXYZ23456789" for c in code)
    expect(200, request("GET", f"/api/games/by-code/{code}", token=token))
    expect(200, request("GET", f"/api/games/{game_id}/state", token=token))
    for i in range(1, 4):
        joined = expect(200, request("POST", f"/api/games/{game_id}/join", token=users[i]["accessToken"]))
        assert joined["playerCount"] == i + 1
    assert joined["autoStarted"] and joined["status"] == "active"
    states = [expect(200, request("GET", f"/api/games/{game_id}/state", token=u["accessToken"])) for u in users]
    assert len(states[0]["players"]) == 4
    assert states[0]["serverTime"]
    assert "deadlineAt" not in states[0]["turn"]
    assert states[0]["turn"]["actionSecondsRemaining"] > 0
    assert all("table" in p for p in states[0]["players"])
    assert all(s["me"]["role"] for s in states)
    assert all(len(s["me"]["hand"]) >= 4 for s in states)
    shogun = next(p["playerId"] for p in states[0]["players"] if p["role"] == "shogun")
    assert all(all(p["role"] is None or p["playerId"] == shogun for p in s["players"]) for s in states)
    turn_player = states[0]["turn"]["playerId"]
    current_index = next(i for i, s in enumerate(states) if s["me"]["playerId"] == turn_player)
    current = users[current_index]["accessToken"]
    expect(200, request("GET", "/api/me/games?status=active", token=current))
    expect(404, request("GET", f"/api/games/{game_id}/result", token=current))
    expect(400, request("POST", f"/api/games/{game_id}/cards/action", {"cardInstanceId": 1, "unexpected": True}, current))

    hand = states[current_index]["me"]["hand"]
    properties = [c for c in hand if c["type"] == "property"]
    if properties:
        played = expect(200, request("POST", f"/api/games/{game_id}/cards/property", {"cardInstanceId": properties[0]["cardInstanceId"]}, current))
        assert played["propertyCode"]

    no_target = [c for c in hand if c["effectCode"] in ("battle_cry", "jujutsu", "tea_ceremony")]
    if no_target:
        action = expect(200, request("POST", f"/api/games/{game_id}/cards/action", {"cardInstanceId": no_target[0]["cardInstanceId"]}, current))
        if action["status"] == "waiting_decision":
            for _ in range(3):
                states = [expect(200, request("GET", f"/api/games/{game_id}/state", token=u["accessToken"])) for u in users]
                responder = next(((u["accessToken"], s["decision"]) for u, s in zip(users, states) if s["decision"]), None)
                if responder is None:
                    break
                expect(200, request("POST", f"/api/games/{game_id}/decisions/{responder[1]['decisionId']}", {"choice": "accept"}, responder[0]))

    end = expect(200, request("POST", f"/api/games/{game_id}/turn/end", token=current))
    assert "discardRequired" in end
    if end["discardRequired"]:
        latest = expect(200, request("GET", f"/api/games/{game_id}/state", token=current))
        card_ids = [c["cardInstanceId"] for c in latest["me"]["hand"][:end["discardRequired"]]]
        expect(200, request("POST", f"/api/games/{game_id}/turn/discard", {"cardInstanceIds": card_ids}, current))

    lobby = expect(201, request("POST", "/api/games", {"maxPlayers": 7}, token))
    lobby_id = lobby["gameId"]
    expect(200, request("POST", f"/api/games/{lobby_id}/join", token=users[1]["accessToken"]))
    expect(204, request("DELETE", f"/api/games/{lobby_id}/players/me", token=token))
    lobby_state = expect(200, request("GET", f"/api/games/by-code/{lobby['joinCode']}", token=users[1]["accessToken"]))
    assert lobby_state["hostUserId"] == users[1]["user"]["id"]
    for i in (0, 2, 3):
        expect(200, request("POST", f"/api/games/{lobby_id}/join", token=users[i]["accessToken"]))
    expect(403, request("POST", f"/api/games/{lobby_id}/start", token=token))
    expect(200, request("POST", f"/api/games/{lobby_id}/start", token=users[1]["accessToken"]))
    expect(200, request("GET", f"/api/games/{lobby_id}/state", token=token))
    print(f"PASS: 18 Swagger routes, auth, auto/manual start, lobby transfer, privacy, cards/decisions, turn; games={game_id},{lobby_id}")


if __name__ == "__main__":
    main()
