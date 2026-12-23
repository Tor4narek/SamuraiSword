"""Exercise all card forms through HTTP on a disposable game with DB test fixtures."""
import subprocess
import time
import uuid

from integration_api import expect, request


def sql(statement):
    run = subprocess.run(
        ["docker", "exec", "samurai-sword-postgres", "psql", "-At", "-v", "ON_ERROR_STOP=1", "-U", "samurai", "-d", "samurai_sword", "-c", statement],
        capture_output=True, text=True, check=True,
    )
    lines = [line.strip() for line in run.stdout.splitlines() if line.strip()]
    return next((line for line in reversed(lines) if line.isdigit()), lines[-1] if lines else "")


def main():
    suffix = uuid.uuid4().hex[:10]
    users = [expect(201, request("POST", "/api/auth/register", {
        "login": f"cards{suffix}{i}", "name": f"Cards Player {i}", "password": "StrongTestPass123!"
    })) for i in range(4)]
    game = expect(201, request("POST", "/api/games", {"maxPlayers": 4}, users[0]["accessToken"]))
    gid = game["gameId"]
    for user in users[1:]:
        expect(200, request("POST", f"/api/games/{gid}/join", token=user["accessToken"]))
    states = [expect(200, request("GET", f"/api/games/{gid}/state", token=u["accessToken"])) for u in users]
    actor_id = states[0]["turn"]["playerId"]
    actor_index = next(i for i, state in enumerate(states) if state["me"]["playerId"] == actor_id)
    token = users[actor_index]["accessToken"]
    target_index = (actor_index + 1) % 4
    target_id = states[target_index]["me"]["playerId"]
    sql(f"UPDATE turns SET deadline_at=now()+interval '10 minutes' WHERE game_id={gid} AND ended_at IS NULL")
    sql(f"UPDATE game_sessions SET turn_duration_seconds=120,reaction_duration_seconds=120 WHERE id={gid}")

    def card(effect_code, holder=actor_id, location="Hand"):
        assert effect_code.replace("_", "").isalnum()
        return int(sql(f"INSERT INTO card_instances(game_id,card_id,location,holder_player_id) "
                       f"SELECT {gid},id,'{location}',{holder} FROM cards WHERE effect_code='{effect_code}' RETURNING id"))

    def play_action(code, fields=None):
        body = {"cardInstanceId": card(code)}
        body.update(fields or {})
        response = expect(200, request("POST", f"/api/games/{gid}/cards/action", body, token))
        assert response["effectCode"] == code
        assert isinstance(response["pendingDecisionIds"], list)
        if response["pendingDecisionIds"]:
            for decision_number in range(len(response["pendingDecisionIds"])):
                if decision_number == 0:
                    # Pending decisions may have waited longer than their stored
                    # enqueue timestamp; activation must grant a fresh interval.
                    sql(f"UPDATE pending_decisions SET deadline_at=now()-interval '1 second' "
                        f"WHERE effect_id={response['effectId']} AND status='Pending'")
                for user in users:
                    state = expect(200, request("GET", f"/api/games/{gid}/state", token=user["accessToken"]))
                    if state["decision"]:
                        assert state["requiresResponse"]
                        assert state["decision"]["sourcePlayerId"] == actor_id
                        assert state["decision"]["cardName"]
                        assert state["decision"]["secondsRemaining"] >= 100
                        assert "deadlineAt" not in state["decision"]
                        assert state["turn"]["phase"] == "waiting_reaction"
                        assert state["turn"]["actionSecondsRemaining"] is None
                        choice = "accept"
                        answer = {"choice": choice}
                        if decision_number == 0 and code in ("battle_cry", "jujutsu"):
                            choice = "parry" if code == "battle_cry" else "discard_weapon"
                            defense = card("parry" if code == "battle_cry" else "shuriken", state["me"]["playerId"])
                            answer = {"choice": choice, "cardInstanceId": defense}
                        result = expect(200, request("POST", f"/api/games/{gid}/decisions/{state['decision']['decisionId']}",
                                                     answer, user["accessToken"]))
                        assert result["resolved"] and result["gameStatus"] in ("active", "finished")
                        break
                else:
                    raise AssertionError("No active decision")
        return response

    # Blue cards remain public, including duplicate properties.
    first = card("focus")
    second = card("focus")
    expect(200, request("POST", f"/api/games/{gid}/cards/property", {"cardInstanceId": first}, token))
    prop = expect(200, request("POST", f"/api/games/{gid}/cards/property", {"cardInstanceId": second}, token))
    assert prop["copiesInPlay"] >= 2
    assert expect(200, request("GET", f"/api/games/{gid}/state", token=token))["turn"]["actionSecondsRemaining"] >= 110
    table_card = card("armor", target_id, "Table")
    state = expect(200, request("GET", f"/api/games/{gid}/state", token=token))
    assert any(c["cardInstanceId"] == table_card for p in state["players"] for c in p["table"])

    play_action("rest", {"targetPlayerId": target_id})
    play_action("trick", {"targetPlayerId": target_id})
    play_action("geisha", {"targetPlayerId": target_id, "targetZone": "table", "targetCardInstanceId": table_card})
    play_action("geisha", {"targetPlayerId": target_id, "targetZone": "hand"})
    play_action("tea_ceremony")
    play_action("battle_cry")
    play_action("jujutsu")

    # An attack creates the target's own decision; accepting it resolves damage.
    weapon_id = card("naginata")
    attack = expect(200, request("POST", f"/api/games/{gid}/cards/weapon", {"cardInstanceId": weapon_id, "targetPlayerId": target_id}, token))
    assert attack["decisionId"] and attack["reactionSecondsRemaining"] >= 100
    target_state = expect(200, request("GET", f"/api/games/{gid}/state", token=users[target_index]["accessToken"]))
    assert target_state["requiresResponse"]
    assert target_state["decision"]["decisionId"] == attack["decisionId"]
    assert target_state["decision"]["sourcePlayerId"] == actor_id
    assert target_state["decision"]["cardInstanceId"] == weapon_id
    assert target_state["decision"]["secondsRemaining"] >= 100
    assert target_state["turn"]["actionSecondsRemaining"] is None
    assert not expect(200, request("GET", f"/api/games/{gid}/state", token=token))["requiresResponse"]
    sql(f"UPDATE turns SET deadline_at=now()-interval '1 second' WHERE game_id={gid} AND ended_at IS NULL")
    time.sleep(2.2)
    waiting_state = expect(200, request("GET", f"/api/games/{gid}/state", token=users[target_index]["accessToken"]))
    assert waiting_state["turn"]["phase"] == "waiting_reaction" and waiting_state["requiresResponse"]
    decision = expect(200, request("POST", f"/api/games/{gid}/decisions/{attack['decisionId']}",
                                   {"choice": "accept"}, users[target_index]["accessToken"]))
    assert decision["resolved"]
    expect(404, request("POST", f"/api/games/{gid}/decisions/{attack['decisionId']}",
                        {"choice": "accept"}, users[target_index]["accessToken"]))
    assert expect(200, request("GET", f"/api/games/{gid}/state", token=token))["turn"]["actionSecondsRemaining"] >= 110
    next_index = (actor_index + 2) % 4
    next_target = states[next_index]["me"]["playerId"]
    defense = card("parry", next_target)
    second_weapon = card("naginata")
    second_attack = expect(200, request("POST", f"/api/games/{gid}/cards/weapon", {"cardInstanceId": second_weapon, "targetPlayerId": next_target}, token))
    expect(200, request("POST", f"/api/games/{gid}/decisions/{second_attack['decisionId']}",
                        {"choice": "parry", "cardInstanceId": defense}, users[next_index]["accessToken"]))

    sql(f"UPDATE player_sessions SET honor_tokens=0 WHERE id={target_id} AND game_id={gid}")
    sql(f"CALL game_internal.check_game_finished({gid},{target_id},'honor_depleted')")
    result = expect(200, request("GET", f"/api/games/{gid}/result", token=token))
    assert result["winnerTeam"] and len(result["players"]) == 4 and result["teamScores"]
    final_state = expect(200, request("GET", f"/api/games/{gid}/state", token=token))
    assert final_state["status"] == "finished" and all(p["role"] for p in final_state["players"])
    print(f"PASS: all 6 actions, Geisha variants, stacked properties, weapon/decision variants, result; gameId={gid}")


if __name__ == "__main__":
    main()
