CREATE OR REPLACE PROCEDURE game_api.play_weapon(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_card_instance_id bigint, IN p_target_player_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; tid bigint; eid bigint; turnrow turns%ROWTYPE; old jsonb; weapon_limit integer; active_count integer; actor_rank integer; target_rank integer; attack_distance integer; armor_bonus integer; max_range integer; ignores_distance boolean;
BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'play_weapon',md5(p_game_id||':'||p_card_instance_id||':'||p_target_player_id),old); IF old IS NOT NULL THEN result:=old; RETURN; END IF;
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
CALL game_internal.play_weapon_effect(p_game_id,eid,actor,p_target_player_id,p_card_instance_id); SELECT jsonb_build_object('gameId',p_game_id,'actionId',eid,'effectId',eid,'decisionId',d.id,'reactionSecondsRemaining',greatest(0,ceil(extract(epoch FROM d.deadline_at-CURRENT_TIMESTAMP))::integer),'status','waiting_reaction') INTO result FROM pending_decisions d WHERE d.effect_id=eid AND d.status='Active' LIMIT 1;
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'play_weapon',md5(p_game_id||':'||p_card_instance_id||':'||p_target_player_id),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.end_turn(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; tid bigint; excess integer; old jsonb;
BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'end_turn',md5(p_game_id||':'||p_actor_user_id),old); IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id); tid:=game_internal.current_turn_id(p_game_id);
IF NOT EXISTS(SELECT 1 FROM turns WHERE id=tid AND player_id=actor AND (phase='WaitingReaction' OR (phase='Play' AND deadline_at>CURRENT_TIMESTAMP))) THEN RAISE EXCEPTION 'Not current turn' USING ERRCODE='P0001'; END IF;
CALL game_internal.request_turn_end(p_game_id,tid); SELECT greatest(0,count(*)-7) INTO excess FROM card_instances WHERE holder_player_id=actor AND location='Hand';
IF NOT EXISTS(SELECT 1 FROM pending_decisions WHERE game_id=p_game_id AND status IN('Pending','Active')) AND excess=0 THEN CALL game_internal.finish_turn(p_game_id,tid); END IF;
result:=jsonb_build_object('gameId',p_game_id,'turnId',tid,'pendingReactions',EXISTS(SELECT 1 FROM pending_decisions WHERE game_id=p_game_id AND status IN('Pending','Active')),'discardRequired',excess);
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'end_turn',md5(p_game_id||':'||p_actor_user_id),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.discard_cards(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_card_instance_ids bigint[], IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; tid bigint; required_count integer; old jsonb;
BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'discard_cards',md5(p_game_id||':'||array_to_string(p_card_instance_ids,',')),old); IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id); tid:=game_internal.current_turn_id(p_game_id);
IF NOT EXISTS(SELECT 1 FROM turns WHERE id=tid AND player_id=actor AND phase='Discard' AND deadline_at>CURRENT_TIMESTAMP) THEN RAISE EXCEPTION 'Not discard phase' USING ERRCODE='P0001'; END IF;
SELECT greatest(0,count(*)-7) INTO required_count FROM card_instances WHERE holder_player_id=actor AND location='Hand'; IF coalesce(array_length(p_card_instance_ids,1),0)<>required_count THEN RAISE EXCEPTION 'Wrong discard count' USING ERRCODE='22023'; END IF;
CALL game_internal.discard_selected_cards(p_game_id,actor,p_card_instance_ids); CALL game_internal.finish_turn(p_game_id,tid);
result:=jsonb_build_object('gameId',p_game_id,'turnId',tid,'discarded',required_count); CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'discard_cards',md5(p_game_id||':'||array_to_string(p_card_instance_ids,',')),result); END $$;

