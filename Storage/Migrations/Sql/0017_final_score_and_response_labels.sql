-- Итоговые очки без штрафа. Причина штрафа передаётся при завершении партии.
CREATE OR REPLACE FUNCTION game_internal.build_scores(p_game_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
WITH meta AS (
  SELECT count(*)::integer n FROM player_sessions WHERE game_id=p_game_id AND is_active
), players AS (
  SELECT ps.id player_id,ps.user_id,u.name,ps.role,ps.honor_tokens,
    CASE WHEN ps.role IN ('Shogun','Samurai') THEN 'shogun'
         WHEN ps.role='Ninja' THEN 'ninja' ELSE 'ronin' END team,
    CASE ps.role
      WHEN 'Shogun' THEN 1
      WHEN 'Samurai' THEN CASE WHEN m.n IN (4,6) THEN 2 ELSE 1 END
      WHEN 'Ninja' THEN CASE WHEN m.n=4 AND ps.role_variant='large_star' THEN 2 ELSE 1 END
      WHEN 'Ronin' THEN CASE WHEN m.n=5 THEN 2 ELSE 3 END
      ELSE 1 END multiplier
  FROM player_sessions ps JOIN users u ON u.id=ps.user_id CROSS JOIN meta m
  WHERE ps.game_id=p_game_id AND ps.is_active
), scored AS (
  SELECT *,honor_tokens*multiplier score FROM players
), teams AS (
  SELECT team,sum(score)::integer score FROM scored GROUP BY team
), winner AS (
  SELECT team FROM teams ORDER BY score DESC,CASE team WHEN 'ninja' THEN 0 WHEN 'shogun' THEN 1 ELSE 2 END LIMIT 1
)
SELECT jsonb_build_object(
  'winnerTeam',(SELECT team FROM winner),
  'teamScores',(SELECT coalesce(jsonb_agg(jsonb_build_object('team',team,'score',score) ORDER BY score DESC),'[]') FROM teams),
  'players',(SELECT coalesce(jsonb_agg(jsonb_build_object('playerId',player_id,'userId',user_id,'name',name,
    'role',lower(role),'roleMultiplier',multiplier,'honorTokens',honor_tokens,'score',score,'team',team)
    ORDER BY player_id),'[]') FROM scored)
)
$$;

-- Применить штраф только к команде, указанной причиной завершения.
CREATE OR REPLACE FUNCTION game_internal.build_final_scores(p_game_id bigint,p_penalty_team text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
WITH base AS (SELECT game_internal.build_scores(p_game_id) data),
teams AS (
  SELECT item->>'team' team,(item->>'score')::integer -
    CASE WHEN item->>'team'=p_penalty_team THEN 3 ELSE 0 END score
  FROM base CROSS JOIN LATERAL jsonb_array_elements(data->'teamScores') item
), winner AS (
  SELECT team FROM teams ORDER BY score DESC,CASE team WHEN 'ninja' THEN 0 WHEN 'shogun' THEN 1 ELSE 2 END LIMIT 1
)
SELECT data || jsonb_build_object(
  'winnerTeam',(SELECT team FROM winner),
  'teamScores',(SELECT coalesce(jsonb_agg(jsonb_build_object('team',team,'score',score) ORDER BY score DESC),'[]') FROM teams)
) FROM base
$$;

CREATE OR REPLACE PROCEDURE game_internal.finish_game(
  IN p_game_id bigint, IN p_reason_code text, IN p_finished_at timestamptz, IN p_penalty_team text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE scores jsonb;
BEGIN
  IF NOT EXISTS(SELECT 1 FROM game_sessions WHERE id=p_game_id AND status='Active') THEN RETURN; END IF;
  scores:=game_internal.build_final_scores(p_game_id,p_penalty_team);
  INSERT INTO game_results(game_id,reason,winner_team,scores_json,finished_at)
    VALUES(p_game_id,p_reason_code,scores->>'winnerTeam',scores,p_finished_at) ON CONFLICT(game_id) DO NOTHING;
  UPDATE game_sessions SET status='Finished',finished_at=p_finished_at WHERE id=p_game_id;
  UPDATE player_sessions SET is_revealed=true WHERE game_id=p_game_id;
  UPDATE pending_effects SET status='Cancelled',resolved_at=p_finished_at
    WHERE game_id=p_game_id AND status IN ('Pending','Active');
  UPDATE pending_decisions SET status='Cancelled',resolved_at=p_finished_at
    WHERE game_id=p_game_id AND status IN ('Pending','Active');
END $$;

CREATE OR REPLACE PROCEDURE game_internal.finish_game(
  IN p_game_id bigint, IN p_reason_code text, IN p_finished_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  CALL game_internal.finish_game(p_game_id,p_reason_code,p_finished_at,NULL);
END $$;

-- Последняя честь передаётся союзнику только при поражении от него.
CREATE OR REPLACE PROCEDURE game_internal.transfer_honor(
  IN p_game_id bigint, IN p_from_player_id bigint, IN p_to_player_id bigint,
  IN p_amount integer, IN p_reason_code text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE remaining integer; from_team text; to_team text;
BEGIN
  IF p_amount<=0 THEN RAISE EXCEPTION 'amount must be positive' USING ERRCODE='22023'; END IF;
  UPDATE player_sessions SET honor_tokens=greatest(0,honor_tokens-p_amount)
    WHERE id=p_from_player_id AND game_id=p_game_id
    RETURNING honor_tokens,CASE WHEN role IN ('Shogun','Samurai') THEN 'shogun'
      WHEN role='Ninja' THEN 'ninja' ELSE 'ronin' END INTO remaining,from_team;
  IF p_to_player_id IS NOT NULL THEN
    UPDATE player_sessions SET honor_tokens=honor_tokens+p_amount
      WHERE id=p_to_player_id AND game_id=p_game_id
      RETURNING CASE WHEN role IN ('Shogun','Samurai') THEN 'shogun'
        WHEN role='Ninja' THEN 'ninja' ELSE 'ronin' END INTO to_team;
  END IF;
  INSERT INTO game_actions(game_id,player_id,type,payload)
    VALUES(p_game_id,p_from_player_id,'honor_transfer',jsonb_build_object('fromPlayerId',p_from_player_id,
      'toPlayerId',p_to_player_id,'amount',p_amount,'reason',p_reason_code));
  IF remaining=0 AND p_reason_code='defeated' AND p_from_player_id<>p_to_player_id
     AND from_team=to_team AND from_team IN ('shogun','ninja') THEN
    CALL game_internal.finish_game(p_game_id,'honor_depleted',CURRENT_TIMESTAMP,from_team);
  ELSE
    CALL game_internal.check_game_finished(p_game_id,p_from_player_id,'honor_depleted');
  END IF;
END $$;

CREATE OR REPLACE PROCEDURE game_internal.check_game_finished(
  IN p_game_id bigint, IN p_trigger_player_id bigint, IN p_reason_code text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF EXISTS(SELECT 1 FROM game_sessions WHERE id=p_game_id AND status='Active')
     AND EXISTS(SELECT 1 FROM player_sessions WHERE game_id=p_game_id AND honor_tokens=0) THEN
    CALL game_internal.finish_game(p_game_id,p_reason_code,CURRENT_TIMESTAMP);
  END IF;
END $$;

-- Публикуем время активного ответа для подписей всех участников.
CREATE OR REPLACE PROCEDURE game_api.get_state(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE version bigint; private_room boolean; changed_at timestamptz; response_seconds integer;
BEGIN
  SELECT state_version,is_private,state_changed_at INTO version,private_room,changed_at
    FROM game_sessions WHERE id=p_game_id FOR SHARE;
  CALL game_internal.get_state_snapshot(p_game_id,p_actor_user_id,result);
  IF result->'publicEffect'->>'status'='active' THEN
    SELECT greatest(0,ceil(extract(epoch FROM deadline_at-CURRENT_TIMESTAMP)))::integer
      INTO response_seconds FROM pending_decisions
      WHERE game_id=p_game_id AND effect_id=(result->'publicEffect'->>'effectId')::bigint
        AND status='Active' ORDER BY queue_position LIMIT 1;
    result:=jsonb_set(result,'{publicEffect,activeDecisionSecondsRemaining}',coalesce(to_jsonb(response_seconds),'null'::jsonb));
  END IF;
  result:=result || jsonb_build_object('stateVersion',version,'isPrivate',private_room,
    'stateChangedAt',changed_at,'snapshotAt',clock_timestamp());
END $$;

REVOKE ALL ON FUNCTION game_internal.build_final_scores(bigint,text) FROM PUBLIC;
REVOKE ALL ON PROCEDURE game_internal.finish_game(bigint,text,timestamptz,text) FROM PUBLIC;
