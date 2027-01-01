CREATE PROCEDURE game_api.create_game(
  IN p_user bigint, IN p_capacity smallint, IN p_action_seconds integer,
  IN p_reaction_seconds integer, IN p_private boolean, IN p_mode text, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF p_mode IS NULL OR p_mode NOT IN ('classic', 'shared_table') THEN
    RAISE EXCEPTION 'Invalid game mode' USING ERRCODE='22023';
  END IF;
  CALL game_api.create_game(p_user,p_capacity,p_action_seconds,p_reaction_seconds,
    p_private OR p_mode='shared_table',result);
  IF p_mode='shared_table' THEN
    UPDATE game_sessions SET mode=p_mode WHERE id=(result->>'gameId')::bigint;
  END IF;
  result:=result || jsonb_build_object('mode',p_mode);
END $$;

-- Shared tables wait for controllers. Classic rooms still start as soon as they fill.
CREATE OR REPLACE PROCEDURE game_internal.join_game(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE room game_sessions%ROWTYPE; player player_sessions%ROWTYPE; seat smallint; auto_started boolean;
BEGIN
  SELECT * INTO room FROM game_sessions WHERE id=p_game_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Game not found' USING ERRCODE='P0002'; END IF;
  SELECT * INTO player FROM player_sessions WHERE game_id=p_game_id AND user_id=p_actor_user_id;
  IF room.mode='shared_table' AND FOUND AND player.is_active AND room.status<>'Cancelled' THEN
    result:=jsonb_build_object('gameId',room.id,'playerId',player.id,'seatPosition',player.seat_position,
      'status',lower(room.status),'playerCount',room.player_count,'autoStarted',false,'mode',room.mode);
    RETURN;
  END IF;
  IF room.status<>'Waiting' THEN RAISE EXCEPTION 'The game has already started' USING ERRCODE='P0001'; END IF;
  IF room.player_count>=room.max_players THEN RAISE EXCEPTION 'The room is full' USING ERRCODE='P0001'; END IF;
  IF player.id IS NOT NULL THEN RAISE EXCEPTION 'Already joined' USING ERRCODE='23505'; END IF;
  SELECT candidate INTO seat FROM generate_series(1,room.max_players) candidate
    WHERE NOT EXISTS (SELECT 1 FROM player_sessions WHERE game_id=p_game_id AND seat_position=candidate)
    ORDER BY candidate LIMIT 1;
  INSERT INTO player_sessions(game_id,user_id,seat_position,honor_tokens,resilience_current,is_revealed,is_reacted)
    VALUES(p_game_id,p_actor_user_id,seat,4,0,false,false) RETURNING * INTO player;
  UPDATE game_sessions SET player_count=player_count+1 WHERE id=p_game_id RETURNING * INTO room;
  auto_started:=room.mode='classic' AND room.player_count=room.max_players;
  IF auto_started THEN CALL game_internal.initialize_game(p_game_id); END IF;
  result:=jsonb_build_object('gameId',room.id,'playerId',player.id,'seatPosition',seat,
    'status',CASE WHEN auto_started THEN 'active' ELSE 'waiting' END,
    'playerCount',room.player_count,'autoStarted',auto_started,'mode',room.mode);
END $$;

CREATE OR REPLACE PROCEDURE game_api.join_game_by_code(IN p_join_code text, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE gid bigint;
BEGIN
  SELECT id INTO gid FROM game_sessions WHERE join_code=upper(trim(p_join_code))
    AND (status='Waiting' OR (mode='shared_table' AND status IN ('Active','Finished')));
  IF gid IS NULL THEN RAISE EXCEPTION 'Game not found' USING ERRCODE='P0002'; END IF;
  CALL game_api.join_game(gid,p_actor_user_id,p_join_code,result);
END $$;

CREATE OR REPLACE PROCEDURE game_api.start_game(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  -- validate_game_start takes the room row lock before checking the roster.
  CALL game_internal.validate_game_start(p_game_id,p_actor_user_id);
  IF EXISTS (SELECT 1 FROM game_sessions WHERE id=p_game_id AND mode='shared_table')
    AND EXISTS (SELECT 1 FROM player_sessions WHERE game_id=p_game_id AND is_active AND NOT controller_ready) THEN
    RAISE EXCEPTION 'Wait for all players to be ready' USING ERRCODE='P0001';
  END IF;
  CALL game_internal.initialize_game(p_game_id);
  result:=jsonb_build_object('gameId',p_game_id,'status','active','startedAt',CURRENT_TIMESTAMP);
END $$;

CREATE PROCEDURE game_api.set_controller_ready(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_ready boolean, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE room game_sessions%ROWTYPE; pid bigint; auto_started boolean:=false;
BEGIN
  SELECT * INTO room FROM game_sessions WHERE id=p_game_id AND mode='shared_table' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Game not found' USING ERRCODE='P0002'; END IF;
  pid:=game_internal.require_player(p_game_id,p_actor_user_id);
  IF room.status='Waiting' THEN
    UPDATE player_sessions SET controller_ready=p_ready
      WHERE id=pid AND controller_ready IS DISTINCT FROM p_ready;
    IF room.player_count=room.max_players AND NOT EXISTS (
      SELECT 1 FROM player_sessions WHERE game_id=p_game_id AND is_active AND NOT controller_ready) THEN
      CALL game_internal.initialize_game(p_game_id);
      room.status:='Active';
      auto_started:=true;
    END IF;
  END IF;
  result:=jsonb_build_object('status',lower(room.status),'autoStarted',auto_started);
END $$;

CREATE OR REPLACE PROCEDURE game_api.get_state(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE room game_sessions%ROWTYPE; response_seconds integer;
BEGIN
  SELECT * INTO room FROM game_sessions WHERE id=p_game_id FOR SHARE;
  CALL game_internal.get_state_snapshot(p_game_id,p_actor_user_id,result);
  IF result->'publicEffect'->>'status'='active' THEN
    SELECT greatest(0,ceil(extract(epoch FROM deadline_at-CURRENT_TIMESTAMP)))::integer
      INTO response_seconds FROM pending_decisions
      WHERE game_id=p_game_id AND effect_id=(result->'publicEffect'->>'effectId')::bigint AND status='Active'
      ORDER BY queue_position LIMIT 1;
    result:=jsonb_set(result,'{publicEffect,activeDecisionSecondsRemaining}',coalesce(to_jsonb(response_seconds),'null'::jsonb));
  END IF;
  result:=result || jsonb_build_object('stateVersion',room.state_version,'isPrivate',room.is_private,
    'stateChangedAt',room.state_changed_at,'snapshotAt',clock_timestamp(),'mode',room.mode,
    'actionSeconds',room.turn_duration_seconds,'reactionSeconds',room.reaction_duration_seconds);
  IF room.mode='shared_table' AND room.status='Waiting' THEN
    result:=result || jsonb_build_object('controllerReady',(SELECT controller_ready FROM player_sessions
      WHERE game_id=p_game_id AND user_id=p_actor_user_id));
  END IF;
END $$;

CREATE OR REPLACE PROCEDURE game_api.list_my_games(
  IN p_actor_user_id bigint, IN p_status text, IN p_limit integer, IN p_offset integer, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF lower(p_status) NOT IN ('waiting','active','finished') OR p_limit NOT BETWEEN 1 AND 100 OR p_offset<0 THEN
    RAISE EXCEPTION 'Invalid list parameters' USING ERRCODE='22023';
  END IF;
  SELECT jsonb_build_object('items',coalesce(jsonb_agg(item ORDER BY sort_at DESC),'[]'::jsonb),
    'limit',p_limit,'offset',p_offset,'total',(SELECT count(*) FROM player_sessions ps
      JOIN game_sessions gs ON gs.id=ps.game_id WHERE ps.user_id=p_actor_user_id AND ps.is_active
      AND lower(gs.status)=lower(p_status))) INTO result
  FROM (SELECT coalesce(gs.finished_at,gs.started_at,gs.created_at) sort_at,
    jsonb_build_object('gameId',gs.id,'status',lower(gs.status),'joinCode',gs.join_code,
      'hostName',(SELECT name FROM users WHERE id=gs.host_user_id),'hostUserId',gs.host_user_id,
      'playerCount',gs.player_count,'maxPlayers',gs.max_players,'isPrivate',gs.is_private,'mode',gs.mode,
      'createdAt',gs.created_at,'startedAt',gs.started_at,'finishedAt',gs.finished_at,
      'myRole',lower(ps.role),'winnerTeam',gr.winner_team) item
    FROM player_sessions ps JOIN game_sessions gs ON gs.id=ps.game_id
    LEFT JOIN game_results gr ON gr.game_id=ps.game_id
    WHERE ps.user_id=p_actor_user_id AND ps.is_active AND lower(gs.status)=lower(p_status)
    ORDER BY sort_at DESC LIMIT p_limit OFFSET p_offset) q;
END $$;

-- Read only the data needed by the shared screen. Private player state is never built here.
CREATE PROCEDURE game_api.get_table_state(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE room game_sessions%ROWTYPE; current_turn jsonb; played jsonb; last_play game_actions%ROWTYPE;
  active_effect pending_effects%ROWTYPE; response jsonb; responding jsonb; target_name text;
BEGIN
  SELECT * INTO room FROM game_sessions WHERE id=p_game_id AND mode='shared_table' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Game not found' USING ERRCODE='P0002'; END IF;
  IF room.host_user_id<>p_actor_user_id THEN RAISE EXCEPTION 'Only the host can open the shared table' USING ERRCODE='42501'; END IF;
  result:=jsonb_build_object('gameId',room.id,'status',lower(room.status),'stateVersion',room.state_version,
    'snapshotAt',clock_timestamp());
  IF room.status='Waiting' THEN
    result:=result || jsonb_build_object('joinCode',room.join_code,'maxPlayers',room.max_players,
      'actionSeconds',room.turn_duration_seconds,'reactionSeconds',room.reaction_duration_seconds,
      'players',(SELECT coalesce(jsonb_agg(jsonb_build_object('seat',p.seat_position,'name',u.name,
        'ready',p.controller_ready) ORDER BY p.seat_position),'[]'::jsonb)
        FROM player_sessions p JOIN users u ON u.id=p.user_id WHERE p.game_id=room.id AND p.is_active));
  ELSIF room.status='Active' THEN
    SELECT jsonb_build_object('number',t.turn_number,'playerName',u.name,
      'phase',CASE WHEN t.phase='WaitingReaction' THEN 'waiting_reaction' ELSE lower(t.phase) END,
      'secondsRemaining',CASE WHEN t.phase IN ('Play','Discard')
        THEN greatest(0,ceil(extract(epoch FROM t.deadline_at-CURRENT_TIMESTAMP)))::integer END)
      INTO current_turn FROM turns t JOIN player_sessions p ON p.id=t.player_id
      JOIN users u ON u.id=p.user_id WHERE t.game_id=room.id AND t.ended_at IS NULL
      ORDER BY t.turn_number DESC LIMIT 1;
    SELECT * INTO last_play FROM game_actions WHERE game_id=room.id AND type IN ('card_played','property')
      ORDER BY id DESC LIMIT 1;
    IF last_play.id IS NOT NULL THEN
      SELECT u.name INTO target_name FROM player_sessions p JOIN users u ON u.id=p.user_id
        WHERE p.game_id=room.id AND p.id=(last_play.payload->>'targetPlayerId')::bigint;
      SELECT jsonb_build_object('eventId',last_play.id,'name',c.name,'effectCode',c.effect_code,
        'type',lower(c.type),'sourceName',u.name,'targetName',target_name) INTO played
        FROM cards c JOIN player_sessions p ON p.id=last_play.player_id JOIN users u ON u.id=p.user_id
        WHERE c.effect_code=last_play.payload->>'effectCode' ORDER BY c.id LIMIT 1;
      IF last_play.type='card_played' THEN
        SELECT * INTO active_effect FROM pending_effects WHERE game_id=room.id ORDER BY id DESC LIMIT 1;
        SELECT jsonb_build_object('playerName',u.name,'secondsRemaining',
          greatest(0,ceil(extract(epoch FROM d.deadline_at-CURRENT_TIMESTAMP)))::integer)
          INTO responding FROM pending_decisions d JOIN player_sessions p ON p.id=d.player_id
          JOIN users u ON u.id=p.user_id WHERE d.effect_id=active_effect.id AND d.status='Active'
          ORDER BY d.queue_position LIMIT 1;
        SELECT jsonb_build_object('playerName',u.name,'choice',d.choice,
          'card',CASE WHEN c.id IS NOT NULL THEN jsonb_build_object('name',c.name,'type',lower(c.type),
            'effectCode',c.effect_code) END)
          INTO response FROM pending_decisions d JOIN player_sessions p ON p.id=d.player_id
          JOIN users u ON u.id=p.user_id LEFT JOIN card_instances ci ON ci.id=d.chosen_card_instance_id
          LEFT JOIN cards c ON c.id=ci.card_id WHERE d.effect_id=active_effect.id AND d.status IN ('Resolved','Expired')
          ORDER BY d.queue_position DESC LIMIT 1;
      END IF;
    END IF;
    result:=result || jsonb_build_object('turn',current_turn,'played',played,'responding',responding,'response',response);
  END IF;
END $$;

REVOKE ALL ON PROCEDURE game_api.create_game(bigint,smallint,integer,integer,boolean,text),
  game_api.set_controller_ready(bigint,bigint,boolean), game_api.get_table_state(bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON PROCEDURE game_api.create_game(bigint,smallint,integer,integer,boolean,text),
  game_api.set_controller_ready(bigint,bigint,boolean), game_api.get_table_state(bigint,bigint) TO samurai_app;
