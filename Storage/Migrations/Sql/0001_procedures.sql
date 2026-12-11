CREATE SCHEMA IF NOT EXISTS auth_api;
CREATE SCHEMA IF NOT EXISTS game_api;
CREATE SCHEMA IF NOT EXISTS game_internal;

CREATE OR REPLACE FUNCTION game_internal.require_player(p_game_id bigint, p_user_id bigint)
RETURNS bigint LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_player_id bigint;
BEGIN
  SELECT id INTO v_player_id FROM player_sessions WHERE game_id=p_game_id AND user_id=p_user_id AND is_active;
  IF v_player_id IS NULL THEN RAISE EXCEPTION 'Player is not a member of this game' USING ERRCODE='42501'; END IF;
  RETURN v_player_id;
END $$;

CREATE OR REPLACE FUNCTION game_internal.current_turn_id(p_game_id bigint)
RETURNS bigint LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT id FROM turns WHERE game_id=p_game_id AND ended_at IS NULL ORDER BY turn_number DESC LIMIT 1
$$;

CREATE OR REPLACE PROCEDURE game_internal.validate_game_start(IN p_game_id bigint, IN p_actor_user_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_game game_sessions%ROWTYPE; v_count integer;
BEGIN
  SELECT * INTO v_game FROM game_sessions WHERE id=p_game_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Game not found' USING ERRCODE='P0002'; END IF;
  IF v_game.host_user_id<>p_actor_user_id THEN RAISE EXCEPTION 'Only host can start game' USING ERRCODE='42501'; END IF;
  IF v_game.status<>'Waiting' THEN RAISE EXCEPTION 'Game is not waiting' USING ERRCODE='P0001'; END IF;
  SELECT count(*) INTO v_count FROM player_sessions WHERE game_id=p_game_id AND is_active;
  IF v_count<4 OR v_count>7 THEN RAISE EXCEPTION 'Game requires 4 to 7 players' USING ERRCODE='22023'; END IF;
END $$;

CREATE OR REPLACE PROCEDURE game_internal.assign_roles(IN p_game_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_count integer; v_roles text[]; v_player record; v_i integer:=1;
BEGIN
  SELECT count(*) INTO v_count FROM player_sessions WHERE game_id=p_game_id AND is_active;
  v_roles := CASE v_count
    WHEN 4 THEN ARRAY['Shogun','Samurai','Ninja','Ninja']
    WHEN 5 THEN ARRAY['Shogun','Samurai','Ninja','Ninja','Ronin']
    WHEN 6 THEN ARRAY['Shogun','Samurai','Ninja','Ninja','Ninja','Ronin']
    WHEN 7 THEN ARRAY['Shogun','Samurai','Samurai','Ninja','Ninja','Ninja','Ronin'] END;
  IF v_roles IS NULL THEN RAISE EXCEPTION 'Unsupported player count' USING ERRCODE='22023'; END IF;
  FOR v_player IN SELECT id FROM player_sessions WHERE game_id=p_game_id AND is_active ORDER BY random() LOOP
    UPDATE player_sessions SET role=v_roles[v_i], role_variant=CASE WHEN v_roles[v_i]='Ninja' AND v_count=4 AND v_i=3 THEN 'large_star' WHEN v_roles[v_i]='Ninja' AND v_count=4 THEN 'small_star' ELSE 'standard' END,
      honor_tokens=CASE WHEN v_roles[v_i]='Shogun' THEN 5 WHEN v_count=4 THEN 3 ELSE 4 END,
      is_revealed=(v_roles[v_i]='Shogun') WHERE id=v_player.id;
    v_i:=v_i+1;
  END LOOP;
END $$;

CREATE OR REPLACE PROCEDURE game_internal.assign_characters(IN p_game_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  WITH players AS (SELECT id,row_number() OVER(ORDER BY random()) rn FROM player_sessions WHERE game_id=p_game_id AND is_active),
       chars AS (SELECT id,base_resilience,row_number() OVER(ORDER BY random()) rn FROM characters),
       char_count AS (SELECT count(*) n FROM chars)
  UPDATE player_sessions ps SET character_id=c.id,resilience_current=c.base_resilience
  FROM players p CROSS JOIN char_count cc JOIN chars c ON c.rn=mod(p.rn-1,cc.n)+1 WHERE ps.id=p.id;
END $$;

CREATE OR REPLACE PROCEDURE game_internal.build_deck(IN p_game_id bigint, IN p_ruleset_code text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  DELETE FROM card_instances WHERE game_id=p_game_id;
  INSERT INTO card_instances(game_id,card_id,location,position)
  SELECT p_game_id,c.id,'Deck',row_number() OVER(ORDER BY random())::integer
  FROM cards c CROSS JOIN LATERAL generate_series(1,c.copy_count);
END $$;

CREATE OR REPLACE PROCEDURE game_internal.shuffle_deck(IN p_game_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  WITH shuffled AS (SELECT id,row_number() OVER(ORDER BY random()) pos FROM card_instances WHERE game_id=p_game_id AND location='Deck')
  UPDATE card_instances ci SET position=s.pos FROM shuffled s WHERE ci.id=s.id;
END $$;

CREATE OR REPLACE PROCEDURE game_internal.draw_cards(IN p_game_id bigint, IN p_player_id bigint, IN p_card_count integer, IN p_source_code text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_missing integer;
BEGIN
  IF p_card_count<0 THEN RAISE EXCEPTION 'card_count cannot be negative' USING ERRCODE='22023'; END IF;
  SELECT greatest(0,p_card_count-count(*)) INTO v_missing FROM card_instances WHERE game_id=p_game_id AND location='Deck';
  IF v_missing>0 THEN
    UPDATE card_instances SET location='Deck',holder_player_id=NULL WHERE game_id=p_game_id AND location='Discard';
    WITH shuffled AS (SELECT id,row_number() OVER(ORDER BY random()) pos FROM card_instances WHERE game_id=p_game_id AND location='Deck')
    UPDATE card_instances ci SET position=s.pos FROM shuffled s WHERE ci.id=s.id;
    UPDATE player_sessions SET honor_tokens=greatest(0,honor_tokens-1) WHERE game_id=p_game_id AND is_active;
    CALL game_internal.check_game_finished(p_game_id,NULL,'honor_depleted');
  END IF;
  WITH picked AS (SELECT id FROM card_instances WHERE game_id=p_game_id AND location='Deck' ORDER BY position NULLS LAST LIMIT p_card_count FOR UPDATE)
  UPDATE card_instances SET location='Hand',holder_player_id=p_player_id,position=NULL WHERE id IN (SELECT id FROM picked);
  INSERT INTO game_actions(game_id,player_id,type,payload) VALUES(p_game_id,p_player_id,'draw',jsonb_build_object('count',p_card_count,'source',p_source_code));
END $$;

CREATE OR REPLACE PROCEDURE game_internal.deal_initial_hands(IN p_game_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE p record; n integer:=0; shogun_seat integer; player_total integer; hand_sizes integer[]:=ARRAY[4,5,5,6,6,7,7];
BEGIN
  SELECT seat_position INTO shogun_seat FROM player_sessions WHERE game_id=p_game_id AND role='Shogun';
  SELECT count(*) INTO player_total FROM player_sessions WHERE game_id=p_game_id AND is_active;
  FOR p IN SELECT id FROM player_sessions WHERE game_id=p_game_id AND is_active ORDER BY mod(seat_position-shogun_seat+player_total,player_total) LOOP
    CALL game_internal.draw_cards(p_game_id,p.id,hand_sizes[n+1],'initial_hand'); n:=n+1;
  END LOOP;
END $$;

CREATE OR REPLACE PROCEDURE game_internal.begin_turn(IN p_game_id bigint, IN p_player_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_turn_id bigint; v_duration integer; v_no integer;
BEGIN
  SELECT turn_duration_seconds INTO v_duration FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Active game not found' USING ERRCODE='P0002'; END IF;
  SELECT coalesce(max(turn_number),0)+1 INTO v_no FROM turns WHERE game_id=p_game_id;
  INSERT INTO turns(game_id,player_id,turn_number,phase,deadline_at,created_at,weapons_played,end_requested)
  VALUES(p_game_id,p_player_id,v_no,'Draw',CURRENT_TIMESTAMP+make_interval(secs=>v_duration),CURRENT_TIMESTAMP,0,false) RETURNING id INTO v_turn_id;
  UPDATE player_sessions ps SET resilience_current=c.base_resilience FROM characters c
   WHERE ps.id=p_player_id AND ps.character_id=c.id AND ps.resilience_current=0;
  CALL game_internal.run_draw_phase(p_game_id,v_turn_id,p_player_id);
END $$;

CREATE OR REPLACE PROCEDURE game_internal.initialize_game(IN p_game_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_shogun bigint; v_rules text;
BEGIN
  SELECT ruleset_code INTO v_rules FROM game_sessions WHERE id=p_game_id FOR UPDATE;
  CALL game_internal.assign_roles(p_game_id); CALL game_internal.assign_characters(p_game_id);
  CALL game_internal.build_deck(p_game_id,v_rules); CALL game_internal.shuffle_deck(p_game_id); CALL game_internal.deal_initial_hands(p_game_id);
  UPDATE game_sessions SET status='Active',started_at=CURRENT_TIMESTAMP WHERE id=p_game_id;
  SELECT id INTO v_shogun FROM player_sessions WHERE game_id=p_game_id AND role='Shogun';
  CALL game_internal.begin_turn(p_game_id,v_shogun);
END $$;

CREATE OR REPLACE PROCEDURE game_internal.recover_player(IN p_game_id bigint, IN p_player_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN UPDATE player_sessions ps SET resilience_current=c.base_resilience FROM characters c WHERE ps.id=p_player_id AND ps.game_id=p_game_id AND ps.character_id=c.id AND ps.resilience_current=0; END $$;

CREATE OR REPLACE PROCEDURE game_internal.run_draw_phase(IN p_game_id bigint, IN p_turn_id bigint, IN p_player_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE n integer:=2;
BEGIN IF EXISTS(SELECT 1 FROM player_sessions ps JOIN characters c ON c.id=ps.character_id WHERE ps.id=p_player_id AND c.ability_code='hideyoshi') THEN n:=3; END IF;
CALL game_internal.draw_cards(p_game_id,p_player_id,n,'turn_draw'); UPDATE turns SET phase='Play' WHERE id=p_turn_id AND game_id=p_game_id; END $$;

CREATE OR REPLACE PROCEDURE game_internal.recycle_discard(IN p_game_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN UPDATE card_instances SET location='Deck',holder_player_id=NULL WHERE game_id=p_game_id AND location='Discard'; CALL game_internal.shuffle_deck(p_game_id); END $$;

CREATE OR REPLACE PROCEDURE game_internal.apply_deck_exhaustion_penalty(IN p_game_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN UPDATE player_sessions SET honor_tokens=greatest(0,honor_tokens-1) WHERE game_id=p_game_id AND is_active; END $$;

CREATE OR REPLACE PROCEDURE game_internal.enter_play_phase(IN p_game_id bigint, IN p_turn_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$ BEGIN UPDATE turns SET phase='Play' WHERE id=p_turn_id AND game_id=p_game_id AND ended_at IS NULL; END $$;

CREATE OR REPLACE PROCEDURE game_internal.request_turn_end(IN p_game_id bigint, IN p_turn_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN UPDATE turns SET end_requested=true,phase=CASE WHEN EXISTS(SELECT 1 FROM pending_decisions WHERE game_id=p_game_id AND status IN('Pending','Active')) THEN 'WaitingReaction' ELSE 'Discard' END WHERE id=p_turn_id AND game_id=p_game_id; END $$;

CREATE OR REPLACE PROCEDURE game_internal.enter_discard_phase(IN p_game_id bigint, IN p_turn_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$ BEGIN UPDATE turns SET phase='Discard' WHERE id=p_turn_id AND game_id=p_game_id AND ended_at IS NULL; END $$;

CREATE OR REPLACE PROCEDURE game_internal.discard_selected_cards(IN p_game_id bigint, IN p_player_id bigint, IN p_card_instance_ids bigint[])
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE n integer; owned integer;
BEGIN n:=coalesce(array_length(p_card_instance_ids,1),0); SELECT count(*) INTO owned FROM card_instances WHERE id=ANY(coalesce(p_card_instance_ids,ARRAY[]::bigint[])) AND game_id=p_game_id AND holder_player_id=p_player_id AND location='Hand';
IF n<>owned THEN RAISE EXCEPTION 'Invalid cards to discard' USING ERRCODE='22023'; END IF;
UPDATE card_instances SET location='Discard',holder_player_id=NULL,position=NULL WHERE id=ANY(coalesce(p_card_instance_ids,ARRAY[]::bigint[])); END $$;

CREATE OR REPLACE PROCEDURE game_internal.finish_turn(IN p_game_id bigint, IN p_turn_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_seat smallint; v_next bigint;
BEGIN UPDATE turns SET phase='Finished',ended_at=CURRENT_TIMESTAMP WHERE id=p_turn_id AND game_id=p_game_id RETURNING (SELECT seat_position FROM player_sessions WHERE id=turns.player_id) INTO v_seat;
SELECT id INTO v_next FROM player_sessions WHERE game_id=p_game_id AND is_active ORDER BY CASE WHEN seat_position>v_seat THEN 0 ELSE 1 END,seat_position LIMIT 1;
IF EXISTS(SELECT 1 FROM game_sessions WHERE id=p_game_id AND status='Active') THEN CALL game_internal.begin_turn(p_game_id,v_next); END IF; END $$;

CREATE OR REPLACE PROCEDURE game_internal.create_pending_effect(IN p_game_id bigint, IN p_source_player_id bigint, IN p_card_instance_id bigint, IN p_effect_code text, IN p_payload jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN INSERT INTO pending_effects(game_id,source_player_id,card_instance_id,effect_code,payload,status,created_at) VALUES(p_game_id,p_source_player_id,p_card_instance_id,p_effect_code,coalesce(p_payload,'{}'), 'Pending',CURRENT_TIMESTAMP); END $$;

CREATE OR REPLACE PROCEDURE game_internal.create_weapon_reaction(IN p_game_id bigint, IN p_effect_id bigint, IN p_target_player_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE secs integer;
BEGIN SELECT reaction_duration_seconds INTO secs FROM game_sessions WHERE id=p_game_id;
INSERT INTO pending_decisions(game_id,effect_id,player_id,kind,allowed_choices,default_choice,deadline_at,status,payload,queue_position)
VALUES(p_game_id,p_effect_id,p_target_player_id,'weapon_reaction','["parry","accept"]','accept',CURRENT_TIMESTAMP+make_interval(secs=>secs),'Active','{}',1);
UPDATE pending_effects SET status='Active' WHERE id=p_effect_id; UPDATE turns SET phase='WaitingReaction' WHERE id=game_internal.current_turn_id(p_game_id); END $$;

CREATE OR REPLACE PROCEDURE game_internal.play_weapon_effect(IN p_game_id bigint, IN p_effect_id bigint, IN p_attacker_player_id bigint, IN p_target_player_id bigint, IN p_card_instance_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$ BEGIN CALL game_internal.create_weapon_reaction(p_game_id,p_effect_id,p_target_player_id); END $$;

CREATE OR REPLACE PROCEDURE game_internal.apply_wounds(IN p_game_id bigint, IN p_source_player_id bigint, IN p_target_player_id bigint, IN p_wound_count integer, IN p_source_code text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE became_harmless boolean;
BEGIN IF p_wound_count<0 THEN RAISE EXCEPTION 'Invalid wound count' USING ERRCODE='22023'; END IF;
UPDATE player_sessions SET resilience_current=greatest(0,resilience_current-p_wound_count) WHERE id=p_target_player_id AND game_id=p_game_id;
SELECT resilience_current=0 INTO became_harmless FROM player_sessions WHERE id=p_target_player_id;
INSERT INTO game_actions(game_id,player_id,type,payload) VALUES(p_game_id,p_target_player_id,'wounds',jsonb_build_object('sourcePlayerId',p_source_player_id,'count',p_wound_count,'source',p_source_code));
IF became_harmless THEN
  CALL game_internal.make_harmless(p_game_id,p_target_player_id,p_source_player_id,'zero_resilience');
  IF p_source_player_id IS NOT NULL THEN CALL game_internal.transfer_honor(p_game_id,p_target_player_id,p_source_player_id,1,'defeated'); END IF;
  CALL game_internal.check_game_finished(p_game_id,p_target_player_id,'honor_depleted');
END IF; END $$;

CREATE OR REPLACE PROCEDURE game_internal.apply_weapon_hit(IN p_game_id bigint, IN p_effect_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE e pending_effects%ROWTYPE; target_id bigint; wounds integer; bonus integer; is_gintiyo boolean;
BEGIN SELECT * INTO e FROM pending_effects WHERE id=p_effect_id AND game_id=p_game_id; target_id:=(e.payload->>'targetPlayerId')::bigint;
SELECT cw.wounds INTO wounds FROM card_instances ci JOIN card_weapons cw ON cw.card_id=ci.card_id WHERE ci.id=e.card_instance_id;
SELECT count(*)::integer + CASE WHEN EXISTS(SELECT 1 FROM player_sessions ps JOIN characters c ON c.id=ps.character_id WHERE ps.id=e.source_player_id AND c.ability_code='musashi') THEN 1 ELSE 0 END INTO bonus
FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.game_id=p_game_id AND ci.holder_player_id=e.source_player_id AND ci.location='Table' AND c.effect_code='fast_draw';
SELECT EXISTS(SELECT 1 FROM player_sessions ps JOIN characters c ON c.id=ps.character_id WHERE ps.id=target_id AND c.ability_code='gintiyo') INTO is_gintiyo;
wounds:=coalesce(wounds,1)+bonus; IF is_gintiyo THEN wounds:=greatest(1,wounds-1); END IF;
CALL game_internal.apply_wounds(p_game_id,e.source_player_id,target_id,wounds,'weapon');
CALL game_internal.apply_after_weapon_hit(p_game_id,e.source_player_id,target_id,p_effect_id); END $$;

CREATE OR REPLACE PROCEDURE game_internal.resolve_weapon_reaction(IN p_game_id bigint, IN p_decision_id bigint, IN p_choice text, IN p_defense_card_instance_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE d pending_decisions%ROWTYPE;
BEGIN SELECT * INTO d FROM pending_decisions WHERE id=p_decision_id AND game_id=p_game_id FOR UPDATE;
IF d.status<>'Active' THEN RAISE EXCEPTION 'Decision is not active' USING ERRCODE='P0001'; END IF;
IF p_choice='parry' THEN
 IF p_defense_card_instance_id IS NULL OR NOT EXISTS(SELECT 1 FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_defense_card_instance_id AND ci.holder_player_id=d.player_id AND ci.location='Hand' AND c.effect_code='parry') THEN RAISE EXCEPTION 'Defense card required' USING ERRCODE='22023'; END IF;
 UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE id=p_defense_card_instance_id;
ELSIF p_choice='accept' THEN CALL game_internal.apply_weapon_hit(p_game_id,d.effect_id); ELSE RAISE EXCEPTION 'Invalid choice' USING ERRCODE='22023'; END IF;
UPDATE pending_decisions SET status='Resolved',choice=p_choice,chosen_card_instance_id=p_defense_card_instance_id,resolved_at=CURRENT_TIMESTAMP WHERE id=p_decision_id; END $$;

CREATE OR REPLACE PROCEDURE game_internal.make_harmless(IN p_game_id bigint, IN p_player_id bigint, IN p_source_player_id bigint, IN p_reason_code text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE game_id=p_game_id AND holder_player_id=p_player_id AND location='Hand';
INSERT INTO game_actions(game_id,player_id,type,payload) VALUES(p_game_id,p_player_id,'harmless',jsonb_build_object('reason',p_reason_code,'sourcePlayerId',p_source_player_id)); END $$;

CREATE OR REPLACE PROCEDURE game_internal.transfer_honor(IN p_game_id bigint, IN p_from_player_id bigint, IN p_to_player_id bigint, IN p_amount integer, IN p_reason_code text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN IF p_amount<=0 THEN RAISE EXCEPTION 'amount must be positive' USING ERRCODE='22023'; END IF;
UPDATE player_sessions SET honor_tokens=greatest(0,honor_tokens-p_amount) WHERE id=p_from_player_id AND game_id=p_game_id;
IF p_to_player_id IS NOT NULL THEN UPDATE player_sessions SET honor_tokens=honor_tokens+p_amount WHERE id=p_to_player_id AND game_id=p_game_id; END IF;
INSERT INTO game_actions(game_id,player_id,type,payload) VALUES(p_game_id,p_from_player_id,'honor_transfer',jsonb_build_object('fromPlayerId',p_from_player_id,'toPlayerId',p_to_player_id,'amount',p_amount,'reason',p_reason_code));
CALL game_internal.check_game_finished(p_game_id,p_from_player_id,'honor_depleted'); END $$;

CREATE OR REPLACE PROCEDURE game_internal.apply_after_weapon_hit(IN p_game_id bigint, IN p_attacker_player_id bigint, IN p_target_player_id bigint, IN p_effect_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN IF EXISTS(SELECT 1 FROM player_sessions ps JOIN characters c ON c.id=ps.character_id WHERE ps.id=p_attacker_player_id AND c.ability_code='tomoe') THEN CALL game_internal.draw_cards(p_game_id,p_attacker_player_id,1,'tomoe'); END IF; END $$;

CREATE OR REPLACE PROCEDURE game_internal.apply_property_effect(IN p_game_id bigint, IN p_player_id bigint, IN p_card_instance_id bigint, IN p_effect_code text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$ BEGIN UPDATE card_instances SET location='Table',holder_player_id=p_player_id,position=NULL WHERE id=p_card_instance_id AND game_id=p_game_id; END $$;

CREATE OR REPLACE PROCEDURE game_internal.enqueue_decision(IN p_game_id bigint, IN p_effect_id bigint, IN p_player_id bigint, IN p_kind text, IN p_allowed_choices jsonb, IN p_default_choice text, IN p_deadline_at timestamptz, IN p_queue_position integer, IN p_payload jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN INSERT INTO pending_decisions(game_id,effect_id,player_id,kind,allowed_choices,default_choice,deadline_at,status,payload,queue_position)
VALUES(p_game_id,p_effect_id,p_player_id,p_kind,p_allowed_choices,p_default_choice,p_deadline_at,'Pending',coalesce(p_payload,'{}'),p_queue_position); END $$;

CREATE OR REPLACE PROCEDURE game_internal.activate_next_decision(IN p_game_id bigint, IN p_effect_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN UPDATE pending_decisions SET status='Active' WHERE id=(SELECT id FROM pending_decisions WHERE game_id=p_game_id AND effect_id=p_effect_id AND status='Pending' ORDER BY queue_position LIMIT 1); END $$;

CREATE OR REPLACE PROCEDURE game_internal.apply_battle_cry(IN p_game_id bigint, IN p_effect_id bigint, IN p_source_player_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE p record; q integer:=1; secs integer;
BEGIN SELECT reaction_duration_seconds INTO secs FROM game_sessions WHERE id=p_game_id;
FOR p IN SELECT id FROM player_sessions ps WHERE game_id=p_game_id AND is_active AND id<>p_source_player_id AND resilience_current>0 AND EXISTS(SELECT 1 FROM card_instances WHERE holder_player_id=ps.id AND location='Hand') ORDER BY seat_position LOOP
CALL game_internal.enqueue_decision(p_game_id,p_effect_id,p.id,'battle_cry','["parry","accept"]','accept',CURRENT_TIMESTAMP+make_interval(secs=>secs),q,'{}'); q:=q+1; END LOOP;
CALL game_internal.activate_next_decision(p_game_id,p_effect_id); UPDATE pending_effects SET status='Active' WHERE id=p_effect_id; END $$;

CREATE OR REPLACE PROCEDURE game_internal.apply_jujutsu(IN p_game_id bigint, IN p_effect_id bigint, IN p_source_player_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE p record; q integer:=1; secs integer;
BEGIN SELECT reaction_duration_seconds INTO secs FROM game_sessions WHERE id=p_game_id;
FOR p IN SELECT id FROM player_sessions ps WHERE game_id=p_game_id AND is_active AND id<>p_source_player_id AND resilience_current>0 AND EXISTS(SELECT 1 FROM card_instances WHERE holder_player_id=ps.id AND location='Hand') ORDER BY seat_position LOOP
CALL game_internal.enqueue_decision(p_game_id,p_effect_id,p.id,'jujutsu','["discard_weapon","take_wound"]','take_wound',CURRENT_TIMESTAMP+make_interval(secs=>secs),q,'{}'); q:=q+1; END LOOP;
CALL game_internal.activate_next_decision(p_game_id,p_effect_id); UPDATE pending_effects SET status='Active' WHERE id=p_effect_id; END $$;

CREATE OR REPLACE PROCEDURE game_internal.apply_rest(IN p_game_id bigint, IN p_effect_id bigint, IN p_source_player_id bigint, IN p_target_player_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN UPDATE player_sessions ps SET resilience_current=c.base_resilience FROM characters c WHERE ps.id=p_source_player_id AND ps.character_id=c.id;
CALL game_internal.draw_cards(p_game_id,p_target_player_id,1,'rest'); END $$;

CREATE OR REPLACE PROCEDURE game_internal.apply_trick(IN p_game_id bigint, IN p_effect_id bigint, IN p_source_player_id bigint, IN p_target_player_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN UPDATE card_instances SET holder_player_id=p_source_player_id WHERE id=(SELECT id FROM card_instances WHERE game_id=p_game_id AND holder_player_id=p_target_player_id AND location='Hand' ORDER BY random() LIMIT 1);
IF NOT EXISTS(SELECT 1 FROM card_instances WHERE game_id=p_game_id AND holder_player_id=p_target_player_id AND location='Hand') THEN CALL game_internal.make_harmless(p_game_id,p_target_player_id,p_source_player_id,'empty_hand'); CALL game_internal.transfer_honor(p_game_id,p_target_player_id,p_source_player_id,1,'defeated'); END IF; END $$;

CREATE OR REPLACE PROCEDURE game_internal.apply_geisha(IN p_game_id bigint, IN p_effect_id bigint, IN p_source_player_id bigint, IN p_target_player_id bigint, IN p_target_zone text, IN p_target_card_instance_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_id bigint;
BEGIN IF p_target_zone='hand' THEN SELECT id INTO v_id FROM card_instances WHERE game_id=p_game_id AND holder_player_id=p_target_player_id AND location='Hand' ORDER BY random() LIMIT 1;
ELSIF p_target_zone='table' THEN v_id:=p_target_card_instance_id; IF NOT EXISTS(SELECT 1 FROM card_instances WHERE id=v_id AND game_id=p_game_id AND holder_player_id=p_target_player_id AND location='Table') THEN RAISE EXCEPTION 'Invalid table card' USING ERRCODE='22023'; END IF;
ELSE RAISE EXCEPTION 'target_zone must be hand or table' USING ERRCODE='22023'; END IF;
UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE id=v_id;
IF p_target_zone='hand' AND NOT EXISTS(SELECT 1 FROM card_instances WHERE game_id=p_game_id AND holder_player_id=p_target_player_id AND location='Hand') THEN CALL game_internal.make_harmless(p_game_id,p_target_player_id,p_source_player_id,'empty_hand'); CALL game_internal.transfer_honor(p_game_id,p_target_player_id,p_source_player_id,1,'defeated'); END IF; END $$;

CREATE OR REPLACE PROCEDURE game_internal.apply_tea_ceremony(IN p_game_id bigint, IN p_effect_id bigint, IN p_source_player_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE p record;
BEGIN CALL game_internal.draw_cards(p_game_id,p_source_player_id,3,'tea_ceremony');
FOR p IN SELECT id FROM player_sessions WHERE game_id=p_game_id AND is_active AND id<>p_source_player_id LOOP CALL game_internal.draw_cards(p_game_id,p.id,1,'tea_ceremony'); END LOOP; END $$;

CREATE OR REPLACE PROCEDURE game_internal.dispatch_action_effect(IN p_game_id bigint, IN p_effect_id bigint, IN p_source_player_id bigint, IN p_card_instance_id bigint, IN p_target_player_id bigint, IN p_target_zone text, IN p_target_card_instance_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE code text;
BEGIN SELECT c.effect_code INTO code FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id AND ci.game_id=p_game_id;
CASE code WHEN 'battle_cry' THEN CALL game_internal.apply_battle_cry(p_game_id,p_effect_id,p_source_player_id);
WHEN 'jujutsu' THEN CALL game_internal.apply_jujutsu(p_game_id,p_effect_id,p_source_player_id);
WHEN 'rest' THEN CALL game_internal.apply_rest(p_game_id,p_effect_id,p_source_player_id,p_target_player_id);
WHEN 'trick' THEN CALL game_internal.apply_trick(p_game_id,p_effect_id,p_source_player_id,p_target_player_id);
WHEN 'geisha' THEN CALL game_internal.apply_geisha(p_game_id,p_effect_id,p_source_player_id,p_target_player_id,p_target_zone,p_target_card_instance_id);
WHEN 'tea_ceremony' THEN CALL game_internal.apply_tea_ceremony(p_game_id,p_effect_id,p_source_player_id);
ELSE RAISE EXCEPTION 'Unsupported action card' USING ERRCODE='22023'; END CASE; END $$;

CREATE OR REPLACE PROCEDURE game_internal.close_pending_effect(IN p_game_id bigint, IN p_effect_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE card_id bigint;
BEGIN UPDATE pending_effects SET status='Resolved',resolved_at=CURRENT_TIMESTAMP WHERE id=p_effect_id AND game_id=p_game_id RETURNING card_instance_id INTO card_id;
UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE id=card_id AND location='Resolving';
UPDATE turns SET phase=CASE WHEN end_requested THEN 'Discard' ELSE 'Play' END WHERE id=game_internal.current_turn_id(p_game_id); END $$;

CREATE OR REPLACE PROCEDURE game_internal.continue_effect_queue(IN p_game_id bigint, IN p_effect_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN CALL game_internal.activate_next_decision(p_game_id,p_effect_id);
IF NOT EXISTS(SELECT 1 FROM pending_decisions WHERE effect_id=p_effect_id AND status IN('Pending','Active')) THEN CALL game_internal.close_pending_effect(p_game_id,p_effect_id); END IF; END $$;

CREATE OR REPLACE PROCEDURE game_internal.resolve_decision_effect(IN p_game_id bigint, IN p_decision_id bigint, IN p_choice text, IN p_card_instance_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE d pending_decisions%ROWTYPE;
BEGIN SELECT * INTO d FROM pending_decisions WHERE id=p_decision_id AND game_id=p_game_id FOR UPDATE;
IF NOT FOUND OR d.status<>'Active' THEN RAISE EXCEPTION 'Active decision not found' USING ERRCODE='P0002'; END IF;
IF NOT (d.allowed_choices ? p_choice) THEN RAISE EXCEPTION 'Choice is not allowed' USING ERRCODE='22023'; END IF;
IF d.kind='weapon_reaction' THEN CALL game_internal.resolve_weapon_reaction(p_game_id,p_decision_id,p_choice,p_card_instance_id);
ELSIF d.kind='battle_cry' THEN
  IF p_choice='parry' THEN
    IF p_card_instance_id IS NULL OR NOT EXISTS(SELECT 1 FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id AND ci.holder_player_id=d.player_id AND ci.location='Hand' AND c.effect_code='parry') THEN RAISE EXCEPTION 'Defense card required' USING ERRCODE='22023'; END IF;
    UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE id=p_card_instance_id;
  ELSE CALL game_internal.apply_wounds(p_game_id,(SELECT source_player_id FROM pending_effects WHERE id=d.effect_id),d.player_id,1,'battle_cry'); END IF;
  UPDATE pending_decisions SET status='Resolved',choice=p_choice,chosen_card_instance_id=p_card_instance_id,resolved_at=CURRENT_TIMESTAMP WHERE id=p_decision_id;
ELSIF d.kind='jujutsu' THEN
  IF p_choice='discard_weapon' THEN
    IF p_card_instance_id IS NULL OR NOT EXISTS(SELECT 1 FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id AND ci.holder_player_id=d.player_id AND ci.location='Hand' AND c.type='Weapon') THEN RAISE EXCEPTION 'Weapon card required' USING ERRCODE='22023'; END IF;
    UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE id=p_card_instance_id;
  ELSE CALL game_internal.apply_wounds(p_game_id,(SELECT source_player_id FROM pending_effects WHERE id=d.effect_id),d.player_id,1,'jujutsu'); END IF;
  UPDATE pending_decisions SET status='Resolved',choice=p_choice,chosen_card_instance_id=p_card_instance_id,resolved_at=CURRENT_TIMESTAMP WHERE id=p_decision_id;
  IF NOT EXISTS(SELECT 1 FROM card_instances WHERE holder_player_id=d.player_id AND location='Hand') THEN
    CALL game_internal.make_harmless(p_game_id,d.player_id,(SELECT source_player_id FROM pending_effects WHERE id=d.effect_id),'empty_hand');
    CALL game_internal.transfer_honor(p_game_id,d.player_id,(SELECT source_player_id FROM pending_effects WHERE id=d.effect_id),1,'defeated');
  END IF;
ELSE RAISE EXCEPTION 'Unsupported decision kind' USING ERRCODE='22023'; END IF;
CALL game_internal.continue_effect_queue(p_game_id,d.effect_id); END $$;

CREATE OR REPLACE PROCEDURE game_internal.expire_decision(IN p_game_id bigint, IN p_decision_id bigint, IN p_processed_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE d pending_decisions%ROWTYPE;
BEGIN SELECT * INTO d FROM pending_decisions WHERE id=p_decision_id AND game_id=p_game_id AND status='Active' FOR UPDATE;
IF FOUND THEN CALL game_internal.resolve_decision_effect(p_game_id,p_decision_id,d.default_choice,NULL); UPDATE pending_decisions SET status='Expired',resolved_at=p_processed_at WHERE id=p_decision_id; END IF; END $$;

CREATE OR REPLACE PROCEDURE game_internal.auto_discard_excess(IN p_game_id bigint, IN p_player_id bigint, IN p_required_count integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN WITH picked AS (SELECT id FROM card_instances WHERE game_id=p_game_id AND holder_player_id=p_player_id AND location='Hand' ORDER BY random() LIMIT greatest(0,p_required_count))
UPDATE card_instances SET location='Discard',holder_player_id=NULL WHERE id IN(SELECT id FROM picked); END $$;

CREATE OR REPLACE PROCEDURE game_internal.process_expired_turn(IN p_game_id bigint, IN p_turn_id bigint, IN p_processed_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE p bigint; excess integer;
BEGIN UPDATE turns SET end_requested=true WHERE id=p_turn_id AND game_id=p_game_id AND ended_at IS NULL RETURNING player_id INTO p;
IF EXISTS(SELECT 1 FROM pending_decisions WHERE game_id=p_game_id AND status IN('Pending','Active')) THEN RETURN; END IF;
SELECT greatest(0,count(*)-7) INTO excess FROM card_instances WHERE game_id=p_game_id AND holder_player_id=p AND location='Hand';
CALL game_internal.auto_discard_excess(p_game_id,p,excess); CALL game_internal.finish_turn(p_game_id,p_turn_id); END $$;

CREATE OR REPLACE FUNCTION game_internal.build_scores(p_game_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
WITH meta AS (SELECT count(*)::integer player_count FROM player_sessions WHERE game_id=p_game_id AND is_active),
players AS (
 SELECT ps.id player_id,ps.user_id,u.name,ps.role,ps.role_variant,ps.honor_tokens,
  CASE WHEN ps.role IN('Shogun','Samurai') THEN 'shogun' WHEN ps.role='Ninja' THEN 'ninja' ELSE 'ronin' END team,
  CASE ps.role WHEN 'Shogun' THEN 1 WHEN 'Samurai' THEN CASE m.player_count WHEN 4 THEN 2 WHEN 6 THEN 2 ELSE 1 END
   WHEN 'Ninja' THEN CASE WHEN m.player_count=4 AND ps.role_variant='large_star' THEN 2 ELSE 1 END
   WHEN 'Ronin' THEN CASE WHEN m.player_count=5 THEN 2 ELSE 3 END ELSE 1 END multiplier
 FROM player_sessions ps JOIN users u ON u.id=ps.user_id CROSS JOIN meta m WHERE ps.game_id=p_game_id AND ps.is_active),
scored AS (SELECT *,honor_tokens*multiplier score FROM players),
ally_penalty AS (
 SELECT s1.team,-3 penalty FROM game_actions ga JOIN scored s1 ON s1.player_id=(ga.payload->>'fromPlayerId')::bigint JOIN scored s2 ON s2.player_id=(ga.payload->>'toPlayerId')::bigint
 WHERE ga.game_id=p_game_id AND ga.type='honor_transfer' AND ga.payload->>'reason'='defeated' AND s1.honor_tokens=0 AND s1.team=s2.team ORDER BY ga.id DESC LIMIT 1),
teams AS (SELECT s.team,sum(s.score)::integer+coalesce(max(ap.penalty),0) score FROM scored s LEFT JOIN ally_penalty ap ON ap.team=s.team GROUP BY s.team),
winner AS (SELECT team FROM teams ORDER BY score DESC,CASE team WHEN 'ninja' THEN 0 WHEN 'shogun' THEN 1 ELSE 2 END LIMIT 1)
SELECT jsonb_build_object('winnerTeam',(SELECT team FROM winner),'teamScores',(SELECT coalesce(jsonb_agg(jsonb_build_object('team',team,'score',score) ORDER BY score DESC),'[]') FROM teams),
'players',(SELECT coalesce(jsonb_agg(jsonb_build_object('playerId',player_id,'userId',user_id,'name',name,'role',lower(role),'roleMultiplier',multiplier,'honorTokens',honor_tokens,'score',score,'team',team) ORDER BY player_id),'[]') FROM scored))
$$;

CREATE OR REPLACE PROCEDURE game_internal.calculate_team_scores(IN p_game_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN UPDATE game_results SET scores_json=game_internal.build_scores(p_game_id) WHERE game_id=p_game_id; END $$;

CREATE OR REPLACE PROCEDURE game_internal.finish_game(IN p_game_id bigint, IN p_reason_code text, IN p_finished_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE scores jsonb;
BEGIN scores:=game_internal.build_scores(p_game_id);
INSERT INTO game_results(game_id,reason,winner_team,scores_json,finished_at) VALUES(p_game_id,p_reason_code,scores->>'winnerTeam',scores,p_finished_at)
ON CONFLICT(game_id) DO NOTHING;
UPDATE game_sessions SET status='Finished',finished_at=p_finished_at WHERE id=p_game_id; UPDATE player_sessions SET is_revealed=true WHERE game_id=p_game_id;
UPDATE pending_effects SET status='Cancelled',resolved_at=p_finished_at WHERE game_id=p_game_id AND status IN('Pending','Active');
UPDATE pending_decisions SET status='Cancelled',resolved_at=p_finished_at WHERE game_id=p_game_id AND status IN('Pending','Active'); END $$;

CREATE OR REPLACE PROCEDURE game_internal.check_game_finished(IN p_game_id bigint, IN p_trigger_player_id bigint, IN p_reason_code text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN IF EXISTS(SELECT 1 FROM player_sessions WHERE game_id=p_game_id AND honor_tokens=0) THEN CALL game_internal.finish_game(p_game_id,p_reason_code,CURRENT_TIMESTAMP); END IF; END $$;

CREATE OR REPLACE PROCEDURE game_internal.find_request_result(IN p_actor_user_id bigint, IN p_request_id uuid, IN p_operation_code text, IN p_input_hash text, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN SELECT result_json INTO result FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id AND operation_code=p_operation_code AND input_hash=p_input_hash;
IF result IS NULL AND EXISTS(SELECT 1 FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id) THEN RAISE EXCEPTION 'Idempotency key was used with different input' USING ERRCODE='23505'; END IF; END $$;

CREATE OR REPLACE PROCEDURE game_internal.save_request_result(IN p_actor_user_id bigint, IN p_request_id uuid, IN p_game_id bigint, IN p_operation_code text, IN p_input_hash text, IN p_result_json jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN INSERT INTO request_results(user_id,idempotency_key,game_id,operation_code,input_hash,result_json,created_at) VALUES(p_actor_user_id,p_request_id,p_game_id,p_operation_code,p_input_hash,p_result_json,CURRENT_TIMESTAMP)
ON CONFLICT(user_id,idempotency_key) DO NOTHING; END $$;

CREATE OR REPLACE PROCEDURE auth_api.register_user(IN p_login text, IN p_name text, IN p_password_hash text, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE u users%ROWTYPE;
BEGIN
  IF length(trim(p_login)) NOT BETWEEN 3 AND 30 OR length(trim(p_name)) NOT BETWEEN 1 AND 30 OR length(p_password_hash)<20 THEN RAISE EXCEPTION 'Invalid registration data' USING ERRCODE='22023'; END IF;
  INSERT INTO users(login,name,password_hash,created_at) VALUES(lower(trim(p_login)),trim(p_name),p_password_hash,CURRENT_TIMESTAMP) RETURNING * INTO u;
  result:=jsonb_build_object('id',u.id,'login',u.login,'name',u.name,'createdAt',u.created_at);
END $$;

CREATE OR REPLACE PROCEDURE auth_api.get_login_data(IN p_login text, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN SELECT jsonb_build_object('id',id,'login',login,'name',name,'passwordHash',password_hash,'createdAt',created_at) INTO result FROM users WHERE login=lower(trim(p_login)); END $$;

CREATE OR REPLACE PROCEDURE auth_api.get_profile(IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN SELECT jsonb_build_object('id',id,'login',login,'name',name,'createdAt',created_at) INTO result FROM users WHERE id=p_actor_user_id;
IF result IS NULL THEN RAISE EXCEPTION 'User not found' USING ERRCODE='P0002'; END IF; END $$;

CREATE OR REPLACE PROCEDURE game_api.list_games(IN p_status text, IN p_limit integer, IN p_offset integer, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN IF p_limit NOT BETWEEN 1 AND 100 OR p_offset<0 OR lower(p_status) NOT IN('waiting','active','finished') THEN RAISE EXCEPTION 'Invalid list parameters' USING ERRCODE='22023'; END IF;
SELECT jsonb_build_object('items',coalesce(jsonb_agg(item ORDER BY created_at DESC),'[]'::jsonb),'limit',p_limit,'offset',p_offset,'total',(SELECT count(*) FROM game_sessions WHERE lower(status)=lower(p_status))) INTO result
FROM (SELECT gs.created_at,jsonb_build_object('gameId',gs.id,'joinCode',gs.join_code,'status',lower(gs.status),'hostUserId',gs.host_user_id,'hostName',u.name,'playerCount',gs.player_count,'maxPlayers',gs.max_players,'createdAt',gs.created_at) item FROM game_sessions gs JOIN users u ON u.id=gs.host_user_id WHERE lower(gs.status)=lower(p_status) ORDER BY gs.created_at DESC LIMIT p_limit OFFSET p_offset) q; END $$;

CREATE OR REPLACE PROCEDURE game_api.find_game_by_code(IN p_join_code varchar(6), OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN SELECT jsonb_build_object('gameId',gs.id,'joinCode',gs.join_code,'status',lower(gs.status),'hostUserId',gs.host_user_id,'hostName',u.name,'playerCount',gs.player_count,'maxPlayers',gs.max_players) INTO result FROM game_sessions gs JOIN users u ON u.id=gs.host_user_id WHERE gs.join_code=upper(trim(p_join_code)); END $$;

CREATE OR REPLACE PROCEDURE game_api.create_game(IN p_actor_user_id bigint, IN p_max_players smallint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE gid bigint; code text; pid bigint; hash text:=md5(p_actor_user_id||':'||p_max_players); old jsonb;
BEGIN SELECT result_json INTO old FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id;
IF old IS NOT NULL THEN result:=old; RETURN; END IF;
IF p_max_players NOT BETWEEN 4 AND 7 OR NOT EXISTS(SELECT 1 FROM users WHERE id=p_actor_user_id) THEN RAISE EXCEPTION 'Invalid game data' USING ERRCODE='22023'; END IF;
LOOP code:=upper(substr(md5(random()::text),1,6)); EXIT WHEN NOT EXISTS(SELECT 1 FROM game_sessions WHERE join_code=code); END LOOP;
INSERT INTO game_sessions(host_user_id,join_code,status,player_count,max_players,turn_duration_seconds,reaction_duration_seconds,ruleset_code,created_at)
VALUES(p_actor_user_id,code,'Waiting',1,p_max_players,60,15,'base',CURRENT_TIMESTAMP) RETURNING id INTO gid;
INSERT INTO player_sessions(game_id,user_id,seat_position,honor_tokens,resilience_current,is_revealed,is_reacted,is_active,joined_at) VALUES(gid,p_actor_user_id,1,4,0,false,false,true,CURRENT_TIMESTAMP) RETURNING id INTO pid;
result:=jsonb_build_object('gameId',gid,'playerId',pid,'joinCode',code,'status','waiting','playerCount',1,'maxPlayers',p_max_players);
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,gid,'create_game',hash,result); END $$;

CREATE OR REPLACE PROCEDURE game_api.join_game(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE g game_sessions%ROWTYPE; pid bigint; seat smallint; old jsonb;
BEGIN SELECT result_json INTO old FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id; IF old IS NOT NULL THEN result:=old; RETURN; END IF;
SELECT * INTO g FROM game_sessions WHERE id=p_game_id FOR UPDATE; IF NOT FOUND THEN RAISE EXCEPTION 'Game not found' USING ERRCODE='P0002'; END IF;
IF g.status<>'Waiting' OR g.player_count>=g.max_players THEN RAISE EXCEPTION 'Game cannot be joined' USING ERRCODE='P0001'; END IF;
IF EXISTS(SELECT 1 FROM player_sessions WHERE game_id=p_game_id AND user_id=p_actor_user_id) THEN RAISE EXCEPTION 'Already joined' USING ERRCODE='23505'; END IF;
SELECT s INTO seat FROM generate_series(1,g.max_players) s WHERE NOT EXISTS(SELECT 1 FROM player_sessions WHERE game_id=p_game_id AND seat_position=s) ORDER BY s LIMIT 1;
INSERT INTO player_sessions(game_id,user_id,seat_position,honor_tokens,resilience_current,is_revealed,is_reacted,is_active,joined_at) VALUES(p_game_id,p_actor_user_id,seat,4,0,false,false,true,CURRENT_TIMESTAMP) RETURNING id INTO pid;
UPDATE game_sessions SET player_count=player_count+1 WHERE id=p_game_id RETURNING * INTO g;
IF g.player_count=g.max_players THEN CALL game_internal.initialize_game(p_game_id); END IF;
result:=jsonb_build_object('gameId',p_game_id,'playerId',pid,'seatPosition',seat,'status',CASE WHEN g.player_count=g.max_players THEN 'active' ELSE 'waiting' END,'playerCount',g.player_count,'autoStarted',g.player_count=g.max_players);
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'join_game',md5(p_game_id||':'||p_actor_user_id),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.start_game(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE old jsonb;
BEGIN SELECT result_json INTO old FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id; IF old IS NOT NULL THEN result:=old; RETURN; END IF;
CALL game_internal.validate_game_start(p_game_id,p_actor_user_id); CALL game_internal.initialize_game(p_game_id);
result:=jsonb_build_object('gameId',p_game_id,'status','active','startedAt',CURRENT_TIMESTAMP); CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'start_game',md5(p_game_id||':'||p_actor_user_id),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.leave_lobby(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE pid bigint; new_host bigint; remaining integer; old jsonb;
BEGIN SELECT result_json INTO old FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id; IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Waiting' FOR UPDATE; IF NOT FOUND THEN RAISE EXCEPTION 'Waiting game not found' USING ERRCODE='P0002'; END IF;
SELECT id INTO pid FROM player_sessions WHERE game_id=p_game_id AND user_id=p_actor_user_id; IF pid IS NULL THEN RAISE EXCEPTION 'Player not found' USING ERRCODE='P0002'; END IF;
DELETE FROM player_sessions WHERE id=pid; SELECT count(*) INTO remaining FROM player_sessions WHERE game_id=p_game_id;
IF remaining=0 THEN UPDATE game_sessions SET status='Cancelled',player_count=0,finished_at=CURRENT_TIMESTAMP WHERE id=p_game_id;
ELSE SELECT user_id INTO new_host FROM player_sessions WHERE game_id=p_game_id ORDER BY seat_position LIMIT 1; UPDATE game_sessions SET player_count=remaining,host_user_id=CASE WHEN host_user_id=p_actor_user_id THEN new_host ELSE host_user_id END WHERE id=p_game_id; END IF;
result:=jsonb_build_object('gameId',p_game_id,'left',true,'status',CASE WHEN remaining=0 THEN 'cancelled' ELSE 'waiting' END,'playerCount',remaining);
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'leave_lobby',md5(p_game_id||':'||p_actor_user_id),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.get_state(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE me bigint; status text;
BEGIN me:=game_internal.require_player(p_game_id,p_actor_user_id); SELECT lower(gs.status) INTO status FROM game_sessions gs WHERE id=p_game_id;
SELECT jsonb_build_object('gameId',p_game_id,'status',status,'me',(SELECT jsonb_build_object('playerId',ps.id,'userId',ps.user_id,'seatPosition',ps.seat_position,'role',lower(ps.role),'characterId',ps.character_id,'honorTokens',ps.honor_tokens,'resilience',ps.resilience_current,'hand',coalesce((SELECT jsonb_agg(jsonb_build_object('cardInstanceId',ci.id,'cardId',c.id,'name',c.name,'type',lower(c.type),'effectCode',c.effect_code)) FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.holder_player_id=ps.id AND ci.location='Hand'),'[]')) FROM player_sessions ps WHERE ps.id=me),
'players',(SELECT coalesce(jsonb_agg(jsonb_build_object('playerId',ps.id,'userId',ps.user_id,'name',u.name,'seatPosition',ps.seat_position,'role',CASE WHEN ps.is_revealed OR status='finished' THEN lower(ps.role) ELSE NULL END,'characterId',ps.character_id,'honorTokens',ps.honor_tokens,'resilience',ps.resilience_current,'handCount',(SELECT count(*) FROM card_instances WHERE holder_player_id=ps.id AND location='Hand')) ORDER BY ps.seat_position),'[]') FROM player_sessions ps JOIN users u ON u.id=ps.user_id WHERE ps.game_id=p_game_id AND ps.is_active),
'turn',(SELECT jsonb_build_object('turnId',t.id,'playerId',t.player_id,'number',t.turn_number,'phase',lower(t.phase),'deadlineAt',t.deadline_at,'endRequested',t.end_requested) FROM turns t WHERE t.game_id=p_game_id AND t.ended_at IS NULL ORDER BY t.turn_number DESC LIMIT 1),
'decision',(SELECT jsonb_build_object('decisionId',d.id,'kind',d.kind,'allowedChoices',d.allowed_choices,'deadlineAt',d.deadline_at,'payload',d.payload) FROM pending_decisions d WHERE d.game_id=p_game_id AND d.player_id=me AND d.status='Active' ORDER BY d.queue_position LIMIT 1)) INTO result; END $$;

CREATE OR REPLACE PROCEDURE game_api.get_result(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN PERFORM game_internal.require_player(p_game_id,p_actor_user_id); SELECT jsonb_build_object('gameId',game_id,'reason',reason,'winnerTeam',winner_team,'scores',scores_json,'finishedAt',finished_at) INTO result FROM game_results WHERE game_id=p_game_id;
IF result IS NULL THEN RAISE EXCEPTION 'Finished result not found' USING ERRCODE='P0002'; END IF; END $$;

CREATE OR REPLACE PROCEDURE game_api.list_my_games(IN p_actor_user_id bigint, IN p_status text, IN p_limit integer, IN p_offset integer, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN IF lower(p_status) NOT IN('active','finished') OR p_limit NOT BETWEEN 1 AND 100 OR p_offset<0 THEN RAISE EXCEPTION 'Invalid list parameters' USING ERRCODE='22023'; END IF;
SELECT jsonb_build_object('items',coalesce(jsonb_agg(item ORDER BY sort_at DESC),'[]'),'limit',p_limit,'offset',p_offset,'total',(SELECT count(*) FROM player_sessions ps JOIN game_sessions gs ON gs.id=ps.game_id WHERE ps.user_id=p_actor_user_id AND lower(gs.status)=lower(p_status))) INTO result
FROM (SELECT coalesce(gs.finished_at,gs.started_at,gs.created_at) sort_at,jsonb_build_object('gameId',gs.id,'status',lower(gs.status),'hostUserId',gs.host_user_id,'playerCount',gs.player_count,'maxPlayers',gs.max_players,'startedAt',gs.started_at,'finishedAt',gs.finished_at,'myRole',lower(ps.role),'winnerTeam',gr.winner_team) item FROM player_sessions ps JOIN game_sessions gs ON gs.id=ps.game_id LEFT JOIN game_results gr ON gr.game_id=gs.id WHERE ps.user_id=p_actor_user_id AND lower(gs.status)=lower(p_status) ORDER BY sort_at DESC LIMIT p_limit OFFSET p_offset) q; END $$;

CREATE OR REPLACE PROCEDURE game_api.play_weapon(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_card_instance_id bigint, IN p_target_player_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; tid bigint; eid bigint; turnrow turns%ROWTYPE; old jsonb; weapon_limit integer; active_count integer; actor_rank integer; target_rank integer; attack_distance integer; armor_bonus integer; max_range integer; ignores_distance boolean;
BEGIN SELECT result_json INTO old FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id; IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id); tid:=game_internal.current_turn_id(p_game_id); SELECT * INTO turnrow FROM turns WHERE id=tid;
IF turnrow.player_id<>actor OR turnrow.phase<>'Play' OR turnrow.deadline_at<=CURRENT_TIMESTAMP THEN RAISE EXCEPTION 'Not playable turn' USING ERRCODE='P0001'; END IF;
SELECT 1+count(*)::integer INTO weapon_limit FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Table' AND c.effect_code='focus';
IF turnrow.weapons_played>=weapon_limit THEN RAISE EXCEPTION 'Weapon limit reached' USING ERRCODE='P0001'; END IF;
IF NOT EXISTS(SELECT 1 FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id AND ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Hand' AND c.type='Weapon') THEN RAISE EXCEPTION 'Weapon card not owned' USING ERRCODE='22023'; END IF;
IF NOT EXISTS(SELECT 1 FROM player_sessions ps WHERE ps.id=p_target_player_id AND ps.game_id=p_game_id AND ps.is_active AND ps.resilience_current>0 AND EXISTS(SELECT 1 FROM card_instances WHERE holder_player_id=ps.id AND location='Hand')) OR p_target_player_id=actor THEN RAISE EXCEPTION 'Invalid target' USING ERRCODE='22023'; END IF;
WITH ranked AS (SELECT id,row_number() OVER(ORDER BY seat_position)::integer rn,count(*) OVER()::integer cnt FROM player_sessions ps WHERE game_id=p_game_id AND is_active AND resilience_current>0 AND EXISTS(SELECT 1 FROM card_instances WHERE holder_player_id=ps.id AND location='Hand'))
SELECT max(cnt),max(rn) FILTER(WHERE id=actor),max(rn) FILTER(WHERE id=p_target_player_id) INTO active_count,actor_rank,target_rank FROM ranked;
attack_distance:=least(abs(actor_rank-target_rank),active_count-abs(actor_rank-target_rank));
SELECT count(*)::integer + CASE WHEN EXISTS(SELECT 1 FROM player_sessions ps JOIN characters ch ON ch.id=ps.character_id WHERE ps.id=p_target_player_id AND ch.ability_code='benkei') THEN 1 ELSE 0 END INTO armor_bonus FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.game_id=p_game_id AND ci.holder_player_id=p_target_player_id AND ci.location='Table' AND c.effect_code='armor';
SELECT cw.attack_difficulty INTO max_range FROM card_instances ci JOIN card_weapons cw ON cw.card_id=ci.card_id WHERE ci.id=p_card_instance_id;
SELECT EXISTS(SELECT 1 FROM player_sessions ps JOIN characters ch ON ch.id=ps.character_id WHERE ps.id=actor AND ch.ability_code='kojiro') INTO ignores_distance;
IF NOT ignores_distance AND attack_distance+armor_bonus>max_range THEN RAISE EXCEPTION 'Target is out of weapon range' USING ERRCODE='22023'; END IF;
UPDATE card_instances SET location='Resolving' WHERE id=p_card_instance_id; UPDATE turns SET weapons_played=weapons_played+1 WHERE id=tid;
INSERT INTO pending_effects(game_id,source_player_id,card_instance_id,effect_code,payload,status,created_at) SELECT p_game_id,actor,p_card_instance_id,c.effect_code,jsonb_build_object('targetPlayerId',p_target_player_id),'Pending',CURRENT_TIMESTAMP FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id RETURNING id INTO eid;
CALL game_internal.play_weapon_effect(p_game_id,eid,actor,p_target_player_id,p_card_instance_id); result:=jsonb_build_object('gameId',p_game_id,'effectId',eid,'status','waiting_reaction');
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'play_weapon',md5(p_game_id||':'||p_card_instance_id||':'||p_target_player_id),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.play_action_card(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_card_instance_id bigint, IN p_target_player_id bigint, IN p_target_zone text, IN p_target_card_instance_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; tid bigint; eid bigint; code text; old jsonb;
BEGIN SELECT result_json INTO old FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id; IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id); tid:=game_internal.current_turn_id(p_game_id);
IF NOT EXISTS(SELECT 1 FROM turns WHERE id=tid AND player_id=actor AND phase='Play' AND deadline_at>CURRENT_TIMESTAMP) THEN RAISE EXCEPTION 'Not playable turn' USING ERRCODE='P0001'; END IF;
SELECT c.effect_code INTO code FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id AND ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Hand' AND c.type='Action' AND c.effect_code<>'parry';
IF code IS NULL THEN RAISE EXCEPTION 'Action card not owned' USING ERRCODE='22023'; END IF;
IF code IN('rest','trick') AND (p_target_player_id IS NULL OR p_target_player_id=actor OR p_target_zone IS NOT NULL OR p_target_card_instance_id IS NOT NULL)
 OR code='geisha' AND (p_target_player_id IS NULL OR p_target_player_id=actor OR p_target_zone NOT IN('hand','table') OR (p_target_zone='hand' AND p_target_card_instance_id IS NOT NULL) OR (p_target_zone='table' AND p_target_card_instance_id IS NULL))
 OR code NOT IN('rest','trick','geisha') AND (p_target_player_id IS NOT NULL OR p_target_zone IS NOT NULL OR p_target_card_instance_id IS NOT NULL) THEN RAISE EXCEPTION 'Invalid parameters for action card' USING ERRCODE='22023'; END IF;
IF p_target_player_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM player_sessions WHERE id=p_target_player_id AND game_id=p_game_id AND is_active) THEN RAISE EXCEPTION 'Target is not in game' USING ERRCODE='22023'; END IF;
IF code IN('trick','geisha') AND p_target_zone IS DISTINCT FROM 'table' AND NOT EXISTS(SELECT 1 FROM card_instances WHERE game_id=p_game_id AND holder_player_id=p_target_player_id AND location='Hand') THEN RAISE EXCEPTION 'Target has no hand cards' USING ERRCODE='22023'; END IF;
UPDATE card_instances SET location='Resolving' WHERE id=p_card_instance_id;
INSERT INTO pending_effects(game_id,source_player_id,card_instance_id,effect_code,payload,status,created_at) VALUES(p_game_id,actor,p_card_instance_id,code,jsonb_build_object('targetPlayerId',p_target_player_id,'targetZone',p_target_zone,'targetCardInstanceId',p_target_card_instance_id),'Pending',CURRENT_TIMESTAMP) RETURNING id INTO eid;
CALL game_internal.dispatch_action_effect(p_game_id,eid,actor,p_card_instance_id,p_target_player_id,p_target_zone,p_target_card_instance_id);
IF NOT EXISTS(SELECT 1 FROM pending_decisions WHERE effect_id=eid) THEN CALL game_internal.close_pending_effect(p_game_id,eid); END IF;
result:=jsonb_build_object('gameId',p_game_id,'effectId',eid,'effectCode',code,'status',CASE WHEN EXISTS(SELECT 1 FROM pending_decisions WHERE effect_id=eid) THEN 'waiting_decision' ELSE 'resolved' END);
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'play_action_card',md5(concat_ws(':',p_game_id,p_card_instance_id,p_target_player_id,p_target_zone,p_target_card_instance_id)),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.play_property(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_card_instance_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; code text; old jsonb;
BEGIN SELECT result_json INTO old FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id; IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id);
IF NOT EXISTS(SELECT 1 FROM turns WHERE id=game_internal.current_turn_id(p_game_id) AND player_id=actor AND phase='Play' AND deadline_at>CURRENT_TIMESTAMP) THEN RAISE EXCEPTION 'Not playable turn' USING ERRCODE='P0001'; END IF;
SELECT c.effect_code INTO code FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id AND ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Hand' AND c.type='Property'; IF code IS NULL THEN RAISE EXCEPTION 'Property card not owned' USING ERRCODE='22023'; END IF;
IF EXISTS(SELECT 1 FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Table' AND c.effect_code=code) THEN RAISE EXCEPTION 'Property already active' USING ERRCODE='P0001'; END IF;
CALL game_internal.apply_property_effect(p_game_id,actor,p_card_instance_id,code); result:=jsonb_build_object('gameId',p_game_id,'cardInstanceId',p_card_instance_id,'effectCode',code);
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'play_property',md5(p_game_id||':'||p_card_instance_id),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.resolve_decision(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_decision_id bigint, IN p_choice text, IN p_card_instance_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; effect bigint; old jsonb;
BEGIN SELECT result_json INTO old FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id; IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id);
SELECT effect_id INTO effect FROM pending_decisions WHERE id=p_decision_id AND game_id=p_game_id AND player_id=actor AND status='Active' AND deadline_at>CURRENT_TIMESTAMP; IF effect IS NULL THEN RAISE EXCEPTION 'Decision unavailable' USING ERRCODE='P0002'; END IF;
CALL game_internal.resolve_decision_effect(p_game_id,p_decision_id,p_choice,p_card_instance_id); CALL game_internal.check_game_finished(p_game_id,actor,'honor_depleted');
result:=jsonb_build_object('gameId',p_game_id,'decisionId',p_decision_id,'choice',p_choice,'resolved',true);
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'resolve_decision',md5(concat_ws(':',p_game_id,p_decision_id,p_choice,p_card_instance_id)),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.end_turn(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; tid bigint; excess integer; old jsonb;
BEGIN SELECT result_json INTO old FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id; IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id); tid:=game_internal.current_turn_id(p_game_id);
IF NOT EXISTS(SELECT 1 FROM turns WHERE id=tid AND player_id=actor AND phase IN('Play','WaitingReaction')) THEN RAISE EXCEPTION 'Not current turn' USING ERRCODE='P0001'; END IF;
CALL game_internal.request_turn_end(p_game_id,tid); SELECT greatest(0,count(*)-7) INTO excess FROM card_instances WHERE holder_player_id=actor AND location='Hand';
IF NOT EXISTS(SELECT 1 FROM pending_decisions WHERE game_id=p_game_id AND status IN('Pending','Active')) AND excess=0 THEN CALL game_internal.finish_turn(p_game_id,tid); END IF;
result:=jsonb_build_object('gameId',p_game_id,'turnId',tid,'pendingReactions',EXISTS(SELECT 1 FROM pending_decisions WHERE game_id=p_game_id AND status IN('Pending','Active')),'discardRequired',excess);
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'end_turn',md5(p_game_id||':'||actor),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.discard_cards(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_card_instance_ids bigint[], IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; tid bigint; required_count integer; old jsonb;
BEGIN SELECT result_json INTO old FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id; IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id); tid:=game_internal.current_turn_id(p_game_id);
IF NOT EXISTS(SELECT 1 FROM turns WHERE id=tid AND player_id=actor AND phase='Discard') THEN RAISE EXCEPTION 'Not discard phase' USING ERRCODE='P0001'; END IF;
SELECT greatest(0,count(*)-7) INTO required_count FROM card_instances WHERE holder_player_id=actor AND location='Hand'; IF coalesce(array_length(p_card_instance_ids,1),0)<>required_count THEN RAISE EXCEPTION 'Wrong discard count' USING ERRCODE='22023'; END IF;
CALL game_internal.discard_selected_cards(p_game_id,actor,p_card_instance_ids); CALL game_internal.finish_turn(p_game_id,tid);
result:=jsonb_build_object('gameId',p_game_id,'turnId',tid,'discarded',required_count); CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'discard_cards',md5(p_game_id||':'||array_to_string(p_card_instance_ids,',')),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.process_timeouts(IN p_batch_limit integer, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE d record; t record; decisions integer:=0; turns_count integer:=0; now_at timestamptz:=CURRENT_TIMESTAMP;
BEGIN IF p_batch_limit NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Invalid batch limit' USING ERRCODE='22023'; END IF;
FOR d IN SELECT id,game_id FROM pending_decisions WHERE status='Active' AND deadline_at<=now_at ORDER BY deadline_at LIMIT p_batch_limit FOR UPDATE SKIP LOCKED LOOP CALL game_internal.expire_decision(d.game_id,d.id,now_at); decisions:=decisions+1; END LOOP;
FOR t IN SELECT id,game_id FROM turns WHERE ended_at IS NULL AND deadline_at<=now_at ORDER BY deadline_at LIMIT greatest(0,p_batch_limit-decisions) FOR UPDATE SKIP LOCKED LOOP CALL game_internal.process_expired_turn(t.game_id,t.id,now_at); turns_count:=turns_count+1; END LOOP;
result:=jsonb_build_object('processedDecisions',decisions,'processedTurns',turns_count,'processedAt',now_at); END $$;

REVOKE ALL ON SCHEMA auth_api, game_api, game_internal FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA game_internal FROM PUBLIC;
REVOKE ALL ON ALL PROCEDURES IN SCHEMA game_internal FROM PUBLIC;

DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='samurai_app') THEN
    GRANT USAGE ON SCHEMA auth_api, game_api TO samurai_app;
    GRANT EXECUTE ON ALL PROCEDURES IN SCHEMA auth_api, game_api TO samurai_app;
  END IF;
END
$grant$;

COMMENT ON SCHEMA auth_api IS 'Authentication procedures called only by the web server.';
COMMENT ON SCHEMA game_api IS 'Public game procedures called only by the web server.';
COMMENT ON SCHEMA game_internal IS 'Internal game rules. The web server must not call these procedures directly.';
