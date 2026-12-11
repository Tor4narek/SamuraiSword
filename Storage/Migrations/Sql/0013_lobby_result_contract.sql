CREATE OR REPLACE PROCEDURE game_api.list_my_games(
  IN p_actor_user_id bigint,
  IN p_status text,
  IN p_limit integer,
  IN p_offset integer,
  OUT result jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  IF lower(p_status) NOT IN('waiting','active','finished') OR p_limit NOT BETWEEN 1 AND 100 OR p_offset<0 THEN
    RAISE EXCEPTION 'Invalid list parameters' USING ERRCODE='22023';
  END IF;
  SELECT jsonb_build_object('items',coalesce(jsonb_agg(item ORDER BY sort_at DESC),'[]'),'limit',p_limit,'offset',p_offset,
    'total',(SELECT count(*) FROM player_sessions ps JOIN game_sessions gs ON gs.id=ps.game_id
    WHERE ps.user_id=p_actor_user_id AND ps.is_active AND lower(gs.status)=lower(p_status))) INTO result
    FROM (SELECT coalesce(gs.finished_at,gs.started_at,gs.created_at) sort_at,jsonb_build_object('gameId',gs.id,'status',
      lower(gs.status),'joinCode',gs.join_code,'hostName',(SELECT name FROM users WHERE id=gs.host_user_id),'hostUserId',gs.host_user_id,'playerCount',gs.player_count,'maxPlayers',gs.max_players,'createdAt',gs.created_at,'startedAt',
      gs.started_at,'finishedAt',gs.finished_at,'myRole',lower(ps.role),'winnerTeam',gr.winner_team) item
      FROM player_sessions ps JOIN game_sessions gs ON gs.id=ps.game_id LEFT JOIN game_results gr ON gr.game_id=gs.id
      WHERE ps.user_id=p_actor_user_id AND ps.is_active AND lower(gs.status)=lower(p_status)
      ORDER BY sort_at DESC LIMIT p_limit OFFSET p_offset) q;
END
$procedure$;

CREATE OR REPLACE PROCEDURE game_api.get_result(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  PERFORM game_internal.require_player(p_game_id,p_actor_user_id);
  SELECT jsonb_build_object('gameId',game_id,'reason',reason,'winnerTeam',winner_team,'teamScores',
    scores_json->'teamScores','players',scores_json->'players','finishedAt',finished_at) INTO result
    FROM game_results
    WHERE game_id=p_game_id;
  IF result IS NULL THEN
    RAISE EXCEPTION 'Finished result not found' USING ERRCODE='P0002';
  END IF;
  result:=jsonb_set(result,'{teamScores}',(SELECT coalesce(jsonb_agg(team || jsonb_build_object('penalty',
    (team->>'score')::integer-coalesce((SELECT sum((player->>'score')::integer)
      FROM jsonb_array_elements(result->'players') player WHERE player->>'team'=team->>'team'),0))),'[]')
    FROM jsonb_array_elements(result->'teamScores') team));
END
$procedure$;