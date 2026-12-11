-- Generate room codes from the documented, easy-to-read alphabet.

CREATE OR REPLACE PROCEDURE game_api.create_game(IN p_actor_user_id bigint, IN p_max_players smallint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE gid bigint; code text; pid bigint; hash text:=md5(p_actor_user_id||':'||p_max_players); old jsonb;
BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'create_game',hash,old); IF old IS NOT NULL THEN result:=old; RETURN; END IF;
IF p_max_players NOT BETWEEN 4 AND 7 OR NOT EXISTS(SELECT 1 FROM users WHERE id=p_actor_user_id) THEN RAISE EXCEPTION 'Invalid game data' USING ERRCODE='22023'; END IF;
LOOP
  SELECT string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789',(floor(random()*32)+1)::integer,1),'') INTO code FROM generate_series(1,6);
  EXIT WHEN NOT EXISTS(SELECT 1 FROM game_sessions WHERE join_code=code);
END LOOP;
INSERT INTO game_sessions(host_user_id,join_code,status,player_count,max_players,turn_duration_seconds,reaction_duration_seconds,ruleset_code,created_at)
VALUES(p_actor_user_id,code,'Waiting',1,p_max_players,60,15,'base',CURRENT_TIMESTAMP) RETURNING id INTO gid;
INSERT INTO player_sessions(game_id,user_id,seat_position,honor_tokens,resilience_current,is_revealed,is_reacted,is_active,joined_at) VALUES(gid,p_actor_user_id,1,4,0,false,false,true,CURRENT_TIMESTAMP) RETURNING id INTO pid;
result:=jsonb_build_object('gameId',gid,'playerId',pid,'joinCode',code,'status','waiting','playerCount',1,'maxPlayers',p_max_players);
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,gid,'create_game',hash,result); END $$;
