"""Verify private-room access and state revisions on an isolated test API."""
import uuid
from datetime import datetime

from integration_api import expect, request


def main():
    suffix = uuid.uuid4().hex[:8]
    users = [
        expect(201, request("POST", "/api/auth/register", {
            "login": f"privacy{suffix}{i}", "name": f"Игрок {i}", "password": "StrongTestPass123!"
        })) for i in range(4)
    ]
    tokens = [user["accessToken"] for user in users]
    room = expect(201, request("POST", "/api/games", {"maxPlayers": 4, "isPrivate": True}, tokens[0]))
    gid, code = room["gameId"], room["joinCode"]
    assert room["isPrivate"] is True
    listing = expect(200, request("GET", "/api/games?status=waiting&limit=100", token=tokens[1]))
    assert all(item["gameId"] != gid for item in listing["items"])
    expect(404, request("POST", f"/api/games/{gid}/join", token=tokens[1]))
    expect(403, request("GET", f"/api/games/{gid}/state", token=tokens[1]))
    found = expect(200, request("GET", f"/api/games/by-code/{code}", token=tokens[1]))
    assert found["gameId"] == gid
    initial = expect(200, request("GET", f"/api/games/{gid}/state", token=tokens[0]))
    assert initial["isPrivate"] and isinstance(initial["stateVersion"], int)
    assert datetime.fromisoformat(initial["snapshotAt"]) >= datetime.fromisoformat(initial["stateChangedAt"])
    expect(200, request("POST", f"/api/games/by-code/{code}/join", token=tokens[1]))
    joined = expect(200, request("GET", f"/api/games/{gid}/state", token=tokens[0]))
    assert joined["stateVersion"] > initial["stateVersion"]
    assert datetime.fromisoformat(joined["stateChangedAt"]) >= datetime.fromisoformat(initial["stateChangedAt"])
    mine = expect(200, request("GET", "/api/me/games?status=waiting", token=tokens[1]))
    assert any(r["gameId"] == gid and r["isPrivate"] for r in mine["items"])
    for token in tokens[2:]:
        expect(200, request("POST", f"/api/games/by-code/{code}/join", token=token))
    active = expect(200, request("GET", f"/api/games/{gid}/state", token=tokens[0]))
    assert active["status"] == "active" and active["stateVersion"] > joined["stateVersion"]
    again = expect(200, request("GET", f"/api/games/{gid}/state", token=tokens[0]))
    assert again["stateVersion"] >= active["stateVersion"]
    print("PASS: private room visibility, code-only join, access and state revisions")


if __name__ == "__main__":
    main()
