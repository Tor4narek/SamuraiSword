CREATE OR REPLACE PROCEDURE game_api.get_state(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  me bigint;
  game_status text;
BEGIN
  me:=game_internal.require_player(p_game_id,p_actor_user_id);
  SELECT lower(gs.status) INTO game_status
    FROM game_sessions gs
    WHERE gs.id=p_game_id;
  SELECT jsonb_build_object( 'gameId',p_game_id, 'status',game_status, 'serverTime',CURRENT_TIMESTAMP, 'me',(
    SELECT jsonb_build_object( 'playerId',ps.id,'userId',ps.user_id,'seatPosition',ps.seat_position, 'role',lower(ps.role),
    'characterId',ps.character_id, 'characterName',(SELECT name FROM characters WHERE id=ps.character_id), 'honorTokens',
    ps.honor_tokens,'resilience',ps.resilience_current, 'hand',coalesce((
    SELECT jsonb_agg(jsonb_build_object( 'cardInstanceId',ci.id,'cardId',c.id,'name',c.name,'type',lower(c.type),
    'effectCode',c.effect_code)) FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.holder_player_id=ps.id
    AND ci.location='Hand'),'[]'::jsonb)) FROM player_sessions ps WHERE ps.id=me), 'players',(
    SELECT coalesce(jsonb_agg(jsonb_build_object( 'playerId',ps.id,'userId',ps.user_id,'name',u.name,'seatPosition',
    ps.seat_position, 'role',CASE WHEN ps.is_revealed OR game_status='finished' THEN lower(ps.role) ELSE NULL END,
    'characterId',ps.character_id,'characterName',(SELECT name FROM characters WHERE id=ps.character_id), 'honorTokens',
    ps.honor_tokens,'resilience',ps.resilience_current, 'handCount',(SELECT count(*) FROM card_instances
    WHERE holder_player_id=ps.id AND location='Hand'), 'table',coalesce((
    SELECT jsonb_agg(jsonb_build_object( 'cardInstanceId',ci.id,'cardId',c.id,'name',c.name,'effectCode',c.effect_code)
    ORDER BY ci.id) FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.holder_player_id=ps.id
    AND ci.location='Table'),'[]'::jsonb) ) ORDER BY ps.seat_position),'[]'::jsonb) FROM player_sessions ps
    JOIN users u ON u.id=ps.user_id WHERE ps.game_id=p_game_id AND ps.is_active), 'turn',(
    SELECT jsonb_build_object( 'turnId',t.id,'playerId',t.player_id,'number',t.turn_number, 'phase',CASE
    WHEN t.phase='WaitingReaction' THEN 'waiting_reaction' ELSE lower(t.phase) END, 'actionSecondsRemaining',CASE
    WHEN t.phase IN ('Play','Discard') AND game_status='active' THEN greatest(0,ceil(extract(epoch
    FROM t.deadline_at-CURRENT_TIMESTAMP))::integer) ELSE NULL END, 'endRequested',t.end_requested) FROM turns t
    WHERE t.game_id=p_game_id AND t.ended_at IS NULL ORDER BY t.turn_number DESC LIMIT 1), 'requiresResponse',EXISTS(
    SELECT 1 FROM pending_decisions d WHERE d.game_id=p_game_id AND d.player_id=me AND d.status='Active'), 'decision',(
    SELECT jsonb_build_object( 'decisionId',d.id,'kind',d.kind,'allowedChoices',d.allowed_choices, 'secondsRemaining',
    greatest(0,ceil(extract(epoch FROM d.deadline_at-CURRENT_TIMESTAMP))::integer), 'sourcePlayerId',e.source_player_id,
    'sourcePlayerName',source_user.name, 'cardInstanceId',e.card_instance_id,'cardName',c.name,'effectCode',e.effect_code,
    'payload',d.payload) FROM pending_decisions d JOIN pending_effects e ON e.id=d.effect_id
    JOIN player_sessions source_player ON source_player.id=e.source_player_id
    JOIN users source_user ON source_user.id=source_player.user_id JOIN card_instances ci ON ci.id=e.card_instance_id
    JOIN cards c ON c.id=ci.card_id WHERE d.game_id=p_game_id AND d.player_id=me AND d.status='Active'
    ORDER BY d.queue_position LIMIT 1) ) INTO result;
  -- Public room metadata survives refresh, host transfer, and direct lobby links.
  result := result || (SELECT jsonb_build_object('joinCode',join_code,'hostUserId',host_user_id,
    'maxPlayers',max_players,'playerCount',player_count,'createdAt',created_at) FROM game_sessions WHERE id=p_game_id);
  result := jsonb_set(result,'{me}',(result->'me') || (
    SELECT jsonb_build_object('characterCode',ch.ability_code,'abilityDescription',ch.ability_description,
      'maxResilience',ch.base_resilience,'roleVariant',ps.role_variant,
      'weaponLimit',1+(SELECT count(*) FROM card_instances ci JOIN cards c ON c.id=ci.card_id
        WHERE ci.holder_player_id=me AND ci.location='Table' AND c.effect_code='focus'))
    FROM player_sessions ps LEFT JOIN characters ch ON ch.id=ps.character_id WHERE ps.id=me));
  result := jsonb_set(result,'{players}',(SELECT coalesce(jsonb_agg(item || jsonb_build_object(
    'characterCode',ch.ability_code,'abilityDescription',ch.ability_description,'maxResilience',ch.base_resilience,
    'roleVariant',CASE WHEN item->>'role' IS NOT NULL THEN ps.role_variant ELSE NULL END) ORDER BY ps.seat_position),'[]')
    FROM jsonb_array_elements(result->'players') item JOIN player_sessions ps ON ps.id=(item->>'playerId')::bigint
    LEFT JOIN characters ch ON ch.id=ps.character_id));
  IF result->'turn' <> 'null'::jsonb THEN
    result := jsonb_set(result,'{turn}',(result->'turn') || jsonb_build_object('weaponsPlayed',
      (SELECT weapons_played FROM turns WHERE id=(result->'turn'->>'turnId')::bigint)));
  END IF;
  result := jsonb_set(result,'{me,hand}',(SELECT coalesce(jsonb_agg(item || jsonb_build_object(
    'attackDifficulty',cw.attack_difficulty,'wounds',cw.wounds)),'[]') FROM jsonb_array_elements(result->'me'->'hand') item
    LEFT JOIN card_weapons cw ON cw.card_id=(item->>'cardId')::bigint));
  result := result || jsonb_build_object(
    'deckCount',(SELECT count(*) FROM card_instances WHERE game_id=p_game_id AND location='Deck'),
    'discardCount',(SELECT count(*) FROM card_instances WHERE game_id=p_game_id AND location='Discard'),
    'publicEffect',(SELECT jsonb_build_object('effectId',e.id,'effectCode',e.effect_code,'sourcePlayerId',e.source_player_id,
      'targetPlayerId',e.payload->'targetPlayerId','status',lower(e.status),'cardInstanceId',e.card_instance_id,
      'cardName',c.name,'cardType',lower(c.type),'decisions',(SELECT coalesce(jsonb_agg(jsonb_build_object(
        'playerId',d.player_id,'status',lower(d.status),'choice',d.choice,'responseCardCode',response_card.effect_code)
        ORDER BY d.queue_position),'[]') FROM pending_decisions d
        LEFT JOIN card_instances response_ci ON response_ci.id=d.chosen_card_instance_id
        LEFT JOIN cards response_card ON response_card.id=response_ci.card_id WHERE d.effect_id=e.id))
      FROM pending_effects e JOIN card_instances ci ON ci.id=e.card_instance_id JOIN cards c ON c.id=ci.card_id
      WHERE e.game_id=p_game_id AND e.created_at >= coalesce((SELECT created_at FROM turns
        WHERE game_id=p_game_id AND ended_at IS NULL ORDER BY turn_number DESC LIMIT 1),'-infinity')
      ORDER BY e.id DESC LIMIT 1));

END
$procedure$;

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
    WHERE ps.user_id=p_actor_user_id AND lower(gs.status)=lower(p_status))) INTO result
    FROM (SELECT coalesce(gs.finished_at,gs.started_at,gs.created_at) sort_at,jsonb_build_object('gameId',gs.id,'status',
      lower(gs.status),'joinCode',gs.join_code,'hostName',(SELECT name FROM users WHERE id=gs.host_user_id),'hostUserId',gs.host_user_id,'playerCount',gs.player_count,'maxPlayers',gs.max_players,'startedAt',
      gs.started_at,'finishedAt',gs.finished_at,'myRole',lower(ps.role),'winnerTeam',gr.winner_team) item
      FROM player_sessions ps JOIN game_sessions gs ON gs.id=ps.game_id LEFT JOIN game_results gr ON gr.game_id=gs.id
      WHERE ps.user_id=p_actor_user_id AND lower(gs.status)=lower(p_status)
      ORDER BY sort_at DESC LIMIT p_limit OFFSET p_offset) q;
END
$procedure$;

-- Public history intentionally excludes hidden card IDs and random selections.
CREATE OR REPLACE PROCEDURE game_api.list_events(IN p_game_id bigint, IN p_actor_user_id bigint,
 IN p_limit integer, IN p_offset integer, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 PERFORM game_internal.require_player(p_game_id,p_actor_user_id);
 SELECT jsonb_build_object('items',coalesce(jsonb_agg(item ORDER BY event_id DESC),'[]'),
 'limit',p_limit,'offset',p_offset,'total',(SELECT count(*) FROM game_actions WHERE game_id=p_game_id)) INTO result
 FROM (SELECT ga.id event_id,jsonb_build_object('id',ga.id,'type',ga.type,'playerId',ga.player_id,
 'createdAt',ga.created_at,'payload',jsonb_strip_nulls(jsonb_build_object('count',ga.payload->'count',
 'fromPlayerId',ga.payload->'fromPlayerId','toPlayerId',ga.payload->'toPlayerId',
 'sourcePlayerId',ga.payload->'sourcePlayerId','targetPlayerId',ga.payload->'targetPlayerId',
 'effectCode',ga.payload->'effectCode','reason',ga.payload->'reason'))) item
 FROM game_actions ga WHERE ga.game_id=p_game_id ORDER BY ga.id DESC LIMIT p_limit OFFSET p_offset) q;
END $$;
GRANT EXECUTE ON PROCEDURE game_api.list_events(bigint,bigint,integer,integer) TO samurai_app;
