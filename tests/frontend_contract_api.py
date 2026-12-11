"""Verify the frontend's real HTTP contract, privacy and game-rule edge cases in Docker.

Test-only games and cards are created here, never as runtime frontend fallbacks.
"""
import json
import subprocess
import time
import uuid
from pathlib import Path
from integration_api import request, expect


def sql(statement):
    result = subprocess.run(['docker', 'exec', 'samurai-sword-postgres', 'psql', '-U', 'samurai', '-d', 'samurai_sword', '-tA', '-c', statement], capture_output=True, text=True, check=True)
    lines = [line.strip() for line in result.stdout.splitlines() if line.strip()]
    return next((line for line in reversed(lines) if line.isdigit()), lines[-1] if lines else '')


def main():
    suffix = uuid.uuid4().hex[:9]
    users = [expect(201, request('POST', '/api/auth/register', {'login': f'contract{suffix}{i}', 'name': f'Контракт {i}', 'password': 'ContractTestPassword!'})) for i in range(7)]
    rooms = []
    for count in range(4, 8):
        room = expect(201, request('POST', '/api/games', {'maxPlayers': count}, users[0]['accessToken']))
        gid = room['gameId']; rooms.append(gid)
        waiting = expect(200, request('GET', '/api/me/games?status=waiting', token=users[0]['accessToken']))
        assert any(r['gameId'] == gid for r in waiting['items'])
        state = expect(200, request('GET', f'/api/games/{gid}/state', token=users[0]['accessToken']))
        assert state['joinCode'] == room['joinCode'] and state['maxPlayers'] == count and state['hostUserId'] == users[0]['user']['id']
        assert state['turn'] is None and state['me']['hand'] == []
        for user in users[1:count]: expect(200, request('POST', f'/api/games/{gid}/join', token=user['accessToken']))
        for user in users[:count]:
            state = expect(200, request('GET', f'/api/games/{gid}/state', token=user['accessToken']))
            assert state['status'] == 'active' and len(state['players']) == count
            assert state['me']['characterCode'] and state['me']['maxResilience'] > 0
            assert state['turn']['weaponsPlayed'] == 0 and state['me']['weaponLimit'] == 1
            assert isinstance(state['deckCount'], int) and state['discardCount'] == 0
            assert all('hand' not in p for p in state['players'])
            assert sum(p['role'] is not None for p in state['players']) == 1
            for card in state['me']['hand']:
                if card['type'] == 'weapon': assert card['attackDifficulty'] > 0 and card['wounds'] > 0
        events = expect(200, request('GET', f'/api/games/{gid}/events', token=users[0]['accessToken']))
        assert events['total'] >= count and any(e['type'] == 'turn_start' for e in events['items'])
        assert all(not {'cardInstanceId', 'role', 'cardId'} & set(e['payload']) for e in events['items'])

    # Leaving a waiting room removes it from "my rooms".
    room = expect(201, request('POST', '/api/games', {'maxPlayers': 7}, users[0]['accessToken']))
    expect(200, request('POST', f"/api/games/{room['gameId']}/join", token=users[1]['accessToken']))
    expect(204, request('DELETE', f"/api/games/{room['gameId']}/players/me", token=users[1]['accessToken']))
    mine = expect(200, request('GET', '/api/me/games?status=waiting', token=users[1]['accessToken']))
    assert all(r['gameId'] != room['gameId'] for r in mine['items'])

    gid = rooms[0]
    states = [expect(200, request('GET', f'/api/games/{gid}/state', token=user['accessToken'])) for user in users[:4]]
    actor_index = next(i for i, s in enumerate(states) if s['turn']['playerId'] == s['me']['playerId'])
    actor = states[actor_index]['me']['playerId']; token = users[actor_index]['accessToken']
    target_index = (actor_index + 1) % 4; target = states[target_index]['me']['playerId']
    def card(code, holder=actor):
        assert code.replace('_', '').isalnum()
        return int(sql(f"INSERT INTO card_instances(game_id,card_id,location,holder_player_id) SELECT {gid},id,'Hand',{holder} FROM cards WHERE effect_code='{code}' RETURNING id"))
    def target_state(): return expect(200, request('GET', f'/api/games/{gid}/state', token=users[target_index]['accessToken']))
    def state(): return expect(200, request('GET', f'/api/games/{gid}/state', token=token))

    # A property stays public beside its owner; it never creates a resolving effect.
    prop = card('armor')
    expect(200, request('POST', f'/api/games/{gid}/cards/property', {'cardInstanceId': prop}, token))
    assert any(c['cardInstanceId'] == prop for p in state()['players'] if p['playerId'] == actor for c in p['table'])
    assert state()['publicEffect'] is None
    assert all(c['cardInstanceId'] != prop for c in state()['me']['hand'])
    observer = target_state()
    assert any(c['cardInstanceId'] == prop for p in observer['players'] if p['playerId'] == actor for c in p['table'])
    assert observer['publicEffect'] is None

    # A target emptied by Trick/Geisha becomes harmless without losing honor.
    for code in ['trick', 'geisha']:
        sql(f"UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE game_id={gid} AND holder_player_id={target} AND location='Hand'")
        card('parry', target)
        before = target_state()['me']
        body = {'cardInstanceId': card(code), 'targetPlayerId': target}
        if code == 'geisha': body['targetZone'] = 'hand'
        expect(200, request('POST', f'/api/games/{gid}/cards/action', body, token))
        after = target_state()['me']
        assert after['hand'] == [] and after['honorTokens'] == before['honorTokens'] and after['resilience'] == before['resilience']
        assert state()['status'] == 'active' and state()['discardTop'] is not None

    # Discarding one's last weapon against Jujutsu also must not cost honor.
    response = card('shuriken', target)
    before = target_state()['me']['honorTokens']
    expect(200, request('POST', f'/api/games/{gid}/cards/action', {'cardInstanceId': card('jujutsu')}, token))
    for _ in range(3):
        for user in users[:4]:
            current = expect(200, request('GET', f'/api/games/{gid}/state', token=user['accessToken']))
            if current['decision']:
                decision = current['decision']; body = {'choice': 'accept'}
                if current['me']['playerId'] == target: body = {'choice': 'discard_weapon', 'cardInstanceId': response}
                expect(200, request('POST', f"/api/games/{gid}/decisions/{decision['decisionId']}", body, user['accessToken']))
                break
        else: break
    assert target_state()['me']['honorTokens'] == before and target_state()['me']['hand'] == []
    effect = state()['publicEffect']
    assert effect['effectCode'] == 'jujutsu' and effect['decisions']

    # Timeout worker ends an expired playable action; remaining time is never a deadline.
    old_turn = state()['turn']['turnId']
    sql(f"UPDATE turns SET deadline_at=now()-interval '1 second' WHERE id={old_turn}")
    time.sleep(2.3)
    assert state()['turn']['turnId'] != old_turn
    assert 'deadlineAt' not in state()['turn']

    # A deck exhaustion at one honor ends the game and reveals all roles.
    sql(f"UPDATE player_sessions SET honor_tokens=1 WHERE game_id={gid}")
    sql(f"UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE game_id={gid} AND location='Deck'")
    sql(f"CALL game_internal.draw_cards({gid},{actor},1,'test_exhaustion')")
    finished = state(); assert finished['status'] == 'finished'
    assert all(p['role'] for p in finished['players'])
    result = expect(200, request('GET', f'/api/games/{gid}/result', token=token))
    assert all('penalty' in team for team in result['teamScores'])
    history = expect(200, request('GET', '/api/me/games?status=finished', token=token))
    assert any(r['gameId'] == gid for r in history['items'])
    events = expect(200, request('GET', f'/api/games/{gid}/events?limit=100', token=token))
    assert {'property', 'card_played', 'decision', 'turn_start', 'turn_end'} <= {e['type'] for e in events['items']}
    expect(403, request('GET', f'/api/games/{gid}/state', token=users[6]['accessToken']))
    Path('C:/Samurai/tmp/frontend-layout-fixtures.json').write_text(json.dumps({'login':users[0]['user']['login'],'games':rooms}),encoding='utf-8')
    print(json.dumps({'result': 'PASS', 'layouts': [4, 5, 6, 7], 'games': rooms, 'checks': 'lobby, metadata, privacy, properties, empty-hand honor, public effects/events, discard top, timers, result, history'}, ensure_ascii=False))


if __name__ == '__main__': main()
