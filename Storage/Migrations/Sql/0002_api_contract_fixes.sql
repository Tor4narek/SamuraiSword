-- Align decision values and response shapes with the public HTTP contract.

CREATE OR REPLACE PROCEDURE game_internal.apply_jujutsu(IN p_game_id bigint, IN p_effect_id bigint, IN p_source_player_id bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE p record; q integer:=1; secs integer;
BEGIN SELECT reaction_duration_seconds INTO secs FROM game_sessions WHERE id=p_game_id;
FOR p IN SELECT id FROM player_sessions ps WHERE game_id=p_game_id AND is_active AND id<>p_source_player_id AND resilience_current>0 AND EXISTS(SELECT 1 FROM card_instances WHERE holder_player_id=ps.id AND location='Hand') ORDER BY seat_position LOOP
CALL game_internal.enqueue_decision(p_game_id,p_effect_id,p.id,'jujutsu','["discard_weapon","accept"]','accept',CURRENT_TIMESTAMP+make_interval(secs=>secs),q,'{}'); q:=q+1; END LOOP;
CALL game_internal.activate_next_decision(p_game_id,p_effect_id); UPDATE pending_effects SET status='Active' WHERE id=p_effect_id; END $$;

CREATE OR REPLACE PROCEDURE game_api.play_property(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_card_instance_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; code text; old jsonb;
BEGIN SELECT result_json INTO old FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id; IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id);
IF NOT EXISTS(SELECT 1 FROM turns WHERE id=game_internal.current_turn_id(p_game_id) AND player_id=actor AND phase='Play' AND deadline_at>CURRENT_TIMESTAMP) THEN RAISE EXCEPTION 'Not playable turn' USING ERRCODE='P0001'; END IF;
SELECT c.effect_code INTO code FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id AND ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Hand' AND c.type='Property'; IF code IS NULL THEN RAISE EXCEPTION 'Property card not owned' USING ERRCODE='22023'; END IF;
CALL game_internal.apply_property_effect(p_game_id,actor,p_card_instance_id,code); result:=jsonb_build_object('gameId',p_game_id,'cardInstanceId',p_card_instance_id,'propertyCode',code,'copiesInPlay',(SELECT count(*) FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Table' AND c.effect_code=code),'gameStatus','active');
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'play_property',md5(p_game_id||':'||p_card_instance_id),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.get_result(IN p_game_id bigint, IN p_actor_user_id bigint, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN PERFORM game_internal.require_player(p_game_id,p_actor_user_id); SELECT jsonb_build_object('gameId',game_id,'reason',reason,'winnerTeam',winner_team,'teamScores',scores_json->'teamScores','players',scores_json->'players','finishedAt',finished_at) INTO result FROM game_results WHERE game_id=p_game_id;
IF result IS NULL THEN RAISE EXCEPTION 'Finished result not found' USING ERRCODE='P0002'; END IF; END $$;

CREATE OR REPLACE PROCEDURE game_api.play_action_card(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_card_instance_id bigint, IN p_target_player_id bigint, IN p_target_zone text, IN p_target_card_instance_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; tid bigint; eid bigint; code text; old jsonb;
BEGIN SELECT result_json INTO old FROM request_results WHERE user_id=p_actor_user_id AND idempotency_key=p_request_id; IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id); tid:=game_internal.current_turn_id(p_game_id);
IF NOT EXISTS(SELECT 1 FROM turns WHERE id=tid AND player_id=actor AND phase='Play' AND deadline_at>CURRENT_TIMESTAMP) THEN RAISE EXCEPTION 'Not playable turn' USING ERRCODE='P0001'; END IF;
SELECT c.effect_code INTO code FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id AND ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Hand' AND c.type='Action' AND c.effect_code<>'parry';
IF code IS NULL THEN RAISE EXCEPTION 'Action card not owned' USING ERRCODE='22023'; END IF;
IF code IN('rest','trick') AND (p_target_player_id IS NULL OR p_target_player_id=actor OR p_target_zone IS NOT NULL OR p_target_card_instance_id IS NOT NULL)
 OR code='geisha' AND (p_target_player_id IS NULL OR p_target_player_id=actor OR p_target_zone IS NULL OR p_target_zone NOT IN('hand','table') OR (p_target_zone='hand' AND p_target_card_instance_id IS NOT NULL) OR (p_target_zone='table' AND p_target_card_instance_id IS NULL))
 OR code NOT IN('rest','trick','geisha') AND (p_target_player_id IS NOT NULL OR p_target_zone IS NOT NULL OR p_target_card_instance_id IS NOT NULL) THEN RAISE EXCEPTION 'Invalid parameters for action card' USING ERRCODE='22023'; END IF;
IF p_target_player_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM player_sessions WHERE id=p_target_player_id AND game_id=p_game_id AND is_active) THEN RAISE EXCEPTION 'Target is not in game' USING ERRCODE='22023'; END IF;
IF code IN('trick','geisha') AND p_target_zone IS DISTINCT FROM 'table' AND NOT EXISTS(SELECT 1 FROM card_instances WHERE game_id=p_game_id AND holder_player_id=p_target_player_id AND location='Hand') THEN RAISE EXCEPTION 'Target has no hand cards' USING ERRCODE='22023'; END IF;
UPDATE card_instances SET location='Resolving' WHERE id=p_card_instance_id;
INSERT INTO pending_effects(game_id,source_player_id,card_instance_id,effect_code,payload,status,created_at) VALUES(p_game_id,actor,p_card_instance_id,code,jsonb_build_object('targetPlayerId',p_target_player_id,'targetZone',p_target_zone,'targetCardInstanceId',p_target_card_instance_id),'Pending',CURRENT_TIMESTAMP) RETURNING id INTO eid;
CALL game_internal.dispatch_action_effect(p_game_id,eid,actor,p_card_instance_id,p_target_player_id,p_target_zone,p_target_card_instance_id);
IF NOT EXISTS(SELECT 1 FROM pending_decisions WHERE effect_id=eid) THEN CALL game_internal.close_pending_effect(p_game_id,eid); END IF;
result:=jsonb_build_object('gameId',p_game_id,'effectId',eid,'effectCode',code,'status',CASE WHEN EXISTS(SELECT 1 FROM pending_decisions WHERE effect_id=eid) THEN 'waiting_decision' ELSE 'resolved' END);
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'play_action_card',md5(concat_ws(':',p_game_id,p_card_instance_id,p_target_player_id,p_target_zone,p_target_card_instance_id)),result); END $$;
