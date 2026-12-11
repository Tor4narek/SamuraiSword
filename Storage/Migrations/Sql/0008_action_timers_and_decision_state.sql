-- A turn deadline now belongs to the next action, not to the whole turn.
-- Reaction deadlines begin when each queued decision becomes active.

DROP PROCEDURE game_api.create_game(bigint, smallint, uuid);

CREATE PROCEDURE game_api.create_game(IN p_actor_user_id bigint, IN p_max_players smallint, IN p_action_seconds integer, IN p_reaction_seconds integer, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE gid bigint; code text; pid bigint;
        hash text:=md5(concat_ws(':',p_actor_user_id,p_max_players,p_action_seconds,p_reaction_seconds)); old jsonb;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
  CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'create_game',hash,old);
  IF old IS NOT NULL THEN result:=old; RETURN; END IF;
  IF p_max_players NOT BETWEEN 4 AND 7 OR p_action_seconds NOT BETWEEN 1 AND 3600
     OR p_reaction_seconds NOT BETWEEN 1 AND 3600
     OR NOT EXISTS(SELECT 1 FROM users WHERE id=p_actor_user_id)
  THEN RAISE EXCEPTION 'Invalid game data or timer configuration' USING ERRCODE='22023'; END IF;
  LOOP
    SELECT string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789',(floor(random()*32)+1)::integer,1),'')
      INTO code FROM generate_series(1,6);
    EXIT WHEN NOT EXISTS(SELECT 1 FROM game_sessions WHERE join_code=code);
  END LOOP;
  INSERT INTO game_sessions(host_user_id,join_code,status,player_count,max_players,turn_duration_seconds,reaction_duration_seconds,ruleset_code,created_at)
  VALUES(p_actor_user_id,code,'Waiting',1,p_max_players,p_action_seconds,p_reaction_seconds,'base',CURRENT_TIMESTAMP) RETURNING id INTO gid;
  INSERT INTO player_sessions(game_id,user_id,seat_position,honor_tokens,resilience_current,is_revealed,is_reacted,is_active,joined_at)
  VALUES(gid,p_actor_user_id,1,4,0,false,false,true,CURRENT_TIMESTAMP) RETURNING id INTO pid;
  result:=jsonb_build_object('gameId',gid,'playerId',pid,'joinCode',code,'status','waiting','playerCount',1,'maxPlayers',p_max_players);
  CALL game_internal.save_request_result(p_actor_user_id,p_request_id,gid,'create_game',hash,result);
END $$;

CREATE OR REPLACE PROCEDURE game_api.play_property(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_card_instance_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; code text; old jsonb;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
  CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'play_property',md5(p_game_id||':'||p_card_instance_id),old);
  IF old IS NOT NULL THEN result:=old; RETURN; END IF;
  PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE;
  actor:=game_internal.require_player(p_game_id,p_actor_user_id);
  IF NOT EXISTS(SELECT 1 FROM turns WHERE id=game_internal.current_turn_id(p_game_id)
                AND player_id=actor AND phase='Play' AND deadline_at>CURRENT_TIMESTAMP)
  THEN RAISE EXCEPTION 'Not playable turn' USING ERRCODE='P0001'; END IF;
  SELECT c.effect_code INTO code FROM card_instances ci JOIN cards c ON c.id=ci.card_id
   WHERE ci.id=p_card_instance_id AND ci.game_id=p_game_id AND ci.holder_player_id=actor
     AND ci.location='Hand' AND c.type='Property';
  IF code IS NULL THEN RAISE EXCEPTION 'Property card not owned' USING ERRCODE='22023'; END IF;
  CALL game_internal.apply_property_effect(p_game_id,actor,p_card_instance_id,code);
  CALL game_internal.reset_action_deadline(p_game_id);
  result:=jsonb_build_object('gameId',p_game_id,'cardInstanceId',p_card_instance_id,'propertyCode',code,
    'copiesInPlay',(SELECT count(*) FROM card_instances ci JOIN cards c ON c.id=ci.card_id
                     WHERE ci.game_id=p_game_id AND ci.holder_player_id=actor
                       AND ci.location='Table' AND c.effect_code=code),'gameStatus','active');
  CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'play_property',md5(p_game_id||':'||p_card_instance_id),result);
END $$;

GRANT EXECUTE ON PROCEDURE game_api.create_game(bigint, smallint, integer, integer, uuid) TO samurai_app;

CREATE PROCEDURE game_internal.reset_action_deadline(IN p_game_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  UPDATE turns t
     SET deadline_at=CURRENT_TIMESTAMP+make_interval(secs=>gs.turn_duration_seconds)
    FROM game_sessions gs
   WHERE t.id=game_internal.current_turn_id(p_game_id) AND gs.id=p_game_id
     AND gs.status='Active' AND t.ended_at IS NULL AND t.phase IN ('Play','Discard');
END $$;

REVOKE ALL ON PROCEDURE game_internal.reset_action_deadline(bigint) FROM PUBLIC;

CREATE OR REPLACE PROCEDURE game_internal.activate_next_decision(IN p_game_id bigint, IN p_effect_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE activated integer;
BEGIN
  UPDATE pending_decisions d
     SET status='Active', deadline_at=CURRENT_TIMESTAMP+make_interval(secs=>gs.reaction_duration_seconds)
    FROM game_sessions gs
   WHERE d.id=(SELECT id FROM pending_decisions WHERE game_id=p_game_id AND effect_id=p_effect_id
                AND status='Pending' ORDER BY queue_position LIMIT 1)
     AND gs.id=p_game_id;
  GET DIAGNOSTICS activated = ROW_COUNT;
  IF activated>0 THEN
    UPDATE turns SET phase='WaitingReaction' WHERE id=game_internal.current_turn_id(p_game_id);
  END IF;
END $$;

CREATE OR REPLACE PROCEDURE game_internal.close_pending_effect(IN p_game_id bigint, IN p_effect_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_card_instance_id bigint;
BEGIN
  UPDATE pending_effects SET status='Resolved',resolved_at=CURRENT_TIMESTAMP
   WHERE id=p_effect_id AND game_id=p_game_id RETURNING card_instance_id INTO v_card_instance_id;
  UPDATE card_instances SET location='Discard',holder_player_id=NULL
   WHERE id=v_card_instance_id AND location='Resolving';
  UPDATE turns SET phase=CASE WHEN end_requested THEN 'Discard' ELSE 'Play' END
   WHERE id=game_internal.current_turn_id(p_game_id)
     AND EXISTS(SELECT 1 FROM game_sessions WHERE id=p_game_id AND status='Active');
  CALL game_internal.reset_action_deadline(p_game_id);
END $$;

CREATE OR REPLACE PROCEDURE game_internal.request_turn_end(IN p_game_id bigint, IN p_turn_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  UPDATE turns SET end_requested=true,
    phase=CASE WHEN EXISTS(SELECT 1 FROM pending_decisions WHERE game_id=p_game_id
                           AND status IN('Pending','Active')) THEN 'WaitingReaction' ELSE 'Discard' END
   WHERE id=p_turn_id AND game_id=p_game_id;
  CALL game_internal.reset_action_deadline(p_game_id);
END $$;

CREATE OR REPLACE PROCEDURE game_api.process_timeouts(IN p_batch_limit integer, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE d record; t record; decisions integer:=0; turns_count integer:=0; now_at timestamptz:=CURRENT_TIMESTAMP;
BEGIN
  IF p_batch_limit NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Invalid batch limit' USING ERRCODE='22023'; END IF;
  FOR d IN SELECT pd.id,pd.game_id FROM pending_decisions pd
             JOIN game_sessions gs ON gs.id=pd.game_id AND gs.status='Active'
            WHERE pd.status='Active' AND pd.deadline_at<=now_at
            ORDER BY pd.deadline_at LIMIT p_batch_limit FOR UPDATE OF pd SKIP LOCKED
  LOOP
    CALL game_internal.expire_decision(d.game_id,d.id,now_at); decisions:=decisions+1;
  END LOOP;
  FOR t IN SELECT tr.id,tr.game_id FROM turns tr
             JOIN game_sessions gs ON gs.id=tr.game_id AND gs.status='Active'
            WHERE tr.ended_at IS NULL AND tr.phase IN ('Play','Discard') AND tr.deadline_at<=now_at
            ORDER BY tr.deadline_at LIMIT greatest(0,p_batch_limit-decisions) FOR UPDATE OF tr SKIP LOCKED
  LOOP
    CALL game_internal.process_expired_turn(t.game_id,t.id,now_at); turns_count:=turns_count+1;
  END LOOP;
  result:=jsonb_build_object('processedDecisions',decisions,'processedTurns',turns_count,'processedAt',now_at);
END $$;

-- Each player sees only their own active decision. Public information about the
-- played card and its source is included so the UI can explain the reaction.
CREATE OR REPLACE PROCEDURE game_api.get_state(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE me bigint; game_status text;
BEGIN
  me:=game_internal.require_player(p_game_id,p_actor_user_id);
  SELECT lower(gs.status) INTO game_status FROM game_sessions gs WHERE gs.id=p_game_id;
  SELECT jsonb_build_object(
    'gameId',p_game_id,
    'status',game_status,
    'serverTime',CURRENT_TIMESTAMP,
    'me',(SELECT jsonb_build_object(
      'playerId',ps.id,'userId',ps.user_id,'seatPosition',ps.seat_position,
      'role',lower(ps.role),'characterId',ps.character_id,
      'characterName',(SELECT name FROM characters WHERE id=ps.character_id),
      'honorTokens',ps.honor_tokens,'resilience',ps.resilience_current,
      'hand',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'cardInstanceId',ci.id,'cardId',c.id,'name',c.name,'type',lower(c.type),'effectCode',c.effect_code))
        FROM card_instances ci JOIN cards c ON c.id=ci.card_id
        WHERE ci.holder_player_id=ps.id AND ci.location='Hand'),'[]'::jsonb))
      FROM player_sessions ps WHERE ps.id=me),
    'players',(SELECT coalesce(jsonb_agg(jsonb_build_object(
      'playerId',ps.id,'userId',ps.user_id,'name',u.name,'seatPosition',ps.seat_position,
      'role',CASE WHEN ps.is_revealed OR game_status='finished' THEN lower(ps.role) ELSE NULL END,
      'characterId',ps.character_id,'characterName',(SELECT name FROM characters WHERE id=ps.character_id),
      'honorTokens',ps.honor_tokens,'resilience',ps.resilience_current,
      'handCount',(SELECT count(*) FROM card_instances WHERE holder_player_id=ps.id AND location='Hand'),
      'table',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'cardInstanceId',ci.id,'cardId',c.id,'name',c.name,'effectCode',c.effect_code) ORDER BY ci.id)
        FROM card_instances ci JOIN cards c ON c.id=ci.card_id
        WHERE ci.holder_player_id=ps.id AND ci.location='Table'),'[]'::jsonb)
      ) ORDER BY ps.seat_position),'[]'::jsonb)
      FROM player_sessions ps JOIN users u ON u.id=ps.user_id
      WHERE ps.game_id=p_game_id AND ps.is_active),
    'turn',(SELECT jsonb_build_object(
      'turnId',t.id,'playerId',t.player_id,'number',t.turn_number,
      'phase',CASE WHEN t.phase='WaitingReaction' THEN 'waiting_reaction' ELSE lower(t.phase) END,
      'actionSecondsRemaining',CASE WHEN t.phase IN ('Play','Discard') AND game_status='active'
        THEN greatest(0,ceil(extract(epoch FROM t.deadline_at-CURRENT_TIMESTAMP))::integer) ELSE NULL END,
      'endRequested',t.end_requested)
      FROM turns t WHERE t.game_id=p_game_id AND t.ended_at IS NULL
      ORDER BY t.turn_number DESC LIMIT 1),
    'requiresResponse',EXISTS(SELECT 1 FROM pending_decisions d
      WHERE d.game_id=p_game_id AND d.player_id=me AND d.status='Active'),
    'decision',(SELECT jsonb_build_object(
      'decisionId',d.id,'kind',d.kind,'allowedChoices',d.allowed_choices,
      'secondsRemaining',greatest(0,ceil(extract(epoch FROM d.deadline_at-CURRENT_TIMESTAMP))::integer),
      'sourcePlayerId',e.source_player_id,'sourcePlayerName',source_user.name,
      'cardInstanceId',e.card_instance_id,'cardName',c.name,'effectCode',e.effect_code,
      'payload',d.payload)
      FROM pending_decisions d JOIN pending_effects e ON e.id=d.effect_id
      JOIN player_sessions source_player ON source_player.id=e.source_player_id
      JOIN users source_user ON source_user.id=source_player.user_id
      JOIN card_instances ci ON ci.id=e.card_instance_id
      JOIN cards c ON c.id=ci.card_id
      WHERE d.game_id=p_game_id AND d.player_id=me AND d.status='Active'
      ORDER BY d.queue_position LIMIT 1)
  ) INTO result;
END $$;
