-- Private rooms are omitted from public listings. Joining them requires the invitation code.
-- The original join implementation is kept internal so a game ID cannot bypass the check.
ALTER PROCEDURE game_api.join_game(bigint,bigint) SET SCHEMA game_internal;
REVOKE ALL ON PROCEDURE game_internal.join_game(bigint,bigint) FROM PUBLIC, samurai_app;

CREATE OR REPLACE PROCEDURE game_api.create_game(
  IN p_actor_user_id bigint, IN p_max_players smallint, IN p_action_seconds integer,
  IN p_reaction_seconds integer, IN p_private boolean, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE code text; bytes bytea; alphabet constant text:='ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
BEGIN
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
        -- Generate another code if it is already in use.
      END;
    END LOOP;
    result:=result || jsonb_build_object('joinCode',code);
  END IF;
  result:=result || jsonb_build_object('isPrivate',coalesce(p_private,false));
END $$;

CREATE OR REPLACE PROCEDURE game_api.join_game(
  IN p_game_id bigint, IN p_actor_user_id bigint, IN p_join_code text, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE g game_sessions%ROWTYPE;
BEGIN
  SELECT * INTO g FROM game_sessions WHERE id=p_game_id FOR UPDATE;
  IF NOT FOUND OR (g.is_private AND
      (p_join_code IS NULL OR upper(trim(p_join_code)) IS DISTINCT FROM trim(g.join_code))) THEN
    RAISE EXCEPTION 'Game not found' USING ERRCODE='P0002';
  END IF;
  CALL game_internal.join_game(p_game_id,p_actor_user_id,result);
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
      'playerCount',gs.player_count,'maxPlayers',gs.max_players,'isPrivate',gs.is_private,
      'createdAt',gs.created_at,'startedAt',gs.started_at,'finishedAt',gs.finished_at,
      'myRole',lower(ps.role),'winnerTeam',gr.winner_team) item
    FROM player_sessions ps JOIN game_sessions gs ON gs.id=ps.game_id
    LEFT JOIN game_results gr ON gr.game_id=gs.id
    WHERE ps.user_id=p_actor_user_id AND ps.is_active AND lower(gs.status)=lower(p_status)
    ORDER BY sort_at DESC LIMIT p_limit OFFSET p_offset) q;
END $$;

CREATE OR REPLACE PROCEDURE game_api.join_game_by_code(
  IN p_join_code text, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE gid bigint;
BEGIN
  SELECT id INTO gid FROM game_sessions WHERE join_code=upper(trim(p_join_code)) AND status='Waiting';
  IF gid IS NULL THEN RAISE EXCEPTION 'Game not found' USING ERRCODE='P0002'; END IF;
  CALL game_api.join_game(gid,p_actor_user_id,p_join_code,result);
END $$;

CREATE OR REPLACE PROCEDURE game_api.list_games(IN p_status text, IN p_limit integer, IN p_offset integer, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF p_limit NOT BETWEEN 1 AND 100 OR p_offset<0 OR lower(p_status) NOT IN ('waiting','active','finished') THEN
    RAISE EXCEPTION 'Invalid list parameters' USING ERRCODE='22023';
  END IF;
  SELECT jsonb_build_object('items',coalesce(jsonb_agg(item ORDER BY created_at DESC),'[]'::jsonb),
    'limit',p_limit,'offset',p_offset,'total',(SELECT count(*) FROM game_sessions
      WHERE lower(status)=lower(p_status) AND NOT is_private)) INTO result
  FROM (SELECT gs.created_at,jsonb_build_object('gameId',gs.id,'joinCode',gs.join_code,
    'status',lower(gs.status),'hostUserId',gs.host_user_id,'hostName',u.name,'playerCount',gs.player_count,
    'maxPlayers',gs.max_players,'createdAt',gs.created_at,'isPrivate',false) item
    FROM game_sessions gs JOIN users u ON u.id=gs.host_user_id
    WHERE lower(gs.status)=lower(p_status) AND NOT gs.is_private
    ORDER BY gs.created_at DESC LIMIT p_limit OFFSET p_offset) q;
END $$;

-- A revision changes with every persisted game-state mutation. The update participates
-- in the same transaction, so rolled-back actions do not advance the revision.
CREATE OR REPLACE FUNCTION game_internal.bump_game_version() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE gid bigint;
BEGIN
  IF TG_OP='UPDATE' AND NEW IS NOT DISTINCT FROM OLD THEN RETURN NEW; END IF;
  IF TG_OP='DELETE' THEN gid:=OLD.game_id; ELSE gid:=NEW.game_id; END IF;
  UPDATE game_sessions SET state_version=state_version+1,state_changed_at=clock_timestamp() WHERE id=gid;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION game_internal.bump_session_version() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF (NEW.status,NEW.player_count,NEW.max_players,NEW.host_user_id,NEW.is_private)
    IS DISTINCT FROM (OLD.status,OLD.player_count,OLD.max_players,OLD.host_user_id,OLD.is_private) THEN
    NEW.state_version:=OLD.state_version+1;
    NEW.state_changed_at:=clock_timestamp();
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER session_state_version BEFORE UPDATE OF status,player_count,max_players,host_user_id,is_private
  ON game_sessions FOR EACH ROW EXECUTE FUNCTION game_internal.bump_session_version();

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['player_sessions','turns','card_instances','pending_effects',
    'pending_decisions','game_actions','game_results'] LOOP
    EXECUTE format('CREATE TRIGGER game_state_version AFTER INSERT OR UPDATE OR DELETE ON %I
      FOR EACH ROW EXECUTE FUNCTION game_internal.bump_game_version()',t);
  END LOOP;
END $$;

-- Read the revision and the snapshot while holding the same session lock.
ALTER PROCEDURE game_api.get_state(bigint,bigint) RENAME TO get_state_snapshot;
ALTER PROCEDURE game_api.get_state_snapshot(bigint,bigint) SET SCHEMA game_internal;
REVOKE ALL ON PROCEDURE game_internal.get_state_snapshot(bigint,bigint) FROM PUBLIC, samurai_app;
CREATE OR REPLACE PROCEDURE game_api.get_state(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE version bigint; private_room boolean; changed_at timestamptz;
BEGIN
  SELECT state_version,is_private,state_changed_at INTO version,private_room,changed_at
    FROM game_sessions WHERE id=p_game_id FOR SHARE;
  CALL game_internal.get_state_snapshot(p_game_id,p_actor_user_id,result);
  result:=result || jsonb_build_object('stateVersion',version,'isPrivate',private_room,
    'stateChangedAt',changed_at,'snapshotAt',clock_timestamp());
END $$;

REVOKE ALL ON PROCEDURE game_api.create_game(bigint,smallint,integer,integer,boolean) FROM PUBLIC;
REVOKE ALL ON PROCEDURE game_api.join_game(bigint,bigint,text) FROM PUBLIC;
REVOKE ALL ON PROCEDURE game_api.join_game_by_code(text,bigint) FROM PUBLIC;
REVOKE ALL ON PROCEDURE game_api.get_state(bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON PROCEDURE game_api.create_game(bigint,smallint,integer,integer,boolean),
  game_api.join_game(bigint,bigint,text), game_api.join_game_by_code(text,bigint),
  game_api.get_state(bigint,bigint) TO samurai_app;
REVOKE ALL ON FUNCTION game_internal.bump_game_version(), game_internal.bump_session_version() FROM PUBLIC;
