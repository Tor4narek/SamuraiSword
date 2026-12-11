-- Serialize retries by user/key and reject a reused key with different input.

CREATE OR REPLACE PROCEDURE game_api.create_game(IN p_actor_user_id bigint, IN p_max_players smallint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE gid bigint; code text; pid bigint; hash text:=md5(p_actor_user_id||':'||p_max_players); old jsonb;
BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'create_game',hash,old); IF old IS NOT NULL THEN result:=old; RETURN; END IF;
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
BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'join_game',md5(p_game_id||':'||p_actor_user_id),old); IF old IS NOT NULL THEN result:=old; RETURN; END IF;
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
BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'start_game',md5(p_game_id||':'||p_actor_user_id),old); IF old IS NOT NULL THEN result:=old; RETURN; END IF;
CALL game_internal.validate_game_start(p_game_id,p_actor_user_id); CALL game_internal.initialize_game(p_game_id);
result:=jsonb_build_object('gameId',p_game_id,'status','active','startedAt',CURRENT_TIMESTAMP); CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'start_game',md5(p_game_id||':'||p_actor_user_id),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.leave_lobby(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE pid bigint; new_host bigint; remaining integer; old jsonb;
BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'leave_lobby',md5(p_game_id||':'||p_actor_user_id),old); IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Waiting' FOR UPDATE; IF NOT FOUND THEN RAISE EXCEPTION 'Waiting game not found' USING ERRCODE='P0002'; END IF;
SELECT id INTO pid FROM player_sessions WHERE game_id=p_game_id AND user_id=p_actor_user_id; IF pid IS NULL THEN RAISE EXCEPTION 'Player not found' USING ERRCODE='P0002'; END IF;
DELETE FROM player_sessions WHERE id=pid; SELECT count(*) INTO remaining FROM player_sessions WHERE game_id=p_game_id;
IF remaining=0 THEN UPDATE game_sessions SET status='Cancelled',player_count=0,finished_at=CURRENT_TIMESTAMP WHERE id=p_game_id;
ELSE SELECT user_id INTO new_host FROM player_sessions WHERE game_id=p_game_id ORDER BY seat_position LIMIT 1; UPDATE game_sessions SET player_count=remaining,host_user_id=CASE WHEN host_user_id=p_actor_user_id THEN new_host ELSE host_user_id END WHERE id=p_game_id; END IF;
result:=jsonb_build_object('gameId',p_game_id,'left',true,'status',CASE WHEN remaining=0 THEN 'cancelled' ELSE 'waiting' END,'playerCount',remaining);
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'leave_lobby',md5(p_game_id||':'||p_actor_user_id),result); END $$;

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
CALL game_internal.play_weapon_effect(p_game_id,eid,actor,p_target_player_id,p_card_instance_id); SELECT jsonb_build_object('gameId',p_game_id,'actionId',eid,'effectId',eid,'decisionId',d.id,'reactionDeadlineAt',d.deadline_at,'status','waiting_reaction') INTO result FROM pending_decisions d WHERE d.effect_id=eid AND d.status='Active' LIMIT 1;
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'play_weapon',md5(p_game_id||':'||p_card_instance_id||':'||p_target_player_id),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.play_action_card(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_card_instance_id bigint, IN p_target_player_id bigint, IN p_target_zone text, IN p_target_card_instance_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; tid bigint; eid bigint; code text; old jsonb;
BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'play_action_card',md5(concat_ws(':',p_game_id,p_card_instance_id,p_target_player_id,p_target_zone,p_target_card_instance_id)),old); IF old IS NOT NULL THEN result:=old; RETURN; END IF;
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
result:=jsonb_build_object('gameId',p_game_id,'actionId',eid,'effectId',eid,'effectCode',code,'pendingDecisionIds',coalesce((SELECT jsonb_agg(id ORDER BY queue_position) FROM pending_decisions WHERE effect_id=eid),'[]'::jsonb),'affectedPlayerIds',CASE WHEN code IN('battle_cry','jujutsu','tea_ceremony') THEN coalesce((SELECT jsonb_agg(id ORDER BY seat_position) FROM player_sessions WHERE game_id=p_game_id AND is_active AND id<>actor),'[]'::jsonb) WHEN p_target_player_id IS NOT NULL THEN jsonb_build_array(p_target_player_id) ELSE '[]'::jsonb END,'gameStatus',(SELECT lower(status) FROM game_sessions WHERE id=p_game_id),'status',CASE WHEN EXISTS(SELECT 1 FROM pending_decisions WHERE effect_id=eid) THEN 'waiting_decision' ELSE 'resolved' END);
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'play_action_card',md5(concat_ws(':',p_game_id,p_card_instance_id,p_target_player_id,p_target_zone,p_target_card_instance_id)),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.play_property(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_card_instance_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; code text; old jsonb;
BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'play_property',md5(p_game_id||':'||p_card_instance_id),old); IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id);
IF NOT EXISTS(SELECT 1 FROM turns WHERE id=game_internal.current_turn_id(p_game_id) AND player_id=actor AND phase='Play' AND deadline_at>CURRENT_TIMESTAMP) THEN RAISE EXCEPTION 'Not playable turn' USING ERRCODE='P0001'; END IF;
SELECT c.effect_code INTO code FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.id=p_card_instance_id AND ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Hand' AND c.type='Property'; IF code IS NULL THEN RAISE EXCEPTION 'Property card not owned' USING ERRCODE='22023'; END IF;
CALL game_internal.apply_property_effect(p_game_id,actor,p_card_instance_id,code); result:=jsonb_build_object('gameId',p_game_id,'cardInstanceId',p_card_instance_id,'propertyCode',code,'copiesInPlay',(SELECT count(*) FROM card_instances ci JOIN cards c ON c.id=ci.card_id WHERE ci.game_id=p_game_id AND ci.holder_player_id=actor AND ci.location='Table' AND c.effect_code=code),'gameStatus','active');
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'play_property',md5(p_game_id||':'||p_card_instance_id),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.resolve_decision(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_decision_id bigint, IN p_choice text, IN p_card_instance_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; effect bigint; old jsonb;
BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'resolve_decision',md5(concat_ws(':',p_game_id,p_decision_id,p_choice,p_card_instance_id)),old); IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id);
SELECT effect_id INTO effect FROM pending_decisions WHERE id=p_decision_id AND game_id=p_game_id AND player_id=actor AND status='Active' AND deadline_at>CURRENT_TIMESTAMP; IF effect IS NULL THEN RAISE EXCEPTION 'Decision unavailable' USING ERRCODE='P0002'; END IF;
CALL game_internal.resolve_decision_effect(p_game_id,p_decision_id,p_choice,p_card_instance_id); CALL game_internal.check_game_finished(p_game_id,actor,'honor_depleted');
result:=jsonb_build_object('gameId',p_game_id,'decisionId',p_decision_id,'choice',p_choice,'resolved',true,'nextDecisionId',(SELECT id FROM pending_decisions WHERE effect_id=effect AND status='Active' ORDER BY queue_position LIMIT 1),'gameStatus',(SELECT lower(status) FROM game_sessions WHERE id=p_game_id));
CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'resolve_decision',md5(concat_ws(':',p_game_id,p_decision_id,p_choice,p_card_instance_id)),result); END $$;

CREATE OR REPLACE PROCEDURE game_api.end_turn(IN p_game_id bigint, IN p_actor_user_id bigint, IN p_request_id uuid, OUT result jsonb)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE actor bigint; tid bigint; excess integer; old jsonb;
BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_actor_user_id::text||':'||p_request_id::text,0));
CALL game_internal.find_request_result(p_actor_user_id,p_request_id,'end_turn',md5(p_game_id||':'||p_actor_user_id),old); IF old IS NOT NULL THEN result:=old; RETURN; END IF;
PERFORM 1 FROM game_sessions WHERE id=p_game_id AND status='Active' FOR UPDATE; actor:=game_internal.require_player(p_game_id,p_actor_user_id); tid:=game_internal.current_turn_id(p_game_id);
IF NOT EXISTS(SELECT 1 FROM turns WHERE id=tid AND player_id=actor AND phase IN('Play','WaitingReaction')) THEN RAISE EXCEPTION 'Not current turn' USING ERRCODE='P0001'; END IF;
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
IF NOT EXISTS(SELECT 1 FROM turns WHERE id=tid AND player_id=actor AND phase='Discard') THEN RAISE EXCEPTION 'Not discard phase' USING ERRCODE='P0001'; END IF;
SELECT greatest(0,count(*)-7) INTO required_count FROM card_instances WHERE holder_player_id=actor AND location='Hand'; IF coalesce(array_length(p_card_instance_ids,1),0)<>required_count THEN RAISE EXCEPTION 'Wrong discard count' USING ERRCODE='22023'; END IF;
CALL game_internal.discard_selected_cards(p_game_id,actor,p_card_instance_ids); CALL game_internal.finish_turn(p_game_id,tid);
result:=jsonb_build_object('gameId',p_game_id,'turnId',tid,'discarded',required_count); CALL game_internal.save_request_result(p_actor_user_id,p_request_id,p_game_id,'discard_cards',md5(p_game_id||':'||array_to_string(p_card_instance_ids,',')),result); END $$;
