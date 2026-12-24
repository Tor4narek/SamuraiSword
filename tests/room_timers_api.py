"""Verify room timers against a disposable migrated API and database."""
import uuid

from integration_api import expect, request


def main():
    suffix = uuid.uuid4().hex[:8]
    users = [expect(201, request("POST", "/api/auth/register", {
        "login": f"timer{suffix}{i}", "name": f"Timer {i}", "password": "TimerTest123!"
    })) for i in range(4)]
    tokens = [user["accessToken"] for user in users]
    for action, reaction in [(0, 20), (60, 3601), (-1, 15)]:
        expect(400, request("POST", "/api/games", {
            "maxPlayers": 4, "actionSeconds": action, "reactionSeconds": reaction
        }, tokens[0]))
    room = expect(201, request("POST", "/api/games", {
        "maxPlayers": 4, "isPrivate": True, "actionSeconds": 90, "reactionSeconds": 30
    }, tokens[0]))
    assert (room["actionSeconds"], room["reactionSeconds"]) == (90, 30)
    gid = room["gameId"]
    for token in tokens[1:]:
        expect(200, request("POST", f"/api/games/by-code/{room['joinCode']}/join", token=token))
    for token in tokens:
        state = expect(200, request("GET", f"/api/games/{gid}/state", token=token))
        assert (state["actionSeconds"], state["reactionSeconds"]) == (90, 30)
        assert 0 < state["turn"]["actionSecondsRemaining"] <= 90
    print("PASS: room timers, validation, private join, persisted state and turn timer")


if __name__ == "__main__":
    main()
