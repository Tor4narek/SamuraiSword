-- Validate room-specific timers and return the saved values to clients.
CREATE OR REPLACE PROCEDURE game_api.create_game(
  IN p_actor_user_id bigint, IN p_max_players smallint, IN p_action_seconds integer,
  IN p_reaction_seconds integer, IN p_private boolean, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE code text; bytes bytea; alphabet constant text:='ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
BEGIN
  IF p_action_seconds IS NULL OR p_action_seconds NOT BETWEEN 1 AND 3600
     OR p_reaction_seconds IS NULL OR p_reaction_seconds NOT BETWEEN 1 AND 3600 THEN
    RAISE EXCEPTION 'Room timers must be between 1 and 3600 seconds' USING ERRCODE='22023';
  END IF;
  CALL game_api.create_game(p_actor_user_id,p_max_players,p_action_seconds,p_reaction_seconds,result);
  IF coalesce(p_private,false) THEN
    LOOP
      bytes:=decode(replace(gen_random_uuid()::text,'-',''),'hex');
      SELECT string_agg(substr(alphabet,(get_byte(bytes,i) & 31)+1,1),'') INTO code
        FROM generate_series(0,5) i;
      BEGIN
        UPDATE game_sessions SET is_private=true,join_code=code WHERE id=(result->>'gameId')::bigint;
        EXIT;
      EXCEPTION WHEN unique_violation THEN
        -- Retry a colliding invitation code.
      END;
    END LOOP;
    result:=result || jsonb_build_object('joinCode',code);
  END IF;
  result:=result || jsonb_build_object('isPrivate',coalesce(p_private,false),
    'actionSeconds',p_action_seconds,'reactionSeconds',p_reaction_seconds);
END $$;

CREATE OR REPLACE PROCEDURE game_api.get_state(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE version bigint; private_room boolean; changed_at timestamptz;
  action_seconds integer; reaction_seconds integer;
BEGIN
  SELECT state_version,is_private,state_changed_at,turn_duration_seconds,reaction_duration_seconds
    INTO version,private_room,changed_at,action_seconds,reaction_seconds
    FROM game_sessions WHERE id=p_game_id FOR SHARE;
  CALL game_internal.get_state_snapshot(p_game_id,p_actor_user_id,result);
  result:=result || jsonb_build_object('stateVersion',version,'isPrivate',private_room,
    'stateChangedAt',changed_at,'snapshotAt',clock_timestamp(),
    'actionSeconds',action_seconds,'reactionSeconds',reaction_seconds);
END $$;
