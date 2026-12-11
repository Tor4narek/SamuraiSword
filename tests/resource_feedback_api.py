"""Real API regression: resource deltas, defeat vs honor loss and transfer privacy."""
import uuid
from integration_api import request, expect
from gameplay_api import sql


def main():
    users=[];gid=None
    try:
        suffix=uuid.uuid4().hex[:8]
        users=[expect(201,request('POST','/api/auth/register',{'login':f'resource{suffix}{i}','name':f'Ресурсы {i}','password':'ResourceTest123!'})) for i in range(4)]
        gid=expect(201,request('POST','/api/games',{'maxPlayers':4},users[0]['accessToken']))['gameId']
        for user in users[1:]:expect(200,request('POST',f'/api/games/{gid}/join',token=user['accessToken']))
        def states():return [expect(200,request('GET',f'/api/games/{gid}/state',token=user['accessToken'])) for user in users]
        snapshots=states();actor_id=snapshots[0]['turn']['playerId'];ai=next(i for i,s in enumerate(snapshots) if s['me']['playerId']==actor_id);ti=(ai+1)%4;target_id=snapshots[ti]['me']['playerId'];token=users[ai]['accessToken']
        sql(f"UPDATE turns SET deadline_at=now()+interval '20 minutes' WHERE game_id={gid} AND ended_at IS NULL")
        def card(code,holder=actor_id,location='Hand'):
            return int(sql(f"INSERT INTO card_instances(game_id,card_id,location,holder_player_id) SELECT {gid},id,'{location}',{holder} FROM cards WHERE effect_code='{code}' RETURNING id"))
        def cursor():return max([0]+[event['eventId'] for event in states()[0]['recentResourceEvents']])
        def since(value):return [event for event in states()[0]['recentResourceEvents'] if event['eventId']>value]
        def counts():return {p['playerId']:p['handCount'] for p in states()[0]['players']}
        # No animated deltas for role/character initialization while the room was Waiting.
        assert snapshots[0]['recentResourceEvents']==[]
        armor=card('armor',target_id,'Table');sql(f'UPDATE player_sessions SET resilience_current=1 WHERE id={target_id}')
        before=cursor();weapon=card('naginata')
        expect(200,request('POST',f'/api/games/{gid}/cards/weapon',{'cardInstanceId':weapon,'targetPlayerId':target_id},token))
        target=states()[ti]
        expect(200,request('POST',f"/api/games/{gid}/decisions/{target['decision']['decisionId']}",{'choice':'accept'},users[ti]['accessToken']))
        events=since(before)
        changes={(e['playerId'],e['payload'].get('resource')):e['payload']['delta'] for e in events if e['type']=='resource_change'}
        assert changes[(target_id,'resilience')]==-1  # Exact loss, not overkill weapon wounds.
        assert changes[(target_id,'honor')]==-1 and changes[(actor_id,'honor')]==1
        transfer=next(e for e in events if e['type']=='honor_transfer');assert transfer['payload']['fromPlayerId']==target_id and transfer['payload']['toPlayerId']==actor_id
        target=states()[ti];assert target['me']['resilience']==0 and target['me']['hand']==[]
        assert any(c['cardInstanceId']==armor for p in target['players'] if p['playerId']==target_id for c in p['table'])
        public=states()
        assert all(state['recentResourceEvents']==public[0]['recentResourceEvents'] for state in public)
        assert all(not {'cardInstanceId','cardId','role'} & set(event['payload']) for event in public[0]['recentResourceEvents'])
        # Recovery also has a positive exact delta.
        sql(f'UPDATE player_sessions SET resilience_current=1 WHERE id={actor_id}');before=cursor()
        expect(200,request('POST',f'/api/games/{gid}/cards/action',{'cardInstanceId':card('rest'),'targetPlayerId':target_id},token))
        actor=states()[ai]['me'];assert actor['resilience']==actor['maxResilience']
        assert any(e['payload'].get('resource')=='resilience' and e['payload']['delta']==actor['maxResilience']-1 for e in since(before))
        # Trick takes one hidden card; it doesn't change honor/health.
        trick=card('trick');before=cursor();hands=counts()
        expect(200,request('POST',f'/api/games/{gid}/cards/action',{'cardInstanceId':trick,'targetPlayerId':target_id},token))
        assert counts()[actor_id]==hands[actor_id] and counts()[target_id]==hands[target_id]-1
        assert since(before)==[]
        # A public response has its real played ID for one-way center-to-discard animation.
        other_index=(ti+1)%4;other_id=states()[other_index]['me']['playerId'];parry=card('parry',other_id)
        sql(f'UPDATE turns SET weapons_played=0 WHERE game_id={gid} AND ended_at IS NULL')
        weapon=card('naginata');before=cursor()
        expect(200,request('POST',f'/api/games/{gid}/cards/weapon',{'cardInstanceId':weapon,'targetPlayerId':other_id},token))
        decision=states()[other_index]['decision']
        expect(200,request('POST',f"/api/games/{gid}/decisions/{decision['decisionId']}",{'choice':'parry','cardInstanceId':parry},users[other_index]['accessToken']))
        effect=states()[0]['publicEffect']
        assert effect['status']=='resolved' and effect['resolvedAt'] and effect['cardInstanceId']==weapon
        assert effect['decisions'][-1]['responseCardInstanceId']==parry and since(before)==[]
        # Honor alone never clears the hand or properties.
        before=cursor();hands=counts()
        sql(f"CALL game_internal.transfer_honor({gid},{target_id},{actor_id},1,'test_honor_only')")
        assert counts()==hands and all(e['payload'].get('resource')!='resilience' for e in since(before))
        # Deck exhaustion loses honor for everyone without inventing a recipient.
        sql(f'UPDATE player_sessions SET honor_tokens=3 WHERE game_id={gid}')
        sql(f"UPDATE card_instances SET location='Hand',holder_player_id={actor_id} WHERE game_id={gid} AND location IN('Deck','Discard')")
        before=cursor();hands=counts();sql(f"CALL game_internal.draw_cards({gid},{actor_id},1,'test_exhaustion')")
        events=since(before);assert len(events)==4 and all(e['type']=='resource_change' and e['payload']['resource']=='honor' and e['payload']['delta']==-1 for e in events)
        assert counts()==hands
        # A loss and gain in the same polling interval both survive in receipts.
        before=cursor();sql(f"CALL game_internal.transfer_honor({gid},{actor_id},{target_id},1,'test_out'); CALL game_internal.transfer_honor({gid},{target_id},{actor_id},1,'test_back')")
        changes=[e['payload']['delta'] for e in since(before) if e['playerId']==actor_id and e['type']=='resource_change'];assert changes==[-1,1]
        # Terminal transfer is still reported so the client can animate before results.
        sql(f'UPDATE player_sessions SET honor_tokens=1 WHERE id={target_id}');before=cursor()
        sql(f"CALL game_internal.transfer_honor({gid},{target_id},{actor_id},1,'test_finish')")
        assert states()[0]['status']=='finished' and any(e['type']=='honor_transfer' for e in since(before))
        print('PASS: damage, exact health delta, honor loss/gain/transfer, recovery, all-client privacy, honor-only hand preservation, exhaustion, net-zero interval, final event')
    finally:
        if gid:sql(f"BEGIN; DELETE FROM pending_decisions WHERE game_id={gid}; DELETE FROM pending_effects WHERE game_id={gid}; DELETE FROM game_actions WHERE game_id={gid}; DELETE FROM game_results WHERE game_id={gid}; DELETE FROM request_results WHERE game_id={gid}; DELETE FROM turns WHERE game_id={gid}; DELETE FROM card_instances WHERE game_id={gid}; DELETE FROM player_sessions WHERE game_id={gid}; DELETE FROM game_sessions WHERE id={gid}; COMMIT;")
        if users:sql('DELETE FROM users WHERE id IN('+','.join(str(user['user']['id']) for user in users)+')')

if __name__=='__main__':main()
