"""All draw sources against real HTTP/PostgreSQL. Own fixtures are removed on exit."""
import uuid
from integration_api import expect, request
from gameplay_api import sql


def main():
    suffix=uuid.uuid4().hex[:8]
    users=[];gid=None
    try:
        users=[expect(201,request('POST','/api/auth/register',{'login':f'draw{suffix}{i}','name':f'Добор {i}','password':'DrawCardsTest123!'})) for i in range(4)]
        gid=expect(201,request('POST','/api/games',{'maxPlayers':4},users[0]['accessToken']))['gameId']
        for user in users[1:]:expect(200,request('POST',f'/api/games/{gid}/join',token=user['accessToken']))
        def states():return [expect(200,request('GET',f'/api/games/{gid}/state',token=user['accessToken'])) for user in users]
        snapshots=states();actor_id=snapshots[0]['turn']['playerId'];actor_index=next(i for i,s in enumerate(snapshots) if s['me']['playerId']==actor_id)
        target_index=(actor_index+1)%4;target_id=snapshots[target_index]['me']['playerId'];token=users[actor_index]['accessToken']
        sql(f"UPDATE turns SET deadline_at=now()+interval '30 minutes' WHERE game_id={gid} AND ended_at IS NULL")
        def card(code,holder=actor_id,location='Hand'):
            assert code.replace('_','').isalnum()
            holder_value='NULL' if location=='Deck' else str(holder)
            return int(sql(f"INSERT INTO card_instances(game_id,card_id,location,holder_player_id) SELECT {gid},id,'{location}',{holder_value} FROM cards WHERE effect_code='{code}' RETURNING id"))
        def counts():return {p['playerId']:p['handCount'] for p in states()[0]['players']}
        def draw_receipts(source):return [r for r in states()[0]['recentDraws'] if r['source']==source]
        initial=draw_receipts('initial_hand')
        # Initial distribution starts at the randomly assigned Shogun, not the host.
        assert sorted(r['count'] for r in initial)==[4,5,5,6],initial
        assert sum(counts().values())==20+next(r['count'] for r in draw_receipts('turn_draw'))
        for state in snapshots:
            assert all(set(r)=={'eventId','playerId','count','source','createdAt'} for r in state['recentDraws'])
            assert all('hand' not in p for p in state['players'])
        tea=card('tea_ceremony');before=counts();deck=states()[0]['deckCount']
        expect(200,request('POST',f'/api/games/{gid}/cards/action',{'cardInstanceId':tea},token))
        after=counts();assert after[actor_id]==before[actor_id]+2  # Spend one, draw three.
        assert all(after[pid]==count+1 for pid,count in before.items() if pid!=actor_id)
        assert states()[0]['deckCount']==deck-6
        receipts=draw_receipts('tea_ceremony');assert len(receipts)==4
        assert {r['playerId']:r['count'] for r in receipts}=={pid:3 if pid==actor_id else 1 for pid in before}
        assert states()[0]['recentDraws']==states()[0]['recentDraws']  # Same receipts after polling, no duplicate events.
        rest=card('rest');sql(f'UPDATE player_sessions SET resilience_current=1 WHERE id={actor_id}');before=counts()
        expect(200,request('POST',f'/api/games/{gid}/cards/action',{'cardInstanceId':rest,'targetPlayerId':target_id},token))
        after=counts();assert after[actor_id]==before[actor_id]-1 and after[target_id]==before[target_id]+1
        assert all(after[pid]==count for pid,count in before.items() if pid not in [actor_id,target_id])
        actor=states()[actor_index]['me'];assert actor['resilience']==actor['maxResilience']
        assert draw_receipts('rest')[-1]['playerId']==target_id and draw_receipts('rest')[-1]['count']==1
        # Tomoe draws exactly one for a hit, irrespective of the number of wounds.
        sql(f"UPDATE player_sessions SET character_id=(SELECT id FROM characters WHERE ability_code='tomoe') WHERE id={actor_id}")
        weapon=card('naginata');before=counts()
        expect(200,request('POST',f'/api/games/{gid}/cards/weapon',{'cardInstanceId':weapon,'targetPlayerId':target_id},token))
        target=states()[target_index]
        expect(200,request('POST',f"/api/games/{gid}/decisions/{target['decision']['decisionId']}",{'choice':'accept'},users[target_index]['accessToken']))
        assert counts()[actor_id]==before[actor_id]  # One weapon spent and one card drawn.
        assert draw_receipts('tomoe')[-1]['count']==1
        # Hideyoshi gets three, another character gets two at the start of a turn.
        for expected,ability in [(3,'hideyoshi'),(2,'musashi')]:
            current=states()[0];playing=current['turn']['playerId'];ordered=sorted(current['players'],key=lambda p:p['seatPosition']);idx=next(i for i,p in enumerate(ordered) if p['playerId']==playing);next_id=ordered[(idx+1)%4]['playerId']
            sql(f"UPDATE player_sessions SET character_id=(SELECT id FROM characters WHERE ability_code='{ability}') WHERE id={next_id}")
            sql(f"UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE id IN(SELECT id FROM card_instances WHERE game_id={gid} AND holder_player_id={playing} AND location='Hand' ORDER BY id OFFSET 7)")
            playing_token=next(users[i]['accessToken'] for i,s in enumerate(states()) if s['me']['playerId']==playing)
            expect(200,request('POST',f'/api/games/{gid}/turn/end',token=playing_token))
            assert draw_receipts('turn_draw')[-1]['playerId']==next_id and draw_receipts('turn_draw')[-1]['count']==expected
        # Partial stock must report actual cards, not the requested amount.
        sql(f"UPDATE card_instances SET location='Hand',holder_player_id={actor_id} WHERE game_id={gid} AND location IN('Deck','Discard')")
        card('parry',location='Deck');sql(f'UPDATE player_sessions SET honor_tokens=3 WHERE game_id={gid}');before=counts()
        sql(f"CALL game_internal.draw_cards({gid},{actor_id},3,'test_partial')")
        assert counts()[actor_id]==before[actor_id]+1
        assert draw_receipts('test_partial')[-1]['count']==1
        assert all(p['honorTokens']==2 for p in states()[0]['players'])
        # Recycle real discards and draw the entire requested number.
        sql(f"UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE id IN(SELECT id FROM card_instances WHERE game_id={gid} AND holder_player_id={actor_id} AND location='Hand' LIMIT 4)")
        before=counts();sql(f"CALL game_internal.draw_cards({gid},{actor_id},2,'test_recycle')")
        assert counts()[actor_id]==before[actor_id]+2 and draw_receipts('test_recycle')[-1]['count']==2
        # Exhaustion ending a game stops the draw and doesn't invent receipts.
        sql(f"UPDATE card_instances SET location='Hand',holder_player_id={actor_id} WHERE game_id={gid} AND location IN('Deck','Discard')")
        sql(f'UPDATE player_sessions SET honor_tokens=1 WHERE game_id={gid}')
        before=counts();sql(f"CALL game_internal.draw_cards({gid},{actor_id},3,'test_finished')")
        assert states()[0]['status']=='finished' and counts()==before and draw_receipts('test_finished')==[]
        print('PASS: initial deal, Tea +3/+1, Rest recipient +1/recovery, Tomoe +1, Hideyoshi +3, normal +2, partial/recycled deck, end-of-game stop, receipt privacy')
    finally:
        # Only this test's game/accounts; preserve all user-created records.
        if gid:
            sql(f"BEGIN; DELETE FROM pending_decisions WHERE game_id={gid}; DELETE FROM pending_effects WHERE game_id={gid}; DELETE FROM game_actions WHERE game_id={gid}; DELETE FROM game_results WHERE game_id={gid}; DELETE FROM request_results WHERE game_id={gid}; DELETE FROM turns WHERE game_id={gid}; DELETE FROM card_instances WHERE game_id={gid}; DELETE FROM player_sessions WHERE game_id={gid}; DELETE FROM game_sessions WHERE id={gid}; COMMIT;")
        if users:sql('DELETE FROM users WHERE id IN('+','.join(str(u['user']['id']) for u in users)+')')

if __name__=='__main__':main()
