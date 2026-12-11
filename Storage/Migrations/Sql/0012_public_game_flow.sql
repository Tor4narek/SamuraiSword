
-- Only the discard pile has a public chronological order.
ALTER TABLE card_instances ADD COLUMN discard_order bigint NULL;
CREATE SEQUENCE game_internal.discard_order_seq AS bigint;
CREATE OR REPLACE FUNCTION game_internal.record_public_card_move() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 IF NEW.location='Discard' AND (TG_OP='INSERT' OR OLD.location IS DISTINCT FROM NEW.location) THEN
  NEW.discard_order:=nextval('game_internal.discard_order_seq');
 ELSIF NEW.location<>'Discard' THEN NEW.discard_order:=NULL;
 END IF;
 IF NEW.location='Table' AND (TG_OP='INSERT' OR OLD.location IS DISTINCT FROM NEW.location) THEN
  INSERT INTO game_actions(game_id,player_id,type,payload) VALUES(NEW.game_id,NEW.holder_player_id,'property',
   jsonb_build_object('effectCode',(SELECT effect_code FROM cards WHERE id=NEW.card_id)));
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER public_card_move BEFORE INSERT OR UPDATE ON card_instances FOR EACH ROW EXECUTE FUNCTION game_internal.record_public_card_move();
CREATE OR REPLACE FUNCTION game_internal.record_public_effect() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 INSERT INTO game_actions(game_id,player_id,type,payload) VALUES(NEW.game_id,NEW.source_player_id,'card_played',
 jsonb_build_object('effectCode',NEW.effect_code,'targetPlayerId',NEW.payload->'targetPlayerId'));
 RETURN NEW;
END $$;
CREATE TRIGGER public_effect AFTER INSERT ON pending_effects FOR EACH ROW EXECUTE FUNCTION game_internal.record_public_effect();
CREATE OR REPLACE FUNCTION game_internal.record_public_decision() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 IF NEW.status IN ('Resolved','Expired') AND OLD.status IS DISTINCT FROM NEW.status THEN
 INSERT INTO game_actions(game_id,player_id,type,payload) VALUES(NEW.game_id,NEW.player_id,'decision',
 jsonb_build_object('reason',CASE WHEN NEW.status='Expired' THEN 'timeout' ELSE NEW.choice END));
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER public_decision AFTER UPDATE ON pending_decisions FOR EACH ROW EXECUTE FUNCTION game_internal.record_public_decision();
CREATE OR REPLACE FUNCTION game_internal.record_public_turn() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 IF TG_OP='INSERT' THEN
 INSERT INTO game_actions(game_id,player_id,type,payload) VALUES(NEW.game_id,NEW.player_id,'turn_start','{}');
 ELSIF OLD.ended_at IS NULL AND NEW.ended_at IS NOT NULL THEN
 INSERT INTO game_actions(game_id,player_id,type,payload) VALUES(NEW.game_id,NEW.player_id,'turn_end','{}');
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER public_turn AFTER INSERT OR UPDATE ON turns FOR EACH ROW EXECUTE FUNCTION game_internal.record_public_turn();
UPDATE characters SET ability_description='Получает на 1 рану меньше от оружия, минимум 1.' WHERE ability_code='gintiyo';
-- Browser numeric contracts deliberately limit generated bigint IDs to exact JS integers.
DO $$ DECLARE seq record; BEGIN
 FOR seq IN SELECT schemaname,sequencename FROM pg_sequences WHERE schemaname='public' AND data_type='bigint'::regtype LOOP
 EXECUTE format('ALTER SEQUENCE %I.%I MAXVALUE 9007199254740991',seq.schemaname,seq.sequencename);
 END LOOP;
END $$;


CREATE OR REPLACE PROCEDURE game_internal.apply_geisha(
  IN p_game_id bigint,
  IN p_effect_id bigint,
  IN p_source_player_id bigint,
  IN p_target_player_id bigint,
  IN p_target_zone text,
  IN p_target_card_instance_id bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  v_id bigint;
BEGIN
  IF p_target_zone='hand' THEN
    SELECT id INTO v_id
      FROM card_instances
      WHERE game_id=p_game_id AND holder_player_id=p_target_player_id AND location='Hand'
      ORDER BY random()
      LIMIT 1;
  ELSIF p_target_zone='table' THEN
    v_id:=p_target_card_instance_id;
    IF NOT EXISTS(SELECT 1 FROM card_instances WHERE id=v_id AND game_id=p_game_id AND holder_player_id=p_target_player_id
      AND location='Table') THEN
      RAISE EXCEPTION 'Invalid table card' USING ERRCODE='22023';
    END IF;
  ELSE
    RAISE EXCEPTION 'target_zone must be hand or table' USING ERRCODE='22023';
  END IF;
  UPDATE card_instances
    SET location='Discard',holder_player_id=NULL
    WHERE id=v_id;
  IF p_target_zone='hand' AND NOT EXISTS(SELECT 1 FROM card_instances WHERE game_id=p_game_id
    AND holder_player_id=p_target_player_id AND location='Hand') THEN
    CALL game_internal.make_harmless(p_game_id,p_target_player_id,p_source_player_id,'empty_hand');
  END IF;
END
$procedure$;

CREATE OR REPLACE PROCEDURE game_internal.apply_trick(
  IN p_game_id bigint,
  IN p_effect_id bigint,
  IN p_source_player_id bigint,
  IN p_target_player_id bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
BEGIN
  UPDATE card_instances
    SET holder_player_id=p_source_player_id
    WHERE id=(SELECT id FROM card_instances WHERE game_id=p_game_id AND holder_player_id=p_target_player_id
      AND location='Hand' ORDER BY random() LIMIT 1);
  IF NOT EXISTS(SELECT 1 FROM card_instances WHERE game_id=p_game_id AND holder_player_id=p_target_player_id
    AND location='Hand') THEN
    CALL game_internal.make_harmless(p_game_id,p_target_player_id,p_source_player_id,'empty_hand');
  END IF;
END
$procedure$;

CREATE OR REPLACE PROCEDURE game_internal.resolve_decision_effect(
  IN p_game_id bigint,
  IN p_decision_id bigint,
  IN p_choice text,
  IN p_card_instance_id bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $procedure$
DECLARE
  d pending_decisions%ROWTYPE;
  source_id bigint;
BEGIN
  SELECT * INTO d
    FROM pending_decisions
    WHERE id=p_decision_id AND game_id=p_game_id FOR UPDATE;
  IF NOT FOUND OR d.status<>'Active' THEN
    RAISE EXCEPTION 'Active decision not found' USING ERRCODE='P0002';
  END IF;
  IF NOT (d.allowed_choices ? p_choice) THEN
    RAISE EXCEPTION 'Choice is not allowed' USING ERRCODE='22023';
  END IF;
  SELECT source_player_id INTO source_id
    FROM pending_effects
    WHERE id=d.effect_id;
  IF d.kind='weapon_reaction' THEN
    CALL game_internal.resolve_weapon_reaction(p_game_id,p_decision_id,p_choice,p_card_instance_id);
  ELSIF d.kind='battle_cry' THEN IF p_choice='parry' THEN IF p_card_instance_id IS NULL OR NOT EXISTS(SELECT 1
    FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id
    AND ci.holder_player_id=d.player_id AND ci.location='Hand' AND c.effect_code='parry') THEN
    RAISE EXCEPTION 'Defense card required' USING ERRCODE='22023';
  END IF;
  UPDATE card_instances
    SET location='Discard',holder_player_id=NULL
    WHERE id=p_card_instance_id;
ELSE
  CALL game_internal.apply_wounds(p_game_id,source_id,d.player_id,1,'battle_cry');
END IF;
UPDATE pending_decisions
  SET status='Resolved',choice=p_choice,chosen_card_instance_id=p_card_instance_id,resolved_at=CURRENT_TIMESTAMP
  WHERE id=p_decision_id;
ELSIF d.kind='jujutsu' THEN IF p_choice='discard_weapon' THEN IF p_card_instance_id IS NULL OR NOT EXISTS(SELECT 1
  FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id AND ci.holder_player_id=d.player_id
  AND ci.location='Hand' AND c.type='Weapon') THEN
RAISE EXCEPTION 'Weapon card required' USING ERRCODE='22023';
END IF;
UPDATE card_instances
  SET location='Discard',holder_player_id=NULL
  WHERE id=p_card_instance_id;
ELSE
CALL game_internal.apply_wounds(p_game_id,source_id,d.player_id,1,'jujutsu');
END IF;
UPDATE pending_decisions
  SET status='Resolved',choice=p_choice,chosen_card_instance_id=p_card_instance_id,resolved_at=CURRENT_TIMESTAMP
  WHERE id=p_decision_id;
IF NOT EXISTS(SELECT 1 FROM card_instances WHERE holder_player_id=d.player_id AND location='Hand') THEN
  CALL game_internal.make_harmless(p_game_id,d.player_id,source_id,'empty_hand');
END IF;
ELSE
RAISE EXCEPTION 'Unsupported decision kind' USING ERRCODE='22023';
END IF;
CALL game_internal.continue_effect_queue(p_game_id,d.effect_id);
END
$procedure$;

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