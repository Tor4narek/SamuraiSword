-- Run against a migrated disposable database. All fixtures roll back.
BEGIN;
DO $$
DECLARE
  gid bigint; uid bigint; users bigint[]:=ARRAY[]::bigint[]; players bigint[]:=ARRAY[]::bigint[];
  card_id bigint; effect_id bigint; i integer; snapshot jsonb;
BEGIN
  FOR i IN 1..4 LOOP
    INSERT INTO users(login,name,password_hash)
      VALUES('qa2_'||substr(md5(random()::text),1,16),'QA '||i,'test') RETURNING id INTO uid;
    users:=array_append(users,uid);
    IF i=1 THEN
      INSERT INTO game_sessions(host_user_id,join_code,status,player_count,max_players)
        VALUES(uid,substr(md5(random()::text),1,6),'Active',4,4) RETURNING id INTO gid;
    END IF;
    INSERT INTO player_sessions(game_id,user_id,role,seat_position,honor_tokens,resilience_current,is_revealed,is_reacted)
      VALUES(gid,uid,(ARRAY['Shogun','Samurai','Ninja','Ninja'])[i],i,3,5,false,false) RETURNING id INTO uid;
    players:=array_append(players,uid);
  END LOOP;
  INSERT INTO card_instances(game_id,card_id,location)
    SELECT gid,id,'Resolving' FROM cards WHERE effect_code='daikyu' LIMIT 1 RETURNING id INTO card_id;
  IF card_id IS NULL THEN RAISE EXCEPTION 'Missing bow card fixture'; END IF;
  INSERT INTO pending_effects(game_id,source_player_id,card_instance_id,effect_code,payload,status)
    VALUES(gid,players[1],card_id,'daikyu',jsonb_build_object('targetPlayerId',players[2]),'Active')
    RETURNING id INTO effect_id;
  INSERT INTO pending_decisions(game_id,effect_id,player_id,kind,allowed_choices,default_choice,deadline_at,status,payload,queue_position)
    VALUES(gid,effect_id,players[2],'weapon_reaction','["parry","accept"]','accept',
      CURRENT_TIMESTAMP+interval '20 seconds','Active','{}',1);
  CALL game_api.get_state(gid,users[1],snapshot);
  IF (snapshot->'publicEffect'->>'activeDecisionSecondsRemaining')::integer<>20
     OR (snapshot->>'requiresResponse')::boolean OR snapshot->'decision'<>'null'::jsonb THEN
    RAISE EXCEPTION 'Public response status incorrect: %',snapshot;
  END IF;
  CALL game_api.get_state(gid,users[2],snapshot);
  IF NOT (snapshot->>'requiresResponse')::boolean OR (snapshot->'decision'->>'secondsRemaining')::integer<>20 THEN
    RAISE EXCEPTION 'Private decision incorrect: %',snapshot;
  END IF;
END $$;
ROLLBACK;
