-- Назначение: Записать фактическую потерю/получение чести и стойкости.
-- Как работает: AFTER UPDATE сравнивает OLD/NEW, не меняет игровые правила.
-- Начальная раздача в Waiting не создаёт события; изменения активной партии публичны.
CREATE OR REPLACE FUNCTION game_internal.record_resource_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF NOT EXISTS(SELECT 1 FROM game_sessions WHERE id=NEW.game_id AND status='Active') THEN RETURN NEW; END IF;
  IF NEW.resilience_current IS DISTINCT FROM OLD.resilience_current THEN
    INSERT INTO game_actions(game_id,player_id,type,payload) VALUES(NEW.game_id,NEW.id,'resource_change',
      jsonb_build_object('resource','resilience','before',OLD.resilience_current,'after',NEW.resilience_current,
        'delta',NEW.resilience_current-OLD.resilience_current));
  END IF;
  IF NEW.honor_tokens IS DISTINCT FROM OLD.honor_tokens THEN
    INSERT INTO game_actions(game_id,player_id,type,payload) VALUES(NEW.game_id,NEW.id,'resource_change',
      jsonb_build_object('resource','honor','before',OLD.honor_tokens,'after',NEW.honor_tokens,
        'delta',NEW.honor_tokens-OLD.honor_tokens));
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS player_resource_change ON player_sessions;
CREATE TRIGGER player_resource_change AFTER UPDATE OF resilience_current,honor_tokens ON player_sessions
  FOR EACH ROW EXECUTE FUNCTION game_internal.record_resource_change();

-- Назначение: Состояние партии с публичными событиями ресурсов для анимаций всех участников.
-- Как работает: Сохраняет приватность рук/ролей и добавляет дельты чести/стойкости.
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
    'discardTop',(SELECT jsonb_build_object('cardInstanceId',ci.id,'cardId',c.id,'name',c.name,'effectCode',c.effect_code,'type',lower(c.type))
      FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.game_id=p_game_id AND ci.location='Discard'
      AND ci.discard_order IS NOT NULL ORDER BY ci.discard_order DESC LIMIT 1),
    'publicEffect',(SELECT jsonb_build_object('effectId',e.id,'effectCode',e.effect_code,'sourcePlayerId',e.source_player_id,
      'targetPlayerId',e.payload->'targetPlayerId','status',lower(e.status),'cardInstanceId',e.card_instance_id,
      'cardName',c.name,'cardType',lower(c.type),'resolvedAt',e.resolved_at,'decisions',(SELECT coalesce(jsonb_agg(jsonb_build_object(
        'playerId',d.player_id,'status',lower(d.status),'choice',d.choice,'responseCardCode',response_card.effect_code,'responseCardInstanceId',d.chosen_card_instance_id)
        ORDER BY d.queue_position),'[]') FROM pending_decisions d
        LEFT JOIN card_instances response_ci ON response_ci.id=d.chosen_card_instance_id
        LEFT JOIN cards response_card ON response_card.id=response_ci.card_id WHERE d.effect_id=e.id))
      FROM pending_effects e JOIN card_instances ci ON ci.id=e.card_instance_id JOIN cards c ON c.id=ci.card_id
      WHERE e.game_id=p_game_id AND e.created_at >= coalesce((SELECT created_at FROM turns
        WHERE game_id=p_game_id AND ended_at IS NULL ORDER BY turn_number DESC LIMIT 1),'-infinity')
      ORDER BY e.id DESC LIMIT 1));

  -- Public draw receipts contain counts only, never opponents' card identities.
  result := result || jsonb_build_object('recentDraws', (
    SELECT coalesce(jsonb_agg(item ORDER BY event_id),'[]'::jsonb)
    FROM (SELECT ga.id event_id,jsonb_build_object('eventId',ga.id,'playerId',ga.player_id,
      'count',(ga.payload->>'count')::integer,'source',ga.payload->>'source','createdAt',ga.created_at) item
      FROM game_actions ga WHERE ga.game_id=p_game_id AND ga.type='draw'
      ORDER BY ga.id DESC LIMIT 64) draws));

  -- Safe public resource events: exact counter deltas and honor transfer endpoints.
  result := result || jsonb_build_object('recentResourceEvents', (
    SELECT coalesce(jsonb_agg(item ORDER BY event_id),'[]'::jsonb)
    FROM (SELECT ga.id event_id,jsonb_build_object('eventId',ga.id,'playerId',ga.player_id,
      'type',ga.type,'createdAt',ga.created_at,'payload',CASE WHEN ga.type='resource_change' THEN
        jsonb_build_object('resource',ga.payload->'resource','before',ga.payload->'before',
          'after',ga.payload->'after','delta',ga.payload->'delta')
        ELSE jsonb_build_object('fromPlayerId',ga.payload->'fromPlayerId','toPlayerId',ga.payload->'toPlayerId',
          'amount',ga.payload->'amount','reason',ga.payload->'reason') END) item
      FROM game_actions ga WHERE ga.game_id=p_game_id AND ga.type IN('resource_change','honor_transfer')
      ORDER BY ga.id DESC LIMIT 64) events));

END
$procedure$;